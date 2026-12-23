// Visible sky: the baked equirect with a slow churn in the clouds, plus an analytic sun disc.
#include <frame>
#include <common>
#include <sky>

@group(1) @binding(0) var skyHi : texture_2d<f32>;
@group(1) @binding(1) var noiseTex : texture_3d<f32>;

struct O { @builtin(position) p : vec4f, @location(0) uv : vec2f };
@vertex fn vs(@builtin(vertex_index) i : u32) -> O { var o : O; o.p = fsTriangle(i); o.p.z = 1.0; o.uv = vec2f(o.p.x * 0.5 + 0.5, 0.5 - o.p.y * 0.5); return o; }

@fragment fn fs(i : O) -> @location(0) vec4f {
  let d = normalize(worldFromDepth(i.uv, 1.0) - frame.camPos.xyz);
  var uv = skyUV(d);
  let t = frame.time.x;
  // two drifting noise fields warp the lookup; strongest well above the horizon so the rim line stays put
  let n = textureSampleLevel(noiseTex, sRepeat, vec3f(d.x * 1.3 + t * 0.006, d.y * 3.5, d.z * 1.3 - t * 0.002), 0.0).rg;
  uv += (n - 0.5) * vec2f(0.0075, 0.006) * smoothstep(0.01, 0.12, d.y);
  let c = textureSampleLevel(skyHi, sRepeat, uv, 0.0);
  let cs = dot(d, frame.sunDir.xyz);
  let r = sqrt(max(2.0 - 2.0 * cs, 0.0));
  let a = frame.sunDir.w;
  let disc = 1.0 - smoothstep(a * 0.85, a * 1.05, r);
  let limb = mix(0.5, 1.0, sqrt(sat(1.0 - sq(r / a))));
  return vec4f(c.rgb + vec3f(46.0, 28.0, 14.0) * disc * limb * c.a, 1.0);
}
