// ?gitest: a red/green wall corner, an alcove, pebbles for contact occlusion, a sweeping line light and a glowing capsule.
import * as THREE from 'three/webgpu';
import { vec3 } from 'three/tsl';
import { gbufferMaterial, MAT } from '../../core/gbuffer.js';
import { ENERGY } from '../../core/palette.js';

export function createTestScene( engine ) {

	const add = ( geo, albedo, pos, scale, { shape = 'box', emissive, rot = 0 } = {} ) => {

		const mat = gbufferMaterial( engine, { albedo: vec3( ...albedo ), roughness: 0.9, matId: MAT.ROCK, emissive: emissive ? vec3( ...emissive ) : undefined } );
		const m = new THREE.Mesh( geo, mat );
		m.position.set( ...pos ); m.scale.set( ...scale ); m.rotation.y = rot;
		m.updateMatrixWorld();
		engine.scene.add( m );
		if ( shape ) engine.proxies.add( { shape, matrix: m.matrixWorld.clone(), albedo, emissive } );
		return m;

	};

	const box = new THREE.BoxGeometry( 2, 2, 2 ), ball = new THREE.IcosahedronGeometry( 1, 3 );
	const white = [ 0.75, 0.73, 0.7 ], red = [ 0.7, 0.05, 0.03 ], green = [ 0.06, 0.55, 0.09 ];

	// wall corner on the left: red back wall, green side wall
	add( box, red, [ - 4.6, 1.2, - 2.6 ], [ 1.6, 1.2, 0.18 ] );
	add( box, green, [ - 6.35, 1.2, - 1.4 ], [ 0.18, 1.2, 1.35 ] );
	add( box, white, [ - 4.9, 0.3, - 1.6 ], [ 0.3, 0.3, 0.3 ], { rot: 0.6 } );

	// alcove on the right: three walls and a roof
	add( box, white, [ 4.6, 1.0, - 3.1 ], [ 1.4, 1.0, 0.18 ] );
	add( box, white, [ 3.35, 1.0, - 2.1 ], [ 0.18, 1.0, 1.0 ] );
	add( box, white, [ 5.85, 1.0, - 2.1 ], [ 0.18, 1.0, 1.0 ] );
	add( box, white, [ 4.6, 2.15, - 2.1 ], [ 1.43, 0.18, 1.0 ] );
	add( ball, white, [ 4.6, 0.42, - 2.3 ], [ 0.42, 0.42, 0.42 ], { shape: 'ellipsoid' } );

	// white slab behind the fighters to catch bounce, and pebbles for contact occlusion
	add( box, white, [ 0, 0.55, - 3.2 ], [ 1.3, 0.55, 0.25 ] );
	for ( let i = 0; i < 26; i ++ ) {

		const r = 0.035 + ( ( i * 37 ) % 11 ) * 0.012, x = - 2.6 + ( ( i * 53 ) % 101 ) / 101 * 5.2, z = - 0.5 + ( ( i * 29 ) % 41 ) / 41 * 1.9;
		add( ball, white, [ x, r * 0.7, z ], [ r, r, r ], { shape: null } );

	}

	// glowing capsule: visible mesh plus a GI capsule, no light, so all it does comes from the probes and SSGI
	const caps = engine.capsules.group( 'gitest', 1 );
	const color = ENERGY[ 1 ].main, emit = 9;
	const a = new THREE.Vector3( 1.9, 0.25, - 1.5 ), b = new THREE.Vector3( 2.6, 0.9, - 1.7 );
	const glow = gbufferMaterial( engine, { albedo: vec3( 0 ), emissive: vec3( ...color ).mul( emit ), matId: MAT.UNLIT } );
	const capMesh = new THREE.Mesh( new THREE.CapsuleGeometry( 0.14, a.distanceTo( b ), 6, 16 ), glow );
	capMesh.position.lerpVectors( a, b, 0.5 );
	capMesh.quaternion.setFromUnitVectors( new THREE.Vector3( 0, 1, 0 ), b.clone().sub( a ).normalize() );
	engine.scene.add( capMesh );

	// sweeping line light with a visible tube
	const lineColor = ENERGY[ 0 ].main;
	const tube = new THREE.Mesh( new THREE.CapsuleGeometry( 0.04, 1.6, 4, 12 ), gbufferMaterial( engine, { albedo: vec3( 0 ), emissive: vec3( ...lineColor ).mul( 8 ), matId: MAT.UNLIT } ) );
	tube.rotation.x = Math.PI / 2;
	engine.scene.add( tube );
	const light = engine.lights.add( { pos: new THREE.Vector3(), pos2: new THREE.Vector3(), color: lineColor, intensity: 14, range: 7, size: 0.06 } );

	const test = { light, caps, on: true, capOn: true, time: 0, frozen: null };
	engine.gitest = test;
	engine.addPass( 'sim', 'gi.testScene', () => {

		test.time += engine.time.dt;
		const x = test.frozen ?? - 1.5 + Math.sin( test.time * 0.9 ) * 4.0;
		light.pos.set( x, 0.9, - 2.3 ); light.pos2.set( x, 0.9, - 0.7 );
		light.intensity = test.on ? 14 : 0;
		tube.position.set( x, 0.9, - 1.5 );
		tube.visible = test.on;
		capMesh.visible = test.capOn;
		if ( test.capOn ) caps.set( 0, a, b, 0.14, { owner: 2, emit, color } ); else caps.count = 0;

	} );

}
