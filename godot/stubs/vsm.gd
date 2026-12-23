extends GameModule
## Stand-in shadow map: everything is lit.
var stats := {}
func wgsl(_group: int) -> String: return "fn sunShadow(P : vec3f, N : vec3f, pix : vec2f, dist : f32) -> f32 { return 1.0; }\nfn vsmDebug(P : vec3f, dist : f32) -> vec3f { return vec3f(0.0); }\n"
func bind(_p: Gpu.Program, _group: int) -> RID: return RID()
