// Height fog and drifting dust, ray marched at quarter resolution, with sun shafts carved by the shadow map.
#include <frame>
#include <common>
#include <vsm 1>

struct Fog {
  res : vec4u,            // x,y low resolution, z reset history, w light count
  p : vec4f,              // x density (1/m), y height falloff (m), z anisotropy g, w sky ambient amount
  lights : vec4u,         // indices of the strongest dynamic lights
};
@group(2) @binding(0) var<uniform> F : Fog;
@group(2) @binding(1) var linTex : texture_2d<f32>;
@group(2) @binding(2) var noiseTex : texture_3d<f32>;
@group(2) @binding(3) var histTex : texture_2d<f32>;
@group(2) @binding(4) var histDepth : texture_2d<f32>;
@group(2) @binding(5) var outTex : texture_storage_2d<rgba16float, write>;
@group(2) @binding(6) var outDepth : texture_storage_2d<r32float, write>;

const STEPS : u32 = 24u;
const VEIL : f32 = 0.022;        // per metre

fn hg(c : f32, g : f32) -> f32 { let g2 = g * g; return (1.0 - g2) / (4.0 * PI * pow(1.0 + g2 - 2.0 * g * c, 1.5)); }

fn density(P : vec3f) -> f32 {
  let h = exp(-max(P.y, 0.0) / F.p.y);
  let q = P * vec3f(0.11, 0.2, 0.11) + vec3f(frame.time.x * 0.02, -frame.time.x * 0.004, frame.time.x * 0.008);
  let a = textureSampleLevel(noiseTex, sRepeat, q, 0.0).r;
  let b = textureSampleLevel(noiseTex, sRepeat, q * 3.1 + 0.37, 0.0).r;
  let dust = smoothstep(0.42, 0.8, a * 0.7 + b * 0.3);
  return F.p.x * h * (0.55 + 1.9 * dust);
}

@compute @workgroup_size(8, 8) fn march(@builtin(global_invocation_id) id : vec3u) {
  if (id.x >= F.res.x || id.y >= F.res.y) { return; }
  let full = vec2i(min(vec2f(id.xy) * 4.0 + 2.0, frame.res.xy - 1.0));
  let lin = textureLoad(linTex, full, 0).r;
  let uv = (vec2f(full) + 0.5) * frame.res.zw;
  let ray = (frame.invView * vec4f(viewPosFromLinear(uv, 1.0), 0.0)).xyz;   // world step per metre of view depth
  let rayLen = length(ray);
  let dir = ray / rayLen;
  let zmax = min(lin, 70.0);
  let jit = blueNoise(id.xy, 5u).x;
  let phase = hg(dot(dir, frame.sunDir.xyz), F.p.z) * 0.85 + hg(dot(dir, frame.sunDir.xyz), -0.15) * 0.15;
  let amb = frame.skyAmbient.rgb * F.p.w;

  var S = vec3f(0.0); var T = 1.0; var zPrev = 0.0;
  for (var i = 0u; i < STEPS; i++) {
    let t1 = f32(i + 1u) / f32(STEPS);
    let z1 = zmax * t1 * sqrt(t1);                         // shorter steps near the camera, where shafts have detail
    let z = mix(zPrev, z1, jit);
    let ds = (z1 - zPrev) * rayLen;
    zPrev = z1;
    let P = frame.camPos.xyz + ray * z;
    // the fight itself keeps its blacks; a thin veil right behind the lane lifts the ruins, so that dark fighters stand out from them
    let veil = VEIL * exp(-max(P.y, 0.0) / 3.5) * (1.0 - smoothstep(-3.6, -1.6, P.z)) * smoothstep(-14.0, -9.0, P.z);
    let sigma = density(P) * (0.15 + 0.85 * smoothstep(3.0, 18.0, z)) + veil;
    if (sigma < 1e-5) { continue; }
    var Li = frame.sunColor.rgb * phase * vsmPoint(P, 3u) + amb;
    for (var k = 0u; k < F.res.w; k++) {                   // beams and blasts light up the air around them
      let l = lights[F.lights[k]];
      let d = closestOnSegment(P, l.posA, l.posB) - P;
      let d2 = dot(d, d); let r2 = l.range * l.range;
      let w = sat(1.0 - d2 * d2 / (r2 * r2));
      Li += l.color * (w * w / (d2 + 0.6)) * 0.11;
    }
    let tr = exp(-sigma * ds);
    S += T * (1.0 - tr) * Li * vec3f(0.95, 0.88, 0.82);    // warm dust albedo
    T *= tr;
  }

  var res = vec4f(S, T);
  // temporal: reproject the point that dominates this pixel's fog
  let Pr = frame.camPos.xyz + ray * min(lin, 16.0);
  let h = frame.prevViewProjNJ * vec4f(Pr, 1.0);
  let puv = ndcToUv(h.xy / h.w);
  if (F.res.z == 0u && h.w > 0.0 && all(puv > vec2f(0.0)) && all(puv < vec2f(1.0))) {
    let dims = vec2f(textureDimensions(histTex));
    let huv = puv * frame.res.xy / (dims * 4.0);
    let pd = textureLoad(histDepth, vec2i(puv * frame.res.xy / 4.0), 0).r;
    let same = sat(1.0 - abs(min(pd, 80.0) - min(lin, 80.0)) / (0.15 * min(lin, 80.0) + 0.3));
    res = mix(res, textureSampleLevel(histTex, sLinear, huv, 0.0), 0.9 * same);
  }
  textureStore(outTex, id.xy, res);
  textureStore(outDepth, id.xy, vec4f(lin));
}
