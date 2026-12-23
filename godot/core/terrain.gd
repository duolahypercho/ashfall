class_name Terrain
## Rest shape of the ground, before anyone digs in it. Props, dirt, feet and camera rely on it, so this and the WGSL and gdshader versions stay identical.
## The fight lane is flat to +-2.5 cm. Mounds rise behind it (z < -6), the ground drops slightly toward the camera.

static func _ramp(a: float, b: float, x: float) -> float:
	var t := clampf((x - a) / (b - a), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)

## Ground height in metres at world x, z. Valid everywhere, also outside the simulated 48 m field.
static func base_height(x: float, z: float) -> float:
	var lane := 0.016 * sin(x * 0.9 + 1.3) * sin(z * 1.1 + 0.4) + 0.009 * sin(x * 2.3 + z * 1.7)
	var mounds := 0.42 + 0.30 * sin(x * 0.37 + 0.7) + 0.17 * sin(x * 0.83 + z * 0.41 + 2.1) + 0.10 * sin(z * 0.9 + x * 0.21)
	return lane + _ramp(-5.5, -15.0, z) * mounds - 0.25 * _ramp(8.0, 20.0, z)

const WGSL := """
fn terrainRamp(a : f32, b : f32, x : f32) -> f32 { let t = clamp((x - a) / (b - a), 0.0, 1.0); return t * t * (3.0 - 2.0 * t); }
fn baseHeight(p : vec2f) -> f32 {
  let x = p.x; let z = p.y;
  let lane = 0.016 * sin(x * 0.9 + 1.3) * sin(z * 1.1 + 0.4) + 0.009 * sin(x * 2.3 + z * 1.7);
  let mounds = 0.42 + 0.30 * sin(x * 0.37 + 0.7) + 0.17 * sin(x * 0.83 + z * 0.41 + 2.1) + 0.10 * sin(z * 0.9 + x * 0.21);
  return lane + terrainRamp(-5.5, -15.0, z) * mounds - 0.25 * terrainRamp(8.0, 20.0, z);
}
"""

const FILL := """
#include <frame>
#include <terrain>
@group(1) @binding(0) var dst : texture_storage_2d<rgba16float, write>;
@compute @workgroup_size(8, 8) fn main(@builtin(global_invocation_id) id : vec3u) {
  let xz = frame.field.xy + (vec2f(id.xy) + 0.5) / frame.field.w * frame.field.z;
  textureStore(dst, id.xy, vec4f(baseHeight(xz), 0.0, 0.0, 0.0));
}
"""
