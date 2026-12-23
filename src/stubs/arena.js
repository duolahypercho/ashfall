// Stand-in arena: flat soil that follows the published heightfield, a few rocks, and a plain sky pass.
import * as THREE from 'three/webgpu';
import { Fn, vec2, vec3, float, texture, positionLocal, positionWorld, mx_noise_float, mix, varying, normalize, smoothstep } from 'three/tsl';
import { gbufferMaterial, MAT } from '../core/gbuffer.js';
import { STAGE } from '../core/gpu.js';

export async function createArena( engine ) {

	const { gpu } = engine, { height } = engine.three;
	const f = engine.field;
	const hAt = ( xz ) => texture( height, xz.sub( vec2( f.originX, f.originZ ) ).div( f.size ) ).level( 0 );

	const geo = new THREE.PlaneGeometry( f.size, f.size, 384, 384 ).rotateX( - Math.PI / 2 );
	const pos = positionLocal.add( vec3( 0, hAt( positionLocal.xz ).r, 0 ) );
	const e = f.size / f.res;
	const nrm = Fn( () => {

		const p = positionWorld.xz;
		const l = hAt( p.sub( vec2( e, 0 ) ) ).r, r = hAt( p.add( vec2( e, 0 ) ) ).r, d = hAt( p.sub( vec2( 0, e ) ) ).r, u = hAt( p.add( vec2( 0, e ) ) ).r;
		return normalize( vec3( l.sub( r ), e * 2, d.sub( u ) ) );

	} )();
	const n1 = mx_noise_float( positionWorld.xz.mul( 1.7 ) ), n2 = mx_noise_float( positionWorld.xz.mul( 9 ) );
	const soil = mix( vec3( 0.23, 0.14, 0.085 ), vec3( 0.36, 0.23, 0.14 ), smoothstep( - 0.6, 0.6, n1.add( n2.mul( 0.4 ) ) ) );
	const field = hAt( positionWorld.xz );
	const ground = new THREE.Mesh( geo, gbufferMaterial( engine, {
		name: 'stubGround', positionNode: pos, normal: nrm, albedo: mix( soil, vec3( 0.09, 0.055, 0.035 ), field.b.mul( 0.8 ).add( field.g.mul( 0.25 ) ) ),
		roughness: 0.92, matId: MAT.GROUND, emissive: vec3( 1, 0.28, 0.06 ).mul( field.a.mul( field.a ) ).mul( 6 )
	} ) );
	ground.frustumCulled = false;
	engine.scene.add( ground );

	const far = new THREE.Mesh( new THREE.RingGeometry( f.size * 0.7, 900, 64, 1 ).rotateX( - Math.PI / 2 ).translate( 0, - 0.25, 0 ), gbufferMaterial( engine, { albedo: vec3( 0.26, 0.16, 0.1 ), roughness: 0.95, matId: MAT.GROUND } ) );
	engine.scene.add( far );

	const rockMat = gbufferMaterial( engine, { name: 'stubRock', albedo: vec3( 0.3, 0.24, 0.2 ), roughness: 0.85, matId: MAT.ROCK } );
	const rockGeo = new THREE.IcosahedronGeometry( 1, 3 );
	for ( const [ x, z, s ] of [ [ - 7, - 5, 1.6 ], [ - 4, - 8, 2.4 ], [ 5, - 7, 2.0 ], [ 9, - 4, 1.4 ], [ 1, - 11, 3.2 ], [ 12, - 9, 3 ], [ - 12, - 9, 3.4 ] ] ) {

		const m = new THREE.Mesh( rockGeo, rockMat );
		m.position.set( x, s * 0.35, z ); m.scale.set( s, s * 0.85, s * 0.9 ); m.rotation.y = x * 3.1;
		m.updateMatrixWorld();
		engine.scene.add( m );
		engine.proxies.add( { shape: 'ellipsoid', matrix: m.matrixWorld.clone(), albedo: [ 0.3, 0.24, 0.2 ] } );

	}

	// sky: fullscreen triangle at the far plane, drawn only where nothing was drawn
	const bgl = gpu.bgl( 'sky.stub', [ 'tex' ], STAGE.FRAGMENT );
	const pipe = await gpu.renderPipeline( 'sky.stub', /* wgsl */`
#include <frame>
#include <common>
#include <sky>
@group(1) @binding(0) var skyTex : texture_2d<f32>;
struct O { @builtin(position) p : vec4f, @location(0) uv : vec2f };
@vertex fn vs(@builtin(vertex_index) i : u32) -> O { var o : O; o.p = fsTriangle(i); o.p.z = 1.0; o.uv = vec2f(o.p.x * 0.5 + 0.5, 0.5 - o.p.y * 0.5); return o; }
@fragment fn fs(i : O) -> @location(0) vec4f { return vec4f(skySample(skyTex, normalize(worldFromDepth(i.uv, 1.0) - frame.camPos.xyz), 0.0), 1.0); }
`, [ bgl ], { targets: [ { format: 'rgba16float' } ], depth: { write: false, compare: 'equal' } } );
	const bg = gpu.bindGroup( 'sky.stub', bgl, [ engine.tex.sky ] );
	engine.addPass( 'backdrop', 'sky', ( p ) => { p.setPipeline( pipe ); p.setBindGroup( 1, bg ); p.draw( 3 ); }, 0 );

	return { ground, update() {} };

}
