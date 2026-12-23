// What stands where. Returns { meshes: { name: { data, proxy, instances: [...] } } }.
// The fight lane (|x| < 13, -4 < z < 5) stays empty. A low, open corridor behind the middle keeps the fighters readable.
import * as THREE from 'three/webgpu';
import { baseHeight } from '../../core/terrain.js';
import * as G from './geom.js';

const STRATA = 2, MASONRY = 3;

export function buildLayout() {

	const meshes = {}, rand = G.rng( 7041 );
	const R = ( a, b ) => a + rand() * ( b - a );
	const def = ( name, mesh, proxy ) => { meshes[ name ] = { data: G.finish( mesh ), proxy, instances: [] }; };

	/** y is measured from the ground under (x, z); negative sinks the base. */
	const put = ( name, x, y, z, { rot = [ 0, 0, 0 ], s = 1, layer = STRATA, paint = 0, tint = [ 1, 1, 1 ], ground } = {} ) => {

		const g = ground ?? baseHeight( x, z );
		const matrix = new THREE.Matrix4().compose( new THREE.Vector3( x, g + y, z ), new THREE.Quaternion().setFromEuler( new THREE.Euler( ...rot ) ), Array.isArray( s ) ? new THREE.Vector3( ...s ) : new THREE.Vector3( s, s, s ) );
		meshes[ name ].instances.push( { matrix, layer, paint, tint, ground: g, seed: rand() } );
		return matrix;

	};

	// ---- unique meshes -----------------------------------------------------------------------------
	const ellipsoid = [ { shape: 'ellipsoid', c: [ 0, 0, 0 ], h: [ 0.85, 0.75, 0.85 ] } ];
	for ( let i = 0; i < 4; i ++ ) def( 'rock' + i, G.boulder( 11 + i * 31, { detail: 13, cuts: 11 + i * 3 } ), ellipsoid );
	for ( let i = 0; i < 3; i ++ ) def( 'stone' + i, G.boulder( 301 + i * 17, { detail: 7, cuts: 9, strata: 0.04 } ), ellipsoid );
	for ( let i = 0; i < 3; i ++ ) def( 'pebble' + i, G.boulder( 501 + i * 13, { detail: 2, cuts: 7, strata: 0 } ), ellipsoid );
	for ( let i = 0; i < 2; i ++ ) def( 'spire' + i, G.warp( G.boulder( 700 + i * 9, { detail: 15, cuts: 18, strata: 0.11 } ), ( x, y, z ) => [ x * ( 1 - Math.max( 0, y ) * 0.45 ), y * 2.6, z * ( 1 - Math.max( 0, y ) * 0.45 ) ] ), [ { shape: 'ellipsoid', c: [ 0, 0.2, 0 ], h: [ 0.7, 2.2, 0.7 ] } ] );

	const box = ( sx, sy, sz ) => [ { shape: 'box', c: [ 0, 0, 0 ], h: [ sx / 2, sy / 2, sz / 2 ] } ];
	for ( let i = 0; i < 4; i ++ ) def( 'block' + i, G.block( 1.1, 0.55, 0.7, { seed: 40 + i, r: 0.055, step: 0.11, chips: 4 + i, chip: 0.13 } ), box( 1.1, 0.55, 0.7 ) );
	def( 'slab', G.block( 2.2, 0.3, 1.0, { seed: 61, r: 0.07, step: 0.13, chips: 7, chip: 0.16 } ), box( 2.2, 0.3, 1.0 ) );
	def( 'slabBroken', G.block( 1.8, 0.34, 0.9, { seed: 62, r: 0.06, step: 0.11, chips: 6, broken: 1 } ), box( 1.8, 0.34, 0.9 ) );
	def( 'drum', G.column( 1.25, 0.55, 0.54, { seed: 5, radial: 40, step: 0.12, flutes: 16, cracks: 0.04 } ), [ { shape: 'cylinder', c: [ 0, 0.62, 0 ], h: [ 0.55, 0.62, 0.55 ] } ] );
	def( 'pillar', G.column( 3.6, 0.56, 0.47, { seed: 9, radial: 40, step: 0.13, flutes: 16, broken: 0.9, cracks: 0.06 } ), [ { shape: 'cylinder', c: [ 0, 1.6, 0 ], h: [ 0.52, 1.6, 0.52 ] } ] );
	def( 'plinth', G.block( 1.5, 0.5, 1.5, { seed: 77, r: 0.08, step: 0.14, chips: 6 } ), box( 1.5, 0.5, 1.5 ) );

	// rope-bound monoliths: 4.8 m tall in mesh units, base at y = 0
	for ( let i = 0; i < 2; i ++ ) {

		const h = 4.8, hx = 0.72 - i * 0.08, hz = 0.52;
		const taper = ( y ) => 1 - 0.34 * ( y / h );
		const body = G.warp( G.block( hx * 2, h, hz * 2, { seed: 90 + i, r: 0.2, step: 0.14, chips: 14, chip: 0.3, rough: 0.075 } ), ( x, y, z ) => {

			const yy = y + h / 2, k = taper( yy );
			const top = Math.max( 0, yy - h * 0.82 ) * ( i ? - x : x ) * 0.9;
			return [ x * k + G.fbm( yy * 0.9, i, 0 ) * 0.14, yy - Math.max( 0, top ), z * k ];

		} );
		const parts = [ body ];
		for ( const [ y, rr, sag ] of [ [ h * 0.60, 0.085, 0.16 ], [ h * 0.555, 0.055, 0.05 ] ] ) parts.push( G.ropeBand( hx * taper( y ) + 0.02, hz * taper( y ) + 0.02, y, rr, sag ) );
		for ( const sx of [ - 0.3, 0.2 ] ) parts.push( G.shide( sx - 0.05, h * 0.60 - 0.22, hz * taper( h * 0.55 ) + 0.14, 1.05 ) );
		def( 'monolith' + i, G.merge( parts ), [ { shape: 'box', c: [ 0, 2.3, 0 ], h: [ hx * 0.85, 2.3, hz * 0.85 ] } ] );

	}

	// stone lantern, about 2.3 m
	{

		const post = ( x, z ) => G.transform( G.block( 0.09, 0.42, 0.09, { seed: 3, r: 0.02, step: 0.1, chips: 1, chip: 0.02, rough: 0.006 } ), { pos: [ x, 1.42, z ] } );
		const flame = G.transform( G.block( 0.2, 0.24, 0.2, { seed: 4, r: 0.08, step: 0.1, chips: 0, rough: 0 } ), { pos: [ 0, 1.38, 0 ] } );
		flame.kind = flame.kind.map( () => G.KIND.FLAME );
		const roof = G.warp( G.block( 1.0, 0.34, 1.0, { seed: 8, r: 0.05, step: 0.09, chips: 5, chip: 0.11, rough: 0.012 } ), ( x, y, z ) => {

			const t = ( y + 0.17 ) / 0.34, k = 1 - 0.68 * t, lift = Math.pow( Math.max( Math.abs( x ), Math.abs( z ) ) * 2, 4 ) * 0.09 * ( 1 - t );
			return [ x * k, y + lift + 1.83, z * k ];

		} );
		def( 'lantern', G.merge( [
			G.transform( G.block( 0.78, 0.28, 0.78, { seed: 1, r: 0.06, step: 0.1, chips: 5, chip: 0.08 } ), { pos: [ 0, 0.14, 0 ] } ),
			G.column( 0.86, 0.19, 0.16, { seed: 2, radial: 16, step: 0.1, cracks: 0.012 } ).constructor === Object ? G.transform( G.column( 0.86, 0.19, 0.16, { seed: 2, radial: 16, step: 0.1, cracks: 0.012 } ), { pos: [ 0, 0.26, 0 ] } ) : null,
			G.transform( G.block( 0.66, 0.17, 0.66, { seed: 5, r: 0.04, step: 0.09, chips: 4, chip: 0.05, rough: 0.01 } ), { pos: [ 0, 1.14, 0 ] } ),
			post( - 0.21, - 0.21 ), post( 0.21, - 0.21 ), post( - 0.21, 0.21 ), post( 0.21, 0.21 ), flame,
			G.transform( G.block( 0.6, 0.09, 0.6, { seed: 6, r: 0.025, step: 0.09, chips: 2, chip: 0.04, rough: 0.008 } ), { pos: [ 0, 1.66, 0 ] } ),
			roof,
			G.transform( G.boulder( 31, { detail: 3, cuts: 4, rough: 0.1, strata: 0 } ), { pos: [ 0, 2.09, 0 ], scale: [ 0.11, 0.14, 0.11 ] } )
		] ), [ { shape: 'box', c: [ 0, 0.6, 0 ], h: [ 0.25, 0.6, 0.25 ] }, { shape: 'box', c: [ 0, 1.6, 0 ], h: [ 0.42, 0.45, 0.42 ] } ] );

	}

	// the great torii: about 10 m, one end of the lintel snapped off
	{

		const post = ( side ) => {

			const c = G.column( 9.0, 0.66, 0.5, { seed: 100 + side, radial: 36, step: 0.2, rough: 0.03, cracks: 0.09 } );
			return G.transform( c, { pos: [ side * 3.55, 0, 0 ], rot: [ 0, 0, side * 0.032 ] } );

		};

		const sweep = ( x, amt ) => Math.pow( Math.abs( x ) / 5.6, 3.2 ) * amt;
		const kasagi = G.warp( G.block( 10.4, 0.62, 1.15, { seed: 111, r: 0.09, step: 0.2, chips: 12, chip: 0.32, rough: 0.035, broken: - 1 } ), ( x, y, z ) => [ x, y + 9.22 + sweep( x, 0.75 ), z ] );
		const cap = G.warp( G.block( 10.9, 0.32, 1.42, { seed: 112, r: 0.08, step: 0.2, chips: 14, chip: 0.36, rough: 0.03, broken: - 1 } ), ( x, y, z ) => [ x + 0.1, y * ( 1 + Math.pow( Math.abs( x ) / 5.6, 3 ) * 0.6 ) + 9.68 + sweep( x, 0.95 ), z ] );
		const nuki = G.warp( G.block( 9.3, 0.6, 0.52, { seed: 113, r: 0.06, step: 0.18, chips: 9, chip: 0.18, broken: - 1 } ), ( x, y, z ) => [ x, y + 7.35 - x * 0.008, z ] );
		const hub = G.transform( G.block( 0.9, 1.5, 0.42, { seed: 114, r: 0.06, step: 0.14, chips: 5 } ), { pos: [ 0, 8.3, 0 ] } );
		const foot = ( side ) => G.transform( G.column( 0.75, 0.98, 0.82, { seed: 120 + side, radial: 32, step: 0.12, cracks: 0.05 } ), { pos: [ side * 3.55, - 0.05, 0 ] } );
		const rope = G.tube( Array.from( { length: 80 }, ( _, i ) => { const t = i / 79; return [ - 3.1 + 6.2 * t, 6.85 - Math.sin( t * Math.PI ) * 0.85, 0.36 ]; } ), ( t ) => 0.07 + Math.sin( t * Math.PI ) * 0.13 + Math.sin( t * 190 ) * 0.014, { sides: 9 } );
		const papers = [ 0.22, 0.4, 0.6, 0.78 ].map( ( t ) => G.shide( - 3.1 + 6.2 * t, 6.85 - Math.sin( t * Math.PI ) * 0.95, 0.5, 2.6 ) );
		def( 'torii', G.merge( [ post( - 1 ), post( 1 ), foot( - 1 ), foot( 1 ), kasagi, cap, nuki, hub, rope, ...papers ] ), [
			{ shape: 'cylinder', c: [ - 3.55, 4.5, 0 ], h: [ 0.58, 4.5, 0.58 ] }, { shape: 'cylinder', c: [ 3.55, 4.5, 0 ], h: [ 0.58, 4.5, 0.58 ] },
			{ shape: 'box', c: [ 0, 9.5, 0 ], h: [ 4.9, 0.45, 0.6 ] }, { shape: 'box', c: [ 0, 7.35, 0 ], h: [ 4.4, 0.3, 0.26 ] }
		] );

	}

	// ---- placement ---------------------------------------------------------------------------------
	const gate = { x: - 6.5, z: - 31 };
	put( 'torii', gate.x, - 0.4, gate.z, { rot: [ 0.015, 0.12, 0.055 ], s: 0.9, layer: MASONRY, paint: 1 } );
	// its fallen lintel piece and rubble
	put( 'slabBroken', gate.x - 6.0, 0.12, gate.z + 2.2, { rot: [ 0.06, 0.5, 0.2 ], s: [ 1.3, 2.0, 1.2 ], layer: MASONRY, paint: 0.8 } );
	// broad worn steps up to the gate
	for ( let i = 0; i < 4; i ++ ) for ( let k = - 2; k <= 2; k ++ ) {

		if ( ( i === 3 && Math.abs( k ) === 2 ) || ( i === 0 && k === 2 ) ) continue;
		const x = gate.x + 2.0 + k * 2.18 + R( - 0.08, 0.08 ), z = - 19 - i * 0.92;
		put( 'slab', x, 0.04 + i * 0.22 + R( - 0.03, 0.03 ), z, { rot: [ R( - 0.02, 0.02 ), R( - 0.04, 0.04 ), R( - 0.025, 0.025 ) ], layer: MASONRY, ground: baseHeight( x, - 19 ) } );

	}

	// monoliths
	put( 'monolith0', - 9.6, - 0.35, - 9.4, { rot: [ 0, 0.28, 0.03 ], s: 1.1, layer: STRATA } );
	put( 'monolith1', 8.3, - 0.4, - 10.6, { rot: [ 0.02, - 0.34, - 0.05 ], s: 1.0, layer: STRATA } );
	put( 'monolith0', 12.6, - 0.4, - 14.5, { rot: [ 0, - 0.55, 0.02 ], s: 1.3, layer: STRATA } );
	put( 'monolith1', - 16.5, - 0.4, - 13.5, { rot: [ 0, 0.6, 0.04 ], s: 1.15, layer: STRATA } );
	put( 'monolith1', 19, - 0.4, - 8, { rot: [ 0, - 0.9, - 0.03 ], s: 0.95, layer: STRATA } );
	put( 'monolith0', - 20, - 0.4, - 6.5, { rot: [ 0, 0.9, - 0.05 ], s: 0.9, layer: STRATA } );

	// broken walls: courses of blocks, ragged toward one end
	const wall = ( x0, z0, yaw, len, courses, fall ) => {

		const cos = Math.cos( yaw ), sin = Math.sin( yaw );
		for ( let c = 0; c < courses; c ++ ) for ( let i = 0; i < len; i ++ ) {

			const t = i / Math.max( 1, len - 1 ), limit = courses * ( fall > 0 ? 1 - t * 0.85 : 0.15 + t * 0.85 ) + R( - 0.7, 0.9 );
			if ( c > limit ) continue;
			const u = ( i - len / 2 ) * 1.12 + ( c % 2 ) * 0.55 + R( - 0.13, 0.13 );
			const x = x0 + cos * u, z = z0 - sin * u + R( - 0.13, 0.13 );
			const top = c + 1 > limit - 0.5 && c > 0;
			put( 'block' + Math.floor( R( 0, 4 ) ), x, 0.18 + c * 0.52 - ( top ? 0.02 : 0 ), z, { rot: [ R( - 0.04, 0.04 ) + ( rand() < 0.1 ? 0.12 : 0 ), yaw + R( - 0.11, 0.11 ) + ( rand() < 0.5 ? Math.PI : 0 ), R( - 0.035, 0.035 ) + ( top ? R( - 0.14, 0.14 ) : 0 ) ], s: [ top ? R( 0.55, 1.0 ) : R( 0.9, 1.14 ), R( 0.9, 1.05 ), R( 0.85, 1.14 ) ], tint: [ 1, 1, 1 ].map( () => R( 0.85, 1.12 ) ), layer: MASONRY, ground: baseHeight( x0 + cos * u, z0 - sin * u ) } );

		}

		for ( let i = 0; i < 4; i ++ ) {

			const u = R( - len / 2, len / 2 ) * 1.12, x = x0 + cos * u + R( - 0.4, 0.4 ), z = z0 - sin * u + R( 0.7, 1.9 );
			put( 'block' + Math.floor( R( 0, 4 ) ), x, R( 0.02, 0.14 ), z, { rot: [ R( - 0.3, 0.3 ), R( 0, 6 ), R( - 0.3, 0.3 ) ], s: R( 0.55, 0.85 ), layer: MASONRY } );

		}

	};

	wall( - 7.2, - 11.2, 0.14, 6, 5, - 1 );
	wall( 6.8, - 13.4, - 0.2, 6, 4, 1 );
	wall( - 14.5, - 7.2, 0.7, 4, 3, 1 );
	wall( 15.6, - 6.8, - 0.75, 5, 4, - 1 );
	wall( 13, - 22, - 0.15, 7, 4, 1 );
	wall( - 17, - 23, 0.3, 6, 5, - 1 );

	// standing and toppled pillars
	put( 'plinth', - 3.4, 0.08, - 14.6, { rot: [ 0, 0.3, 0 ], layer: MASONRY } );
	put( 'drum', - 3.4, 0.3, - 14.6, { rot: [ 0, 1.0, 0.02 ], s: 0.95, layer: MASONRY } );
	put( 'plinth', 4.4, 0.05, - 16.8, { rot: [ 0, - 0.2, 0 ], layer: MASONRY } );
	put( 'pillar', 4.4, 0.25, - 16.8, { rot: [ 0, 2, - 0.03 ], layer: MASONRY } );
	put( 'pillar', 9.6, - 0.2, - 18.5, { rot: [ 0, 0.5, 0.06 ], s: 1.15, layer: MASONRY } );
	put( 'pillar', - 12.4, - 0.3, - 17.5, { rot: [ 0.05, 4, - 0.09 ], s: 1.1, layer: MASONRY } );
	// a column lying in pieces
	[ [ 3.1, - 8.1, 0.12 ], [ 4.5, - 8.45, 0.3 ], [ 6.15, - 8.7, 0.02 ] ].forEach( ( [ x, z, yaw ], i ) => put( 'drum', x + 0.6, 0.42 - i * 0.02, z, { rot: [ i * 1.3, yaw, Math.PI / 2 + R( - 0.04, 0.04 ) ], s: 0.92, layer: MASONRY } ) );
	put( 'plinth', 8.2, 0.02, - 7.7, { rot: [ 0.1, 0.6, - 0.14 ], s: 0.8, layer: MASONRY } );

	// lanterns
	const lanterns = [ [ - 5.3, - 6.9, 0.3, 1 ], [ 5.4, - 6.3, - 0.25, 0.92 ], [ - 9.2, - 17.6, 0.1, 1.15 ], [ 1.3, - 18.2, - 0.1, 1.15 ], [ 16.5, - 11.5, - 0.5, 1 ] ];
	for ( const [ x, z, yaw, s ] of lanterns ) put( 'lantern', x, - 0.06, z, { rot: [ R( - 0.03, 0.03 ), yaw, R( - 0.04, 0.04 ) ], s, layer: MASONRY, ground: baseHeight( x, z ) + ( z < - 17 ? 0.15 : 0 ) } );

	// ---- big boulders, each with its own apron of stones ----------------------------------------------
	const cluster = ( x, z, s, { n = 7, layer = STRATA } = {} ) => {

		put( 'rock' + Math.floor( R( 0, 4 ) ), x, s * 0.28, z, { rot: [ R( - 0.15, 0.15 ), R( 0, 6.28 ), R( - 0.15, 0.15 ) ], s: [ s * R( 0.95, 1.2 ), s * R( 0.7, 1.0 ), s * R( 0.85, 1.1 ) ], layer } );
		for ( let i = 0; i < n; i ++ ) {

			const a = R( 0, 6.28 ), d = s * R( 0.95, 1.7 ), px = x + Math.cos( a ) * d, pz = z + Math.sin( a ) * d, ps = s * R( 0.08, 0.27 );
			if ( Math.abs( px ) < 13.2 && pz > - 4.3 && pz < 5.3 ) continue;
			put( ( ps > 0.25 ? 'stone' : 'pebble' ) + Math.floor( R( 0, 3 ) ), px, ps * 0.25, pz, { rot: [ R( 0, 6 ), R( 0, 6 ), R( 0, 6 ) ], s: [ ps, ps * R( 0.6, 1 ), ps ], layer } );

		}

	};

	cluster( - 12.6, - 7.6, 1.7 );
	cluster( 11.4, - 6.6, 1.35 );
	cluster( - 2.9 - 9.5, - 12.5, 2.3 );
	cluster( 13.8, - 11, 2.2 );
	cluster( - 17, - 2.5, 2.1 );
	cluster( 17.5, - 1.5, 1.9 );
	cluster( - 15.8, 3.5, 1.2 );
	cluster( 15.5, 4.4, 1.3 );
	cluster( - 24, - 14, 3.6 );
	cluster( 23, - 16, 3.2 );
	cluster( - 26, - 1, 3.0 );
	cluster( 27, - 4, 3.4 );
	cluster( 9, - 27, 2.4 );
	cluster( - 15.5, - 31, 3.0 );
	cluster( 18, - 33, 3.8 );
	cluster( - 29, - 36, 4.6 );
	cluster( 3.5, - 44, 2.0, { n: 4 } );
	cluster( - 6, - 52, 3.0, { n: 4 } );

	// middle distance: scattered rocks and weathered spires, sparse down the centre
	for ( let i = 0; i < 90; i ++ ) {

		const x = R( - 75, 75 ), z = R( - 85, - 26 );
		if ( Math.abs( x - 2 ) < 9 && z > - 60 ) continue;
		if ( Math.hypot( x - gate.x, z - gate.z ) < 9 ) continue;
		const s = R( 0.5, 2.0 ) * ( 1 + Math.max( 0, - z - 45 ) * 0.02 );
		if ( rand() < 0.14 && Math.abs( x ) > 17 ) put( 'spire' + ( i & 1 ), x, s * 0.9, z, { rot: [ 0, R( 0, 6 ), R( - 0.1, 0.1 ) ], s } );
		else put( ( z < - 45 ? 'stone' + ( i % 3 ) : 'rock' + ( i % 4 ) ), x, s * 0.2, z, { rot: [ R( - 0.2, 0.2 ), R( 0, 6 ), R( - 0.2, 0.2 ) ], s: [ s, s * R( 0.55, 0.9 ), s ] } );

	}

	// low ledges of bare rock break up the open ash flats behind the gate
	for ( let i = 0; i < 70; i ++ ) {

		const x = R( - 55, 55 ), z = R( - 70, - 23 ), s = R( 1.2, 4.2 ) * ( Math.abs( x - 2 ) < 10 ? 0.55 : 1 );
		put( 'stone' + ( i % 3 ), x, s * 0.05, z, { rot: [ R( - 0.1, 0.1 ), R( 0, 6 ), R( - 0.1, 0.1 ) ], s: [ s * R( 1, 1.8 ), s * R( 0.24, 0.52 ), s ] } );

	}

	// flanks beyond the fighters' range, for the wide shots
	for ( let i = 0; i < 46; i ++ ) {

		const side = i % 2 ? 1 : - 1, x = side * R( 21, 48 ), z = R( - 25, 20 ), s = R( 0.6, 2.4 );
		put( 'stone' + ( i % 3 ), x, s * 0.22, z, { rot: [ R( - 0.2, 0.2 ), R( 0, 6 ), R( - 0.2, 0.2 ) ], s: [ s, s * R( 0.6, 1 ), s ] } );

	}

	// ---- rubble: thicker behind the lane, a few pieces framing the foreground ---------------------------
	const rubble = ( n, x0, x1, z0, z1, s0, s1 ) => {

		for ( let i = 0; i < n; i ++ ) {

			const x = R( x0, x1 ), z = R( z0, z1 ), s = s0 + ( s1 - s0 ) * rand() ** 3;
			if ( Math.abs( x ) < 13.2 && z > - 4.3 && z < 5.3 ) continue;
			put( ( s > 0.2 ? 'stone' : 'pebble' ) + ( i % 3 ), x, s * 0.2, z, { rot: [ R( 0, 6 ), R( 0, 6 ), R( 0, 6 ) ], s: [ s * R( 0.8, 1.3 ), s * R( 0.5, 0.9 ), s ], layer: i % 4 ? STRATA : MASONRY } );

		}

	};

	rubble( 110, - 18, 18, - 16, - 5.2, 0.05, 0.42 );
	for ( let k = 0; k < 16; k ++ ) { const x = R( - 14, 14 ), z = R( - 9, - 5 ); rubble( 11, x - 0.7, x + 0.7, z - 0.5, z + 0.5, 0.025, 0.26 ); }
	rubble( 45, - 14, 14, - 6.0, - 4.35, 0.02, 0.08 );
	rubble( 34, - 13, - 4.8, 5.4, 8.5, 0.03, 0.26 );
	rubble( 34, 4.8, 13, 5.4, 8.5, 0.03, 0.26 );
	rubble( 60, - 24, - 13.4, - 5, 6, 0.06, 0.5 );
	rubble( 60, 13.4, 24, - 5, 6, 0.06, 0.5 );
	rubble( 120, - 30, 30, - 34, - 16, 0.12, 0.7 );

	return { meshes, lanterns };

}
