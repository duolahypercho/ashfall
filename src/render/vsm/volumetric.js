// Volumetric light: quarter resolution march in 'screen' (after the shadow pages), composite in 'backdrop' order 10.
import { STAGE } from '../../core/gpu.js';
import marchCode from './volumetric.wgsl?raw';
import compositeCode from './composite.wgsl?raw';

const NOISE = 32;

export async function createVolumetric( engine, vsm ) {

	const { gpu } = engine, { device } = gpu;

	// tileable value noise for the drifting dust, built once
	const noise = gpu.texture( 'vsm.fog.noise', { size: [ NOISE, NOISE, NOISE ], format: 'rgba8unorm', dim: '3d', usage: 'sampled' } );
	const lattice = ( x, y, z, p ) => { let h = ( ( x % p ) * 374761393 + ( y % p ) * 668265263 + ( z % p ) * 2147483647 ) | 0; h = Math.imul( h ^ ( h >>> 13 ), 1274126177 ); return ( ( h ^ ( h >>> 16 ) ) >>> 0 ) / 4294967295; };
	const bytes = new Uint8Array( NOISE * NOISE * NOISE * 4 ), mix = ( a, b, t ) => a + ( b - a ) * t;
	for ( let z = 0; z < NOISE; z ++ ) for ( let y = 0; y < NOISE; y ++ ) for ( let x = 0; x < NOISE; x ++ ) {

		let v = 0, amp = 0.62;
		for ( const period of [ 4, 8 ] ) {

			const fx = x / NOISE * period, fy = y / NOISE * period, fz = z / NOISE * period, ix = fx | 0, iy = fy | 0, iz = fz | 0;
			const s = ( t ) => t * t * ( 3 - 2 * t ), u = s( fx - ix ), w = s( fy - iy ), q = s( fz - iz );
			const L = ( a, b, c ) => lattice( ix + a, iy + b, iz + c, period );
			v += amp * mix( mix( mix( L( 0, 0, 0 ), L( 1, 0, 0 ), u ), mix( L( 0, 1, 0 ), L( 1, 1, 0 ), u ), w ), mix( mix( L( 0, 0, 1 ), L( 1, 0, 1 ), u ), mix( L( 0, 1, 1 ), L( 1, 1, 1 ), u ), w ), q );
			amp = 0.38;

		}

		bytes[ ( ( z * NOISE + y ) * NOISE + x ) * 4 ] = Math.min( 255, v * 255 );

	}

	device.queue.writeTexture( { texture: noise }, bytes, { bytesPerRow: NOISE * 4, rowsPerImage: NOISE }, [ NOISE, NOISE, NOISE ] );

	const bgl = gpu.bgl( 'vsm.fog', [ 'uniform', 'ftex', 'tex3d', 'tex', 'ftex', 'store:rgba16float', 'store:r32float' ] );
	const cbgl = gpu.bgl( 'vsm.fog.composite', [ 'ftex', 'ftex', 'ftex' ], STAGE.FRAGMENT );
	const [ march, composite ] = await Promise.all( [
		gpu.computePipeline( 'vsm.fog', marchCode, [ vsm.bgl, bgl ], { entry: 'march' } ),
		gpu.renderPipeline( 'vsm.fog.composite', compositeCode, [ cbgl ], { targets: [ { format: 'rgba16float', blend: 'premul' } ], depth: { write: false, compare: 'always' } } )
	] );

	const ubo = gpu.buffer( 'vsm.fog', 48, 'uniform' );
	const data = new ArrayBuffer( 48 ), u32 = new Uint32Array( data ), f32 = new Float32Array( data );
	let tex = [], bgs, cbgs, w = 0, h = 0, flip = 0, stale = true;

	engine.onResize( ( width, height ) => {

		w = Math.ceil( width / 4 ); h = Math.ceil( height / 4 );
		for ( const t of tex ) t.destroy();
		const make = ( name, format ) => gpu.texture( name, { size: [ w, h ], format } );
		tex = [ make( 'vsm.fog.a', 'rgba16float' ), make( 'vsm.fog.b', 'rgba16float' ), make( 'vsm.fog.za', 'r32float' ), make( 'vsm.fog.zb', 'r32float' ) ];
		bgs = [ 0, 1 ].map( ( i ) => gpu.bindGroup( 'vsm.fog', bgl, [ ubo, engine.tex.linDepth, noise, tex[ 1 - i ], tex[ 3 - i ], tex[ i ], tex[ 2 + i ] ] ) );
		cbgs = [ 0, 1 ].map( ( i ) => gpu.bindGroup( 'vsm.fog.composite', cbgl, [ tex[ i ], tex[ 2 + i ], engine.tex.linDepth ] ) );
		stale = true;

	} );

	const best = [ 0, 0, 0, 0 ], score = [ 0, 0, 0, 0 ];
	/** The four lights that put the most energy into the air. */
	function pickLights() {

		let n = 0;
		const d = engine.lights.data;
		score.fill( 0 );
		for ( let i = 0; i < engine.lights.count; i ++ ) {

			const o = i * 12;
			if ( d[ o + 11 ] === 1 ) continue; // characters only
			const s = ( d[ o + 8 ] + d[ o + 9 ] + d[ o + 10 ] ) * d[ o + 3 ];
			if ( s <= score[ 3 ] ) continue;
			let k = 3;
			while ( k > 0 && s > score[ k - 1 ] ) { score[ k ] = score[ k - 1 ]; best[ k ] = best[ k - 1 ]; k --; }
			score[ k ] = s; best[ k ] = i; n = Math.min( 4, n + 1 );

		}

		return n;

	}

	let ran = false;
	engine.addPass( 'screen', 'vsm.fog', () => {

		ran = false;
		if ( ! engine.toggles.fog ) { stale = true; return; }
		const n = pickLights();
		u32.set( [ w, h, stale || engine.resetHistory ? 1 : 0, n ], 0 );
		f32.set( [ 0.0042, 2.2, 0.68, 0.14 ], 4 );
		u32.set( best, 8 );
		gpu.write( ubo, f32 );
		flip ^= 1; stale = false; ran = true;
		gpu.compute( 'vsm.fog', ( p ) => {

			p.setPipeline( march ); p.setBindGroup( 1, vsm.bindGroup ); p.setBindGroup( 2, bgs[ flip ] );
			p.dispatchWorkgroups( Math.ceil( w / 8 ), Math.ceil( h / 8 ) );

		} );

	}, 10 - 100 );

	engine.addPass( 'backdrop', 'vsm.fog.composite', ( p ) => {

		if ( ! ran || engine.debugView ) return;   // keep the debug views clean
		p.setPipeline( composite ); p.setBindGroup( 1, cbgs[ flip ] ); p.draw( 3 );

	}, 10 );

}
