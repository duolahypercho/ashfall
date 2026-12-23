// Bakes the procedural characters into public/fighters/<id>.bin + <id>.json.
//   node tools/bake-fighters.mjs [raiken] [enma] [--draft]
// Parts are meshed in parallel worker threads: surface nets -> decimation -> projection back onto the exact surface -> removal of
// everything that other layers cover -> analytic weights, trims and occlusion. Vertices are quantised to 28 bytes.
import { Worker, isMainThread, parentPort, workerData } from 'node:worker_threads';
import { mkdirSync, writeFileSync } from 'node:fs';
import { cpus } from 'node:os';
import { polygonise, finish, occlusion } from './fighters/mesh.mjs';
import { decimate } from './fighters/decimate.mjs';
import { norm, lerp3 } from './fighters/sdf.mjs';
import { FIRST_CHAIN } from './fighters/anatomy.mjs';

const load = async ( id ) => ( await import( `./fighters/${ id }.mjs` ) ).build();
const LOD_VOXEL = 0.0125, HIDDEN = 0.008;

/** Keeps the listed triangles and the vertices they use; `extra` arrays are [array, itemSize]. */
function compact( m, keep ) {

	const n = m.pos.length / 3, map = new Int32Array( n ).fill( - 1 ), src = [], idx = [];
	for ( let t = 0; t < m.idx.length; t += 3 ) { if ( ! keep( m.idx[ t ], m.idx[ t + 1 ], m.idx[ t + 2 ] ) ) continue; for ( let k = 0; k < 3; k ++ ) { const v = m.idx[ t + k ]; if ( map[ v ] < 0 ) { map[ v ] = src.length; src.push( v ); } idx.push( map[ v ] ); } }
	const take = ( a, s ) => { const o = new Array( src.length * s ); for ( let i = 0; i < src.length; i ++ ) for ( let k = 0; k < s; k ++ ) o[ i * s + k ] = a[ src[ i ] * s + k ]; return o; };
	return { ...m, pos: take( m.pos, 3 ), nrm: take( m.nrm, 3 ), idx, u: m.u && take( m.u, 1 ), a: m.a && take( m.a, 1 ), side: m.side && take( m.side, 1 ) };

}

function meshPart( K, part, lod, draft ) {

	let m;
	if ( part.kind === 'sdf' ) {

		const voxel = lod ? Math.max( LOD_VOXEL, part.voxel ) : part.voxel * ( draft ? 1.7 : 1 ), long = lod ? 0.07 : part.maxEdge ?? 0.017, tone = ! lod && part.tone;
		m = polygonise( part.sdf, { voxel, min: [ - 1.12, - 0.06, - 0.72 ], max: [ 1.12, 2.50, 0.66 ] } );
		m = decimate( m, { error: lod ? 0.0022 : part.error ?? 0.0006, maxEdge: tone ? ( x, y, z ) => ( Math.abs( tone( x, y, z ) ) < 0.010 ? voxel * 1.45 : long ) : long } );
		m = finish( m, part.sdf, { voxel, normalEps: part.normalEps ?? voxel * 0.6, normalSdf: part.normalSdf } );
		if ( part.round ) for ( let i = 0; i < m.nrm.length; i += 3 ) { const { c, k } = part.round, s = norm( [ m.pos[ i ] - c[ 0 ], m.pos[ i + 1 ] - c[ 1 ], m.pos[ i + 2 ] - c[ 2 ] ] ), w = typeof k === 'function' ? k( m.pos[ i ], m.pos[ i + 1 ], m.pos[ i + 2 ] ) : k, v = norm( lerp3( m.nrm.slice( i, i + 3 ), s, w ) ); m.nrm[ i ] = v[ 0 ]; m.nrm[ i + 1 ] = v[ 1 ]; m.nrm[ i + 2 ] = v[ 2 ]; }

	} else m = part.make( lod );

	// drop what other layers cover for good: skin under cloth, roots of hair locks, trouser tops under the sash
	const others = K.scene.filter( ( s ) => s.part !== part ), hidden = ( i ) => { const x = m.pos[ i * 3 ], y = m.pos[ i * 3 + 1 ], z = m.pos[ i * 3 + 2 ]; for ( const s of others ) if ( s.sdf( x, y, z ) < - HIDDEN ) return true; return false; };
	if ( part.cull !== false ) { const h = Uint8Array.from( { length: m.pos.length / 3 }, ( _, i ) => ( hidden( i ) ? 1 : 0 ) ); m = compact( m, ( a, b, c ) => ! ( h[ a ] && h[ b ] && h[ c ] ) ); }

	let n = m.pos.length / 3; const mesh = part.kind === 'mesh';
	const attr = ( f, d ) => { const o = new Array( n ); for ( let i = 0; i < n; i ++ ) o[ i ] = f ? ( mesh ? f( i, m ) : f( m.pos[ i * 3 ], m.pos[ i * 3 + 1 ], m.pos[ i * 3 + 2 ] ) ) : d; return o; };
	let phase = attr( lod ? null : part.phase, 0.5 );
	if ( ! lod && part.phase && ! mesh ) { // a phase that wraps around a limb jumps by one turn: give those triangles their own vertices

		const dup = new Map(), P = ( v ) => m.pos.slice( v * 3, v * 3 + 3 );
		const turns = ( a, b ) => { // whole turns to add to b so that the phase runs on from a without a jump

			const p = P( a ), q = P( b ); let last = phase[ a ], sum = phase[ a ];
			for ( let i = 1; i <= 8; i ++ ) { const v = i === 8 ? phase[ b ] : part.phase( ...lerp3( p, q, i / 8 ) ), d = v - last; sum += d - Math.round( d ); last = v; }
			return Math.round( sum - phase[ b ] );

		};
		for ( let t = 0; t < m.idx.length; t += 3 ) {

			const ref = m.idx[ t ];
			for ( let k = 1; k < 3; k ++ ) {

				const v = m.idx[ t + k ], o = turns( ref, v ); if ( o === 0 ) continue;
				const key = v + ':' + o; let q = dup.get( key );
				if ( q === undefined ) { q = m.pos.length / 3; dup.set( key, q ); m.pos.push( ...m.pos.slice( v * 3, v * 3 + 3 ) ); m.nrm.push( ...m.nrm.slice( v * 3, v * 3 + 3 ) ); phase.push( phase[ v ] + o ); }
				m.idx[ t + k ] = q;

			}

		}

		n = m.pos.length / 3;

	}

	const W = new Float32Array( n * 4 ), J = new Uint8Array( n * 4 ), tone = attr( lod ? null : part.tone, - 1 ), mats = part.mats ? attr( part.mats ) : new Array( n ).fill( part.mat ), ao = new Float32Array( n ).fill( 1 );
	const scene = ( x, y, z ) => { let d = 1; for ( const s of K.scene ) { const v = s.sdf( x, y, z ); if ( v < d ) d = v; } return d; };
	for ( let i = 0; i < n; i ++ ) {

		const x = m.pos[ i * 3 ], y = m.pos[ i * 3 + 1 ], z = m.pos[ i * 3 + 2 ];
		let list;
		if ( mesh ) list = part.weigh( i, m ); else { const w = part.weigh ? part.weigh( x, y, z ) : K.an.weights( x, y, z, { region: part.region ?? 'auto' } ); list = []; for ( let b = 0; b < w.length; b ++ ) if ( w[ b ] > 0.002 ) list.push( [ b, w[ b ] ] ); }
		const sum = new Map(); for ( const [ b, w ] of list ) sum.set( b, ( sum.get( b ) ?? 0 ) + w );
		list = [ ...sum ].sort( ( p, q ) => q[ 1 ] - p[ 1 ] ).slice( 0, 4 );
		const s = list.reduce( ( p, q ) => p + q[ 1 ], 0 ) || 1;
		list.forEach( ( [ b, w ], j ) => { J[ i * 4 + j ] = b; W[ i * 4 + j ] = w / s; } );
		if ( ! lod && part.ao !== false ) { ao[ i ] = occlusion( scene, x, y, z, m.nrm[ i * 3 ], m.nrm[ i * 3 + 1 ], m.nrm[ i * 3 + 2 ] ); if ( typeof part.ao === "function" ) ao[ i ] = part.ao( x, y, z, ao[ i ] ); }

	}

	return { pos: Float32Array.from( m.pos ), nrm: Float32Array.from( m.nrm ), idx: Uint32Array.from( m.idx ), W, J, tone: Float32Array.from( tone ), phase: Float32Array.from( phase ), ao, mats: Uint8Array.from( mats ), outline: part.outline ?? 1, shift: part.shift ?? 0, name: part.name };

}

if ( ! isMainThread ) {

	const K = await load( workerData.id );
	parentPort.on( 'message', ( { i, lod } ) => { try { parentPort.postMessage( { i, lod, r: meshPart( K, K.parts[ i ], lod, workerData.draft ) } ); } catch ( e ) { throw new Error( `${ K.parts[ i ].name }: ${ e.stack }` ); } } );
	parentPort.postMessage( { ready: true } );

} else {

	const args = process.argv.slice( 2 ), draft = args.includes( '--draft' ), ids = args.filter( ( a ) => ! a.startsWith( '--' ) );
	for ( const id of ids.length ? ids : [ 'raiken', 'enma' ] ) await bake( id, draft );

}

async function bake( id, draft ) {

	const t0 = performance.now(), K = await load( id );
	const jobs = []; K.parts.forEach( ( p, i ) => { jobs.push( { i, lod: false } ); if ( ! p.noShadow ) jobs.push( { i, lod: true } ); } );
	jobs.sort( ( a, b ) => ( K.parts[ b.i ].kind === 'sdf' ) - ( K.parts[ a.i ].kind === 'sdf' ) || a.lod - b.lod );
	const out = new Map(), n = Math.min( jobs.length, Math.max( 2, cpus().length - 6 ) );
	await Promise.all( Array.from( { length: n }, () => new Promise( ( resolve, reject ) => {

		const w = new Worker( new URL( import.meta.url ), { workerData: { id, draft } } );
		const next = () => { const j = jobs.shift(); if ( j ) w.postMessage( j ); else { w.terminate(); resolve(); } };
		w.on( 'message', ( m ) => { if ( ! m.ready ) out.set( m.i + ( m.lod ? 'L' : '' ), m.r ); next(); } );
		w.on( 'error', reject );

	} ) ) );

	// main vertices first, shadow-proxy vertices after them; one index list each
	const order = [ ...K.parts.keys() ], main = order.map( ( i ) => out.get( String( i ) ) ), low = order.map( ( i ) => out.get( i + 'L' ) ).filter( Boolean );
	const nMain = main.reduce( ( s, p ) => s + p.pos.length / 3, 0 ), nLow = low.reduce( ( s, p ) => s + p.pos.length / 3, 0 ), nv = nMain + nLow;
	const lo = [ - 1.3, - 0.1, - 1.0 ], span = 2.7, STRIDE = 28, buf = Buffer.alloc( nv * STRIDE ), idx = [], idxLow = [], report = new Map();
	let v = 0;
	const oct = ( x, y, z ) => { const s = Math.abs( x ) + Math.abs( y ) + Math.abs( z ) || 1; x /= s; y /= s; if ( z < 0 ) { const a = ( 1 - Math.abs( y ) ) * ( x >= 0 ? 1 : - 1 ), b = ( 1 - Math.abs( x ) ) * ( y >= 0 ? 1 : - 1 ); x = a; y = b; } return [ x, y ]; };
	const f16 = ( () => { const f = new Float32Array( 1 ), u = new Uint32Array( f.buffer ); return ( x ) => { f[ 0 ] = x; const b = u[ 0 ], s = ( b >>> 16 ) & 0x8000, e = ( ( b >>> 23 ) & 255 ) - 112, m = b & 0x7fffff; if ( e <= 0 ) return e < - 10 ? s : s | ( ( m | 0x800000 ) >>> ( 14 - e ) ); return e >= 31 ? s | 0x7bff : s | ( e << 10 ) | ( m >>> 13 ); }; } )();
	for ( const [ set, list ] of [ [ main, idx ], [ low, idxLow ] ] ) for ( const p of set ) {

		const base = v, c = p.pos.length / 3;
		for ( let i = 0; i < c; i ++, v ++ ) {

			const o = v * STRIDE;
			for ( let j = 0; j < 3; j ++ ) { const q = ( p.pos[ i * 3 + j ] - lo[ j ] ) / span * 65535; if ( ! ( q >= 0 && q <= 65535 ) ) throw new Error( `${ p.name } leaves the quantisation box: ${ p.pos.slice( i * 3, i * 3 + 3 ) }` ); buf.writeUInt16LE( Math.round( q ), o + j * 2 ); }
			buf.writeUInt8( p.mats[ i ], o + 6 ); buf.writeUInt8( Math.round( Math.min( 1, p.outline ) * 255 ), o + 7 );
			const [ a, b ] = oct( p.nrm[ i * 3 ], p.nrm[ i * 3 + 1 ], p.nrm[ i * 3 + 2 ] );
			buf.writeInt16LE( Math.round( a * 32767 ), o + 8 ); buf.writeInt16LE( Math.round( b * 32767 ), o + 10 );
			const w = [ 0, 1, 2, 3 ].map( ( j ) => Math.round( p.W[ i * 4 + j ] * 255 ) ); w[ 0 ] += 255 - w.reduce( ( s, q ) => s + q, 0 );
			for ( let j = 0; j < 4; j ++ ) { buf.writeUInt8( p.J[ i * 4 + j ], o + 12 + j ); buf.writeUInt8( Math.max( 0, w[ j ] ), o + 16 + j ); }
			buf.writeUInt16LE( f16( p.tone[ i ] ), o + 20 ); buf.writeUInt16LE( f16( p.phase[ i ] ), o + 22 );
			buf.writeUInt8( Math.round( p.ao[ i ] * 255 ), o + 24 ); buf.writeUInt8( Math.round( p.shift * 255 ), o + 25 );

		}

		for ( const q of p.idx ) list.push( base + q );
		if ( list === idx ) report.set( p.name, ( report.get( p.name ) ?? 0 ) + p.idx.length / 3 );

	}

	const pack = Buffer.alloc( ( idx.length + idxLow.length ) * 4 ); idx.concat( idxLow ).forEach( ( q, i ) => pack.writeUInt32LE( q, i * 4 ) );
	const r4 = ( a ) => a.map( ( q ) => Math.round( q * 1e5 ) / 1e5 );
	const meta = {
		id, stride: STRIDE, lo, span, vertexCount: nv, mainVertices: nMain, indexCount: idx.length, shadowIndexCount: idxLow.length, firstChain: FIRST_CHAIN,
		materials: K.materials, decals: K.decals, links: K.links,
		nodes: K.nodes.map( ( q ) => ( { ...q, a: r4( q.a ), b: r4( q.b ), stiff: + q.stiff.toFixed( 3 ) } ) )
	};
	if ( FIRST_CHAIN + K.nodes.length > 255 ) throw new Error( `${ FIRST_CHAIN + K.nodes.length } bones do not fit into 8-bit indices` );
	mkdirSync( new URL( '../public/fighters/', import.meta.url ), { recursive: true } );
	writeFileSync( new URL( `../public/fighters/${ id }.bin`, import.meta.url ), Buffer.concat( [ buf, pack ] ) );
	writeFileSync( new URL( `../public/fighters/${ id }.json`, import.meta.url ), JSON.stringify( meta ) );
	console.log( `${ id }: ${ nMain } vertices, ${ idx.length / 3 } triangles, shadow proxy ${ idxLow.length / 3 } triangles, ${ K.nodes.length } swinging nodes (${ FIRST_CHAIN + K.nodes.length } bones), ${ ( ( buf.length + pack.length ) / 1e6 ).toFixed( 1 ) } MB, ${ ( ( performance.now() - t0 ) / 1000 ).toFixed( 1 ) } s` );
	console.log( [ ...report ].map( ( [ n2, t ] ) => `${ n2 } ${ t }` ).join( ', ' ) );

}
