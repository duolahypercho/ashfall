// Shared plumbing for the energy effects: camera basis, noise texture, the WGSL palette chunk and the two geometry batches
// (designed-shape quads and CPU-built ribbons). Everything is preallocated; nothing here allocates during play.
import * as THREE from 'three/webgpu';
import { registerChunk } from '../../core/chunks.js';
import { STAGE } from '../../core/gpu.js';
import { ENERGY } from '../../core/palette.js';

const v3 = ( c, k = 1 ) => `vec3f(${ ( c[ 0 ] * k ).toFixed( 4 ) }, ${ ( c[ 1 ] * k ).toFixed( 4 ) }, ${ ( c[ 2 ] * k ).toFixed( 4 ) })`;
const [ R, E ] = ENERGY;
// body tones are held down so they stay saturated through the tone curve; only the cores are allowed to clip to white
const k = ( c, s ) => c.map( ( x ) => x * s );
// index 2 is the neutral set (steel white) for blocks and dust-coloured movement lines
const row = ( name, a, b, c ) => `const ${ name } = array<vec3f, 3>(${ v3( a ) }, ${ v3( b ) }, ${ v3( c ) });`;

registerChunk( 'fx-energy', /* wgsl */`
${ row( 'P_CORE', R.core, E.core, [ 1, 0.97, 0.92 ] ) }
${ row( 'P_HOT', k( R.hot, 0.5 ), k( E.hot, 0.6 ), [ 0.55, 0.53, 0.5 ] ) }
${ row( 'P_MAIN', k( R.main, 0.6 ), k( E.main, 0.68 ), [ 0.3, 0.32, 0.38 ] ) }
${ row( 'P_FRINGE', k( R.accent, 0.62 ), [ 0.3, 0.003, 0.006 ], [ 0.14, 0.15, 0.2 ] ) }
${ row( 'P_DEEP', [ 0.035, 0.008, 0.16 ], [ 0.022, 0.001, 0.002 ], [ 0.02, 0.02, 0.03 ] ) }
struct Cel { c : vec3f, a : f32 };
// premultiplied "over": the shapes keep their silhouette against the bright sunset where pure additive would wash out
fn over(d : ptr<function, Cel>, c : vec3f, a : f32, k : f32) { (*d).c = (*d).c * (1.0 - a * k) + c * k; (*d).a = (*d).a * (1.0 - a * k) + a * k; }
fn nz(uv : vec2f) -> vec4f { return textureSampleLevel(noiseTex, sRepeat, uv, 0.0); }
fn aa(edge : f32, x : f32, w : f32) -> f32 { return smoothstep(edge - w, edge + w, x); }
` );

/** 256x256 tileable noise: r,g = fbm (8 cells per tile), b = ridged, a = single octave (piecewise bilinear, gives angular shapes). */
export function makeNoise( gpu ) {

	const N = 256, data = new Uint8Array( N * N * 4 );
	let s = 12345;
	const rnd = () => ( s = ( Math.imul( s, 1664525 ) + 1013904223 ) >>> 0 ) / 4294967296;
	const lattice = ( n ) => { const a = new Float32Array( n * n ); for ( let i = 0; i < a.length; i ++ ) a[ i ] = rnd(); return { a, n }; };
	const value = ( L, x, y, smooth ) => {

		const { a, n } = L, fx = x * n / N, fy = y * n / N, ix = fx | 0, iy = fy | 0;
		let u = fx - ix, v = fy - iy;
		if ( smooth ) { u = u * u * ( 3 - 2 * u ); v = v * v * ( 3 - 2 * v ); }
		const g = ( i, j ) => a[ ( ( iy + j ) % n ) * n + ( ( ix + i ) % n ) ];
		return ( g( 0, 0 ) * ( 1 - u ) + g( 1, 0 ) * u ) * ( 1 - v ) + ( g( 0, 1 ) * ( 1 - u ) + g( 1, 1 ) * u ) * v;

	};

	const fbm = () => { const o = [ lattice( 8 ), lattice( 16 ), lattice( 32 ), lattice( 64 ) ]; return ( x, y ) => ( value( o[ 0 ], x, y, true ) * 8 + value( o[ 1 ], x, y, true ) * 4 + value( o[ 2 ], x, y, true ) * 2 + value( o[ 3 ], x, y, true ) ) / 15; };
	const f0 = fbm(), f1 = fbm(), f2 = fbm(), ang = lattice( 16 );
	const boost = ( v ) => Math.max( 0, Math.min( 255, ( ( v - 0.5 ) * 1.6 + 0.5 ) * 255 ) );
	for ( let y = 0; y < N; y ++ ) for ( let x = 0; x < N; x ++ ) {

		const o = ( y * N + x ) * 4;
		data[ o ] = boost( f0( x, y ) );
		data[ o + 1 ] = boost( f1( x, y ) );
		data[ o + 2 ] = Math.max( 0, 1 - Math.abs( f2( x, y ) - 0.5 ) * 5 ) * 255;
		data[ o + 3 ] = value( ang, x, y, false ) * 255;

	}

	const tex = gpu.texture( 'energy.noise', { size: [ N, N ], format: 'rgba8unorm', usage: 'sampled' } );
	gpu.queue.writeTexture( { texture: tex }, data, { bytesPerRow: N * 4 }, [ N, N ] );
	return tex;

}

/** Camera basis, refreshed once per update. */
export class View {

	constructor( engine ) {

		this.cam = engine.camera;
		this.pos = new THREE.Vector3(); this.right = new THREE.Vector3(); this.up = new THREE.Vector3(); this.fwd = new THREE.Vector3();

	}

	update() {

		const c = this.cam;
		c.updateMatrixWorld( true );
		const e = c.matrixWorld.elements;
		this.right.set( e[ 0 ], e[ 1 ], e[ 2 ] ); this.up.set( e[ 4 ], e[ 5 ], e[ 6 ] ); this.fwd.set( - e[ 8 ], - e[ 9 ], - e[ 10 ] );
		this.pos.set( e[ 12 ], e[ 13 ], e[ 14 ] );

	}

	depthOf( p ) { return ( p.x - this.pos.x ) * this.fwd.x + ( p.y - this.pos.y ) * this.fwd.y + ( p.z - this.pos.z ) * this.fwd.z; }

	/** Screen-plane angle of a world direction. */
	angle( d ) { return Math.atan2( d.dot( this.up ), d.dot( this.right ) ); }

}

// Raw pipelines all share this layout: instance data, noise, linear depth.
export const BLEND_PREMUL = { format: 'rgba16float', blend: 'premul' };

export async function fxPipeline( engine, label, code, { targets = [ BLEND_PREMUL ], depth = true, pass = true, buffers, extra = [], topology = 'triangle-list', lin = true } = {} ) {

	const { gpu } = engine;
	const entries = lin ? [ 'read', 'tex', 'ftex', ...extra ] : [ 'read', 'tex', ...extra ];
	const bgl = gpu.bgl( label, entries, STAGE.VERTEX | STAGE.FRAGMENT );
	const pipe = await gpu.renderPipeline( label, code, [ bgl ], { targets, depth: pass ? { write: false, compare: depth ? 'less-equal' : 'always' } : undefined, buffers, topology } );
	return { pipe, bgl };

}

export const SPRITE = { STAR: 0, CORE: 1, RING: 2, SHARD: 3, PLATE: 4, SLASH: 5, ORB: 6, NEEDLE: 7, PETALS: 8, SLICES: 9, GLOW: 10, CONVERGE: 11, SPEAR: 12, TONGUE: 13 };

const SPRITE_FLOATS = 20;

/** Pool of designed-shape quads, rebuilt every frame: centre plus two half-axis vectors. */
export class SpriteBatch {

	constructor( engine, max = 512 ) {

		this.engine = engine; this.max = max; this.count = 0;
		this.data = new Float32Array( max * SPRITE_FLOATS );
		this.buffer = engine.gpu.buffer( 'energy.sprites', this.data.byteLength, 'storage' );

	}

	/** U and V are half-extent vectors (metres). t is normalized age. pull moves the quad toward the camera without changing its screen size. */
	push( type, c, U, V, t, seed, pal, intensity, p0 = 0, p1 = 0, alpha = 1, pull = 0, p2 = 0 ) {

		if ( this.count >= this.max ) return;
		const d = this.data, o = this.count ++ * SPRITE_FLOATS;
		d[ o ] = c.x; d[ o + 1 ] = c.y; d[ o + 2 ] = c.z; d[ o + 3 ] = type;
		d[ o + 4 ] = U.x; d[ o + 5 ] = U.y; d[ o + 6 ] = U.z; d[ o + 7 ] = t;
		d[ o + 8 ] = V.x; d[ o + 9 ] = V.y; d[ o + 10 ] = V.z; d[ o + 11 ] = seed;
		d[ o + 12 ] = pal; d[ o + 13 ] = intensity; d[ o + 14 ] = p0; d[ o + 15 ] = p1;
		d[ o + 16 ] = alpha; d[ o + 17 ] = pull; d[ o + 18 ] = p2; d[ o + 19 ] = 0;

	}

	upload() { if ( this.count ) this.engine.gpu.queue.writeBuffer( this.buffer, 0, this.data.buffer, 0, this.count * SPRITE_FLOATS * 4 ); }

}

export const RIBBON = { BOLT: 0, TRAIL: 1, ENERGY: 2, STREAK: 3, FIRE: 4 };

const VERT_FLOATS = 12;

/** Ribbons are triangle lists built on the CPU from pairs of edge points. */
export class RibbonBatch {

	constructor( engine, max = 36000 ) {

		this.engine = engine; this.max = max; this.count = 0;
		this.data = new Float32Array( max * VERT_FLOATS );
		this.buffer = engine.gpu.buffer( 'energy.ribbons', this.data.byteLength, 'vertex' );
		this.l = new THREE.Vector3(); this.r = new THREE.Vector3();
		this.prevL = new THREE.Vector3(); this.prevR = new THREE.Vector3();
		this.has = false; this.pu = 0; this.pa = 1;
		this.style = 0; this.pal = 0; this.intensity = 1; this.seed = 0;
		this._side = new THREE.Vector3(); this._tan = new THREE.Vector3(); this._to = new THREE.Vector3();

	}

	begin( style, pal, intensity, seed ) { this.style = style; this.pal = pal; this.intensity = intensity; this.seed = seed; this.has = false; }

	_vert( p, u, v, a ) {

		const d = this.data, o = this.count ++ * VERT_FLOATS;
		d[ o ] = p.x; d[ o + 1 ] = p.y; d[ o + 2 ] = p.z; d[ o + 3 ] = u;
		d[ o + 4 ] = v; d[ o + 5 ] = this.style; d[ o + 6 ] = this.pal; d[ o + 7 ] = a;
		d[ o + 8 ] = this.intensity; d[ o + 9 ] = this.seed; d[ o + 10 ] = 0; d[ o + 11 ] = 0;

	}

	/** Next cross section: inner/outer edge points, u along the ribbon, alpha. */
	edge( inner, outer, u, a = 1 ) {

		if ( this.has && this.count + 6 <= this.max ) {

			this._vert( this.prevL, this.pu, - 1, this.pa ); this._vert( this.prevR, this.pu, 1, this.pa ); this._vert( inner, u, - 1, a );
			this._vert( inner, u, - 1, a ); this._vert( this.prevR, this.pu, 1, this.pa ); this._vert( outer, u, 1, a );

		}

		this.prevL.copy( inner ); this.prevR.copy( outer ); this.pu = u; this.pa = a; this.has = true;

	}

	/** Camera-facing polyline: points[0..n-1], width(u) in metres. */
	line( view, points, n, width, a = 1 ) {

		this.has = false;
		for ( let i = 0; i < n; i ++ ) {

			const p = points[ i ], u = i / ( n - 1 );
			this._tan.subVectors( points[ Math.min( n - 1, i + 1 ) ], points[ Math.max( 0, i - 1 ) ] );
			this._to.subVectors( view.pos, p );
			this._side.crossVectors( this._tan, this._to ).normalize().multiplyScalar( width( u ) * 0.5 );
			this.l.copy( p ).sub( this._side ); this.r.copy( p ).add( this._side );
			this.edge( this.l, this.r, u, a );

		}

	}

	upload() { if ( this.count ) this.engine.gpu.queue.writeBuffer( this.buffer, 0, this.data.buffer, 0, this.count * VERT_FLOATS * 4 ); }

}

export const RIBBON_LAYOUT = [ { arrayStride: VERT_FLOATS * 4, attributes: [ { shaderLocation: 0, offset: 0, format: 'float32x4' }, { shaderLocation: 1, offset: 16, format: 'float32x4' }, { shaderLocation: 2, offset: 32, format: 'float32x4' } ] } ];

/** Deterministic cheap hash in 0..1. */
export function hash( a, b = 0 ) {

	let h = Math.imul( ( a * 1000 ) | 0, 374761393 ) ^ Math.imul( b | 0, 668265263 );
	h = Math.imul( h ^ ( h >>> 13 ), 1274126177 );
	return ( ( h ^ ( h >>> 16 ) ) >>> 0 ) / 4294967296;

}
