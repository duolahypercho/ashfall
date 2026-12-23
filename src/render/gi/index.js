// Global illumination: DDGI probes (world space) plus visibility-bitmask SSGI/AO (half resolution screen space).
import { STAGE } from '../../core/gpu.js';
import { NX, NY, NZ, ORIGIN, SPACING } from './grid.js';
import { createProbes } from './probes.js';
import { createScreen } from './screen.js';
import { createTestScene } from './testScene.js';
import consumerCode from './wgsl/consumer.wgsl?raw';

const PARAM_FLOATS = 16 + 32 + 32 + 4;
const clamp01 = ( x ) => Math.min( 1, Math.max( 0, x ) );

export async function createGI( engine ) {

	const { gpu } = engine;
	const data = new ArrayBuffer( PARAM_FLOATS * 4 ), f32 = new Float32Array( data ), u32 = new Uint32Array( data );
	const params = gpu.buffer( 'gi.params', data.byteLength, 'uniform' );
	const useData = new Float32Array( 16 );
	const use = gpu.buffer( 'gi.use', useData.byteLength, 'uniform' );

	const probes = await createProbes( engine, params );
	const screen = await createScreen( engine, params, probes );

	const bgl = gpu.bgl( 'gi.consumer', [ 'uniform', 'tex', 'ftex', 'tex3d', 'tex3d', 'tex3d' ], STAGE.ALL );
	let groups;
	engine.onResize( ( w, h ) => {

		screen.resize( w, h );
		groups = [ 0, 1 ].map( ( i ) => gpu.bindGroup( 'gi.consumer', bgl, [ use, screen.out, screen.geom[ i ], ...probes.sh ] ) );

	} );

	// ---- reaction to sudden light changes: flashes here last 100 ms, far shorter than the calm hysteresis ----
	const watch = { power: 0, x: 0, y: 0, z: 0, reaction: 0 };
	function lightState() {

		let power = 0, x = 0, y = 0, z = 0;
		const add = ( p, px, py, pz ) => { power += p; x += px * p; y += py * p; z += pz * p; };
		const L = engine.lights.data;
		for ( let i = 0, o = 0; i < engine.lights.count; i ++, o += 12 ) {

			if ( L[ o + 11 ] === 1 ) continue;
			add( ( L[ o + 8 ] * 0.21 + L[ o + 9 ] * 0.72 + L[ o + 10 ] * 0.07 ) * Math.min( L[ o + 3 ], 14 ) / 8, ( L[ o ] + L[ o + 4 ] ) / 2, ( L[ o + 1 ] + L[ o + 5 ] ) / 2, ( L[ o + 2 ] + L[ o + 6 ] ) / 2 );

		}

		const C = engine.capsules.data;
		for ( let i = 0, o = 0; i < engine.capsules.count; i ++, o += 20 ) {

			const emit = C[ o + 11 ];
			if ( emit <= 0 ) continue;
			const len = Math.hypot( C[ o + 4 ] - C[ o ], C[ o + 5 ] - C[ o + 1 ], C[ o + 6 ] - C[ o + 2 ] );
			add( emit * ( C[ o + 16 ] * 0.21 + C[ o + 17 ] * 0.72 + C[ o + 18 ] * 0.07 ) * C[ o + 3 ] * ( len + 2 * C[ o + 3 ] ) * 20, C[ o ], C[ o + 1 ], C[ o + 2 ] );

		}

		const inv = power > 0 ? 1 / power : 0;
		return { power, x: x * inv, y: y * inv, z: z * inv };

	}

	function react() {

		const s = lightState(), top = Math.max( s.power, watch.power );
		let delta = Math.abs( s.power - watch.power ) / Math.max( top, 6 );
		if ( s.power > 1 && watch.power > 1 ) delta += Math.hypot( s.x - watch.x, s.y - watch.y, s.z - watch.z ) * 0.5 * Math.min( 1, top / 20 );
		watch.reaction = Math.max( watch.reaction * 0.78, clamp01( ( delta - 0.08 ) * 2.2 ) );
		watch.power += ( s.power - watch.power ) * 0.5;
		watch.x = s.x; watch.y = s.y; watch.z = s.z;

	}

	// ---- capsules grouped by owner module so rays can skip a whole body with one sphere test ----
	function clusters() {

		let first = 0, n = 0;
		const C = engine.capsules.data;
		for ( const g of engine.capsules.groups.values() ) {

			const count = Math.min( g.count, engine.capsules.count - first );
			if ( count <= 0 ) continue;
			const c = Math.min( n, 7 ), start = n > 7 ? u32[ 48 + 28 ] : first, total = first + count - start;
			let x0 = 1e9, y0 = 1e9, z0 = 1e9, x1 = - 1e9, y1 = - 1e9, z1 = - 1e9;
			for ( let i = start; i < start + total; i ++ ) {

				const o = i * 20, r = C[ o + 3 ];
				for ( const k of [ o, o + 4 ] ) {

					x0 = Math.min( x0, C[ k ] - r ); y0 = Math.min( y0, C[ k + 1 ] - r ); z0 = Math.min( z0, C[ k + 2 ] - r );
					x1 = Math.max( x1, C[ k ] + r ); y1 = Math.max( y1, C[ k + 1 ] + r ); z1 = Math.max( z1, C[ k + 2 ] + r );

				}

			}

			f32.set( [ ( x0 + x1 ) / 2, ( y0 + y1 ) / 2, ( z0 + z1 ) / 2, Math.hypot( x1 - x0, y1 - y0, z1 - z0 ) / 2 ], 16 + c * 4 );
			u32.set( [ start, total, 0, 0 ], 48 + c * 4 );
			first += count; n ++;

		}

		return Math.min( n, 8 );

	}

	const halton = ( i, b ) => { let f = 1, r = 0; while ( i > 0 ) { f /= b; r += f * ( i % b ); i = Math.floor( i / b ); } return r; };
	let age = 0, frames = 0, wasProbes = false, wasScreen = false;
	const state = { furnace: false, forceHysteresis: null, forceSample: false };

	// Everything the two layers share is decided once per frame, here, before any GI pass is recorded.
	engine.addPass( 'gi', 'gi.probes', () => {

		const probesOn = engine.toggles.gi, ssgiOn = engine.toggles.ssgi;
		if ( probesOn && ! wasProbes ) age = 0;
		wasProbes = probesOn;
		const rebaked = probesOn && probes.bake();
		if ( rebaked ) age = 0;

		react();
		const tier = engine.quality.tier, rays = tier >= 3 ? 64 : 48;
		frames ++;
		// uniform random rotation of the ray set (Shoemake)
		const i = ( frames % 4096 ) + 1, u = halton( i, 2 ), v = halton( i, 3 ) * Math.PI * 2, w = halton( i, 5 ) * Math.PI * 2;
		const s1 = Math.sqrt( 1 - u ), s2 = Math.sqrt( u );
		f32.set( [ s1 * Math.sin( v ), s1 * Math.cos( v ), s2 * Math.sin( w ), s2 * Math.cos( w ) ], 0 );
		const reaction = watch.reaction;
		const hysteresis = state.forceHysteresis ?? ( 0.965 - 0.5 * reaction );
		const reset = engine.resetHistory || ( ssgiOn && ! wasScreen );
		wasScreen = ssgiOn;
		f32.set( [ rays, hysteresis, reaction, age ], 4 );
		f32.set( [ probesOn ? 1 : 0, ssgiOn ? 1 : 0, reset ? 1 : 0, state.furnace ? 1 : 0 ], 8 );
		f32.set( [ screen.w, screen.h, 1 / screen.w, 1 / screen.h ], 12 );
		u32.set( [ clusters(), 0, tier, 0 ], 80 );
		gpu.write( params, f32 );

		const sample = state.forceSample;                     // benchmarking the consumer alone
		useData.set( [ probesOn || sample ? 1 : 0, ssgiOn || sample ? 1 : 0, 0, 0, screen.w, screen.h, 0, 0 ], 0 );
		// uvw of the 3D textures: probe k sits at texel centre k
		useData.set( [ ORIGIN[ 0 ] - SPACING[ 0 ] / 2, ORIGIN[ 1 ] - SPACING[ 1 ] / 2, ORIGIN[ 2 ] - SPACING[ 2 ] / 2, 0, 1 / ( NX * SPACING[ 0 ] ), 1 / ( NY * SPACING[ 1 ] ), 1 / ( NZ * SPACING[ 2 ] ), 0 ], 8 );
		gpu.write( use, useData );

		if ( probesOn ) { probes.update( rays ); age ++; }

	} );

	engine.addPass( 'screen', 'gi.screen', () => {

		if ( engine.toggles.gi || engine.toggles.ssgi ) screen.run( engine.toggles.ssgi );

	} );

	if ( new URLSearchParams( location.search ).has( 'gitest' ) ) createTestScene( engine );

	return {
		bgl,
		get bindGroup() { return groups[ screen.current() ]; },
		wgsl: ( g ) => consumerCode.replaceAll( 'GI_GROUP', g ),
		stats: { probes: NX * NY * NZ, get reaction() { return watch.reaction; }, get rays() { return f32[ 4 ]; } },
		debug: { state, probes, screen }
	};

}
