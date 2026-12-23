// Pooled one-shot effects: designed shapes with a lifetime, ground decals, refraction shapes and all dynamic lights.
import * as THREE from 'three/webgpu';
import { ENERGY } from '../../core/palette.js';
import { SPRITE } from './kit.js';

export const FACE = { CAM: 0, AXIS: 1, PLANE: 2, FLAT: 3 };
const UP = new THREE.Vector3( 0, 1, 0 );
export const PAL_RGB = [ ENERGY[ 0 ].main, ENERGY[ 1 ].main, [ 0.7, 0.72, 0.8 ] ];
export const PAL_HOT = [ ENERGY[ 0 ].hot, ENERGY[ 1 ].hot, [ 1.0, 0.95, 0.85 ] ];

const MAX_SHAPES = 420, MAX_DECALS = 48, MAX_LIGHTS = 22, LIGHT_GAIN = 0.32;

export class Shapes {

	constructor( view, sprites, distort ) {

		this.view = view; this.sprites = sprites; this.distort = distort;
		this.pool = Array.from( { length: MAX_SHAPES }, () => ( { on: false, pos: new THREE.Vector3(), vel: new THREE.Vector3(), dir: new THREE.Vector3() } ) );
		this.cursor = 0;
		this.U = new THREE.Vector3(); this.V = new THREE.Vector3(); this.tmp = new THREE.Vector3();

	}

	/** A free record with defaults. Callers overwrite what they need. */
	add( type, pos, life, pal ) {

		let s = null;
		for ( let i = 0; i < MAX_SHAPES; i ++ ) {

			const c = this.pool[ ( this.cursor + i ) % MAX_SHAPES ];
			if ( ! c.on ) { s = c; this.cursor = ( this.cursor + i + 1 ) % MAX_SHAPES; break; }

		}

		if ( ! s ) { s = this.pool[ this.cursor ]; this.cursor = ( this.cursor + 1 ) % MAX_SHAPES; }
		s.on = true; s.type = type; s.life = life; s.age = 0; s.delay = 0; s.pal = pal;
		s.pos.copy( pos ); s.vel.set( 0, 0, 0 ); s.dir.set( 1, 0, 0 );
		s.drag = 0; s.gravity = 0; s.face = FACE.CAM; s.ang = 0; s.spin = 0;
		s.sx0 = s.sy0 = 0.5; s.sx1 = s.sy1 = 0.5;
		s.seed = Math.random(); s.intensity = 1; s.p0 = 0; s.p1 = 0; s.p2 = 0; s.alpha = 1; s.pull = 0; s.fade = 0; s.distort = false;
		return s;

	}

	clear() { for ( const s of this.pool ) s.on = false; }

	update( dt ) {

		const { view, U, V, tmp } = this;
		for ( const s of this.pool ) {

			if ( ! s.on ) continue;
			if ( s.delay > 0 ) { s.delay -= dt; continue; }
			const t = s.age / s.life;
			if ( t >= 1 ) { s.on = false; continue; }
			const e = 1 - ( 1 - t ) * ( 1 - t ) * ( 1 - t );
			const sx = s.sx0 + ( s.sx1 - s.sx0 ) * e, sy = s.sy0 + ( s.sy1 - s.sy0 ) * e;
			if ( s.face === FACE.CAM ) {

				const a = s.ang + s.spin * s.age, c = Math.cos( a ), n = Math.sin( a );
				U.copy( view.right ).multiplyScalar( c * sx ).addScaledVector( view.up, n * sx );
				V.copy( view.right ).multiplyScalar( - n * sy ).addScaledVector( view.up, c * sy );

			} else if ( s.face === FACE.AXIS ) {

				U.copy( s.dir ).normalize();
				V.crossVectors( tmp.subVectors( view.pos, s.pos ), U ).normalize().multiplyScalar( sy );
				U.multiplyScalar( sx );

			} else { // PLANE: dir is the normal. FLAT: lying on the ground.

				const n = s.face === FACE.FLAT ? UP : s.dir;
				U.crossVectors( Math.abs( n.y ) > 0.95 ? view.fwd : UP, n ).normalize();
				V.crossVectors( n, U );
				const a = s.ang + s.spin * s.age;
				if ( a ) { tmp.copy( U ); U.multiplyScalar( Math.cos( a ) ).addScaledVector( V, Math.sin( a ) ); V.multiplyScalar( Math.cos( a ) ).addScaledVector( tmp, - Math.sin( a ) ); }
				U.multiplyScalar( sx ); V.multiplyScalar( sy );

			}

			const alpha = s.alpha * ( s.fade > 0 ? Math.min( 1, ( 1 - t ) / s.fade ) : 1 );
			( s.distort ? this.distort : this.sprites ).push( s.type, s.pos, U, V, t, s.seed, s.pal, s.intensity, s.p0, s.p1, alpha, s.pull, s.p2 );

			s.pos.addScaledVector( s.vel, dt );
			if ( s.drag ) s.vel.multiplyScalar( Math.exp( - s.drag * dt ) );
			if ( s.gravity ) { s.vel.y -= s.gravity * dt; if ( s.pos.y < 0.03 ) { s.pos.y = 0.03; s.vel.y *= - 0.3; } }
			if ( s.face === FACE.AXIS && s.drag && s.vel.lengthSq() > 0.01 ) s.dir.copy( s.vel );
			s.age += dt;

		}

	}

	// ---- shorthands ---------------------------------------------------------------------------

	core( pos, size, life, pal, { ang = 0, squash = 1, intensity = 1, pull = 0.6 } = {} ) {

		const s = this.add( SPRITE.CORE, pos, life, pal );
		s.ang = ang; s.sx0 = size * 1.1; s.sx1 = size * 0.7; s.sy0 = size * 1.1 * squash; s.sy1 = size * 0.5 * squash; s.intensity = intensity; s.pull = pull;
		return s;

	}

	star( pos, size, life, pal, { ang = 0, spikes = 12, bias = 0, intensity = 1, pull = 0.55 } = {} ) {

		const s = this.add( SPRITE.STAR, pos, life, pal );
		s.ang = ang; s.sx0 = s.sy0 = size * 0.78; s.sx1 = s.sy1 = size * 1.12; s.p0 = spikes; s.p1 = bias; s.intensity = intensity; s.pull = pull;
		return s;

	}

	ring( pos, size, life, pal, { normal = null, thick = 0.12, intensity = 1, pull = 0, squash = 1, ang = 0 } = {} ) {

		const s = this.add( SPRITE.RING, pos, life, pal );
		if ( normal ) { s.face = FACE.PLANE; s.dir.copy( normal ).normalize(); }
		s.ang = ang; s.sx0 = s.sx1 = size; s.sy0 = s.sy1 = size * squash; s.p0 = thick; s.intensity = intensity; s.pull = pull;
		return s;

	}

	/** A needle flying along `vel`, or lying along `dir` when vel is zero. */
	needle( pos, vel, len, width, life, pal, { drag = 8, intensity = 1, pull = 0.4 } = {} ) {

		const s = this.add( SPRITE.NEEDLE, pos, life, pal );
		s.face = FACE.AXIS; s.vel.copy( vel ); s.dir.copy( vel ); s.drag = drag;
		s.sx0 = len * 0.45; s.sx1 = len; s.sy0 = width; s.sy1 = width * 0.55; s.intensity = intensity; s.pull = pull;
		return s;

	}

	shard( pos, vel, size, life, pal ) {

		const s = this.add( SPRITE.SHARD, pos, life, pal );
		s.face = FACE.AXIS; s.vel.copy( vel ); s.dir.copy( vel ); s.drag = 4; s.gravity = 9;
		s.sx0 = size * 1.8; s.sx1 = size; s.sy0 = size * 0.55; s.sy1 = size * 0.35;
		return s;

	}

	heat( pos, size, life, strength, ring = true ) {

		const s = this.add( ring ? 0 : 2, pos, life, 0 );
		s.distort = true; s.sx0 = s.sx1 = s.sy0 = s.sy1 = size; s.intensity = strength;
		return s;

	}

}

/** Ground rings and fissures. kind 0 = shockwave ring, 1 = cracks. */
export class Decals {

	constructor( engine ) {

		this.engine = engine; this.count = 0;
		this.data = new Float32Array( MAX_DECALS * 12 );
		this.buffer = engine.gpu.buffer( 'energy.decals', this.data.byteLength, 'storage' );
		this.pool = Array.from( { length: MAX_DECALS }, () => ( { on: false } ) );

	}

	add( kind, pos, radius, life, pal, { intensity = 1, delay = 0, hot = 1.2, r0 = 0.1 } = {} ) {

		let s = this.pool.find( ( c ) => ! c.on );
		if ( ! s ) s = this.pool.reduce( ( a, b ) => ( a.age / a.life > b.age / b.life ? a : b ) );
		s.on = true; s.kind = kind; s.x = pos.x; s.z = pos.z; s.radius = radius; s.r0 = r0; s.life = life; s.age = - delay; s.pal = pal; s.intensity = intensity; s.seed = Math.random(); s.hot = hot;
		return s;

	}

	clear() { for ( const s of this.pool ) s.on = false; this.count = 0; }

	update( dt ) {

		const d = this.data;
		let n = 0;
		for ( const s of this.pool ) {

			if ( ! s.on ) continue;
			const age = s.age;
			s.age += dt;
			if ( age < 0 ) continue;
			const t = age / s.life;
			if ( t >= 1 ) { s.on = false; continue; }
			let r0 = 0, r1 = s.radius;
			if ( s.kind === 0 ) {

				const e = 1 - Math.pow( 1 - t, 3 );
				r1 = s.r0 + ( s.radius - s.r0 ) * e;
				r0 = r1 * ( 0.55 + 0.35 * t );

			}

			const o = n ++ * 12;
			d[ o ] = s.x; d[ o + 1 ] = s.z; d[ o + 2 ] = r0; d[ o + 3 ] = r1;
			d[ o + 4 ] = t; d[ o + 5 ] = s.seed; d[ o + 6 ] = s.kind; d[ o + 7 ] = s.pal;
			d[ o + 8 ] = s.intensity; d[ o + 9 ] = s.kind === 1 ? Math.min( 1, ( 1 - t ) * 3 ) : 1; d[ o + 10 ] = age; d[ o + 11 ] = s.hot;

		}

		this.count = n;
		if ( n ) this.engine.gpu.queue.writeBuffer( this.buffer, 0, d.buffer, 0, n * 48 );

	}

}

/** Every light the energy effects make. Capped so the lighting pass stays cheap in long combos. */
export class LightKit {

	constructor( engine ) { this.engine = engine; this.list = []; }

	_keep( l ) {

		const list = this.list;
		for ( let i = list.length - 1; i >= 0; i -- ) if ( list[ i ].dead || list[ i ].age >= list[ i ].life ) list.splice( i, 1 );
		if ( list.length >= MAX_LIGHTS ) { const i = list.findIndex( ( x ) => x.life !== Infinity ); list.splice( Math.max( 0, i ), 1 )[ 0 ].remove(); }
		list.push( l );
		return l;

	}

	flash( pos, color, intensity, range, life, o = {} ) { return this._keep( this.engine.lights.add( { pos, color, intensity: intensity * LIGHT_GAIN, range, life, size: o.size ?? 0.3, flicker: o.flicker ?? 0, pos2: o.pos2, attack: o.attack ?? 0 } ) ); }

	/** A light the caller drives every frame (set intensity/pos) and removes. */
	hold( pos, color, intensity, range, o = {} ) { return this._keep( this.engine.lights.add( { pos, pos2: o.pos2 ?? null, color, intensity, range, size: o.size ?? 0.3, flicker: o.flicker ?? 0.25 } ) ); }

	clear() { for ( const l of this.list ) l.remove(); this.list.length = 0; }

}
