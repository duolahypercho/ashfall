// REFERENCE PATTERNS. Load with ?example. Every interop path a module needs, in its smallest working form. Copy from here.
import * as THREE from 'three/webgpu';
import { Fn, vec2, vec3, vec4, float, storage, instanceIndex, positionLocal, normalLocal, texture, screenUV, screenCoordinate, positionView, uv, varying, smoothstep, sin, mix, cross, dot, normalWorld, cameraPosition, positionWorld } from 'three/tsl';
import { gbufferMaterial, MAT } from '../core/gbuffer.js';
import { STAGE } from '../core/gpu.js';

export async function createExample( engine ) {

	const { gpu } = engine, N = 4096;

	// 1. A storage buffer that raw WGSL writes and both TSL and raw pipelines read. Always vec4 or scalar items, never vec3.
	const pos = engine.sharedBuffer( 'ex.pos', 4, N );       // xyz position, w size
	const vel = engine.sharedBuffer( 'ex.vel', 4, N );
	const prev = engine.sharedBuffer( 'ex.prev', 4, N );     // last frame's position, for motion vectors

	// 2. A compute pass in the 'sim' phase. Group 0 is bound for you; your groups start at 1.
	const params = gpu.buffer( 'ex.params', 16, 'uniform' );
	const bgl = gpu.bgl( 'ex.sim', [ 'uniform', 'rw', 'rw', 'rw' ] );
	const sim = await gpu.computePipeline( 'ex.sim', /* wgsl */`
#include <frame>
#include <common>
struct Params { count : u32, reset : u32, a : f32, b : f32 };
@group(1) @binding(0) var<uniform> P : Params;
@group(1) @binding(1) var<storage, read_write> pos : array<vec4f>;
@group(1) @binding(2) var<storage, read_write> vel : array<vec4f>;
@group(1) @binding(3) var<storage, read_write> prev : array<vec4f>;
@compute @workgroup_size(64) fn main(@builtin(global_invocation_id) id : vec3u) {
  let i = id.x; if (i >= P.count) { return; }
  let dt = frame.time.y;
  prev[i] = pos[i];
  if (P.reset == 1u || pos[i].y < -5.0) {
    let r = hash33(vec3i(i32(i), i32(frame.counts.z), 7)); let q = hash33(vec3i(i32(i), i32(frame.counts.z), 9));
    pos[i] = vec4f((r.x - 0.5) * 3.0, 0.5 + r.y * 2.0, (r.z - 0.5) * 3.0, 0.012 + 0.03 * q.x);
    vel[i] = vec4f((q.xyz - 0.5) * vec3f(4.0, 6.0, 4.0) + vec3f(0.0, 3.0, 0.0), 0.0);
    prev[i] = pos[i]; return;
  }
  var p = pos[i].xyz; var v = vel[i].xyz;
  v.y -= 9.81 * dt; p += v * dt;
  let h = heightAt(p.xz) + pos[i].w;                       // ground collision against the published heightfield
  if (p.y < h) { let n = heightNormal(p.xz); p.y = h; let vn = dot(v, n); if (vn < 0.0) { v -= n * vn * 1.35; v *= 0.7; } }
  for (var c = 0u; c < frame.counts.y; c++) {              // collision with body parts
    let k = capsules[c]; let q = closestOnSegment(p, k.a, k.b); let d = p - q; let l = length(d); let r = k.r + pos[i].w;
    if (l < r && l > 1e-4) { p = q + d / l * r; v = mix(v, k.va, 0.6) + d / l * 1.5; }
  }
  pos[i] = vec4f(p, pos[i].w); vel[i] = vec4f(v, 0.0);
}`, [ bgl ] );
	const bg = gpu.bindGroup( 'ex.sim', bgl, [ params, pos.gpu, vel.gpu, prev.gpu ] );
	let reset = 1;
	engine.addPass( 'sim', 'ex.sim', ( g ) => {

		g.write( params, new Uint32Array( [ N, reset, 0, 0 ] ) ); reset = 0;
		g.compute( 'ex.sim', ( p ) => { p.setPipeline( sim ); p.setBindGroup( 1, bg ); p.dispatchWorkgroups( Math.ceil( N / 64 ) ); } );

	} );

	// 3. Opaque instances through three.js + TSL into the G-buffer, with correct motion vectors.
	const P = storage( pos.attr, 'vec4', N ).toReadOnly().element( instanceIndex ), Q = storage( prev.attr, 'vec4', N ).toReadOnly().element( instanceIndex );
	const world = positionLocal.mul( P.w ).add( P.xyz ), worldPrev = positionLocal.mul( P.w ).add( Q.xyz );
	const mat = gbufferMaterial( engine, { name: 'ex.grain', positionNode: world, worldPos: world, prevWorldPos: worldPrev, normal: varying( normalLocal ), albedo: vec3( 0.32, 0.2, 0.12 ), roughness: 0.9, matId: MAT.DEBRIS } );
	const grains = new THREE.InstancedMesh( new THREE.IcosahedronGeometry( 1, 1 ), mat, N );
	grains.frustumCulled = false;
	engine.scene.add( grains );

	// 4. Additive HDR mesh in fxScene (TSL). Depth test works; depthWrite must be false. Soft fade reads engine.three.linDepth.
	const fx = new THREE.MeshBasicNodeMaterial( { transparent: true, depthWrite: false, blending: THREE.AdditiveBlending, side: THREE.DoubleSide } );
	const sceneZ = texture( engine.three.linDepth, screenUV ).r, fragZ = positionView.z.negate();
	const soft = smoothstep( 0, 0.25, sceneZ.sub( fragZ ) );
	const fres = normalWorld.dot( cameraPosition.sub( positionWorld ).normalize() ).abs().oneMinus().pow( 2.5 );
	fx.colorNode = vec3( 0.2, 0.75, 1.0 ).mul( fres.mul( 9 ).add( 0.05 ) ).mul( soft );
	const orb = new THREE.Mesh( new THREE.SphereGeometry( 0.35, 48, 32 ), fx );
	orb.position.set( 0, 1.4, 0.4 );
	engine.fxScene.add( orb );

	// 5. Screen-space refraction in distortScene: rg = uv offset, b = chroma split. Additive.
	const ds = new THREE.MeshBasicNodeMaterial( { transparent: true, depthWrite: false, depthTest: false, blending: THREE.AdditiveBlending } );
	const c = uv().sub( 0.5 ), r = c.length(), ring = smoothstep( 0.5, 0.42, r ).mul( smoothstep( 0.3, 0.42, r ) );
	ds.colorNode = vec3( c.normalize().mul( ring ).mul( 0.03 ), 0 );
	const dm = new THREE.Mesh( new THREE.PlaneGeometry( 2.4, 2.4 ), ds );
	dm.position.set( 0, 1.4, 0.8 );
	engine.distortScene.add( dm );

	// 6. Raw additive billboards in the 'transparent' phase (open render pass, depth read-only, hdr target rgba16float).
	const rbgl = gpu.bgl( 'ex.draw', [ 'read', 'read', 'ftex' ], STAGE.VERTEX | STAGE.FRAGMENT );
	const rp = await gpu.renderPipeline( 'ex.draw', /* wgsl */`
#include <frame>
#include <common>
@group(1) @binding(0) var<storage, read> pos : array<vec4f>;
@group(1) @binding(1) var<storage, read> vel : array<vec4f>;
@group(1) @binding(2) var linTex : texture_2d<f32>;
struct O { @builtin(position) p : vec4f, @location(0) uv : vec2f, @location(1) z : f32 };
@vertex fn vs(@builtin(vertex_index) vi : u32, @builtin(instance_index) ii : u32) -> O {
  let q = vec2f(f32(vi & 1u), f32((vi >> 1u) & 1u)) * 2.0 - 1.0;            // triangle-strip quad
  let c = pos[ii * 16u].xyz; let v = vel[ii * 16u].xyz;
  let dir = normalize(v + vec3f(0.0, 1e-3, 0.0)); let side = normalize(cross(dir, frame.camPos.xyz - c));
  let w = c + side * q.x * 0.02 + dir * q.y * (0.03 + 0.03 * length(v));     // velocity-stretched spark
  var o : O; o.p = frame.viewProj * vec4f(w, 1.0); o.uv = q; o.z = o.p.w; return o;
}
@fragment fn fs(i : O) -> @location(0) vec4f {
  let sceneZ = textureLoad(linTex, vec2i(i.p.xy), 0).r;
  let a = sat(1.0 - length(i.uv)) * sat((sceneZ - i.z) * 8.0);
  return vec4f(vec3f(5.0, 1.6, 0.35) * a * a, 0.0);
}`, [ rbgl ], { targets: [ { format: 'rgba16float', blend: 'add' } ], depth: { write: false, compare: 'less-equal' }, topology: 'triangle-strip' } );
	let rbg;
	engine.onResize( () => { rbg = gpu.bindGroup( 'ex.draw', rbgl, [ pos.gpu, vel.gpu, engine.tex.linDepth ] ); } );   // anything touching screen textures is rebuilt on resize
	engine.addPass( 'transparent', 'ex.sparks', ( pass ) => { pass.setPipeline( rp ); pass.setBindGroup( 1, rbg ); pass.draw( 4, N / 16 ); } );

	// 7. A dynamic light. It reaches the lighting pass, the toon characters and the GI probes.
	engine.lights.add( { pos: orb.position, color: [ 0.2, 0.75, 1.0 ], intensity: 22, range: 7, size: 0.35, flicker: 0.2 } );

	return { update() {} };

}
