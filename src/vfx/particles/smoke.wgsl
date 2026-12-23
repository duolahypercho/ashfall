// Lit flipbook billboards, rendered back to front into a half resolution premultiplied buffer.
// Lighting is gathered per vertex into the six sprite-space directions that the flipbook was baked for.
#include <frame>
#include <common>
#include <pshared>

@group(1) @binding(0) var<storage, read> smoke : array<Smoke>;
@group(1) @binding(1) var<storage, read> keys : array<u32>;
@group(1) @binding(2) var atlasA : texture_2d_array<f32>;
@group(1) @binding(3) var atlasB : texture_2d_array<f32>;
@group(1) @binding(4) var linTex : texture_2d<f32>;

//__LIGHTING__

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
  @location(12) lift : f32,                           // height above the ground in soft-fade units
};

@vertex fn vs(@builtin(vertex_index) vi : u32, @builtin(instance_index) ii : u32) -> O {
  let s = smoke[keys[ii] & 2047u];
  var o : O;
  // 3x3 grid with pulled-in corners: an octagon, a quarter less overdraw than the quad
  var q = vec2f(f32(vi % 3u), f32(vi / 3u)) - 1.0;
  if (q.x != 0.0 && q.y != 0.0) { q *= 0.76; }
  let t = sat(s.age / s.life);
  let size = mix(s.size0, s.size1, 1.0 - exp(-s.age * 10.0)) + s.size1 * select(0.62, 0.30, s.heat > 0.4) * t;    // dust keeps spreading, fireballs hold together
  let toCam = frame.camPos.xyz - s.pos;
  let V = normalize(toCam);
  let r0 = normalize(cross(vec3f(0.0, 1.0, 0.0), V));
  let u0 = cross(V, r0);
  let c = cos(s.rot); let sn = sin(s.rot);
  var R = r0 * c + u0 * sn;
  let U = u0 * c - r0 * sn;
  if ((s.variant & 4u) != 0u) { R = -R; }
  // per particle aspect so the same flipbook never reads as the same sprite twice
  let squash = 0.82 + 0.36 * fract(s.seed * 13.7);
  let world = s.pos + (R * q.x * squash + U * q.y / squash) * size;
  o.p = frame.viewProj * vec4f(world, 1.0);
  o.uv = vec2f(q.x, -q.y) * 0.5 + 0.5;
  // fading by height hides the line where a card cuts the ground, which depth fade alone leaves hard at grazing angles
  o.lift = (world.y - heightAt(world.xz)) / clamp(size * 0.5, 0.03, 0.45) + 0.12;
  let z = -(frame.view * vec4f(world, 1.0)).z;
  o.zs = vec2f(z, clamp(size * 0.55, 0.06, 0.7));
  if (s.age >= s.life) { o.p = vec4f(0.0, 0.0, -1.0, 1.0); }

  var e : array<vec3f, 6>;
  // sun: one shadow lookup per vertex
  let L = frame.sunDir.xyz;
  let sh = SUN_VIS(world + L * 0.05);
  let E = frame.sunColor.rgb * sh;
  var l = vec3f(dot(L, R), dot(L, U), dot(L, V));
  var p = max(l, vec3f(0.0)); var n = max(-l, vec3f(0.0));
  e[0] = E * p.x * p.x; e[1] = E * n.x * n.x; e[2] = E * p.y * p.y; e[3] = E * n.y * n.y; e[4] = E * p.z * p.z; e[5] = E * n.z * n.z;
  // forward scattering: looking toward the sun, thin parts of the cloud light up
  o.rim = E * pow(sat(dot(-V, L)), 4.0) * 0.9;

  // sky and bounce light from the probes, from above and from the camera side
  let up = giProbe(world, vec3f(0.0, 1.0, 0.0)) * 0.52;
  let front = giProbe(world, V) * 0.62;
  e[0] += (up + front) * 0.4; e[1] += (up + front) * 0.4; e[2] += up; e[3] += front * 0.4; e[4] += front * 0.75; e[5] += front * 0.6;

  // dynamic lights, including from inside the cloud
  for (var i = 0u; i < frame.counts.x; i++) {
    let lt = lights[i];
    if (lt.kind == 1.0) { continue; }
    let cp = closestOnSegment(world, lt.posA, lt.posB);
    let d = cp - world; let d2 = dot(d, d); let r2 = lt.range * lt.range;
    let w = sat(1.0 - (d2 * d2) / (r2 * r2));
    if (w <= 0.0) { continue; }
    let soft = max(lt.size, size * 0.55);
    let atten = w * w / (d2 + soft * soft);
    let c3 = lt.color * atten;
    let Ld = d / sqrt(max(d2, 1e-6));
    l = vec3f(dot(Ld, R), dot(Ld, U), dot(Ld, V));
    p = max(l, vec3f(0.0)); n = max(-l, vec3f(0.0));
    let inside = sat(1.0 - sqrt(d2) / (size * 1.2)) * 0.5;       // a source within the puff lights it from every side
    e[0] += c3 * (p.x * p.x + inside); e[1] += c3 * (n.x * n.x + inside); e[2] += c3 * (p.y * p.y + inside);
    e[3] += c3 * (n.y * n.y + inside); e[4] += c3 * (p.z * p.z + inside); e[5] += c3 * (n.z * n.z + inside);
  }
  o.e0 = e[0]; o.e1 = e[1]; o.e2 = e[2]; o.e3 = e[3]; o.e4 = e[4]; o.e5 = e[5];

  let pixels = size * 2.0 * frame.proj[1][1] / max(z, 0.1) * frame.res.y * 0.25;       // half resolution target
  let phase = fract(s.seed * 5.31) * 9.0;                       // and no two start on the same frame
  o.anim = vec4f(min(phase + pow(t, 0.72) * (63.0 - phase), 63.0), f32(s.variant & 3u), clamp(log2(256.0 / max(pixels, 1.0)) + 1.6 * smoothstep(0.25, 0.95, t), 0.0, 3.0), t);   // old smoke loses its crisp billows
  let fadeIn = sat(s.age * 28.0);
  o.albedo = vec4f(s.color, s.density * fadeIn * smoothstep(0.5, 1.7, z));             // near-camera fade
  // fire burns out quickly in seconds, whatever the puff's lifetime; energy fire even faster
  o.glow = vec4f(s.glow, s.heat * exp(-s.age * select(1.1, 3.4, s.glow.b > 0.5)));   // storm energy (blue) dies fastest
  return o;
}

fn tileUV(uv : vec2f, f : f32, lod : f32) -> vec2f {
  let pad = 0.5 * exp2(lod) / 256.0;
  let t = vec2f(f % 8.0, floor(f / 8.0));
  return (t + clamp(uv, vec2f(pad), vec2f(1.0 - pad))) / 8.0;
}

@fragment fn fs(i : O) -> @location(0) vec4f {
  let f0 = floor(i.anim.x); let f1 = min(f0 + 1.0, 63.0); let k = i.anim.x - f0;
  let v = i32(i.anim.y + 0.5); let lod = i.anim.z;
  let u0 = tileUV(i.uv, f0, lod); let u1 = tileUV(i.uv, f1, lod);
  let B = mix(textureSampleLevel(atlasB, sLinear, u0, v, lod), textureSampleLevel(atlasB, sLinear, u1, v, lod), k);
  if (B.z < 0.004) { discard; }
  // dissolve by eroding the thin parts first instead of fading the whole puff
  let er = smoothstep(0.22, 1.0, i.anim.w) * 0.62;
  var a = sat((B.z - er) / max(1.0 - er, 0.05)) * sat(i.albedo.w);
  a *= (1.0 - 0.62 * smoothstep(0.24, 0.90, i.anim.w)) * (1.0 - smoothstep(0.80, 1.0, i.anim.w));   // and thins as it spreads
  let sceneZ = textureLoad(linTex, vec2i(i.p.xy) * 2, 0).r;
  a *= sat((sceneZ - i.zs.x) / i.zs.y) * smoothstep(0.0, 1.0, i.lift);
  if (a < 0.012) { discard; }
  let A = mix(textureSampleLevel(atlasA, sLinear, u0, v, lod), textureSampleLevel(atlasA, sLinear, u1, v, lod), k);
  // a little contrast on the transmittance keeps billows readable under soft light
  let A2 = A * A; let Bz2 = B.xy * B.xy;
  let lit = i.e0 * A2.x + i.e1 * A2.y + i.e2 * A2.z + i.e3 * A2.w + i.e4 * Bz2.x + i.e5 * mix(B.y, Bz2.y, 0.5);
  var col = i.albedo.rgb * lit * INV_PI;
  col += i.albedo.rgb * i.rim * sq(B.y) * sat(1.3 - B.z) * 0.5 * (1.0 - 0.75 * i.anim.w);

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
  return vec4f(col * a, a);
}
