// The recipes: what a crater, a furrow, a beam trench or a levitation is made of.
import * as THREE from 'three/webgpu';
import { CLASS } from './sim.js';

const flat = ( v ) => new THREE.Vector3( v.x, 0, v.z );

export function createEffects( engine, sim ) {

	const later = [];                                     // { at, fn }: second waves
	let recent = [];                                      // craters of the last moments, so a slam plus its bounce is one hole

	const fx = {

		crater( pos, { radius = 1.4, depth = 0.2, speed = 4.8, superHit = false, heat = 0, dir = null } = {} ) {

			const now = sim.time;
			recent = recent.filter( ( c ) => now - c.at < 0.45 );
			if ( recent.some( ( c ) => Math.hypot( c.x - pos.x, c.z - pos.z ) < c.radius * 0.8 && c.radius >= radius * 0.85 ) ) return;
			recent.push( { x: pos.x, z: pos.z, radius, at: now } );

			const stamp = sim.stamp( { type: 'crater', x: pos.x, z: pos.z, radius, depth, rim: 0.68, heat, damp: 1, limit: superHit ? 0.45 : 0.22 } );
			const at = new THREE.Vector3( pos.x, 0, pos.z ), k = ( radius / 1.3 ) ** 2;
			const base = { kind: 0, pos: at, dir: dir ? flat( dir ) : null, stamp, heat, damp: 0.75 };
			// the curtain, then a faster narrow plume out of the middle
			sim.emit( CLASS.grit, { ...base, radius, speed: speed * 1.0, count: Math.min( 17000, 5200 * k ) } );
			sim.emit( CLASS.grit, { ...base, radius: radius * 0.45, speed: speed * 1.28, count: Math.min( 6000, 1600 * k ) } );
			sim.emit( CLASS.clod, { ...base, radius: radius * 0.9, speed: speed * 0.94, count: Math.min( 1500, 420 * k ) } );
			sim.emit( CLASS.clod, { ...base, radius: radius * 0.4, speed: speed * 1.14, count: Math.min( 450, 120 * k ) } );
			sim.emit( CLASS.rock, { ...base, radius: radius * 0.75, speed: speed * 0.93, count: Math.min( 36, 9 * k ) } );
			// broken crust heaped on the lip, so the rim has a silhouette from the fight camera
			sim.emit( CLASS.clod, { kind: 2, pos: at, radius: radius * 1.02, speed: 0.7, count: Math.min( 600, 190 * k ), damp: 0.55 } );
			sim.emit( CLASS.rock, { kind: 2, pos: at, radius: radius * 1.05, speed: 0.6, count: Math.min( 12, 4 * k ) } );
			sim.force( { pos: at, radius: radius * 1.7, strength: speed * 0.5, up: speed * 0.45 } );

		},

		/** Ground slam of a super: the big hole, then more debris that hangs longer and comes down late. */
		slam( pos, dir ) {

			fx.crater( pos, { radius: 2.9, depth: 0.45, speed: 6.4, superHit: true, heat: 0.7, dir } );
			const at = new THREE.Vector3( pos.x, 0, pos.z );
			later.push( { at: sim.time + 0.16, fn: () => {

				sim.emit( CLASS.rock, { kind: 0, pos: at, radius: 1.6, speed: 8.2, count: 16 } );
				sim.emit( CLASS.clod, { kind: 0, pos: at, radius: 1.4, speed: 8.6, count: 260, damp: 0.7 } );
				sim.emit( CLASS.grit, { kind: 0, pos: at, radius: 1.2, speed: 9.0, count: 5000, damp: 0.6 } );

			} } );

		},

		/** A furrow from a to b with its low fan of grit thrown backwards. */
		scuff( a, b, { width = 0.17, depth = 0.065, speed = 4.2, count = 700 } = {} ) {

			const dir = flat( b ).sub( flat( a ) );
			const len = dir.length();
			if ( len < 0.05 ) return;
			dir.divideScalar( len );
			const stamp = sim.stamp( { type: 'scuff', x: a.x, z: a.z, x1: b.x, z1: b.z, radius: width, depth, rim: 0.55, damp: 1 } );
			const back = dir.clone().negate();
			const pos = new THREE.Vector3( ( a.x + b.x ) / 2, 0, ( a.z + b.z ) / 2 );
			sim.emit( CLASS.grit, { kind: 1, pos, dir: back, radius: Math.max( width, len * 0.4 ), speed, count, stamp, spread: 0.55, damp: 0.5 } );
			sim.emit( CLASS.clod, { kind: 1, pos, dir: back, radius: Math.max( width, len * 0.4 ), speed: speed * 0.85, count: count * 0.06, stamp, spread: 0.5, damp: 0.6 } );
			sim.force( { pos, radius: len * 0.7 + 0.4, strength: speed * 0.55, up: 1.1, dir: back } );

		},

		footprint( pos, facing, strength ) {

			sim.stamp( { type: 'footprint', x: pos.x, z: pos.z, x1: facing, z1: 0, radius: 0.085 + 0.05 * strength, depth: 0.014 + 0.018 * strength, rim: 1, damp: 0.6 } );
			sim.emit( CLASS.grit, { kind: 2, pos, radius: 0.12, speed: 0.9 + strength * 1.4, count: 40 + 130 * strength, damp: 0.3 } );

		},

		land( pos, speed ) {

			const k = Math.min( 1, speed / 11 );
			if ( k < 0.08 ) return;
			sim.stamp( { type: 'footprint', x: pos.x, z: pos.z, x1: 1, z1: 0, radius: 0.16 + 0.16 * k, depth: 0.018 + 0.03 * k, rim: 1, damp: 0.8 } );
			sim.emit( CLASS.grit, { kind: 2, pos, radius: 0.3 + 0.2 * k, speed: 1.3 + 2.6 * k, count: 300 + 2000 * k * k, damp: 0.4 } );
			sim.emit( CLASS.clod, { kind: 2, pos, radius: 0.3, speed: 1.0 + 2.0 * k, count: 6 + 34 * k * k, damp: 0.4 } );
			sim.force( { pos, radius: 0.6 + 0.9 * k, strength: 0.8 + 2.4 * k, up: 0.5 + 1.6 * k } );

		},

		/** Shallow dent: heavy hits, wall impacts, projectiles. */
		dent( pos, { radius = 0.6, depth = 0.085, speed = 3.0, dir = null, heat = 0 } = {} ) {

			const at = new THREE.Vector3( pos.x, 0, pos.z );
			const stamp = sim.stamp( { type: 'crater', x: pos.x, z: pos.z, radius, depth, rim: 0.5, heat, damp: 1, limit: 0.22 } );
			const k = radius / 0.6;
			sim.emit( CLASS.grit, { kind: 0, pos: at, dir: dir ? flat( dir ) : null, radius, speed, count: 1500 * k, stamp, heat, damp: 0.6 } );
			sim.emit( CLASS.clod, { kind: 0, pos: at, dir: dir ? flat( dir ) : null, radius, speed: speed * 0.9, count: 45 * k, stamp, heat, damp: 0.6 } );
			sim.force( { pos: at, radius: radius * 2, strength: speed * 0.55, up: speed * 0.4 } );

		},

		/** One frame of a beam digging from a to b. */
		trench( a, b, { radius = 0.5, depth = 0.4, limit = 0.45, dt = 1 / 60, heat = 1, throwSpeed = 3.6 } = {} ) {

			const len = flat( b ).sub( flat( a ) ).length();
			if ( len < 0.2 || dt <= 0 ) return;
			const stamp = sim.stamp( { type: 'trench', x: a.x, z: a.z, x1: b.x, z1: b.z, radius, depth, rim: 0.55, heat, damp: 1, rate: dt * 1.1, limit, seed: 7.3 } );
			const k = Math.min( 1.5, len / 7 ) * dt * 60;
			const spray = { kind: 3, pos: flat( a ), end: flat( b ), radius: radius * 0.9, speed: throwSpeed, stamp, heat: 0.55, damp: 0.7 };
			sim.emit( CLASS.grit, { ...spray, count: 340 * k } );
			sim.emit( CLASS.clod, { ...spray, speed: throwSpeed * 0.95, count: 15 * k } );
			if ( Math.random() < 0.18 ) sim.emit( CLASS.rock, { ...spray, count: 1 } );
			sim.force( { pos: flat( b ), radius: 1.5, strength: 2.6, up: 2.4 } );

		},

		/** Strips loose material and flings whatever lies around. */
		blast( pos, { radius = 1.2, strength = 4, up = 2.2, depth = 0.02 } = {} ) {

			const at = new THREE.Vector3( pos.x, 0, pos.z );
			const stamp = sim.stamp( { type: 'blast', x: pos.x, z: pos.z, radius, depth, rim: 0.5, damp: 0.6 } );
			sim.emit( CLASS.grit, { kind: 2, pos: at, radius: radius * 0.6, speed: strength * 0.8, count: 900 * radius, stamp, damp: 0.3 } );
			sim.force( { pos: at, radius: radius * 2.2, strength, up } );

		},

		powerup( pos ) {

			fx.dent( pos, { radius: 1.0, depth: 0.085, speed: 3.2 } );
			sim.emit( CLASS.grit, { kind: 2, pos, radius: 0.8, speed: 4.8, count: 2600, damp: 0.4 } );
			sim.force( { pos: new THREE.Vector3( pos.x, 0, pos.z ), radius: 3.4, strength: 4.4, up: 1.3 } );

		},

		/** Anti-gravity: what lies around lifts, hovers and trembles until stop(); the ground keeps giving up more. */
		levitate( key, follow, { radius = 2.4, up = 1, duration = 30 } = {} ) {

			sim.lift( key, { pos: follow().clone(), follow, radius, up, duration, clock: 0 } );
			const p = follow();
			sim.stamp( { type: 'blast', x: p.x, z: p.z, radius: 0.85, depth: 0.028, rim: 0.7, damp: 0.7 } );

		},

		stop( key ) { sim.unlift( key ); },

		update( dt ) {

			for ( let i = later.length - 1; i >= 0; i -- ) if ( sim.time >= later[ i ].at ) later.splice( i, 1 )[ 0 ].fn();
			for ( const l of sim.lifts.values() ) {

				if ( l.clock === undefined || dt <= 0 ) continue;
				const p = l.follow();
				l.clock += dt;
				while ( l.clock > 1 / 30 ) {

					l.clock -= 1 / 30;
					sim.emit( CLASS.clod, { kind: 4, pos: p, radius: l.radius * 0.85, count: 5, damp: 0.6 } );
					sim.emit( CLASS.grit, { kind: 4, pos: p, radius: l.radius * 0.7, count: 45, damp: 0.4 } );
					if ( Math.random() < 0.32 ) sim.emit( CLASS.rock, { kind: 4, pos: p, radius: l.radius * 0.85, count: 1 } );

				}

			}

		},

		reset() { later.length = 0; recent = []; }

	};

	return fx;

}
