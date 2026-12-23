struct GI { irradiance : vec3f, ao : f32, specular : vec3f };
struct GIUse { mode : vec4f, half : vec4f, origin : vec4f, invSize : vec4f };  // mode x probes, y screen space
@group(GI_GROUP) @binding(0) var<uniform> giUse : GIUse;
@group(GI_GROUP) @binding(1) var giResult : texture_2d<f32>;
@group(GI_GROUP) @binding(2) var giGeom : texture_2d<f32>;
@group(GI_GROUP) @binding(3) var giShR : texture_3d<f32>;
@group(GI_GROUP) @binding(4) var giShG : texture_3d<f32>;
@group(GI_GROUP) @binding(5) var giShB : texture_3d<f32>;

fn giAmbient(N : vec3f) -> vec3f { return PI * mix(frame.skyAmbient.rgb * vec3f(0.62, 0.45, 0.34), frame.skyAmbient.rgb, N.y * 0.5 + 0.5); }

// Irradiance at a point in space: three filtered fetches. For smoke, particles and outlines.
fn giProbe(P : vec3f, N : vec3f) -> vec3f {
  if (giUse.mode.x < 0.5) { return giAmbient(N); }
  let uvw = (P + N * 0.5 - giUse.origin.xyz) * giUse.invSize.xyz;
  let r = textureSampleLevel(giShR, sLinear, uvw, 0.0);
  let g = textureSampleLevel(giShG, sLinear, uvw, 0.0);
  let b = textureSampleLevel(giShB, sLinear, uvw, 0.0);
  let n = vec4f(1.0, N);
  return PI * max(vec3f(dot(r, n), dot(g, n), dot(b, n)), vec3f(0.0));
}

fn giSample(P : vec3f, N : vec3f, V : vec3f, uv : vec2f, pix : vec2f, rough : f32) -> GI {
  var o : GI;
  o.ao = 1.0; o.specular = vec3f(0.0);
  if (giUse.mode.x < 0.5 && giUse.mode.y < 0.5) { o.irradiance = giAmbient(N); return o; }
  // depth and normal aware upsample of the half resolution result
  let z = -(frame.view * vec4f(P, 1.0)).z;
  let h = (pix - 0.5) * 0.5;
  let base = vec2i(floor(h)); let f = h - floor(h);
  let top = vec2i(giUse.half.xy) - 1;
  var sum = vec4f(0.0); var wsum = 0.0; var best = vec4f(0.0); var bestErr = 1e9;
  for (var k = 0; k < 4; k++) {
    let off = vec2i(k & 1, k >> 1);
    let q = clamp(base + off, vec2i(0), top);
    let g = textureLoad(giGeom, q, 0);
    let c = textureLoad(giResult, q, 0);
    let err = select(abs(g.x - z) + (1.0 - dot(g.yzw, N)) * 0.2, 1e8, g.x <= 0.0);
    if (err < bestErr) { bestErr = err; best = c; }
    if (g.x <= 0.0) { continue; }
    let bil = select(1.0 - f.x, f.x, off.x == 1) * select(1.0 - f.y, f.y, off.y == 1) + 0.02;
    let w = bil * exp(-abs(g.x - z) / (0.015 * z + 0.02)) * pow(max(dot(g.yzw, N), 0.0), 8.0);
    sum += c * w; wsum += w;
  }
  var r = best;
  if (wsum > 1e-4) { r = sum / wsum; }
  if (bestErr > 1e7) { o.irradiance = giProbe(P, N); return o; }
  o.irradiance = r.rgb;
  if (giUse.mode.y > 0.5) { o.ao = r.a; }
  return o;
}
