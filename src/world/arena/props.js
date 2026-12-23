// Uploads the layout, draws it instanced (near to far) and publishes shadow casters and GI proxies.
import * as THREE from 'three/webgpu';
import { STAGE } from '../../core/gpu.js';
import { SOIL } from '../../core/palette.js';
import { buildLayout } from './layout.js';
import code from './props.wgsl?raw';

export const GBUFFER_TARGETS = [ { format: 'rgba8unorm' }, { format: 'rgba16float' }, { format: 'rgba16float' }, { format: 'rgba16float' } ];

const EYE = new THREE.Vector3( 0, 1.6, 9 );

export async function createProps( engine, textures, heightOffSafe ) {

	const { gpu } = engine;
	const { meshes } = buildLayout();
	const draws = [], proxies = [];
	let triangles = 0;

	for ( const [ name, mesh ] of Object.entries( meshes ) ) {

		const list = mesh.instances, n = list.length;
		if ( n === 0 ) continue;
		const dist = ( i ) => EYE.distanceTo( new THREE.Vector3().setFromMatrixPosition( i.matrix ) );
		list.sort( ( a, b ) => dist( a ) - dist( b ) );

		const rows = new Float32Array( n * 12 ), params = new Float32Array( n * 8 );
		const center = new THREE.Vector3(), pos = [];
		list.forEach( ( inst, i ) => {

			const e = inst.matrix.elements;
			rows.set( [ e[ 0 ], e[ 4 ], e[ 8 ], e[ 12 ], e[ 1 ], e[ 5 ], e[ 9 ], e[ 13 ], e[ 2 ], e[ 6 ], e[ 10 ], e[ 14 ] ], i * 12 );
			// last value = object size, which scales the damp foot so pebbles are not swallowed by it
			params.set( [ inst.layer, inst.paint, inst.ground, inst.seed, ...inst.tint, mesh.data.radius * inst.matrix.getMaxScaleOnAxis() ], i * 8 );
			const p = new THREE.Vector3().setFromMatrixPosition( inst.matrix );
			pos.push( { p, r: mesh.data.radius * inst.matrix.getMaxScaleOnAxis() } );
			center.add( p );

		} );
		center.divideScalar( n );

		const d = mesh.data;
		const buffers = {
			positions: gpu.buffer( `arena.${ name }.p`, d.positions, 'storage+vertex' ),
			normals: gpu.buffer( `arena.${ name }.n`, d.normals, 'vertex' ),
			indices: gpu.buffer( `arena.${ name }.i`, d.indices, 'storage+index' ),
			rows: gpu.buffer( `arena.${ name }.x`, rows, 'storage+vertex' ),
			params: gpu.buffer( `arena.${ name }.q`, params, 'vertex' )
		};
		engine.casters.add( {
			name: 'arena.' + name, positions: buffers.positions, indices: buffers.indices, indexCount: d.indices.length,
			instances: buffers.rows, instanceCount: n, instanceRadius: d.radius,
			center, radius: Math.max( ...pos.map( ( o ) => o.p.distanceTo( center ) + o.r ) ), dynamic: false
		} );
		draws.push( { ...buffers, count: d.indices.length, instances: n, near: dist( list[ 0 ] ) } );
		triangles += d.indices.length / 3 * n;

		// GI only needs the masses that bounce light into the fight: large and reasonably near
		list.forEach( ( inst, i ) => {

			const { p, r } = pos[ i ];
			if ( r < 0.45 || p.length() > 48 ) return;
			const albedo = inst.paint > 0.5 ? [ 0.2, 0.075, 0.05 ] : SOIL.rock.map( ( c, k ) => c * inst.tint[ k ] * ( inst.layer === 3 ? 0.9 : 0.8 ) );
			for ( const x of mesh.proxy ) {

				const matrix = inst.matrix.clone().multiply( new THREE.Matrix4().compose( new THREE.Vector3( ...x.c ), new THREE.Quaternion(), new THREE.Vector3( ...x.h ) ) );
				proxies.push( { shape: x.shape, matrix, albedo, key: p.length() - r * 4 } );

			}

			if ( name === 'lantern' ) proxies.push( { shape: 'ellipsoid', matrix: inst.matrix.clone().multiply( new THREE.Matrix4().makeTranslation( 0, 1.4, 0 ).scale( new THREE.Vector3( 0.2, 0.2, 0.2 ) ) ), albedo: [ 0, 0, 0 ], emissive: [ 4, 1.5, 0.35 ], key: - 100 } );

		} );

	}

	// most important first, in case the tracer keeps only so many
	proxies.sort( ( a, b ) => a.key - b.key );
	for ( const { key, ...p } of proxies ) engine.proxies.add( p );
	draws.sort( ( a, b ) => a.near - b.near );

	const consts = Object.entries( { SOIL_ROCK: SOIL.rock, SOIL_ROCKDARK: SOIL.rockDark, SOIL_DUST: SOIL.dust, SOIL_DAMP: SOIL.damp } )
		.map( ( [ k, c ] ) => `const ${ k } = vec3f(${ c.join( ', ' ) });` ).join( '\n' );
	const bgl = gpu.bgl( 'arena.props', [ 'texArray', 'texArray', 'tex' ], STAGE.FRAGMENT );
	const module = gpu.module( 'arena.props', consts + '\n' + code );
	const vb = ( stride, stepMode, ...attrs ) => ( { arrayStride: stride, stepMode, attributes: attrs.map( ( [ shaderLocation, offset ] ) => ( { shaderLocation, offset, format: 'float32x4' } ) ) } );
	const make = ( pom ) => gpu.renderPipeline( 'arena.props', module, [ bgl ], {
		targets: GBUFFER_TARGETS, depth: { write: true, compare: 'less' }, cull: 'back', constants: { POM: pom, TRUE_HEIGHT_OFF: heightOffSafe },
		buffers: [ vb( 16, 'vertex', [ 0, 0 ] ), vb( 16, 'vertex', [ 1, 0 ] ), vb( 48, 'instance', [ 2, 0 ], [ 3, 16 ], [ 4, 32 ] ), vb( 32, 'instance', [ 5, 0 ], [ 6, 16 ] ) ]
	} );
	const [ withPom, noPom ] = await Promise.all( [ make( 1 ), make( 0 ) ] );
	const bg = gpu.bindGroup( 'arena.props', bgl, [ textures.setA, textures.setB, engine.tex.sky ] );

	return {
		triangles,
		draw( pass ) {

			pass.setPipeline( engine.toggles.pom ? withPom : noPom );
			pass.setBindGroup( 1, bg );
			for ( const d of draws ) {

				pass.setVertexBuffer( 0, d.positions ); pass.setVertexBuffer( 1, d.normals ); pass.setVertexBuffer( 2, d.rows ); pass.setVertexBuffer( 3, d.params );
				pass.setIndexBuffer( d.indices, 'uint32' );
				pass.drawIndexed( d.count, d.instances );

			}

		}
	};

}
