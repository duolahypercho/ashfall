// Returns material to the loose layer. The including shader declares P, dep and tileUntil.
fn depositVol(xz : vec2f, vol : f32) {
  if (vol <= 0.0) { return; }
  let f = clamp((xz - vec2f(DORIGIN)) / DCELL - 0.5, vec2f(1.0), vec2f(1021.0));
  let c = vec2u(f); let t = fract(f);
  for (var k = 0u; k < 4u; k++) {
    let o = vec2u(k & 1u, k >> 1u);
    let w = select(1.0 - t.x, t.x, o.x == 1u) * select(1.0 - t.y, t.y, o.y == 1u);
    let q = c + o;
    atomicAdd(&dep[q.y * 1024u + q.x], u32(vol * w * 1e8 + 0.5));
    atomicMax(&tileUntil[(q.y / 16u) * 64u + q.x / 16u], P.timeMs + 45000u);
  }
}
