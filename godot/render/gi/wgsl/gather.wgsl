// Near field: visibility-bitmask horizon tracing (ambient occlusion, bent normal, one bounce from last frame's image).
// Far field: the probes, looked up along the bent normal and weighted by what the near field left open.
#include <frame>
#include <common>
@group(1) @binding(0) var<uniform> gi : GIParams;
@group(1) @binding(1) var<storage, read> giProbes : array<vec4f>;
@group(1) @binding(2) var giIrr : texture_2d<f32>;
@group(1) @binding(3) var giDep : texture_2d<f32>;
@group(1) @binding(4) var geomTex : texture_2d<f32>;
@group(1) @binding(5) var prevColor : texture_2d<f32>;
@group(1) @binding(6) var outTex : texture_storage_2d<rgba16float, write>;   // rgb irradiance E, a ambient occlusion
#include "probes.wgsl"
#include "lookup.wgsl"

override SS : bool = true;
override SLICES : i32 = 2;
override STEPS : i32 = 6;
const RADIUS : f32 = 1.1;
const SECTORS : f32 = 32.0;
const HALF_PI : f32 = 1.57079632679;

fn halfUV(p : vec2i) -> vec2f { return (vec2f(p * 2) + 0.5) * frame.res.zw; }

fn sectorMask(u0 : f32, u1 : f32) -> u32 {
  let a = u32(floor(u0 * SECTORS + 0.5)); let b = u32(floor(u1 * SECTORS + 0.5));
  if (b <= a) { return 0u; }
  let n = b - a;
  if (n >= 32u) { return 0xffffffffu; }
  return ((1u << n) - 1u) << a;
}

@compute @workgroup_size(8, 8) fn main(@builtin(global_invocation_id) id : vec3u) {
  let size = vec2i(textureDimensions(outTex));
  let pix = vec2i(id.xy);
  if (any(pix >= size)) { return; }
  let g = textureLoad(geomTex, pix, 0);
  let z = g.x;
  if (z <= 0.0) { textureStore(outTex, pix, vec4f(0.0, 0.0, 0.0, 1.0)); return; }
  let N = octDecode(g.yz);
  let uv = halfUV(pix);
  let vp = viewPosFromLinear(uv, z);
  let world = (frame.invView * vec4f(vp, 1.0)).xyz;
  let Vw = normalize(frame.camPos.xyz - world);
  let furnace = gi.flags.w > 0.5;

  var near = vec3f(0.0);
  var ao = 1.0;
  var bent = N;

  if (SS) {
    let Nv = normalize((frame.view * vec4f(N, 0.0)).xyz);
    let V = normalize(-vp);
    let origin = vp * 0.998 + Nv * (0.004 + z * 0.0008);          // lift off the surface so depth precision cannot self-occlude
    let pxPerMetre = frame.proj[1][1] * frame.res.y * 0.25 / z;
    let radiusPx = clamp(RADIUS * pxPerMetre, 6.0, frame.res.y * 0.16);
    let noise = blueNoise(id.xy, 0u);
    var wsum = 0.0; var vis = 0.0; var bentV = vec3f(0.0); var light = vec3f(0.0);

    for (var s = 0; s < SLICES; s++) {
      let phi = (f32(s) + noise.x) * PI / f32(SLICES);
      let omega = vec2f(cos(phi), sin(phi));                      // pixels, y down
      let dirV = vec3f(omega.x, -omega.y, 0.0);
      let ortho = normalize(dirV - V * dot(dirV, V));
      let axis = normalize(cross(dirV, V));
      let projN = Nv - axis * dot(Nv, axis);
      let len = length(projN);
      if (len < 1e-3) { continue; }
      let n = sign(dot(ortho, projN)) * acos(clamp(dot(projN, V) / len, -1.0, 1.0));
      var occ = 0u;
      var slice = vec3f(0.0);
      for (var side = 0; side < 2; side++) {
        let sgn = select(1.0, -1.0, side == 1);
        let jitter = fract(noise.y + f32(s) * 0.37 + f32(side) * 0.5);
        for (var k = 0; k < STEPS; k++) {
          let t = (f32(k) + jitter) / f32(STEPS);
          let q = vec2i(floor(vec2f(pix) + 0.5 + omega * sgn * (1.0 + t * t * radiusPx)));
          if (any(q < vec2i(0)) || any(q >= size)) { break; }
          if (all(q == pix)) { continue; }
          let sg = textureLoad(geomTex, q, 0);
          if (sg.x <= 0.0) { continue; }
          let sv = viewPosFromLinear(halfUV(q), sg.x);
          let delta = sv - origin;
          let dl = length(delta);
          if (dl > RADIUS * 1.8) { continue; }
          let dir = delta / max(dl, 1e-4);
          // assume each depth sample is a slab of finite thickness, so light passes behind limbs and pillars
          let thick = 0.1 + 0.55 * min(dl, 1.0);
          let back = normalize(delta - V * thick);
          let a0 = sgn * acos(clamp(dot(dir, V), -1.0, 1.0)) - n;
          let a1 = sgn * acos(clamp(dot(back, V), -1.0, 1.0)) - n;
          // sectors are uniform in sine, which weights them by the cosine to the normal
          let u0 = sin(clamp(a0, -HALF_PI, HALF_PI)) * 0.5 + 0.5;
          let u1 = sin(clamp(a1, -HALF_PI, HALF_PI)) * 0.5 + 0.5;
          let mask = sectorMask(min(u0, u1), max(u0, u1));
          let fresh = mask & ~occ;
          occ |= mask;
          if (fresh == 0u) { continue; }
          let facing = sat(dot(-(frame.invView * vec4f(dir, 0.0)).xyz, octDecode(sg.yz)) * 3.0 + 0.1);
          if (facing <= 0.0 && !furnace) { continue; }
          var c = vec3f(1.0);
          if (gi.n.w > 0u && !furnace) { c = vec3f(0.0); }
          else if (!furnace) {
            let prev = projectPrev((frame.invView * vec4f(sv, 1.0)).xyz);
            if (any(prev.xy < vec2f(0.0)) || any(prev.xy > vec2f(1.0))) { continue; }
            c = textureSampleLevel(prevColor, sLinear, prev.xy, 0.0).rgb;
            c = max(c, vec3f(0.0));
            c *= min(1.0, 7.0 / max(max3(c), 1e-4));              // emissive cores would sparkle
          }
          slice += c * (f32(countOneBits(fresh)) / SECTORS * select(facing, 1.0, furnace));
        }
      }
      let open = 1.0 - f32(countOneBits(occ)) / SECTORS;
      vis += open * len;
      light += slice * len;
      wsum += len;
      // mean open direction from the four quarters of the mask
      for (var k = 0u; k < 4u; k++) {
        let free = 8.0 - f32(countOneBits((occ >> (k * 8u)) & 0xffu));
        let a = asin((f32(k) + 0.5) * 0.5 - 1.0) + n;
        bentV += (V * cos(a) + ortho * sin(a)) * (free * len);
      }
    }
    let inv = 1.0 / max(wsum, 1e-4);
    ao = sat(vis * inv);
    near = light * inv * PI;
    if (dot(bentV, bentV) > 1e-5) { bent = normalize((frame.invView * vec4f(normalize(bentV), 0.0)).xyz); }
  }

  let Nf = normalize(mix(N, bent, 0.55) + N * 1e-3);
  var far = giHemi(Nf);
  if (gi.flags.x > 0.5) { far = giGather(world, Nf, Vw); }
  if (furnace) { far = vec3f(1.0); if (gi.flags.x > 0.5) { far = giGather(world, Nf, Vw); } }
  textureStore(outTex, pix, vec4f(near + far * PI * ao, ao));
}
