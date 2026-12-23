// Branching arcs from midpoint displacement, re-seeded every two frames so they crackle on twos.
import * as THREE from 'three/webgpu';
import { RIBBON, hash } from './kit.js';

const N = 33, BN = 9, MAX = 56, BRANCHES = 3;
const vecs = ( n ) => Array.from( { length: n }, () => new THREE.Vector3() );

export class Lightning {

	constructor( view, ribbons ) {

		this.view = view; this.ribbons = ribbons;
		this.pool = Array.from( { length: MAX }, () => ( { on: false, a: new THREE.Vector3(), b: new THREE.Vector3(), pts: vecs( N ), br: Array.from( { length: BRANCHES }, () => vecs( BN ) ), key: - 1 } ) );
		this.d = new THREE.Vector3(); this.p = new THREE.Vector3(); this.q = new THREE.Vector3(); this.tmp = new THREE.Vector3();
		this.serial = 0; this.time = 0;

	}

	/** lightning(a, b, { pal, width, life, jitter, branches, follow: (a, b) => void }) */
	add( a, b, o = {} ) {

		let s = this.pool.find( ( c ) => ! c.on );
		if ( ! s ) return null;
		s.on = true; s.a.copy( a ); s.b.copy( b ); s.age = 0; s.key = - 1;
		s.pal = o.pal ?? 0; s.width = o.width ?? 0.06; s.life = o.life ?? 0.1; s.jitter = o.jitter ?? 0.18; s.branches = Math.min( BRANCHES, o.branches ?? 2 );
		s.follow = o.follow ?? null; s.intensity = o.intensity ?? 1; s.seed = ++ this.serial;
		return s;

	}

	clear() { for ( const s of this.pool ) s.on = false; }

	_fractal( pts, n, jitter, seed ) {

		const len = pts[ 0 ].distanceTo( pts[ n - 1 ] );
		let k = 0;
		for ( let step = ( n - 1 ) >> 1; step >= 1; step >>= 1 ) {

			const amp = len * jitter * Math.pow( step / ( n - 1 ) * 2, 0.8 );
			for ( let i = step; i < n - 1; i += step * 2 ) {

				pts[ i ].copy( pts[ i - step ] ).add( pts[ i + step ] ).multiplyScalar( 0.5 );
				pts[ i ].x += ( hash( seed, ++ k ) - 0.5 ) * amp; pts[ i ].y += ( hash( seed, ++ k ) - 0.5 ) * amp; pts[ i ].z += ( hash( seed, ++ k ) - 0.5 ) * amp * 0.6;

			}

		}

	}

	_build( s, key ) {

		s.key = key;
		const seed = s.seed * 31 + key;
		s.pts[ 0 ].copy( s.a ); s.pts[ N - 1 ].copy( s.b );
		this._fractal( s.pts, N, s.jitter * 1.6, seed );
		const len = s.a.distanceTo( s.b );
		for ( let j = 0; j < s.branches; j ++ ) {

			const br = s.br[ j ], at = 3 + Math.floor( hash( seed + j, 91 ) * ( N - 12 ) );
			br[ 0 ].copy( s.pts[ at ] );
			this.d.subVectors( s.b, s.a ).multiplyScalar( 0.28 );
			this.tmp.set( hash( seed + j, 1 ) - 0.5, hash( seed + j, 2 ) - 0.5, ( hash( seed + j, 3 ) - 0.5 ) * 0.5 ).multiplyScalar( len * 0.55 );
			br[ BN - 1 ].copy( br[ 0 ] ).add( this.d ).add( this.tmp );
			this._fractal( br, BN, s.jitter * 1.8, seed + 7 * j + 3 );

		}

	}

	update( dt ) {

		this.time += dt;
		const rb = this.ribbons;
		for ( const s of this.pool ) {

			if ( ! s.on ) continue;
			const t = s.age / s.life;
			if ( t >= 1 ) { s.on = false; continue; }
			if ( s.follow ) s.follow( s.a, s.b );
			const key = Math.floor( this.time * 26 + s.seed * 0.37 );
			if ( key !== s.key ) this._build( s, key );
			// thins and breaks rather than fading
			const flick = hash( s.seed, key ) < 0.2 ? 0.55 : 1;
			const w = s.width * ( 1 - t * t * 0.75 ) * flick;
			rb.begin( RIBBON.BOLT, s.pal, s.intensity, s.seed );
			rb.line( this.view, s.pts, N, ( u ) => w * ( 0.35 + 0.65 * Math.sin( Math.PI * ( 0.1 + u * 0.85 ) ) ) );
			for ( let j = 0; j < s.branches; j ++ ) if ( hash( s.seed + j, key ) > t ) rb.line( this.view, s.br[ j ], BN, ( u ) => w * 0.55 * ( 1 - u * 0.9 ) );
			s.age += dt;

		}

	}

}
