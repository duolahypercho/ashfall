// ENMA, "Crimson Oni": tall and broad, flame-red mane, horns, bare tattooed right side, black one-sleeve haori lined in crimson,
// pleated hakama, shrine rope belt with tassels, prayer beads and iron bracers.
import { anatomy } from './anatomy.mjs';
import { head } from './head.mjs';
import { Kit } from './kit.mjs';
import { boots } from './wear.mjs';
import { smin, smax, ss, sat, mix, fold, vnoise, blend, ellipsoid, roundCone, sphere, frame, add, sub, mul, rand, norm } from './sdf.mjs';
import { sweep } from './mesh.mjs';

const { abs, sqrt, sin, cos, atan2, hypot, PI, max, min, floor } = Math;

export function build() {

	const an = anatomy( 'enma', { bulk: 1.15, arms: 1.20, hands: 1.30, chest: 1.06, waist: 1.0, neck: 1.26 } ), K = new Kit( an ), { k, wide, lift, T, N, L, arm, armT, armUV } = an;
	const hd = head( an, { scale: 1.08, jaw: 1.12, chin: 1.35, brow: 1.45, nose: 1.0, wings: 1, width: 1.03, ears: 'pointed' } ), h01 = ( y ) => y / k - lift, X = ( x ) => x / ( k * wide );

	const M = {
		skin: K.material( 'skin', { a: [ 0.60, 0.295, 0.190 ], b: [ 0.72, 0.035, 0.012 ], soft: 0.0010, line: [ 0.30, 0.10, 0.07 ], toon: 'skin', glow: 1.3 } ),
		face: K.material( 'face', { a: [ 0.60, 0.295, 0.190 ], toon: 'face', decal: 'face' } ),
		hair: K.material( 'hair', { a: [ 0.50, 0.022, 0.010 ], b: [ 1.0, 0.33, 0.035 ], soft: 0.065, line: [ 0.17, 0.004, 0.006 ], lineWidth: 0.0010, toon: 'hair', glow: 0.55 } ),
		horn: K.material( 'horn', { a: [ 0.070, 0.055, 0.052 ], b: [ 0.95, 0.20, 0.03 ], soft: 0.040, line: [ 0.012, 0.008, 0.010 ], lineWidth: 0.0013, toon: 'metal', glow: 1.6 } ),
		haori: K.material( 'haori', { a: [ 0.020, 0.016, 0.021 ], b: [ 0.76, 0.42, 0.065 ], toon: 'cloth', decal: 'emblem' } ),
		coat: K.material( 'coat', { layer: 0.022, a: [ 0.020, 0.016, 0.021 ], b: [ 0.76, 0.42, 0.065 ], toon: 'cloth' } ),
		lining: K.material( 'lining', { a: [ 0.43, 0.014, 0.018 ], b: [ 0.76, 0.42, 0.065 ], toon: 'cloth' } ),
		hakama: K.material( 'hakama', { a: [ 0.205, 0.010, 0.016 ], b: [ 0.76, 0.42, 0.065 ], line: [ 0.045, 0.002, 0.006 ], lineWidth: 0.0018, toon: 'cloth' } ),
		rope: K.material( 'rope', { layer: 0.032, a: [ 0.74, 0.47, 0.13 ], line: [ 0.26, 0.12, 0.03 ], lineWidth: 0.0022, toon: 'cloth' } ),
		bead: K.material( 'bead', { a: [ 0.085, 0.010, 0.012 ], b: [ 0.80, 0.46, 0.08 ], toon: 'metal' } ),
		iron: K.material( 'iron', { a: [ 0.080, 0.078, 0.092 ], b: [ 0.80, 0.46, 0.08 ], toon: 'metal' } ),
		boot: K.material( 'boot', { a: [ 0.022, 0.018, 0.022 ], line: [ 0.42, 0.014, 0.018 ], lineWidth: 0.0045, toon: 'cloth' } ),
		sole: K.material( 'sole', { a: [ 0.60, 0.33, 0.07 ], toon: 'cloth' } )
	};

	// ---- skin: tattooed right arm and chest ----------------------------------------------------------------------
	const tattoo = ( x, y, z ) => {

		if ( x > 0.02 ) return - 0.05;
		const t = armT( x, y, z ), [ u, v ] = armUV( x, y, z ), th = atan2( v, u ), near = 0.10 - hypot( u, v );
		let d = - 0.05;
		[ 0.085, 0.165, 0.245 ].forEach( ( c, i ) => { // bands with flame tongues that reach toward the fist

			const w = c + 0.010 * sin( th * 2 + i * 1.7 ), q = abs( ( ( ( th / ( 2 * PI ) * 6 + i * 0.4 ) % 1 ) + 1 ) % 1 * 2 - 1 );
			d = max( d, min( t - w + 0.012, w + 0.004 + 0.034 * Math.pow( q, 1.5 ) - t, near ) );

		} );
		const px = X( x ) + 0.092, py = h01( y ) - 1.402, r = hypot( px, py * 1.12 ), a = atan2( py, - px ); // broken flame rings around the pectoral
		if ( z > 0 && t < 0.03 ) for ( const [ R, w, n, o ] of [ [ 0.030, 0.0065, 3, 0.4 ], [ 0.062, 0.0075, 5, 0.0 ], [ 0.098, 0.0085, 7, 1.1 ] ] ) { const s = abs( sin( a * n * 0.5 + o ) ); d = max( d, min( r - R + w, R + w * 0.4 + 0.016 * Math.pow( s, 6 ) - r, ( s - 0.12 ) * 0.06, 0.03 - abs( py ) + 0.10 ) ); }
		return d;

	};
	K.shell( 'skinUpper', ( x, y, z ) => smax( an.body( x, y, z ) + 0.0016 * ss( 1.530, 1.550, h01( y ) ), max( ( 1.02 + lift ) * k - y, ( armT( x, y, z ) - 0.56 ) * k, y - ( 1.554 + lift ) * k ), 0.002 ), { voxel: 0.0046, mat: M.skin, ao: ( x, y, z, a ) => min( a, hd.shadeUnderJaw( x, y, z ) ), tone: ( x, y, z ) => tattoo( x, y, z ) * k } );
	const thumbW = ( x, y, z ) => { const ax = abs( x ); return ss( 0.004, - 0.004, an.thumb( ax, y, z ) - min( an.palmS( ax, y, z ), an.fingerS( ax, y, z ) ) ); };
	K.shell( 'hands', ( x, y, z ) => max( an.hand( abs( x ), y, z ), ( 0.535 - armT( x, y, z ) ) * k ), { voxel: 0.0026, mat: M.skin, normalEps: 0.0024, error: 0.0004, maxEdge: 0.011, weigh: ( x, y, z ) => {

		const a = an.weights( x, y, z, { region: 'arm' } ), q = thumbW( x, y, z ); if ( q <= 0 ) return a;
		const b = an.weights( x, y, z, { region: 'thumb' } ); return a.map( ( v, i ) => mix( v, b[ i ], q ) );

	} } );

	// ---- iron bracers: three overlapping plates with gold rims --------------------------------------------------------
	const plate = ( t ) => ( t - 0.352 ) / 0.060;
	K.shell( 'bracers', ( x, y, z ) => {

		const ax = abs( x ), t = armT( x, y, z ), p = plate( t ), f = p - floor( p ), [ u ] = armUV( x, y, z );
		const d = an.armS( ax, y, z ) - ( 0.0075 + 0.0060 * f * ss( 1.0, 0.94, f ) + 0.010 * ss( 0.02, 0.05, u ) * ss( 1.0, 0.90, f ) * f ) * k;
		return smax( smax( d, ( 0.352 - t ) * k, 0.003 ), ( t - 0.532 ) * k, 0.003 );

	}, { voxel: 0.0036, mat: M.iron, tone: ( x, y, z ) => { const p = plate( armT( x, y, z ) ), f = p - floor( p ); return ( min( f - 0.80, 1.08 - f ) ) * 0.060 * k; }, normalEps: 0.0022, weigh: ( x, y, z ) => an.weights( x, y, z, { region: 'arm' } ) } );

	// ---- haori: covers the left side and the back, the right shoulder is bare -----------------------------------------
	const hips = ellipsoid( T( 0, 1.00, - 0.002 ), [ 0.150 * wide * k, 0.120 * k, 0.122 * k ] ), shoulder = roundCone( N( 0.050, 1.520, - 0.030 ), arm( 0.020, 0.018, 0 ), 0.050 * k, 0.086 * k );
	const sleeveAxis = roundCone( arm( 0.0, 0.006, 0 ), arm( 0.350, - 0.034, - 0.004 ), 0.092 * k, 0.128 * k ), sleeveIn = roundCone( arm( 0.10, 0.004, 0 ), arm( 0.375, - 0.036, - 0.004 ), 0.066 * k, 0.119 * k );
	const mass = ( x, y, z ) => { let d = smin( an.torso( x, y, z ) - 0.016 * k, hips( abs( x ), y, z ), 0.05 * k ); return smin( d, x > 0 ? shoulder( x, y, z ) : 1, 0.05 * k ); };
	const cloth = ( x, y, z ) => { // creases run from the left shoulder down to the belt

		const h = h01( y ), th = atan2( z, x ), r = hypot( X( x ) - 0.13, h - 1.47 ), a = atan2( h - 1.47, X( x ) - 0.13 );
		const drape = ss( 0.05, 0.16, r ) * ss( 0.52, 0.30, r ) * fold( a * 3.4 + vnoise( a * 2, h * 6, 3.1 ) * 0.4, 0.75 ), waist = ss( 1.22, 1.08, h ) * fold( th * 3.0 + sin( h * 22 ) * 0.2, 0.7 );
		return mass( x, y, z ) - ( 0.0085 * drape + 0.0090 * waist ) * k;

	};
	/** Signed distance to the open edge in front (diagonal, neck to right hip) and at the right shoulder blade behind. Positive = cloth. */
	const edge = ( x, y, z ) => { const h = h01( y ), q = ss( - 0.045, 0.045, z / k ); return X( x ) - mix( mix( - 0.150, - 0.066, sat( ( h - 1.05 ) / 0.47 ) ), mix( - 0.055, 0.060, sat( ( h - 1.05 ) / 0.47 ) ), q ); };
	const neckHole = ( x, y, z ) => sqrt( ( x / k ) ** 2 + ( z / k + 0.022 ) ** 2 ) - 0.088 + max( 0, 1.485 - h01( y ) ) * 1.3, rim = ( x, y, z ) => smin( edge( x, y, z ), neckHole( x, y, z ), 0.012 ); // the whole opening, neck included
	const sleeveFold = ( x, y, z ) => { const t = armT( x, y, z ), [ u, v ] = armUV( x, y, z ), a = atan2( v, u ); return ( 0.0100 * ss( 0.02, 0.16, t ) * fold( a * 6 / ( 2 * PI ) * 1.0 + t * 3.2 + sin( a * 2 ) * 0.2, 0.75 ) ) * k; };
	const sleeve = ( x, y, z ) => ( x < 0 ? 1 : smax( sleeveAxis( x, y, z ) - sleeveFold( x, y, z ), ( armT( x, y, z ) - 0.360 ) * k, 0.004 ) );
	K.shell( 'haori', ( x, y, z ) => {

		let d = smax( smax( cloth( x, y, z ), - rim( x, y, z ) * k, 0.004 ), y - ( 1.542 + lift ) * k, 0.006 );
		d = smin( d, sleeve( x, y, z ), 0.030 * k );
		return smax( smax( d, - ( x < 0 ? 1 : sleeveIn( x, y, z ) ), 0.003 ), ( 1.03 + lift ) * k - y + ( armT( x, y, z ) > 0.06 && x > 0 && hypot( ...armUV( x, y, z ) ) < 0.17 ? - 1 : 0 ), 0.003 );

	}, { voxel: 0.0050, mat: M.haori, normalEps: 0.0044, weigh: ( x, y, z ) => an.weights( x, y, z, { armRadius: x > 0 ? 0.15 : 0.02 } ), tone: ( x, y, z ) => {

		const t = armT( x, y, z ), s = x > 0 && hypot( ...armUV( x, y, z ) ) < 0.18 ? t - 0.336 : - 1; return max( s, t > 0.14 && x > 0 ? - 1 : 0.0150 - rim( x, y, z ) ) * k;

	} } );
	K.shell( 'sleeveLining', ( x, y, z ) => ( x < 0 ? 1 : smax( smax( abs( sleeveIn( x, y, z ) - 0.0045 * k ) - 0.0042 * k, ( armT( x, y, z ) - 0.352 ) * k, 0.002 ), ( 0.20 - armT( x, y, z ) ) * k, 0.002 ) ), { voxel: 0.0060, mat: M.lining, occlude: false, cull: false, weigh: ( x, y, z ) => an.weights( x, y, z, { region: 'arm' } ) } );
	// thick folded collar along the open edge
	const collarS = ( x, y, z ) => smax( smax( cloth( x, y, z ) - 0.0085 * k, ( abs( rim( x, y, z ) - 0.004 ) - 0.0215 ) * k, 0.006 ), max( ( 1.04 + lift ) * k - y, y - ( 1.545 + lift ) * k ), 0.006 );
	K.shell( 'haoriCollar', collarS, { voxel: 0.0042, mat: M.lining, tone: ( x, y, z ) => ( abs( rim( x, y, z ) - 0.004 ) - 0.0140 ) * k, weigh: ( x, y, z ) => an.weights( x, y, z, { region: 'torso' } ) } );

	// ---- prayer beads ----------------------------------------------------------------------------------------------------
	// a real necklace: a loop of beads dropped over the neck and left to settle on body and cloth
	const surface = ( x, y, z ) => min( an.body( x, y, z ), smax( cloth( x, y, z ) - 0.0085 * k, - rim( x, y, z ) * k, 0.004 ) );
	const R = 0.0205 * k, COUNT = 23, beads = Array.from( { length: COUNT }, ( _, i ) => { const a = i / COUNT * 2 * PI; return { r: i === 0 ? R * 1.45 : R, p: [ 0.125 * sin( a ) * k, ( 1.60 - 0.05 * cos( a ) + lift ) * k, ( 0.010 + 0.135 * cos( a ) ) * k ] }; } );
	for ( const b of beads ) b.q = b.p;
	for ( let step = 0; step < 420; step ++ ) {

		for ( const b of beads ) { const v = mul( sub( b.p, b.q ), 0.94 ); b.q = b.p; b.p = add( b.p, add( v, [ 0, - 0.00045, 0 ] ) ); }
		for ( let it = 0; it < 6; it ++ ) {

			for ( let i = 0; i < COUNT; i ++ ) { const b = beads[ i ], c = beads[ ( i + 1 ) % COUNT ], d = sub( c.p, b.p ), l = hypot( ...d ), e = mul( d, 0.5 * ( l - ( b.r + c.r ) * 0.985 ) / l ); b.p = add( b.p, e ); c.p = sub( c.p, e ); }
			for ( const b of beads ) {

				const [ x, y, z ] = b.p, d = surface( x, y, z ) - b.r * 0.90; if ( d >= 0 ) continue;
				const e = 0.002, n = norm( [ surface( x + e, y, z ) - surface( x - e, y, z ), surface( x, y + e, z ) - surface( x, y - e, z ), surface( x, y, z + e ) - surface( x, y, z - e ) ] );
				b.p = add( b.p, mul( n, - d ) ); b.q = add( b.q, mul( sub( b.p, b.q ), 0.35 ) ); // friction

			}

		}

	}

	const ball = beads.map( ( b ) => sphere( b.p, b.r ) );
	K.shell( 'beads', ( x, y, z ) => { let d = 1; for ( const b of ball ) d = min( d, b( x, y, z ) ); return d; }, { voxel: 0.0044, mat: M.bead, region: 'torso', error: 0.0009, tone: ( x, y, z ) => { let i = 0, d = 1; ball.forEach( ( b, j ) => { const v = b( x, y, z ); if ( v < d ) { d = v; i = j; } } ); return i === 0 || i === 6 || i === COUNT - 6 ? 0.02 : - 0.02; } } );

	// ---- hakama -------------------------------------------------------------------------------------------------------------
	const seat = ellipsoid( T( 0, 0.965, - 0.004 ), [ 0.168 * k * 1.06, 0.125 * k, 0.136 * k ] ), legO = roundCone( L( 0.100, 0.900, 0 ), L( 0.158, 0.215, - 0.004 ), 0.122 * k, 0.158 * k ), legI = roundCone( L( 0.115, 0.700, 0 ), L( 0.158, 0.170, - 0.004 ), 0.090 * k, 0.146 * k );
	const pleat = ( x, y, z ) => { const h = y / k, c = mix( 0.158, 0.100, sat( ( h - 0.215 ) / 0.685 ) ), a = atan2( z / k, abs( x ) / k - c ); return a / ( 2 * PI ) * 13 + ( x > 0 ? 0.0 : 0.5 ); };
	const legs = ( x, y, z ) => { const ax = abs( x ), h = y / k, p = pleat( x, y, z ), f = ( ( p % 1 ) + 1 ) % 1, depth = mix( 0.0165, 0.004, sat( ( h - 0.25 ) / 0.62 ) ); return legO( ax, y, z ) - ( Math.pow( f, 1.6 ) * ss( 1.0, 0.90, f ) * depth + 0.004 * sin( h * 9 + p ) * ss( 0.9, 0.4, h ) ) * k; };
	K.shell( 'hakama', ( x, y, z ) => { const ax = abs( x ); const d = smin( seat( ax, y, z ), legs( x, y, z ), 0.030 * k ); return smax( smax( max( d, y - ( 1.065 + lift ) * k ), 0.215 * k - y, 0.003 ), - max( legI( ax, y, z ), y - 0.60 * k ), 0.003 ); }, {
		voxel: 0.0056, mat: M.hakama, normalEps: 0.0044, phase: ( x, y, z ) => pleat( x, y, z ) + 0.03, tone: ( x, y ) => 0.234 * k - y, weigh: ( x, y, z ) => an.weights( x, y, z, { region: 'auto', armRadius: - 1 } )
	} );
	// coat tails and front apron: big moving shapes
	const drape = ( th0, th1, len, r0, flareTo, wave ) => ( s, v ) => {

		const th = mix( th0, th1, s ) * PI / 180, flare = flareTo * Math.pow( v, 0.9 ), wob = ( 0.018 * sin( th * 6 + 0.6 ) + 0.009 * sin( th * 14 ) ) * v * wave, c = abs( s * 2 - 1 );
		return [ ( r0 * 1.08 + flare + wob ) * sin( th ) * k, ( 1.050 + lift - len * v * ( 1 - 0.22 * Math.pow( c, 2.5 ) ) ) * k, ( ( r0 * 0.88 + flare + wob ) * cos( th ) ) * k ];

	};
	const swing = ( stiff, tip, wind ) => () => ( { anchor: 'hips', stiff, stiffTip: tip, damp: 0.085, gravity: 0.85, wind, radius: 0.02, collide: 1 } );
	const gold = ( e ) => ( u, v ) => max( ( v - 1 ) * e + 0.021, ( abs( u * 2 - 1 ) - 1 ) * e * 0.5 + 0.016 );
	K.panel( 'coatTail', drape( 96, 264, 0.80, 0.180, 0.150, 1 ), { mat: M.coat, lining: M.lining, cols: 7, nodes: 5, across: 56, down: 40, thick: 0.007, chain: swing( 0.26, 0.05, 0.85 ), tone: gold( 0.80 ) } );
	K.panel( 'apron', drape( - 24, 24, 0.56, 0.176, 0.070, 0.5 ), { mat: M.coat, lining: M.lining, cols: 4, nodes: 4, across: 24, down: 30, thick: 0.007, chain: swing( 0.30, 0.08, 0.6 ), tone: gold( 0.56 ) } );

	// ---- shrine rope, knot and tassels ------------------------------------------------------------------------------------------
	const ropeAt = ( x, y, z ) => { const h = h01( y ) - 1.055 + 0.010 * cos( atan2( x, z ) ), d = min( mass( x, y, z ), seat( abs( x ), y, z ) ) / k - 0.024; return [ d, h, atan2( z, x ) ]; };
	const strand = ( x, y, z ) => { const [ d, h, th ] = ropeAt( x, y, z ); return atan2( h, d ) / ( 2 * PI ) * 3 + th / ( 2 * PI ) * 27; };
	K.shell( 'rope', ( x, y, z ) => { const [ d, h ] = ropeAt( x, y, z ); return ( hypot( d, h ) - 0.0245 - 0.0075 * fold( strand( x, y, z ), 0.6 ) ) * k * 0.85; }, { voxel: 0.0046, mat: M.rope, phase: strand, normalEps: 0.003, region: 'torso' } );
	const kn = T( 0.070, 1.050, 0.158 ), kq = k * 1.0;
	K.shell( 'knot', blend( 0.008 * k, ellipsoid( kn, [ 0.040 * kq, 0.032 * kq, 0.030 * kq ], frame( 0, 20, 24 ) ), ellipsoid( add( kn, [ 0.040 * k, 0.026 * k, - 0.012 * k ] ), [ 0.040 * kq, 0.019 * kq, 0.018 * kq ], frame( 0, 30, 34 ) ), ellipsoid( add( kn, [ - 0.042 * k, 0.018 * k, 0.0 ] ), [ 0.038 * kq, 0.018 * kq, 0.018 * kq ], frame( 0, 5, - 28 ) ) ), { voxel: 0.0042, mat: M.rope, region: 'torso', phase: ( x, y, z ) => ( x + y * 0.8 ) / ( 0.017 * k ) } );
	for ( const [ dx, l, dz ] of [ [ 0.030, 0.40, 0.006 ], [ - 0.022, 0.33, 0.014 ] ] ) K.cord( 'tassel', [ add( kn, [ dx * 0.4 * k, - 0.018 * k, 0.014 * k ] ), add( kn, [ dx * k, - l * 0.35 * k, ( 0.026 + dz ) * k ] ), add( kn, [ dx * 1.4 * k, - l * 0.70 * k, ( 0.024 + dz ) * k ] ), add( kn, [ dx * 1.7 * k, - l * k, ( 0.018 + dz ) * k ] ) ], {
		mat: M.rope, nodes: 5, rings: 46, sides: 10, radius: ( u ) => ( u < 0.62 ? 0.0095 + 0.0012 * sin( u * 90 ) : u < 0.70 ? 0.0150 : mix( 0.0130, 0.0265, ss( 0.70, 1, u ) ) ) * k, phase: ( u, a ) => ( u < 0.70 ? u * 22 + a / ( 2 * PI ) * 0 : a / ( 2 * PI ) * 10 ),
		chain: { anchor: 'hips', stiff: 0.06, stiffTip: 0.01, damp: 0.05, gravity: 1.2, wind: 0.6, radius: 0.026, collide: 1 }
	} );

	const bt = boots( an, { size: 1.12, shaft: 0.30 } );
	K.shell( 'soles', bt.trim, { voxel: 0.0040, mat: M.sole, region: 'leg' } );
	K.shell( 'boots', bt.upper, { voxel: 0.0044, mat: M.boot, region: 'leg', phase: ( x, y, z ) => ( y / k - 0.10 + 0.30 * ( z / k ) * ss( 0.20, 0.06, y / k ) ) / 0.052, normalEps: 0.003 } );

	// ---- head -----------------------------------------------------------------------------------------------------------------------
	K.shell( 'head', ( x, y, z ) => smax( smin( hd.full( x, y, z ), an.neckS( abs( x ), y, z ), 0.014 * k ), ( 1.550 + lift ) * k - y, 0.002 ), {
		voxel: 0.0028, mat: M.face, normalSdf: ( x, y, z ) => smin( hd.shade( x, y, z ), an.neckS( abs( x ), y, z ), 0.014 * k ), normalEps: 0.0040, round: hd.round, outline: 0.9, error: 0.0003, maxEdge: 0.009,
		ao: hd.shadeUnderJaw,
		weigh: ( x, y, z ) => { const q = ss( - 0.012 * k, 0.012 * k, an.neckS( abs( x ), y, z ) - hd.full( x, y, z ) ), W = an.weights( x, y, z, { region: 'head' } ).fill( 0 ); W[ 4 ] = q; W[ 3 ] = ( 1 - q ) * ss( 1.50, 1.545, h01( y ) ); W[ 2 ] = 1 - W[ 3 ] - W[ 4 ]; return W; }
	} );
	const hairline = ( az ) => mix( mix( 26, 12, ss( 14, 62, az ) ), mix( - 6, - 42, ss( 88, 150, az ) ), ss( 60, 92, az ) );
	K.shell( 'hairCap', hd.cap( 0.0100, hairline ), { voxel: 0.0040, mat: M.hair, region: 'head', outline: 0.7, tone: () => - 1 } );
	for ( const s of [ 1, - 1 ] ) { // horns: thick ringed base, sweeping out and up

		const pts = [ [ 0.036, 0.140, 0.062 ], [ 0.060, 0.182, 0.098 ], [ 0.094, 0.232, 0.102 ], [ 0.108, 0.292, 0.066 ], [ 0.100, 0.338, 0.026 ] ].map( ( p ) => hd.P( p[ 0 ] * s, p[ 1 ], p[ 2 ] ) );
		K.mesh( 'horn', ( lod ) => sweep( pts, { rings: lod ? 8 : 54, sides: lod ? 6 : 16, up: [ s, 0, 0 ], width: ( u ) => ( 0.0205 * Math.pow( 1 - u, 0.72 ) * ( 1 + 0.07 * abs( sin( u * 34 ) ) * ss( 0.75, 0.55, u ) ) + 0.0004 ) * hd.s } ), { mat: M.horn, weigh: () => [ [ 4, 1 ] ], tone: ( i, m ) => ( m.u[ i ] - 0.70 ) * 0.27, phase: ( i, m ) => ( m.u[ i ] < 0.62 ? m.u[ i ] * 34 / PI : 0.5 ) } );

	}

	const rnd = rand( 41 ), J = ( v ) => ( rnd() * 2 - 1 ) * v, strands = ( i, m ) => cos( m.a[ i ] ) * 1.5;
	const lock = ( spec, chain ) => {

		const g = hd.lock( { rings: 18, belly: 0.45, power: 0.9, ...spec } ), n = chain?.n ?? 0, C3 = g.pts, at = ( u ) => { const s = u * 3, i = min( 2, floor( s ) ), f = s - i; return C3[ i ].map( ( v, j ) => mix( v, C3[ i + 1 ][ j ], f ) ); };
		const first = n ? K.chain( Array.from( { length: n + 1 }, ( _, i ) => at( i / n ) ), { anchor: 'head', stiff: 0.50, stiffTip: 0.22, damp: 0.14, gravity: 0.30, wind: 0.6, radius: 0.016, collide: 0, ...chain } ) : 0;
		K.mesh( 'lock', ( lod ) => ( lod ? hd.lock( { belly: 0.45, power: 0.9, ...spec, lod: true } ) : g ).mesh, { mat: M.hair, outline: 0.9, phase: strands, weigh: ( i, m ) => n ? K.along( first, n, m.u[ i ], 'head', 0.22 ) : [ [ 4, 1 ] ], tone: ( i, m ) => ( m.u[ i ] - ( spec.tip ?? 0.70 ) ) * g.len, shift: rnd() } );

	};
	// swept back from the forehead between and around the horns
	for ( const [ az, el, len, w, d, b ] of [
		[ 0, 44, 0.200, 0.040, [ 0, 0.95, 0.15 ], [ 0, 0.20, - 0.85 ] ], [ 17, 40, 0.185, 0.036, [ 0.10, 0.95, 0.15 ], [ 0.12, 0.15, - 0.85 ] ], [ - 17, 40, 0.190, 0.036, [ - 0.10, 0.95, 0.15 ], [ - 0.12, 0.15, - 0.85 ] ],
		[ 48, 42, 0.215, 0.042, [ 0.45, 0.70, - 0.10 ], [ 0.30, 0.05, - 0.80 ] ], [ - 48, 42, 0.220, 0.042, [ - 0.45, 0.70, - 0.10 ], [ - 0.30, 0.05, - 0.80 ] ],
		[ 6, 72, 0.285, 0.052, [ 0.05, 0.75, - 0.20 ], [ 0.05, 0.12, - 0.85 ] ], [ - 50, 70, 0.275, 0.050, [ - 0.35, 0.62, - 0.25 ], [ - 0.28, 0.05, - 0.80 ] ], [ 56, 68, 0.270, 0.050, [ 0.38, 0.60, - 0.25 ], [ 0.30, 0.05, - 0.80 ] ],
		[ 176, 82, 0.310, 0.056, [ 0, 0.52, - 0.62 ], [ 0, - 0.02, - 0.85 ] ], [ - 142, 66, 0.300, 0.054, [ - 0.25, 0.32, - 0.75 ], [ - 0.20, - 0.12, - 0.75 ] ], [ 138, 64, 0.300, 0.054, [ 0.26, 0.30, - 0.75 ], [ 0.22, - 0.12, - 0.75 ] ]
	] ) lock( { az: az + J( 3 ), el: el + J( 3 ), len, width: w, dir: d, bend: b, tip: 0.60 }, { n: 2 } );
	for ( const s of [ 1, - 1 ] ) for ( const [ az, el, len, w, d, b, n ] of [
		[ 72, 34, 0.205, 0.042, [ 0.45, 0.20, - 0.55 ], [ 0.10, - 0.15, - 0.80 ], 2 ], [ 92, 14, 0.215, 0.042, [ 0.30, - 0.05, - 0.75 ], [ 0.02, - 0.40, - 0.60 ], 2 ], [ 112, 38, 0.260, 0.050, [ 0.30, 0.10, - 0.85 ], [ 0.08, - 0.25, - 0.70 ], 2 ],
		[ 122, 4, 0.330, 0.050, [ 0.20, - 0.25, - 0.75 ], [ - 0.02, - 0.72, - 0.22 ], 3 ], [ 148, 28, 0.400, 0.056, [ 0.14, 0.0, - 0.95 ], [ 0.02, - 0.68, - 0.30 ], 3 ], [ 150, - 10, 0.380, 0.050, [ 0.12, - 0.40, - 0.70 ], [ 0.02, - 0.80, - 0.05 ], 3 ], [ 132, - 26, 0.300, 0.042, [ 0.22, - 0.70, - 0.40 ], [ 0.0, - 0.78, 0.02 ], 3 ]
	] ) lock( { az: s * ( az + J( 4 ) ), el: el + J( 3 ), len: len * ( 1 + J( 0.07 ) ), width: w, dir: [ d[ 0 ] * s, d[ 1 ], d[ 2 ] ], bend: [ b[ 0 ] * s, b[ 1 ], b[ 2 ] ], tip: 0.62 }, { n, collide: n > 2 ? 1 : 0, ...( n > 2 ? { stiff: 0.22, stiffTip: 0.04, gravity: 0.7, wind: 0.9 } : {} ) } );
	for ( const [ az, el, len ] of [ [ 180, 46, 0.440 ], [ 177, 12, 0.460 ], [ 184, - 20, 0.390 ] ] ) lock( { az, el, len, width: 0.056, dir: [ J( 0.08 ), - 0.05, - 0.95 ], bend: [ J( 0.06 ), - 0.74, - 0.22 ], tip: 0.62 }, { n: 3, collide: 1, stiff: 0.20, stiffTip: 0.03, gravity: 0.7, wind: 0.9 } );
	// two long strands frame the face, short ones close the temples
	for ( const s of [ 1, - 1 ] ) {

		lock( { pts: [ [ 0.054 * s, 0.165, 0.040 ], [ 0.084 * s, 0.150, 0.058 ], [ 0.096 * s, 0.070, 0.034 ], [ 0.088 * s, s > 0 ? - 0.060 : - 0.045, 0.018 ] ], normal: [ s * 0.6, 0.6, 0.5 ], width: 0.0200, flat: 0.45, tip: 0.58 }, { n: 2, stiff: 0.45 } );
		lock( { pts: [ [ 0.068 * s, 0.140, 0.010 ], [ 0.092 * s, 0.112, 0.030 ], [ 0.088 * s, 0.050, 0.034 ], [ 0.071 * s, - 0.012, 0.040 ] ], normal: [ s, 0, 0.3 ], width: 0.0270, flat: 0.42, tip: 0.62 }, { n: 1, stiff: 0.7 } );

	}

	K.decals = { face: { origin: hd.P( - 0.11, - 0.05, 0 ), size: 0.22 * hd.s }, emblem: { origin: [ - 0.120 * k, ( 1.17 + lift ) * k, 0 ], size: 0.24 * k, back: true } };
	return K;

}
