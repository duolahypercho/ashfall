// RAIKEN, "Storm Fist": lean, silver spikes with cyan tips, sleeveless navy gi, off-white dobok trousers, cyan sash and a long scarf.
import { anatomy } from './anatomy.mjs';
import { head } from './head.mjs';
import { Kit } from './kit.mjs';
import { boots } from './wear.mjs';
import { smin, smax, ss, mix, fold, vnoise, blend, ellipsoid, roundCone, frame, add, rand } from './sdf.mjs';

const { abs, sqrt, sin, cos, atan2, hypot, PI, max, min, floor } = Math;

export function build() {

	const an = anatomy( 'raiken', { bulk: 1.0, arms: 1.12, hands: 1.18, waist: 0.96, chest: 1.02 } ), K = new Kit( an ), { k, wide, lift, T, N, L, arm, armT, armUV } = an;
	const hd = head( an, { scale: 1.10, jaw: 0.96, chin: 0.9, nose: 0.75 } ), h01 = ( y ) => y / k - lift, X = ( x ) => x / ( k * wide );

	const M = {
		skin: K.material( 'skin', { a: [ 0.86, 0.560, 0.400 ], line: [ 0.42, 0.20, 0.14 ], lineWidth: 0.0011, toon: 'skin' } ),
		face: K.material( 'face', { a: [ 0.86, 0.560, 0.400 ], toon: 'face', decal: 'face' } ),
		hair: K.material( 'hair', { a: [ 0.80, 0.85, 0.93 ], b: [ 0.045, 0.50, 0.95 ], soft: 0.034, line: [ 0.34, 0.43, 0.62 ], lineWidth: 0.0008, toon: 'hair', glow: 0.35 } ),
		gi: K.material( 'gi', { layer: 0.018, a: [ 0.016, 0.036, 0.145 ], b: [ 0.78, 0.83, 0.90 ], toon: 'cloth', decal: 'emblem' } ),
		trim: K.material( 'trim', { layer: 0.018, a: [ 0.80, 0.84, 0.90 ], line: [ 0.02, 0.40, 0.80 ], lineWidth: 0.0036, toon: 'cloth' } ),
		sole: K.material( 'sole', { a: [ 0.03, 0.46, 0.86 ], toon: 'cloth' } ),
		pants: K.material( 'pants', { a: [ 0.74, 0.715, 0.67 ], toon: 'cloth' } ),
		sash: K.material( 'sash', { layer: 0.026, a: [ 0.012, 0.34, 0.68 ], b: [ 0.80, 0.86, 0.92 ], line: [ 0.0, 0.10, 0.28 ], lineWidth: 0.0014, toon: 'cloth' } ),
		boot: K.material( 'boot', { a: [ 0.022, 0.026, 0.050 ], line: [ 0.002, 0.003, 0.01 ], lineWidth: 0.0012, toon: 'cloth' } ),
		wrap: K.material( 'wrap', { a: [ 0.76, 0.70, 0.60 ], line: [ 0.36, 0.28, 0.22 ], lineWidth: 0.0012, toon: 'cloth' } )
	};

	// ---- skin: neck and chest inside the collar, arms, hands --------------------------------------------------
	K.shell( 'skinUpper', ( x, y, z ) => smax( an.body( x, y, z ) + 0.0016 * ss( 1.525, 1.545, h01( y ) ), max( ( 1.17 + lift ) * k - y, ( armT( x, y, z ) - 0.36 ) * k, y - ( 1.549 + lift ) * k ), 0.002 ), { voxel: 0.0044, mat: M.skin, ao: ( x, y, z, a ) => min( a, hd.shadeUnderJaw( x, y, z ) ) } );
	const thumbW = ( x, y, z ) => { const ax = abs( x ); return ss( 0.004, - 0.004, an.thumb( ax, y, z ) - min( an.palmS( ax, y, z ), an.fingerS( ax, y, z ) ) ); };
	const handWeights = ( x, y, z ) => {

		const a = an.weights( x, y, z, { region: 'arm' } ), q = thumbW( x, y, z ); if ( q <= 0 ) return a;
		const b = an.weights( x, y, z, { region: 'thumb' } ); return a.map( ( v, i ) => mix( v, b[ i ], q ) );

	};
	K.shell( 'hands', ( x, y, z ) => max( an.hand( abs( x ), y, z ), ( 0.535 - armT( x, y, z ) ) * k ), { voxel: 0.0024, mat: M.skin, weigh: handWeights, normalEps: 0.0022, error: 0.0004, maxEdge: 0.010 } );

	// bandaged forearms and palms: overlapping spiral steps
	const wrapPhase = ( x, y, z ) => { const t = armT( x, y, z ), [ u, v ] = armUV( x, y, z ); return ( t - 0.33 ) / 0.0265 + atan2( v, u ) / ( 2 * PI ) * ( x >= 0 ? 1 : - 1 ); };
	const wrapStep = ( x, y, z ) => { const p = wrapPhase( x, y, z ), f = p - floor( p ); return 0.0030 * ( 1 - f ) * ss( 0, 0.12, f ); };
	K.shell( 'wraps', ( x, y, z ) => {

		const ax = abs( x ), t = armT( x, y, z ), d = smin( an.armS( ax, y, z ), an.palmS( ax, y, z ), 0.012 * k ) - ( 0.0030 + wrapStep( x, y, z ) ) * k;
		return max( smax( d, ( 0.335 - t ) * k, 0.004 ), smax( ( t - 0.618 ) * k, - ( an.thumb( ax, y, z ) - 0.0045 * k ), 0.003 ) );

	}, { voxel: 0.0032, mat: M.wrap, phase: ( x, y, z ) => wrapPhase( x, y, z ) - 0.10, normalEps: 0.0016, error: 0.0004, maxEdge: 0.009, weigh: ( x, y, z ) => an.weights( x, y, z, { region: 'arm' } ) } );

	// ---- gi: solid shapes around the body; whatever ends up inside the skin is dropped by the baker ------------------
	const ribs = ellipsoid( T( 0, 1.330, - 0.006 ), [ 0.148 * wide * k, 0.190 * k, 0.110 * k ] ), belly = ellipsoid( T( 0, 1.140, 0.004 ), [ 0.120 * wide * k, 0.180 * k, 0.092 * k ] );
	const hipsC = ellipsoid( T( 0, 0.985, - 0.004 ), [ 0.152 * k, 0.125 * k, 0.112 * k ] ), pecC = ellipsoid( T( 0.062, 1.388, 0.050 ), [ 0.082 * wide * k, 0.060 * k, 0.050 * k ], frame( - 10, 20, - 6 ) );
	const shoulderC = roundCone( N( 0.030, 1.530, - 0.030 ), arm( 0.020, 0.012, 0 ), 0.040 * k, 0.062 * k );
	const cloth = ( x, y, z ) => { const ax = abs( x ); let d = smin( ribs( ax, y, z ), belly( ax, y, z ), 0.06 * k ); d = smin( d, hipsC( ax, y, z ), 0.05 * k ); d = smin( d, pecC( ax, y, z ), 0.045 * k ); return smin( d, shoulderC( ax, y, z ), 0.05 * k ); };
	const giFolds = ( x, y, z ) => { // pulls toward the sash at the waist and radiates from the armpits

		const h = h01( y ), th = atan2( z, x ), ax = abs( x );
		const waist = ss( 1.24, 1.09, h ) * ss( 1.03, 1.06, h ), a = fold( th * 3.2 + sin( h * 26 + th * 2 ) * 0.22 + vnoise( th * 2, h * 9, 1.7 ) * 0.35, 0.7 );
		const [ sx, sy ] = [ ax / k - 0.165, h - 1.385 ], ang = atan2( sy, - sx ), rad = sqrt( sx * sx + sy * sy );
		const pit = ss( 0.19, 0.05, rad ) * ss( 0.01, 0.04, rad ) * fold( ang * 2.6 + 0.2, 0.7 );
		return ( 0.0100 * waist * a + 0.0070 * pit ) * k;

	};
	const side = ( x, h ) => ( x - 0.074 ) * 0.9694 + ( h - 1.500 ) * - 0.2453; // lapel edge, positive = under the panel
	const neckHole = ( x, y, z ) => sqrt( ( x / k ) ** 2 + ( z / k + 0.020 ) ** 2 ) - 0.080;
	const front = ( z ) => ss( - 0.035, 0.030, z / k );
	const open = ( x, y, z ) => { const h = h01( y ); return mix( neckHole( x, y, z ), max( side( X( x ), h ), side( - X( x ), h ) ), front( z ) ); };
	const armHole = ( x, y, z ) => { const [ u, v ] = armUV( x, y, z ); return max( 0.047 + 0.005 * sin( atan2( v, u ) * 3 ) - armT( x, y, z ), hypot( u - 0.006, v ) - mix( 0.071, 0.098, ss( - 0.055, 0.0, u ) ) ); }; // negative = where the bare arm comes out
	const giOuter = ( x, y, z ) => smin( cloth( x, y, z ) - 0.0150 * k, an.torso( x, y, z ) - 0.0130 * k, 0.020 * k ) - giFolds( x, y, z );
	K.shell( 'giTop', ( x, y, z ) => smax( smax( smax( giOuter( x, y, z ), - open( x, y, z ) * k, 0.003 ), - armHole( x, y, z ) * k, 0.004 ), ( 1.035 + lift ) * k - y, 0.004 ), {
		voxel: 0.0044, mat: M.gi, tone: ( x, y, z ) => ( 0.0125 - armHole( x, y, z ) ) * k, weigh: ( x, y, z ) => an.weights( x, y, z, { armRadius: 0.13 } ), normalEps: 0.0036
	} );
	const bandAt = ( x, y, z, s ) => mix( neckHole( x, y, z ), side( s * X( x ), h01( y ) ), front( z ) );
	const band = ( b, off, x, y, z, s ) => { // s = side the lapel belongs to; the neck part stays near the neck

		const q = front( z ), d = smax( giOuter( x, y, z ) - off * k, ( abs( b ) - 0.0165 ) * k, 0.004 );
		return max( smax( d, ( mix( 1.435, 1.045, q ) + lift ) * k - y, 0.002 ), ( - s * X( x ) - 0.02 ) * k - ss( 0.90, 1, q ) );

	};
	const collar = ( x, y, z ) => { const l = bandAt( x, y, z, 1 ), q = ss( - 0.02, 0.02, z / k ); return max( y - ( 1.520 + lift ) * k, min( band( l, 0.0100, x, y, z, 1 ), max( band( bandAt( x, y, z, - 1 ), 0.0055, x, y, z, - 1 ), ( l + 0.012 ) * k * q - ( 1 - q ) ) ) ); };
	K.shell( 'collar', collar, { voxel: 0.0034, mat: M.trim, phase: ( x, y, z ) => { const l = bandAt( x, y, z, 1 ), r = bandAt( x, y, z, - 1 ), b = abs( l ) < abs( r ) ? l : r; return ( b - 0.0070 ) * 8; }, normalEps: 0.003 } );

	// gi skirt: two swinging panels front and back, split at the hips
	const skirt = ( th0, th1, len, wave = 1 ) => ( s, v ) => {

		const th = mix( th0, th1, s ) * PI / 180, flare = mix( 0.0, 0.078, Math.pow( v, 0.8 ) ), wob = ( 0.012 * sin( th * 7 + 1 ) + 0.007 * sin( th * 13 ) ) * v * wave;
		return [ ( 0.156 + flare + wob ) * sin( th ) * k, ( 1.045 + lift - len * v * ( 1 - 0.16 * Math.pow( abs( s * 2 - 1 ), 3 ) ) ) * k, ( - 0.004 + ( 0.122 + flare + wob ) * cos( th ) ) * k ];

	};
	const flap = ( stiff ) => () => ( { anchor: 'hips', stiff, stiffTip: 0.12, damp: 0.10, gravity: 0.9, wind: 0.6, radius: 0.018, collide: 1 } );
	const hem = ( u, v ) => max( ( v - 0.915 ) * 0.25, ( abs( u * 2 - 1 ) - 0.93 ) * 0.16 );
	K.panel( 'skirtFrontL', skirt( 5, 74, 0.255 ), { mat: M.gi, cols: 4, nodes: 3, across: 26, chain: flap( 0.42 ), tone: hem } );
	K.panel( 'skirtFrontR', skirt( - 74, - 3, 0.255 ), { mat: M.gi, cols: 4, nodes: 3, across: 26, chain: flap( 0.42 ), tone: hem } );
	K.panel( 'skirtBack', skirt( 104, 256, 0.330 ), { mat: M.gi, cols: 6, nodes: 3, chain: flap( 0.34 ), tone: hem } );

	// ---- sash --------------------------------------------------------------------------------------------------------
	const sashPhase = ( x, y, z ) => ( h01( y ) - 1.062 + x / k * 0.05 ) / 0.020 + 0.5 * sin( atan2( z, x ) * 2 );
	K.shell( 'sash', ( x, y, z ) => { const h = h01( y ) - 1.062 + x / k * 0.05; return smax( giOuter( x, y, z ) - ( 0.0085 + 0.0035 * fold( sashPhase( x, y, z ), 0.5 ) ) * k, ( abs( h ) - 0.0335 ) * k, 0.007 ); }, { voxel: 0.0040, mat: M.sash, phase: sashPhase, region: 'torso' } );
	const kn = T( 0.052, 1.056, 0.112 ), knot = blend( 0.010 * k, ellipsoid( kn, [ 0.030 * k, 0.026 * k, 0.022 * k ], frame( 0, 20, 18 ) ), ellipsoid( add( kn, [ 0.030 * k, 0.012 * k, - 0.004 * k ] ), [ 0.030 * k, 0.016 * k, 0.014 * k ], frame( 0, 25, 24 ) ), ellipsoid( add( kn, [ - 0.030 * k, 0.010 * k, 0.002 * k ] ), [ 0.028 * k, 0.015 * k, 0.014 * k ], frame( 0, 10, - 22 ) ) );
	K.shell( 'sashKnot', knot, { voxel: 0.0036, mat: M.sash, region: 'torso' } );
	const sashEnd = ( dx, l, w, dz ) => K.ribbon( 'sashEnd', [ add( kn, [ dx * 0.3 * k, - 0.012 * k, 0.008 * k ] ), add( kn, [ dx * k, - l * 0.35 * k, ( 0.016 + dz ) * k ] ), add( kn, [ dx * 1.5 * k, - l * 0.70 * k, ( 0.014 + dz ) * k ] ), add( kn, [ dx * 1.8 * k, - l * k, ( 0.006 + dz ) * k ] ) ], {
		mat: M.sash, width: ( u ) => mix( 0.016, w, ss( 0, 0.25, u ) ) * k, thick: () => 0.0032 * k, up: [ 0, 0, 1 ], nodes: 6, waves: 0.007 * k, waveN: 2, tone: ( u ) => ( 0.024 - abs( u - 0.90 ) ) * 0.4,
		chain: { anchor: 'hips', stiff: 0.10, stiffTip: 0.02, damp: 0.06, gravity: 1.0, wind: 1.1, radius: 0.02, collide: 1 }
	} );
	sashEnd( 0.030, 0.46, 0.033, 0.010 ); sashEnd( - 0.018, 0.39, 0.032, 0.002 );

	// ---- trousers -------------------------------------------------------------------------------------------------------
	const seat = ellipsoid( T( 0, 0.972, - 0.006 ), [ 0.150 * k, 0.115 * k, 0.116 * k ] );
	const thighP = roundCone( L( 0.094, 0.900, - 0.004 ), L( 0.112, 0.480, 0.010 ), 0.105 * k, 0.088 * k ), shinP = roundCone( L( 0.112, 0.480, 0.008 ), L( 0.111, 0.255, - 0.014 ), 0.088 * k, 0.092 * k ), cuff = roundCone( L( 0.110, 0.250, - 0.014 ), L( 0.104, 0.165, - 0.010 ), 0.088 * k, 0.056 * k );
	const legP = ( ax, y, z ) => smin( smin( thighP( ax, y, z ), shinP( ax, y, z ), 0.05 * k ), cuff( ax, y, z ), 0.03 * k );
	const pantsFolds = ( x, y, z ) => {

		const h = y / k / an.build.legs, ax = abs( x ) / k, lx = ax - 0.104, th = atan2( z / k, lx ), s = x >= 0 ? 0.37 : 0;
		const knee = ss( 0.66, 0.54, h ) * ss( 0.36, 0.45, h ) * fold( h * 15 + sin( th + s ) * 0.55 + s, 0.65 ) * ( 0.55 + 0.45 * sin( th * 1 - 1.2 + s ) );
		const bunch = ss( 0.36, 0.25, h ) * ss( 0.165, 0.20, h ) * fold( h * 24 + sin( th * 2 + s * 4 ) * 0.45, 0.6 );
		const [ cx, cy ] = [ ax, h - 0.86 ], ang = atan2( cy, cx ), rad = sqrt( cx * cx + cy * cy ), crotch = ss( 0.24, 0.06, rad ) * ss( 0.0, 0.03, rad ) * fold( ang * 3.0 + 0.3, 0.7 ) * ss( - 0.02, 0.05, abs( z / k ) );
		const drape = ss( 0.90, 0.80, h ) * ss( 0.40, 0.62, h ) * fold( th * 1.6 + h * 2.4 + s * 2 + vnoise( th * 1.5, h * 5, s * 9 ) * 0.3, 0.8 ) * 0.7;
		return ( 0.0120 * knee + 0.0135 * bunch + 0.0085 * crotch + 0.0105 * drape ) * k;

	};
	const crotch = 0.812 * k * an.build.legs; // a slit runs from here down: two separate legs, or a wide step tears the web between them
	K.shell( 'pants', ( x, y, z ) => { const ax = abs( x ); return max( smax( smin( seat( ax, y, z ), legP( ax, y, z ), 0.035 * k ) - pantsFolds( x, y, z ), - max( ax - 0.0058 * k, y - crotch ), 0.004 * k ), y - ( 1.060 + lift ) * k, 0.150 * k - y ); }, {
		voxel: 0.0050, mat: M.pants, weigh: ( x, y, z ) => an.weights( x, y, z, { region: 'auto', armRadius: - 1, split: 0.001 + 0.030 * ss( crotch - 0.015 * k, crotch + 0.050 * k, y ) } ), normalEps: 0.0044
	} );

	const bt = boots( an );
	K.shell( 'soles', bt.trim, { voxel: 0.0036, mat: M.sole, region: 'leg' } );
	K.shell( 'boots', bt.upper, { voxel: 0.0040, mat: M.boot, region: 'leg', phase: ( x, y, z ) => ( y / k - 0.105 + 0.25 * ( z / k ) ) / 0.030, normalEps: 0.003 } );

	// ---- scarf ----------------------------------------------------------------------------------------------------------------
	const sc = N( 0, 1.520, - 0.012 );
	const scarfWrap = ( x, y, z ) => {

		const lx = x - sc[ 0 ], lz = z - sc[ 2 ], th = atan2( lx, lz ), dip = - 0.022 * cos( th ) * k; // lower in front
		const q = sqrt( ( lx / ( 0.084 * k ) ) ** 2 + ( lz / ( 0.086 * k ) ) ** 2 ), dr = ( q - 1 ) * 0.085 * k, dy = y - sc[ 1 ] - dip;
		const fat = ( 0.0330 + 0.005 * sin( th * 2 + 1 ) ) * k, f = fold( ( atan2( dy, dr ) / PI ) * 2 + th * 3 / ( 2 * PI ) + sin( th * 3 ) * 0.12, 0.6 );
		return ( sqrt( ( dr * 1.05 ) ** 2 + ( dy * 0.86 ) ** 2 ) - fat - 0.0085 * k * f ) * 0.8;

	};
	K.shell( 'scarfWrap', scarfWrap, { voxel: 0.0040, mat: M.sash, weigh: ( x, y, z ) => { const W = an.weights( x, y, z, { region: 'torso' } ).fill( 0 ); const n = 0.45 * ss( sc[ 1 ] - 0.02, sc[ 1 ] + 0.05, y ); W[ 3 ] = n; W[ 2 ] = 1 - n; return W; }, normalEps: 0.003 } );
	const tail = ( x, l, w, y0 ) => K.ribbon( 'scarfTail', [ N( x, 1.535 + y0, - 0.085 ), N( x * 1.35, 1.505 + y0, - 0.170 ), N( x * 1.6, 1.33 + y0, - 0.245 ), N( x * 1.8, 1.10 + y0, - 0.275 ), N( x * 2.0, 1.44 - l + y0, - 0.290 ) ], {
		mat: M.sash, width: ( u ) => mix( 0.024, w, ss( 0, 0.30, u ) ) * k, thick: () => 0.0034 * k, up: [ 0, 0, - 1 ], nodes: 12, rings: 72, sides: 16, waves: 0.012 * k, waveN: 2.6, even: true,
		tone: ( u ) => max( 0.032 - abs( u - 0.905 ), 0.010 - abs( u - 0.840 ) ) * l,
		chain: { anchor: 'chest', gravity: 0.55, wind: 1.6, radius: 0.03, collide: 1, tail: 1 }
	} );
	tail( 0.045, 1.02, 0.060, 0.004 ); tail( - 0.030, 0.86, 0.056, - 0.006 );

	// ---- head -------------------------------------------------------------------------------------------------------------------
	K.shell( 'head', ( x, y, z ) => smax( smin( hd.full( x, y, z ), an.neckS( abs( x ), y, z ), 0.012 * k ), ( 1.545 + lift ) * k - y, 0.002 ), {
		voxel: 0.0026, mat: M.face, normalSdf: ( x, y, z ) => smin( hd.shade( x, y, z ), an.neckS( abs( x ), y, z ), 0.012 * k ), normalEps: 0.0040, round: hd.round, ao: hd.shadeUnderJaw, outline: 0.9, error: 0.0003, maxEdge: 0.009, weigh: ( x, y, z ) => {

			const q = ss( - 0.012 * k, 0.012 * k, an.neckS( abs( x ), y, z ) - hd.full( x, y, z ) ), W = an.weights( x, y, z, { region: 'head' } ).fill( 0 );
			W[ 4 ] = q; W[ 3 ] = ( 1 - q ) * ss( 1.50, 1.545, h01( y ) ); W[ 2 ] = 1 - W[ 3 ] - W[ 4 ]; return W;

		}
	} );
	const hairline = ( az ) => mix( mix( 19, 6, ss( 18, 62, az ) ), mix( - 4, - 40, ss( 88, 150, az ) ), ss( 60, 92, az ) );
	K.shell( 'hairCap', hd.cap( 0.0095, hairline ), { voxel: 0.0036, mat: M.hair, region: 'head', outline: 0.7, tone: () => - 1 } );

	const rnd = rand( 77 ), J = ( v ) => ( rnd() * 2 - 1 ) * v, strand = ( i, m ) => cos( m.a[ i ] ) + 0.5; // two fine lines along each face of a lock
	const lock = ( spec, chain ) => {

		const g = hd.lock( spec ), n = chain?.n ?? 0, pts = n ? [ 0, 1, 2, 3 ].slice( 0, n + 1 ).map( ( i ) => g.pts[ Math.round( i * 3 / n ) ] ) : null;
		const first = n ? K.chain( pts, { anchor: 'head', stiff: 0.55, stiffTip: 0.30, damp: 0.16, gravity: 0.25, wind: 0.5, radius: 0.012, collide: 0, ...chain } ) : 0;
		K.mesh( 'lock', ( lod ) => ( lod ? hd.lock( { ...spec, lod: true } ) : g ).mesh, { mat: M.hair, outline: 0.9, phase: strand, weigh: ( i, m ) => n ? K.along( first, n, m.u[ i ], 'head', 0.25 ) : [ [ 4, 1 ] ], tone: ( i, m ) => ( m.u[ i ] - ( spec.tip ?? 0.72 ) ) * g.len, shift: rnd() } );

	};
	// crown: the signature silhouette, big blades swept up and back
	for ( const [ az, el, len, w, d, b ] of [
		[ 4, 50, 0.140, 0.034, [ 0.05, 0.75, 0.05 ], [ 0.05, 0.15, - 0.75 ] ], [ 32, 50, 0.150, 0.035, [ 0.25, 0.75, - 0.10 ], [ 0.22, 0.10, - 0.75 ] ], [ - 30, 50, 0.155, 0.036, [ - 0.28, 0.75, - 0.10 ], [ - 0.24, 0.12, - 0.70 ] ],
		[ 12, 72, 0.185, 0.040, [ 0.10, 0.55, - 0.30 ], [ 0.06, 0.05, - 0.75 ] ], [ - 34, 74, 0.195, 0.042, [ - 0.22, 0.52, - 0.34 ], [ - 0.18, 0.05, - 0.70 ] ], [ 60, 66, 0.185, 0.040, [ 0.38, 0.48, - 0.35 ], [ 0.26, 0.03, - 0.72 ] ], [ - 84, 62, 0.175, 0.038, [ - 0.40, 0.36, - 0.40 ], [ - 0.24, 0.0, - 0.72 ] ],
		[ 160, 78, 0.215, 0.044, [ 0.05, 0.38, - 0.75 ], [ 0.08, - 0.08, - 0.72 ] ], [ - 140, 66, 0.205, 0.042, [ - 0.28, 0.25, - 0.80 ], [ - 0.20, - 0.12, - 0.66 ] ], [ 124, 58, 0.195, 0.041, [ 0.32, 0.22, - 0.80 ], [ 0.24, - 0.12, - 0.62 ] ]
	] ) lock( { az: az + J( 4 ), el: el + J( 3 ), len, width: w, dir: d, bend: b, tip: 0.66 }, { n: 2 } );
	// sides and back
	for ( const s of [ 1, - 1 ] ) for ( const [ az, el, len, w, d, b ] of [
		[ 60, 38, 0.135, 0.031, [ 0.35, 0.25, - 0.45 ], [ 0.08, - 0.12, - 0.72 ] ], [ 86, 34, 0.150, 0.034, [ 0.30, 0.14, - 0.70 ], [ 0.05, - 0.20, - 0.66 ] ], [ 98, 12, 0.128, 0.031, [ 0.15, 0.0, - 0.80 ], [ - 0.02, - 0.34, - 0.50 ] ], [ 118, 34, 0.165, 0.037, [ 0.20, 0.10, - 0.90 ], [ 0.05, - 0.26, - 0.52 ] ],
		[ 128, 0, 0.125, 0.032, [ 0.10, - 0.25, - 0.70 ], [ - 0.05, - 0.52, - 0.22 ] ], [ 152, 30, 0.172, 0.038, [ 0.12, - 0.05, - 0.85 ], [ 0.05, - 0.38, - 0.42 ] ], [ 156, - 8, 0.122, 0.032, [ 0.05, - 0.45, - 0.55 ], [ - 0.02, - 0.62, - 0.10 ] ], [ 140, - 26, 0.092, 0.027, [ 0.10, - 0.75, - 0.25 ], [ - 0.02, - 0.55, 0.0 ] ]
	] ) lock( { az: s * ( az + J( 4 ) ), el: el + J( 3 ), len: len * ( 1 + J( 0.06 ) ), width: w, dir: [ d[ 0 ] * s, d[ 1 ], d[ 2 ] ], bend: [ b[ 0 ] * s, b[ 1 ], b[ 2 ] ], tip: 0.70 }, { n: 2 } );
	for ( const [ az, el, len ] of [ [ 180, 48, 0.185 ], [ 178, 14, 0.158 ], [ 182, - 16, 0.110 ] ] ) lock( { az, el, len, width: 0.037, dir: [ J( 0.1 ), - 0.1, - 0.9 ], bend: [ J( 0.08 ), - 0.35 - ( 48 - el ) * 0.006, - 0.40 ] }, { n: 2 } );
	// bangs: broad blades that hang over the forehead and end between and beside the eyes
	const bang = ( x0, el, x1, y1, w, lift2 = 0.030 ) => {

		const a = hd.scalp( atan2( x0, 0.078 ) * 180 / PI, el, - 0.018 ).q, x2 = mix( a[ 0 ], x1, 0.66 ), y2 = mix( a[ 1 ], y1, 0.45 );
		lock( { pts: [ a, [ mix( a[ 0 ], x1, 0.28 ), a[ 1 ] + 0.010, a[ 2 ] + lift2 + 0.010 ], [ x2, y2, hd.faceZ( x2, y2 ) + 0.030 ], [ x1, y1, hd.faceZ( x1, y1 ) + 0.017 ] ], normal: [ 0, 1, 0.3 ], width: w, flat: 0.40, power: 0.74, belly: 0.40, tip: 0.62, round: 0.42 }, { n: 1, stiff: 0.8 } );

	};
	bang( 0.004, 44, - 0.004, 0.068, 0.0235 ); bang( - 0.026, 42, - 0.030, 0.092, 0.0225 ); bang( 0.030, 42, 0.034, 0.096, 0.0235 ); bang( - 0.052, 40, - 0.058, 0.078, 0.0235 ); bang( 0.056, 40, 0.062, 0.072, 0.0240 );
	bang( - 0.016, 52, - 0.017, 0.110, 0.0215, 0.036 ); bang( 0.018, 52, 0.020, 0.112, 0.0220, 0.036 );
	for ( const s of [ 1, - 1 ] ) lock( { pts: [ [ 0.066 * s, 0.150, 0.020 ], [ 0.083 * s, 0.128, 0.034 ], [ 0.081 * s, 0.080, 0.036 ], [ 0.070 * s, s > 0 ? 0.022 : 0.030, 0.040 ] ], normal: [ s, 0, 0.3 ], width: 0.0205, flat: 0.42, tip: 0.60, power: 0.8 }, { n: 1, stiff: 0.7 } );

	K.decals = { face: { origin: hd.P( - 0.11, - 0.05, 0 ), size: 0.22 * hd.s }, emblem: { origin: T( - 0.085 / wide, 1.235, 0 ), size: 0.17 * k, back: true } };
	return K;

}
