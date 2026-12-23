// CPU side of the characters: turns the animator's bone matrices into the skinning palette and simulates everything that swings:
// hair locks, sash and coat panels as chains of particles, scarf tails as links that turn into the airflow.
import * as THREE from 'three/webgpu';
import { BONE } from '../skeleton.js';

const AX = Math.cos( 40 * Math.PI / 180 ), AY = - Math.sin( 40 * Math.PI / 180 );
const TWISTS = [ [ 'foreArmL', 'handL', AX, 0.5 ], [ 'foreArmR', 'handR', - AX, 0.5 ], [ 'upperArmL', 'clavicleL', AX, - 1 ], [ 'upperArmR', 'clavicleR', - AX, - 1 ] ];
export const PALETTE_FLOATS = 20; // 3x4 matrix rows, then the dual quaternion

const STEP = 1 / 120;

export class Rig {

	constructor( skeleton, meta ) {

		this.sk = skeleton; this.meta = meta;
		this.bones = meta.firstChain + meta.nodes.length;
		this.palette = new Float32Array( this.bones * PALETTE_FLOATS );
		this.rest = skeleton.rest;
		const n = meta.nodes.length;
		this.p = new Float32Array( n * 3 ); this.q = new Float32Array( n * 3 );       // current and previous end position of every node (world)
		this.ta = new Float32Array( n * 3 ); this.tb = new Float32Array( n * 3 );     // animated rest shape (world)
		this.L = Float32Array.from( meta.nodes, ( d ) => Math.hypot( d.b[ 0 ] - d.a[ 0 ], d.b[ 1 ] - d.a[ 1 ], d.b[ 2 ] - d.a[ 2 ] ) );
		this.linkL = meta.links.map( ( [ i, j ] ) => { const a = meta.nodes[ i ].b, b = meta.nodes[ j ].b; return Math.hypot( a[ 0 ] - b[ 0 ], a[ 1 ] - b[ 1 ], a[ 2 ] - b[ 2 ] ); } );
		this.dir = new Float32Array( n * 3 ); this.roll = new Float32Array( n );     // tails: smoothed direction of every link, twist about it
		this.tails = [];
		meta.nodes.forEach( ( d, i ) => { if ( d.root && d.tail ) this.tails.push( { first: i, n: 0, phase: i * 1.9, last: new THREE.Vector3(), v: new THREE.Vector3(), vs: new THREE.Vector3() } ); if ( d.tail ) this.tails.at( - 1 ).n ++; } );
		this.fresh = true; this.acc = 0; this.time = Math.random() * 50;
		this.wind = new THREE.Vector3( - 0.9, 0.1, 0.35 ); this.lift = 0;
		this.gust = 0;                                                                // signed push along x from shock waves, m/s², decays by itself
		this._q = new THREE.Quaternion(); this._r = new THREE.Quaternion(); this._t = new THREE.Quaternion(); this._u = new THREE.Quaternion();
		this._v = new THREE.Vector3(); this._d = new THREE.Vector3(); this._m = new THREE.Matrix4();
		this.rot = Array.from( { length: skeleton.count }, () => new THREE.Quaternion() );

	}

	/** world: Matrix4[] from the animator. mirrored: the matrices contain a reflection (facing -1). colliders: [{ a, b, r }] in world space. */
	update( world, mirrored, dt, colliders, ground ) {

		const s = mirrored ? - 1 : 1, { rest, rot, _m: M } = this;
		for ( let i = 0; i < rest.length; i ++ ) {

			// S * M is a proper rotation again: skin in mirrored space, the compute shader reflects the result back
			const e = world[ i ].elements, m = M.elements;
			m[ 0 ] = e[ 0 ] * s; m[ 4 ] = e[ 4 ] * s; m[ 8 ] = e[ 8 ] * s; m[ 1 ] = e[ 1 ]; m[ 5 ] = e[ 5 ]; m[ 9 ] = e[ 9 ]; m[ 2 ] = e[ 2 ]; m[ 6 ] = e[ 6 ]; m[ 10 ] = e[ 10 ];
			m[ 3 ] = m[ 7 ] = m[ 11 ] = 0; m[ 12 ] = m[ 13 ] = m[ 14 ] = 0; m[ 15 ] = 1;
			rot[ i ].setFromRotationMatrix( M ).normalize();
			this._write( i, rot[ i ], e[ 12 ] * s, e[ 13 ], e[ 14 ], rest[ i ].x, rest[ i ].y, rest[ i ].z );

		}

		// helper bones carry half of the hand's roll along the forearm, and take the roll out of the shoulder
		TWISTS.forEach( ( [ bone, other, ax, k ], t ) => {

			const i = BONE[ bone ], j = BONE[ other ], q = this._q, tw = this._t;
			if ( k > 0 ) q.copy( rot[ i ] ).conjugate().multiply( rot[ j ] ); else q.copy( rot[ j ] ).conjugate().multiply( rot[ i ] );
			const d = q.x * ax + q.y * AY; tw.set( ax * d, AY * d, 0, q.w );
			if ( tw.lengthSq() < 1e-8 ) tw.identity(); else tw.normalize();
			if ( tw.w < 0 ) tw.set( - tw.x, - tw.y, - tw.z, - tw.w );
			const half = this._u.identity().slerp( tw, 0.5 ); if ( k < 0 ) half.conjugate();
			const r = this._r.copy( rot[ i ] ).multiply( half ), e = world[ i ].elements;
			this._write( 27 + t, r, e[ 12 ] * s, e[ 13 ], e[ 14 ], rest[ i ].x, rest[ i ].y, rest[ i ].z );

		} );

		this._chains( world, s, dt, colliders, ground );

	}

	_write( i, q, tx, ty, tz, rx, ry, rz ) { // rotation q about the bone's rest point, then to t

		const P = this.palette, o = i * PALETTE_FLOATS, { x, y, z, w } = q;
		const a = 1 - 2 * ( y * y + z * z ), b = 2 * ( x * y - w * z ), c = 2 * ( x * z + w * y ), d = 2 * ( x * y + w * z ), e = 1 - 2 * ( x * x + z * z ), f = 2 * ( y * z - w * x ), g = 2 * ( x * z - w * y ), h = 2 * ( y * z + w * x ), k = 1 - 2 * ( x * x + y * y );
		const X = tx - ( a * rx + b * ry + c * rz ), Y = ty - ( d * rx + e * ry + f * rz ), Z = tz - ( g * rx + h * ry + k * rz );
		P[ o ] = a; P[ o + 1 ] = b; P[ o + 2 ] = c; P[ o + 3 ] = X; P[ o + 4 ] = d; P[ o + 5 ] = e; P[ o + 6 ] = f; P[ o + 7 ] = Y; P[ o + 8 ] = g; P[ o + 9 ] = h; P[ o + 10 ] = k; P[ o + 11 ] = Z;
		P[ o + 12 ] = x; P[ o + 13 ] = y; P[ o + 14 ] = z; P[ o + 15 ] = w;
		P[ o + 16 ] = 0.5 * ( X * w + Y * z - Z * y ); P[ o + 17 ] = 0.5 * ( - X * z + Y * w + Z * x ); P[ o + 18 ] = 0.5 * ( X * y - Y * x + Z * w ); P[ o + 19 ] = - 0.5 * ( X * x + Y * y + Z * z );

	}

	_chains( world, s, dt, colliders, ground ) {

		const N = this.meta.nodes, n = N.length, { p, q, ta, tb, L } = this;
		for ( let i = 0; i < n; i ++ ) { // where the animated body would like every node to be

			const d = N[ i ], e = world[ d.anchor ].elements, r = this.rest[ d.anchor ];
			for ( let k = 0, src = d.a, dst = ta; k < 2; k ++, src = d.b, dst = tb ) {

				const x = src[ 0 ] - r.x, y = src[ 1 ] - r.y, z = src[ 2 ] - r.z;
				dst[ i * 3 ] = e[ 0 ] * x + e[ 4 ] * y + e[ 8 ] * z + e[ 12 ]; dst[ i * 3 + 1 ] = e[ 1 ] * x + e[ 5 ] * y + e[ 9 ] * z + e[ 13 ]; dst[ i * 3 + 2 ] = e[ 2 ] * x + e[ 6 ] * y + e[ 10 ] * z + e[ 14 ];

			}

		}

		if ( n ) { const dx = p[ 0 ] - tb[ 0 ], dy = p[ 1 ] - tb[ 1 ], dz = p[ 2 ] - tb[ 2 ]; if ( dx * dx + dy * dy + dz * dz > 4 ) this.fresh = true; } // teleport: do not drag the cloth across the stage
		for ( const t of this.tails ) { // how fast the neck moves: the tails trail behind it

			const j = t.first * 3;
			if ( this.fresh ) { t.v.set( 0, 0, 0 ); t.vs.copy( t.v ); } else t.v.set( ta[ j ] - t.last.x, ta[ j + 1 ] - t.last.y, ta[ j + 2 ] - t.last.z ).divideScalar( Math.max( dt, 1 / 240 ) ).clampLength( 0, 14 );
			t.last.set( ta[ j ], ta[ j + 1 ], ta[ j + 2 ] );
			if ( this.fresh ) for ( let i = t.first; i < t.first + t.n; i ++ ) for ( let k = 0; k < 3; k ++ ) this.dir[ i * 3 + k ] = ( tb[ i * 3 + k ] - ta[ i * 3 + k ] ) / L[ i ];

		}

		if ( this.fresh ) { p.set( tb ); q.set( tb ); this.fresh = false; }
		this.acc = Math.min( this.acc + dt, STEP * 5 );
		while ( this.acc >= STEP ) {

			this.acc -= STEP; this.time += STEP; this.gust *= 0.955;
			this._step( N, n, colliders, ground );
			for ( const t of this.tails ) this._tail( t, N, colliders, ground );

		}

		for ( let i = 0; i < n; i ++ ) {

			const d = N[ i ], j = i * 3, A = d.root ? ta : p, a = d.root ? j : d.parent * 3, R = this.rot[ d.anchor ];
			const ax = A[ a ] * s, ay = A[ a + 1 ], az = A[ a + 2 ], l = L[ i ];
			this._d.set( ( d.b[ 0 ] - d.a[ 0 ] ) / l, ( d.b[ 1 ] - d.a[ 1 ] ) / l, ( d.b[ 2 ] - d.a[ 2 ] ) / l ).applyQuaternion( R );
			this._v.set( p[ j ] * s - ax, p[ j + 1 ] - ay, p[ j + 2 ] - az ).normalize();
			this._q.setFromUnitVectors( this._d, this._v ).multiply( R );
			if ( d.tail ) this._q.premultiply( this._t.setFromAxisAngle( this._v, this.roll[ i ] ) );
			this._write( this.meta.firstChain + i, this._q, ax, ay, az, d.a[ 0 ], d.a[ 1 ], d.a[ 2 ] );

		}

	}

	_step( N, n, colliders, ground ) {

		const { p, q, ta, tb, L, wind, time } = this, h2 = STEP * STEP, gustX = wind.x * ( 1 + 0.6 * Math.sin( time * 1.3 ) + 0.3 * Math.sin( time * 3.7 ) );
		for ( let i = 0; i < n; i ++ ) {

			const d = N[ i ], j = i * 3, A = d.root ? ta : p, a = d.root ? j : d.parent * 3;
			if ( d.tail ) continue;
			const keep = 1 - d.damp * 0.5, f = 0.7 + 0.5 * Math.sin( time * 5.1 + i * 1.7 ), L1 = this.lift;
			let x = p[ j ], y = p[ j + 1 ], z = p[ j + 2 ];
			const vx = ( x - q[ j ] ) * keep, vy = ( y - q[ j + 1 ] ) * keep, vz = ( z - q[ j + 2 ] ) * keep;
			q[ j ] = x; q[ j + 1 ] = y; q[ j + 2 ] = z;
			// aura blows hair upward (lift), shock waves push it away from the blast (gust)
			x += vx + ( gustX * f * 9 + this.gust ) * d.wind * h2;
			y += vy + ( - 14 * d.gravity + wind.y * f * 9 * d.wind + L1 * ( 24 + 8 * f ) * d.wind ) * h2;
			z += vz + wind.z * f * 9 * d.wind * h2;
			// stiffness: keep the direction the animated shape has at this node
			const k = 1 - Math.pow( 1 - Math.min( 0.95, d.stiff ), 0.5 );
			x += ( A[ a ] + tb[ j ] - ta[ j ] - x ) * k; y += ( A[ a + 1 ] + tb[ j + 1 ] - ta[ j + 1 ] - y ) * k; z += ( A[ a + 2 ] + tb[ j + 2 ] - ta[ j + 2 ] - z ) * k;

			if ( d.collide ) {

				for ( let c = 0; c < colliders.length; c ++ ) {

					const C = colliders[ c ], bx = C.b.x - C.a.x, by = C.b.y - C.a.y, bz = C.b.z - C.a.z, t = Math.min( 1, Math.max( 0, ( ( x - C.a.x ) * bx + ( y - C.a.y ) * by + ( z - C.a.z ) * bz ) / Math.max( 1e-6, bx * bx + by * by + bz * bz ) ) );
					const ex = x - C.a.x - bx * t, ey = y - C.a.y - by * t, ez = z - C.a.z - bz * t, r = C.r + d.radius, l2 = ex * ex + ey * ey + ez * ez;
					if ( l2 < r * r && l2 > 1e-8 ) { const g = r / Math.sqrt( l2 ) - 1; x += ex * g; y += ey * g; z += ez * g; }

				}

				const floor = ground( x, z ) + d.radius * 0.5;
				if ( y < floor ) { y = floor; q[ j ] += ( x - q[ j ] ) * 0.4; q[ j + 2 ] += ( z - q[ j + 2 ] ) * 0.4; }

			}

			const ex = x - A[ a ], ey = y - A[ a + 1 ], ez = z - A[ a + 2 ], l = Math.sqrt( ex * ex + ey * ey + ez * ez ) || 1, g = L[ i ] / l;
			p[ j ] = A[ a ] + ex * g; p[ j + 1 ] = A[ a + 1 ] + ey * g; p[ j + 2 ] = A[ a + 2 ] + ez * g;

		}

		const K = this.meta.links;
		for ( let c = 0; c < K.length; c ++ ) { // panels: neighbouring chains keep their distance

			const i = K[ c ][ 0 ] * 3, j = K[ c ][ 1 ] * 3, ex = p[ j ] - p[ i ], ey = p[ j + 1 ] - p[ i + 1 ], ez = p[ j + 2 ] - p[ i + 2 ], l = Math.sqrt( ex * ex + ey * ey + ez * ez ) || 1, g = ( l - this.linkL[ c ] ) / l * 0.4;
			p[ i ] += ex * g; p[ i + 1 ] += ey * g; p[ i + 2 ] += ez * g; p[ j ] -= ex * g; p[ j + 1 ] -= ey * g; p[ j + 2 ] -= ez * g;

		}

	}

	/**
	 * One scarf tail. Every link holds a direction that turns toward the airflow (wind minus the body's own speed, against gravity),
	 * slower toward the tip, so the cloth follows through in an S. A flag wave runs down it on top. No momentum: it can never whip.
	 */
	_tail( t, N, colliders, ground ) {

		const { p, q, ta, tb, dir, roll, L, wind, time } = this, m = t.n, back = wind.x < 0 ? - 1 : 1, lift = Math.min( this.lift, 1.2 );
		t.vs.lerp( t.v, 1 - Math.exp( - STEP * 22 ) );
		const air = 2.3 + 5.0 * lift, breeze = 1 + 0.20 * Math.sin( time * 1.1 + t.first ) + 0.10 * Math.sin( time * 2.9 );
		let rx = back * air * breeze + this.gust * 0.05 - t.vs.x;
		if ( rx * back < - 0.8 ) rx = - 0.8 * back;                            // never blown across the face
		const ry = 0.13 * air * lift - t.vs.y * 0.8, rz = 0.35 - t.vs.z, sp = Math.sqrt( rx * rx + ry * ry + rz * rz );
		let ex = rx * sp, ey = ry * sp - 6.1, ez = rz * sp;
		const el = 1 / Math.sqrt( ex * ex + ey * ey + ez * ez ); ex *= el; ey *= el; ez *= el;
		const flow = Math.min( sp, 12 ); t.phase += STEP * ( 2.6 + 1.25 * flow );
		const h = Math.max( 0.15, Math.hypot( ex, ey ) ), ux = - ey / h, uy = ex / h, amp = Math.min( 0.72, 0.17 + 0.078 * flow );
		let X = ta[ t.first * 3 ], Y = ta[ t.first * 3 + 1 ], Z = ta[ t.first * 3 + 2 ], px = 0, py = 0, pz = 0;
		for ( let c = 0; c < m; c ++ ) {

			const i = t.first + c, j = i * 3, w = c / ( m - 1 ), D = N[ i ], rest = c === 0 ? 0.60 : c === 1 ? 0.25 : 0, up = c ? 0.42 : 0, own = 1 - rest - up;
			const gx = ( tb[ j ] - ta[ j ] ) / L[ i ], gy = ( tb[ j + 1 ] - ta[ j + 1 ] ) / L[ i ], gz = ( tb[ j + 2 ] - ta[ j + 2 ] ) / L[ i ];
			const k = 1 - Math.exp( - STEP * ( 19 - 12 * w ) );
			let dx = dir[ j ], dy = dir[ j + 1 ], dz = dir[ j + 2 ];
			dx += ( ex * own + px * up + gx * rest - dx ) * k; dy += ( ey * own + py * up + gy * rest - dy ) * k; dz += ( ez * own + pz * up + gz * rest - dz ) * k;
			const s = Math.sin( t.phase - c * 0.60 ), a = amp * ( 0.12 + 0.88 * w ) * s, b = amp * 0.45 * w * Math.sin( t.phase * 0.71 - c * 0.47 + t.first );
			let lx = dx + ux * a, ly = dy + uy * a, lz = dz + b, l = L[ i ] / ( Math.sqrt( lx * lx + ly * ly + lz * lz ) || 1 );
			let x = X + lx * l, y = Y + ly * l, z = Z + lz * l;
			if ( c > 0 && D.collide ) {

				let hit = false;
				for ( let n = 0; n < colliders.length; n ++ ) {

					const C = colliders[ n ], bx = C.b.x - C.a.x, by = C.b.y - C.a.y, bz = C.b.z - C.a.z, o = Math.min( 1, Math.max( 0, ( ( x - C.a.x ) * bx + ( y - C.a.y ) * by + ( z - C.a.z ) * bz ) / Math.max( 1e-6, bx * bx + by * by + bz * bz ) ) );
					const qx = x - C.a.x - bx * o, qy = y - C.a.y - by * o, qz = z - C.a.z - bz * o, r = C.r + D.radius, l2 = qx * qx + qy * qy + qz * qz;
					if ( l2 < r * r && l2 > 1e-8 ) { const g = r / Math.sqrt( l2 ) - 1; x += qx * g; y += qy * g; z += qz * g; hit = true; }

				}

				const floor = ground( x, z ) + D.radius;
				if ( y < floor ) { y = floor; hit = true; }
				if ( hit ) { // keep the length, and let the smoothed direction learn the contact

					lx = x - X; ly = y - Y; lz = z - Z; l = L[ i ] / ( Math.sqrt( lx * lx + ly * ly + lz * lz ) || 1 );
					x = X + lx * l; y = Y + ly * l; z = Z + lz * l;
					const f = 0.25 / L[ i ]; dx += ( ( x - X ) / L[ i ] - dx ) * 0.25; dy += ( y - Y ) * f - dy * 0.25; dz += ( z - Z ) * f - dz * 0.25;

				}

			}

			dir[ j ] = dx; dir[ j + 1 ] = dy; dir[ j + 2 ] = dz; px = dx; py = dy; pz = dz;
			roll[ i ] = Math.min( 1, w * 2.6 ) * ( 1.05 + 0.34 * Math.sin( t.phase * 0.53 - c * 0.42 + t.first ) );   // the cloth's face turns to the side camera
			q[ j ] = p[ j ]; q[ j + 1 ] = p[ j + 1 ]; q[ j + 2 ] = p[ j + 2 ];
			p[ j ] = X = x; p[ j + 1 ] = Y = y; p[ j + 2 ] = Z = z;

		}

	}

}
