// Everything about light that does not depend on the material, once per pixel, before Godot's color pass:
//   out0  rgb irradiance E (probes + screen-space GI, for the world also the energy lights), a ambient occlusion
//   out1  rgb radiance for the specular term (multiply by envBRDF), a sun visibility (virtual shadow map x contact shadow)
// The spatial shaders read both at their own pixel, see core/shading/surface.gdshaderinc.
#include <frame>
#include <common>
#include <sky>
#include <screenlight>

@group(1) @binding(0) var gNormal : texture_2d<f32>;
@group(1) @binding(1) var linTex  : texture_2d<f32>;
@group(1) @binding(2) var skyTex  : texture_2d<f32>;
@group(1) @binding(3) var out0    : texture_storage_2d<rgba16float, write>;
@group(1) @binding(4) var out1    : texture_storage_2d<rgba16float, write>;
#include <vsm 2>
#include <gi 3>

override CONTACT : bool = true;

@compute @workgroup_size(8, 8) fn main(@builtin(global_invocation_id) id : vec3u) {
  if (any(id.xy >= vec2u(frame.res.xy))) { return; }
  let p = vec2i(id.xy);
  let linZ = textureLoad(linTex, p, 0).r;
  if (isSky(linZ)) { textureStore(out0, p, vec4f(0.0, 0.0, 0.0, 1.0)); textureStore(out1, p, vec4f(0.0)); return; }
  let pix = vec2f(id.xy) + 0.5;
  let uv = pix * frame.res.zw;
  let P = (frame.invView * vec4f(viewPosFromLinear(uv, linZ), 1.0)).xyz;
  let toCam = frame.camPos.xyz - P; let dist = length(toCam); let V = toCam / dist;
  let g = textureLoad(gNormal, p, 0);
  let N = octDecode(g.xy); let rough = g.z; let hero = g.w > 0.5;
  let L = frame.sunDir.xyz; let NoL = dot(N, L);
  let noise = ign(pix, frame.time.z);

  var sh = 0.0;
  if (hero || NoL > 0.0) {
    sh = sunShadow(P + N * select(0.0, 0.03, hero), N, pix, dist);
    // starts at the rasterised point: a parallax-displaced one lies behind the depth buffer and would shadow itself
    if (CONTACT && sh > 0.0 && dist < 40.0) { sh *= contactShadow(linTex, P + N * 0.004 + V * 0.002, L, dist, noise, select(0.10 + dist * 0.008, 0.07, hero)); }
  }

  let gi = giSample(P, N, V, uv, pix, rough);
  let NoV = max(dot(N, V), 0.02); let R = reflect(-V, N); let ao = gi.ao;
  // blurred sky blended toward probe radiance when rough, with specular occlusion
  let so = sat(pow(NoV + ao, exp2(-16.0 * rough - 1.0)) - 1.0 + ao);
  let env = mix(skySample(skyTex, R, rough * 6.0) * smoothstep(-0.15, 0.25, R.y), gi.irradiance * INV_PI, sat(rough * 1.4 - 0.35));
  var spec = (env + gi.specular) * so;
  var E = gi.irradiance;

  if (!hero) {                                                // characters shade energy lights themselves, in cel steps
    let a = rough * rough; let whole = envBRDFApprox(vec3f(1.0), rough, NoV).x;
    for (var i = 0u; i < frame.counts.x; i++) {
      let l = lights[i];
      if (l.kind == 1.0) { continue; }
      let s = sampleLight(l, P, R);
      let nl = sat(dot(N, s.L));
      if (s.atten <= 0.0 || nl <= 0.0) { continue; }
      let H = normalize(s.specL + V); let al = clamp(a + s.widen * 0.5, 0.02, 1.0);
      let k = l.color * s.atten * nl * mix(1.0, ao, 0.5);
      E += k;
      spec += k * D_GGX(sat(dot(N, H)), al) * V_Smith(NoV, max(nl, 0.01), al) * (a / al) * (a / al) / max(whole, 0.05);
    }
  }
  textureStore(out0, p, vec4f(max(E, vec3f(0.0)), ao));
  textureStore(out1, p, vec4f(max(spec, vec3f(0.0)), sh));
}
