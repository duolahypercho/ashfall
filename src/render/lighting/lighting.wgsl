// Deferred lighting: one fullscreen pass. World = physically based, characters = cel shaded but lit by the same GI and lights.
#include <frame>
#include <common>
#include <sky>

@group(1) @binding(0) var gAlbedo   : texture_2d<f32>;
@group(1) @binding(1) var gNormal   : texture_2d<f32>;
@group(1) @binding(2) var gEmissive : texture_2d<f32>;
@group(1) @binding(3) var gMotion   : texture_2d<f32>;
@group(1) @binding(4) var gDepth    : texture_depth_2d;
@group(1) @binding(5) var linTex    : texture_2d<f32>;
@group(1) @binding(6) var skyTex    : texture_2d<f32>;

#include <vsm>
#include <gi>

override CONTACT : bool = true;

struct VSOut { @builtin(position) pos : vec4f, @location(0) uv : vec2f };
@vertex fn vs(@builtin(vertex_index) i : u32) -> VSOut {
  var o : VSOut; o.pos = fsTriangle(i); o.uv = vec2f(o.pos.x * 0.5 + 0.5, 0.5 - o.pos.y * 0.5); return o;
}

// Short screen-space ray toward the light: grounds feet, pebbles and cloth folds that the shadow map is too coarse for.
// Starts at the rasterised point: the parallax-displaced one lies behind the depth buffer and would shadow itself.
fn contactShadow(P : vec3f, L : vec3f, dist : f32, noise : f32, len : f32) -> f32 {
  let steps = 10;
  let a = P; let b = P + L * len;
  let ha = frame.viewProj * vec4f(a, 1.0); let hb = frame.viewProj * vec4f(b, 1.0);
  var occ = 0.0;
  for (var i = 0; i < steps; i++) {
    let t = (f32(i) + noise) / f32(steps);
    let h = mix(ha, hb, t);
    let uv = ndcToUv(h.xy / h.w);
    if (any(uv < vec2f(0.0)) || any(uv > vec2f(1.0))) { break; }
    let scene = textureLoad(linTex, vec2i(uv * frame.res.xy), 0).r;
    let dz = h.w - scene;
    if (dz > 0.004 * dist * 0.2 + 0.003 && dz < 0.06 + 0.02 * dist) { occ = 1.0 - t * t; break; }
  }
  return 1.0 - occ * smoothstep(40.0, 15.0, dist);
}

struct LightSample { L : vec3f, atten : f32, specL : vec3f, widen : f32 };
fn sampleLight(l : Light, P : vec3f, N : vec3f, R : vec3f) -> LightSample {
  var s : LightSample;
  let c = closestOnSegment(P, l.posA, l.posB);
  let d = c - P; let d2 = dot(d, d); let r2 = l.range * l.range;
  let w = sat(1.0 - (d2 * d2) / (r2 * r2));
  s.atten = w * w / (d2 + max(l.size * l.size, 0.01));
  let dl = sqrt(max(d2, 1e-6));
  s.L = d / dl;
  // representative point on the emitter sphere for specular
  let cr = dot(d, R) * R - d;
  let q = d + cr * sat(l.size / max(length(cr), 1e-4));
  s.specL = normalize(q);
  s.widen = sat(l.size / (dl * 2.0));
  return s;
}

fn shadePBR(g : GBuf, P : vec3f, Pg : vec3f, V : vec3f, uv : vec2f, pix : vec2f, dist : f32, noise : f32, dbg : ptr<function, vec3f>) -> vec3f {
  let N = g.N; let NoV = max(dot(N, V), 0.02);
  let a = g.roughness * g.roughness;
  let f0 = mix(vec3f(0.04), g.albedo, g.metal);
  let diff = g.albedo * (1.0 - g.metal);
  let L = frame.sunDir.xyz; let NoL = sat(dot(N, L));
  var sh = 0.0;
  if (NoL > 0.0) {
    sh = sunShadow(P, N, pix, dist) * (1.0 - g.aux);          // aux on world materials = parallax self-shadow
    if (CONTACT && sh > 0.0 && dist < 40.0) { sh *= contactShadow(Pg + N * 0.004 + V * 0.002, L, dist, noise, 0.10 + dist * 0.008); }
  }
  let H = normalize(L + V); let NoH = sat(dot(N, H)); let VoH = sat(dot(V, H));
  let spec = D_GGX(NoH, max(a, 0.02)) * V_Smith(NoV, NoL, a) * F_Schlick(f0, VoH);
  var col = (diff * INV_PI + spec) * frame.sunColor.rgb * NoL * sh;

  let gi = giSample(P, N, V, uv, pix, g.roughness);
  let ao = gi.ao * g.ao;
  col += diff * INV_PI * gi.irradiance * g.ao;

  // specular: blurred sky blended toward probe radiance when rough, with specular occlusion
  let R = reflect(-V, N);
  let so = sat(pow(NoV + ao, exp2(-16.0 * g.roughness - 1.0)) - 1.0 + ao);
  let env = mix(skySample(skyTex, R, g.roughness * 6.0) * smoothstep(-0.15, 0.25, R.y), gi.irradiance * INV_PI, sat(g.roughness * 1.4 - 0.35));
  col += (env + gi.specular) * envBRDFApprox(f0, g.roughness, NoV) * so;

  for (var i = 0u; i < frame.counts.x; i++) {
    let l = lights[i];
    if (l.kind == 1.0) { continue; }
    let s = sampleLight(l, P, N, R);
    if (s.atten <= 0.0) { continue; }
    let nl = sat(dot(N, s.L));
    let Hl = normalize(s.specL + V); let al = clamp(a + s.widen * 0.5, 0.02, 1.0);
    let sp = D_GGX(sat(dot(N, Hl)), al) * V_Smith(NoV, max(nl, 0.01), al) * F_Schlick(f0, sat(dot(V, Hl))) * (a / al) * (a / al);
    col += (diff * INV_PI + sp) * l.color * s.atten * nl * mix(1.0, ao, 0.5);
  }
  *dbg = vec3f(sh, ao, 0.0);
  return col + g.emissive;
}

fn shadeToon(g : GBuf, P : vec3f, V : vec3f, uv : vec2f, pix : vec2f, dist : f32, noise : f32, dbg : ptr<function, vec3f>) -> vec3f {
  let N = g.N; let NoV = sat(dot(N, V)); let sun = frame.sunDir.xyz;
  let R = frame.invView[0].xyz; let U = frame.invView[1].xyz; let B = frame.invView[2].xyz;
  let key = normalize(-R * 0.62 + U * 0.72 + B * 0.60);      // hero key light: camera-left, high, in front

  let gi = giSample(P, N, V, uv, pix, 0.9);
  let sh = sunShadow(P + N * 0.03, N, pix, dist);

  // two-step ramp with an anti-aliased edge; `ao` pushes folds and overlaps into shade like hand-painted occlusion
  let t = dot(N, key) * 0.5 + 0.5 + (g.ao - 1.0) * 0.55 + (g.aux - 0.5) * 0.0;
  let e = 0.012 + 0.004 * dist * 0.2;
  let lit = smoothstep(0.52 - e, 0.52 + e, t);
  let deep = smoothstep(0.27 - e, 0.27 + e, t);

  let amb = gi.irradiance * INV_PI;
  let skin = select(0.0, 1.0, g.matId == 10u || g.matId == 14u);
  let shadeTint = mix(vec3f(0.36, 0.35, 0.52), vec3f(0.62, 0.36, 0.38), skin);     // cool cloth shade, warm skin shade
  let deepTint = shadeTint * vec3f(0.62, 0.60, 0.72);
  let keyCol = vec3f(1.06, 1.0, 0.94) * mix(0.80, 1.0, sh);
  var col = g.albedo * (mix(mix(deepTint, shadeTint, deep), keyCol, lit) + amb * 0.42);

  // sun as a backlight: a crisp graphic rim that respects world shadows
  let rim = smoothstep(0.52, 0.60, (1.0 - NoV) * (0.35 + 0.65 * sat(dot(N, sun) * 1.6 + 0.1))) * smoothstep(0.0, 0.25, dot(N, sun) + 0.12);
  col += (g.albedo * 0.65 + 0.12) * frame.sunColor.rgb * 0.30 * rim * sh;

  // graphic speculars
  let H = normalize(key + V); let NoH = sat(dot(N, H));
  if (g.matId == 12u) {                                       // hair: angel ring
    let band = smoothstep(0.86, 0.90, NoH + g.aux * 0.06) * (1.0 - smoothstep(0.955, 0.985, NoH + g.aux * 0.06));
    col += (g.albedo * 0.8 + 0.10) * band * lit * 0.55;
  } else if (g.matId == 13u) {                                // metal: two hard bands plus sky reflection
    let refl = skySample(skyTex, reflect(-V, N), 2.0);
    col = col * 0.55 + g.albedo * (refl * 0.8 + smoothstep(0.90, 0.92, NoH) * 2.2 + smoothstep(0.60, 0.62, NoH) * 0.35);
  } else if (g.matId == 11u) {
    col += g.albedo * smoothstep(0.55, 0.95, 1.0 - NoV) * amb * 0.35;   // cloth sheen
  }

  // energy lights: cel-stepped so blasts paint clean shapes across the body. The sum is compressed, so a point-blank
  // blast tints the figure and lights its edge but never bleaches it, and the key light gives way to it.
  var fill = vec3f(0.0); var edgeLight = vec3f(0.0);
  for (var i = 0u; i < frame.counts.x; i++) {
    let l = lights[i];
    if (l.kind == 2.0) { continue; }
    let s = sampleLight(l, P, N, N);
    let nl = dot(N, s.L);
    let step1 = smoothstep(-0.02, 0.06, nl) * 0.45 + smoothstep(0.42, 0.50, nl) * 0.55;
    let edge = smoothstep(0.55, 0.75, 1.0 - NoV) * smoothstep(-0.35, 0.2, nl);
    let c = l.color * min(s.atten, 2.0) * 0.22;
    fill += c * step1; edgeLight += c * edge;
  }
  fill *= 0.95 / (0.95 + max3(fill));
  edgeLight *= 2.4 / (2.4 + max3(edgeLight));
  col = col * (1.0 - 0.38 * sat(max3(fill))) + g.albedo * fill + edgeLight * 0.42;
  *dbg = vec3f(sh, gi.ao * g.ao, 0.0);
  return col + g.emissive;
}

@fragment fn fs(i : VSOut) -> @location(0) vec4f {
  let p = vec2i(i.pos.xy);
  let depth = textureLoad(gDepth, p, 0);
  if (depth >= 1.0) { return vec4f(0.0, 0.0, 0.0, 1.0); }     // the arena's sky pass fills this
  let g = decodeGBuffer(textureLoad(gAlbedo, p, 0), textureLoad(gNormal, p, 0), textureLoad(gEmissive, p, 0), textureLoad(gMotion, p, 0));
  let Pg = worldFromDepth(i.uv, depth);
  let toCam = frame.camPos.xyz - Pg; let dist = length(toCam); let V = toCam / dist;
  let P = Pg + V * (g.heightOff / max(dot(V, vec3f(0.0, 1.0, 0.0)), 0.12)) * select(0.0, 1.0, g.heightOff < 0.0); // parallax-displaced point receives shadows
  let noise = ign(i.pos.xy, frame.time.z);

  var dbg = vec3f(0.0);
  var col = vec3f(0.0);
  if (g.matId >= 10u && g.matId <= 14u) { col = shadeToon(g, P, V, i.uv, i.pos.xy, dist, noise, &dbg); }
  else if (g.matId == 15u) { col = g.albedo * (0.35 + 0.65 * luma(giProbe(P, V)) * INV_PI) + g.emissive; }
  else if (g.matId == 16u) { col = g.emissive; }
  else { col = shadePBR(g, P, Pg, V, i.uv, i.pos.xy, dist, noise, &dbg); }

  switch frame.counts.w {                                     // engine.debugView
    case 1u: { col = g.albedo; }
    case 2u: { col = g.N * 0.5 + 0.5; }
    case 3u: { col = vec3f(g.roughness, g.metal, 0.0); }
    case 4u: { col = vec3f(dbg.y); }
    case 5u: { col = vec3f(dbg.x); }
    case 6u: { col = giSample(P, g.N, V, i.uv, i.pos.xy, 0.9).irradiance * INV_PI; }
    case 7u: { col = giProbe(P, g.N) * INV_PI; }
    case 8u: { col = vec3f(abs(g.velocity) * 40.0, 0.0); }
    case 9u: { col = vsmDebug(P, dist) * (0.35 + 0.65 * dbg.x); }
    case 10u: { col = fieldAt(P.xz).gba + vec3f(max(0.0, fieldAt(P.xz).r) * 2.0); }
    case 11u: { col = vec3f(-g.heightOff * 12.0); }
    case 12u: { col = g.emissive; }
    default: {}
  }
  return vec4f(max(col, vec3f(0.0)), 1.0);
}
