// Sword-like arcs behind the striking limb. Limb ends are sampled every frame, so the ribbon already has the wind-up
// when 'move:active' arrives, and Catmull-Rom keeps fast swings round.
import * as THREE from 'three/webgpu';
import { RIBBON } from './kit.js';

const LIMBS = [ 'handL', 'handR', 'footL', 'footR' ];
const PARENT = { handL: 'elbowL', handR: 'elbowR', footL: 'kneeL', footR: 'kneeR' };
const ROOT = { handL: 'shoulderL', handR: 'shoulderR', footL: 'hipL', footR: 'hipR' };
const HIST = 16, SUB = 6, KEEP = 0.17; // seconds of swing the ribbon holds

function catmull( out, p0, p1, p2, p3, t ) {

	const t2 = t * t, t3 = t2 * t;
	for ( const k of [ 'x', 'y', 'z' ] ) out[ k ] = 0.5 * ( 2 * p1[ k ] + ( - p0[ k ] + p2[ k ] ) * t + ( 2 * p0[ k ] - 5 * p1[ k ] + 4 * p2[ k ] - p3[ k ] ) * t2 + ( - p0[ k ] + 3 * p1[ k ] - 3 * p2[ k ] + p3[ k ] ) * t3 );
	return out;

}

class Limb {

	constructor() {

		this.pts = Array.from( { length: HIST }, () => new THREE.Vector3() );
		this.root = new THREE.Vector3();
		this.age = new Float32Array( HIST );
		this.head = 0; this.n = 0;

	}

}

export class Trails {

	constructor( view, ribbons, ctx ) {

		this.view = view; this.ribbons = ribbons; this.ctx = ctx;
		this.limbs = [ 0, 1 ].map( () => Object.fromEntries( LIMBS.map( ( l ) => [ l, new Limb() ] ) ) );
		this.active = [ 0, 1 ].map( () => ( { limb: null, t: 0, kind: 'light', move: '' } ) );
		this.a = new THREE.Vector3(); this.b = new THREE.Vector3(); this.c = new THREE.Vector3();
		this.p = new THREE.Vector3(); this.q = new THREE.Vector3(); this.side = new THREE.Vector3();
		this.inner = new THREE.Vector3(); this.outer = new THREE.Vector3();

	}

	start( f, limb, kind, move ) {

		if ( ! PARENT[ limb ] ) return;
		const a = this.active[ f ];
		a.limb = limb; a.kind = kind; a.move = move; a.t = 0.2;

	}

	end( f ) { this.active[ f ].t = Math.min( this.active[ f ].t, 0.1 ); }

	clear() { for ( const a of this.active ) a.limb = null; for ( const l of this.limbs ) for ( const k of LIMBS ) l[ k ].n = 0; }

	update( dt ) {

		const views = this.ctx.fighters?.views;
		if ( ! views ) return;
		for ( let f = 0; f < 2; f ++ ) {

			const v = views[ f ], frozen = v.timeScale === 0;
			if ( ! frozen ) for ( const name of LIMBS ) {

				const L = this.limbs[ f ][ name ];
				v.getPoint( name, this.a ); v.getPoint( PARENT[ name ], this.b ); v.getPoint( ROOT[ name ], L.root );
				this.a.addScaledVector( this.b.subVectors( this.a, this.b ), 0.28 ); // past the knuckles / the heel
				// while the strike is live the swing lingers, so the arc is still there on the contact frames
				const rate = this.active[ f ].limb === name && this.active[ f ].t > 0.05 ? 0.45 : 1;
				for ( let i = 0; i < HIST; i ++ ) L.age[ i ] += dt * rate;
				// only real movement makes new samples: a limb that stops does not collapse its own arc
				if ( L.n === 0 || this.a.distanceToSquared( L.pts[ L.head ] ) > 0.0016 ) {

					L.head = ( L.head + 1 ) % HIST; L.pts[ L.head ].copy( this.a ); L.age[ L.head ] = 0; L.n = Math.min( HIST, L.n + 1 );

				}

			}

			const a = this.active[ f ];
			if ( ! a.limb ) continue;
			if ( ! frozen ) a.t -= dt;
			if ( a.t <= 0 ) { a.limb = null; continue; }
			this._draw( f, a, this.limbs[ f ][ a.limb ], v );

		}

	}

	_draw( f, a, L, v ) {

		let count = 0;
		while ( count < L.n && L.age[ ( L.head - count + HIST ) % HIST ] <= KEEP ) count ++;
		if ( count < 2 ) return;
		const at = ( i ) => L.pts[ ( L.head - Math.max( 0, Math.min( count - 1, i ) ) + HIST ) % HIST ];
		const kick = a.limb.startsWith( 'foot' ), heavy = a.kind !== 'light';
		const width = ( kick ? 0.66 : 0.44 ) * ( heavy ? 1.35 : 1 ) * Math.min( 1, a.t / 0.09 );
		const rb = this.ribbons;
		rb.begin( RIBBON.TRAIL, f, 1, f * 0.37 + 0.11 );
		const segs = ( count - 1 ) * SUB;
		const len = this.len ?? ( this.len = new Float32Array( HIST ) );
		len[ 0 ] = 0;
		for ( let i = 1; i < count; i ++ ) len[ i ] = len[ i - 1 ] + at( i ).distanceTo( at( i - 1 ) );
		const total = Math.max( 1e-3, len[ count - 1 ] );
		let px = 0, py = 0, pz = 0;
		for ( let s = 0; s <= segs; s ++ ) {

			const i = Math.min( count - 2, Math.floor( s / SUB ) ), t = s / SUB - i;
			catmull( this.p, at( i - 1 ), at( i ), at( i + 1 ), at( i + 2 ), t );
			catmull( this.q, at( i - 1 ), at( i ), at( i + 1 ), at( i + 2 ), t + 0.08 );
			// width runs across the motion in screen space, the razor edge on the far side from the joint
			this.c.subVectors( this.q, this.p );
			this.side.crossVectors( this.c, this.b.subVectors( this.view.pos, this.p ) ).normalize();
			if ( this.side.dot( this.a.subVectors( this.p, L.root ) ) < 0 ) this.side.negate();
			// a thrust has no far side: keep the previous orientation so the ribbon never twists
			if ( s && this.side.x * px + this.side.y * py + this.side.z * pz < 0 ) this.side.negate();
			px = this.side.x; py = this.side.y; pz = this.side.z;
			const u = ( len[ i ] + ( len[ i + 1 ] - len[ i ] ) * t ) / total;
			const taper = Math.min( 1, u * 5 + 0.08 ) * ( 1 - u * 0.55 );
			this.outer.copy( this.p ).addScaledVector( this.side, width * 0.40 * taper );
			this.inner.copy( this.p ).addScaledVector( this.side, - width * 0.75 * taper );
			rb.edge( this.inner, this.outer, u, 1 );

		}

	}

}
