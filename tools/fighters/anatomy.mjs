// Parametric anime anatomy around the shared skeleton: muscle shapes as SDFs, plus the analytic skin weights every layer uses.
// Lengths are written for the 1.80 m base figure and scaled by the build, so both fighters share this file.
import { makeSkeleton, BUILDS, BONE } from '../../src/fighters/skeleton.js';
import { smin, smax, ss, sat, ellipsoid, roundCone, sphere, box, blend, frame, add, mul, norm } from './sdf.mjs';

const { abs, sqrt, exp } = Math;
const DEG = Math.PI / 180, AX = Math.cos( 40 * DEG ), AY = - Math.sin( 40 * DEG );

// Bones appended after the skeleton: half of the hand's / upper arm's twist, so forearms and shoulders do not wring.
export const TWIST = { foreTwistL: 27, foreTwistR: 28, armTwistL: 29, armTwistR: 30 };
export const FIRST_CHAIN = 31;

export function anatomy( id, o = {} ) {

	const m = { bulk: 1, chest: 1, waist: 1, arms: 1, hands: 1.08, neck: 1, ...o };
	const build = BUILDS[ id ], sk = makeSkeleton( build ), k = sk.scale, lift = 0.925 * ( build.legs - 1 );
	const rest = ( n ) => sk.rest[ BONE[ n ] ].toArray();
	const wide = 1 + ( build.shoulders - 1 ) * 0.85;

	const S = rest( 'upperArmL' ), A = [ AX, AY, 0 ], OUT = [ - AY, AX, 0 ];
	const T = ( x, y, z ) => [ x * wide * k, ( y + lift ) * k, z * k * ( 1 + ( m.bulk - 1 ) * 0.6 ) ];                 // torso point
	const N = ( x, y, z ) => [ x * k, ( y + lift ) * k, z * k ];                                                          // neck, head: not widened
	const L = ( x, y, z ) => [ x * k, y * build.legs * k, z * k ];                                                         // leg point
	const arm = ( t, u = 0, v = 0 ) => [ S[ 0 ] + ( A[ 0 ] * t + OUT[ 0 ] * u ) * k, S[ 1 ] + ( A[ 1 ] * t + OUT[ 1 ] * u ) * k, S[ 2 ] + v * k ]; // along, outward, forward
	const armAxes = [ A, OUT, [ 0, 0, 1 ] ];
	const R = ( ...r ) => r.map( ( v ) => v * k * m.bulk );
	const armT = ( x, y, z ) => { const dx = abs( x ) - S[ 0 ], dy = y - S[ 1 ]; return ( dx * A[ 0 ] + dy * A[ 1 ] ) / k; };
	const armUV = ( x, y, z ) => { const dx = abs( x ) - S[ 0 ], dy = y - S[ 1 ]; return [ ( dx * OUT[ 0 ] + dy * OUT[ 1 ] ) / k, ( z - S[ 2 ] ) / k ]; };

	// ---- torso ------------------------------------------------------------------------------------
	const w = wide, ch = m.chest, wa = m.waist;
	const ribs = ellipsoid( T( 0, 1.335, - 0.008 ), [ 0.142 * w * k * ch, 0.178 * k, 0.104 * k * m.bulk * ch ] );
	const girdle = ellipsoid( T( 0.075, 1.425, - 0.020 ), [ 0.110 * w * k, 0.058 * k * m.bulk, 0.070 * k * m.bulk ], frame( 0, 0, - 10 ) );
	const belly = ellipsoid( T( 0, 1.150, 0.006 ), [ 0.112 * w * k * wa, 0.170 * k, 0.082 * k * m.bulk * wa ] );
	const pelvis = ellipsoid( T( 0, 0.985, 0 ), [ 0.142 * k * ( 1 + ( w - 1 ) * 0.5 ) * wa, 0.105 * k, 0.100 * k * m.bulk ] );
	const glute = sphere( T( 0.066, 0.935, - 0.052 ), 0.082 * k );
	const lat = ellipsoid( T( 0.108, 1.315, - 0.036 ), [ 0.046 * w * k * ch, 0.120 * k, 0.066 * k * m.bulk ], frame( 0, 0, - 12 ) );
	const pec = ellipsoid( T( 0.070, 1.392, 0.060 ), [ 0.076 * w * k * ch, 0.054 * k * m.bulk, 0.040 * k * m.bulk ], frame( - 14, 24, - 8 ) );
	const trap = roundCone( N( 0.026, 1.555, - 0.034 ), T( 0.150, 1.478, - 0.026 ), 0.032 * k * m.neck, 0.030 * k * m.bulk );
	const neckS = roundCone( N( 0, 1.455, - 0.022 ), N( 0, 1.605, 0.000 ), 0.058 * k * m.neck, 0.050 * k * m.neck );
	const scm = roundCone( N( 0.046, 1.585, - 0.014 ), N( 0.012, 1.468, 0.030 ), 0.012 * k, 0.010 * k );
	const clav = roundCone( N( 0.018, 1.468, 0.036 ), T( 0.150, 1.488, 0.004 ), 0.009 * k, 0.009 * k );
	const abdomen = ( x, y, z ) => { // six-pack relief, front only: returns metres to add to the distance (positive = groove)

		const ax = abs( x ) / ( k * w ), h = y / k - lift, front = ss( 0.02, 0.06, z / k );
		if ( front === 0 || h < 1.0 || h > 1.34 ) return 0;
		const mid = exp( - ( ( ax / 0.007 ) ** 2 ) ) * ss( 1.0, 1.05, h ) * ss( 1.36, 1.30, h );
		const side = exp( - ( ( ( ax - 0.060 - ( h - 1.1 ) * 0.06 ) / 0.010 ) ** 2 ) ) * ss( 1.02, 1.08, h ) * ss( 1.31, 1.25, h );
		let rows = 0; for ( const r of [ 1.105, 1.165, 1.228 ] ) rows += exp( - ( ( ( h - r - ax * 0.15 ) / 0.006 ) ** 2 ) );
		return front * k * ( 0.0045 * mid + 0.0040 * side + 0.0036 * rows * ss( 0.066, 0.050, ax ) );

	};
	const torso = ( x, y, z ) => {

		const ax = abs( x );
		let d = smin( ribs( ax, y, z ), belly( ax, y, z ), 0.055 * k );
		d = smin( d, pelvis( ax, y, z ), 0.05 * k );
		d = smin( d, glute( ax, y, z ), 0.03 * k );
		d = smin( d, girdle( ax, y, z ), 0.045 * k );
		d = smin( d, lat( ax, y, z ), 0.030 * k );
		d = smin( d, neckS( ax, y, z ), 0.030 * k );
		d = smin( d, trap( ax, y, z ), 0.040 * k );
		d = smin( d, pec( ax, y, z ), 0.016 * k );
		d = smin( d, clav( ax, y, z ), 0.016 * k );
		d = smin( d, scm( ax, y, z ), 0.014 * k );
		return d + abdomen( x, y, z );

	};

	// ---- arm (left side, call with |x|) --------------------------------------------------------------
	const am = m.arms * m.bulk, ar = ( v ) => v * k * am;
	const delt = ellipsoid( arm( 0.030, 0.010, 0.002 ), [ ar( 0.074 ), ar( 0.050 ), ar( 0.057 ) ], armAxes );
	const upper = roundCone( arm( 0.00, - 0.004, 0 ), arm( 0.285, 0, 0 ), ar( 0.046 ), ar( 0.036 ) );
	const biceps = ellipsoid( arm( 0.165, 0.002, 0.018 ), [ 0.082 * k, ar( 0.032 ), ar( 0.031 ) ], armAxes );
	const triceps = ellipsoid( arm( 0.145, 0.000, - 0.020 ), [ 0.095 * k, ar( 0.034 ), ar( 0.030 ) ], armAxes );
	const fore = roundCone( arm( 0.285, 0, 0 ), arm( 0.535, 0, 0 ), ar( 0.036 ), ar( 0.0245 ) );
	const brach = ellipsoid( arm( 0.352, 0.012, 0.010 ), [ 0.088 * k, ar( 0.031 ), ar( 0.032 ) ], armAxes );
	const flexor = ellipsoid( arm( 0.350, - 0.012, - 0.006 ), [ 0.085 * k, ar( 0.029 ), ar( 0.030 ) ], armAxes );
	const elbow = sphere( arm( 0.292, 0.004, - 0.020 ), ar( 0.022 ) );
	const armS = ( ax, y, z ) => {

		let d = smin( upper( ax, y, z ), fore( ax, y, z ), 0.03 * k );
		d = smin( d, biceps( ax, y, z ), 0.014 * k );
		d = smin( d, triceps( ax, y, z ), 0.014 * k );
		d = smin( d, brach( ax, y, z ), 0.022 * k );
		d = smin( d, flexor( ax, y, z ), 0.022 * k );
		d = smin( d, elbow( ax, y, z ), 0.018 * k );
		return smin( d, delt( ax, y, z ), 0.016 * k );

	};
	const body = ( x, y, z ) => { const ax = abs( x ); return smin( torso( x, y, z ), armS( ax, y, z ), 0.026 * k ); };

	// ---- hand (left) ------------------------------------------------------------------------------------
	// palm normal is -OUT, fingers run along A, the thumb side is +z
	const hs = m.hands, H = ( t, u, v ) => arm( 0.545 + ( t - 0.545 ) * ( t < 0.63 ? 1 : 1 ), u * hs, v * hs ), hr = ( v ) => v * k * hs;
	const palm = box( H( 0.594, 0.000, 0.001 ), [ 0.044 * k, hr( 0.0165 ), hr( 0.041 ) ], hr( 0.0145 ), armAxes );
	const heel = ellipsoid( H( 0.572, - 0.006, 0.020 ), [ 0.030 * k, hr( 0.018 ), hr( 0.021 ) ], armAxes );
	const wrist = roundCone( arm( 0.525, 0, 0 ), H( 0.580, 0, 0 ), ar( 0.0245 ), hr( 0.021 ) );
	const fz = [ 0.0315, 0.0105, - 0.0105, - 0.0305 ], fr = [ 0.0098, 0.0104, 0.0098, 0.0088 ], fl = [ 0.716, 0.724, 0.718, 0.702 ];
	const fingers = [], knuckles = [];
	for ( let i = 0; i < 4; i ++ ) {

		const spread = 1 + 0.05 * ( i - 1.5 ), z = fz[ i ];
		fingers.push( blend( 0.006 * k, roundCone( H( 0.626, 0.001, z ), H( 0.672, 0, z * 1.04 ), hr( fr[ i ] * 1.08 ), hr( fr[ i ] ) ), roundCone( H( 0.672, 0, z * 1.04 ), H( fl[ i ], - 0.001, z * 1.05 * spread ), hr( fr[ i ] ), hr( fr[ i ] * 0.80 ) ) ) );
		knuckles.push( sphere( H( 0.630, 0.007, z ), hr( fr[ i ] * 1.05 ) ) );

	}
	const thumb = blend( 0.008 * k, roundCone( H( 0.560, - 0.006, 0.022 ), H( 0.604, - 0.012, 0.052 ), hr( 0.0165 ), hr( 0.0118 ) ), roundCone( H( 0.604, - 0.012, 0.052 ), H( 0.644, - 0.016, 0.062 ), hr( 0.0118 ), hr( 0.0092 ) ) );
	const palmS = ( ax, y, z ) => { let d = smin( palm( ax, y, z ), wrist( ax, y, z ), 0.020 * k ); d = smin( d, heel( ax, y, z ), 0.014 * k ); for ( const q of knuckles ) d = smin( d, q( ax, y, z ), 0.007 * k ); return d; };
	const fingerS = ( ax, y, z ) => { let d = Infinity; for ( const f of fingers ) d = Math.min( d, f( ax, y, z ) ); return d; };
	const hand = ( ax, y, z ) => smin( smin( palmS( ax, y, z ), fingerS( ax, y, z ), 0.007 * k ), thumb( ax, y, z ), 0.012 * k );

	// ---- legs (left) --------------------------------------------------------------------------------------
	const thigh = roundCone( L( 0.094, 0.905, - 0.002 ), L( 0.100, 0.505, 0.010 ), 0.086 * k * m.bulk, 0.050 * k * m.bulk );
	const quad = ellipsoid( L( 0.098, 0.720, 0.026 ), [ 0.056 * k * m.bulk, 0.165 * k, 0.050 * k * m.bulk ] );
	const shin = roundCone( L( 0.100, 0.505, 0.010 ), L( 0.104, 0.090, - 0.010 ), 0.048 * k * m.bulk, 0.031 * k );
	const calf = ellipsoid( L( 0.104, 0.375, - 0.024 ), [ 0.046 * k * m.bulk, 0.120 * k, 0.045 * k * m.bulk ] );
	const leg = ( ax, y, z ) => smin( smin( smin( thigh( ax, y, z ), quad( ax, y, z ), 0.03 * k ), shin( ax, y, z ), 0.03 * k ), calf( ax, y, z ), 0.03 * k );

	// ---- skin weights ----------------------------------------------------------------------------------------
	const hipY = rest( 'thighL' )[ 1 ], kneeY = rest( 'shinL' )[ 1 ], ankleY = rest( 'footL' )[ 1 ], toeZ = rest( 'toeL' )[ 2 ];
	/** region: 'auto' | 'torso' | 'arm' | 'leg' | 'head'. Returns Float32Array over skeleton + twist bones. */
	const weights = ( x, y, z, { region = 'auto', armRadius = 0.09, split = 0.030 } = {} ) => { // split = half width of the left/right leg blend

		const W = new Float32Array( FIRST_CHAIN ), s = x >= 0 ? 'L' : 'R', ax = abs( x ), put = ( n, v ) => { W[ BONE[ n ] ?? TWIST[ n ] ] += v; };
		if ( region === 'head' ) { put( 'head', 1 ); return W; }
		const t = armT( x, y, z ), [ u, v ] = armUV( x, y, z ), rad = sqrt( u * u + v * v );
		let arms = region === 'torso' || region === 'leg' ? 0 : ss( - 0.055, 0.075, t );
		if ( region === 'auto' ) arms *= ss( armRadius + 0.055, armRadius, rad );
		if ( arms > 0 ) {

			const el = ss( 0.245, 0.325, t ), wr = ss( 0.525, 0.565, t ), fa = ss( 0.619, 0.641, t ), fb = ss( 0.664, 0.680, t );
			const up = 1 - el, fo = el * ( 1 - wr ), tw = ss( 0.33, 0.53, t ), ut = ss( 0.16, 0.02, t );
			put( 'upperArm' + s, arms * up * ( 1 - ut * 0.5 ) ); put( 'armTwist' + s, arms * up * ut * 0.5 );
			put( 'foreArm' + s, arms * fo * ( 1 - tw ) ); put( 'foreTwist' + s, arms * fo * tw );
			const th = region === 'thumb' ? ss( 0.565, 0.595, t ) : 0;
			put( 'thumb' + s, arms * wr * th );
			put( 'hand' + s, arms * wr * ( 1 - th ) * ( 1 - fa ) ); put( 'fingersA' + s, arms * wr * ( 1 - th ) * fa * ( 1 - fb ) ); put( 'fingersB' + s, arms * wr * ( 1 - th ) * fa * fb );

		}

		const rest1 = 1 - arms;
		if ( rest1 > 0 ) {

			const h = y / k - lift;
			const legs = region === 'torso' ? 0 : ss( hipY + 0.035 * k, hipY - 0.105 * k, y );
			const right = region === 'leg' ? ( x >= 0 ? 0 : 1 ) : ss( split * k, - split * k, x );
			for ( const [ q, side ] of [ [ 1 - right, 'L' ], [ right, 'R' ] ] ) {

				if ( q * legs <= 0 ) continue;
				const kn = ss( kneeY + 0.055 * k, kneeY - 0.045 * k, y ), an = ss( ankleY + 0.030 * k, ankleY - 0.018 * k, y ), to = ss( toeZ - 0.022 * k, toeZ + 0.018 * k, z );
				const g = rest1 * legs * q;
				put( 'thigh' + side, g * ( 1 - kn ) ); put( 'shin' + side, g * kn * ( 1 - an ) ); put( 'foot' + side, g * kn * an * ( 1 - to ) ); put( 'toe' + side, g * kn * an * to );

			}
			const g = rest1 * ( 1 - legs ), sp = ss( 1.025, 1.135, h ), cs = ss( 1.185, 1.300, h ), nk = ss( 1.478, 1.530, h ) * ss( 0.110, 0.070, ax / k ), hd = ss( 1.568, 1.602, h );
			const cl = ss( 0.045, 0.135, ax / ( k * wide ) ) * ss( 1.35, 1.44, h ) * 0.65;
			put( 'hips', g * ( 1 - sp ) ); put( 'spine', g * sp * ( 1 - cs ) );
			put( 'chest', g * cs * ( 1 - nk ) * ( 1 - cl ) ); put( 'clavicle' + s, g * cs * ( 1 - nk ) * cl );
			put( 'neck', g * cs * nk * ( 1 - hd ) ); put( 'head', g * cs * nk * hd );

		}

		return W;

	};

	return { id, build, sk, k, lift, wide, m, S, A, OUT, armAxes, T, N, L, arm, H, R, armT, armUV, rest, torso, armS, body, palmS, fingerS, thumb, hand, neckS, leg, weights, hipY, kneeY, ankleY };

}
