// Signed distance primitives as plain closures (x, y, z) => metres. Everything the characters are sculpted from.
const { sqrt, abs, min, max, sin, cos, floor, atan2, PI } = Math;

export const clamp = ( x, a, b ) => ( x < a ? a : x > b ? b : x );
export const sat = ( x ) => ( x < 0 ? 0 : x > 1 ? 1 : x );
export const mix = ( a, b, t ) => a + ( b - a ) * t;
/** Smoothstep that also accepts a > b. */
export const ss = ( a, b, x ) => { const t = sat( ( x - a ) / ( b - a ) ); return t * t * ( 3 - 2 * t ); };

export const smin = ( a, b, k ) => { const h = max( k - abs( a - b ), 0 ) / k; return min( a, b ) - h * h * k * 0.25; };
export const smax = ( a, b, k ) => - smin( - a, - b, k );

export const sphere = ( c, r ) => { const [ cx, cy, cz ] = c; return ( x, y, z ) => { x -= cx; y -= cy; z -= cz; return sqrt( x * x + y * y + z * z ) - r; }; };

/** Ellipsoid, optionally rotated: axes = [ [x], [y], [z] ] unit vectors of its local frame. */
export function ellipsoid( c, r, axes ) {

	const [ cx, cy, cz ] = c, [ a, b, d ] = r, ia = 1 / a, ib = 1 / b, id = 1 / d;
	const core = ( x, y, z ) => {

		const px = x * ia, py = y * ib, pz = z * id, k0 = sqrt( px * px + py * py + pz * pz );
		const qx = px * ia, qy = py * ib, qz = pz * id, k1 = sqrt( qx * qx + qy * qy + qz * qz );
		return k1 < 1e-9 ? - min( a, b, d ) : k0 * ( k0 - 1 ) / k1;

	};
	if ( ! axes ) return ( x, y, z ) => core( x - cx, y - cy, z - cz );
	const [ X, Y, Z ] = axes;
	return ( x, y, z ) => { x -= cx; y -= cy; z -= cz; return core( x * X[ 0 ] + y * X[ 1 ] + z * X[ 2 ], x * Y[ 0 ] + y * Y[ 1 ] + z * Y[ 2 ], x * Z[ 0 ] + y * Z[ 1 ] + z * Z[ 2 ] ); };

}

/** Capsule with two radii (exact). */
export function roundCone( a, b, r1, r2 ) {

	const [ ax, ay, az ] = a, bx = b[ 0 ] - ax, by = b[ 1 ] - ay, bz = b[ 2 ] - az;
	const l2 = bx * bx + by * by + bz * bz, rr = r1 - r2, a2 = l2 - rr * rr, il2 = 1 / l2, sgn = rr < 0 ? - 1 : rr > 0 ? 1 : 0;
	return ( x, y, z ) => {

		const px = x - ax, py = y - ay, pz = z - az;
		const yy = px * bx + py * by + pz * bz, zz = yy - l2;
		const vx = px * l2 - bx * yy, vy = py * l2 - by * yy, vz = pz * l2 - bz * yy;
		const x2 = vx * vx + vy * vy + vz * vz, y2 = yy * yy * l2, z2 = zz * zz * l2, k = sgn * rr * rr * x2;
		if ( ( zz < 0 ? - 1 : 1 ) * a2 * z2 > k ) return sqrt( x2 + z2 ) * il2 - r2;
		if ( ( yy < 0 ? - 1 : 1 ) * a2 * y2 < k ) return sqrt( x2 + y2 ) * il2 - r1;
		return ( sqrt( max( 0, x2 * a2 * il2 ) ) + yy * rr ) * il2 - r1;

	};

}

/** Rounded box. axes as in ellipsoid. */
export function box( c, h, r, axes ) {

	const [ cx, cy, cz ] = c, hx = h[ 0 ] - r, hy = h[ 1 ] - r, hz = h[ 2 ] - r;
	const core = ( x, y, z ) => {

		const qx = abs( x ) - hx, qy = abs( y ) - hy, qz = abs( z ) - hz, mx = max( qx, 0 ), my = max( qy, 0 ), mz = max( qz, 0 );
		return sqrt( mx * mx + my * my + mz * mz ) + min( max( qx, qy, qz ), 0 ) - r;

	};
	if ( ! axes ) return ( x, y, z ) => core( x - cx, y - cy, z - cz );
	const [ X, Y, Z ] = axes;
	return ( x, y, z ) => { x -= cx; y -= cy; z -= cz; return core( x * X[ 0 ] + y * X[ 1 ] + z * X[ 2 ], x * Y[ 0 ] + y * Y[ 1 ] + z * Y[ 2 ], x * Z[ 0 ] + y * Z[ 1 ] + z * Z[ 2 ] ); };

}

/** Torus around the Y axis with an elliptical ring (rx, rz). */
export const torus = ( c, rx, rz, r ) => ( x, y, z ) => {

	x -= c[ 0 ]; y -= c[ 1 ]; z -= c[ 2 ];
	const px = x / rx, pz = z / rz, k0 = sqrt( px * px + pz * pz ), qx = px / rx, qz = pz / rz, k1 = sqrt( qx * qx + qz * qz );
	const d = k1 < 1e-9 ? - min( rx, rz ) : k0 * ( k0 - 1 ) / k1;
	return sqrt( d * d + y * y ) - r;

};

/** Smooth union of many shapes with one blend radius. */
export const blend = ( k, ...s ) => ( x, y, z ) => { let d = s[ 0 ]( x, y, z ); for ( let i = 1; i < s.length; i ++ ) d = smin( d, s[ i ]( x, y, z ), k ); return d; };
export const union = ( ...s ) => ( x, y, z ) => { let d = Infinity; for ( let i = 0; i < s.length; i ++ ) d = min( d, s[ i ]( x, y, z ) ); return d; };
export const mirrorX = ( f ) => ( x, y, z ) => f( abs( x ), y, z );
/** Subtract b from a with a soft edge. */
export const carve = ( a, b, k ) => ( x, y, z ) => smax( a( x, y, z ), - b( x, y, z ), k );
export const inflate = ( f, r ) => ( x, y, z ) => f( x, y, z ) - r;

// ---- small vector kit ---------------------------------------------------------------------------
export const add = ( a, b ) => [ a[ 0 ] + b[ 0 ], a[ 1 ] + b[ 1 ], a[ 2 ] + b[ 2 ] ];
export const sub = ( a, b ) => [ a[ 0 ] - b[ 0 ], a[ 1 ] - b[ 1 ], a[ 2 ] - b[ 2 ] ];
export const mul = ( a, s ) => [ a[ 0 ] * s, a[ 1 ] * s, a[ 2 ] * s ];
export const dot = ( a, b ) => a[ 0 ] * b[ 0 ] + a[ 1 ] * b[ 1 ] + a[ 2 ] * b[ 2 ];
export const cross = ( a, b ) => [ a[ 1 ] * b[ 2 ] - a[ 2 ] * b[ 1 ], a[ 2 ] * b[ 0 ] - a[ 0 ] * b[ 2 ], a[ 0 ] * b[ 1 ] - a[ 1 ] * b[ 0 ] ];
export const len = ( a ) => sqrt( dot( a, a ) );
export const norm = ( a ) => { const l = len( a ) || 1; return [ a[ 0 ] / l, a[ 1 ] / l, a[ 2 ] / l ]; };
export const lerp3 = ( a, b, t ) => [ mix( a[ 0 ], b[ 0 ], t ), mix( a[ 1 ], b[ 1 ], t ), mix( a[ 2 ], b[ 2 ], t ) ];
export const mirror3 = ( p ) => [ - p[ 0 ], p[ 1 ], p[ 2 ] ];

/** Local frame from Euler angles in degrees (applied Z, then X, then Y), as rows for ellipsoid() and box(). */
export function frame( rx = 0, ry = 0, rz = 0 ) {

	const r = PI / 180, cX = cos( rx * r ), sX = sin( rx * r ), cY = cos( ry * r ), sY = sin( ry * r ), cZ = cos( rz * r ), sZ = sin( rz * r );
	const turn = ( [ x, y, z ] ) => { let a = x * cZ - y * sZ, b = x * sZ + y * cZ, c = z; let d = b * cX - c * sX, e = b * sX + c * cX; return [ a * cY + e * sY, d, - a * sY + e * cY ]; };
	return [ turn( [ 1, 0, 0 ] ), turn( [ 0, 1, 0 ] ), turn( [ 0, 0, 1 ] ) ];

}

// ---- noise and cloth folds ------------------------------------------------------------------------
const hash = ( x, y, z ) => { let h = ( x * 374761393 + y * 668265263 + z * 2147483647 ) | 0; h = Math.imul( h ^ ( h >>> 13 ), 1274126177 ); return ( ( h ^ ( h >>> 16 ) ) >>> 0 ) / 4294967295; };
export function vnoise( x, y, z ) {

	const ix = floor( x ), iy = floor( y ), iz = floor( z ); let fx = x - ix, fy = y - iy, fz = z - iz;
	fx = fx * fx * ( 3 - 2 * fx ); fy = fy * fy * ( 3 - 2 * fy ); fz = fz * fz * ( 3 - 2 * fz );
	const l = ( j, k ) => mix( hash( ix, iy + j, iz + k ), hash( ix + 1, iy + j, iz + k ), fx );
	return mix( mix( l( 0, 0 ), l( 1, 0 ), fy ), mix( l( 0, 1 ), l( 1, 1 ), fy ), fz ) * 2 - 1;

}

export const rand = ( seed ) => { let s = seed | 0; return () => { s = ( s + 0x6D2B79F5 ) | 0; let t = Math.imul( s ^ ( s >>> 15 ), 1 | s ); t = ( t + Math.imul( t ^ ( t >>> 7 ), 61 | t ) ) ^ t; return ( ( t ^ ( t >>> 14 ) ) >>> 0 ) / 4294967296; }; };

/** Stylised cloth fold profile: broad rounded ridges, narrow valleys. phase in turns, returns 0 (valley) .. 1 (ridge). */
export const fold = ( phase, sharp = 0.6 ) => Math.pow( abs( sin( phase * PI ) ), sharp );
export const angleY = ( x, z ) => atan2( z, x );
