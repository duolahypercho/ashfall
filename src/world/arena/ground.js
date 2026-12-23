// One static non-uniform grid: 4 cm cells in the fight lane, growing coarser out to the caldera wall.
// Split into chunks so off-screen ground costs nothing and the rest draws near to far.
import * as THREE from 'three/webgpu';
import { STAGE } from '../../core/gpu.js';
import { SOIL } from '../../core/palette.js';
import code from './ground.wgsl?raw';
import { GBUFFER_TARGETS } from './props.js';

// Coordinates along one axis: `bands` are [end, cell] pairs walked outward from the start.
function axis( start, bands ) {

	const out = [ start ];
	let v = start;
	for ( const [ end, cell, grow = 1 ] of bands ) {

		let c = cell;
		while ( v < end - 1e-6 ) {

			const step = Math.min( c, end - v );
			v += end - v - step < c * 0.35 ? end - v : step;
			out.push( v );
			c *= grow;

		}

	}

	return out;

}

const mirrorStart = ( bands, start ) => axis( start, bands ).map( ( v ) => - v ).reverse();

export async function createGround( engine, textures, heightOffSafe ) {

	const { gpu } = engine;
	// x: symmetric. z: from the far wall toward and past the camera.
	const xr = axis( 14, [ [ 24, 0.18 ], [ 40, 0.4, 1.04 ], [ 135, 1.0, 1.06 ] ] );
	const xl = mirrorStart( [ [ 24, 0.18 ], [ 40, 0.4, 1.04 ], [ 135, 1.0, 1.06 ] ], 14 );
	const xc = axis( - 14, [ [ 14, 0.045 ] ] );
	const xs = [ ...xl.slice( 0, - 1 ), ...xc, ...xr.slice( 1 ) ];
	const zFar = mirrorStart( [ [ 16, 0.11 ], [ 24, 0.18 ], [ 40, 0.4, 1.04 ], [ 135, 1.0, 1.06 ] ], 4 );
	const zs = [ ...zFar.slice( 0, - 1 ), ...axis( - 4, [ [ 6, 0.045 ], [ 12, 0.11 ], [ 24, 0.2 ], [ 60, 0.6, 1.08 ] ] ) ];

	const nx = xs.length, nz = zs.length;
	const verts = new Float32Array( nx * nz * 2 );
	for ( let j = 0; j < nz; j ++ ) for ( let i = 0; i < nx; i ++ ) { verts[ ( j * nx + i ) * 2 ] = xs[ i ]; verts[ ( j * nx + i ) * 2 + 1 ] = zs[ j ]; }

	const CH = 48, chunks = [], indices = new Uint32Array( ( nx - 1 ) * ( nz - 1 ) * 6 );
	let k = 0;
	for ( let cj = 0; cj < nz - 1; cj += CH ) for ( let ci = 0; ci < nx - 1; ci += CH ) {

		const i1 = Math.min( ci + CH, nx - 1 ), j1 = Math.min( cj + CH, nz - 1 ), first = k;
		for ( let j = cj; j < j1; j ++ ) for ( let i = ci; i < i1; i ++ ) {

			const a = j * nx + i, b = a + 1, c = a + nx, d = c + 1;
			indices.set( [ a, c, b, b, c, d ], k ); k += 6;

		}

		const box = new THREE.Box3( new THREE.Vector3( xs[ ci ], - 3, zs[ cj ] ), new THREE.Vector3( xs[ i1 ], 9, zs[ j1 ] ) );
		chunks.push( { first, count: k - first, box, center: box.getCenter( new THREE.Vector3() ), d: 0 } );

	}

	const vbuf = gpu.buffer( 'arena.ground.v', verts, 'vertex' );
	const ibuf = gpu.buffer( 'arena.ground.i', indices, 'index' );

	const consts = Object.entries( { SOIL_DRY: SOIL.dry, SOIL_LIGHT: SOIL.dryLight, SOIL_DAMP: SOIL.damp, SOIL_DUST: SOIL.dust, SOIL_ROCKDARK: SOIL.rockDark } )
		.map( ( [ n, c ] ) => `const ${ n } = vec3f(${ c.join( ', ' ) });` ).join( '\n' );
	const bgl = gpu.bgl( 'arena.ground', [ 'texArray', 'texArray', 'tex' ], STAGE.FRAGMENT );
	const module = gpu.module( 'arena.ground', consts + '\n' + code );
	const make = ( pom ) => gpu.renderPipeline( 'arena.ground', module, [ bgl ], {
		targets: GBUFFER_TARGETS, depth: { write: true, compare: 'less' }, cull: 'back', constants: { POM: pom, TRUE_HEIGHT_OFF: heightOffSafe },
		buffers: [ { arrayStride: 8, attributes: [ { shaderLocation: 0, offset: 0, format: 'float32x2' } ] } ]
	} );
	const [ withPom, noPom ] = await Promise.all( [ make( 1 ), make( 0 ) ] );
	const bg = gpu.bindGroup( 'arena.ground', bgl, [ textures.setA, textures.setB, engine.tex.sky ] );

	const frustum = new THREE.Frustum(), m = new THREE.Matrix4(), list = [];

	return {
		triangles: indices.length / 3,
		draw( pass ) {

			const cam = engine.camera;
			frustum.setFromProjectionMatrix( m.multiplyMatrices( cam.projectionMatrix, cam.matrixWorldInverse ), cam.coordinateSystem );
			list.length = 0;
			for ( const c of chunks ) if ( frustum.intersectsBox( c.box ) ) { c.d = c.center.distanceToSquared( cam.position ); list.push( c ); }
			list.sort( ( a, b ) => a.d - b.d );
			pass.setPipeline( engine.toggles.pom ? withPom : noPom );
			pass.setBindGroup( 1, bg );
			pass.setVertexBuffer( 0, vbuf );
			pass.setIndexBuffer( ibuf, 'uint32' );
			for ( const c of list ) pass.drawIndexed( c.count, 1, c.first );

		}
	};

}
