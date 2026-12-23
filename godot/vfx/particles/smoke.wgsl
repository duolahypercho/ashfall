// Lit flipbook billboards, drawn back to front into a half resolution premultiplied buffer (light comes from light.wgsl).
#include <frame>
#include <common>
#include "shared.wgsl"

@group(1) @binding(0) var<storage, read> smoke : array<Smoke>;
@group(1) @binding(1) var<storage, read> keys : array<u32>;
@group(1) @binding(2) var atlasA : texture_2d_array<f32>;
@group(1) @binding(3) var atlasB : texture_2d_array<f32>;
@group(1) @binding(4) var linTex : texture_2d<f32>;
@group(1) @binding(5) var<storage, read> lit : array<Lit>;
@group(1) @binding(6) var sMip : sampler;
@group(1) @binding(7) var maskTex : texture_2d<f32>;      // where the fighters are (mask.wgsl)

struct O {
  @builtin(position) p : vec4f,
  @location(0) uv : vec2f,
  @location(1) e0 : vec3f, @location(2) e1 : vec3f, @location(3) e2 : vec3f,   // irradiance from +x -x +y
  @location(4) e3 : vec3f, @location(5) e4 : vec3f, @location(6) e5 : vec3f,   // -y +z -z (sprite space, +z = toward camera)
  @location(7) rim : vec3f,
  @location(8) @interpolate(flat) anim : vec4f,       // frame, variant, lod, life fraction
  @location(9) albedo : vec4f,                        // rgb, density
  @location(10) glow : vec4f,                         // rgb, heat
  @location(11) zs : vec2f,                           // view distance, soft depth range
  @location(12) lift : vec3f,                         // height above the ground in soft-fade units, age (s), seed
  @location(13) sunq : vec2f,                         // the sun direction on the card
};

@vertex fn vs(@builtin(vertex_index) vi : u32, @builtin(instance_index) ii : u32) -> O {
  let s = smoke[keys[ii] & 2047u];
  // 3x3 grid, every cell split through the centre vertex so light inside a puff interpolates radially
  var idx = array<u32, 24>(0u, 1u, 4u, 0u, 4u, 3u, 1u, 2u, 4u, 2u, 5u, 4u, 3u, 4u, 6u, 4u, 7u, 6u, 4u, 5u, 8u, 4u, 8u, 7u);
  let g = idx[vi];
  let c = smokeCard(s, g);
  var o : O;
  o.p = frame.viewProj * vec4f(c.world, 1.0);
  o.uv = vec2f(c.q.x, -c.q.y) * 0.5 + 0.5;
  // fading by height hides the line where a card cuts the ground, which depth fade alone leaves hard at grazing angles
  o.lift = vec3f((c.world.y - heightAt(c.world.xz)) / clamp(c.size * 0.5, 0.03, 0.45) + 0.12, s.age, s.seed);
  let sq2 = vec2f(dot(frame.sunDir.xyz, c.R), dot(frame.sunDir.xyz, c.U));
  o.sunq = sq2 / max(length(sq2), 0.2);
  let z = -(frame.view * vec4f(c.world, 1.0)).z;
  o.zs = vec2f(z, clamp(c.size * 0.55, 0.06, 0.7));
  if (s.age >= s.life) { o.p = vec4f(0.0, 0.0, -1.0, 1.0); }
  let e = lit[ii * 9u + g];
  o.e0 = e.e0.rgb; o.e1 = e.e1.rgb; o.e2 = e.e2.rgb; o.e3 = e.e3.rgb; o.e4 = e.e4.rgb; o.e5 = e.e5.rgb; o.rim = e.rim.rgb;
  let t = c.t;
  let pixels = c.size * 2.0 * frame.proj[1][1] / max(z, 0.1) * frame.res.y * 0.25;       // half resolution target
  let phase = fract(s.seed * 5.31) * 9.0;                       // and no two start on the same frame
  o.anim = vec4f(min(phase + pow(t, 0.72) * (63.0 - phase), 63.0), f32(s.variant & 3u), clamp(log2(256.0 / max(pixels, 1.0)) + 1.6 * smoothstep(0.25, 0.95, t), 0.0, 3.0), t);   // old smoke loses its crisp billows
  let fadeIn = sat(s.age * 28.0);
  o.albedo = vec4f(s.color, s.density * fadeIn * smoothstep(0.5, 1.7, z));             // near-camera fade
  // fire burns out quickly in seconds, whatever the puff's lifetime; cold energy fire even faster than red fire
  o.glow = vec4f(s.glow, s.heat * exp(-s.age * select(1.1, 3.2, s.glow.b > s.glow.r * 0.5)));
  return o;
}

fn tileUV(uv : vec2f, f : f32, lod : f32) -> vec2f {
  let pad = 0.5 * exp2(lod) / 256.0;
  let t = vec2f(f % 8.0, floor(f / 8.0));
  return (t + clamp(uv, vec2f(pad), vec2f(1.0 - pad))) / 8.0;
}

@fragment fn fs(i : O) -> @location(0) vec4f {
  let sceneZ = textureLoad(linTex, vec2i(i.p.xy) * 2, 0).r;
  let visibility = sat((sceneZ - i.zs.x) / i.zs.y) * smoothstep(0.0, 1.0, i.lift.x);
  // Upper bound before any flipbook lookups. Erosion only reduces opacity.
  if (visibility * sat(i.albedo.w) < 0.012) { discard; }
  let f0 = floor(i.anim.x); let f1 = min(f0 + 1.0, 63.0); let k = i.anim.x - f0;
  let v = i32(i.anim.y + 0.5); let lod = i.anim.z;
  let u0 = tileUV(i.uv, f0, lod); let u1 = tileUV(i.uv, f1, lod);
  let B = mix(textureSampleLevel(atlasB, sMip, u0, v, lod), textureSampleLevel(atlasB, sMip, u1, v, lod), k);
  // dissolve by eroding the thin parts first instead of fading the whole puff
  let er = smoothstep(0.22, 1.0, i.anim.w) * 0.62;
  if (B.z < 0.004 || B.z <= er) { discard; }
  // a second, smaller cloud bites into the outline, so edges are torn and no two puffs share a shape
  let tear = textureSampleLevel(atlasB, sMip, tileUV(fract(i.uv * 1.9 + vec2f(i.lift.z * 7.3, i.lift.z * 3.1)), 24.0, 1.0), 2, 1.0).z;
  let bite = er + (1.0 - sat(tear * 2.2)) * 0.34 * (1.0 - B.z * 0.6);
  var a = sat((B.z - bite) / max(1.0 - bite, 0.05)) * sat(i.albedo.w);
  a *= (1.0 - 0.62 * smoothstep(0.24, 0.90, i.anim.w)) * (1.0 - smoothstep(0.80, 1.0, i.anim.w));   // and thins as it spreads
  a *= visibility;
  if (a < 0.012) { discard; }
  // the fight stays readable: in front of a body (from a few ticks after the blow) dust is thin, over legs and the fallen thinner still
  let suv = i.p.xy * 2.0 * frame.res.zw;
  let m = textureSampleLevel(maskTex, sLinear, suv, 0.0);
  let msize = vec2i(textureDimensions(maskTex));
  let bodyZ = textureLoad(maskTex, min(vec2i(suv * vec2f(msize)), msize - 1), 0).g;
  let inFront = m.r * smoothstep(bodyZ + 0.55, bodyZ + 0.25, i.zs.x) * smoothstep(0.03, 0.13, i.lift.y);
  let w = 1.0 - inFront * mix(0.8, 0.93, m.b);
  a *= w;
  if (a < 0.012) { discard; }
  let A = mix(textureSampleLevel(atlasA, sMip, u0, v, lod), textureSampleLevel(atlasA, sMip, u1, v, lod), k);
  // a little contrast on the transmittance keeps billows readable under soft light
  let A2 = A * A; let Bz2 = B.xy * B.xy;
  let lit = i.e0 * A2.x + i.e1 * A2.y + i.e2 * A2.z + i.e3 * A2.w + i.e4 * Bz2.x + i.e5 * mix(B.y, Bz2.y, 0.5);
  var col = i.albedo.rgb * lit * INV_PI;
  col += i.albedo.rgb * i.rim * sq(B.y) * sat(1.3 - B.z) * 0.5 * (1.0 - 0.75 * i.anim.w);
  // one side toward the sun, the other in its own shade
  let toSun = dot(vec2f(i.uv.x - 0.5, 0.5 - i.uv.y) * 2.0, i.sunq);
  col *= mix(0.55, 1.45, sat(0.5 + toSun * 0.75));

  let heat = B.w * i.glow.w;
  if (heat > 0.01) {
    var em : vec3f;
    if (dot(i.glow.rgb, vec3f(1.0)) > 0.0) {       // energy fire: fringe colour into a white core
      em = i.glow.rgb * sq(heat) * heat * 8.0 + vec3f(1.0, 0.95, 0.9) * sq(sq(sat((heat - 0.4) * 1.7))) * 12.0;
    } else {
      em = blackbody(heat) * smoothstep(0.02, 0.45, heat) * 2.2;
    }
    col = col * (1.0 - sat(heat * 1.2)) + em;
  }
  col /= 1.0 + max3(col) * (1.0 - w) * 1.2;        // fire in front of a fighter must not white them out either
  return vec4f(col * a, a);
}
