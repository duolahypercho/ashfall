extends GameModule
## Stand-in global illumination: a plain sky and ground hemisphere.
var stats := {}
func wgsl(_group: int) -> String: return """
struct GI { irradiance : vec3f, ao : f32, specular : vec3f };
fn giProbe(P : vec3f, N : vec3f) -> vec3f { return PI * mix(vec3f(0.16, 0.10, 0.07), frame.skyAmbient.rgb, N.y * 0.5 + 0.5); }
fn giSample(P : vec3f, N : vec3f, V : vec3f, uv : vec2f, pix : vec2f, rough : f32) -> GI { var g : GI; g.irradiance = giProbe(P, N); g.ao = 1.0; g.specular = vec3f(0.0); return g; }
"""
func bind(_p: Gpu.Program, _group: int) -> RID: return RID()
