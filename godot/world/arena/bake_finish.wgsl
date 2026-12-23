// Derives normals (as slopes) and cavity AO from the baked height. One material layer per dispatch.
//   outA: r height, g albedo variation, b roughness, a cavity AO
//   outB: rg tangent-space slope (0.5 = flat), b crack mask, a sqrt(slope variance)/2 (0 at mip 0; filled by the mips)
struct Info { layer : u32, depth : f32, tile : f32, pad : f32 };
@group(1) @binding(0) var<uniform> info : Info;
@group(1) @binding(1) var src : texture_2d<f32>;
@group(1) @binding(2) var outA : texture_storage_2d<rgba8unorm, write>;
@group(1) @binding(3) var outB : texture_storage_2d<rgba8unorm, write>;
fn at(p : vec2i) -> vec4f { let n = vec2i(textureDimensions(src)); return textureLoad(src, (p + n) % n, 0); }
@compute @workgroup_size(8, 8) fn main(@builtin(global_invocation_id) id : vec3u) {
  let p = vec2i(id.xy); let c = at(p);
  let texel = info.tile / f32(textureDimensions(src).x);
  let dx = (at(p + vec2i(1, 0)).r - at(p - vec2i(1, 0)).r) * info.depth / (2.0 * texel);
  let dy = (at(p + vec2i(0, 1)).r - at(p - vec2i(0, 1)).r) * info.depth / (2.0 * texel);
  // cavity: how far below its surroundings a texel sits, at three radii
  var occ = 0.0;
  for (var k = 0; k < 3; k++) {
    let r = 4 << u32(k * 2 - min(k, 1));
    var s = 0.0;
    for (var i = 0; i < 8; i++) {
      let a = (f32(i) + f32(k) * 0.33) * 0.785398;
      s += max(at(p + vec2i(i32(round(cos(a) * f32(r))), i32(round(sin(a) * f32(r))))).r - c.r, 0.0);
    }
    occ += s / 8.0;
  }
  textureStore(outA, p, vec4f(c.r, c.g, c.b, clamp(1.0 - occ * 0.95, 0.12, 1.0)));
  textureStore(outB, p, vec4f(clamp(vec2f(-dx, -dy) * 0.25 + 0.5, vec2f(0.0), vec2f(1.0)), c.a, 0.0));
}
