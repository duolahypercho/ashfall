// Pose channels -> bone transforms. Torso FK, two-bone IK with soft limits, oriented hands and feet, foot planting.
import * as THREE from 'three/webgpu';
import { BONE } from '../skeleton.js';
import { C } from './pose.js';

const D = Math.PI / 180;
const X = new THREE.Vector3( 1, 0, 0 ), Y = new THREE.Vector3( 0, 1, 0 ), Z = new THREE.Vector3( 0, 0, 1 );
const clamp = THREE.MathUtils.clamp;
const smooth = ( x ) => x * x * ( 3 - 2 * x );

// scratch: nothing below allocates per frame
const _e = new THREE.Euler(), _q = new THREE.Quaternion(), _q2 = new THREE.Quaternion();
const _v = new THREE.Vector3(), _w = new THREE.Vector3(), _u = new THREE.Vector3(), _n = new THREE.Vector3(), _p = new THREE.Vector3();
const _d1 = new THREE.Vector3(), _d2 = new THREE.Vector3(), _t = new THREE.Vector3(), _pole = new THREE.Vector3(), _palm = new THREE.Vector3(), _fing = new THREE.Vector3(), _off = new THREE.Vector3();
const _m = new THREE.Matrix4(), _s = new THREE.Vector3( 1, 1, 1 ), _root = new THREE.Matrix4();

export function eulerQ( q, yaw, pitch, roll ) { return q.setFromEuler( _e.set( pitch * D, yaw * D, roll * D, 'YXZ' ) ); }

/** Rotation whose columns are (dir, normal made perpendicular, dir x normal). */
function basis( out, dir, normal ) {

	_u.copy( dir ).normalize();
	_n.copy( normal ).addScaledVector( _u, - normal.dot( _u ) );
	if ( _n.lengthSq() < 1e-8 ) _n.set( 0, 0, 1 ).addScaledVector( _u, - _u.z );
	_n.normalize();
	_p.crossVectors( _u, _n );
	return out.makeBasis( _u, _n, _p );

}

/** Rest basis (transposed), so that `target basis * restInv` rotates the rest bone onto the target. */
const restBasis = ( dir, normal ) => basis( new THREE.Matrix4(), dir, normal ).transpose();
const align = ( q, dir, normal, inv ) => q.setFromRotationMatrix( basis( _m, dir, normal ).multiply( inv ) );

/** Two-bone IK. Returns the middle joint in `mid` and the clamped end in `end`. The end eases into full extension instead of popping. */
function ik( root, target, l1, l2, pole, soft, mid, end, normal ) {

	_t.subVectors( target, root );
	let d = _t.length();
	const L = l1 + l2;
	if ( d < 1e-5 ) { _t.set( 0, - 1, 0 ); d = 1e-5; } else _t.divideScalar( d );
	const ds = L * soft, rest = L * 0.9995 - ds;
	if ( d > ds ) d = ds + rest * ( 1 - Math.exp( - ( d - ds ) / rest ) );
	const min = Math.max( Math.abs( l1 - l2 ), L * 0.28 ); // no fully folded limbs through themselves
	if ( d < min ) d = min;
	_w.copy( pole ).addScaledVector( _t, - pole.dot( _t ) );
	if ( _w.lengthSq() < 1e-6 ) _w.set( 0, 0, 1 ).addScaledVector( _t, - _t.z );
	_w.normalize();
	const a = ( l1 * l1 - l2 * l2 + d * d ) / ( 2 * d ), h = Math.sqrt( Math.max( 0, l1 * l1 - a * a ) );
	mid.copy( root ).addScaledVector( _t, a ).addScaledVector( _w, h );
	end.copy( root ).addScaledVector( _t, d );
	normal.crossVectors( _t, _w );

}

export class Solver {

	constructor( skeleton ) {

		const S = this.sk = skeleton;
		const n = S.count;
		this.p = Array.from( { length: n }, () => new THREE.Vector3() ); // body-space joint positions
		this.q = Array.from( { length: n }, () => new THREE.Quaternion() );
		this.k = S.scale;
		const rest = S.rest, len = ( a, b ) => rest[ BONE[ a ] ].distanceTo( rest[ BONE[ b ] ] );
		const dir = ( a, b ) => rest[ BONE[ b ] ].clone().sub( rest[ BONE[ a ] ] ).normalize();
		this.legLen = len( 'thighL', 'shinL' ) + len( 'shinL', 'footL' );
		this.hipK = rest[ BONE.hips ].y / 0.965;
		this.side = [ 'L', 'R' ].map( ( s, i ) => {

			const sign = i ? - 1 : 1;
			const arm = dir( 'upperArm' + s, 'foreArm' + s ), fore = dir( 'foreArm' + s, 'hand' + s );
			const fing = dir( 'hand' + s, 'fingersA' + s );
			const palm = new THREE.Vector3( fing.y * sign, - Math.abs( fing.x ), 0 ).normalize();
			const back = new THREE.Vector3( 0, 0, - 1 ), front = new THREE.Vector3( 0, 0, 1 );
			const an = new THREE.Vector3().crossVectors( arm, back ), fn = new THREE.Vector3().crossVectors( fore, back );
			const thigh = dir( 'thigh' + s, 'shin' + s ), shin = dir( 'shin' + s, 'foot' + s );
			const thumb = rest[ BONE[ 'thumb' + s ] ].clone().sub( rest[ BONE[ 'hand' + s ] ] ).normalize();
			const toeRel = rest[ BONE[ 'toe' + s ] ].clone().sub( rest[ BONE[ 'foot' + s ] ] );
			return {
				sign, s,
				clav: BONE[ 'clavicle' + s ], ua: BONE[ 'upperArm' + s ], fa: BONE[ 'foreArm' + s ], hand: BONE[ 'hand' + s ],
				fa1: BONE[ 'fingersA' + s ], fa2: BONE[ 'fingersB' + s ], thumb: BONE[ 'thumb' + s ],
				th: BONE[ 'thigh' + s ], sh: BONE[ 'shin' + s ], ft: BONE[ 'foot' + s ], toe: BONE[ 'toe' + s ],
				l1: len( 'upperArm' + s, 'foreArm' + s ), l2: len( 'foreArm' + s, 'hand' + s ),
				t1: len( 'thigh' + s, 'shin' + s ), t2: len( 'shin' + s, 'foot' + s ),
				armInv: restBasis( arm, an ), foreInv: restBasis( fore, fn ), handInv: restBasis( fing, palm ),
				thighInv: restBasis( thigh, new THREE.Vector3().crossVectors( thigh, front ) ),
				shinInv: restBasis( shin, new THREE.Vector3().crossVectors( shin, front ) ),
				shinDir: shin.clone(), palm,
				curlAxis: new THREE.Vector3().crossVectors( fing, palm ).normalize(),
				thumbAxis: new THREE.Vector3().crossVectors( thumb, palm ).normalize(),
				toeRel,
				heel: new THREE.Vector3( 0, - 0.085 * S.scale, - 0.055 * S.scale ),
				// per frame
				ankle: new THREE.Vector3(), footQ: new THREE.Quaternion(), ball: new THREE.Vector3(), grounded: false,
				knee: new THREE.Vector3(), nrm: new THREE.Vector3(),
				// planting, world space
				lock: false, lx: 0, lz: 0, ox: 0, oz: 0, has: false, step: 1, fx: 0, fz: 0, lift: 0, rx: 0, rz: 0, ry: 0
			};

		} );
		this.drop = 0;
		this.baseY = 0;
		this.hasBase = false;
		this.tilt = new THREE.Quaternion();

	}

	reset() { this.hasBase = false; this.drop = 0; for ( const s of this.side ) { s.lock = false; s.has = false; s.step = 1; s.rx = s.rz = s.ry = 0; } }

	torso( ch, hipsY ) {

		const S = this.sk, p = this.p, q = this.q, k = this.k;
		const hips = BONE.hips, spine = BONE.spine, chest = BONE.chest, neck = BONE.neck, head = BONE.head;
		p[ hips ].set( ch[ C.hips ] * k, hipsY, ch[ C.hips + 2 ] * k );
		eulerQ( q[ hips ], ch[ C.hr ], ch[ C.hr + 1 ], ch[ C.hr + 2 ] );
		p[ spine ].copy( S.local[ spine ] ).applyQuaternion( q[ hips ] ).add( p[ hips ] );
		q[ spine ].copy( q[ hips ] ).multiply( eulerQ( _q, ch[ C.sp ], ch[ C.sp + 1 ], ch[ C.sp + 2 ] ) );
		p[ chest ].copy( S.local[ chest ] ).applyQuaternion( q[ spine ] ).add( p[ spine ] );
		q[ chest ].copy( q[ spine ] ).multiply( eulerQ( _q, ch[ C.ch ], ch[ C.ch + 1 ], ch[ C.ch + 2 ] ) );
		p[ neck ].copy( S.local[ neck ] ).applyQuaternion( q[ chest ] ).add( p[ chest ] );
		eulerQ( q[ head ], ch[ C.hd ], ch[ C.hd + 1 ], ch[ C.hd + 2 ] );
		// the neck cannot wring round: keep the head within 80 degrees of the chest
		const a = q[ chest ].angleTo( q[ head ] );
		if ( a > 1.4 ) q[ head ].rotateTowards( q[ chest ], a - 1.4 );
		q[ neck ].copy( q[ chest ] ).slerp( q[ head ], 0.45 );
		p[ head ].copy( S.local[ head ] ).applyQuaternion( q[ neck ] ).add( p[ neck ] );
		for ( const s of this.side ) p[ s.th ].copy( S.local[ s.th ] ).applyQuaternion( q[ hips ] ).add( p[ hips ] );

	}

	/** Foot targets in body space from the pose, before planting. */
	footTarget( s, ch, o ) {

		const k = this.k, w = clamp( ch[ o + 7 ], 0, 1 );
		const yaw = ch[ o + 3 ], pitch = ch[ o + 4 ], roll = ch[ o + 5 ];
		eulerQ( s.footQ, yaw, pitch, roll );
		// pivot on the ball when the heel is up, on the heel when the toes are up
		const bx = ch[ o ] * k, bz = ch[ o + 2 ] * k, lift = Math.max( 0, ch[ o + 1 ] ) * k;
		_v.set( bx, 0.028 * k + lift, bz );
		s.ball.copy( _v );
		if ( pitch >= 0 ) s.ankle.copy( s.toeRel ).applyQuaternion( s.footQ ).negate().add( _v );
		else {

			eulerQ( _q, yaw, 0, 0 );
			_w.copy( s.toeRel ).negate().add( s.heel ).applyQuaternion( _q ).add( _v ); // heel on the ground
			s.ankle.copy( s.heel ).applyQuaternion( s.footQ ).negate().add( _w );

		}
		if ( s.ankle.y < 0.06 * k ) s.ankle.y = 0.06 * k;
		s.kw = w;
		return s.grounded = w < 0.02 && ch[ o + 1 ] < 0.02;

	}

	/**
	 * Keeps grounded feet where they are in the world; a foot whose target drifts too far takes a small step there.
	 * Works on the ball of the foot, so pivots turn the heel around it.
	 */
	plant( root, facing, dt, ground, baseY, moving, allow ) {

		let gmin = 0;
		const rootH = baseY;
		for ( let i = 0; i < 2; i ++ ) {

			const s = this.side[ i ], o = this.side[ 1 - i ];
			const dx = root.x + facing * s.ball.z, dz = root.z - s.ball.x;
			let x = dx, z = dz, lift = 0;
			const on = allow && s.grounded;
			if ( on ) {

				if ( ! s.lock ) {

					// land where the foot already is, then step if that is not where the pose wants it
					if ( ! s.has ) { s.lx = dx; s.lz = dz; } else if ( Math.hypot( s.ox - dx, s.oz - dz ) < 0.2 ) { s.lx = s.ox; s.lz = s.oz; } else { s.lx = dx; s.lz = dz; s.lx += s.ox - dx; s.lz += s.oz - dz; }
					s.lock = true; s.step = 1;

				}
				const err = Math.hypot( s.lx - dx, s.lz - dz );
				if ( s.step >= 1 ) {

					const limit = moving ? 0.14 : 0.085;
					if ( err > 1.2 ) { s.lx = dx; s.lz = dz; } // teleport
					else if ( err > limit && ( o.step >= 1 || err > 0.3 ) ) { s.step = 0; s.fx = s.lx; s.fz = s.lz; s.lift = Math.min( 0.09, err * 0.3 ); }

				}
				if ( s.step < 1 ) {

					s.step = Math.min( 1, s.step + dt / 0.11 );
					const u = smooth( s.step );
					x = s.fx + ( dx - s.fx ) * u; z = s.fz + ( dz - s.fz ) * u;
					lift = Math.sin( Math.PI * s.step ) * s.lift;
					if ( s.step >= 1 ) { s.lx = x; s.lz = z; }

				} else { x = s.lx; z = s.lz; }
				s.rx = 0; s.rz = 0;

			} else {

				// leaving the ground: carry the offset from the lock and let it die away
				if ( s.lock ) { s.rx = s.ox - dx; s.rz = s.oz - dz; s.lock = false; s.step = 1; }
				const f = Math.exp( - dt * 20 );
				s.rx *= f; s.rz *= f;
				if ( Math.hypot( s.rx, s.rz ) > 1 ) s.rx = s.rz = 0;
				x = dx + s.rx; z = dz + s.rz;

			}
			s.planted = on && s.step >= 1;
			s.ox = x; s.oz = z; s.has = true;

			const gh = ground( x, z ) - rootH;
			const near = on ? 1 : 1 - clamp( ( s.ankle.y - 0.1 * this.k ) / ( 0.35 * this.k ), 0, 1 ); // airborne feet ignore the ground shape
			s.ry += ( gh * near - s.ry ) * ( on ? 1 : Math.min( 1, dt * 15 ) );
			// back to body space
			const ndx = - ( z - root.z ) - s.ball.x, ndz = ( x - root.x ) * facing - s.ball.z;
			s.ankle.x += ndx; s.ankle.z += ndz; s.ankle.y += s.ry + lift;
			s.ball.x += ndx; s.ball.z += ndz;
			if ( on ) {

				gmin = Math.min( gmin, s.ry );
				// align to the slope
				const hx = ( ground( x + 0.08, z ) - ground( x - 0.08, z ) ) / 0.16, hz = ( ground( x, z + 0.08 ) - ground( x, z - 0.08 ) ) / 0.16;
				if ( hx || hz ) {

					_v.set( hz, 1, - hx * facing ).normalize(); // world normal (-hx, 1, -hz) in body axes
					this.tilt.setFromUnitVectors( Y, _v );
					_q.copy( s.footQ ).premultiply( this.tilt );
					// keep the ball where it is while the foot tilts
					_w.copy( s.toeRel ).applyQuaternion( s.footQ );
					_u.copy( s.toeRel ).applyQuaternion( _q );
					s.ankle.add( _w ).sub( _u );
					s.footQ.copy( _q );

				}

			}

		}
		return gmin;

	}

	/** channels -> this.p / this.q (body space). `env` = { root, facing, dt, ground, grounded, moving, plant } */
	solve( ch, env ) {

		const S = this.sk, p = this.p, q = this.q, k = this.k;
		const [ L, R ] = this.side;
		const hipsY = ch[ C.hips + 1 ] * this.hipK * k;
		this.torso( ch, hipsY );
		this.footTarget( L, ch, C.FL );
		this.footTarget( R, ch, C.FR );
		const spin = Math.abs( ch[ C.spin ] ) + Math.abs( ch[ C.spin + 1 ] ) + Math.abs( ch[ C.spin + 2 ] );

		// hip-relative (kicking / airborne) feet
		for ( let i = 0; i < 2; i ++ ) {

			const s = this.side[ i ], o = i ? C.FR : C.FL;
			if ( s.kw > 0 ) {

				_v.set( ch[ o + 8 ], ch[ o + 9 ], ch[ o + 10 ] ).multiplyScalar( this.legLen ).add( p[ s.th ] );
				_w.copy( s.ankle ); s.ankle.lerp( _v, s.kw ); s.ball.x += s.ankle.x - _w.x; s.ball.z += s.ankle.z - _w.z;
				if ( s.ankle.y < 0.07 * k ) s.ankle.y = 0.07 * k;
				// (ball already moved with the ankle)

			}

		}

		const gmin = this.plant( env.root, env.facing, env.dt, env.ground, env.baseY, env.moving, env.grounded && env.plant && spin < 1 );

		// pelvis: follow the lowest foot, and sink as far as needed for planted legs to reach
		let need = - gmin;
		for ( const s of this.side ) {

			if ( ! s.grounded || ! env.grounded ) continue;
			const h = Math.hypot( s.ankle.x - p[ s.th ].x, s.ankle.z - p[ s.th ].z ), L2 = ( s.t1 + s.t2 ) * 0.985;
			const over = ( p[ s.th ].y - s.ankle.y ) - Math.sqrt( Math.max( 0.01, L2 * L2 - h * h ) );
			if ( over > need ) need = over;

		}
		need = Math.min( need, 0.3 );
		this.drop = need > this.drop ? need : this.drop + ( need - this.drop ) * Math.min( 1, env.dt * 12 );
		if ( Math.abs( this.drop ) > 1e-5 ) this.torso( ch, hipsY - this.drop );

		for ( let i = 0; i < 2; i ++ ) this.leg( this.side[ i ], ch, i ? C.FR : C.FL );
		for ( let i = 0; i < 2; i ++ ) this.arm( this.side[ i ], ch, i ? C.HR : C.HL );

		// tumbling: rotate the finished figure about the pelvis
		if ( spin > 1e-3 ) {

			eulerQ( _q, ch[ C.spin + 1 ], ch[ C.spin ], ch[ C.spin + 2 ] );
			const c = _off.copy( p[ BONE.hips ] );
			let low = Infinity;
			for ( let i = 0; i < S.count; i ++ ) {

				p[ i ].sub( c ).applyQuaternion( _q ).add( c ); q[ i ].premultiply( _q );
				if ( p[ i ].y < low ) low = p[ i ].y;

			}
			if ( low < 0.09 * k ) for ( let i = 0; i < S.count; i ++ ) p[ i ].y += 0.09 * k - low;

		}

	}

	leg( s, ch, o ) {

		const S = this.sk, p = this.p, q = this.q, k = this.k, w = s.kw;
		// knees follow the foot and pelvis unless the pose says otherwise
		_pole.set( 0, 0, 1 ).applyQuaternion( q[ BONE.hips ] );
		_v.set( 0, 0, 1 ).applyQuaternion( _q.setFromAxisAngle( Y, ch[ o + 3 ] * D ) );
		_pole.multiplyScalar( 0.35 ).addScaledVector( _v, 1 - w * 0.6 );
		_pole.x += s.sign * 0.12 + ch[ o + 11 ] * 3; _pole.y += ch[ o + 12 ] * 3; _pole.z += ch[ o + 13 ] * 3;
		ik( p[ s.th ], s.ankle, s.t1, s.t2, _pole, 0.99, p[ s.sh ], p[ s.ft ], s.nrm );
		_d1.subVectors( p[ s.sh ], p[ s.th ] );
		align( q[ s.th ], _d1, s.nrm, s.thighInv );
		_d2.subVectors( p[ s.ft ], p[ s.sh ] );
		align( q[ s.sh ], _d2, s.nrm, s.shinInv );

		q[ s.ft ].copy( s.footQ );
		if ( w > 0 ) {

			_q.copy( q[ s.sh ] ).multiply( eulerQ( _q2, 0, ch[ o + 4 ], ch[ o + 5 ] ) );
			q[ s.ft ].slerp( _q, w );

		}
		p[ s.toe ].copy( S.local[ s.toe ] ).applyQuaternion( q[ s.ft ] ).add( p[ s.ft ] );
		// a low sweeping foot must not dig its toes into the floor: bend the ankle up instead
		const floor = 0.022 * k + Math.min( 0, s.ry );
		if ( w > 0 && p[ s.toe ].y < floor ) {

			_v.subVectors( p[ s.toe ], p[ s.ft ] );
			const len = _v.length(), dy = clamp( floor - p[ s.ft ].y, - len, len ), flat = Math.hypot( _v.x, _v.z ) || 1e-4, nf = Math.sqrt( len * len - dy * dy );
			_w.set( _v.x / flat * nf, dy, _v.z / flat * nf );
			q[ s.ft ].premultiply( _q.setFromUnitVectors( _v.normalize(), _w.normalize() ) );
			p[ s.toe ].copy( S.local[ s.toe ] ).applyQuaternion( q[ s.ft ] ).add( p[ s.ft ] );

		}
		// toes stay flat on the floor when the heel lifts
		const flat = s.grounded ? - Math.max( 0, ch[ o + 4 ] ) : 0;
		q[ s.toe ].copy( q[ s.ft ] ).multiply( _q.setFromAxisAngle( X, ( flat + ch[ o + 6 ] ) * D ) );

	}

	arm( s, ch, o ) {

		const S = this.sk, p = this.p, q = this.q;
		const chest = BONE.chest, sign = s.sign;
		_off.set( ch[ o ], ch[ o + 1 ], ch[ o + 2 ] );
		// clavicle: shrugs with a raised arm, protracts into a reach
		p[ s.clav ].copy( S.local[ s.clav ] ).applyQuaternion( q[ chest ] ).add( p[ chest ] );
		const up = clamp( _off.y + 0.25, - 0.15, 1.2 ) * 26 * D, fwd = clamp( _off.z - 0.25, - 0.5, 0.9 ) * 24 * D;
		_q.setFromAxisAngle( Z, sign * up );
		_q2.setFromAxisAngle( Y, - sign * fwd );
		q[ s.clav ].copy( q[ chest ] ).multiply( _q2 ).multiply( _q );
		p[ s.ua ].copy( S.local[ s.ua ] ).applyQuaternion( q[ s.clav ] ).add( p[ s.clav ] );

		const L = s.l1 + s.l2;
		_v.copy( _off ).multiplyScalar( L ).add( p[ s.ua ] );
		// hands do not pass through the torso: push targets out of a vertical capsule around the spine
		_w.copy( p[ BONE.spine ] ).lerp( p[ BONE.neck ], clamp( ( _v.y - p[ BONE.spine ].y ) / Math.max( 0.1, p[ BONE.neck ].y - p[ BONE.spine ].y ), 0, 1 ) );
		_u.subVectors( _v, _w );
		const rad = 0.19 * this.k, dl = _u.length();
		if ( dl < rad ) { if ( dl < 1e-4 ) _u.set( sign, 0, 1 ); _v.copy( _w ).addScaledVector( _u.normalize(), rad ); }
		if ( _v.y < 0.05 ) _v.y = 0.05;

		_pole.set( ch[ o + 3 ], ch[ o + 4 ], ch[ o + 5 ] );
		ik( p[ s.ua ], _v, s.l1, s.l2, _pole, 0.95, p[ s.fa ], p[ s.hand ], s.nrm );
		_d1.subVectors( p[ s.fa ], p[ s.ua ] );
		align( q[ s.ua ], _d1, s.nrm, s.armInv );
		_d2.subVectors( p[ s.hand ], p[ s.fa ] ).normalize();
		align( q[ s.fa ], _d2, s.nrm, s.foreInv );

		// hand: fingers continue the forearm, bent by flex, palm as authored; the forearm takes half the twist
		_palm.set( ch[ o + 6 ], ch[ o + 7 ], ch[ o + 8 ] ).normalize();
		_w.copy( s.palm ).applyQuaternion( q[ s.fa ] );
		_w.addScaledVector( _d2, - _w.dot( _d2 ) ).normalize();
		_palm.addScaledVector( _d2, - _palm.dot( _d2 ) ).addScaledVector( _w, 0.12 ).normalize();
		const tw = Math.atan2( _u.crossVectors( _w, _palm ).dot( _d2 ), _w.dot( _palm ) );
		q[ s.fa ].premultiply( _q.setFromAxisAngle( _d2, clamp( tw, - 2.4, 2.4 ) * 0.5 ) );
		const fl = ch[ o + 9 ] * D, cf = Math.cos( fl ), sf = Math.sin( fl );
		_fing.copy( _d2 ).multiplyScalar( cf ).addScaledVector( _palm, sf );
		_palm.multiplyScalar( cf ).addScaledVector( _d2, - sf );
		align( q[ s.hand ], _fing, _palm, s.handInv );

		const a = clamp( ch[ o + 10 ], 0, 1 ), b = clamp( ch[ o + 11 ], 0, 1 );
		p[ s.fa1 ].copy( S.local[ s.fa1 ] ).applyQuaternion( q[ s.hand ] ).add( p[ s.hand ] );
		q[ s.fa1 ].copy( q[ s.hand ] ).multiply( _q.setFromAxisAngle( s.curlAxis, a * 85 * D ) );
		p[ s.fa2 ].copy( S.local[ s.fa2 ] ).applyQuaternion( q[ s.fa1 ] ).add( p[ s.fa1 ] );
		q[ s.fa2 ].copy( q[ s.fa1 ] ).multiply( _q.setFromAxisAngle( s.curlAxis, b * 95 * D ) );
		p[ s.thumb ].copy( S.local[ s.thumb ] ).applyQuaternion( q[ s.hand ] ).add( p[ s.hand ] );
		q[ s.thumb ].copy( q[ s.hand ] ).multiply( _q.setFromAxisAngle( s.thumbAxis, ( a * 0.6 + b * 0.4 ) * 65 * D ) );

	}

	/** Body space -> world matrices. facing -1 mirrors across X. */
	write( world, root, facing, baseY ) {

		// rotate body +z onto world +x (90 degrees about Y), then mirror
		_root.set( 0, 0, facing, root.x, 0, 1, 0, baseY, - 1, 0, 0, root.z, 0, 0, 0, 1 );
		for ( let i = 0; i < this.sk.count; i ++ ) world[ i ].compose( this.p[ i ], this.q[ i ], _s ).premultiply( _root );

	}

}

