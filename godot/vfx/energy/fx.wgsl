// Shared by every energy shader: the three palettes (player 0, player 1, neutral), cel compositing and noise.
// The including file declares noiseTex and the palette buffer PAL.
struct Pal { core : vec4f, hot : vec4f, main : vec4f, fringe : vec4f, deep : vec4f, alt : vec4f, ember : vec4f };   // core.w = fighter style 0..9
struct Cel { c : vec3f, a : f32 };
// premultiplied "over": the shapes keep their silhouette against the bright sunset where pure additive would wash out
fn over(d : ptr<function, Cel>, c : vec3f, a : f32, k : f32) { (*d).c = (*d).c * (1.0 - a * k) + c * k; (*d).a = (*d).a * (1.0 - a * k) + a * k; }
fn nz(uv : vec2f) -> vec4f { return textureSampleLevel(noiseTex, sRepeat, uv, 0.0); }
fn aa(v : f32, edge : f32, w : f32) -> f32 { return smoothstep(v - w, v + w, edge); }   // 1 while v is below edge, anti-aliased over 2w
fn styleOf(pal : i32) -> i32 { return i32(PAL[pal].core.w); }
fn cov(d : f32, w : f32) -> f32 { return 1.0 - smoothstep(-w, w, d); }   // coverage of a signed distance (negative inside)

// The fight must stay readable. Whatever lies over a body (the G-buffer marks fighters and what they hold) is at full
// strength for two ticks and down to a quarter by the sixth, its brightness capped so that a hot colour cannot stay a
// wall of white. `age` in seconds of the picture's own clock (PAL[3].core.x: it runs through hitstop, stands in a pause).
fn overBody(c : vec3f, a : f32, age : f32) -> Cel {
  let f = smoothstep(0.034, 0.095, age);
  let k = mix(1.0, 0.24, f);
  return Cel(min(c * k, vec3f(mix(24.0, 0.42, f))), a * k);
}
