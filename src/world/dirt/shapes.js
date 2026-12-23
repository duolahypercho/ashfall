// Procedural low-poly meshes for grit, clods and rocks, plus the rock support points used by the rigid body solver.

const rand = ( seed ) => () => { seed = ( seed * 16807 ) % 2147483647; return seed / 2147483647; };
const norm = ( v ) => { const l = Math.hypot( ...v ) || 1; return v.map( ( x ) => x / l ); };

const OCTA = {
	v: [ [ 1, 0, 0 ], [ - 1, 0, 0 ], [ 0, 1, 0 ], [ 0, - 1, 0 ], [ 0, 0, 1 ], [ 0, 0, - 1 ] ],
	f: [ [ 0, 2, 4 ], [ 2, 1, 4 ], [ 1, 3, 4 ], [ 3, 0, 4 ], [ 2, 0, 5 ], [ 1, 2, 5 ], [ 3, 1, 5 ], [ 0, 3, 5 ] ]
};

function icosa() {

	const t = ( 1 + Math.sqrt( 5 ) ) / 2;
	return {
		v: [ [ - 1, t, 0 ], [ 1, t, 0 ], [ - 1, - t, 0 ], [ 1, - t, 0 ], [ 0, - 1, t ], [ 0, 1, t ], [ 0, - 1, - t ], [ 0, 1, - t ], [ t, 0, - 1 ], [ t, 0, 1 ], [ - t, 0, - 1 ], [ - t, 0, 1 ] ].map( norm ),
		f: [ [ 0, 11, 5 ], [ 0, 5, 1 ], [ 0, 1, 7 ], [ 0, 7, 10 ], [ 0, 10, 11 ], [ 1, 5, 9 ], [ 5, 11, 4 ], [ 11, 10, 2 ], [ 10, 7, 6 ], [ 7, 1, 8 ], [ 3, 9, 4 ], [ 3, 4, 2 ], [ 3, 2, 6 ], [ 3, 6, 8 ], [ 3, 8, 9 ], [ 4, 9, 5 ], [ 2, 4, 11 ], [ 6, 2, 10 ], [ 8, 6, 7 ], [ 9, 8, 1 ] ]
	};

}

function subdivide( { v, f } ) {

	const verts = v.slice(), faces = [], mids = new Map();
	const mid = ( a, b ) => {

		const k = a < b ? a * 100000 + b : b * 100000 + a;
		if ( ! mids.has( k ) ) { mids.set( k, verts.length ); verts.push( norm( verts[ a ].map( ( x, i ) => x + verts[ b ][ i ] ) ) ); }
		return mids.get( k );

	};

	for ( const [ a, b, c ] of f ) {

		const ab = mid( a, b ), bc = mid( b, c ), ca = mid( c, a );
		faces.push( [ a, ab, ca ], [ ab, b, bc ], [ ca, bc, c ], [ ab, bc, ca ] );

	}

	return { v: verts, f: faces };

}

/** Jittered, squashed lump. */
function lump( base, seed, jitter, scale ) {

	const r = rand( seed );
	return { f: base.f, v: base.v.map( ( p ) => { const k = 1 - jitter + r() * jitter * 2; return p.map( ( x, i ) => x * k * scale[ i ] ); } ) };

}

/** Rock: a sphere cut by random planes. The flat facets are what let it come to rest on a side. */
function rock( seed, scale, cuts ) {

	const r = rand( seed ), base = subdivide( subdivide( icosa() ) );
	const planes = [];
	for ( let i = 0; i < cuts; i ++ ) {

		const n = norm( [ r() - 0.5, r() - 0.5, r() - 0.5 ] );
		planes.push( { n, d: 0.58 + r() * 0.24 } );

	}

	planes.push( { n: [ 0, - 1, 0 ], d: 0.6 } );
	const v = base.v.map( ( p ) => {

		let q = p.map( ( x ) => x * ( 1 + ( r() - 0.5 ) * 0.11 ) );
		q = q.map( ( x, i ) => x * ( 1 + 0.16 * Math.sin( p[ ( i + 1 ) % 3 ] * 3.1 + seed ) ) );
		for ( const { n, d } of planes ) {

			const over = q[ 0 ] * n[ 0 ] + q[ 1 ] * n[ 1 ] + q[ 2 ] * n[ 2 ] - d;
			if ( over > 0 ) q = q.map( ( x, i ) => x - n[ i ] * over * 0.96 );

		}

		return q.map( ( x, i ) => x * scale[ i ] * 1.18 );

	} );
	return { v, f: base.f };

}

/** Concatenates variants into one vertex array (w = variant) and one global index array. */
function pack( variants ) {

	const verts = [], indices = [], draws = [];
	variants.forEach( ( m, variant ) => {

		const base = verts.length / 4, first = indices.length;
		for ( const p of m.v ) verts.push( p[ 0 ], p[ 1 ], p[ 2 ], variant );
		for ( const f of m.f ) indices.push( f[ 0 ] + base, f[ 1 ] + base, f[ 2 ] + base );
		draws.push( { first, count: m.f.length * 3 } );

	} );
	return { verts: new Float32Array( verts ), indices: new Uint32Array( indices ), draws };

}

export function buildShapes() {

	const grit = pack( [
		lump( OCTA, 11, 0.4, [ 1.25, 0.6, 1.0 ] ),
		lump( OCTA, 23, 0.45, [ 1.0, 0.95, 0.9 ] ),
		lump( OCTA, 37, 0.4, [ 1.55, 0.55, 0.7 ] )
	] );
	const clod = pack( [
		lump( icosa(), 5, 0.3, [ 1.15, 0.82, 1.0 ] ),
		lump( subdivide( OCTA ), 9, 0.27, [ 1.05, 0.9, 1.05 ] ),
		lump( icosa(), 13, 0.36, [ 1.3, 0.7, 0.95 ] )
	] );
	const rocks = [
		rock( 101, [ 1.15, 0.72, 1.0 ], 9 ),
		rock( 211, [ 1.0, 0.95, 0.9 ], 12 ),
		rock( 307, [ 1.35, 0.68, 0.85 ], 8 ),
		rock( 401, [ 0.92, 0.8, 1.15 ], 10 )
	];
	// Variant uniform: vec4 inertia + 20 support points.
	const support = new Float32Array( 4 * 21 * 4 );
	rocks.forEach( ( m, k ) => {

		const ext = [ 0, 1, 2 ].map( ( i ) => Math.max( ...m.v.map( ( p ) => Math.abs( p[ i ] ) ) ) );
		const o = k * 84;
		support.set( [ ( ext[ 1 ] ** 2 + ext[ 2 ] ** 2 ) / 5, ( ext[ 0 ] ** 2 + ext[ 2 ] ** 2 ) / 5, ( ext[ 0 ] ** 2 + ext[ 1 ] ** 2 ) / 5, 0 ], o );
		for ( let i = 0; i < 20; i ++ ) {

			const y = 1 - 2 * ( i + 0.5 ) / 20, s = Math.sqrt( 1 - y * y ), a = i * 2.39996;
			const d = [ Math.cos( a ) * s, y, Math.sin( a ) * s ];
			let best = m.v[ 0 ], bd = - Infinity;
			for ( const p of m.v ) { const q = p[ 0 ] * d[ 0 ] + p[ 1 ] * d[ 1 ] + p[ 2 ] * d[ 2 ]; if ( q > bd ) { bd = q; best = p; } }
			support.set( [ best[ 0 ], best[ 1 ], best[ 2 ], 0 ], o + 4 + i * 4 );

		}

	} );
	// Shadow casters need one small mesh per rock variant and one for clods, all indexed from zero.
	const caster = ( m ) => ( { positions: new Float32Array( m.v.flatMap( ( p ) => [ p[ 0 ], p[ 1 ], p[ 2 ], 1 ] ) ), indices: new Uint32Array( m.f.flat() ), radius: Math.max( ...m.v.map( ( p ) => Math.hypot( ...p ) ) ) } );
	return { grit, clod, rock: pack( rocks ), support, rockCasters: rocks.map( caster ), clodCaster: caster( lump( icosa(), 5, 0.25, [ 1.1, 0.85, 1.0 ] ) ) };

}
