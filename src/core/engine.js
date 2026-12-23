// The engine: three.js WebGPURenderer for geometry, raw WGSL passes for everything screen- or simulation-shaped, one GPUDevice.
import * as THREE from 'three/webgpu';
import { uniform } from 'three/tsl';
import { GPU, STAGE } from './gpu.js';
import { EventBus } from './events.js';
import { Lights, Capsules, Registry, LIGHT_BYTES, CAP_BYTES } from './registries.js';
import { initTerrain } from './terrain.js';

const FRAME_BYTES = 752;
const PHASES = [ 'sim', 'shadow', 'gi', 'gbuffer', 'screen', 'backdrop', 'transparent', 'distortion' ];
export const FIELD_SIZE = 48, FIELD_RES = 1024; // simulated ground: 48 x 48 m, 1024 x 1024 texels (4.7 cm)

const halton = ( i, b ) => { let f = 1, r = 0; while ( i > 0 ) { f /= b; r += f * ( i % b ); i = Math.floor( i / b ); } return r; };

export class Engine {

	static async create( opts ) {

		const gpu = await GPU.create( opts );
		const e = new Engine( gpu, opts );
		await e._init();
		return e;

	}

	constructor( gpu, opts ) {

		this.gpu = gpu;
		this.opts = opts;
		this.events = new EventBus();
		this.scene = new THREE.Scene();        // opaque, written into the G-buffer with gbufferMaterial()
		this.fxScene = new THREE.Scene();      // transparent / additive HDR effects, drawn over the lit image
		this.distortScene = new THREE.Scene(); // screen-space refraction: write uv offset in .rg, chroma split in .b (half resolution, additive)
		this.camera = new THREE.PerspectiveCamera( 34, 16 / 9, 0.15, 1500 );
		this.camera.coordinateSystem = THREE.WebGPUCoordinateSystem;
		this.camera.position.set( 0, 1.6, 7.5 );
		this.camera.lookAt( 0, 1.1, 0 );

		// time.scale is owned by gameplay (hitstop, slow motion). Everything visual uses the scaled dt unless it says otherwise.
		this.time = { game: 0, real: 0, dt: 0, realDt: 0, frame: 0, scale: 1 };
		this.lights = new Lights();
		this.capsules = new Capsules();
		this.casters = new Registry();
		this.proxies = new Registry();
		this.passes = Object.fromEntries( PHASES.map( ( p ) => [ p, [] ] ) );
		this.resizeHandlers = [];
		this.tex = {};    // GPUTextures by name (recreated on resize)
		this.three = {};  // three.js Texture wrappers of the same data, for TSL materials

		// Look. The arena module overwrites these.
		this.sun = { dir: new THREE.Vector3( 0.42, 0.36, - 0.83 ).normalize(), color: new THREE.Color( 9.5, 6.3, 3.9 ), angular: 0.012 };
		this.skyAmbient = new THREE.Color( 0.35, 0.42, 0.62 );
		this.exposure = 1;
		this.fighterAura = [ { pos: new THREE.Vector3( - 1.5, 1, 0 ), level: 0 }, { pos: new THREE.Vector3( 1.5, 1, 0 ), level: 0 } ];

		// Kill switches: a pass whose toggle is off must cost 0 ms.
		this.toggles = { taa: true, vsm: true, gi: true, ssgi: true, pom: true, fog: true, bloom: true, motionBlur: true, dirt: true, particles: true, energy: true, contact: true, screenFx: true };
		this.quality = { tier: 3, renderScale: 1, maxPixels: 2560 * 1440, auto: true, autoScale: 1 };   // auto: see governor.js
		this.debugView = 0;
		this.perf = { cpu: 0, gpu: 0, fps: 0, passes: {} };
		this._label = 'three';

	}

	async _init() {

		const { gpu } = this, { device } = gpu;

		// ---- three.js on our device. It never touches the visible canvas: it renders only into render targets.
		const dummy = document.createElement( 'canvas' ); dummy.width = dummy.height = 4;
		this.renderer = new THREE.WebGPURenderer( { device, canvas: dummy, antialias: false, alpha: false, depth: false } );
		await this.renderer.init();
		this.renderer.toneMapping = THREE.NoToneMapping;
		this.renderer.outputColorSpace = THREE.LinearSRGBColorSpace;
		this.renderer.setClearColor( 0x000000, 0 );
		this.renderer.info.autoReset = true;
		this.renderer.backend.initTimestampQuery = ( ctx, descriptor ) => { descriptor.timestampWrites = gpu.timer.writes( this._label ); };

		// ---- group 0: frame globals
		gpu.frameBGL = gpu.bgl( 'frame', [ 'uniform', 'read', 'read', 'sampler', 'sampler', 'psampler', 'tex', 'tex' ], STAGE.ALL );
		this.frameBuffer = gpu.buffer( 'frame', FRAME_BYTES, 'uniform' );
		this.lightBuffer = gpu.buffer( 'lights', LIGHT_BYTES, 'storage' );
		this.capsuleBuffer = gpu.buffer( 'capsules', CAP_BYTES, 'storage' );
		this.frameData = new ArrayBuffer( FRAME_BYTES );
		this.f32 = new Float32Array( this.frameData );
		this.u32 = new Uint32Array( this.frameData );

		this.tex.blueNoise = gpu.texture( 'blueNoise', { size: [ 128, 128 ], format: 'rgba8unorm', usage: 'sampled' } );
		const bn = new Uint8Array( await ( await fetch( new URL( 'bluenoise128.bin', document.baseURI ) ) ).arrayBuffer() );
		device.queue.writeTexture( { texture: this.tex.blueNoise }, bn, { bytesPerRow: 512 }, [ 128, 128 ] );

		// Published heightfield. The dirt module simulates in its own textures and copies the result in here.
		this.tex.height = gpu.texture( 'heightfield', { size: [ FIELD_RES, FIELD_RES ], format: 'rgba16float', usage: 'sampled+storage+render' } );
		this.field = { originX: - FIELD_SIZE / 2, originZ: - FIELD_SIZE / 2, size: FIELD_SIZE, res: FIELD_RES };
		gpu.frameBG = gpu.bindGroup( 'frame', gpu.frameBGL, [ this.frameBuffer, this.lightBuffer, this.capsuleBuffer, gpu.samplers.linear, gpu.samplers.repeat, gpu.samplers.point, this.tex.blueNoise, this.tex.height ] );

		// ---- the same values as TSL uniforms, for three.js materials
		this.u = {
			time: uniform( 0 ), dt: uniform( 0 ), realTime: uniform( 0 ), frame: uniform( 0 ),
			camPos: uniform( new THREE.Vector3() ), camRight: uniform( new THREE.Vector3( 1, 0, 0 ) ), camUp: uniform( new THREE.Vector3( 0, 1, 0 ) ), camFwd: uniform( new THREE.Vector3( 0, 0, - 1 ) ),
			viewProj: uniform( new THREE.Matrix4() ), viewProjNJ: uniform( new THREE.Matrix4() ), prevViewProjNJ: uniform( new THREE.Matrix4() ),
			res: uniform( new THREE.Vector4() ),
			sunDir: uniform( new THREE.Vector3() ), sunColor: uniform( new THREE.Color() ), skyAmbient: uniform( new THREE.Color() ),
			field: uniform( new THREE.Vector4( this.field.originX, this.field.originZ, FIELD_SIZE, FIELD_RES ) )
		};
		this.three.height = this.wrapTexture( this.tex.height, { type: THREE.HalfFloatType, filter: 'linear' } );
		this.three.blueNoise = this.wrapTexture( this.tex.blueNoise, { filter: 'nearest', wrap: 'repeat' } );

		this._makeTargets();
		await initTerrain( this );

	}

	// ---- interop ---------------------------------------------------------------------------------

	/** Wraps a raw GPUTexture for TSL: texture(engine.wrapTexture(t)). For 32-bit float formats pass type: THREE.FloatType. */
	wrapTexture( gpuTexture, { type = THREE.UnsignedByteType, filter = 'linear', wrap = 'clamp', mips = false, is3D = false, isArray = false } = {} ) {

		const t = new THREE.ExternalTexture( gpuTexture );
		t.type = type;
		const f = filter === 'linear' ? THREE.LinearFilter : THREE.NearestFilter;
		t.magFilter = f;
		t.minFilter = mips ? THREE.LinearMipmapLinearFilter : f;
		t.wrapS = t.wrapT = wrap === 'repeat' ? THREE.RepeatWrapping : THREE.ClampToEdgeWrapping;
		t.colorSpace = THREE.NoColorSpace;
		t.generateMipmaps = false;
		t.flipY = false;
		if ( is3D ) { t.isData3DTexture = true; t.is3DTexture = true; }
		if ( isArray ) t.isArrayTexture = true;
		t.image = { width: gpuTexture.width, height: gpuTexture.height, depth: gpuTexture.depthOrArrayLayers };
		t.needsUpdate = true;
		return t;

	}

	/** GPUTexture behind a three.js texture or render target texture. */
	gpuTexture( texture ) { return this.renderer.backend.get( texture ).texture; }

	/**
	 * A storage buffer shared by raw WGSL and TSL. itemSize 1, 2 or 4 (never 3: WGSL pads vec3 to 16 bytes).
	 *   const p = engine.sharedBuffer('dirtPos', 4, 65536);  p.gpu -> GPUBuffer,  storage(p.attr, 'vec4', count) -> TSL node
	 * indirect: true makes it usable with geometry.setIndirect(p.attr) and drawIndexedIndirect.
	 */
	sharedBuffer( name, itemSize, count, { data = null, uint = false, indirect = false, instanced = false } = {} ) {

		const array = data ?? ( uint || indirect ? new Uint32Array( itemSize * count ) : new Float32Array( itemSize * count ) );
		const Cls = indirect ? THREE.IndirectStorageBufferAttribute : instanced ? THREE.StorageInstancedBufferAttribute : THREE.StorageBufferAttribute;
		const attr = new Cls( array, itemSize );
		attr.name = name;
		if ( indirect ) this.renderer.backend.createIndirectStorageAttribute( attr ); else this.renderer.backend.createStorageAttribute( attr );
		return { attr, gpu: this.renderer.backend.get( attr ).buffer, count, itemSize };

	}

	/** GPUBuffer behind a regular three.js BufferAttribute (creates it if needed). */
	gpuBuffer( attr, index = false ) {

		const b = this.renderer.backend;
		if ( b.get( attr ).buffer === undefined ) { if ( index ) b.createIndexAttribute( attr ); else b.createAttribute( attr ); }
		return b.get( attr ).buffer;

	}

	/** Registers a pass. Phases, in frame order: sim, shadow, gi, gbuffer*, screen, backdrop*, transparent*, distortion*. (* = fn receives an open render pass) */
	addPass( phase, name, fn, order = 0 ) {

		const p = { name, fn, order, enabled: true };
		this.passes[ phase ].push( p );
		this.passes[ phase ].sort( ( a, b ) => a.order - b.order );
		return p;

	}

	onResize( fn ) { this.resizeHandlers.push( fn ); fn( this.width, this.height ); }

	// ---- render targets --------------------------------------------------------------------------

	_makeTargets() {

		const base = { generateMipmaps: false, minFilter: THREE.NearestFilter, magFilter: THREE.NearestFilter, format: THREE.RGBAFormat, colorSpace: THREE.NoColorSpace, samples: 0 };
		this.gbufRT = new THREE.RenderTarget( 4, 4, { ...base, count: 4, type: THREE.HalfFloatType, depthBuffer: true } );
		[ 'gAlbedo', 'gNormal', 'gEmissive', 'gMotion' ].forEach( ( n, i ) => { this.gbufRT.textures[ i ].name = n; } );
		this.gbufRT.textures[ 0 ].type = THREE.UnsignedByteType;
		const depth = new THREE.DepthTexture( 4, 4, THREE.FloatType );
		depth.name = 'depth';
		this.gbufRT.depthTexture = depth;

		this.hdrRT = new THREE.RenderTarget( 4, 4, { ...base, type: THREE.HalfFloatType, depthBuffer: true, magFilter: THREE.LinearFilter, minFilter: THREE.LinearFilter } );
		this.hdrRT.texture.name = 'hdr';
		this.hdrRT.depthTexture = depth;
		depth.renderTarget = this.gbufRT; // the G-buffer owns the shared depth buffer

		this.linRT = new THREE.RenderTarget( 4, 4, { ...base, type: THREE.FloatType, format: THREE.RedFormat, depthBuffer: false } );
		this.linRT.texture.name = 'linDepth';
		this.prevRT = new THREE.RenderTarget( 4, 4, { ...base, type: THREE.HalfFloatType, depthBuffer: false, magFilter: THREE.LinearFilter, minFilter: THREE.LinearFilter } );
		this.prevRT.texture.name = 'prevColor';
		this.distortRT = new THREE.RenderTarget( 4, 4, { ...base, type: THREE.HalfFloatType, depthBuffer: false, magFilter: THREE.LinearFilter, minFilter: THREE.LinearFilter } );
		this.distortRT.texture.name = 'distortion';
		this.three.linDepth = this.linRT.texture;
		this.three.distortion = this.distortRT.texture;
		this.resize( true );

	}

	resize( force = false ) {

		const c = this.gpu.canvas, dpr = Math.min( window.devicePixelRatio || 1, 2 );
		let ow = Math.max( 16, Math.round( ( c.clientWidth || 1280 ) * dpr ) ), oh = Math.max( 16, Math.round( ( c.clientHeight || 720 ) * dpr ) );
		if ( this.opts.size ) [ ow, oh ] = this.opts.size;
		const cap = Math.min( 1, Math.sqrt( this.quality.maxPixels / ( ow * oh ) ) ) * this.quality.renderScale * this.quality.autoScale;
		const w = Math.max( 16, Math.round( ow * cap / 2 ) * 2 ), h = Math.max( 16, Math.round( oh * cap / 2 ) * 2 );
		if ( ! force && w === this.width && h === this.height && ow === this.outWidth && oh === this.outHeight ) return false;
		c.width = ow; c.height = oh;
		this.outWidth = ow; this.outHeight = oh; this.width = w; this.height = h;
		const r = this.renderer;
		for ( const [ rt, s ] of [ [ this.gbufRT, 1 ], [ this.hdrRT, 1 ], [ this.linRT, 1 ], [ this.prevRT, 1 ], [ this.distortRT, 0.5 ] ] ) {

			rt.setSize( Math.round( w * s ), Math.round( h * s ) );
			r.initRenderTarget( rt );

		}

		r._textures.get( this.hdrRT ).depthInitialized = true;
		const g = this.gbufRT.textures.map( ( t ) => this.gpuTexture( t ) );
		Object.assign( this.tex, {
			gAlbedo: g[ 0 ], gNormal: g[ 1 ], gEmissive: g[ 2 ], gMotion: g[ 3 ],
			depth: this.gpuTexture( this.gbufRT.depthTexture ), hdr: this.gpuTexture( this.hdrRT.texture ),
			linDepth: this.gpuTexture( this.linRT.texture ), prevColor: this.gpuTexture( this.prevRT.texture ), distortion: this.gpuTexture( this.distortRT.texture )
		} );
		this.views = Object.fromEntries( Object.entries( this.tex ).map( ( [ k, t ] ) => [ k, t.createView() ] ) );
		this.camera.aspect = ow / oh;
		this.camera.updateProjectionMatrix();
		this.resetHistory = true;
		for ( const fn of this.resizeHandlers ) fn( w, h );
		return true;

	}

	// ---- per frame -------------------------------------------------------------------------------

	_uploadFrame() {

		const cam = this.camera, f = this.f32, t = this.time;
		cam.updateMatrixWorld( true );
		cam.updateProjectionMatrix();
		const pNJ = this._pNJ ?? ( this._pNJ = new THREE.Matrix4() );
		pNJ.copy( cam.projectionMatrix );

		// sub-pixel jitter (Halton 2,3, 16 samples)
		const k = this.toggles.taa ? ( t.frame % 16 ) + 1 : 0;
		const jx = k ? ( halton( k, 2 ) - 0.5 ) * 2 / this.width : 0, jy = k ? ( halton( k, 3 ) - 0.5 ) * 2 / this.height : 0;
		const pj = this._j ?? [ 0, 0 ];
		cam.projectionMatrix.elements[ 8 ] -= jx; // clip.x += jx * w, with w = -z
		cam.projectionMatrix.elements[ 9 ] -= jy;
		cam.projectionMatrixInverse.copy( cam.projectionMatrix ).invert();

		const m = this._m ?? ( this._m = { vp: new THREE.Matrix4(), ivp: new THREE.Matrix4(), vpNJ: new THREE.Matrix4(), prev: null, prevCam: new THREE.Vector3() } );
		m.vp.multiplyMatrices( cam.projectionMatrix, cam.matrixWorldInverse );
		m.ivp.copy( m.vp ).invert();
		m.vpNJ.multiplyMatrices( pNJ, cam.matrixWorldInverse );
		if ( ! m.prev || this.resetHistory ) { m.prev = m.vpNJ.clone(); m.prevCam.copy( cam.position ); }

		const put = ( o, a ) => f.set( a.elements, o );
		put( 0, cam.matrixWorldInverse ); put( 16, cam.projectionMatrix ); put( 32, m.vp ); put( 48, m.ivp ); put( 64, m.vpNJ ); put( 80, m.prev ); put( 96, cam.matrixWorld ); put( 112, cam.projectionMatrixInverse );
		const p = new THREE.Vector3().setFromMatrixPosition( cam.matrixWorld );
		f.set( [ p.x, p.y, p.z, cam.near, m.prevCam.x, m.prevCam.y, m.prevCam.z, cam.far ], 128 );
		f.set( [ this.width, this.height, 1 / this.width, 1 / this.height, this.outWidth, this.outHeight, 1 / this.outWidth, 1 / this.outHeight ], 136 );
		f.set( [ jx, jy, pj[ 0 ], pj[ 1 ], t.game, t.dt, t.frame, t.real ], 144 );
		const s = this.sun, a = this.skyAmbient;
		f.set( [ s.dir.x, s.dir.y, s.dir.z, s.angular, s.color.r, s.color.g, s.color.b, this.exposure, a.r, a.g, a.b, t.scale ], 152 );
		f.set( [ this.field.originX, this.field.originZ, this.field.size, this.field.res ], 164 );
		this.u32.set( [ this.lights.count, this.capsules.count, t.frame, this.debugView ], 168 );
		const [ A, B ] = this.fighterAura;
		f.set( [ A.pos.x, A.pos.y, A.pos.z, A.level, B.pos.x, B.pos.y, B.pos.z, B.level ], 172 );
		f.set( [ Math.tan( cam.fov * Math.PI / 360 ), cam.aspect, t.realDt, this.quality.tier ], 180 );
		const g = this.gpu;
		g.write( this.frameBuffer, this.f32 );
		if ( this.lights.count ) g.queue.writeBuffer( this.lightBuffer, 0, this.lights.data.buffer, 0, this.lights.count * 48 );
		if ( this.capsules.count ) g.queue.writeBuffer( this.capsuleBuffer, 0, this.capsules.data.buffer, 0, this.capsules.count * 80 );

		const u = this.u, e = cam.matrixWorld.elements;
		u.time.value = t.game; u.dt.value = t.dt; u.realTime.value = t.real; u.frame.value = t.frame;
		u.camPos.value.copy( p ); u.camRight.value.set( e[ 0 ], e[ 1 ], e[ 2 ] ); u.camUp.value.set( e[ 4 ], e[ 5 ], e[ 6 ] ); u.camFwd.value.set( - e[ 8 ], - e[ 9 ], - e[ 10 ] );
		u.viewProj.value.copy( m.vp ); u.viewProjNJ.value.copy( m.vpNJ ); u.prevViewProjNJ.value.copy( m.prev );
		u.res.value.set( this.width, this.height, 1 / this.width, 1 / this.height );
		u.sunDir.value.copy( s.dir ); u.sunColor.value.copy( s.color ); u.skyAmbient.value.copy( a );

		this._j = [ jx, jy ];
		m.next = m.vpNJ.clone(); m.nextCam = p.clone();

	}

	_run( phase ) { for ( const p of this.passes[ phase ] ) if ( p.enabled ) p.fn( this.gpu, this ); }
	_runIn( phase, pass ) { for ( const p of this.passes[ phase ] ) if ( p.enabled ) p.fn( pass, this ); }
	_active( phase ) { return this.passes[ phase ].some( ( p ) => p.enabled ); }

	_three( label, scene, rt, clear ) {

		this.gpu.flush();
		this._label = label;
		const r = this.renderer;
		r.autoClear = clear;
		r.setRenderTarget( rt );
		r.render( scene, this.camera );

	}

	/** One frame. `update(realDt)` advances the CPU side of all modules first (see main.js). */
	frame( realDt, update ) {

		const t0 = performance.now(), { gpu, time: t } = this;
		this.resize();
		t.realDt = Math.min( realDt, 1 / 15 );
		t.real += t.realDt;
		t.frame ++;
		update?.( t.realDt );              // gameplay sets time.scale and time.dt in here
		this.lights.update( t.dt, t.game );
		this.capsules.update( t.dt );
		this._uploadFrame();
		gpu.timer.beginFrame();

		this._run( 'sim' );
		this._run( 'shadow' );
		this._run( 'gi' );
		this.casters.dirty.length = 0;

		this._three( 'gbuffer', this.scene, this.gbufRT, true );
		if ( this._active( 'gbuffer' ) ) gpu.render( 'gbuffer.raw', {
			colorAttachments: [ 'gAlbedo', 'gNormal', 'gEmissive', 'gMotion' ].map( ( k ) => ( { view: this.views[ k ], loadOp: 'load', storeOp: 'store' } ) ),
			depthStencilAttachment: { view: this.views.depth, depthLoadOp: 'load', depthStoreOp: 'store' }
		}, ( p ) => this._runIn( 'gbuffer', p ) );

		this.lighting.linearize();         // linDepth
		this._run( 'screen' );             // SSGI, contact shadows...
		this.lighting.encode();            // lit HDR image
		gpu.render( 'backdrop', {
			colorAttachments: [ { view: this.views.hdr, loadOp: 'load', storeOp: 'store' } ],
			depthStencilAttachment: { view: this.views.depth, depthReadOnly: true }
		}, ( p ) => this._runIn( 'backdrop', p ) );

		if ( this.fxScene.children.length ) this._three( 'fx', this.fxScene, this.hdrRT, false );
		if ( this._active( 'transparent' ) ) gpu.render( 'transparent', {
			colorAttachments: [ { view: this.views.hdr, loadOp: 'load', storeOp: 'store' } ],
			depthStencilAttachment: { view: this.views.depth, depthReadOnly: true }
		}, ( p ) => this._runIn( 'transparent', p ) );

		if ( this.distortScene.children.length ) {

			this.renderer.setClearColor( 0x000000, 0 );
			this._three( 'distortion', this.distortScene, this.distortRT, true );

		} else gpu.render( 'distortion.clear', { colorAttachments: [ { view: this.views.distortion, loadOp: 'clear', storeOp: 'store', clearValue: [ 0, 0, 0, 0 ] } ] }, () => {} );
		if ( this._active( 'distortion' ) ) gpu.render( 'distortion', { colorAttachments: [ { view: this.views.distortion, loadOp: 'load', storeOp: 'store' } ] }, ( p ) => this._runIn( 'distortion', p ) );

		this.post.encode( gpu, this.gpu.ctx.getCurrentTexture().createView() );
		const done = gpu.timer.resolve( gpu.enc );
		gpu.flush();
		done();

		const m = this._m;
		m.prev.copy( m.next ); m.prevCam.copy( m.nextCam );
		this.resetHistory = false;
		const cpu = performance.now() - t0;
		const P = this.perf;
		P.cpu = P.cpu * 0.92 + cpu * 0.08;
		P.gpu = gpu.timer.smoothTotal ?? 0;
		P.passes = gpu.timer.smooth;

	}

}
