// Clothing shapes that both characters use.
import { smin, smax, ss, ellipsoid, roundCone, sphere, torus } from './sdf.mjs';

const { abs, sqrt, max, min } = Math;

/** High boots with a thick sole. size widens them. Returns { upper, trim }: trim = sole and rim, so they can have their own color. */
export function boots( an, { size = 1, shaft: high = 0.232 } = {} ) {

	const { k } = an, F = ( x, y, z ) => [ x * k, y * k, z * k ], q = k * size;
	const heel = sphere( F( 0.104, 0.048, - 0.046 ), 0.042 * q ), mid = roundCone( F( 0.104, 0.074, - 0.006 ), F( 0.110, 0.044, 0.098 ), 0.044 * q, 0.038 * q ), toe = ellipsoid( F( 0.112, 0.038, 0.142 ), [ 0.047 * q, 0.034 * k, 0.052 * k ] );
	const shaft = roundCone( F( 0.104, 0.085, - 0.012 ), F( 0.104, high - 0.007, - 0.012 ), 0.048 * q, 0.061 * q ), rim = torus( F( 0.104, high, - 0.012 ), 0.060 * q, 0.060 * q, 0.0085 * k );
	const sole = ( ax, y, z ) => { const u = ( z / k - 0.052 ) / 0.146, c = 0.110 - 0.006 * ( 1 - u ), w = ( 0.0500 * sqrt( max( 0, 1 - abs( u ) ** 3.2 ) ) - 0.004 * ss( 0.4, - 0.2, u ) * ss( - 1, - 0.4, u ) ) * size; return smax( smax( ( abs( ax / k - c ) - w ) * k, ( abs( u ) - 1 ) * 0.146 * k, 0.010 ), ( abs( y / k - 0.0135 ) - 0.0135 ) * k, 0.005 ); };
	const upper = ( ax, y, z ) => { let d = smin( heel( ax, y, z ), mid( ax, y, z ), 0.03 * k ); d = smin( d, toe( ax, y, z ), 0.03 * k ); return smin( d, shaft( ax, y, z ), 0.03 * k ); };
	return { upper: ( x, y, z ) => max( smax( upper( abs( x ), y, z ), 0.016 * k - y, 0.002 ), y - high * k ), trim: ( x, y, z ) => min( sole( abs( x ), y, z ), rim( abs( x ), y, z ) ) };

}
