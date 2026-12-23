// Instanced rocks and ruins: world-space biplanar PBR from the baked sets, parallax on the dominant plane up close,
// dust on what faces the sky, damp dark feet, pale worn edges, and peeling lacquer on the torii.
#include <frame>
#include <common>
#include <sky>
#include <arena>

@group(1) @binding(0) var setA : texture_2d_array<f32>;
@group(1) @binding(1) var setB : texture_2d_array<f32>;
@group(1) @binding(2) var skyTex : texture_2d<f32>;

override POM : bool = true;

struct VIn {
  @location(0) p : vec4f, @location(1) n : vec4f,
  @location(2) r0 : vec4f, @location(3) r1 : vec4f, @location(4) r2 : vec4f,
  @location(5) inst : vec4f,      // x texture layer, y paint, z ground height, w seed
  @location(6) tint : vec4f,
};
struct VOut {
  @builtin(position) pos : vec4f,
  @location(0) world : vec3f, @location(1) n : vec3f, @location(2) wear : f32,
  @location(3) @interpolate(flat) kind : f32,
  @location(4) @interpolate(flat) inst : vec4f,
  @location(5) @interpolate(flat) tint : vec3f,
  @location(6) local : vec3f,
  @location(7) @interpolate(flat) size : f32,
};

@vertex fn vs(v : VIn) -> VOut {
  var o : VOut;
  let p = vec4f(v.p.xyz, 1.0);
  o.world = vec3f(dot(v.r0, p), dot(v.r1, p), dot(v.r2, p));
  // inverse-transpose for rotation * non-uniform scale: divide by the squared column lengths first
  let s2 = vec3f(sq(v.r0.x) + sq(v.r1.x) + sq(v.r2.x), sq(v.r0.y) + sq(v.r1.y) + sq(v.r2.y), sq(v.r0.z) + sq(v.r1.z) + sq(v.r2.z));
  let n = v.n.xyz / s2;
  o.n = vec3f(dot(v.r0.xyz, n), dot(v.r1.xyz, n), dot(v.r2.xyz, n));
  o.pos = frame.viewProj * vec4f(o.world, 1.0);
  o.wear = v.p.w; o.kind = v.n.w; o.inst = v.inst; o.tint = v.tint.rgb; o.size = v.tint.w;
  o.local = v.p.xyz * sqrt(s2);
  return o;
}

struct Plane { uv : vec2f, T : vec3f, B : vec3f, dx : vec2f, dy : vec2f };
fn planeFor(axis : u32, p : vec3f, dp : vec3f, dq : vec3f, n : vec3f) -> Plane {
  // uv.y runs down the world for the two walls, so rock strata stay level
  if (axis == 0u) { let s = select(1.0, -1.0, n.x > 0.0); return Plane(vec2f(p.z * s, -p.y), vec3f(0.0, 0.0, s), vec3f(0.0, -1.0, 0.0), vec2f(dp.z * s, -dp.y), vec2f(dq.z * s, -dq.y)); }
  if (axis == 2u) { let s = select(-1.0, 1.0, n.z > 0.0); return Plane(vec2f(p.x * s, -p.y), vec3f(s, 0.0, 0.0), vec3f(0.0, -1.0, 0.0), vec2f(dp.x * s, -dp.y), vec2f(dq.x * s, -dq.y)); }
  return Plane(p.xz, vec3f(1.0, 0.0, 0.0), vec3f(0.0, 0.0, 1.0), dp.xz, dq.xz);
}

@fragment fn fs(i : VOut) -> GOut {
  let dp = dpdx(i.world); let dq = dpdy(i.world);
  let toCam = frame.camPos.xyz - i.world; let dist = length(toCam); let V = toCam / dist;
  var Ng = normalize(i.n);
  let kind = u32(i.kind + 0.5);
  if (kind == 2u && dot(Ng, V) < 0.0) { Ng = -Ng; }
  let y = i.world.y - i.inst.z;               // height above the ground under this object

  if (kind != 0u) {
    var alb = vec3f(0.62, 0.55, 0.44); var rough = 0.9; var em = vec3f(0.0); var ao = 1.0;
    if (kind == 1u) {   // straw rope: fibres along the twist
      let f = gnoise3(i.local * vec3f(34.0, 90.0, 34.0));
      alb = mix(vec3f(0.16, 0.10, 0.048), vec3f(0.42, 0.30, 0.15), sat(0.5 + f * 0.9 + gnoise3(i.local * 7.0) * 0.4));
      ao = 0.7 + 0.3 * sat(Ng.y + 0.6);
    } else if (kind == 3u) {
      alb = vec3f(0.02);
      let flick = 0.85 + 0.15 * sin(frame.time.x * 11.0 + i.inst.w * 30.0) * sin(frame.time.x * 7.3 + i.inst.w * 9.0);
      em = vec3f(5.5, 2.1, 0.45) * flick * (0.6 + 0.6 * gnoise3(i.local * 14.0 + vec3f(0.0, -frame.time.x * 2.0, 0.0)));
    } else { alb = vec3f(0.66, 0.60, 0.50) * (0.85 + 0.3 * gnoise3(i.local * 23.0)); }
    return packG(i.world, alb, 2.0, Ng, rough, em, ao, 0.0, 0.0, skyTex);
  }

  let layer = i32(i.inst.x + 0.5);
  let tile = select(2.0, 3.0, layer == 2);
  let depth = select(0.028, 0.075, layer == 2);
  let p = i.world + vec3f(i.inst.w * 7.0, 0.0, i.inst.w * 11.0);

  // the two planes that face the normal best
  var w = pow(abs(Ng), vec3f(5.0));
  w = w / (w.x + w.y + w.z);
  var a0 = 0u; var a1 = 1u; var a2 = 2u;
  if (w.y > w.x) { a0 = 1u; a1 = 0u; }
  if (w.z > w[a0]) { a2 = a1; a1 = a0; a0 = 2u; } else if (w.z > w[a1]) { a2 = a1; a1 = 2u; }
  // fading the second plane out against the third hides the switch
  let w0 = w[a0]; let w1 = max(w[a1] - w[a2], 0.0);
  let blend1 = w1 / (w0 + w1);

  var pl = planeFor(a0, p, dp, dq, Ng);
  var uv = pl.uv / tile; let gx = pl.dx / tile; let gy = pl.dy / tile;

  var shadow = 0.0; var t = 0.0;
  let fade = 1.0 - smoothstep(9.0, 17.0, dist);
  if (POM && fade > 0.01 && blend1 < 0.25) {
    let Nz = max(dot(V, Ng), 0.25);
    let dir = -vec2f(dot(V, pl.T), dot(V, pl.B)) / Nz * depth * fade / tile;
    let lx = length(gx); let ly = length(gy);
    let lod = max(log2(max(min(lx, ly), max(lx, ly) / 8.0) * 2048.0), 0.0);
    let n = i32(mix(14.0, 6.0, Nz));
    var prevD = 1.0 - textureSampleLevel(setA, sRepeat, uv, layer, lod).r;
    if (prevD > 0.004) {
      prevD = -prevD; var prevT = 0.0;
      for (var k = 1; k <= n; k++) {
        t = f32(k) / f32(n);
        let d = t - (1.0 - textureSampleLevel(setA, sRepeat, uv + dir * t, layer, lod).r);
        if (d >= 0.0) { t = mix(prevT, t, sat(-prevD / max(d - prevD, 1e-4))); break; }
        prevT = t; prevD = d;
      }
      uv += dir * t;
      let L = frame.sunDir.xyz;
      let lz = dot(L, Ng);
      if (lz > 0.05 && t > 0.05) {
        let toSun = vec2f(dot(L, pl.T), dot(L, pl.B)) / max(lz, 0.3) * depth * fade / tile;
        var occ = 0.0;
        for (var k = 1; k <= 4; k++) { let s = f32(k) / 4.0; occ = max(occ, (t * (1.0 - s) - (1.0 - textureSampleLevel(setA, sRepeat, uv + toSun * (t * s), layer, lod).r)) * (1.0 - s * 0.6)); }
        shadow = sat(occ * 6.0) * fade;
      }
    }
  }

  let ta = textureSampleGrad(setA, sRepeat, uv, layer, gx, gy);
  let tb = textureSampleGrad(setB, sRepeat, uv, layer, gx, gy);
  let s0 = (tb.rg - 0.5) * 4.0;
  var tex = ta; var crack = tb.b;
  var bump = pl.T * s0.x + pl.B * s0.y;
  if (blend1 > 0.02) {
    let q = planeFor(a1, p, dp, dq, Ng);
    let ua = textureSampleGrad(setA, sRepeat, q.uv / tile, layer, q.dx / tile, q.dy / tile);
    let ub = textureSampleGrad(setB, sRepeat, q.uv / tile, layer, q.dx / tile, q.dy / tile);
    let s1 = (ub.rg - 0.5) * 4.0;
    tex = mix(tex, ua, blend1); crack = mix(crack, ub.b, blend1);
    bump = mix(bump, q.T * s1.x + q.B * s1.y, blend1);
  }
  var N = normalize(Ng + bump - Ng * dot(bump, Ng));

  // large-scale value and hue variation so no two stones match
  let big = gnoise3(i.world * 0.55 + i.inst.w * 13.0);
  let mid = gnoise3(i.world * 2.1);
  var base = select(mix(SOIL_ROCKDARK * 0.9, SOIL_ROCK * 1.1, tex.g), mix(SOIL_ROCKDARK * 1.25, vec3f(0.30, 0.255, 0.215), tex.g), layer == 3);
  base *= (1.0 + big * 0.55 + mid * 0.22) * i.tint;
  base = mix(base, base * vec3f(1.14, 0.90, 0.76), sat(gnoise3(i.world * 0.9 + 31.0) * 1.6));      // iron staining
  base = mix(base, SOIL_ROCKDARK * 0.55, crack * 0.7);
  var rough = tex.b;

  if (i.inst.y > 0.0) {
    // faded vermilion lacquer: flakes away in patches, along cracks and on every worn edge
    let flake = gnoise3(i.world * 1.35) * 0.85 + gnoise3(i.world * 5.3) * 0.35 + gnoise3(i.world * 17.0) * 0.16 + (0.5 - tex.r) * 0.5 + i.wear * 0.7;
    let paint = (1.0 - smoothstep(0.02, 0.16, flake)) * i.inst.y * (1.0 - crack);
    base = mix(base, vec3f(0.215, 0.032, 0.018) * (0.75 + tex.g * 0.6), paint);
    rough = mix(rough, 0.5, paint);
  }

  // worn edges catch light
  let wear = sat(i.wear * (0.75 + mid * 1.2));
  base = mix(base, base * 1.7 + vec3f(0.035, 0.025, 0.018), wear * 0.6);
  rough -= wear * 0.14;

  // dust settles on anything facing up, deeper in the hollows of the stone
  let up = smoothstep(0.48, 0.86, N.y * 0.75 + Ng.y * 0.25 + gnoise3(i.world * 3.3) * 0.22 + (0.55 - tex.r) * 0.28);
  base = mix(base, SOIL_DUST * (0.62 + mid * 0.2), up * 0.82);
  rough = mix(rough, 0.95, up);

  // damp, dark foot and a skirt of blown soil
  let reach = clamp(i.size * 0.4, 0.03, 0.42);
  let foot = 1.0 - smoothstep(0.0, reach * (1.0 + gnoise3(i.world * 2.7) * 0.6), y);
  base = mix(base, SOIL_DAMP * 1.25, foot * 0.8);
  var ao = mix(tex.a, 1.0, up * 0.4) * mix(1.0, 0.45, 1.0 - smoothstep(-0.02, reach * 1.3, y));
  ao *= 0.82 + 0.18 * sat(Ng.y + 0.8);

  return packG(i.world, base, 2.0, N, rough, vec3f(0.0), ao, -t * depth * fade * 0.6, shadow, skyTex);
}
