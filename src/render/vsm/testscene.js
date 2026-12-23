// ?vsmtest: casters that exercise every path of the shadow map, standing in the real terrain.
// Static meshes (box, sphere, thin poles), static instances (stones), a moving mesh and moving instances.
import * as THREE from 'three/webgpu';
import { vec3 } from 'three/tsl';
import { gbufferMaterial, MAT } from '../../core/gbuffer.js';
import { baseHeight } from '../../core/terrain.js';

export function createTestScene( engine ) {

	const { gpu } = engine;
	const mat = ( r, g, b ) => gbufferMaterial( engine, { albedo: vec3( r, g, b ), roughness: 0.8, matId: MAT.ROCK } );
	const stone = mat( 0.32, 0.26, 0.22 ), wood = mat( 0.28, 0.12, 0.08 ), pale = mat( 0.45, 0.4, 0.34 );

	function buffers( geo ) {

		const p = geo.attributes.position, v = new Float32Array( p.count * 4 );
		for ( let i = 0; i < p.count; i ++ ) v.set( [ p.getX( i ), p.getY( i ), p.getZ( i ), 1 ], i * 4 );
		const idx = geo.index ? new Uint32Array( geo.index.array ) : Uint32Array.from( { length: p.count }, ( _, i ) => i );
		geo.computeBoundingSphere();
		return { positions: gpu.buffer( 'vsm.test.v', v ), indices: gpu.buffer( 'vsm.test.i', idx, 'index' ), indexCount: idx.length, radius: geo.boundingSphere.radius };

	}

	function add( geo, material, x, y, z, { ry = 0, dynamic = false, name = 'test' } = {} ) {

		const mesh = new THREE.Mesh( geo, material );
		mesh.position.set( x, y + baseHeight( x, z ), z ); mesh.rotation.y = ry;
		mesh.updateMatrixWorld();
		engine.scene.add( mesh );
		const b = buffers( geo );
		const caster = engine.casters.add( { name, ...b, matrix: mesh.matrixWorld, center: mesh.position, dynamic } );
		return { mesh, caster };

	}

	add( new THREE.BoxGeometry( 0.7, 1.3, 0.7 ), stone, - 3.1, 0.62, - 1.2, { ry: 0.5 } );
	add( new THREE.BoxGeometry( 1.6, 0.45, 0.6 ), pale, 2.6, 0.2, - 1.9, { ry: - 0.3 } );
	add( new THREE.SphereGeometry( 0.45, 48, 32 ), pale, 1.1, 0.75, - 1.0 );                  // floating: soft penumbra
	for ( const [ x, z ] of [ [ - 1.9, - 0.6 ], [ - 0.4, - 1.7 ], [ 3.6, - 0.4 ] ] ) add( new THREE.CylinderGeometry( 0.035, 0.035, 2.6, 10 ), wood, x, 1.28, z );
	// a small torii: two pillars and two beams
	for ( const x of [ 4.6, 6.8 ] ) add( new THREE.CylinderGeometry( 0.13, 0.16, 3.2, 14 ), wood, x, 1.55, - 3 );
	add( new THREE.BoxGeometry( 3.2, 0.2, 0.26 ), wood, 5.7, 3.15 - baseHeight( 5.7, - 3 ) + baseHeight( 4.6, - 3 ), - 3 );
	add( new THREE.BoxGeometry( 2.6, 0.12, 0.18 ), wood, 5.7, 2.62, - 3 );
	for ( const [ x, z, h, w ] of [ [ - 7, - 6, 4.5, 1.1 ], [ 9, - 7, 6, 1.4 ], [ - 2, - 10, 3.5, 2 ] ] ) add( new THREE.BoxGeometry( w, h, w ), stone, x, h / 2 - 0.2, z, { ry: x } );

	// instanced: 3 rows of a 3x4 matrix per instance
	const rows = ( m, data, i ) => { const e = m.elements; data.set( [ e[ 0 ], e[ 4 ], e[ 8 ], e[ 12 ], e[ 1 ], e[ 5 ], e[ 9 ], e[ 13 ], e[ 2 ], e[ 6 ], e[ 10 ], e[ 14 ] ], i * 12 ); };
	const m = new THREE.Matrix4(), q = new THREE.Quaternion(), s = new THREE.Vector3(), p = new THREE.Vector3(), eu = new THREE.Euler();

	function instanced( geo, material, count, dynamic, place ) {

		const mesh = new THREE.InstancedMesh( geo, material, count ), data = new Float32Array( count * 12 ), b = buffers( geo );
		mesh.frustumCulled = false;
		const instances = gpu.buffer( 'vsm.test.inst', data.byteLength );
		const update = ( t ) => {

			for ( let i = 0; i < count; i ++ ) { place( i, t, p, q, s ); m.compose( p, q, s ); mesh.setMatrixAt( i, m ); rows( m, data, i ); }
			mesh.instanceMatrix.needsUpdate = true;
			gpu.write( instances, data );

		};

		update( 0 );
		engine.scene.add( mesh );
		engine.casters.add( { name: 'test.inst', positions: b.positions, indices: b.indices, indexCount: b.indexCount, instances, instanceCount: () => count, instanceRadius: b.radius, center: new THREE.Vector3(), radius: 14, dynamic } );
		return update;

	}

	const rnd = ( i, k ) => { const v = Math.sin( i * 91.7 + k * 17.3 ) * 43758.5453; return v - Math.floor( v ); };
	instanced( new THREE.DodecahedronGeometry( 1, 0 ), stone, 260, false, ( i, t, p, q, s ) => {

		const x = ( rnd( i, 1 ) - 0.5 ) * 20, z = ( rnd( i, 2 ) - 0.62 ) * 9, k = 0.025 + rnd( i, 3 ) ** 3 * 0.16;
		p.set( x, baseHeight( x, z ) + k * 0.6, z ); q.setFromEuler( eu.set( rnd( i, 4 ) * 6, rnd( i, 5 ) * 6, 0 ) ); s.setScalar( k );

	} );
	const orbit = instanced( new THREE.BoxGeometry( 1, 1, 1 ), pale, 24, true, ( i, t, p, q, s ) => {

		const a = i / 24 * Math.PI * 2 + t * 0.7;
		p.set( - 4.8 + Math.cos( a ) * 1.3, 0.7 + Math.sin( a * 3 + t ) * 0.35, 0.4 + Math.sin( a ) * 0.9 );
		q.setFromEuler( eu.set( a, a * 2, 0 ) ); s.setScalar( 0.11 );

	} );
	const knot = add( new THREE.TorusKnotGeometry( 0.28, 0.08, 96, 12 ), pale, 0.2, 1.7, - 0.2, { dynamic: true, name: 'test.knot' } );

	// the stand-in fighters do not register casters (the real ones do), so do it for them here
	const limbs = [];
	for ( const view of engine.ctx?.fighters?.views ?? [] ) for ( const limb of view.meshes ?? [] ) {

		const b = buffers( limb.geometry ), center = new THREE.Vector3();
		engine.casters.add( { name: 'test.limb', ...b, matrix: limb.matrix, center, radius: 0.6, dynamic: true } );
		limbs.push( { limb, center } );

	}

	engine.addPass( 'sim', 'vsm.test', () => {

		const t = engine.time.game;
		for ( const l of limbs ) l.center.setFromMatrixPosition( l.limb.matrix );
		orbit( t );
		knot.mesh.position.set( Math.sin( t * 0.9 ) * 2.4, 1.9 + Math.sin( t * 1.7 ) * 0.3, - 0.5 );
		knot.mesh.rotation.set( t, t * 0.6, 0 );
		knot.mesh.updateMatrixWorld();

	} );

}
