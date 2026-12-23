// Pose format: one flat array of channels, so sampling, blending and inertialization are the same loop for everything.
//
// Body space: +x the character's left, +y up, +z toward the opponent. Lengths are for the 1.80 m base and get scaled per build.
//   hips        pelvis position
//   hr sp ch    pelvis / spine / chest rotation [yaw, pitch, roll] in degrees (yaw+ turns left, pitch+ leans forward, roll+ leans right)
//   hd          head orientation in BODY space, so it keeps watching the opponent while the torso twists
//   L R         hands: p = wrist from the shoulder in ARM LENGTHS (1 = straight arm), e = elbow pole, palm = palm normal,
//               flex = wrist bend toward the palm (deg), c = finger curl (number or [knuckle, tip])
//   fl fr       feet: p = [x, lift, z] of the BALL of the foot (lift 0 = on the ground), or k = ankle from the hip in LEG LENGTHS,
//               yaw, pitch (+ = heel up / toes down), roll, toe, knee = knee pole (zero = follow the foot)
//   spin        whole-body rotation about the pelvis [pitch, yaw, roll], for tumbling

export const C = {
	hips: 0, hr: 3, sp: 6, ch: 9, hd: 12,
	HL: 15, HR: 27, // p0 e3 palm6 flex9 curlA10 curlB11
	FL: 39, FR: 53, // p0 yaw3 pitch4 roll5 toe6 w7 k8 knee11
	spin: 67,
	N: 70
};

/** Channels holding angles in degrees: transitions take the short way round. */
export const ANGLE = new Uint8Array( C.N );
for ( let i = C.hr; i < C.HL; i ++ ) ANGLE[ i ] = 1;
for ( const f of [ C.FL, C.FR ] ) for ( let i = 3; i < 7; i ++ ) ANGLE[ f + i ] = 1;
for ( let i = 0; i < 3; i ++ ) ANGLE[ C.spin + i ] = 1;

const set3 = ( a, o, v ) => { a[ o ] = v[ 0 ]; a[ o + 1 ] = v[ 1 ]; a[ o + 2 ] = v[ 2 ]; };

function hand( a, o, h ) {

	if ( h.p ) set3( a, o, h.p );
	if ( h.e ) set3( a, o + 3, h.e );
	if ( h.palm ) set3( a, o + 6, h.palm );
	if ( h.flex !== undefined ) a[ o + 9 ] = h.flex;
	if ( h.c !== undefined ) { const c = Array.isArray( h.c ) ? h.c : [ h.c, h.c ]; a[ o + 10 ] = c[ 0 ]; a[ o + 11 ] = c[ 1 ]; }

}

function foot( a, o, f ) {

	if ( f.p ) { set3( a, o, f.p ); a[ o + 7 ] = 0; }
	if ( f.yaw !== undefined ) a[ o + 3 ] = f.yaw;
	if ( f.pitch !== undefined ) a[ o + 4 ] = f.pitch;
	if ( f.roll !== undefined ) a[ o + 5 ] = f.roll;
	if ( f.toe !== undefined ) a[ o + 6 ] = f.toe;
	if ( f.k ) { set3( a, o + 8, f.k ); a[ o + 7 ] = 1; }
	if ( f.w !== undefined ) a[ o + 7 ] = f.w;
	if ( f.knee ) set3( a, o + 11, f.knee );

}

export function apply( a, spec ) {

	for ( const key in spec ) {

		const v = spec[ key ];
		if ( key === 'L' ) hand( a, C.HL, v );
		else if ( key === 'R' ) hand( a, C.HR, v );
		else if ( key === 'fl' ) foot( a, C.FL, v );
		else if ( key === 'fr' ) foot( a, C.FR, v );
		else if ( C[ key ] !== undefined ) set3( a, C[ key ], v );
		else throw new Error( 'unknown pose field ' + key );

	}
	return a;

}

/** pose(base, changes...) -> new pose. base may be another pose (inheritance) or null. */
export function pose( base, ...specs ) {

	const a = base ? Float32Array.from( base ) : new Float32Array( C.N );
	for ( const s of specs ) if ( s ) apply( a, s );
	return a;

}

/** a + (b - a) * k, also used to extrapolate overshoot past a strike. */
export function mix( a, b, k ) {

	const o = new Float32Array( C.N );
	for ( let i = 0; i < C.N; i ++ ) o[ i ] = a[ i ] + ( b[ i ] - a[ i ] ) * k;
	for ( const h of [ C.HL, C.HR ] ) for ( let i = 10; i < 12; i ++ ) o[ h + i ] = Math.min( 1, Math.max( 0, o[ h + i ] ) );
	for ( const f of [ C.FL, C.FR ] ) {

		o[ f + 7 ] = Math.min( 1, Math.max( 0, o[ f + 7 ] ) );
		if ( o[ f + 1 ] < 0 ) o[ f + 1 ] = 0; // never overshoot a foot into the ground

	}
	return o;

}
