// Sparse surface nets: SDF -> smooth triangle mesh whose vertices lie exactly on the surface and whose normals are the SDF gradient.
import { clamp, cross, sub, norm, dot, add, mul, len } from './sdf.mjs';

const B = 8; // cells per block

/** polygonise(sdf, { voxel, min, max }) -> { pos: number[], idx: number[] }. Run finish() on the result (after decimate(), if wanted). */
export function polygonise( sdf, { voxel, min, max } ) {

	const n = [ 0, 1, 2 ].map( ( i ) => Math.ceil( ( max[ i ] - min[ i ] ) / ( voxel * B ) ) );
	const bs = voxel * B, reach = bs * 0.87 * 1.35 + voxel * 2; // half diagonal, with margin because blends and folds are not exact distances
	const S = B + 1, vals = new Float32Array( S * S * S );
	const NX = n[ 0 ] * B + 2, NY = n[ 1 ] * B + 2;
	const id = ( i, j, k ) => i + NX * ( j + NY * k );
	const cells = new Map(), pos = [], quads = [];
	const at = ( i, j, k ) => vals[ i + S * ( j + S * k ) ];

	for ( let bk = 0; bk < n[ 2 ]; bk ++ ) for ( let bj = 0; bj < n[ 1 ]; bj ++ ) for ( let bi = 0; bi < n[ 0 ]; bi ++ ) {

		const ox = min[ 0 ] + bi * bs, oy = min[ 1 ] + bj * bs, oz = min[ 2 ] + bk * bs;
		if ( Math.abs( sdf( ox + bs / 2, oy + bs / 2, oz + bs / 2 ) ) > reach ) continue;
		for ( let k = 0, q = 0; k < S; k ++ ) for ( let j = 0; j < S; j ++ ) for ( let i = 0; i < S; i ++ ) vals[ q ++ ] = sdf( ox + i * voxel, oy + j * voxel, oz + k * voxel );
		for ( let k = 0; k < B; k ++ ) for ( let j = 0; j < B; j ++ ) for ( let i = 0; i < B; i ++ ) {

			let mask = 0, sx = 0, sy = 0, sz = 0, c = 0;
			const v = [ at( i, j, k ), at( i + 1, j, k ), at( i, j + 1, k ), at( i + 1, j + 1, k ), at( i, j, k + 1 ), at( i + 1, j, k + 1 ), at( i, j + 1, k + 1 ), at( i + 1, j + 1, k + 1 ) ];
			for ( let e = 0; e < 8; e ++ ) if ( v[ e ] < 0 ) mask |= 1 << e;
			if ( mask === 0 || mask === 255 ) continue;
			const edge = ( a, b, x, y, z, dx, dy, dz ) => { if ( ( v[ a ] < 0 ) === ( v[ b ] < 0 ) ) return; const t = v[ a ] / ( v[ a ] - v[ b ] ); sx += x + dx * t; sy += y + dy * t; sz += z + dz * t; c ++; };
			edge( 0, 1, 0, 0, 0, 1, 0, 0 ); edge( 2, 3, 0, 1, 0, 1, 0, 0 ); edge( 4, 5, 0, 0, 1, 1, 0, 0 ); edge( 6, 7, 0, 1, 1, 1, 0, 0 );
			edge( 0, 2, 0, 0, 0, 0, 1, 0 ); edge( 1, 3, 1, 0, 0, 0, 1, 0 ); edge( 4, 6, 0, 0, 1, 0, 1, 0 ); edge( 5, 7, 1, 0, 1, 0, 1, 0 );
			edge( 0, 4, 0, 0, 0, 0, 0, 1 ); edge( 1, 5, 1, 0, 0, 0, 0, 1 ); edge( 2, 6, 0, 1, 0, 0, 0, 1 ); edge( 3, 7, 1, 1, 0, 0, 0, 1 );
			const gi = bi * B + i, gj = bj * B + j, gk = bk * B + k;
			cells.set( id( gi, gj, gk ), pos.length / 3 );
			pos.push( ox + ( i + sx / c ) * voxel, oy + ( j + sy / c ) * voxel, oz + ( k + sz / c ) * voxel );
			// one quad per crossing grid edge that starts at this cell's corner
			if ( ( v[ 0 ] < 0 ) !== ( v[ 1 ] < 0 ) && gj > 0 && gk > 0 ) quads.push( [ v[ 0 ] < 0, id( gi, gj, gk ), id( gi, gj - 1, gk ), id( gi, gj - 1, gk - 1 ), id( gi, gj, gk - 1 ) ] );
			if ( ( v[ 0 ] < 0 ) !== ( v[ 2 ] < 0 ) && gi > 0 && gk > 0 ) quads.push( [ v[ 0 ] < 0, id( gi, gj, gk ), id( gi, gj, gk - 1 ), id( gi - 1, gj, gk - 1 ), id( gi - 1, gj, gk ) ] );
			if ( ( v[ 0 ] < 0 ) !== ( v[ 4 ] < 0 ) && gi > 0 && gj > 0 ) quads.push( [ v[ 0 ] < 0, id( gi, gj, gk ), id( gi - 1, gj, gk ), id( gi - 1, gj - 1, gk ), id( gi, gj - 1, gk ) ] );

		}

	}

	const idx = [], P = ( i ) => [ pos[ i * 3 ], pos[ i * 3 + 1 ], pos[ i * 3 + 2 ] ];
	for ( const [ inside, a, b, c, d ] of quads ) {

		let q = [ cells.get( a ), cells.get( b ), cells.get( c ), cells.get( d ) ];
		if ( q.some( ( v ) => v === undefined ) ) continue;
		if ( ! inside ) q = [ q[ 0 ], q[ 3 ], q[ 2 ], q[ 1 ] ];
		const [ p0, p1, p2, p3 ] = q.map( P );
		if ( len( sub( p0, p2 ) ) <= len( sub( p1, p3 ) ) ) idx.push( q[ 0 ], q[ 1 ], q[ 2 ], q[ 0 ], q[ 2 ], q[ 3 ] ); else idx.push( q[ 0 ], q[ 1 ], q[ 3 ], q[ 1 ], q[ 2 ], q[ 3 ] );

	}

	return { pos, idx };

}

/** Pulls every vertex onto the surface along the gradient (never further than most of a cell) and gives it an analytic normal. */
export function finish( { pos, idx }, sdf, { voxel, normalEps = voxel * 0.6, normalSdf = null } ) {

	const nv = pos.length / 3, nrm = new Array( nv * 3 ), g = [ 0, 0, 0 ];
	const grad = ( f, x, y, z, e ) => { g[ 0 ] = f( x + e, y, z ) - f( x - e, y, z ); g[ 1 ] = f( x, y + e, z ) - f( x, y - e, z ); g[ 2 ] = f( x, y, z + e ) - f( x, y, z - e ); return 1 / ( 2 * e ); };
	for ( let i = 0; i < nv; i ++ ) {

		let x = pos[ i * 3 ], y = pos[ i * 3 + 1 ], z = pos[ i * 3 + 2 ]; const x0 = x, y0 = y, z0 = z;
		for ( let it = 0; it < 3; it ++ ) {

			const s = grad( sdf, x, y, z, voxel * 0.25 ), d = sdf( x, y, z ), gx = g[ 0 ] * s, gy = g[ 1 ] * s, gz = g[ 2 ] * s, l2 = gx * gx + gy * gy + gz * gz;
			if ( l2 < 1e-6 ) break;
			const t = clamp( d / l2, - voxel * 0.5, voxel * 0.5 );
			x -= gx * t; y -= gy * t; z -= gz * t;

		}

		const m = voxel * 0.75;
		x = clamp( x, x0 - m, x0 + m ); y = clamp( y, y0 - m, y0 + m ); z = clamp( z, z0 - m, z0 + m );
		pos[ i * 3 ] = x; pos[ i * 3 + 1 ] = y; pos[ i * 3 + 2 ] = z;
		grad( normalSdf ?? sdf, x, y, z, normalEps );
		const l = Math.sqrt( g[ 0 ] * g[ 0 ] + g[ 1 ] * g[ 1 ] + g[ 2 ] * g[ 2 ] ) || 1;
		nrm[ i * 3 ] = g[ 0 ] / l; nrm[ i * 3 + 1 ] = g[ 1 ] / l; nrm[ i * 3 + 2 ] = g[ 2 ] / l;

	}

	return { pos, nrm, idx };

}

/** Classic five-tap SDF ambient occlusion against the whole dressed body. */
export function occlusion( scene, x, y, z, nx, ny, nz, reach = 0.11 ) {

	let o = 0, w = 1;
	for ( let i = 1; i <= 5; i ++ ) { const h = reach * i / 5; o += ( h - scene( x + nx * h, y + ny * h, z + nz * h ) ) * w; w *= 0.72; }
	return clamp( 1 - o * 2.6 / reach * 0.22, 0, 1 );

}

/** Catmull-Rom through points, returns n samples as { p, t(angent), u } with u 0..1. */
export function curve( pts, n ) {

	const P = ( i ) => pts[ clamp( i, 0, pts.length - 1 ) ], out = [];
	for ( let i = 0; i < n; i ++ ) {

		const u = i / ( n - 1 ), s = u * ( pts.length - 1 ), k = Math.min( pts.length - 2, Math.floor( s ) ), t = s - k;
		const [ a, b, c, d ] = [ P( k - 1 ), P( k ), P( k + 1 ), P( k + 2 ) ];
		const f = ( j ) => 0.5 * ( 2 * b[ j ] + ( c[ j ] - a[ j ] ) * t + ( 2 * a[ j ] - 5 * b[ j ] + 4 * c[ j ] - d[ j ] ) * t * t + ( 3 * b[ j ] - a[ j ] - 3 * c[ j ] + d[ j ] ) * t * t * t );
		out.push( { p: [ f( 0 ), f( 1 ), f( 2 ) ], u } );

	}

	for ( let i = 0; i < n; i ++ ) out[ i ].t = norm( sub( out[ Math.min( n - 1, i + 1 ) ].p, out[ Math.max( 0, i - 1 ) ].p ) );
	return out;

}

/** The same curve through n points at equal arc length, so chains built on it get links of one length. */
export function evenly( pts, n ) {

	const c = curve( pts, 600 ).map( ( q ) => q.p ), at = [ 0 ], out = [];
	for ( let i = 1; i < c.length; i ++ ) at.push( at[ i - 1 ] + Math.hypot( ...sub( c[ i ], c[ i - 1 ] ) ) );
	for ( let i = 0, k = 0; i < n; i ++ ) {

		const want = at[ at.length - 1 ] * i / ( n - 1 );
		while ( k < c.length - 2 && at[ k + 1 ] < want ) k ++;
		const f = clamp( ( want - at[ k ] ) / Math.max( 1e-9, at[ k + 1 ] - at[ k ] ), 0, 1 );
		out.push( c[ k ].map( ( v, j ) => v + ( c[ k + 1 ][ j ] - v ) * f ) );

	}

	return out;

}

/**
 * Swept shape along a curve: hair locks, ribbons, horns, ropes.
 *   sweep(points, { rings, sides, up:[x,y,z], width:(u)=>m, thick:(u)=>m, shape:(a)=>[w,t], twist:(u)=>rad, cap })
 * `up` seeds the thickness direction, which is parallel-transported along the curve. Returns { pos, nrm, idx, u, a }.
 */
export function sweep( points, { rings = 14, sides = 10, up = [ 0, 1, 0 ], width, thick = width, shape = ( a ) => [ Math.cos( a ), Math.sin( a ) ], twist = () => 0 } ) {

	const c = curve( points, rings ), pos = [], idx = [], U = [], Q = [];
	let T = norm( sub( up, mul( c[ 0 ].t, dot( up, c[ 0 ].t ) ) ) );
	for ( let i = 0; i < rings; i ++ ) {

		const { p, t, u } = c[ i ];
		T = norm( sub( T, mul( t, dot( T, t ) ) ) );
		const W = cross( t, T ), tw = twist( u ), ct = Math.cos( tw ), st = Math.sin( tw );
		const X = add( mul( W, ct ), mul( T, st ) ), Y = add( mul( T, ct ), mul( W, - st ) );
		const w = width( u ), h = thick( u );
		for ( let j = 0; j < sides; j ++ ) {

			const a = j / sides * Math.PI * 2, [ sx, sy ] = shape( a );
			const q = add( p, add( mul( X, sx * w ), mul( Y, sy * h ) ) );
			pos.push( ...q ); U.push( u ); Q.push( a );

		}

	}

	for ( let i = 0; i < rings - 1; i ++ ) for ( let j = 0; j < sides; j ++ ) {

		const a = i * sides + j, b = i * sides + ( j + 1 ) % sides, d = a + sides, e = b + sides;
		idx.push( a, b, e, a, e, d );

	}

	// end caps
	for ( const [ ring, flip ] of [ [ 0, true ], [ rings - 1, false ] ] ) {

		const k = pos.length / 3; pos.push( ...c[ ring ].p ); U.push( c[ ring ].u ); Q.push( 0 );
		for ( let j = 0; j < sides; j ++ ) { const a = ring * sides + j, b = ring * sides + ( j + 1 ) % sides; if ( flip ) idx.push( k, b, a ); else idx.push( k, a, b ); }

	}

	const m = { pos, nrm: vertexNormals( pos, idx ), idx, u: U, a: Q };
	return orient( m, c );

}

/** Makes sure a swept mesh faces outward whatever the handedness of its frame. */
function orient( m, c ) {

	let s = 0;
	for ( let i = 0; i < m.pos.length / 3; i ++ ) { const k = c[ Math.round( m.u[ i ] * ( c.length - 1 ) ) ].p; s += ( m.pos[ i * 3 ] - k[ 0 ] ) * m.nrm[ i * 3 ] + ( m.pos[ i * 3 + 1 ] - k[ 1 ] ) * m.nrm[ i * 3 + 1 ] + ( m.pos[ i * 3 + 2 ] - k[ 2 ] ) * m.nrm[ i * 3 + 2 ]; }
	if ( s < 0 ) { for ( let i = 0; i < m.idx.length; i += 3 ) { const t = m.idx[ i + 1 ]; m.idx[ i + 1 ] = m.idx[ i + 2 ]; m.idx[ i + 2 ] = t; } m.nrm = m.nrm.map( ( v ) => - v ); }
	return m;

}

export function vertexNormals( pos, idx ) {

	const n = new Array( pos.length ).fill( 0 );
	for ( let i = 0; i < idx.length; i += 3 ) {

		const [ a, b, c ] = [ idx[ i ] * 3, idx[ i + 1 ] * 3, idx[ i + 2 ] * 3 ];
		const ux = pos[ b ] - pos[ a ], uy = pos[ b + 1 ] - pos[ a + 1 ], uz = pos[ b + 2 ] - pos[ a + 2 ], vx = pos[ c ] - pos[ a ], vy = pos[ c + 1 ] - pos[ a + 1 ], vz = pos[ c + 2 ] - pos[ a + 2 ];
		const x = uy * vz - uz * vy, y = uz * vx - ux * vz, z = ux * vy - uy * vx;
		for ( const k of [ a, b, c ] ) { n[ k ] += x; n[ k + 1 ] += y; n[ k + 2 ] += z; }

	}

	for ( let i = 0; i < n.length; i += 3 ) { const l = Math.hypot( n[ i ], n[ i + 1 ], n[ i + 2 ] ) || 1; n[ i ] /= l; n[ i + 1 ] /= l; n[ i + 2 ] /= l; }
	return n;

}
