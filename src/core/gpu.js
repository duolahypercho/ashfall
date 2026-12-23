// WebGPU device, HDR canvas, and the small helper layer that every raw WGSL pass in the project uses.
import { expand } from './chunks.js';

const WANTED_FEATURES = [
	'timestamp-query', 'clip-distances', 'float32-filterable', 'float32-blendable', 'rg11b10ufloat-renderable',
	'shader-f16', 'subgroups', 'bgra8unorm-storage', 'texture-formats-tier1', 'texture-formats-tier2',
	'indirect-first-instance', 'depth-clip-control', 'dual-source-blending', 'primitive-index', 'texture-compression-bc', 'texture-compression-astc'
];

const WANTED_LIMITS = [
	'maxStorageBufferBindingSize', 'maxBufferSize', 'maxComputeWorkgroupStorageSize', 'maxComputeInvocationsPerWorkgroup',
	'maxComputeWorkgroupSizeX', 'maxComputeWorkgroupSizeY', 'maxComputeWorkgroupSizeZ', 'maxStorageBuffersPerShaderStage',
	'maxStorageTexturesPerShaderStage', 'maxSampledTexturesPerShaderStage', 'maxColorAttachmentBytesPerSample',
	'maxTextureDimension2D', 'maxInterStageShaderVariables', 'maxVertexAttributes', 'maxStorageBuffersInVertexStage', 'maxStorageBuffersInFragmentStage'
];

const V = 1, F = 2, C = 4; // GPUShaderStage bits
export const STAGE = { VERTEX: V, FRAGMENT: F, COMPUTE: C, ALL: V | F | C };

export class GPU {

	static async create( { canvas, hdr = 'auto' } ) {

		if ( ! navigator.gpu ) throw new Error( 'This game needs WebGPU. Use a current Chrome, Edge or Safari.' );
		const adapter = await navigator.gpu.requestAdapter( { powerPreference: 'high-performance' } );
		if ( ! adapter ) throw new Error( 'No WebGPU adapter is available on this machine.' );
		const requiredFeatures = WANTED_FEATURES.filter( ( f ) => adapter.features.has( f ) );
		const requiredLimits = {};
		for ( const k of WANTED_LIMITS ) if ( adapter.limits[ k ] !== undefined ) requiredLimits[ k ] = adapter.limits[ k ];
		const device = await adapter.requestDevice( { requiredFeatures, requiredLimits, label: 'game' } );
		return new GPU( adapter, device, canvas, hdr );

	}

	constructor( adapter, device, canvas, hdrMode ) {

		this.adapter = adapter;
		this.device = device;
		this.queue = device.queue;
		this.features = device.features;
		this.canvas = canvas;
		this.ctx = canvas.getContext( 'webgpu' );
		this.errors = [];
		device.addEventListener( 'uncapturederror', ( e ) => {

			const m = e.error.message;
			if ( this.errors.length < 50 ) this.errors.push( m );
			console.error( '[WebGPU]', m );

		} );

		// HDR output: a float canvas in extended range. Values above 1.0 are brighter than SDR white on an HDR display.
		this.hdrQuery = matchMedia( '(dynamic-range: high)' );
		this.hdr = { displayCapable: this.hdrQuery.matches, enabled: false, mode: hdrMode };
		this.setHDR( hdrMode === 'on' || ( hdrMode === 'auto' && this.hdr.displayCapable ) );

		this._enc = null;
		this.timer = new GpuTimer( device, this.features.has( 'timestamp-query' ) );
		this.samplers = {
			linear: device.createSampler( { label: 'linearClamp', magFilter: 'linear', minFilter: 'linear', mipmapFilter: 'linear' } ),
			repeat: device.createSampler( { label: 'linearRepeat', magFilter: 'linear', minFilter: 'linear', mipmapFilter: 'linear', addressModeU: 'repeat', addressModeV: 'repeat', addressModeW: 'repeat', maxAnisotropy: 8 } ),
			point: device.createSampler( { label: 'pointClamp' } ),
			compare: device.createSampler( { label: 'compare', magFilter: 'linear', minFilter: 'linear', compare: 'less-equal' } ),
		};

	}

	setHDR( on ) {

		this.hdr.enabled = !! on;
		this.canvasFormat = on ? 'rgba16float' : navigator.gpu.getPreferredCanvasFormat();
		const base = { device: this.device, format: this.canvasFormat, alphaMode: 'opaque', usage: GPUTextureUsage.RENDER_ATTACHMENT | GPUTextureUsage.COPY_SRC };
		try {

			this.ctx.configure( on ? { ...base, colorSpace: 'display-p3', toneMapping: { mode: 'extended' } } : { ...base, colorSpace: 'srgb', toneMapping: { mode: 'standard' } } );

		} catch ( e ) {

			console.warn( 'HDR canvas configuration failed, using SDR', e );
			this.hdr.enabled = false;
			this.canvasFormat = navigator.gpu.getPreferredCanvasFormat();
			this.ctx.configure( { device: this.device, format: this.canvasFormat, alphaMode: 'opaque' } );

		}

	}

	// ---- resources -------------------------------------------------------------------------------

	/** buffer('name', byteSizeOrTypedArray, 'storage'|'uniform'|'vertex'|'index'|'indirect'|'read' or '+'-joined list). COPY_SRC|COPY_DST are always added. */
	buffer( label, sizeOrData, kinds = 'storage' ) {

		const isData = typeof sizeOrData !== 'number';
		let usage = GPUBufferUsage.COPY_DST | GPUBufferUsage.COPY_SRC;
		for ( const k of kinds.split( '+' ) ) {

			if ( k === 'read' ) { usage = GPUBufferUsage.COPY_DST | GPUBufferUsage.MAP_READ; break; }
			usage |= { storage: GPUBufferUsage.STORAGE, uniform: GPUBufferUsage.UNIFORM, vertex: GPUBufferUsage.VERTEX, index: GPUBufferUsage.INDEX, indirect: GPUBufferUsage.INDIRECT }[ k ];

		}

		const size = Math.max( 16, Math.ceil( ( isData ? sizeOrData.byteLength : sizeOrData ) / 4 ) * 4 );
		const b = this.device.createBuffer( { label, size, usage } );
		if ( isData ) this.queue.writeBuffer( b, 0, sizeOrData.buffer, sizeOrData.byteOffset, Math.floor( sizeOrData.byteLength / 4 ) * 4 );
		return b;

	}

	write( buffer, data, offset = 0 ) { this.queue.writeBuffer( buffer, offset, data.buffer ?? data, data.byteOffset ?? 0, data.byteLength ); }

	/** texture('name', { size:[w,h,d?], format, mips?, dim?:'2d'|'3d', usage?:'sampled+storage+render' }) */
	texture( label, { size, format, mips = 1, dim = '2d', usage = 'sampled+storage' } ) {

		let u = GPUTextureUsage.COPY_SRC | GPUTextureUsage.COPY_DST;
		for ( const k of usage.split( '+' ) ) u |= { sampled: GPUTextureUsage.TEXTURE_BINDING, storage: GPUTextureUsage.STORAGE_BINDING, render: GPUTextureUsage.RENDER_ATTACHMENT }[ k ];
		return this.device.createTexture( { label, size, format, mipLevelCount: mips, dimension: dim, usage: u } );

	}

	// ---- layouts and bind groups -----------------------------------------------------------------

	/**
	 * bgl('name', ['uniform','read','rw','tex','utex','itex','tex3d','texArray','depth','depthArray','cube','sampler','psampler','csampler',
	 *              'store:rgba16float','rwstore:r32float','store3d:rgba16float','storeArray:rgba16float'], visibility?)
	 * 'tex' = filterable float, 'ftex' = unfilterable float. Binding index = array index.
	 */
	bgl( label, entries, visibility = STAGE.COMPUTE ) {

		const list = entries.map( ( e, binding ) => {

			let vis = visibility;
			if ( typeof e === 'object' ) { vis = e.vis ?? visibility; e = e.type; }
			const [ t, fmt ] = e.split( ':' );
			const o = { binding, visibility: vis };
			switch ( t ) {

				case 'uniform': o.buffer = { type: 'uniform' }; break;
				case 'dynuniform': o.buffer = { type: 'uniform', hasDynamicOffset: true }; break;
				case 'read': o.buffer = { type: 'read-only-storage' }; break;
				case 'rw': o.buffer = { type: 'storage' }; o.visibility = vis & ~ V; break;
				case 'tex': o.texture = { sampleType: 'float' }; break;
				case 'ftex': o.texture = { sampleType: 'unfilterable-float' }; break;
				case 'utex': o.texture = { sampleType: 'uint' }; break;
				case 'itex': o.texture = { sampleType: 'sint' }; break;
				case 'utexArray': o.texture = { sampleType: 'uint', viewDimension: '2d-array' }; break;
				case 'tex3d': o.texture = { sampleType: 'float', viewDimension: '3d' }; break;
				case 'texArray': o.texture = { sampleType: 'float', viewDimension: '2d-array' }; break;
				case 'cube': o.texture = { sampleType: 'float', viewDimension: 'cube' }; break;
				case 'depth': o.texture = { sampleType: 'depth' }; break;
				case 'depthArray': o.texture = { sampleType: 'depth', viewDimension: '2d-array' }; break;
				case 'sampler': o.sampler = { type: 'filtering' }; break;
				case 'psampler': o.sampler = { type: 'non-filtering' }; break;
				case 'csampler': o.sampler = { type: 'comparison' }; break;
				case 'store': o.storageTexture = { access: 'write-only', format: fmt }; o.visibility = vis & ~ V; break;
				case 'rwstore': o.storageTexture = { access: 'read-write', format: fmt }; o.visibility = vis & ~ V; break;
				case 'store3d': o.storageTexture = { access: 'write-only', format: fmt, viewDimension: '3d' }; o.visibility = vis & ~ V; break;
				case 'rwstore3d': o.storageTexture = { access: 'read-write', format: fmt, viewDimension: '3d' }; o.visibility = vis & ~ V; break;
				case 'storeArray': o.storageTexture = { access: 'write-only', format: fmt, viewDimension: '2d-array' }; o.visibility = vis & ~ V; break;
				default: throw new Error( `bgl ${ label }: unknown entry "${ e }"` );

			}

			return o;

		} );
		return this.device.createBindGroupLayout( { label, entries: list } );

	}

	/** Resources in binding order: GPUBuffer | GPUTexture | GPUTextureView | GPUSampler | { buffer, offset, size }. */
	bindGroup( label, layout, resources ) {

		return this.device.createBindGroup( { label, layout, entries: resources.map( ( r, binding ) => {

			let resource = r;
			if ( r === undefined || r === null ) throw new Error( `bindGroup ${ label }: resource ${ binding } is missing` );
			if ( r instanceof GPUBuffer ) resource = { buffer: r };
			else if ( r instanceof GPUTexture ) resource = r.createView();
			return { binding, resource };

		} ) } );

	}

	// ---- shaders and pipelines -------------------------------------------------------------------

	module( label, code ) {

		const full = expand( code );
		const m = this.device.createShaderModule( { label, code: full } );
		m.getCompilationInfo().then( ( info ) => {

			for ( const msg of info.messages ) {

				if ( msg.type !== 'error' ) continue;
				const lines = full.split( '\n' );
				const ctx = lines.slice( Math.max( 0, msg.lineNum - 4 ), msg.lineNum + 2 ).map( ( l, i ) => `${ Math.max( 0, msg.lineNum - 4 ) + i + 1 }: ${ l }` ).join( '\n' );
				const text = `WGSL error in "${ label }" at expanded line ${ msg.lineNum }:${ msg.linePos } ${ msg.message }\n${ ctx }`;
				if ( this.errors.length < 50 ) this.errors.push( text );
				console.error( text );

			}

		} );
		return m;

	}

	/** Group 0 (frame globals) is always prepended, so `layouts` are your groups 1..3. */
	pipelineLayout( label, layouts = [] ) { return this.device.createPipelineLayout( { label, bindGroupLayouts: [ this.frameBGL, ...layouts ] } ); }

	async computePipeline( label, code, layouts = [], { entry = 'main', constants } = {} ) {

		const module = typeof code === 'string' ? this.module( label, code ) : code;
		return this.device.createComputePipelineAsync( { label, layout: this.pipelineLayout( label, layouts ), compute: { module, entryPoint: entry, constants } } );

	}

	/**
	 * renderPipeline('name', code, layouts, { vs='vs', fs='fs', targets:[{format, blend?, writeMask?}], depth?:{format, write, compare, bias?, slope?}, buffers?, topology?, cull?, constants? })
	 * blend shorthands: 'add', 'alpha', 'premul', 'mul', 'max'.
	 */
	async renderPipeline( label, code, layouts = [], o = {} ) {

		const module = typeof code === 'string' ? this.module( label, code ) : code;
		const targets = ( o.targets ?? [] ).map( ( t ) => ( { format: t.format, writeMask: t.writeMask, blend: typeof t.blend === 'string' ? BLEND[ t.blend ] : t.blend } ) );
		return this.device.createRenderPipelineAsync( {
			label, layout: this.pipelineLayout( label, layouts ),
			vertex: { module, entryPoint: o.vs ?? 'vs', buffers: o.buffers ?? [], constants: o.constants },
			fragment: o.fs === null ? undefined : { module, entryPoint: o.fs ?? 'fs', targets, constants: o.constants },
			primitive: { topology: o.topology ?? 'triangle-list', cullMode: o.cull ?? 'none', frontFace: 'ccw', unclippedDepth: o.unclippedDepth && this.features.has( 'depth-clip-control' ) ? true : undefined },
			depthStencil: o.depth ? { format: o.depth.format ?? 'depth32float', depthWriteEnabled: o.depth.write ?? false, depthCompare: o.depth.compare ?? 'less-equal', depthBias: o.depth.bias ?? 0, depthBiasSlopeScale: o.depth.slope ?? 0 } : undefined
		} );

	}

	// ---- encoding --------------------------------------------------------------------------------

	/** The shared command encoder. Everything recorded here is submitted by flush(), in order with three.js render calls. */
	get enc() { return this._enc ?? ( this._enc = this.device.createCommandEncoder( { label: 'frame' } ) ); }

	flush() { if ( this._enc ) { this.queue.submit( [ this._enc.finish() ] ); this._enc = null; } }

	/** Records one compute pass with GPU timing. fn(pass) gets the pass with group 0 already bound. */
	compute( label, fn ) {

		const pass = this.enc.beginComputePass( { label, timestampWrites: this.timer.writes( label ) } );
		pass.setBindGroup( 0, this.frameBG );
		fn( pass );
		pass.end();

	}

	/** Records one render pass with GPU timing. desc is a GPURenderPassDescriptor without label/timestampWrites. */
	render( label, desc, fn ) {

		const pass = this.enc.beginRenderPass( { label, timestampWrites: this.timer.writes( label ), ...desc } );
		pass.setBindGroup( 0, this.frameBG );
		fn( pass );
		pass.end();

	}

	/** Reads a buffer back to the CPU (debugging, tests). Returns an ArrayBuffer. */
	async readBuffer( buffer, offset = 0, size = buffer.size - offset ) {

		this.flush();
		const rb = this.device.createBuffer( { size, usage: GPUBufferUsage.COPY_DST | GPUBufferUsage.MAP_READ } );
		const e = this.device.createCommandEncoder();
		e.copyBufferToBuffer( buffer, offset, rb, 0, size );
		this.queue.submit( [ e.finish() ] );
		await rb.mapAsync( GPUMapMode.READ );
		const out = rb.getMappedRange().slice( 0 );
		rb.destroy();
		return out;

	}

}

export const BLEND = {
	add: { color: { srcFactor: 'one', dstFactor: 'one', operation: 'add' }, alpha: { srcFactor: 'zero', dstFactor: 'one', operation: 'add' } },
	alpha: { color: { srcFactor: 'src-alpha', dstFactor: 'one-minus-src-alpha', operation: 'add' }, alpha: { srcFactor: 'one', dstFactor: 'one-minus-src-alpha', operation: 'add' } },
	premul: { color: { srcFactor: 'one', dstFactor: 'one-minus-src-alpha', operation: 'add' }, alpha: { srcFactor: 'one', dstFactor: 'one-minus-src-alpha', operation: 'add' } },
	mul: { color: { srcFactor: 'dst', dstFactor: 'zero', operation: 'add' }, alpha: { srcFactor: 'zero', dstFactor: 'one', operation: 'add' } },
	max: { color: { srcFactor: 'one', dstFactor: 'one', operation: 'max' }, alpha: { srcFactor: 'one', dstFactor: 'one', operation: 'max' } }
};

// Per-pass GPU timing with one query set, shared by the raw passes and by three.js render calls.
class GpuTimer {

	constructor( device, supported ) {

		this.device = device;
		this.supported = supported;
		this.enabled = supported;
		this.maxScopes = 256;
		this.labels = [];
		this.results = { total: 0, passes: {}, frame: 0 };
		this.smooth = {};
		this.history = [];
		this.free = [];
		if ( ! supported ) return;
		this.querySet = device.createQuerySet( { type: 'timestamp', count: this.maxScopes * 2 } );
		this.resolveBuffer = device.createBuffer( { size: this.maxScopes * 16, usage: GPUBufferUsage.QUERY_RESOLVE | GPUBufferUsage.COPY_SRC } );
		for ( let i = 0; i < 6; i ++ ) this.free.push( device.createBuffer( { size: this.maxScopes * 16, usage: GPUBufferUsage.COPY_DST | GPUBufferUsage.MAP_READ } ) );

	}

	beginFrame() { this.labels.length = 0; this.active = this.enabled && this.free.length > 0; }

	writes( label ) {

		if ( ! this.active || this.labels.length >= this.maxScopes ) return undefined;
		const i = this.labels.length * 2;
		this.labels.push( label );
		return { querySet: this.querySet, beginningOfPassWriteIndex: i, endOfPassWriteIndex: i + 1 };

	}

	/** Call after the last pass was recorded; `encoder` must be submitted right after. Returns a function to call after submit. */
	resolve( encoder ) {

		if ( ! this.active || this.labels.length === 0 ) return () => {};
		const n = this.labels.length, labels = this.labels.slice(), rb = this.free.pop();
		encoder.resolveQuerySet( this.querySet, 0, n * 2, this.resolveBuffer, 0 );
		encoder.copyBufferToBuffer( this.resolveBuffer, 0, rb, 0, n * 16 );
		return () => {

			rb.mapAsync( GPUMapMode.READ, 0, n * 16 ).then( () => {

				const t = new BigUint64Array( rb.getMappedRange( 0, n * 16 ) );
				const passes = {};
				let min = null, max = null;
				for ( let i = 0; i < n; i ++ ) {

					const a = t[ i * 2 ], b = t[ i * 2 + 1 ];
					if ( b < a || a === 0n ) continue;
					passes[ labels[ i ] ] = ( passes[ labels[ i ] ] ?? 0 ) + Number( b - a ) / 1e6;
					if ( min === null || a < min ) min = a;
					if ( max === null || b > max ) max = b;

				}

				rb.unmap();
				this.free.push( rb );
				const total = min === null ? 0 : Number( max - min ) / 1e6;
				this.results = { total, passes, frame: this.results.frame + 1 };
				for ( const k in passes ) this.smooth[ k ] = this.smooth[ k ] === undefined ? passes[ k ] : this.smooth[ k ] * 0.92 + passes[ k ] * 0.08;
				for ( const k in this.smooth ) if ( ! ( k in passes ) ) { this.smooth[ k ] *= 0.92; if ( this.smooth[ k ] < 0.002 ) delete this.smooth[ k ]; }
				this.smoothTotal = this.smoothTotal === undefined ? total : this.smoothTotal * 0.92 + total * 0.08;
				this.history.push( total );
				if ( this.history.length > 600 ) this.history.shift();

			} ).catch( () => {} );

		};

	}

}
