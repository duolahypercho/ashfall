// Quadric edge collapse. The baker re-evaluates normals, weights and trims at the surviving vertices, so only positions matter here.

/**
 * decimate({ pos, idx }, { error, maxEdge }) -> { pos, idx }
 * error: how far the simplified surface may leave the original planes (metres). maxEdge: number or (x, y, z) => metres.
 */
export function decimate( { pos, idx }, { error, maxEdge } ) {

	const nv = pos.length / 3, P = Float64Array.from( pos ), T = Int32Array.from( idx ), nt = T.length / 3;
	const Q = new Float64Array( nv * 10 ), dead = new Uint8Array( nt ), gone = new Uint8Array( nv ), stamp = new Int32Array( nv ), locked = new Uint8Array( nv );
	const inc = Array.from( { length: nv }, () => [] ), limit = typeof maxEdge === 'function' ? maxEdge : () => maxEdge;
	const N = [ 0, 0, 0 ];
	const normal = ( ax, ay, az, bx, by, bz, cx, cy, cz ) => { const ux = bx - ax, uy = by - ay, uz = bz - az, vx = cx - ax, vy = cy - ay, vz = cz - az; N[ 0 ] = uy * vz - uz * vy; N[ 1 ] = uz * vx - ux * vz; N[ 2 ] = ux * vy - uy * vx; const l = Math.hypot( N[ 0 ], N[ 1 ], N[ 2 ] ); if ( l > 0 ) { N[ 0 ] /= l; N[ 1 ] /= l; N[ 2 ] /= l; } return l; };

	const edgeCount = new Map(), key = ( a, b ) => ( a < b ? a * nv + b : b * nv + a );
	for ( let t = 0; t < nt; t ++ ) {

		const a = T[ t * 3 ], b = T[ t * 3 + 1 ], c = T[ t * 3 + 2 ];
		inc[ a ].push( t ); inc[ b ].push( t ); inc[ c ].push( t );
		for ( const k of [ key( a, b ), key( b, c ), key( c, a ) ] ) edgeCount.set( k, ( edgeCount.get( k ) ?? 0 ) + 1 );
		if ( normal( P[ a * 3 ], P[ a * 3 + 1 ], P[ a * 3 + 2 ], P[ b * 3 ], P[ b * 3 + 1 ], P[ b * 3 + 2 ], P[ c * 3 ], P[ c * 3 + 1 ], P[ c * 3 + 2 ] ) === 0 ) continue;
		const [ x, y, z ] = N, d = - ( x * P[ a * 3 ] + y * P[ a * 3 + 1 ] + z * P[ a * 3 + 2 ] ), q = [ x * x, x * y, x * z, x * d, y * y, y * z, y * d, z * z, z * d, d * d ];
		for ( const v of [ a, b, c ] ) for ( let i = 0; i < 10; i ++ ) Q[ v * 10 + i ] += q[ i ] / 3;

	}

	for ( const [ k, c ] of edgeCount ) if ( c !== 2 ) { locked[ Math.floor( k / nv ) ] = 1; locked[ k % nv ] = 1; } // open borders stay

	const q = new Float64Array( 10 ), best = [ 0, 0, 0 ];
	const cost = ( x, y, z ) => q[ 0 ] * x * x + 2 * q[ 1 ] * x * y + 2 * q[ 2 ] * x * z + 2 * q[ 3 ] * x + q[ 4 ] * y * y + 2 * q[ 5 ] * y * z + 2 * q[ 6 ] * y + q[ 7 ] * z * z + 2 * q[ 8 ] * z + q[ 9 ];
	const E2 = error * error, REG = 2e-5;
	const evaluate = ( a, b ) => { // best position for the merged vertex, returns its cost or Infinity

		if ( locked[ a ] || locked[ b ] ) return Infinity;
		const A = a * 3, C = b * 3, dx = P[ A ] - P[ C ], dy = P[ A + 1 ] - P[ C + 1 ], dz = P[ A + 2 ] - P[ C + 2 ], l2 = dx * dx + dy * dy + dz * dz;
		const mx = ( P[ A ] + P[ C ] ) / 2, my = ( P[ A + 1 ] + P[ C + 1 ] ) / 2, mz = ( P[ A + 2 ] + P[ C + 2 ] ) / 2, L = limit( mx, my, mz );
		if ( l2 > L * L ) return Infinity;
		for ( let i = 0; i < 10; i ++ ) q[ i ] = Q[ a * 10 + i ] + Q[ b * 10 + i ];
		let e = Math.max( 0, cost( mx, my, mz ) ); best[ 0 ] = mx; best[ 1 ] = my; best[ 2 ] = mz;
		for ( const V of [ A, C ] ) { const c = Math.max( 0, cost( P[ V ], P[ V + 1 ], P[ V + 2 ] ) ); if ( c < e ) { e = c; best[ 0 ] = P[ V ]; best[ 1 ] = P[ V + 1 ]; best[ 2 ] = P[ V + 2 ]; } }
		const [ a0, a1, a2, a3, b1, b2, b3, c2, c3 ] = q, det = a0 * ( b1 * c2 - b2 * b2 ) - a1 * ( a1 * c2 - b2 * a2 ) + a2 * ( a1 * b2 - b1 * a2 );
		if ( Math.abs( det ) > 1e-4 ) {

			const x = - ( a3 * ( b1 * c2 - b2 * b2 ) - a1 * ( b3 * c2 - b2 * c3 ) + a2 * ( b3 * b2 - b1 * c3 ) ) / det, y = - ( a0 * ( b3 * c2 - c3 * b2 ) - a3 * ( a1 * c2 - b2 * a2 ) + a2 * ( a1 * c3 - b3 * a2 ) ) / det, z = - ( a0 * ( b1 * c3 - b2 * b3 ) - a1 * ( a1 * c3 - b3 * a2 ) + a3 * ( a1 * b2 - b1 * a2 ) ) / det;
			if ( ( x - mx ) ** 2 + ( y - my ) ** 2 + ( z - mz ) ** 2 < l2 ) { const c = Math.max( 0, cost( x, y, z ) ); if ( c < e ) { e = c; best[ 0 ] = x; best[ 1 ] = y; best[ 2 ] = z; } }

		}

		return e > E2 ? Infinity : e + l2 * REG;

	};

	// binary heap of [cost, a, b, stamp a, stamp b]
	const heap = [];
	const push = ( n ) => { let i = heap.length; heap.push( n ); while ( i > 0 ) { const p = ( i - 1 ) >> 1; if ( heap[ p ][ 0 ] <= n[ 0 ] ) break; heap[ i ] = heap[ p ]; i = p; } heap[ i ] = n; };
	const pop = () => { const top = heap[ 0 ], n = heap.pop(); if ( heap.length ) { let i = 0; for ( ;; ) { let c = i * 2 + 1; if ( c >= heap.length ) break; if ( c + 1 < heap.length && heap[ c + 1 ][ 0 ] < heap[ c ][ 0 ] ) c ++; if ( heap[ c ][ 0 ] >= n[ 0 ] ) break; heap[ i ] = heap[ c ]; i = c; } heap[ i ] = n; } return top; };
	const offer = ( a, b ) => { const c = evaluate( a, b ); if ( c < Infinity ) push( [ c, a, b, stamp[ a ], stamp[ b ] ] ); };
	for ( const k of edgeCount.keys() ) offer( Math.floor( k / nv ), k % nv );
	edgeCount.clear();

	const ring = ( v, out ) => { out.clear(); for ( const t of inc[ v ] ) if ( ! dead[ t ] ) for ( let i = 0; i < 3; i ++ ) if ( T[ t * 3 + i ] !== v ) out.add( T[ t * 3 + i ] ); return out; };
	const ra = new Set(), rb = new Set();
	while ( heap.length ) {

		const [ , a, b, sa, sb ] = pop();
		if ( gone[ a ] || gone[ b ] || stamp[ a ] !== sa || stamp[ b ] !== sb ) continue;
		if ( evaluate( a, b ) === Infinity ) continue;
		const [ x, y, z ] = best;
		ring( a, ra ); ring( b, rb );
		let shared = 0; for ( const v of ra ) if ( rb.has( v ) ) shared ++;
		if ( shared !== 2 ) continue; // would pinch the surface
		let ok = true;
		for ( const [ v, w ] of [ [ a, b ], [ b, a ] ] ) {

			for ( const t of inc[ v ] ) {

				if ( dead[ t ] ) continue;
				const i = T[ t * 3 ], j = T[ t * 3 + 1 ], k = T[ t * 3 + 2 ]; if ( i === w || j === w || k === w ) continue;
				normal( P[ i * 3 ], P[ i * 3 + 1 ], P[ i * 3 + 2 ], P[ j * 3 ], P[ j * 3 + 1 ], P[ j * 3 + 2 ], P[ k * 3 ], P[ k * 3 + 1 ], P[ k * 3 + 2 ] );
				const nx = N[ 0 ], ny = N[ 1 ], nz = N[ 2 ], g = ( q2, c ) => ( q2 === v ? best[ c ] : P[ q2 * 3 + c ] );
				const area = normal( g( i, 0 ), g( i, 1 ), g( i, 2 ), g( j, 0 ), g( j, 1 ), g( j, 2 ), g( k, 0 ), g( k, 1 ), g( k, 2 ) );
				if ( nx * N[ 0 ] + ny * N[ 1 ] + nz * N[ 2 ] < 0.35 || area < 1e-10 ) { ok = false; break; }

			}

			if ( ! ok ) break;

		}

		if ( ! ok ) continue;
		P[ a * 3 ] = x; P[ a * 3 + 1 ] = y; P[ a * 3 + 2 ] = z;
		for ( let i = 0; i < 10; i ++ ) Q[ a * 10 + i ] += Q[ b * 10 + i ];
		for ( const t of inc[ b ] ) {

			if ( dead[ t ] ) continue;
			let has = false; for ( let i = 0; i < 3; i ++ ) if ( T[ t * 3 + i ] === a ) has = true;
			if ( has ) { dead[ t ] = 1; continue; }
			for ( let i = 0; i < 3; i ++ ) if ( T[ t * 3 + i ] === b ) T[ t * 3 + i ] = a;
			inc[ a ].push( t );

		}

		inc[ a ] = inc[ a ].filter( ( t ) => ! dead[ t ] ); inc[ b ] = []; gone[ b ] = 1; stamp[ a ] ++;
		for ( const v of ring( a, ra ) ) offer( a, v );

	}

	// compact, numbering vertices in the order the triangles use them
	const map = new Int32Array( nv ).fill( - 1 ), outP = [], outI = [];
	for ( let t = 0; t < nt; t ++ ) { if ( dead[ t ] ) continue; for ( let i = 0; i < 3; i ++ ) { const v = T[ t * 3 + i ]; if ( map[ v ] < 0 ) { map[ v ] = outP.length / 3; outP.push( P[ v * 3 ], P[ v * 3 + 1 ], P[ v * 3 + 2 ] ); } outI.push( map[ v ] ); } }
	return { pos: outP, idx: outI };

}
