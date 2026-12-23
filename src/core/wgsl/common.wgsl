// Pure functions: no bindings. Safe to include anywhere.
const PI : f32 = 3.14159265359;
const TAU : f32 = 6.28318530718;
const INV_PI : f32 = 0.31830988618;

fn sat(x : f32) -> f32 { return clamp(x, 0.0, 1.0); }
fn sat3(x : vec3f) -> vec3f { return clamp(x, vec3f(0.0), vec3f(1.0)); }
fn sq(x : f32) -> f32 { return x * x; }
fn luma(c : vec3f) -> f32 { return dot(c, vec3f(0.2126, 0.7152, 0.0722)); }
fn max3(v : vec3f) -> f32 { return max(v.x, max(v.y, v.z)); }
fn remap(x : f32, a : f32, b : f32, c : f32, d : f32) -> f32 { return c + (d - c) * sat((x - a) / (b - a)); }
fn rot2(a : f32) -> mat2x2f { let c = cos(a); let s = sin(a); return mat2x2f(c, s, -s, c); }

// ---- G-buffer packing ------------------------------------------------------------------------
fn octWrap(v : vec2f) -> vec2f { return (1.0 - abs(v.yx)) * select(vec2f(-1.0), vec2f(1.0), v.xy >= vec2f(0.0)); }
fn octEncode(nIn : vec3f) -> vec2f {
  let n = nIn / (abs(nIn.x) + abs(nIn.y) + abs(nIn.z));
  return select(octWrap(n.xy), n.xy, n.z >= 0.0);
}
fn octDecode(f : vec2f) -> vec3f {
  var n = vec3f(f.x, f.y, 1.0 - abs(f.x) - abs(f.y));
  let t = max(-n.z, 0.0);
  n = vec3f(n.xy + select(vec2f(t), vec2f(-t), n.xy >= vec2f(0.0)), n.z);
  return normalize(n);
}
struct GBuf { albedo : vec3f, matId : u32, N : vec3f, roughness : f32, metal : f32, emissive : vec3f, ao : f32, velocity : vec2f, heightOff : f32, aux : f32 };
fn decodeGBuffer(g0 : vec4f, g1 : vec4f, g2 : vec4f, g3 : vec4f) -> GBuf {
  var g : GBuf;
  g.albedo = g0.rgb * g0.rgb; g.matId = u32(g0.a * 255.0 + 0.5);
  g.N = octDecode(g1.xy); g.roughness = g1.z; g.metal = g1.w;
  g.emissive = g2.rgb; g.ao = g2.a;
  g.velocity = g3.xy; g.heightOff = g3.z; g.aux = g3.w;
  return g;
}

// ---- hashes and noise ------------------------------------------------------------------------
fn pcg(vIn : u32) -> u32 { let s = vIn * 747796405u + 2891336453u; let w = ((s >> ((s >> 28u) + 4u)) ^ s) * 277803737u; return (w >> 22u) ^ w; }
fn pcg3(vIn : vec3u) -> vec3u {
  var v = vIn * 1664525u + 1013904223u;
  v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y;
  v ^= v >> vec3u(16u);
  v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y;
  return v;
}
fn hash11(n : u32) -> f32 { return f32(pcg(n)) / 4294967295.0; }
fn hash33(p : vec3i) -> vec3f { return vec3f(pcg3(bitcast<vec3u>(p))) / 4294967295.0; }
fn hash22(p : vec2i) -> vec2f { return hash33(vec3i(p, 17)).xy; }
fn hash21(p : vec2i) -> f32 { return hash33(vec3i(p, 29)).x; }
fn ign(pix : vec2f, frameIdx : f32) -> f32 {     // interleaved gradient noise
  let p = pix + 5.588238 * (frameIdx % 64.0);
  return fract(52.9829189 * fract(dot(p, vec2f(0.06711056, 0.00583715))));
}
fn vnoise2(p : vec2f) -> f32 {                   // value noise 0..1
  let i = vec2i(floor(p)); let f = fract(p); let u = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash21(i), hash21(i + vec2i(1, 0)), u.x), mix(hash21(i + vec2i(0, 1)), hash21(i + vec2i(1, 1)), u.x), u.y);
}
fn gnoise3(p : vec3f) -> f32 {                   // gradient noise about -1..1
  let i = vec3i(floor(p)); let f = fract(p);
  let u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
  var r : array<f32, 8>;
  for (var k = 0; k < 8; k++) {
    let o = vec3i(k & 1, (k >> 1) & 1, (k >> 2) & 1);
    r[k] = dot(hash33(i + o) * 2.0 - 1.0, f - vec3f(o));
  }
  return mix(mix(mix(r[0], r[1], u.x), mix(r[2], r[3], u.x), u.y), mix(mix(r[4], r[5], u.x), mix(r[6], r[7], u.x), u.y), u.z) * 1.15;
}
fn fbm2(pIn : vec2f, oct : i32) -> f32 { var p = pIn; var a = 0.5; var s = 0.0; for (var i = 0; i < oct; i++) { s += a * vnoise2(p); p = mat2x2f(1.6, 1.2, -1.2, 1.6) * p + 11.7; a *= 0.5; } return s; }
fn fbm3(pIn : vec3f, oct : i32) -> f32 { var p = pIn; var a = 0.5; var s = 0.0; for (var i = 0; i < oct; i++) { s += a * gnoise3(p); p = p * 2.03 + vec3f(3.1, 7.3, 1.7); a *= 0.5; } return s; }
fn voronoi2(p : vec2f) -> vec3f {                // x F1, y F2 - F1 (edge distance), z cell id 0..1
  let n = vec2i(floor(p)); let f = fract(p); var f1 = 8.0; var f2 = 8.0; var id = 0.0;
  for (var j = -1; j <= 1; j++) { for (var i = -1; i <= 1; i++) {
    let g = vec2i(i, j); let o = hash22(n + g); let d = length(vec2f(g) + o - f);
    if (d < f1) { f2 = f1; f1 = d; id = hash21(n + g + 91); } else if (d < f2) { f2 = d; }
  } }
  return vec3f(f1, f2 - f1, id);
}
fn curl3(p : vec3f) -> vec3f {                   // divergence-free noise vector
  let e = 0.1;
  let a = vec3f(gnoise3(p + vec3f(0, e, 0)), gnoise3(p + vec3f(31.4, 0, e)), gnoise3(p + vec3f(e, 47.1, 0)));
  let b = vec3f(gnoise3(p - vec3f(0, e, 0)), gnoise3(p + vec3f(31.4, 0, -e)), gnoise3(p + vec3f(-e, 47.1, 0)));
  return (a - b).yzx / e * 0.5;
}

// ---- BRDF ------------------------------------------------------------------------------------
fn D_GGX(NoH : f32, a : f32) -> f32 { let a2 = a * a; let d = (NoH * a2 - NoH) * NoH + 1.0; return a2 / (PI * d * d + 1e-7); }
fn V_Smith(NoV : f32, NoL : f32, a : f32) -> f32 { let a2 = a * a; return 0.5 / (NoL * sqrt(NoV * NoV * (1.0 - a2) + a2) + NoV * sqrt(NoL * NoL * (1.0 - a2) + a2) + 1e-5); }
fn F_Schlick(f0 : vec3f, u : f32) -> vec3f { let f = pow(1.0 - u, 5.0); return f + f0 * (1.0 - f); }
fn envBRDFApprox(f0 : vec3f, rough : f32, NoV : f32) -> vec3f {   // Karis / Lazarov
  let r = rough * vec4f(-1.0, -0.0275, -0.572, 0.022) + vec4f(1.0, 0.0425, 1.04, -0.04);
  let a004 = min(r.x * r.x, exp2(-9.28 * NoV)) * r.x + r.y;
  let ab = vec2f(-1.04, 1.04) * a004 + r.zw;
  return f0 * ab.x + ab.y;
}

// ---- geometry --------------------------------------------------------------------------------
fn closestOnSegment(p : vec3f, a : vec3f, b : vec3f) -> vec3f { let ab = b - a; return a + ab * sat(dot(p - a, ab) / max(dot(ab, ab), 1e-6)); }
fn sdCapsule(p : vec3f, a : vec3f, b : vec3f, r : f32) -> f32 { return distance(p, closestOnSegment(p, a, b)) - r; }
fn quatRotate(q : vec4f, v : vec3f) -> vec3f { return v + 2.0 * cross(q.xyz, cross(q.xyz, v) + q.w * v); }
fn quatMul(a : vec4f, b : vec4f) -> vec4f { return vec4f(a.w * b.xyz + b.w * a.xyz + cross(a.xyz, b.xyz), a.w * b.w - dot(a.xyz, b.xyz)); }
fn basisFromNormal(n : vec3f) -> mat3x3f {       // columns: tangent, bitangent, normal (Duff et al.)
  let s = select(-1.0, 1.0, n.z >= 0.0); let a = -1.0 / (s + n.z); let b = n.x * n.y * a;
  return mat3x3f(vec3f(1.0 + s * n.x * n.x * a, s * b, -s * n.x), vec3f(b, s + n.y * n.y * a, -n.y), n);
}
fn cosineHemisphere(u : vec2f) -> vec3f { let r = sqrt(u.x); let t = TAU * u.y; return vec3f(r * cos(t), r * sin(t), sqrt(max(0.0, 1.0 - u.x))); }
fn sphericalFibonacci(i : f32, n : f32) -> vec3f { let phi = TAU * fract(i * 0.61803398875); let c = 1.0 - (2.0 * i + 1.0) / n; let s = sqrt(sat(1.0 - c * c)); return vec3f(cos(phi) * s, c, sin(phi) * s); }

// ---- color -----------------------------------------------------------------------------------
fn linearToSrgb(c : vec3f) -> vec3f {            // extended range: values above 1 keep going (needed for HDR canvas)
  return select(1.055 * pow(max(c, vec3f(1e-6)), vec3f(1.0 / 2.4)) - 0.055, c * 12.92, c <= vec3f(0.0031308));
}
fn srgbToLinear(c : vec3f) -> vec3f { return select(pow((c + 0.055) / 1.055, vec3f(2.4)), c / 12.92, c <= vec3f(0.04045)); }
fn blackbody(t : f32) -> vec3f {                 // t 0..1: ember red -> orange -> yellow -> white, linear HDR ramp
  let x = sat(t); return vec3f(sat(x * 3.0), sat(x * 3.0 - 0.75) * 0.9, sat(x * 3.0 - 1.9)) * (0.4 + 5.0 * x * x);
}

// Fullscreen triangle: call from a vertex shader with the vertex index.
fn fsTriangle(i : u32) -> vec4f { return vec4f(f32((i << 1u) & 2u) * 2.0 - 1.0, f32(i & 2u) * 2.0 - 1.0, 0.0, 1.0); }
