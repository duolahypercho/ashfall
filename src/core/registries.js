// CPU-side registries that are uploaded once per frame into group 0: dynamic lights and collision/GI capsules.
import * as THREE from 'three/webgpu';

const MAX_LIGHTS = 64, LIGHT_FLOATS = 12;
const MAX_CAPS = 64, CAP_FLOATS = 20;

/**
 * Dynamic lights. They light the world, the characters, the smoke, and they feed the GI probes.
 *   const l = engine.lights.add({ pos, pos2?, color, intensity, range, size?, kind?, life?, attack?, flicker?, follow? })
 *   color: THREE.Color or [r,g,b] linear. intensity: HDR radiant intensity (a punch flash is ~40, a super beam ~400).
 *   life (s): auto-fades out and removes itself. follow: () => Vector3 evaluated every frame. l.remove() ends it.
 */
export class Lights {

	constructor() { this.list = []; this.data = new Float32Array( MAX_LIGHTS * LIGHT_FLOATS ); this.count = 0; }

	add( o ) {

		const c = o.color instanceof THREE.Color ? [ o.color.r, o.color.g, o.color.b ] : ( o.color ?? [ 1, 1, 1 ] );
		const l = {
			pos: new THREE.Vector3().copy( o.pos ?? new THREE.Vector3() ), pos2: o.pos2 ? new THREE.Vector3().copy( o.pos2 ) : null,
			color: c.slice(), intensity: o.intensity ?? 10, range: o.range ?? 10, size: o.size ?? 0.15, kind: o.kind ?? 0,
			life: o.life ?? Infinity, age: 0, attack: o.attack ?? 0, flicker: o.flicker ?? 0, follow: o.follow ?? null, dead: false, seed: Math.random() * 100
		};
		l.remove = () => { l.dead = true; };
		this.list.push( l );
		return l;

	}

	update( dt, time ) {

		this.list = this.list.filter( ( l ) => { l.age += dt; return ! l.dead && l.age < l.life; } );
		// strongest first, so overflow drops the least visible lights
		if ( this.list.length > MAX_LIGHTS ) this.list.sort( ( a, b ) => b.intensity * b.range - a.intensity * a.range );
		const n = Math.min( this.list.length, MAX_LIGHTS ), d = this.data;
		for ( let i = 0; i < n; i ++ ) {

			const l = this.list[ i ], o = i * LIGHT_FLOATS;
			if ( l.follow ) { const p = l.follow(); if ( p ) l.pos.copy( p ); }
			let k = l.intensity;
			if ( l.life !== Infinity ) { const t = l.age / l.life; k *= ( 1 - t ) * ( 1 - t ); }
			if ( l.attack > 0 ) k *= Math.min( 1, l.age / l.attack );
			if ( l.flicker > 0 ) k *= 1 - l.flicker * ( 0.5 + 0.5 * Math.sin( time * 47 + l.seed ) * Math.sin( time * 83 + l.seed * 1.7 ) );
			const q = l.pos2 ?? l.pos;
			d[ o ] = l.pos.x; d[ o + 1 ] = l.pos.y; d[ o + 2 ] = l.pos.z; d[ o + 3 ] = l.range;
			d[ o + 4 ] = q.x; d[ o + 5 ] = q.y; d[ o + 6 ] = q.z; d[ o + 7 ] = l.size;
			d[ o + 8 ] = l.color[ 0 ] * k; d[ o + 9 ] = l.color[ 1 ] * k; d[ o + 10 ] = l.color[ 2 ] * k; d[ o + 11 ] = l.kind;

		}

		this.count = n;

	}

}

/**
 * Capsules: body parts and energy volumes. Each module owns named groups and refreshes them every frame.
 *   const g = engine.capsules.group('fighter0', 14);        // fixed size
 *   g.set(i, a, b, radius, { owner, emit, color })          // velocities are derived from the previous call automatically
 *   g.count = n;                                            // how many are active
 */
export class Capsules {

	constructor() { this.groups = new Map(); this.data = new Float32Array( MAX_CAPS * CAP_FLOATS ); this.count = 0; }

	group( name, max ) {

		if ( this.groups.has( name ) ) return this.groups.get( name );
		const items = Array.from( { length: max }, () => ( { a: new THREE.Vector3(), b: new THREE.Vector3(), pa: new THREE.Vector3(), pb: new THREE.Vector3(), r: 0.1, owner: 2, emit: 0, color: [ 0.5, 0.4, 0.35 ], fresh: true } ) );
		const g = {
			items, count: 0,
			set( i, a, b, r, o = {} ) {

				const c = items[ i ];
				c.a.copy( a ); c.b.copy( b ); c.r = r;
				if ( o.owner !== undefined ) c.owner = o.owner;
				if ( o.emit !== undefined ) c.emit = o.emit;
				if ( o.color ) c.color = o.color;
				if ( i >= g.count ) { g.count = i + 1; c.fresh = true; }

			},
			clear() { g.count = 0; for ( const c of items ) c.fresh = true; }
		};
		this.groups.set( name, g );
		return g;

	}

	update( dt ) {

		let n = 0;
		const d = this.data, inv = dt > 1e-5 ? 1 / dt : 0;
		for ( const g of this.groups.values() ) for ( let i = 0; i < g.count && n < MAX_CAPS; i ++, n ++ ) {

			const c = g.items[ i ], o = n * CAP_FLOATS;
			if ( c.fresh || c.a.distanceToSquared( c.pa ) > 9 ) { c.pa.copy( c.a ); c.pb.copy( c.b ); c.fresh = false; } // no velocity spike on spawn or teleport
			d[ o ] = c.a.x; d[ o + 1 ] = c.a.y; d[ o + 2 ] = c.a.z; d[ o + 3 ] = c.r;
			d[ o + 4 ] = c.b.x; d[ o + 5 ] = c.b.y; d[ o + 6 ] = c.b.z; d[ o + 7 ] = c.owner;
			d[ o + 8 ] = ( c.a.x - c.pa.x ) * inv; d[ o + 9 ] = ( c.a.y - c.pa.y ) * inv; d[ o + 10 ] = ( c.a.z - c.pa.z ) * inv; d[ o + 11 ] = c.emit;
			d[ o + 12 ] = ( c.b.x - c.pb.x ) * inv; d[ o + 13 ] = ( c.b.y - c.pb.y ) * inv; d[ o + 14 ] = ( c.b.z - c.pb.z ) * inv; d[ o + 15 ] = 0;
			d[ o + 16 ] = c.color[ 0 ]; d[ o + 17 ] = c.color[ 1 ]; d[ o + 18 ] = c.color[ 2 ]; d[ o + 19 ] = 1;
			c.pa.copy( c.a ); c.pb.copy( c.b );

		}

		this.count = n;

	}

}

export const LIGHT_BYTES = MAX_LIGHTS * LIGHT_FLOATS * 4;
export const CAP_BYTES = MAX_CAPS * CAP_FLOATS * 4;

/**
 * Shadow casters, consumed by the virtual shadow map.
 *   engine.casters.add({
 *     name, positions: GPUBuffer (array<vec4f>, xyz used), indices: GPUBuffer (u32), indexCount, indexOffset?,
 *     instances?: GPUBuffer (3 vec4f rows per instance, row-major 3x4 world matrix), instanceCount?: number | (() => number),
 *     instanceRadius?: number,              // bounding radius of ONE instance in local units, before its matrix scale
 *     matrix?: THREE.Matrix4,               // when there is no instance buffer; identity if omitted
 *     center: THREE.Vector3, radius,        // world bounding sphere (live object: update it when the caster moves)
 *     dynamic: boolean,                     // true = redrawn every frame, false = cached in static pages
 *     visible?: boolean
 *   })
 *   engine.casters.invalidate(center, radius)   // static geometry or the heightfield changed here
 * GI proxies, consumed by the probe tracer (static, analytic):
 *   engine.proxies.add({ shape:'box'|'ellipsoid'|'cylinder'|'capsule', matrix: Matrix4 (unit shape: half-extent 1), round?, albedo:[r,g,b], emissive?:[r,g,b] })
 */
export class Registry {

	constructor() { this.list = []; this.version = 0; this.dirty = []; }
	add( o ) { this.list.push( o ); this.version ++; return o; }
	remove( o ) { const i = this.list.indexOf( o ); if ( i >= 0 ) { this.list.splice( i, 1 ); this.version ++; } }
	invalidate( center, radius ) { this.dirty.push( { x: center.x, y: center.y, z: center.z, r: radius } ); }

}
