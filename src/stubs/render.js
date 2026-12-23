// Stand-ins for the render modules, so every other module can be developed alone. Same interfaces as the real ones.
import { STAGE } from '../core/gpu.js';

export async function createVSM( engine ) {

	const { gpu } = engine;
	const bgl = gpu.bgl( 'vsm.stub', [ 'uniform' ], STAGE.ALL );
	const buf = gpu.buffer( 'vsm.stub', 16, 'uniform' );
	return {
		bgl, bindGroup: gpu.bindGroup( 'vsm.stub', bgl, [ buf ] ),
		// Analytic soft capsule shadows: enough to ground characters without a shadow map.
		wgsl: ( g ) => /* wgsl */`
@group(${ g }) @binding(0) var<uniform> vsmStub : vec4f;
fn sunShadow(P : vec3f, N : vec3f, pix : vec2f, dist : f32) -> f32 {
  let L = frame.sunDir.xyz; var s = 1.0 + vsmStub.x;
  for (var i = 0u; i < frame.counts.y; i++) {
    let c = capsules[i]; if (c.emit > 0.0) { continue; }
    let ba = c.b - c.a; let oa = P - c.a; let baba = dot(ba, ba); let bard = dot(ba, L); let baoa = dot(ba, oa); let rdoa = dot(L, oa);
    let den = max(baba - bard * bard, 1e-5);
    let h = sat((baoa - bard * rdoa) / den);
    let q = c.a + ba * h - P; let t = dot(q, L); if (t < c.r * 0.6) { continue; }
    let d = length(q - L * t) - c.r; s = min(s, smoothstep(-0.02 - t * 0.012, 0.02 + t * 0.012, d));
  }
  return s;
}
fn vsmDebug(P : vec3f, dist : f32) -> vec3f { return vec3f(0.6); }
`
	};

}

export async function createGI( engine ) {

	const { gpu } = engine;
	const bgl = gpu.bgl( 'gi.stub', [ 'uniform' ], STAGE.ALL );
	const buf = gpu.buffer( 'gi.stub', 16, 'uniform' );
	return {
		bgl, bindGroup: gpu.bindGroup( 'gi.stub', bgl, [ buf ] ),
		wgsl: ( g ) => /* wgsl */`
@group(${ g }) @binding(0) var<uniform> giStub : vec4f;
struct GI { irradiance : vec3f, ao : f32, specular : vec3f };
fn giProbe(P : vec3f, N : vec3f) -> vec3f { return PI * mix(vec3f(0.30, 0.19, 0.12), frame.skyAmbient.rgb, N.y * 0.5 + 0.5) * 0.7 + giStub.xyz; }
fn giSample(P : vec3f, N : vec3f, V : vec3f, uv : vec2f, pix : vec2f, rough : f32) -> GI {
  var o : GI; o.irradiance = giProbe(P, N); o.ao = 1.0; o.specular = vec3f(0.0); return o;
}
`
	};

}

const TONEMAP = /* wgsl */`
#include <frame>
#include <common>
@group(1) @binding(0) var src : texture_2d<f32>;
@group(1) @binding(1) var distort : texture_2d<f32>;
override HDR : bool = false;
struct O { @builtin(position) p : vec4f, @location(0) uv : vec2f };
@vertex fn vs(@builtin(vertex_index) i : u32) -> O { var o : O; o.p = fsTriangle(i); o.uv = vec2f(o.p.x * 0.5 + 0.5, 0.5 - o.p.y * 0.5); return o; }
@fragment fn fs(i : O) -> @location(0) vec4f {
  let d = textureSampleLevel(distort, sLinear, i.uv, 0.0);
  var c = textureSampleLevel(src, sLinear, i.uv + d.rg, 0.0).rgb * frame.sunColor.w;
  let peak = select(1.0, 4.0, HDR);
  c = c * (1.0 + c / (peak * peak * 6.0)) / (1.0 + c / peak * 0.85);
  return vec4f(linearToSrgb(clamp(c, vec3f(0.0), vec3f(peak))), 1.0);
}
`;

export async function createPost( engine ) {

	const { gpu } = engine;
	const bgl = gpu.bgl( 'post.stub', [ 'tex', 'tex' ], STAGE.FRAGMENT );
	const make = ( format, hdr ) => gpu.renderPipeline( 'post.stub', TONEMAP, [ bgl ], { targets: [ { format } ], constants: { HDR: hdr ? 1 : 0 } } );
	const pipes = { hdr: await make( 'rgba16float', true ), sdr: await make( navigator.gpu.getPreferredCanvasFormat(), false ) };
	let bg;
	engine.onResize( () => { bg = gpu.bindGroup( 'post.stub', bgl, [ engine.tex.hdr, engine.tex.distortion ] ); } );
	const noop = () => {};
	return {
		fx: { impactFrame: noop, speedLines: noop, radialBlur: noop, chroma: noop, flash: noop, letterbox: noop, desaturate: noop, exposureKick: noop, focus: noop },
		setHDR( on ) { gpu.setHDR( on ); },
		encode( g, outView ) {

			g.enc.copyTextureToTexture( { texture: engine.tex.hdr }, { texture: engine.tex.prevColor }, [ engine.width, engine.height ] );
			g.render( 'post.stub', { colorAttachments: [ { view: outView, loadOp: 'clear', storeOp: 'store' } ] }, ( p ) => { p.setPipeline( gpu.hdr.enabled ? pipes.hdr : pipes.sdr ); p.setBindGroup( 1, bg ); p.draw( 3 ); } );

		}
	};

}
