// CPU side of the dirt: collects stamps, emitters and forces for the frame, decides what needs to run, serves height queries.
import * as THREE from 'three/webgpu';
import { baseHeight } from '../../core/terrain.js';
import { createDirtGPU, RES, CELL, GRIT_RING, CLOD_RING, ROCK_RING, MAX_STAMPS, MAX_EMIT, MAX_FORCES, STRIP } from './gpu.js';

export const STAMP = { crater: 0, trench: 1, scuff: 2, blast: 3, footprint: 4 };
export const CLASS = { grit: 0, clod: 1, rock: 2 };
const SHARE = [ 0.3, 0.64, 0.06 ];                       // how a stamp's ejected volume splits over the classes
const RING = [ GRIT_RING, CLOD_RING, ROCK_RING ];
const AWAKE = 46;                                       // seconds a dug area keeps being simulated (heal time)

export async function createSim( engine ) {

	const dirt = await createDirtGPU( engine );
	const simData = new ArrayBuffer( 48 ), simU = new Uint32Array( simData ), simF = new Float32Array( simData );
	const stampData = new Float32Array( MAX_STAMPS * 16 ), forceData = new Float32Array( MAX_FORCES * 12 );
	const emitData = [ 0, 1, 2 ].map( () => new ArrayBuffer( MAX_EMIT * 80 ) );
	const emitF = emitData.map( ( d ) => new Float32Array( d ) ), emitU = emitData.map( ( d ) => new Uint32Array( d ) );

	// groundHeight: coarse copy of the lane, filled from the rest shape until the first readback arrives
	const strip = new Float32Array( STRIP.w * STRIP.h );
	const stripX = ( STRIP.col + 0.5 ) * CELL - 24, stripZ = ( STRIP.row + 0.5 ) * CELL - 24, stripStep = 2 * CELL;
	const fillStrip = () => { for ( let j = 0; j < STRIP.h; j ++ ) for ( let i = 0; i < STRIP.w; i ++ ) strip[ j * STRIP.w + i ] = baseHeight( stripX + i * stripStep, stripZ + j * stripStep ); };
	fillStrip();

	const touched = new THREE.Vector3();
	let stamps = [], emits = [ [], [], [] ], forces = [];
	const lifts = new Map();                               // key -> continuous force
	const cursor = [ 0, 0, 0 ];
	let time = 1, frameIdx = 0, needReset = true, rectUntil = 0, stripPending = 0;
	const rect = [ 0, 0, 0, 0 ];                          // world x0, z0, x1, z1 of everything that may still change

	const sim = {
		dirt, heal: 1,
		live: { grit: 0, clod: 3072, rock: 64 },
		get time() { return time; },

		/** stamp({type, x, z, radius, depth, x1?, z1?, rim, heat, damp, rate, limit}) -> index for emitters, or -1 when full */
		stamp( s ) {

			if ( stamps.length >= MAX_STAMPS ) return - 1;
			stamps.push( s );
			engine.casters.invalidate( touched.set( s.x, 0, s.z ), s.radius * 2.5 );
			return stamps.length - 1;

		},

		/** emit(CLASS.grit, {kind, pos, radius, dir, speed, end, count, stamp, heat, damp, spread}) */
		emit( cls, o ) {

			if ( emits[ cls ].length >= MAX_EMIT || o.count < 1 ) return;
			emits[ cls ].push( { ...o, pos: o.pos.clone(), dir: o.dir?.clone(), end: o.end?.clone(), count: Math.round( o.count ) } );

		},

		/** One-shot impulse: {pos, radius, strength, up, dir?} */
		force( o ) { if ( forces.length < MAX_FORCES ) forces.push( { type: o.dir ? 1 : 0, ...o, pos: o.pos.clone() } ); },

		/** Levitation that lasts until sim.unlift(key) or the duration runs out. */
		lift( key, o ) { lifts.set( key, { type: 2, strength: 0, up: 1, radius: 2.4, age: 0, duration: 30, ...o } ); },
		unlift( key ) { lifts.delete( key ); },
		lifts,

		groundHeight( x, z ) {

			const u = ( x - stripX ) / stripStep, v = ( z - stripZ ) / stripStep;
			const i = Math.floor( u ), j = Math.floor( v );
			if ( i < 0 || j < 0 || i >= STRIP.w - 1 || j >= STRIP.h - 1 ) return baseHeight( x, z );
			const fu = u - i, fv = v - j, k = j * STRIP.w + i;
			const a = strip[ k ] + ( strip[ k + 1 ] - strip[ k ] ) * fu, b = strip[ k + STRIP.w ] + ( strip[ k + STRIP.w + 1 ] - strip[ k + STRIP.w ] ) * fu;
			return a + ( b - a ) * fv;

		},

		reset() {

			needReset = true;
			stamps = []; emits = [ [], [], [] ]; forces = []; lifts.clear();
			rectUntil = 0;
			fillStrip();
			dirt.stripRead.drop();
			engine.casters.invalidate( new THREE.Vector3(), 24 );

		},

		poll() {

			dirt.stripRead.poll( ( data ) => strip.set( new Float32Array( data ) ) );
			dirt.argRead.poll( ( data ) => {

				const a = new Uint32Array( data );
				sim.live.grit = a[ 1 ] + a[ 6 ] + a[ 11 ];
				sim.live.clod = a[ 16 ] + a[ 21 ] + a[ 26 ];
				sim.live.rock = a[ 31 ] + a[ 36 ] + a[ 41 ] + a[ 46 ];
				dirt.state.clodCasters = a[ 50 ] + 300;            // margin for lumps that appear before the next readback

			} );

		},

		/** The 'sim' phase. */
		run() {

			if ( ! engine.toggles.dirt ) { stamps = []; emits = [ [], [], [] ]; forces = []; return; }
			const dt = Math.min( engine.time.dt, 1 / 30 );
			time += dt;
			frameIdx ++;
			if ( needReset ) { dirt.reset(); needReset = false; }

			// ---- forces: one-shot impulses, then the continuous lifts
			const all = forces.slice();
			for ( const [ key, l ] of lifts ) {

				l.age += dt;
				if ( l.age > l.duration ) { lifts.delete( key ); continue; }
				if ( l.follow ) l.pos = l.follow();
				l.strength = Math.min( 1, 0.3 + l.age / 0.35 );
				if ( all.length < MAX_FORCES ) all.push( l );

			}

			all.forEach( ( f, k ) => forceData.set( [ f.pos.x, f.pos.y, f.pos.z, f.radius, f.dir?.x ?? 0, f.dir?.y ?? 0, f.dir?.z ?? 0, f.strength, f.type, f.up ?? 0, 0, 0 ], k * 12 ) );
			if ( all.length ) engine.gpu.write( dirt.B.forces, forceData );

			// ---- stamps
			for ( let k = 0; k < stamps.length; k ++ ) {

				const s = stamps[ k ];
				stampData.set( [ s.x, s.z, s.radius, s.depth, s.x1 ?? s.x, s.z1 ?? s.z, STAMP[ s.type ], s.rim ?? 0.4, s.heat ?? 0, s.damp ?? 1, s.seed ?? ( ( s.x * 17.3 + s.z * 9.1 + time * 3.7 ) % 40 ), s.rate ?? 9, s.limit ?? 0.22, 0, 0, 0 ], k * 16 );
				const r = s.radius * 2.7 + 7;
				const x0 = Math.min( s.x, s.x1 ?? s.x ) - r, x1 = Math.max( s.x, s.x1 ?? s.x ) + r, z0 = Math.min( s.z, s.z1 ?? s.z ) - r, z1 = Math.max( s.z, s.z1 ?? s.z ) + r;
				if ( time > rectUntil ) { rect[ 0 ] = x0; rect[ 1 ] = z0; rect[ 2 ] = x1; rect[ 3 ] = z1; } else {

					rect[ 0 ] = Math.min( rect[ 0 ], x0 ); rect[ 1 ] = Math.min( rect[ 1 ], z0 ); rect[ 2 ] = Math.max( rect[ 2 ], x1 ); rect[ 3 ] = Math.max( rect[ 3 ], z1 );

				}

				rectUntil = time + AWAKE;

			}

			if ( stamps.length ) engine.gpu.write( dirt.B.stamps, stampData );

			// ---- emitters. Volume per grain = class share of the stamp's ejecta / grains of that class for that stamp.
			const counts = new Map();
			emits.forEach( ( list, c ) => { for ( const e of list ) if ( e.stamp >= 0 ) { const n = counts.get( e.stamp ) ?? [ 0, 0, 0 ]; n[ c ] += e.count; counts.set( e.stamp, n ); } } );
			const totals = [ 0, 0, 0 ];
			for ( let c = 0; c < 3; c ++ ) {

				const f = emitF[ c ], u = emitU[ c ];
				f.fill( 0 );
				emits[ c ].forEach( ( e, k ) => {

					const o = k * 20;
					const count = Math.min( e.count, RING[ c ] - totals[ c ] );
					let frac = 0, stamp = 255;
					const n = counts.get( e.stamp );
					if ( n && n[ c ] > 0 ) {

						const present = SHARE.reduce( ( a, s, i ) => a + ( n[ i ] > 0 ? s : 0 ), 0 );
						frac = SHARE[ c ] / present / n[ c ];
						stamp = e.stamp;

					}

					f.set( [ e.pos.x, e.pos.y, e.pos.z, e.radius ?? 0.2, e.dir?.x ?? 0, e.dir?.y ?? 0, e.dir?.z ?? 0, e.speed ?? 2, e.end?.x ?? 0, e.end?.y ?? 0, e.end?.z ?? 0, 0 ], o );
					u.set( [ totals[ c ], Math.max( 0, count ), e.kind, stamp ], o + 12 );
					f.set( [ frac, e.heat ?? 0, e.damp ?? 0.5, e.spread ?? ( ( k * 1.7 + time * 5 ) % 6 ) ], o + 16 );
					totals[ c ] += Math.max( 0, count );

				} );
				if ( totals[ c ] ) engine.gpu.write( dirt.B.emit[ c ], f );

			}

			simU.set( [ Math.floor( time * 1000 ), stamps.length, all.length ] ); simF[ 3 ] = sim.heal;
			simF[ 4 ] = dt; simU.set( [ frameIdx, cursor[ 0 ], totals[ 0 ], cursor[ 1 ], totals[ 1 ], cursor[ 2 ], totals[ 2 ] ], 5 );
			engine.gpu.write( dirt.B.sim, simU );
			const groundAwake = time < rectUntil;
			if ( groundAwake ) {

				const tx = ( w ) => Math.max( 0, Math.min( RES, Math.floor( ( w + 24 ) / CELL ) ) );
				const x = tx( rect[ 0 ] ), y = tx( rect[ 1 ] );
				if ( stamps.length ) stripPending = 1;
				const strip = dt > 0 && ( stripPending || frameIdx % 6 === 0 );
				if ( strip ) stripPending = 0;
				dirt.ground( { stamps: stamps.length, slide: dt > 0, strip, rect: [ x, y, Math.max( 1, tx( rect[ 2 ] ) - x ), Math.max( 1, tx( rect[ 3 ] ) - y ) ] } );
			}

			dirt.grains( totals, frameIdx % 10 === 0 );

			for ( let c = 0; c < 3; c ++ ) cursor[ c ] = ( cursor[ c ] + totals[ c ] ) % RING[ c ];
			stamps = []; emits = [ [], [], [] ]; forces = [];

		}
	};

	return sim;

}
