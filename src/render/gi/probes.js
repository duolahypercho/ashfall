// World-space layer: the baked static volume and the DDGI probe field.
import { PROBES, MAX_RAYS, NX, NY, NZ, IRR_SIZE, DEP_SIZE, VOL_DIM } from './grid.js';
import bakeCode from './wgsl/bake.wgsl?raw';
import relocateCode from './wgsl/relocate.wgsl?raw';
import traceCode from './wgsl/trace.wgsl?raw';
import blendCode from './wgsl/blend.wgsl?raw';
import shCode from './wgsl/sh.wgsl?raw';

const PROXY_FLOATS = 24, MAX_PROXIES = 512;
const SHAPES = { box: 0, ellipsoid: 1, cylinder: 2, capsule: 3 };

export async function createProbes( engine, params ) {

	const { gpu } = engine;
	const volume = ( label ) => gpu.texture( label, { size: VOL_DIM, format: 'rgba16float', dim: '3d', usage: 'sampled+storage' } );
	const atlas = ( label, size ) => gpu.texture( label, { size, format: 'rgba16float' } );
	const vol = volume( 'gi.volume' ), emissive = volume( 'gi.emissive' );
	const irr = [ atlas( 'gi.irr0', IRR_SIZE ), atlas( 'gi.irr1', IRR_SIZE ) ];
	const dep = [ atlas( 'gi.dep0', DEP_SIZE ), atlas( 'gi.dep1', DEP_SIZE ) ];
	const sh = [ 'R', 'G', 'B' ].map( ( c ) => gpu.texture( 'gi.sh' + c, { size: [ NX, NY, NZ ], format: 'rgba16float', dim: '3d' } ) );
	const probeData = gpu.buffer( 'gi.probeData', PROBES * 16, 'storage' );
	const rays = gpu.buffer( 'gi.rays', PROBES * MAX_RAYS * 16, 'storage' );
	const proxyData = new Float32Array( MAX_PROXIES * PROXY_FLOATS );
	const proxyBuf = gpu.buffer( 'gi.proxies', proxyData.byteLength, 'storage' );
	const proxyCount = gpu.buffer( 'gi.proxyCount', 16, 'uniform' );

	const bglBake = gpu.bgl( 'gi.bake', [ 'read', 'uniform', 'store3d:rgba16float', 'store3d:rgba16float' ] );
	const bglReloc = gpu.bgl( 'gi.relocate', [ 'tex3d', 'rw' ] );
	const bglTrace = gpu.bgl( 'gi.trace', [ 'uniform', 'read', 'rw', 'tex3d', 'tex3d', 'tex', 'tex', 'tex' ] );
	const bglBlend = gpu.bgl( 'gi.blend', [ 'uniform', 'read', 'read', 'tex', 'store:rgba16float' ] );
	const bglSh = gpu.bgl( 'gi.sh', [ 'read', 'tex', 'tex', 'store3d:rgba16float', 'store3d:rgba16float', 'store3d:rgba16float' ] );

	const blendModule = gpu.module( 'gi.blend', blendCode );
	const [ pBake, pReloc, pTrace, pIrr, pDep, pSh ] = await Promise.all( [
		gpu.computePipeline( 'gi.bake', bakeCode, [ bglBake ] ),
		gpu.computePipeline( 'gi.relocate', relocateCode, [ bglReloc ] ),
		gpu.computePipeline( 'gi.trace', traceCode, [ bglTrace ] ),
		gpu.computePipeline( 'gi.irradiance', blendModule, [ bglBlend ], { entry: 'irradiance' } ),
		gpu.computePipeline( 'gi.depth', blendModule, [ bglBlend ], { entry: 'depth' } ),
		gpu.computePipeline( 'gi.sh', shCode, [ bglSh ] )
	] );

	const bgBake = gpu.bindGroup( 'gi.bake', bglBake, [ proxyBuf, proxyCount, vol, emissive ] );
	const bgReloc = gpu.bindGroup( 'gi.relocate', bglReloc, [ vol, probeData ] );
	// index = the atlas being read; the other one is written
	const bgTrace = [ 0, 1, 2, 3 ].map( ( i ) => gpu.bindGroup( 'gi.trace', bglTrace, [ params, probeData, rays, vol, emissive, irr[ i & 1 ], dep[ i >> 1 ], engine.tex.sky ] ) );
	const bgIrr = [ 0, 1 ].map( ( i ) => gpu.bindGroup( 'gi.irr', bglBlend, [ params, probeData, rays, irr[ i ], irr[ 1 - i ] ] ) );
	const bgDep = [ 0, 1 ].map( ( i ) => gpu.bindGroup( 'gi.dep', bglBlend, [ params, probeData, rays, dep[ i ], dep[ 1 - i ] ] ) );
	const bgSh = [ 0, 1 ].map( ( i ) => gpu.bindGroup( 'gi.sh', bglSh, [ probeData, irr[ i ], dep[ 0 ], ...sh ] ) );

	let version = - 1, front = 0, depthFront = 0, ticks = 0, fresh = 0;

	function packProxies() {

		const list = engine.proxies.list;
		const n = Math.min( list.length, MAX_PROXIES );
		proxyData.fill( 0 );
		for ( let i = 0; i < n; i ++ ) {

			const p = list[ i ], e = p.matrix.elements, o = i * PROXY_FLOATS;
			proxyData.set( [ e[ 12 ], e[ 13 ], e[ 14 ], SHAPES[ p.shape ] ?? 0 ], o );
			for ( let a = 0; a < 3; a ++ ) {

				const x = e[ a * 4 ], y = e[ a * 4 + 1 ], z = e[ a * 4 + 2 ], l = Math.hypot( x, y, z ) || 1;
				proxyData.set( [ x / l, y / l, z / l, l ], o + 4 + a * 4 );

			}

			proxyData.set( [ ...( p.albedo ?? [ 0.3, 0.25, 0.2 ] ), p.round ?? 0 ], o + 16 );
			proxyData.set( [ ...( p.emissive ?? [ 0, 0, 0 ] ), 0 ], o + 20 );

		}

		gpu.write( proxyBuf, proxyData );
		gpu.write( proxyCount, new Uint32Array( [ n, 0, 0, 0 ] ) );

	}

	return {
		sh, probeData, irr, dep,
		get front() { return front; },
		get depthFront() { return depthFront; },
		/** Rebakes the static scene when the proxy list changed. Returns true when it did. */
		bake() {

			if ( engine.proxies.version === version ) return false;
			version = engine.proxies.version;
			fresh = ticks;
			packProxies();
			gpu.compute( 'gi.bake', ( p ) => {

				p.setPipeline( pBake ); p.setBindGroup( 1, bgBake ); p.dispatchWorkgroups( VOL_DIM[ 0 ] / 4, VOL_DIM[ 1 ] / 4, VOL_DIM[ 2 ] / 4 );
				p.setPipeline( pReloc ); p.setBindGroup( 1, bgReloc ); p.dispatchWorkgroups( Math.ceil( PROBES / 64 ) );

			} );
			return true;

		},
		update( rayCount ) {

			gpu.compute( 'gi.trace', ( p ) => { p.setPipeline( pTrace ); p.setBindGroup( 1, bgTrace[ front + depthFront * 2 ] ); p.dispatchWorkgroups( rayCount / 16, PROBES ); } );
			gpu.compute( 'gi.blend', ( p ) => {

				p.setPipeline( pIrr ); p.setBindGroup( 1, bgIrr[ front ] ); p.dispatchWorkgroups( NX * NY, NZ );
				// the moments only see static geometry: after they settle, a slow refresh is enough for craters
				if ( ticks - fresh < 90 || ticks % 8 === 0 ) { p.setPipeline( pDep ); p.setBindGroup( 1, bgDep[ depthFront ] ); p.dispatchWorkgroups( NX * NY, NZ ); depthFront = 1 - depthFront; }
				ticks ++;
				front = 1 - front;
				p.setPipeline( pSh ); p.setBindGroup( 1, bgSh[ front ] ); p.dispatchWorkgroups( Math.ceil( PROBES / 64 ) );

			} );

		}
	};

}
