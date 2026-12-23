// Procedural meshes for rocks and ruins. A mesh is { p: [[x,y,z]], t: [i...], kind: [..] }; finish() turns it into GPU arrays
// with smooth normals and a per-vertex edge-wear value taken from convexity.
import * as THREE from 'three/webgpu';

export const KIND = { STONE: 0, ROPE: 1, PAPER: 2, FLAME: 3 };

export const rng = ( seed ) => { let a = seed >>> 0; return () => { a = ( a + 0x6D2B79F5 ) | 0; let t = Math.imul( a ^ ( a >>> 15 ), 1 | a ); t = ( t + Math.imul( t ^ ( t >>> 7 ), 61 | t ) ) ^ t; return ( ( t ^ ( t >>> 14 ) ) >>> 0 ) / 4294967296; }; };

const hash = ( x, y, z ) => { let h = Math.imul( x, 374761393 ) + Math.imul( y, 668265263 ) + Math.imul( z, 1442695041 ); h = Math.imul( h ^ ( h >>> 13 ), 1274126177 ); return ( ( h ^ ( h >>> 16 ) ) >>> 0 ) / 4294967296; };
export function noise( x, y, z ) { // value noise, -0.5..0.5
	const ix = Math.floor( x ), iy = Math.floor( y ), iz = Math.floor( z ), fx = x - ix, fy = y - iy, fz = z - iz;
	const u = fx * fx * ( 3 - 2 * fx ), v = fy * fy * ( 3 - 2 * fy ), w = fz * fz * ( 3 - 2 * fz );
	const l = ( a, b, t ) => a + ( b - a ) * t, h = ( i, j, k ) => hash( ix + i, iy + j, iz + k );
	return l( l( l( h( 0, 0, 0 ), h( 1, 0, 0 ), u ), l( h( 0, 1, 0 ), h( 1, 1, 0 ), u ), v ), l( l( h( 0, 0, 1 ), h( 1, 0, 1 ), u ), l( h( 0, 1, 1 ), h( 1, 1, 1 ), u ), v ), w ) - 0.5;
}
export const fbm = ( x, y, z, oct = 3 ) => { let s = 0, a = 1; for ( let i = 0; i < oct; i ++ ) { s += a * noise( x, y, z ); x = x * 2.03 + 17.1; y = y * 2.03 + 3.7; z = z * 2.03 + 9.2; a *= 0.5; } return s; };

const mesh = () => ( { p: [], t: [], kind: [] } );

export function merge( parts ) {

	const out = mesh();
	for ( const m of parts ) {

		const base = out.p.length;
		for ( const v of m.p ) out.p.push( v );
		for ( const k of m.kind ) out.kind.push( k );
		for ( const i of m.t ) out.t.push( i + base );

	}

	return out;

}

export function transform( m, { pos = [ 0, 0, 0 ], rot = [ 0, 0, 0 ], scale = [ 1, 1, 1 ] } ) {

	const mat = new THREE.Matrix4().compose( new THREE.Vector3( ...pos ), new THREE.Quaternion().setFromEuler( new THREE.Euler( ...rot ) ), new THREE.Vector3( ...scale ) );
	const v = new THREE.Vector3();
	m.p = m.p.map( ( p ) => v.set( ...p ).applyMatrix4( mat ).toArray() );
	return m;

}

export const warp = ( m, fn ) => { m.p = m.p.map( ( [ x, y, z ] ) => fn( x, y, z ) ); return m; };

function welder( m ) {

	const map = new Map();
	return ( x, y, z, kind ) => {

		const key = Math.round( x * 2000 ) + ',' + Math.round( y * 2000 ) + ',' + Math.round( z * 2000 );
		let i = map.get( key );
		if ( i === undefined ) { i = m.p.length; m.p.push( [ x, y, z ] ); m.kind.push( kind ); map.set( key, i ); }
		return i;

	};

}

/** Boulder: a unit sphere sheared flat by random planes, then displaced with noise and banded with strata. */
export function boulder( seed, { detail = 15, cuts = 14, rough = 0.34, strata = 0.06 } = {} ) {

	const r = rng( seed ), m = mesh(), add = welder( m );
	const src = new THREE.IcosahedronGeometry( 1, detail ).getAttribute( 'position' );
	const planes = Array.from( { length: cuts }, () => {

		const n = new THREE.Vector3( r() * 2 - 1, r() * 1.6 - 0.8, r() * 2 - 1 ).normalize();
		return { n, d: 0.56 + r() * 0.36 };

	} );
	const p = new THREE.Vector3(), ox = r() * 50, oy = r() * 50, oz = r() * 50;
	for ( let i = 0; i < src.count; i ++ ) {

		p.fromBufferAttribute( src, i ).normalize();
		p.multiplyScalar( 1 + fbm( p.x * 1.3 + ox, p.y * 1.3 + oy, p.z * 1.3 + oz, 2 ) * rough );
		for ( const { n, d } of planes ) { const k = p.dot( n ) - d; if ( k > 0 ) p.addScaledVector( n, - k * 0.96 ); }
		const s = p.y * 6.5 + fbm( p.x * 2 + oz, p.y * 2, p.z * 2 + ox, 2 ) * 1.6;
		const band = Math.floor( s ), f = s - band;
		const ledge = ( hash( band, seed, 5 ) - 0.5 ) * 2 * strata * Math.min( 1, f * 6, ( 1 - f ) * 6 ) - strata * 0.5 * Math.max( 0, 1 - Math.min( f, 1 - f ) * 9 );
		p.x *= 1 + ledge; p.z *= 1 + ledge;
		const d = fbm( p.x * 4.2 + ox, p.y * 4.2 + oy, p.z * 4.2 + oz, 3 ) * 0.085;
		p.multiplyScalar( 1 + d );
		if ( p.y < - 0.55 ) p.y = - 0.55 + ( p.y + 0.55 ) * 0.25;
		m.t.push( add( p.x, p.y, p.z, KIND.STONE ) );

	}

	return dropDegenerate( m );

}

function dropDegenerate( m ) {

	const t = [];
	for ( let i = 0; i < m.t.length; i += 3 ) {

		const a = m.t[ i ], b = m.t[ i + 1 ], c = m.t[ i + 2 ];
		if ( a !== b && b !== c && a !== c ) t.push( a, b, c );

	}

	m.t = t;
	return m;

}

// sample positions along one box axis: dense on the rounded rim, even in the middle
function rim( h, r, step ) {

	const inner = h - r, n = Math.max( 1, Math.round( 2 * inner / step ) );
	const out = [ - h, - h + r * 0.3 ];
	for ( let i = 0; i <= n; i ++ ) out.push( - inner + 2 * inner * i / n );
	out.push( h - r * 0.3, h );
	return out;

}

/**
 * Dressed stone block centred on the origin: rounded edges, chipped corners, pitted faces.
 * broken: -1 or 1 snaps off that x end with a jagged fracture.
 */
export function block( sx, sy, sz, { seed = 1, r = 0.05, step = 0.16, chips = 5, chip = 0.14, rough = 0.022, broken = 0 } = {} ) {

	const m = mesh(), add = welder( m ), rand = rng( seed );
	const h = [ sx / 2, sy / 2, sz / 2 ];
	r = Math.min( r, Math.min( ...h ) * 0.6 );
	for ( let axis = 0; axis < 3; axis ++ ) for ( const side of [ - 1, 1 ] ) {

		const u = ( axis + 1 ) % 3, v = ( axis + 2 ) % 3;
		const U = rim( h[ u ], r, step ), V = rim( h[ v ], r, step );
		const grid = V.map( ( b ) => U.map( ( a ) => {

			const p = [ 0, 0, 0 ]; p[ axis ] = side * h[ axis ]; p[ u ] = a; p[ v ] = b;
			const q = p.map( ( c, k ) => Math.max( - h[ k ] + r, Math.min( h[ k ] - r, c ) ) );
			const d = p.map( ( c, k ) => c - q[ k ] ), l = Math.hypot( ...d ) || 1;
			return add( ...q.map( ( c, k ) => c + d[ k ] / l * r ), KIND.STONE );

		} ) );
		for ( let j = 0; j < V.length - 1; j ++ ) for ( let i = 0; i < U.length - 1; i ++ ) {

			const a = grid[ j ][ i ], b = grid[ j ][ i + 1 ], c = grid[ j + 1 ][ i ], d = grid[ j + 1 ][ i + 1 ];
			if ( side > 0 ) m.t.push( a, b, d, a, d, c ); else m.t.push( a, d, b, a, c, d );

		}

	}

	const planes = Array.from( { length: chips }, () => {

		const c = h.map( ( e ) => ( rand() < 0.5 ? - e : e ) );
		if ( rand() < 0.45 ) c[ Math.floor( rand() * 3 ) ] *= rand() * 1.6 - 0.8; // an edge instead of a corner
		const n = c.map( ( v ) => Math.sign( v ) * ( 0.4 + rand() ) ), l = Math.hypot( ...n );
		const nn = n.map( ( v ) => v / l );
		return { n: nn, d: nn[ 0 ] * c[ 0 ] + nn[ 1 ] * c[ 1 ] + nn[ 2 ] * c[ 2 ] - chip * ( 0.35 + rand() ) };

	} );
	const o = rand() * 40;
	warp( m, ( x, y, z ) => {

		let p = [ x, y, z ];
		for ( const { n, d } of planes ) {

			const k = p[ 0 ] * n[ 0 ] + p[ 1 ] * n[ 1 ] + p[ 2 ] * n[ 2 ] - d - fbm( x * 7 + o, y * 7, z * 7, 2 ) * chip * 0.5;
			if ( k > 0 ) p = p.map( ( c, i ) => c - n[ i ] * k );

		}

		if ( broken && p[ 0 ] * broken > h[ 0 ] - sx * 0.14 ) {

			const cut = h[ 0 ] - sx * 0.02 - Math.abs( fbm( y * 4.5 + o, z * 4.5, seed, 3 ) ) * sx * 0.19 - ( p[ 1 ] + h[ 1 ] ) * sx * 0.012;
			if ( p[ 0 ] * broken > cut ) p[ 0 ] = cut * broken + ( p[ 0 ] * broken - cut ) * 0.06 * broken;

		}

		const nx = fbm( p[ 0 ] * 2.6 + o, p[ 1 ] * 2.6, p[ 2 ] * 2.6, 3 ), ny = fbm( p[ 0 ] * 2.6, p[ 1 ] * 2.6 + o, p[ 2 ] * 2.6, 3 ), nz = fbm( p[ 0 ] * 2.6, p[ 1 ] * 2.6, p[ 2 ] * 2.6 + o, 3 );
		return [ p[ 0 ] + nx * rough * 2.5, p[ 1 ] + ny * rough * 2.5, p[ 2 ] + nz * rough * 2.5 ];

	} );
	return dropDegenerate( m );

}

/** Weathered stone column standing on y = 0. broken > 0 snaps the top unevenly. */
export function column( h, r0, r1, { seed = 1, radial = 36, step = 0.22, rough = 0.035, broken = 0, flutes = 0, cracks = 0.05 } = {} ) {

	const m = mesh(), rows = Math.max( 4, Math.round( h / step ) ), o = rng( seed )() * 40;
	const rings = [];
	const ring = ( y, rad, capped ) => {

		const ids = [];
		for ( let i = 0; i < radial; i ++ ) {

			const a = i / radial * Math.PI * 2, c = Math.cos( a ), s = Math.sin( a );
			let rr = rad * ( 1 + fbm( c * 1.7 + o, y * 0.9, s * 1.7, 3 ) * rough * 4 );
			if ( flutes ) rr *= 1 - 0.035 * Math.abs( Math.sin( a * flutes / 2 ) );
			const cr = Math.abs( fbm( c * rad * 2.2 + o * 2, y * 0.75, s * rad * 2.2, 3 ) );
			rr -= cracks * Math.max( 0, 1 - cr / 0.06 );
			let yy = y;
			if ( broken && y > h - broken ) yy = Math.min( y, h - broken + Math.abs( fbm( c * 2.3 + o, s * 2.3, seed, 3 ) ) * broken * 1.5 );
			ids.push( m.p.length );
			m.p.push( [ c * rr, yy + ( capped ?? 0 ), s * rr ] ); m.kind.push( KIND.STONE );

		}

		rings.push( ids );

	};

	ring( 0, r0 * 0.9 );
	for ( let j = 0; j <= rows; j ++ ) {

		const t = j / rows, edge = j === 0 || j === rows ? 0.95 : 1;
		ring( t * h + ( j === 0 ? 0.04 : j === rows ? - 0.04 : 0 ), ( r0 + ( r1 - r0 ) * t ) * edge );

	}

	ring( h, r1 * 0.86 ); ring( h, r1 * 0.45 );
	for ( let j = 0; j < rings.length - 1; j ++ ) for ( let i = 0; i < radial; i ++ ) {

		const a = rings[ j ][ i ], b = rings[ j ][ ( i + 1 ) % radial ], c = rings[ j + 1 ][ i ], d = rings[ j + 1 ][ ( i + 1 ) % radial ];
		m.t.push( a, c, b, b, c, d );

	}

	const top = rings[ rings.length - 1 ], bottom = rings[ 0 ];
	const cap = ( ring, y, flip ) => {

		const c = m.p.length;
		m.p.push( [ 0, y, 0 ] ); m.kind.push( KIND.STONE );
		for ( let i = 0; i < radial; i ++ ) { const a = ring[ i ], b = ring[ ( i + 1 ) % radial ]; if ( flip ) m.t.push( c, a, b ); else m.t.push( c, b, a ); }

	};

	cap( top, top.reduce( ( s, i ) => s + m.p[ i ][ 1 ], 0 ) / radial, false );
	cap( bottom, 0, true );
	return m;

}

/** Tube along a polyline; closed loops the path. */
export function tube( path, radius, { sides = 6, closed = false, kind = KIND.ROPE } = {} ) {

	const m = mesh(), n = path.length, v = ( a ) => new THREE.Vector3( ...a ), rings = [];
	for ( let i = 0; i < n; i ++ ) {

		const prev = v( path[ closed ? ( i - 1 + n ) % n : Math.max( 0, i - 1 ) ] ), next = v( path[ closed ? ( i + 1 ) % n : Math.min( n - 1, i + 1 ) ] );
		const t = next.sub( prev ).normalize();
		const a = new THREE.Vector3( 0, 1, 0 ).cross( t ); if ( a.lengthSq() < 1e-4 ) a.set( 1, 0, 0 ); a.normalize();
		const b = t.clone().cross( a );
		const rad = typeof radius === 'function' ? radius( i / ( n - 1 ) ) : radius;
		rings.push( Array.from( { length: sides }, ( _, k ) => {

			const an = k / sides * Math.PI * 2, p = v( path[ i ] ).addScaledVector( a, Math.cos( an ) * rad ).addScaledVector( b, Math.sin( an ) * rad );
			m.p.push( p.toArray() ); m.kind.push( kind );
			return m.p.length - 1;

		} ) );

	}

	for ( let i = 0; i < ( closed ? n : n - 1 ); i ++ ) for ( let k = 0; k < sides; k ++ ) {

		const a = rings[ i ][ k ], b = rings[ i ][ ( k + 1 ) % sides ], c = rings[ ( i + 1 ) % n ][ k ], d = rings[ ( i + 1 ) % n ][ ( k + 1 ) % sides ];
		m.t.push( a, b, d, a, d, c );

	}

	return m;

}

/** Thick twisted rope around a rounded-rectangle cross-section (half extents hx, hz) at height y, sagging toward +z. */
export function ropeBand( hx, hz, y, radius, sag = 0.1 ) {

	const N = 96, path = ( phase ) => Array.from( { length: N }, ( _, i ) => {

		const a = i / N * Math.PI * 2, c = Math.cos( a ), s = Math.sin( a );
		const k = ( Math.abs( c ) ** 4 + Math.abs( s ) ** 4 ) ** - 0.25, tw = a * 26 + phase;
		const out = 1 + Math.cos( tw ) * radius * 0.5 / Math.max( hx, hz );
		return [ c * k * ( hx + radius * 0.6 ) * out, y - sag * Math.max( 0, s ) ** 2 + Math.sin( tw ) * radius * 0.55, s * k * ( hz + radius * 0.6 ) * out ];

	} );
	return merge( [ 0, 2.09, 4.19 ].map( ( p ) => tube( path( p ), radius * 0.66, { closed: true, sides: 6 } ) ) );

}

/** Folded paper streamer hanging from (x, y, z), facing +z. Double sided. */
export function shide( x, y, z, s = 1 ) {

	const m = mesh(), w = 0.11 * s, h = 0.17 * s;
	let ox = x, oy = y;
	for ( let i = 0; i < 4; i ++ ) {

		const base = m.p.length, zz = z + ( i % 2 ) * 0.012;
		m.p.push( [ ox, oy, zz ], [ ox + w, oy, zz ], [ ox + w, oy - h, zz + 0.01 ], [ ox, oy - h, zz + 0.01 ] );
		for ( let k = 0; k < 4; k ++ ) m.kind.push( KIND.PAPER );
		m.t.push( base, base + 3, base + 2, base, base + 2, base + 1 );
		ox += ( i % 2 ? - 1 : 1 ) * w * 0.55; oy -= h * 0.86;

	}

	return m;

}

/** -> { positions: Float32Array vec4 (xyz, wear), normals: Float32Array vec4 (xyz, kind), indices, radius, min, max } */
export function finish( m ) {

	const n = m.p.length, nrm = Array.from( { length: n }, () => [ 0, 0, 0 ] ), avg = Array.from( { length: n }, () => [ 0, 0, 0, 0, 0 ] );
	for ( let i = 0; i < m.t.length; i += 3 ) {

		const ids = [ m.t[ i ], m.t[ i + 1 ], m.t[ i + 2 ] ], [ a, b, c ] = ids.map( ( k ) => m.p[ k ] );
		const ux = b[ 0 ] - a[ 0 ], uy = b[ 1 ] - a[ 1 ], uz = b[ 2 ] - a[ 2 ], vx = c[ 0 ] - a[ 0 ], vy = c[ 1 ] - a[ 1 ], vz = c[ 2 ] - a[ 2 ];
		const fn = [ uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx ];
		for ( let k = 0; k < 3; k ++ ) {

			const v = ids[ k ];
			for ( let j = 0; j < 3; j ++ ) nrm[ v ][ j ] += fn[ j ];
			for ( const o of [ ids[ ( k + 1 ) % 3 ], ids[ ( k + 2 ) % 3 ] ] ) {

				const q = m.p[ o ], p = m.p[ v ];
				avg[ v ][ 0 ] += q[ 0 ]; avg[ v ][ 1 ] += q[ 1 ]; avg[ v ][ 2 ] += q[ 2 ]; avg[ v ][ 3 ] ++; avg[ v ][ 4 ] += Math.hypot( q[ 0 ] - p[ 0 ], q[ 1 ] - p[ 1 ], q[ 2 ] - p[ 2 ] );

			}

		}

	}

	const positions = new Float32Array( n * 4 ), normals = new Float32Array( n * 4 ), min = [ 1e9, 1e9, 1e9 ], max = [ - 1e9, - 1e9, - 1e9 ];
	let radius = 0;
	for ( let i = 0; i < n; i ++ ) {

		const p = m.p[ i ], l = Math.hypot( ...nrm[ i ] ) || 1, nn = nrm[ i ].map( ( v ) => v / l ), a = avg[ i ];
		let wear = 0;
		if ( a[ 3 ] > 0 ) {

			const d = ( p[ 0 ] - a[ 0 ] / a[ 3 ] ) * nn[ 0 ] + ( p[ 1 ] - a[ 1 ] / a[ 3 ] ) * nn[ 1 ] + ( p[ 2 ] - a[ 2 ] / a[ 3 ] ) * nn[ 2 ];
			wear = Math.max( 0, Math.min( 1, d / ( a[ 4 ] / a[ 3 ] + 1e-6 ) * 5 - 0.08 ) );

		}

		positions.set( [ ...p, wear ], i * 4 );
		normals.set( [ ...nn, m.kind[ i ] ], i * 4 );
		for ( let j = 0; j < 3; j ++ ) { min[ j ] = Math.min( min[ j ], p[ j ] ); max[ j ] = Math.max( max[ j ], p[ j ] ); }
		radius = Math.max( radius, Math.hypot( ...p ) );

	}

	return { positions, normals, indices: new Uint32Array( m.t ), radius, min, max };

}
