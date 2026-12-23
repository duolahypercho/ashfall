// Sunset sky: raymarched once at load into a 4096x2048 equirect, then prefiltered into engine.tex.sky for lighting.
import { STAGE } from '../../core/gpu.js';
import bakeCode from './sky.wgsl?raw';
import drawCode from './skydraw.wgsl?raw';

const W = 4096, H = 2048, TILE = 512, NOISE = 128;

const NOISE3D = /* wgsl */`
#include <common>
@group(1) @binding(0) var dst : texture_storage_3d<rgba8unorm, write>;
fn rnd(c : vec3i, n : i32, s : i32) -> vec3f { return hash33(((c % n) + n) % n + vec3i(s * 131)); }
fn value(p : vec3f, n : i32, s : i32) -> f32 {
  let q = p * f32(n); let i = vec3i(floor(q)); let f = fract(q); let u = f * f * (3.0 - 2.0 * f);
  let a = mix(rnd(i, n, s).x, rnd(i + vec3i(1, 0, 0), n, s).x, u.x); let b = mix(rnd(i + vec3i(0, 1, 0), n, s).x, rnd(i + vec3i(1, 1, 0), n, s).x, u.x);
  let c = mix(rnd(i + vec3i(0, 0, 1), n, s).x, rnd(i + vec3i(1, 0, 1), n, s).x, u.x); let d = mix(rnd(i + vec3i(0, 1, 1), n, s).x, rnd(i + vec3i(1, 1, 1), n, s).x, u.x);
  return mix(mix(a, b, u.y), mix(c, d, u.y), u.z);
}
fn worley(p : vec3f, n : i32, s : i32) -> f32 {
  let q = p * f32(n); let i = vec3i(floor(q)); let f = fract(q); var m = 1.0;
  for (var z = -1; z <= 1; z++) { for (var y = -1; y <= 1; y++) { for (var x = -1; x <= 1; x++) {
    let g = vec3i(x, y, z); let r = vec3f(g) + rnd(i + g, n, s) - f; m = min(m, dot(r, r));
  } } }
  return 1.0 - sqrt(m);
}
@compute @workgroup_size(4, 4, 4) fn main(@builtin(global_invocation_id) id : vec3u) {
  let p = (vec3f(id) + 0.5) / f32(textureDimensions(dst).x);
  let fbm = value(p, 4, 1) * 0.5 + value(p, 8, 2) * 0.27 + value(p, 16, 3) * 0.15 + value(p, 32, 4) * 0.08;
  let bill = worley(p, 4, 5) * 0.6 + worley(p, 9, 6) * 0.28 + worley(p, 18, 7) * 0.12;
  let fine = value(p, 32, 8) * 0.55 + value(p, 64, 9) * 0.45;
  textureStore(dst, id, vec4f(fbm, bill, fine, 1.0));
}`;

// mip 0: box downsample of the bake with bright texels clamped, then a progressive gaussian cone filter on the sphere
const FILTER = /* wgsl */`
#include <frame>
#include <common>
#include <sky>
struct P { sigma : f32, mode : f32, a : f32, b : f32 };
@group(1) @binding(0) var<uniform> p : P;
@group(1) @binding(1) var src : texture_2d<f32>;
@group(1) @binding(2) var dst : texture_storage_2d<rgba16float, write>;
@compute @workgroup_size(8, 8) fn main(@builtin(global_invocation_id) id : vec3u) {
  let size = textureDimensions(dst);
  if (any(id.xy >= size)) { return; }
  let uv = (vec2f(id.xy) + 0.5) / vec2f(size);
  var sum = vec3f(0.0); var wsum = 0.0;
  if (p.mode < 0.5) {
    let k = textureDimensions(src).x / size.x;
    for (var y = 0u; y < k; y++) { for (var x = 0u; x < k; x++) { sum += min(textureLoad(src, id.xy * k + vec2u(x, y), 0).rgb, vec3f(9.0)); wsum += 1.0; } }
    // a soft stand-in for the sun disc, kept low enough not to sparkle in glossy reflections
    let d = skyDir(uv);
    sum += wsum * vec3f(7.0, 4.4, 2.4) * smoothstep(0.99955, 0.99992, dot(d, frame.sunDir.xyz));
  } else {
    let d = skyDir(uv);
    let basis = basisFromNormal(d);
    for (var i = 0; i < 64; i++) {
      let r = sqrt((f32(i) + 0.5) / 64.0) * p.sigma * 2.0;
      let a = f32(i) * 2.39996323;
      let dir = normalize(basis * vec3f(sin(r) * cos(a), sin(r) * sin(a), cos(r)));
      let w = exp(-0.5 * sq(r / p.sigma));
      sum += textureSampleLevel(src, sRepeat, skyUV(dir), 0.0).rgb * w; wsum += w;
    }
  }
  textureStore(dst, id.xy, vec4f(sum / wsum, 1.0));
}`;

const half = ( h ) => {

	const s = h & 0x8000 ? - 1 : 1, e = ( h >> 10 ) & 31, f = h & 1023;
	return e === 0 ? s * f * 2 ** - 24 : s * ( 1 + f / 1024 ) * 2 ** ( e - 15 );

};

export async function createSky( engine ) {

	const { gpu } = engine, { device } = gpu;
	engine._uploadFrame(); // the bake reads the sun direction from the frame uniforms

	const noise = gpu.texture( 'arena.noise3d', { size: [ NOISE, NOISE, NOISE ], dim: '3d', format: 'rgba8unorm', usage: 'sampled+storage' } );
	const hi = gpu.texture( 'arena.skyHi', { size: [ W, H ], format: 'rgba16float', usage: 'sampled+storage' } );

	const nBGL = gpu.bgl( 'arena.noise3d', [ 'store3d:rgba8unorm' ] );
	const bBGL = gpu.bgl( 'arena.skybake', [ 'uniform', 'tex3d', 'store:rgba16float' ] );
	const fBGL = gpu.bgl( 'arena.skyfilter', [ 'uniform', 'tex', 'store:rgba16float' ] );
	const [ nPipe, bPipe, fPipe ] = await Promise.all( [
		gpu.computePipeline( 'arena.noise3d', NOISE3D, [ nBGL ] ),
		gpu.computePipeline( 'arena.skybake', bakeCode, [ bBGL ] ),
		gpu.computePipeline( 'arena.skyfilter', FILTER, [ fBGL ] )
	] );
	const run = ( pipe, bg, x, y, z = 1 ) => {

		gpu.compute( 'arena.skybake', ( p ) => { p.setPipeline( pipe ); p.setBindGroup( 1, bg ); p.dispatchWorkgroups( x, y, z ); } );
		gpu.flush();

	};

	run( nPipe, gpu.bindGroup( 'arena.noise3d', nBGL, [ noise ] ), NOISE / 4, NOISE / 4, NOISE / 4 );

	const tileBuf = gpu.buffer( 'arena.skytile', 16, 'uniform' );
	const bakeBG = gpu.bindGroup( 'arena.skybake', bBGL, [ tileBuf, noise, hi ] );
	for ( let y = 0; y < H; y += TILE ) for ( let x = 0; x < W; x += TILE ) {

		gpu.write( tileBuf, new Uint32Array( [ x, y, 0, 0 ] ) );
		run( bPipe, bakeBG, TILE / 8, TILE / 8 );
		if ( x + TILE >= W ) await device.queue.onSubmittedWorkDone();

	}

	const sky = engine.tex.sky;
	const view = ( m ) => sky.createView( { baseMipLevel: m, mipLevelCount: 1 } );
	const sigmas = [ 0, 0.014, 0.032, 0.065, 0.13, 0.24, 0.42, 0.68 ];
	for ( let m = 0; m < sky.mipLevelCount; m ++ ) {

		const u = gpu.buffer( 'arena.skyfilter' + m, new Float32Array( [ sigmas[ m ], m === 0 ? 0 : 1, 0, 0 ] ), 'uniform' );
		run( fPipe, gpu.bindGroup( 'arena.skyfilter', fBGL, [ u, m === 0 ? hi : view( m - 1 ), view( m ) ] ), Math.ceil( ( sky.width >> m ) / 8 ), Math.ceil( ( sky.height >> m ) / 8 ) );

	}

	// ambient = solid-angle weighted average of the upper hemisphere, read from a small mip
	const mip = 4, mw = sky.width >> mip, mh = sky.height >> mip;
	const bpr = Math.ceil( mw * 8 / 256 ) * 256;
	const rb = device.createBuffer( { size: bpr * mh, usage: GPUBufferUsage.COPY_DST | GPUBufferUsage.MAP_READ } );
	gpu.enc.copyTextureToBuffer( { texture: sky, mipLevel: mip }, { buffer: rb, bytesPerRow: bpr }, [ mw, mh ] );
	gpu.flush();
	await rb.mapAsync( GPUMapMode.READ );
	const px = new Uint16Array( rb.getMappedRange() );
	const sum = [ 0, 0, 0 ];
	let total = 0;
	for ( let y = 0; y < mh / 2; y ++ ) {

		const w = Math.sin( ( y + 0.5 ) / mh * Math.PI );
		for ( let x = 0; x < mw; x ++ ) {

			const o = y * bpr / 2 + x * 4;
			for ( let c = 0; c < 3; c ++ ) sum[ c ] += half( px[ o + c ] ) * w;
			total += w;

		}

	}

	rb.destroy();
	engine.skyAmbient.setRGB( sum[ 0 ] / total, sum[ 1 ] / total, sum[ 2 ] / total );

	// visible sky
	const dBGL = gpu.bgl( 'arena.sky', [ 'tex', 'tex3d' ], STAGE.FRAGMENT );
	const dPipe = await gpu.renderPipeline( 'arena.sky', drawCode, [ dBGL ], { targets: [ { format: 'rgba16float' } ], depth: { write: false, compare: 'equal' } } );
	const dBG = gpu.bindGroup( 'arena.sky', dBGL, [ hi, noise ] );
	engine.addPass( 'backdrop', 'arena.sky', ( p ) => { p.setPipeline( dPipe ); p.setBindGroup( 1, dBG ); p.draw( 3 ); }, 0 );

	return { noise: noise.createView() };

}
