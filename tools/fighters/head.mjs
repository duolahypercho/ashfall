// Stylised anime head. Coordinates are relative to the head bone, in metres of the base figure: chin at -0.024, crown at 0.213, +z = face.
// Eyes, brows and mouth are drawn by the face texture; the geometry only gives clean masses, a small nose and a sharp jaw.
import { smin, smax, ss, sat, ellipsoid, roundCone, sphere, blend, frame, rand, norm, add, mul, sub, lerp3 } from './sdf.mjs';
import { sweep } from './mesh.mjs';

const { abs, sin, cos, sqrt, PI } = Math;

export function head( an, o = {} ) {

	const p = { jaw: 1, chin: 1, brow: 1, nose: 1, wings: 0, width: 1, ears: 'round', scale: 1.03, soft: 0.38, ...o };
	const O = an.rest( 'head' ), s = an.k * p.scale;
	const P = ( x, y, z ) => [ O[ 0 ] + x * s, O[ 1 ] + y * s, O[ 2 ] + z * s ], r = ( ...v ) => v.map( ( q ) => q * s ), W = p.width;

	const cranium = ellipsoid( P( 0, 0.120, - 0.014 ), r( 0.0765 * W, 0.093, 0.100 ) );
	const face = ellipsoid( P( 0, 0.066, 0.018 ), r( 0.0615 * W, 0.080, 0.0660 ) );
	const jaw = roundCone( P( 0.0440 * W * p.jaw, 0.030, 0.002 ), P( 0.0090 * p.chin, - 0.0090, 0.0670 ), 0.0180 * s, 0.0125 * s );
	const chin = sphere( P( 0.0035 * p.chin, - 0.0095, 0.0715 ), 0.0132 * s * ( 0.6 + 0.4 * p.chin ) );
	const cheek = sphere( P( 0.0365 * W, 0.050, 0.0445 ), 0.0268 * s );
	const brow = ellipsoid( P( 0.027 * W, 0.0985, 0.0715 ), r( 0.027, 0.0080, 0.0140 * p.brow ), frame( 0, 22, 6 ) );
	const socket = ellipsoid( P( 0.0325 * W, 0.0725, 0.0965 ), r( 0.0245, 0.0155, 0.0150 ), frame( 0, 20, 0 ) );
	const bridge = roundCone( P( 0, 0.0840, 0.0815 ), P( 0, 0.0490, 0.0860 + 0.0130 * p.nose ), 0.0040 * s, ( 0.0036 + 0.0020 * p.nose ) * s );
	const wing = sphere( P( 0.0082, 0.0475, 0.0910 ), 0.0058 * s );
	const muzzle = ellipsoid( P( 0, 0.0170, 0.0690 ), r( 0.0260, 0.0170, 0.0165 ) );
	const ear = blend( 0.006 * s, ellipsoid( P( 0.0765 * W, 0.066, - 0.010 ), r( 0.0085, 0.0290, 0.0180 ), frame( 12, - 18, - 8 ) ), sphere( P( 0.0735 * W, 0.040, - 0.004 ), 0.0085 * s ) );
	const earTip = roundCone( P( 0.0775 * W, 0.078, - 0.018 ), P( 0.1080 * W, 0.122, - 0.056 ), 0.0135 * s, 0.0024 * s );
	const concha = ellipsoid( P( 0.0870 * W, 0.066, - 0.004 ), r( 0.0065, 0.0180, 0.0105 ), frame( 12, - 18, - 8 ) );

	const mass = ( ax, y, z, q ) => { // q scales the blending: larger = simpler

		let d = smin( cranium( ax, y, z ), face( ax, y, z ), 0.030 * s * q );
		d = smin( d, jaw( ax, y, z ), 0.024 * s * q );
		d = smin( d, chin( ax, y, z ), 0.014 * s * q );
		return smin( d, cheek( ax, y, z ), 0.022 * s * q );

	};
	const skull = ( x, y, z ) => {

		const ax = abs( x );
		let d = mass( ax, y, z, 1 );
		d = smin( d, muzzle( ax, y, z ), 0.018 * s );
		d = smin( d, brow( ax, y, z ), 0.014 * s );
		d = smax( d, - socket( ax, y, z ), 0.012 * s );
		d = smin( d, bridge( ax, y, z ), 0.0085 * s );
		return p.wings ? smin( d, wing( ax, y, z ), 0.0055 * s ) : d;

	};
	const earS = ( x, y, z ) => { const ax = abs( x ); let d = ear( ax, y, z ); if ( p.ears === 'pointed' ) d = smin( d, earTip( ax, y, z ), 0.010 * s ); return smax( d, - concha( ax, y, z ), 0.004 * s ); };
	const full = ( x, y, z ) => smin( skull( x, y, z ), earS( x, y, z ), 0.004 * s );
	/** Shading source: big soft masses, so the terminator is one clean line. */
	const shade = ( x, y, z ) => { const ax = abs( x ); return smin( smin( mass( ax, y, z, 1.9 ), bridge( ax, y, z ), 0.014 * s ), earS( x, y, z ), 0.004 * s ); };
	const round = { c: P( 0, 0.070, - 0.004 ), k: ( x, y, z ) => p.soft * ss( 0.0, 0.05 * s, z - O[ 2 ] ) * ( abs( x ) > 0.070 * W * s ? 0 : 1 ) };

	// ---- scalp and hair locks ----------------------------------------------------------------------------
	const C = [ 0, 0.112, - 0.014 ], SR = [ 0.0785 * W, 0.100, 0.104 ];
	/** Point and normal on the scalp. azimuth 0 = front, 90 = character's left, 180 = back; elevation 90 = crown. Degrees. */
	const scalp = ( az, el, out = 0 ) => {

		const a = az * PI / 180, e = el * PI / 180, d = [ sin( a ) * cos( e ), sin( e ), cos( a ) * cos( e ) ];
		const q = [ C[ 0 ] + d[ 0 ] * SR[ 0 ], C[ 1 ] + d[ 1 ] * SR[ 1 ], C[ 2 ] + d[ 2 ] * SR[ 2 ] ], n = norm( [ d[ 0 ] / SR[ 0 ], d[ 1 ] / SR[ 1 ], d[ 2 ] / SR[ 2 ] ] );
		return { q: add( q, mul( n, out ) ), n };

	};
	/** Hair shell over the cranium, cut at the hairline(az) = lowest elevation in degrees. */
	const cap = ( thick, hairline ) => ( x, y, z ) => {

		const lx = ( x - O[ 0 ] ) / s, ly = ( y - O[ 1 ] ) / s, lz = ( z - O[ 2 ] ) / s;
		const d = cranium( abs( x ), y, z ) - thick * s, dx = ( lx - C[ 0 ] ) / SR[ 0 ], dy = ( ly - C[ 1 ] ) / SR[ 1 ], dz = ( lz - C[ 2 ] ) / SR[ 2 ];
		const az = Math.atan2( dx, dz ) * 180 / PI, el = Math.atan2( dy, sqrt( dx * dx + dz * dz ) ) * 180 / PI;
		return smax( d, ( hairline( abs( az ) ) - el ) * PI / 180 * 0.09 * s, 0.006 * s );

	};

	/**
	 * One spiky lock. Either from = (az, el) with dir = initial direction (mixed with the scalp normal) and bend = where the tip is pulled to,
	 * or pts = four explicit points in head space. The section is a flat diamond with a ridge, so every lock has one light and one shade plane.
	 */
	const lock = ( { az = 0, el = 0, pts, normal, len = 0, width, dir = [ 0, 0, 0 ], bend = [ 0, 0, 0 ], flat = 0.55, sink = 0.012, power = 0.85, belly = 0.25, rings = 14, sides = 8, round: rd = 0.30, lod = false } ) => {

		let q, n = normal;
		if ( ! pts ) {

			const f = scalp( az, el, - sink ), d = norm( add( f.n, dir ) ); q = f.q; n = f.n;
			pts = [ q, add( q, mul( d, len * 0.34 ) ), add( add( q, mul( d, len * 0.70 ) ), mul( bend, len * 0.28 ) ), add( add( q, mul( d, len ) ), mul( bend, len * 0.80 ) ) ];

		} else { len = 0; for ( let i = 1; i < pts.length; i ++ ) len += Math.hypot( ...sub( pts[ i ], pts[ i - 1 ] ) ); }

		const W3 = pts.map( ( v ) => P( ...v ) ), prof = ( u ) => Math.pow( Math.max( 0, 1 - u ), power ) * ( 1 + belly * sin( PI * Math.min( 1, u * 1.35 ) ) ) * ss( - 0.02, 0.10, u + 0.03 );
		const m = sweep( W3, { rings: lod ? 5 : rings, sides: lod ? 4 : sides, up: n, width: ( u ) => width * s * prof( u ) + 0.0004, thick: ( u ) => width * flat * s * prof( u ) + 0.0003, shape: ( a ) => { const c = cos( a ), t = sin( a ); return [ c, t * ( 1 - 0.45 * abs( c ) ) ]; } } );
		// blend toward the normal of a sphere around the head: big light and shade masses instead of noise
		const H = P( 0, 0.10, - 0.02 );
		for ( let i = 0; i < m.nrm.length; i += 3 ) { const q2 = norm( sub( [ m.pos[ i ], m.pos[ i + 1 ], m.pos[ i + 2 ] ], H ) ), v = norm( lerp3( [ m.nrm[ i ], m.nrm[ i + 1 ], m.nrm[ i + 2 ] ], q2, rd ) ); m.nrm[ i ] = v[ 0 ]; m.nrm[ i + 1 ] = v[ 1 ]; m.nrm[ i + 2 ] = v[ 2 ]; }
		return { mesh: m, pts: W3, len: len * s };

	};
	/** z of the face surface at (x, y), for hair that hangs in front of it. */
	const faceZ = ( x, y ) => { let z = 0.13; for ( let i = 0; i < 40; i ++ ) { const d = skull( ...P( x, y, z ) ) / s; if ( d < 0.0005 ) break; z -= Math.max( 0.0006, d * 0.8 ); } return z; };

	/** Painted-style occlusion: the face stays clean, everything below the jaw line falls into shade. */
	const shadeUnderJaw = ( x, y, z ) => {

		const ly = ( y - O[ 1 ] ) / s, lz = ( z - O[ 2 ] ) / s, h = y / an.k - an.lift, low = 1.512 + 0.050 * ( x / an.k / 0.058 ) ** 2; // the shadow ends in an arc on the neck
		return 0.30 + 0.70 * Math.max( ss( - 0.020, 0.012, ly - ( 0.030 - 0.046 * sat( lz / 0.070 ) ) ), ss( 0.012, - 0.012, h - low ) );

	};

	return { P, s, O, shadeUnderJaw, skull, full, shade, earS, cap, scalp, lock, rand, round, faceZ };

}
