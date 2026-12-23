// Jagged caldera rim: three rings of ridge geometry, lowered behind the middle of the fight to leave the sky open there.
import { STAGE } from '../../core/gpu.js';
import { SOIL } from '../../core/palette.js';
import { noise, fbm } from './geom.js';
import code from './far.wgsl?raw';
import { GBUFFER_TARGETS } from './props.js';

// radius, crest height, how much the height varies, depth of the slope toward the camera
const LAYERS = [ { r: 112, h: 7, v: 6, depth: 20, seed: 3 }, { r: 225, h: 19, v: 14, depth: 50, seed: 19 }, { r: 455, h: 48, v: 30, depth: 110, seed: 47 } ];
const SEG = 900, ROWS = 14;

const ridged = ( x, y, z ) => 1 - Math.abs( noise( x, y, z ) ) * 2.6;

function ring( layer, k ) {

	const verts = [], norms = [], idx = [];
	const grid = [];
	for ( let i = 0; i <= SEG; i ++ ) {

		const a = ( i % SEG ) / SEG * Math.PI * 2, s = Math.sin( a ), c = - Math.cos( a ); // a = 0 looks down -Z
		const az = Math.atan2( s, - c );
		// open gap slightly right of centre, toward the sun's side
		const gap = 1 - Math.exp( - ( ( ( az - 0.07 ) / 0.3 ) ** 2 ) ) * ( 0.72 - k * 0.14 );
		const u = s * 7 + layer.seed, w = c * 7;
		// broad mesas and saddles first, then broken teeth along the lip
		const broad = fbm( u * 0.55, w * 0.55, k, 3 );
		const mesa = Math.tanh( broad * 5 ) * 0.55 + broad * 0.5;
		let crest = layer.h + mesa * layer.v + ( ridged( u * 1.9, w * 1.9, k ) - 0.55 ) * layer.v * 0.34 + ( ridged( u * 7, w * 7, k ) - 0.5 ) * layer.v * 0.30 + noise( u * 23, w * 23, k ) * layer.v * 0.20 + noise( u * 55, w * 55, k ) * layer.v * 0.09;
		crest = Math.max( crest * gap, layer.h * 0.12 );
		grid.push( Array.from( { length: ROWS + 1 }, ( _, j ) => {

			const t = j / ROWS;                       // 0 at the foot, 1 on the crest, then over the back
			const front = j < ROWS;
			// cliff bands: the slope climbs in steps
			const q = t * 4, step = ( Math.floor( q ) + Math.min( 1, ( q % 1 ) * 2.2 ) ) / 4;
			const prof = front ? Math.pow( t * 0.35 + step * 0.65, 1.25 ) : 1;
			const spur = fbm( u * 3.2, w * 3.2, t * 3 + k, 3 );
			const r = layer.r - layer.depth * ( 1 - t ) + spur * layer.depth * 0.55 * ( 1 - t * t );
			const y = - 2 + ( crest + 2 ) * prof + fbm( u * 9, w * 9, t * 6, 3 ) * layer.v * 0.16 * t * ( 1 - t ) * 3;
			return [ s * r, y, c * r, t ];

		} ) );

	}

	for ( let i = 0; i <= SEG; i ++ ) for ( let j = 0; j <= ROWS; j ++ ) {

		const p = grid[ i ][ j ];
		const a = grid[ ( i + 1 ) % SEG ][ j ], b = grid[ ( i - 1 + SEG ) % SEG ][ j ], cc = grid[ i ][ Math.min( ROWS, j + 1 ) ], d = grid[ i ][ Math.max( 0, j - 1 ) ];
		const ux = a[ 0 ] - b[ 0 ], uy = a[ 1 ] - b[ 1 ], uz = a[ 2 ] - b[ 2 ], vx = cc[ 0 ] - d[ 0 ], vy = cc[ 1 ] - d[ 1 ], vz = cc[ 2 ] - d[ 2 ];
		let n = [ uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx ];
		// face the arena
		if ( n[ 0 ] * p[ 0 ] + n[ 2 ] * p[ 2 ] > 0 ) n = n.map( ( v ) => - v );
		const l = Math.hypot( ...n ) || 1;
		verts.push( ...p ); norms.push( n[ 0 ] / l, n[ 1 ] / l, n[ 2 ] / l, k );

	}

	for ( let i = 0; i < SEG; i ++ ) for ( let j = 0; j < ROWS; j ++ ) {

		const a = i * ( ROWS + 1 ) + j, b = a + ROWS + 1;
		idx.push( a, b, a + 1, b, b + 1, a + 1 );

	}

	return { verts, norms, idx };

}

// the smoking vent: a truncated cone with gullies, standing between the second and third rim
function vent() {

	const verts = [], norms = [], idx = [], S = 96, R = 12;
	const at = ( i, j ) => {

		const a = ( i % S ) / S * Math.PI * 2, t = j / R;
		const rough = 1 + fbm( Math.cos( a ) * 5, Math.sin( a ) * 5, t * 3, 3 ) * 0.5;
		const r = ( 8 + ( 1 - t ) ** 1.7 * 66 ) * rough;
		return [ 62 + Math.cos( a ) * r, - 2 + t * 34 + fbm( Math.cos( a ) * 11, Math.sin( a ) * 11, t * 5, 2 ) * 4 * t, - 300 + Math.sin( a ) * r, t ];

	};

	for ( let j = 0; j <= R; j ++ ) for ( let i = 0; i <= S; i ++ ) {

		const p = at( i, j ), a = ( i % S ) / S * Math.PI * 2;
		const slope = 0.75, l = Math.hypot( 1, slope );
		verts.push( ...p ); norms.push( Math.cos( a ) / l, slope / l, Math.sin( a ) / l, 1 );

	}

	for ( let j = 0; j < R; j ++ ) for ( let i = 0; i < S; i ++ ) {

		const a = j * ( S + 1 ) + i, b = a + S + 1;
		idx.push( a, b, a + 1, a + 1, b, b + 1 );

	}

	return { verts, norms, idx };

}

export async function createFar( engine ) {

	const { gpu } = engine;
	const parts = [ ring( LAYERS[ 0 ], 0 ), ring( LAYERS[ 1 ], 1 ), vent(), ring( LAYERS[ 2 ], 2 ) ];
	const meshes = parts.map( ( m, i ) => ( {
		p: gpu.buffer( 'arena.far.p' + i, new Float32Array( m.verts ), 'vertex' ),
		n: gpu.buffer( 'arena.far.n' + i, new Float32Array( m.norms ), 'vertex' ),
		i: gpu.buffer( 'arena.far.i' + i, new Uint32Array( m.idx ), 'index' ),
		count: m.idx.length
	} ) );

	const consts = `const SOIL_ROCK = vec3f(${ SOIL.rock.join( ', ' ) });\nconst SOIL_ROCKDARK = vec3f(${ SOIL.rockDark.join( ', ' ) });\n`;
	const module = gpu.module( 'arena.far', consts + code );
	const bgl = gpu.bgl( 'arena.far', [ 'tex' ], STAGE.FRAGMENT );
	const buf = ( loc ) => ( { arrayStride: 16, attributes: [ { shaderLocation: loc, offset: 0, format: 'float32x4' } ] } );
	const [ pipe, smoke ] = await Promise.all( [
		gpu.renderPipeline( 'arena.far', module, [ bgl ], { targets: GBUFFER_TARGETS, depth: { write: true, compare: 'less' }, buffers: [ buf( 0 ), buf( 1 ) ] } ),
		gpu.renderPipeline( 'arena.smoke', module, [ bgl ], { vs: 'smokeVS', fs: 'smokeFS', topology: 'triangle-strip', targets: [ { format: 'rgba16float', blend: 'premul' } ], depth: { write: false, compare: 'less-equal' } } )
	] );
	const bg = gpu.bindGroup( 'arena.far', bgl, [ engine.tex.sky ] );
	engine.addPass( 'backdrop', 'arena.smoke', ( p ) => { p.setPipeline( smoke ); p.setBindGroup( 1, bg ); p.draw( 4 ); }, 1 );

	return {
		draw( pass ) {

			pass.setPipeline( pipe );
			pass.setBindGroup( 1, bg );
			for ( const m of meshes ) {

				pass.setVertexBuffer( 0, m.p ); pass.setVertexBuffer( 1, m.n ); pass.setIndexBuffer( m.i, 'uint32' );
				pass.drawIndexed( m.count );

			}

		}
	};

}
