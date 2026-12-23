// Collects the parts of one character: SDF shells, swept shapes and cloth panels, with chains for everything that swings.
import { smax, ss, sat, clamp, mix, add, sub, mul, norm, cross, len, dot } from './sdf.mjs';
import { curve, evenly, sweep, vertexNormals } from './mesh.mjs';
import { FIRST_CHAIN } from './anatomy.mjs';
import { BONE } from '../../src/fighters/skeleton.js';

export class Kit {

	constructor( an ) { this.an = an; this.parts = []; this.nodes = []; this.links = []; this.materials = []; this.scene = []; }

	/** material('name', { a:[r,g,b], b?, line?, lineWidth?, soft?, toon, rough?, metal?, glow?, decal?, layer? = metres nearer in depth, so outer cloth covers inner }) -> index */
	material( name, o ) { this.materials.push( { name, ...o } ); return this.materials.length - 1; }

	/** SDF part. o: { voxel, mat, region, weigh?, tone?, phase?, normalEps?, normalSdf?, outline?, ao?, solid? } */
	shell( name, sdf, o ) { const part = { name, kind: 'sdf', sdf, ...o }; this.parts.push( part ); if ( o.occlude !== false ) this.scene.push( { sdf, part } ); return sdf; }

	/** Ready mesh part. mesh(lod) -> { pos, nrm, idx, u?, a? }, weigh(i, mesh) -> [[bone, w], ...] */
	mesh( name, make, o ) { this.parts.push( { name, kind: 'mesh', make, ...o } ); }

	/**
	 * Registers a chain of swinging nodes along points[0..n]. Node j spans points[j] -> points[j + 1].
	 * o: { anchor: bone name, stiff 0..1 (pull to the animated rest shape), damp, gravity, wind, radius, collide, tail: streams in the airflow (scarf) }
	 * Returns the palette index of its first node.
	 */
	chain( points, o ) {

		const first = this.nodes.length;
		for ( let j = 0; j < points.length - 1; j ++ ) this.nodes.push( { a: points[ j ], b: points[ j + 1 ], parent: j === 0 ? - 1 : first + j - 1, anchor: BONE[ o.anchor ], root: j === 0, stiff: mix( o.stiff ?? 0.3, o.stiffTip ?? ( o.stiff ?? 0.3 ) * 0.5, j / Math.max( 1, points.length - 2 ) ), damp: o.damp ?? 0.1, gravity: o.gravity ?? 1, wind: o.wind ?? 1, radius: o.radius ?? 0.02, collide: o.collide ?? 0, ...( o.tail ? { tail: 1 } : {} ) } );
		return FIRST_CHAIN + first;

	}

	/** Weights along a chain at u 0..1, smooth across node borders. fix = share that stays on the anchor bone near the root. */
	along( first, n, u, anchor, fix = 0 ) {

		const s = clamp( u * n - 0.5, 0, n - 1 ), i = Math.min( n - 1, Math.floor( s ) ), f = ss( 0, 1, s - i ), out = [ [ first + i, 1 - f ] ];
		if ( f > 0 && i + 1 < n ) out.push( [ first + i + 1, f ] );
		const r = fix > 0 ? ss( fix, 0, u ) : 0;
		return r > 0 ? [ ...out.map( ( [ b, w ] ) => [ b, w * ( 1 - r ) ] ), [ BONE[ anchor ], r ] ] : out;

	}

	/** Swinging ribbon: scarf tail, sash end, tassel. pts = centre line, width/thick = (u) => metres, waves = fold depth. */
	ribbon( name, pts, { mat, width, thick = () => 0.004, up = [ 0, 0, 1 ], nodes = 6, chain, rings = 40, sides = 14, waves = 0, waveN = 3, tone, phase, fork = 0, outline = 1, even = false } ) {

		if ( even ) pts = evenly( pts, nodes * 2 + 1 );
		const nodePts = curve( pts, nodes + 1 ).map( ( c ) => c.p ), first = this.chain( nodePts, chain );
		this.mesh( name, ( lod ) => {

			const R = lod ? 12 : rings, S = lod ? 4 : sides;
			// a thin rounded slab whose face is corrugated, so it reads as cloth and not as a plank
			const m = sweep( pts, { rings: R, sides: S, up, width, thick: () => 1, shape: () => [ 0, 0 ] } );
			const c = curve( pts, R ); let T = norm( sub( up, mul( c[ 0 ].t, dot( up, c[ 0 ].t ) ) ) );
			for ( let i = 0; i < R; i ++ ) {

				const { p, t, u } = c[ i ]; T = norm( sub( T, mul( t, dot( T, t ) ) ) ); const X = cross( t, T );
				for ( let j = 0; j < S; j ++ ) {

					const q = j / S, front = q < 0.5, v = front ? q * 4 - 1 : 3 - q * 4;         // -1 .. 1 across, front then back
					const cut = fork * ss( 0.93, 1, u ) * ( 1 - Math.abs( v ) );                   // swallow-tail end
					const h = waves * ss( 0, 0.15, u ) * Math.sin( v * waveN * 1.6 + u * 5 ) * ( 0.5 + 0.5 * u );
					const w = width( u ), e = thick( u ) * Math.sqrt( Math.max( 0, 1 - Math.abs( v ) ** 6 ) ) * ( front ? 1 : - 1 );
					const o = add( sub( p, mul( t, cut ) ), add( mul( X, v * w ), mul( T, h + e ) ) );
					m.pos.splice( ( i * S + j ) * 3, 3, ...o );

				}

			}

			for ( const [ k, r ] of [ [ R * S, 0 ], [ R * S + 1, R - 1 ] ] ) { let s = [ 0, 0, 0 ]; for ( let j = 0; j < S; j ++ ) s = add( s, m.pos.slice( ( r * S + j ) * 3, ( r * S + j ) * 3 + 3 ) ); m.pos.splice( k * 3, 3, ...mul( s, 1 / S ) ); }
			m.nrm = vertexNormals( m.pos, m.idx );
			let vol = 0; for ( let i = 0; i < m.idx.length; i += 3 ) { const [ a, b, d ] = [ 0, 1, 2 ].map( ( e ) => { const q = m.idx[ i + e ] * 3; return m.pos.slice( q, q + 3 ); } ); vol += dot( a, cross( b, d ) ); }
			if ( vol < 0 ) { for ( let i = 0; i < m.idx.length; i += 3 ) { const s = m.idx[ i + 1 ]; m.idx[ i + 1 ] = m.idx[ i + 2 ]; m.idx[ i + 2 ] = s; } m.nrm = m.nrm.map( ( v ) => - v ); }
			return m;

		}, { mat, outline, weigh: ( i, m ) => this.along( first, nodes, m.u[ i ], chain.anchor, 0.10 ), tone: tone && ( ( i, m ) => tone( m.u[ i ], m.a[ i ] ) ), phase: phase && ( ( i, m ) => phase( m.u[ i ], m.a[ i ] ) ) } );

	}

	/** Swinging round cord: rope ends, tassels. radius = (u) => metres. */
	cord( name, pts, { mat, radius, nodes = 4, chain, rings = 40, sides = 10, tone, phase, outline = 1, up = [ 0, 0, 1 ] } ) {

		const first = this.chain( curve( pts, nodes + 1 ).map( ( c ) => c.p ), chain );
		this.mesh( name, ( lod ) => sweep( pts, { rings: lod ? 10 : rings, sides: lod ? 5 : sides, up, width: radius } ), {
			mat, outline, weigh: ( i, m ) => this.along( first, nodes, m.u[ i ], chain.anchor, 0.10 ), tone: tone && ( ( i, m ) => tone( m.u[ i ], m.a[ i ] ) ), phase: phase && ( ( i, m ) => phase( m.u[ i ], m.a[ i ] ) )
		} );

	}

	/**
	 * Cloth panel hanging from the body: coat tails, hakama front and back. lining = material of the inner side.
	 *   at(s, v) -> point, s 0..1 across, v 0..1 from the top edge to the hem. cols x nodes chains, linked sideways.
	 */
	panel( name, at, { mat, lining = mat, cols = 5, nodes = 4, chain, across = 40, down = 26, thick = 0.006, tone, phase, closed = false, outline = 1, fix = 0.12 } ) {

		const first = [];
		for ( let c = 0; c < cols; c ++ ) { const s = closed ? c / cols : c / ( cols - 1 ); first.push( this.chain( Array.from( { length: nodes + 1 }, ( _, j ) => at( s, j / nodes ) ), chain( s ) ) ); }
		for ( let c = 0; c < cols - ( closed ? 0 : 1 ); c ++ ) for ( let j = 0; j < nodes; j ++ ) this.links.push( [ first[ c ] - FIRST_CHAIN + j, first[ ( c + 1 ) % cols ] - FIRST_CHAIN + j ] );
		this.mesh( name, ( lod ) => {

			const X = lod ? 10 : across, Y = lod ? 5 : down, pos = [], idx = [], u = [], a = [], sides = [], nX = closed ? X : X + 1;
			const P = [], N = [];
			for ( let j = 0; j <= Y; j ++ ) for ( let i = 0; i < nX; i ++ ) {

				const s = i / X, v = j / Y, e = 1e-3, p = at( s, v );
				const ds = sub( at( closed ? s + e : Math.min( 1, s + e ), v ), at( closed ? s - e : Math.max( 0, s - e ), v ) ), dv = sub( at( s, Math.min( 1, v + e ) ), at( s, Math.max( 0, v - e ) ) );
				P.push( p ); N.push( norm( cross( dv, ds ) ) );

			}

			for ( const side of [ 1, - 1 ] ) for ( let q = 0; q < P.length; q ++ ) {

				const i = q % nX, j = Math.floor( q / nX ), edge = Math.min( j === Y ? 0 : 1, closed ? 1 : ( i === 0 || i === X ? 0 : 1 ) );
				pos.push( ...add( P[ q ], mul( N[ q ], side * thick * 0.5 * edge ) ) ); u.push( i / X ); a.push( j / Y ); sides.push( side );

			}

			const n = P.length;
			for ( let j = 0; j < Y; j ++ ) for ( let i = 0; i < X; i ++ ) {

				const p0 = j * nX + i, p1 = j * nX + ( i + 1 ) % nX, p2 = p0 + nX, p3 = p1 + nX;
				idx.push( p0, p2, p3, p0, p3, p1, n + p0, n + p3, n + p2, n + p0, n + p1, n + p3 );

			}

			const m = { pos, idx, nrm: vertexNormals( pos, idx ), u, a, side: sides };
			if ( dot( m.nrm.slice( 0, 3 ), N[ 0 ] ) < 0 ) { for ( let i = 0; i < idx.length; i += 3 ) { const s = idx[ i + 1 ]; idx[ i + 1 ] = idx[ i + 2 ]; idx[ i + 2 ] = s; } m.nrm = m.nrm.map( ( v ) => - v ); }
			return m;

		}, { mat, mats: ( i, m ) => ( m.side[ i ] > 0 ? mat : lining ), outline, tone: tone && ( ( i, m ) => tone( m.u[ i ], m.a[ i ] ) ), phase: phase && ( ( i, m ) => phase( m.u[ i ], m.a[ i ] ) ), weigh: ( i, m ) => {

			const s = m.u[ i ] * ( closed ? cols : cols - 1 ), c = Math.min( Math.floor( s ), closed ? cols - 1 : cols - 2 ), f = s - c, anchor = chain( m.u[ i ] ).anchor;
			const out = [];
			for ( const [ col, w ] of [ [ c, 1 - f ], [ ( c + 1 ) % cols, f ] ] ) for ( const [ b, q ] of this.along( first[ col ], nodes, m.a[ i ], anchor, fix ) ) out.push( [ b, q * w ] );
			return out;

		} } );

	}

}
