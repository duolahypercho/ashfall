// CPU side of the effects: turns a request into a handful of emitter records. Particles themselves live on the GPU.
import * as THREE from 'three/webgpu';
import { SOIL } from '../../core/palette.js';

const SMOKE = 0, SPARKS = 1;
export const V = { PUFF: 0, BALL: 1, WISP: 2, ROLL: 3 };
export const SHAPE = { BALL: 0, RING: 1, LINE: 2, SHELL: 3, FAN: 4, SPIRAL: 5 };
export const TYPE = { SPARK: 0, FLAKE: 1, EMBER: 2, MOTE: 3 };
export const COLOR = { HOT: 0, RAIKEN: 1, ENMA: 2, BLOCK: 3 };

const DUST = SOIL.dust;
const DUST_PALE = [ 0.64, 0.49, 0.36 ];
const DUST_DARK = [ 0.36, 0.25, 0.17 ];
const SOOT = [ 0.21, 0.17, 0.155 ];
const HELL_SMOKE = [ 0.17, 0.095, 0.08 ];
const STORM_SMOKE = [ 0.25, 0.26, 0.33 ];

const UP = new THREE.Vector3( 0, 1, 0 ), ZERO = new THREE.Vector3();

export function createEffects( engine, ctx, state, { SMOKE_CAP, SPARK_RING } ) {

	const scratch = [ new THREE.Vector3(), new THREE.Vector3(), new THREE.Vector3(), new THREE.Vector3() ];
	const lines = []; // lingering effects: { t, dur, tick( dt, t01 ) }

	// ---- the one primitive: an emitter ----------------------------------------------------------
	function emitter( pool, o ) {

		const count = Math.min( Math.round( o.count ), pool === SMOKE ? 400 : 8000 );
		if ( count <= 0 || ! engine.toggles.particles ) return;
		const d = new Float32Array( 28 );
		const p = o.pos, dir = o.dir ?? UP, line = o.line ?? ZERO, c = o.color ?? DUST;
		const speed = o.speed ?? [ 0, 0 ], life = o.life ?? [ 1, 1 ], size = o.size ?? [ 0.1, 0.3 ];
		d.set( [ p.x, p.y, p.z, o.radius ?? 0, dir.x, dir.y, dir.z, o.spread ?? 0, line.x, line.y, line.z, o.upBias ?? 0,
			speed[ 0 ], speed[ 1 ], life[ 0 ], life[ 1 ], size[ 0 ], size[ 1 ] ?? 0, o.drag ?? 2, o.buoy ?? 0,
			c[ 0 ], c[ 1 ], c[ 2 ], o.density ?? 1, o.heat ?? 0, o.variant ?? 0, o.shape ?? 0, pool === SMOKE ? ( o.glow ?? 0 ) : ( o.tint ?? 0 ) ] );
		( pool === SMOKE ? state.smokeList : state.sparkList ).push( { data: d, count, type: o.type ?? 0 } );
		const until = state.simTime + life[ 1 ] + 0.2;
		if ( pool === SMOKE ) state.smokeUntil = Math.max( state.smokeUntil, until ); else state.sparkUntil = Math.max( state.sparkUntil, until + 0.6 );

	}

	const smoke = ( o ) => emitter( SMOKE, o );
	const sparks = ( o ) => emitter( SPARKS, o );

	/** One frame of impulse on everything that floats: dashes and blasts push ash, embers and dust away. */
	function push( pos, radius, radial, dir = ZERO ) {

		if ( state.pushCount >= 8 ) return;
		state.push.set( [ pos.x, pos.y, pos.z, radius, dir.x, dir.y, dir.z, radial ], state.pushCount ++ * 8 );

	}

	// ---- building blocks ------------------------------------------------------------------------
	/** Dust racing outward along the ground with a rolling leading edge. */
	function dustRing( pos, { radius = 0.3, speed = 7, size = 0.45, count = 40, life = 1.3, density = 1, color = DUST } = {} ) {

		const p = scratch[ 0 ].set( pos.x, Math.max( 0.06, size * 0.28 ), pos.z );
		// a tight leading front so the ring reads as one wave, not a field of puffs
		smoke( { pos: p, shape: SHAPE.RING, radius, count: count * 0.75, speed: [ speed * 0.96, speed * 1.08 ], life: [ life * 0.7, life * 1.15 ], size: [ size * 0.4, size ], drag: 4.2, buoy: 0.12, variant: V.ROLL, color, density, spread: 0.02 } );
		// thin haze left behind, rising
		smoke( { pos: p, shape: SHAPE.RING, radius: radius * 0.8, count: count * 0.3, speed: [ speed * 0.3, speed * 0.75 ], life: [ life * 0.8, life * 1.4 ], size: [ size * 0.3, size * 0.95 ], drag: 3.6, buoy: 0.45, variant: V.PUFF, color: DUST_PALE, density: density * 0.42, spread: 0.18, upBias: speed * 0.08 } );
		sparks( { pos: p, shape: SHAPE.RING, radius, count: count * 0.7, type: TYPE.EMBER, tint: COLOR.HOT, speed: [ speed * 0.3, speed * 0.8 ], life: [ 0.5, 1.4 ], size: [ 0.006 ], spread: 0.6, upBias: 0.6 } );
		push( pos, radius + speed * 0.3, speed * 0.55 );

	}

	function puff( pos, { dir = UP, spread = 0.8, count = 8, speed = 2, size = 0.35, life = 0.9, color = DUST, density = 1, radius = 0.1, variant = V.PUFF, buoy = 0.25, upBias = 0 } = {} ) {

		smoke( { pos, dir, spread, count, radius, speed: [ speed * 0.35, speed ], life: [ life * 0.65, life * 1.25 ], size: [ size * 0.4, size ], drag: 4.0, buoy, variant, color, density, upBias } );

	}

	function sparkCone( pos, dir, { count = 80, speed = 12, spread = 0.35, tint = COLOR.HOT, life = 0.55, size = 0.008, upBias = 0.5 } = {} ) {

		sparks( { pos, dir, spread, count, radius: 0.04, speed: [ speed * 0.25, speed ], life: [ life * 0.35, life * 1.2 ], size: [ size ], type: TYPE.SPARK, tint, upBias } );

	}

	function flakes( pos, dir, { count = 18, speed = 7, tint = COLOR.HOT } = {} ) {

		sparks( { pos, dir, spread: 0.55, count, radius: 0.05, speed: [ speed * 0.3, speed ], life: [ 0.5, 1.2 ], size: [ 0.022 ], type: TYPE.FLAKE, tint, upBias: 1.8 } );

	}

	function embers( pos, { count = 40, speed = 3, radius = 0.3, life = 1.8, tint = COLOR.HOT, upBias = 0.8, dir = UP, spread = 0.9 } = {} ) {

		sparks( { pos, dir, spread, count, radius, speed: [ speed * 0.15, speed ], life: [ life * 0.4, life * 1.4 ], size: [ 0.011 ], type: TYPE.EMBER, tint, upBias } );

	}

	/** tint: 0 natural fire, 1 storm, 2 hellfire (matches the smoke glow ids). */
	function explosion( pos, power = 0.6, tint = 0 ) {

		const s = 0.55 + power * 0.9;
		const sparkTint = tint === 1 ? COLOR.RAIKEN : tint === 2 ? COLOR.ENMA : COLOR.HOT;
		const soot = tint === 1 ? STORM_SMOKE : tint === 2 ? HELL_SMOKE : SOOT;
		// fireball: blackbody cores that cool into dark smoke, thrown outward around a dense heart (without it the puffs read as a ring)
		smoke( { pos, dir: UP, spread: 1, count: 3 + power * 2, radius: 0.16 * s, speed: [ 0, 1.4 ], life: [ 0.7, 1.25 ], size: [ 0.40 * s, 0.90 * s ], drag: 5, buoy: 0.9, variant: V.BALL, color: soot, density: 1, heat: 1.25, glow: tint } );
		smoke( { pos, dir: UP, spread: 1, count: 9 + power * 11, radius: 0.26 * s, speed: [ 0.6, 5.6 * s ], life: [ 0.55, 1.2 ], size: [ 0.24 * s, 0.58 * s ], drag: 5.5, buoy: 0.95, variant: V.BALL, color: soot, density: 1, heat: 1.15, glow: tint } );
		smoke( { pos, dir: UP, spread: 1, count: 5 + power * 6, radius: 0.3 * s, speed: [ 1.2, 7.4 * s ], life: [ 0.6, 1.3 ], size: [ 0.16 * s, 0.46 * s ], drag: 4.6, buoy: 0.8, variant: V.PUFF, color: soot, density: 0.6, heat: 0.25, glow: tint } );
		if ( pos.y < 1.8 ) dustRing( pos, { radius: 0.3 * s, speed: 5 * s + 2, size: 0.34 * s, count: 20 + power * 20, life: 1.3 } );
		sparks( { pos, dir: UP, spread: 1, count: 70 + power * 210, radius: 0.1, speed: [ 1.5, 11 + power * 9 ], life: [ 0.2, 1.1 ], size: [ 0.007 ], type: TYPE.SPARK, tint: sparkTint, upBias: 1.5 } );
		flakes( pos, UP, { count: 8 + power * 26, speed: 6 + power * 4, tint: sparkTint } );
		embers( pos, { count: 40 + power * 120, speed: 5 * s, radius: 0.3 * s, tint: sparkTint } );
		push( pos, 2.5 + power * 3, 5 + power * 9 );

	}

	/** A towering dust and fire column that lingers. */
	function column( pos, { power = 1, duration = 1.6, tint = 2 } = {} ) {

		const base = pos.clone().setY( 0.2 ), sparkTint = tint === 1 ? COLOR.RAIKEN : tint === 2 ? COLOR.ENMA : COLOR.HOT;
		const soot = tint === 2 ? HELL_SMOKE : tint === 1 ? STORM_SMOKE : SOOT;
		explosion( base, power, tint );
		dustRing( base, { radius: 0.7, speed: 13 * power, size: 0.58, count: 60, life: 1.6, density: 0.85 } );
		linger( duration, ( dt, t, acc ) => {

			const k = 1 - t * 0.75;
			// narrow and dense, so it stacks into one trunk that billows out at the top
			smoke( { pos: base, dir: UP, spread: 0.07, radius: 0.35 * power, count: acc( 'fire', 46 * k ), speed: [ 2, 8 * power ], life: [ 1.0, 2.0 ], size: [ 0.4, 1.0 * power ], drag: 1.8, buoy: 1.6, variant: V.BALL, color: soot, density: 1, heat: 1.35 * k, glow: tint } );
			smoke( { pos: base, dir: UP, spread: 0.1, radius: 0.55 * power, count: acc( 'smoke', 40 * k ), speed: [ 1.5, 6.5 * power ], life: [ 2.0, 3.2 ], size: [ 0.5, 1.4 * power ], drag: 1.5, buoy: 1.1, variant: V.PUFF, color: DUST_DARK, density: 0.95, heat: 0.12, glow: tint } );
			smoke( { pos: base, shape: SHAPE.RING, radius: 0.8, count: acc( 'skirt', 34 * k ), speed: [ 3, 7 ], life: [ 1, 1.8 ], size: [ 0.25, 0.65 ], drag: 3, buoy: 0.2, variant: V.ROLL, color: DUST, density: 0.85 } );
			embers( base, { count: acc( 'ember', 260 * k ), speed: 9, radius: 0.7, life: 2.2, tint: sparkTint, spread: 0.35, upBias: 3 } );
			sparkCone( base, UP, { count: acc( 'spark', 180 * k ), speed: 16, spread: 0.55, tint: sparkTint, life: 0.8 } );
			push( base, 4, 3, scratch[ 1 ].set( 0, 3, 0 ) );

		} );

	}

	/** Runs tick( dt, t01, acc ) every frame for `duration` sim seconds. acc(key, rate) turns a rate into whole particles. */
	function linger( duration, tick, owner = null ) {

		const acc = {};
		let dt = 0;
		const take = ( key, rate ) => { const v = ( acc[ key ] ?? Math.random() ) + rate * dt; const n = Math.floor( v ); acc[ key ] = v - n; return n; };
		const l = { t: 0, duration, owner, dead: false, step( d ) { dt = d; this.t += d; tick( d, Math.min( 1, this.t / duration ), take ); if ( this.t >= duration ) this.dead = true; } };
		lines.push( l );
		return l;

	}

	// ---- public emit ----------------------------------------------------------------------------
	const tintOf = ( c ) => ( c === 0 ? COLOR.RAIKEN : c === 1 ? COLOR.ENMA : COLOR.HOT );
	const kinds = {
		sparks: ( o ) => sparkCone( o.pos, o.dir ?? UP, { count: o.count ?? 60 + ( o.power ?? 0.5 ) * 300, speed: o.speed ?? 8 + ( o.power ?? 0.5 ) * 12, spread: o.spread ?? 0.4, tint: tintOf( o.color ) } ),
		flakes: ( o ) => flakes( o.pos, o.dir ?? UP, { count: o.count ?? 20, speed: o.speed ?? 7, tint: tintOf( o.color ) } ),
		smoke: ( o ) => puff( o.pos, { dir: o.dir, count: o.count ?? 10, size: o.radius ?? 0.45, speed: o.speed ?? 1.5, color: Array.isArray( o.color ) ? o.color : SOOT, life: o.life ?? 1.6 } ),
		dust: ( o ) => puff( o.pos, { dir: o.dir, count: o.count ?? 10, size: o.radius ?? 0.4, speed: o.speed ?? 2.5, life: o.life ?? 1.2 } ),
		dustRing: ( o ) => dustRing( o.pos, { radius: o.radius ?? 0.3, speed: o.speed ?? 4 + ( o.power ?? 0.5 ) * 8, size: o.size ?? 0.3 + ( o.power ?? 0.5 ) * 0.4, count: o.count ?? 40 } ),
		embers: ( o ) => embers( o.pos, { count: o.count ?? 60, speed: o.speed ?? 3, radius: o.radius ?? 0.4, tint: tintOf( o.color ) } ),
		motes: ( o ) => sparks( { pos: o.pos, shape: SHAPE.SHELL, radius: o.radius ?? 1.4, count: o.count ?? 60, type: TYPE.MOTE | ( ( o.attractor ?? 3 ) << 8 ), tint: tintOf( o.color ), speed: [ 0.6, 2 ], life: [ 0.5, 1.1 ], size: [ 0.008 ] } ),
		explosion: ( o ) => explosion( o.pos, o.power ?? 0.6, o.color === 0 ? 1 : o.color === 1 ? 2 : 0 ),
		column: ( o ) => column( o.pos, { power: o.power ?? 1, duration: o.duration ?? 1.6, tint: o.color === 0 ? 1 : o.color === 1 ? 2 : 0 } )
	};

	return {
		kinds: Object.keys( kinds ),
		emit( kind, opts ) { kinds[ kind ]?.( opts ); },
		/** Where the motes of attractor i (0..3) are drawn to. */
		attractor( i, pos, strength ) { state.attract.set( [ pos.x, pos.y, pos.z, strength ], i * 4 ); },
		smoke, sparks, push, dustRing, puff, sparkCone, flakes, embers, explosion, column, linger,
		colors: { DUST, DUST_PALE, DUST_DARK, SOOT, HELL_SMOKE, STORM_SMOKE },
		clear() { lines.length = 0; state.smokeList.length = state.sparkList.length = 0; state.attract.fill( 0 ); this.onClear?.(); },
		update( dt ) {

			this.onUpdate?.( dt );
			for ( const l of lines ) l.step( dt );
			for ( let i = lines.length - 1; i >= 0; i -- ) if ( lines[ i ].dead ) lines.splice( i, 1 );

		}
	};

}
