// Virtual shadow map for the sun: sparse pages over a 6 level clipmap, marked, allocated, culled and drawn on the GPU,
// cached across frames. See shared.wgsl for the address space. Frame order (all in the 'screen' phase, after linDepth,
// so this frame's depth drives this frame's pages):
//   mark -> age cache -> allocate (free, then least recently used) -> redraw list -> cull casters -> draw static, draw dynamic
import * as THREE from 'three/webgpu';
import { STAGE } from '../../core/gpu.js';
import { registerChunk } from '../../core/chunks.js';
import { createVolumetric } from './volumetric.js';
import sharedCode from './shared.wgsl?raw';
import sampleCode from './sample.wgsl?raw';
import markCode from './mark.wgsl?raw';
import allocCode from './alloc.wgsl?raw';
import cullCode from './cull.wgsl?raw';
import terrainCode from './terrain.wgsl?raw';
import rasterCode from './raster.wgsl?raw';

const LEVELS = 6, SLOTS = 6144, NS = 2048, ND = 768, MAXR = 2048, MAX_CASTERS = 192, MAX_DIRTY = 64;
const VIS = 1 << 20;                  // (instance, page) pairs, shared by all casters
const UNIFORM_FLOATS = 28 + LEVELS * 4 + MAX_DIRTY * 4;
const ARGS = 16 + MAX_CASTERS * 5;   // u32: reset quad, terrain draw, bounds dispatch, one indexed draw per caster
const WORK_HEADER = ( 16 + SLOTS * 2 ) * 4;
const Z_TOP = 150, Z_RANGE = 300;    // light-space depth covered, fixed so cached pages never go stale when the camera moves
const BUDGET = 160;                  // static pages refreshed per frame outside of camera cuts

export async function createVSM( engine ) {

	const { gpu } = engine, { device } = gpu;
	registerChunk( 'vsm_shared', sharedCode );
	const wgsl = ( g ) => sampleCode.replaceAll( '$G', String( g ) );
	registerChunk( 'vsm', wgsl( 1 ) ); // for our own fog march; lighting.build() re-registers it with its group

	const stats = { resident: 0, requested: 0, rendered: 0, pending: 0, dynamic: 0, failed: 0, cachedPercent: 0, dynamicOverflow: 0, levels: LEVELS, physical: NS };

	// ---- resources
	const atlasStatic = gpu.texture( 'vsm.static', { size: [ 64 * 128, 32 * 128 ], format: 'depth32float', usage: 'sampled+render' } );
	const atlasDyn = gpu.texture( 'vsm.dynamic', { size: [ 32 * 128, 24 * 128 ], format: 'depth32float', usage: 'sampled+render' } );
	const viewStatic = atlasStatic.createView(), viewDyn = atlasDyn.createView();
	const uni = new ArrayBuffer( UNIFORM_FLOATS * 4 ), uf = new Float32Array( uni ), ui = new Int32Array( uni ), uu = new Uint32Array( uni );
	const ubo = gpu.buffer( 'vsm.u', uni.byteLength, 'uniform' );
	const table = gpu.buffer( 'vsm.table', SLOTS * 4 );
	const BOUNDS_AT = WORK_HEADER + NS * 5 * 4;
	const work = gpu.buffer( 'vsm.work', BOUNDS_AT + MAX_CASTERS * 16 );
	const pagesInit = new Int32Array( NS * 8 );
	for ( let i = 0; i < NS; i ++ ) pagesInit[ i * 8 + 2 ] = - 1;
	const pages = gpu.buffer( 'vsm.pages', pagesInit );
	const slots = gpu.buffer( 'vsm.slots', SLOTS * 16 );
	const pageList = gpu.buffer( 'vsm.pageList', ( MAXR + ND ) * 32 );
	const args = gpu.buffer( 'vsm.args', ARGS * 4, 'storage+indirect' );
	const visible = gpu.buffer( 'vsm.visible', VIS * 8 );
	const tiles = gpu.buffer( 'vsm.tiles', 64 * 64 * 8 );
	const dummy = gpu.buffer( 'vsm.dummy', 48 );
	const argsData = new Uint32Array( ARGS );

	// terrain patch topology: 25 x 65 vertices per page
	const grid = new Uint32Array( 24 * 64 * 6 );
	for ( let y = 0, k = 0; y < 64; y ++ ) for ( let x = 0; x < 24; x ++ ) {

		const a = y * 25 + x;
		grid.set( [ a, a + 1, a + 25, a + 25, a + 1, a + 26 ], k ); k += 6;

	}

	const gridBuf = gpu.buffer( 'vsm.grid', grid, 'index' );

	// ---- consumer bind group
	const bgl = gpu.bgl( 'vsm.sample', [ 'uniform', 'read', 'depth', 'depth', 'csampler' ], STAGE.ALL );
	const bindGroup = gpu.bindGroup( 'vsm.sample', bgl, [ ubo, table, viewStatic, viewDyn, gpu.samplers.compare ] );

	// ---- pipelines
	const markBGL = gpu.bgl( 'vsm.mark', [ 'uniform', 'rw', 'ftex' ] );
	const allocBGL = gpu.bgl( 'vsm.alloc', [ 'uniform', 'rw', 'rw', 'rw', 'rw', 'rw' ] );
	const allocArgsBGL = gpu.bgl( 'vsm.alloc.args', [ 'rw' ] );
	const cullBGL = gpu.bgl( 'vsm.cull', [ 'uniform', 'rw', 'rw', 'rw', 'rw' ] );
	const casterCullBGL = gpu.bgl( 'vsm.cull.caster', [ 'uniform', 'read' ] );
	const terrBGL = gpu.bgl( 'vsm.terrain', [ 'uniform', 'rw', 'rw' ] );
	const rasterBGL = gpu.bgl( 'vsm.raster', [ 'uniform', 'read', 'read' ], STAGE.VERTEX );
	const casterBGL = gpu.bgl( 'vsm.raster.caster', [ 'uniform', 'read', 'read' ], STAGE.VERTEX );

	const clipFeature = gpu.features.has( 'clip-distances' );
	const rasterSource = clipFeature
		? 'enable clip_distances;\n' + rasterCode.replaceAll( '//CLIP ', '' )
		: rasterCode.replaceAll( '//DISCARD ', '' );
	const rasterModule = gpu.module( 'vsm.raster', rasterSource );
	const depthState = { write: true, compare: 'less' };
	const raster = ( vs, layouts, dyn, extra = {} ) => gpu.renderPipeline( 'vsm.' + vs, rasterModule, layouts, {
		vs, fs: clipFeature || vs === 'vsReset' ? null : 'fs', targets: [], depth: depthState, constants: { DYN: dyn ? 1 : 0 }, ...extra
	} );

	const P = {};
	const jobs = [];
	const compute = ( key, code, layouts, entry, constants ) => jobs.push( gpu.computePipeline( 'vsm.' + key, code, layouts, { entry, constants } ).then( ( p ) => { P[ key ] = p; } ) );
	const markModule = gpu.module( 'vsm.mark', markCode ), allocModule = gpu.module( 'vsm.alloc', allocCode );
	const cullModule = gpu.module( 'vsm.cull', cullCode ), terrModule = gpu.module( 'vsm.terrain', terrainCode );
	for ( const e of [ 'pixels', 'rays', 'coarse' ] ) compute( e, markModule, [ markBGL ], e );
	compute( 'age', allocModule, [ allocBGL ], 'age' );
	compute( 'publish', allocModule, [ allocBGL ], 'publish' );
	compute( 'finalize', allocModule, [ allocBGL, allocArgsBGL ], 'finalize' );
	for ( let l = 0; l < LEVELS; l ++ ) {

		compute( 'alloc' + l, allocModule, [ allocBGL ], 'alloc', { LEVEL: l } );
		compute( 'build' + l, allocModule, [ allocBGL ], 'build', { LEVEL: l } );

	}

	[ 'cullMark', 'cullStatic', 'cullDyn' ].forEach( ( k, i ) => compute( k, cullModule, [ cullBGL, casterCullBGL ], 'main', { MODE: i } ) );
	compute( 'skinBounds', cullModule, [ cullBGL, casterCullBGL ], 'reduce' );
	compute( 'reduce', terrModule, [ terrBGL ], 'reduce' );
	compute( 'bounds', terrModule, [ terrBGL ], 'bounds' );
	jobs.push(
		raster( 'vsReset', [ rasterBGL ], false, { depth: { write: true, compare: 'always' } } ).then( ( p ) => { P.reset = p; } ),
		raster( 'vsTerrain', [ rasterBGL ], false ).then( ( p ) => { P.terrain = p; } ),
		raster( 'vsMesh', [ rasterBGL, casterBGL ], false ).then( ( p ) => { P.meshStatic = p; } ),
		raster( 'vsMesh', [ rasterBGL, casterBGL ], true ).then( ( p ) => { P.meshDyn = p; } )
	);
	await Promise.all( jobs );

	const markBG = {};
	engine.onResize( () => { markBG.bg = gpu.bindGroup( 'vsm.mark', markBGL, [ ubo, work, engine.tex.linDepth ] ); } );
	const allocBG = gpu.bindGroup( 'vsm.alloc', allocBGL, [ ubo, work, pages, slots, pageList, table ] );
	const allocArgsBG = gpu.bindGroup( 'vsm.alloc.args', allocArgsBGL, [ args ] );
	const cullBG = gpu.bindGroup( 'vsm.cull', cullBGL, [ ubo, work, slots, args, visible ] );
	const terrBG = gpu.bindGroup( 'vsm.terrain', terrBGL, [ ubo, pageList, tiles ] );
	const rasterBG = gpu.bindGroup( 'vsm.raster', rasterBGL, [ ubo, pageList, visible ] );

	// ---- casters ---------------------------------------------------------------------------------
	let entries = [], version = - 1;
	const known = new Map();           // caster -> entry, so a registry change does not invalidate everything
	const dirty = [];                  // world spheres waiting to be sent to the GPU: [x, y, z, r, ...]
	let dropAll = true;
	const addDirty = ( x, y, z, r ) => dirty.push( x, y, z, r );

	function usable( c ) {

		const ok = c.positions && ( c.positions.usage & GPUBufferUsage.STORAGE ) && c.indices && ( c.indices.usage & GPUBufferUsage.INDEX ) && c.indexCount > 0 && c.center && ( ! c.instances || ( c.instances.usage & GPUBufferUsage.STORAGE ) );
		if ( ! ok ) console.warn( `vsm: caster "${ c.name }" skipped (positions and instances need STORAGE usage, indices INDEX usage)` );
		return ok;

	}

	function pagesTouched( r ) {

		let n = 0;
		for ( let l = 0; l < LEVELS; l ++ ) n += Math.min( 32, Math.ceil( 2 * r / ( 0.25 * 2 ** l ) ) + 1 ) ** 2;
		return Math.min( MAXR, n );

	}

	function rebuild() {

		version = engine.casters.version;
		const list = engine.casters.list;
		for ( const [ c, e ] of known ) if ( ! list.includes( c ) ) {

			if ( ! c.dynamic ) addDirty( e.state[ 0 ], e.state[ 1 ], e.state[ 2 ], e.state[ 3 ] );
			e.ubo.destroy(); known.delete( c );

		}

		entries = [];
		let base = 0;
		for ( const c of list ) {

			if ( entries.length >= MAX_CASTERS ) break;
			let e = known.get( c );
			if ( ! e ) {

				if ( ! usable( c ) ) continue;
				const buf = new ArrayBuffer( 96 );
				e = { c, ubo: gpu.buffer( 'vsm.caster', 96, 'uniform' ), f: new Float32Array( buf ), u: new Uint32Array( buf ), state: new Float32Array( 20 ), first: true, count: 0 };
				e.cullBG = gpu.bindGroup( 'vsm.cull.caster', casterCullBGL, [ e.ubo, c.instances ?? dummy ] );
				e.drawBG = gpu.bindGroup( 'vsm.raster.caster', casterBGL, [ e.ubo, c.positions, c.instances ?? dummy ] );
				e.verts = c.dynamic && ! c.instances ? Math.floor( c.positions.size / 16 ) : 0;
				if ( e.verts ) e.boundsBG = gpu.bindGroup( 'vsm.cull.bounds', casterCullBGL, [ e.ubo, c.positions ] );
				known.set( c, e );

			}

			e.max = c.instances ? Math.floor( c.instances.size / 48 ) : 1;
			e.cap = c.instances ? Math.min( 65536, Math.max( MAXR * Math.min( e.max, 4 ), e.max * 12 ) ) : pagesTouched( c.radius * 1.3 + 0.1 );
			if ( base + e.cap > VIS ) { console.warn( `vsm: visible list full, caster "${ c.name }" skipped` ); continue; }
			e.base = base; base += e.cap;
			entries.push( e );

		}

	}

	const IDENTITY = new THREE.Matrix4();

	// every non-instanced caster is culled by one dispatch per class (a dispatch per caster costs more than the culling)
	const batch = () => {

		const data = new Float32Array( MAX_CASTERS * 8 ), head = new Uint32Array( 24 );
		const buf = gpu.buffer( 'vsm.singles', data.byteLength ), ubo = gpu.buffer( 'vsm.singles.u', 96, 'uniform' );
		return { data, u: new Uint32Array( data.buffer ), head, buf, ubo, n: 0, bg: gpu.bindGroup( 'vsm.singles', casterCullBGL, [ ubo, buf ] ) };

	};

	const singles = [ batch(), batch() ]; // static, dynamic

	function updateCasters() {

		if ( engine.casters.version !== version ) rebuild();
		singles[ 0 ].n = singles[ 1 ].n = 0;
		for ( let i = 0; i < entries.length; i ++ ) {

			const e = entries[ i ], c = e.c, m = ( c.matrix ?? IDENTITY ).elements, s = e.state;
			const on = c.visible !== false;
			let n = 1;
			if ( c.instances ) {

				n = typeof c.instanceCount === 'function' ? c.instanceCount() : typeof c.instanceCount === 'number' ? c.instanceCount : e.max;
				n = Math.max( 0, Math.min( e.max, n | 0 ) );

			}

			if ( ! on ) n = 0;
			e.count = n;

			// static casters that moved, appeared or vanished leave stale pages behind
			if ( ! c.dynamic ) {

				let changed = e.first || s[ 0 ] !== Math.fround( c.center.x ) || s[ 1 ] !== Math.fround( c.center.y ) || s[ 2 ] !== Math.fround( c.center.z ) || s[ 3 ] !== Math.fround( c.radius ) || s[ 4 ] !== n;
				for ( let k = 0; k < 15 && ! changed; k ++ ) changed = s[ 5 + k ] !== Math.fround( m[ k ] );
				if ( changed ) {

					if ( ! e.first ) addDirty( s[ 0 ], s[ 1 ], s[ 2 ], s[ 3 ] );
					addDirty( c.center.x, c.center.y, c.center.z, c.radius );

				}

			}

			s[ 0 ] = c.center.x; s[ 1 ] = c.center.y; s[ 2 ] = c.center.z; s[ 3 ] = c.radius; s[ 4 ] = n;
			for ( let k = 0; k < 15; k ++ ) s[ 5 + k ] = m[ k ];
			e.first = false;

			const f = e.f, u = e.u;
			f[ 0 ] = m[ 0 ]; f[ 1 ] = m[ 4 ]; f[ 2 ] = m[ 8 ]; f[ 3 ] = m[ 12 ];
			f[ 4 ] = m[ 1 ]; f[ 5 ] = m[ 5 ]; f[ 6 ] = m[ 9 ]; f[ 7 ] = m[ 13 ];
			f[ 8 ] = m[ 2 ]; f[ 9 ] = m[ 6 ]; f[ 10 ] = m[ 10 ]; f[ 11 ] = m[ 14 ];
			f[ 12 ] = c.center.x; f[ 13 ] = c.center.y; f[ 14 ] = c.center.z; f[ 15 ] = c.radius;
			u[ 16 ] = e.base; u[ 17 ] = e.cap; u[ 18 ] = e.verts && n ? e.verts : n; u[ 19 ] = c.instances ? 1 : 0;
			u[ 22 ] = i;
			f[ 20 ] = c.instanceRadius ?? 1; u[ 21 ] = 16 + i * 5;
			gpu.write( e.ubo, f );
			// an instance count that only the GPU knows
			if ( on && c.instances && c.instanceCount instanceof GPUBuffer ) gpu.enc.copyBufferToBuffer( c.instanceCount, 0, e.ubo, 72, 4 );
			argsData[ 16 + i * 5 ] = c.indexCount; argsData[ 16 + i * 5 + 1 ] = 0; argsData[ 16 + i * 5 + 2 ] = c.indexOffset ?? 0;

			if ( ! c.instances && n ) {

				const b = singles[ c.dynamic ? 1 : 0 ], o = b.n ++ * 8;
				b.data[ o ] = c.center.x; b.data[ o + 1 ] = c.center.y; b.data[ o + 2 ] = c.center.z; b.data[ o + 3 ] = c.radius;
				b.u[ o + 4 ] = e.base; b.u[ o + 5 ] = e.cap; b.u[ o + 6 ] = 16 + i * 5; b.u[ o + 7 ] = e.verts ? i + 1 : 0;

			}

		}

		for ( const b of singles ) if ( b.n ) {

			b.head[ 18 ] = b.n; b.head[ 19 ] = 2;
			gpu.write( b.ubo, b.head );
			gpu.write( b.buf, b.data.subarray( 0, b.n * 8 ) );

		}

	}

	const cullBatch = ( p, b ) => { if ( b.n ) { p.setBindGroup( 2, b.bg ); p.dispatchWorkgroups( Math.ceil( b.n / 64 ) ); } };
	const cullInstanced = ( p, e ) => { p.setBindGroup( 2, e.cullBG ); p.dispatchWorkgroups( Math.ceil( e.count / 64 ) ); };

	// ---- per frame -------------------------------------------------------------------------------
	const S = new THREE.Vector3(), R = new THREE.Vector3(), U = new THREE.Vector3(), lastSun = new THREE.Vector3(), camPos = new THREE.Vector3(), UP = new THREE.Vector3( 0, 1, 0 );
	let frameNo = 1000, wasOn = true, cutFrames = 3, heightDirty = true;

	// dirty spheres are cleared by the engine after the gi phase, so take them now
	engine.addPass( 'shadow', 'vsm.collect', () => {

		for ( const d of engine.casters.dirty ) { addDirty( d.x, d.y, d.z, d.r ); heightDirty = true; }

	} );

	function writeUniforms( on ) {

		const cam = engine.camera;
		camPos.setFromMatrixPosition( cam.matrixWorld );
		S.copy( engine.sun.dir ).normalize();
		R.crossVectors( UP, S ).normalize();
		if ( R.lengthSq() < 0.5 ) R.set( 1, 0, 0 );
		U.crossVectors( S, R ).normalize();
		if ( lastSun.distanceToSquared( S ) > 1e-8 ) { lastSun.copy( S ); dropAll = true; }

		const cx = camPos.dot( R ), cy = camPos.dot( U );
		const pixel = 2 * Math.tan( cam.fov * Math.PI / 360 ) / ( cam.zoom || 1 ) / engine.height;
		uf.set( [ R.x, R.y, R.z, Z_TOP, U.x, U.y, U.z, Z_RANGE, S.x, S.y, S.z, pixel, cx, cy, on ? 1 : 0, 1.0 ], 0 );
		// penumbra spread: the sun's disc, widened a little so contact hardening reads at fighting-game distances
		uf.set( [ camPos.x, camPos.y, camPos.z, Math.tan( engine.sun.angular ) * 1.35 ], 16 );
		if ( engine.resetHistory ) cutFrames = 2;
		const budget = cutFrames > 0 ? MAXR : BUDGET;
		if ( cutFrames > 0 && on ) cutFrames --;

		for ( let l = 0; l < LEVELS; l ++ ) {

			const ps = 0.25 * 2 ** l;
			ui[ 28 + l * 4 ] = Math.floor( cx / ps ) - 16;
			ui[ 28 + l * 4 + 1 ] = Math.floor( cy / ps ) - 16;

		}

		// more changes than fit: fold the rest into one sphere around them
		let n = dirty.length / 4;
		const base = 28 + LEVELS * 4;
		if ( n > MAX_DIRTY ) {

			let x = 0, y = 0, z = 0;
			const from = ( MAX_DIRTY - 1 ) * 4, k = n - MAX_DIRTY + 1;
			for ( let i = from; i < dirty.length; i += 4 ) { x += dirty[ i ] / k; y += dirty[ i + 1 ] / k; z += dirty[ i + 2 ] / k; }
			let r = 0;
			for ( let i = from; i < dirty.length; i += 4 ) r = Math.max( r, Math.hypot( dirty[ i ] - x, dirty[ i + 1 ] - y, dirty[ i + 2 ] - z ) + dirty[ i + 3 ] );
			dirty.length = from; dirty.push( x, y, z, r ); n = MAX_DIRTY;

		}

		for ( let i = 0; i < n; i ++ ) {

			const x = dirty[ i * 4 ], y = dirty[ i * 4 + 1 ], z = dirty[ i * 4 + 2 ], o = base + i * 4;
			uf[ o ] = x * R.x + y * R.y + z * R.z; uf[ o + 1 ] = x * U.x + y * U.y + z * U.z; uf[ o + 2 ] = dirty[ i * 4 + 3 ] + 0.02; uf[ o + 3 ] = 0;

		}

		uu[ 24 ] = frameNo; uu[ 25 ] = budget; uu[ 26 ] = n; uu[ 27 ] = dropAll ? 1 : 0;
		gpu.write( ubo, uf );

	}

	// ---- stats readback
	const readbacks = [ 0, 1, 2 ].map( () => gpu.buffer( 'vsm.stats', 64, 'read' ) );
	const free = readbacks.slice();
	function readStats() {

		const rb = free.pop();
		if ( ! rb ) return;
		gpu.enc.copyBufferToBuffer( work, 0, rb, 0, 64 );
		// the engine submits this encoder later in the frame; map once that has happened
		setTimeout( () => rb.mapAsync( GPUMapMode.READ ).then( () => {

			const c = new Uint32Array( rb.getMappedRange() );
			stats.resident = c[ 8 ]; stats.requested = c[ 9 ]; stats.pending = c[ 10 ]; stats.failed = c[ 11 ];
			stats.rendered = Math.max( 0, Math.min( c[ 6 ], MAXR ) - c[ 10 ] );
			stats.dynamic = Math.min( c[ 7 ], ND );
			stats.dynamicOverflow = Math.max( 0, c[ 7 ] - ND );
			stats.cachedPercent = c[ 9 ] ? Math.round( 1000 * ( 1 - Math.min( 1, stats.rendered / c[ 9 ] ) ) ) / 10 : 100;
			rb.unmap();
			free.push( rb );

		} ).catch( () => {} ), 0 );

	}

	engine.addPass( 'screen', 'vsm.pages', () => {

		const on = engine.toggles.vsm;
		if ( ! on ) {

			if ( wasOn ) { writeUniforms( false ); wasOn = false; }
			dirty.length = 0;
			return;

		}

		if ( ! wasOn ) { wasOn = true; dropAll = true; heightDirty = true; cutFrames = 2; }
		frameNo ++;
		argsData.fill( 0 );
		argsData[ 0 ] = 6;
		argsData[ 4 ] = grid.length;
		argsData[ 13 ] = 1; argsData[ 14 ] = 1;
		updateCasters();
		writeUniforms( true );
		gpu.write( args, argsData );
		dirty.length = 0; dropAll = false;

		gpu.enc.clearBuffer( work, 0, WORK_HEADER );
		gpu.enc.clearBuffer( work, BOUNDS_AT, MAX_CASTERS * 16 );
		let anyDynamic = false;
		gpu.compute( 'vsm.pages', ( p ) => {

			const run = ( pipe, x, y = 1 ) => { p.setPipeline( pipe ); p.dispatchWorkgroups( x, y ); };
			if ( heightDirty ) { p.setBindGroup( 1, terrBG ); run( P.reduce, 8, 8 ); heightDirty = false; }

			p.setBindGroup( 1, markBG.bg );
			run( P.pixels, Math.ceil( engine.width / 32 ), Math.ceil( engine.height / 32 ) );
			run( P.rays, 6, 4 );
			run( P.coarse, 2, 2 );

			p.setBindGroup( 1, cullBG );
			p.setPipeline( P.skinBounds );
			for ( const e of entries ) if ( e.verts && e.count ) { p.setBindGroup( 2, e.boundsBG ); p.dispatchWorkgroups( Math.ceil( e.verts / 64 ) ); }
			p.setPipeline( P.cullMark );
			cullBatch( p, singles[ 1 ] );
			anyDynamic = singles[ 1 ].n > 0;
			for ( const e of entries ) if ( e.c.dynamic && e.count && e.c.instances ) { anyDynamic = true; cullInstanced( p, e ); }

			p.setBindGroup( 1, allocBG );
			run( P.age, NS / 64 );
			for ( let l = LEVELS - 1; l >= 0; l -- ) run( P[ 'alloc' + l ], 16 );
			for ( let l = LEVELS - 1; l >= 0; l -- ) run( P[ 'build' + l ], 16 );
			run( P.publish, SLOTS / 64 );
			p.setBindGroup( 2, allocArgsBG );
			run( P.finalize, 1 );

			p.setBindGroup( 1, terrBG );
			p.setPipeline( P.bounds );
			p.dispatchWorkgroupsIndirect( args, 48 );

			p.setBindGroup( 1, cullBG );
			for ( let dyn = 0; dyn < 2; dyn ++ ) {

				p.setPipeline( dyn ? P.cullDyn : P.cullStatic );
				cullBatch( p, singles[ dyn ] );
				for ( const e of entries ) if ( e.count && e.c.instances && !! e.c.dynamic === !! dyn ) cullInstanced( p, e );

			}

		} );

		const drawCasters = ( p, dyn ) => {

			p.setPipeline( dyn ? P.meshDyn : P.meshStatic );
			for ( let i = 0; i < entries.length; i ++ ) {

				const e = entries[ i ];
				if ( ! e.count || !! e.c.dynamic !== dyn ) continue;
				p.setBindGroup( 2, e.drawBG );
				p.setIndexBuffer( e.c.indices, 'uint32' );
				p.drawIndexedIndirect( args, ( 16 + i * 5 ) * 4 );

			}

		};

		gpu.render( 'vsm.static', { colorAttachments: [], depthStencilAttachment: { view: viewStatic, depthLoadOp: 'load', depthStoreOp: 'store' } }, ( p ) => {

			p.setBindGroup( 1, rasterBG );
			p.setPipeline( P.reset );
			p.drawIndirect( args, 0 );
			p.setPipeline( P.terrain );
			p.setIndexBuffer( gridBuf, 'uint32' );
			p.drawIndexedIndirect( args, 16 );
			drawCasters( p, false );

		} );

		if ( anyDynamic ) gpu.render( 'vsm.dynamic', { colorAttachments: [], depthStencilAttachment: { view: viewDyn, depthLoadOp: 'clear', depthStoreOp: 'store', depthClearValue: 1 } }, ( p ) => {

			p.setBindGroup( 1, rasterBG );
			drawCasters( p, true );

		} );

		readStats();

	}, - 100 );

	const vsm = { bgl, bindGroup, wgsl, stats };
	await createVolumetric( engine, vsm );
	if ( new URLSearchParams( location.search ).has( 'vsmtest' ) ) ( await import( './testscene.js' ) ).createTestScene( engine );
	return vsm;

}
