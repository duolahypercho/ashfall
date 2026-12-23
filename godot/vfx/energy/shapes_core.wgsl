// ---- impact star: a few long tapered spikes, biased along +x (the hit direction), hollowing out as it dies
fn star(s : Sp, q : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let t = s.t; let n = i32(s.p0); let bias = s.p1; let P = s.pal;
  let r = length(q); let a = atan2(q.y, q.x);
  let grow = 1.0 - pow(1.0 - sat(t * 2.6), 3.0);
  var reach = 0.10 * (1.0 - t); var reach2 = reach;
  for (var k = 0; k < n; k++) {
    let h = hash33(vec3i(k, i32(s.seed * 977.0), 3));
    let ang = (f32(k) + h.x * 0.9) / f32(n) * TAU;
    let along = max(cos(ang), 0.0);
    let big = select(0.30, 0.66, k % 4 == 0);
    let len = (big + h.y * 0.34) * (1.0 + bias * along * along * 1.1) / (1.0 + bias * 0.9) * (0.45 + 0.55 * grow);
    let wid = select(0.19, 0.34, k % 4 == 0) * (0.5 + h.z) * (1.0 - 0.55 * t);
    let d = angDiff(a, ang) * max(r, 0.12);
    let half = wid * sat(1.0 - r / len) * 0.85;
    if (d < half) { reach = max(reach, len); reach2 = max(reach2, len * (1.0 - d / max(half, 1e-4))); }
    else { reach = max(reach, len * (1.0 - d / (wid * 0.85 + 1e-4))); }
  }
  let inner = 0.19 * grow * (1.0 - t);
  let edge = max(reach, inner);
  let er = nz(q * 0.55 + vec2f(s.seed, s.seed * 1.7)).r;
  let hole = smoothstep(0.22, 0.95, t) * (edge * 1.1);
  let cover = aa(r, edge, w) * aa(hole + (er - 0.5) * 0.25 * t, r, w) * step(smoothstep(0.55, 1.0, t) * 0.95, er + 0.02);
  if (cover > 0.001) {
    let rel = r / max(edge, 1e-3);
    let hot = 1.0 - smoothstep(0.05, 0.5, t);
    var c = PAL[P].fringe.rgb * 1.6;
    if (rel < 0.82 || reach2 > r * 1.25) { c = PAL[P].main.rgb * 3.0; }
    if (rel < 0.66 * (1.0 - t * 0.6) + 0.06) { c = PAL[P].hot.rgb * 4.6; }
    if (rel < 0.44 * (1.0 - t * 1.6)) { c = PAL[P].core.rgb * (5.0 + 7.0 * hot); }
    over(&o, c * s.k, 0.94, cover);
  }
  let rim = aa(r, edge + 0.028, w) * (1.0 - aa(r, edge, w)) * (1.0 - t) * step(inner + 0.02, r);
  over(&o, PAL[P].deep.rgb, 0.75, rim);
  return o;
}

// a pinched four-point glint with a torn edge, never a plain disc
fn core(s : Sp, q : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let P = s.pal; let t = s.t;
  let a = atan2(q.y, q.x);
  let aq = pow(abs(q), vec2f(0.6));
  let r = pow(aq.x + aq.y, 1.0 / 0.6) * 0.72 * (1.0 + 0.3 * (nz(vec2f(a * 0.55, s.seed)).a - 0.5));
  let k = 1.0 - t;
  if (r < 1.0) {
    let glow = sq(1.0 - r);
    over(&o, PAL[P].main.rgb * 1.6 * glow * s.k * k, 0.0, 1.0);
    over(&o, PAL[P].hot.rgb * 3.6 * s.k, 0.9, aa(r, 0.6 * k + 0.03, w));
    over(&o, PAL[P].core.rgb * (5.0 + 8.0 * k * k) * s.k, 1.0, aa(r, 0.36 * k, w));
  }
  return o;
}

fn ring(s : Sp, q : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let P = s.pal; let t = s.t;
  let a = atan2(q.y, q.x); let r = length(q);
  let e = 1.0 - pow(1.0 - t, 3.0);
  let R = mix(0.18, 0.96, e);
  let n = nz(vec2f(a / TAU * 2.0, s.seed)).r;
  let th = s.p0 * sq(1.0 - t) * (0.25 + n * 0.8) + 0.004;
  let brk = step(t * 1.15 - 0.25, nz(vec2f(a / TAU * 3.0 + 0.3, s.seed * 2.0)).g);
  let outer = aa(r, R, w) * aa(R - th, r, w) * brk;
  over(&o, PAL[P].main.rgb * 2.8 * s.k, 0.9, outer);
  over(&o, PAL[P].core.rgb * 5.0 * s.k, 1.0, outer * aa(r, R - th * 0.4, w) * step(t, 0.4));
  let lip = aa(r, R - th, w) * aa(R - th * 2.6, r, w) * brk;
  over(&o, PAL[P].fringe.rgb * 1.3 * s.k, 0.55 * (1.0 - t), lip);
  return o;
}

// irregular four-sided splinter
fn shard(s : Sp, q : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let P = s.pal;
  let d = abs(q.x) * select(1.0, 1.5, q.x < 0.0) + abs(q.y + q.x * 0.22) * 1.05;
  let k = 1.0 - smoothstep(0.55, 1.0, s.t);
  over(&o, PAL[P].deep.rgb, 0.85, aa(d, k, w * 2.0));
  over(&o, PAL[P].main.rgb * 3.0 * s.k, 0.9, aa(d, k * 0.72, w * 2.0));
  over(&o, PAL[P].core.rgb * 6.0 * s.k, 1.0, aa(d, k * 0.36, w * 2.0) * step(q.y, 0.05));
  return o;
}

// ---- block barrier: angular hexagonal plate, flashes, then cracks and drops apart
fn plate(s : Sp, qIn : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let P = s.pal; let t = s.t;
  var q = qIn;
  let v = voronoi2(q * 2.3 + s.seed * 7.0);
  let drop = smoothstep(0.42, 1.0, t);
  q += (vec2f(fract(v.z * 7.3), fract(v.z * 13.1)) - 0.5) * drop * 0.55 + vec2f(0.0, drop * drop * 0.3);
  if (drop > 0.0 && fract(v.z * 3.7) < drop * 0.9) { return o; }
  let p = abs(q);
  let hex = max(p.x * 1.62, p.y * 0.96 + p.x * 0.72);
  let d = hex / (0.78 + 0.22 * sat(t * 9.0));
  if (d > 1.06) { return o; }
  let flash = 1.0 - smoothstep(0.0, 0.2, t);
  let fade = 1.0 - smoothstep(0.7, 1.0, t);
  let open = select(1.0, smoothstep(0.55, 0.92, d), s.p0 > 0.5);
  over(&o, PAL[P].main.rgb * (0.55 + 2.4 * flash), 0.26 + 0.3 * flash, aa(d, 1.0, w) * fade * open);
  over(&o, PAL[P].hot.rgb * (3.2 + 3.0 * flash), 0.95, aa(d, 1.0, w) * aa(0.86, d, w) * fade);
  over(&o, PAL[P].hot.rgb * 2.2, 0.7, aa(d, 0.62, w) * aa(0.57, d, w) * fade);
  over(&o, PAL[P].deep.rgb, 0.85, aa(d, 1.06, w) * aa(1.0, d, w) * fade);
  let crack = aa(v.y, 0.035 + 0.05 * (1.0 - length(q)), 0.012) * smoothstep(0.05, 0.16, t) * aa(length(qIn), 0.35 + t * 1.3, 0.05);
  over(&o, PAL[P].core.rgb * 6.0, 1.0, crack * aa(d, 0.98, w) * fade * open);
  over(&o, PAL[P].core.rgb * 11.0, 1.0, flash * aa(length(vec2f(qIn.x * 2.4, qIn.y)), 0.26, w * 2.0) * select(1.0, 0.0, s.p0 > 0.5));
  return o;
}

// ---- crescent slash (clash): sharp lens that sweeps along x
fn slash(s : Sp, q : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let P = s.pal; let t = s.t;
  let head = mix(0.35, 1.0, sat(t * 9.0));
  let tail = smoothstep(0.2, 1.0, t) * 2.0 - 1.0;
  if (q.x > head || q.x < tail) { return o; }
  let lens = (1.0 - q.x * q.x);
  let y = q.y - lens * s.p0;
  let half = lens * lens * 0.55 * (1.0 - t * 0.8);
  let d = abs(y) / max(half, 1e-4);
  over(&o, PAL[P].deep.rgb, 0.8, aa(d, 1.55, 0.08));
  over(&o, PAL[P].main.rgb * 3.4 * s.k, 0.95, aa(d, 1.0, 0.06));
  over(&o, PAL[P].core.rgb * 9.0 * s.k, 1.0, aa(d, 0.4, 0.06));
  return o;
}

// ---- projectile orb: fresnel shell, two counter-rotating warped interiors, star flare
fn orb(s : Sp, qIn : vec2f, w : f32, figure : bool) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let P = s.pal; let T = frame.time.x;
  let q = qIn * 2.0;
  let r = length(q);
  let a = atan2(q.y, q.x);
  if (figure && r > 1.0) { return o; }      // halo, corona and flare never wash over a face
  if (r < 1.9) { over(&o, PAL[P].main.rgb * 0.6 * sq(sat(1.0 - (r - 0.8) / 1.1)), 0.0, 1.0); }
  let cn = nz(vec2f(a / TAU * 3.0, r * 0.2 - T * 2.2)).r;
  over(&o, PAL[P].fringe.rgb * 1.8, 0.8, aa(r, 1.0 + cn * cn * 0.85, w * 2.0) * aa(0.9, r, w));
  if (r < 1.0) {
    let z = sqrt(1.0 - r * r);
    let sp = q / (1.0 + z);
    let w1 = nz(sp * 0.35 + vec2f(T * 0.31, -T * 0.47)).rg - 0.5;
    let n1 = nz(rot2(T * 3.1) * sp * 0.42 + w1 * 0.5).r;
    let n2 = nz(rot2(-T * 4.7) * sp * 0.65 - w1 * 0.4 + 0.37).b;
    var c = PAL[P].deep.rgb * 1.5 + PAL[P].main.rgb * 0.6;
    if (n1 > 0.42) { c = PAL[P].main.rgb * 2.4; }
    if (n1 > 0.62) { c = PAL[P].hot.rgb * 3.4; }
    if (n2 > 0.55) { c = PAL[P].hot.rgb * 4.6; }
    c += PAL[P].hot.rgb * 5.0 * pow(1.0 - z, 1.6);
    over(&o, c * s.k, 0.96, aa(r, 1.0, w * 2.0));
    over(&o, PAL[P].core.rgb * 7.0 * s.k, 1.0, aa(r, 0.34 + 0.07 * nz(vec2f(a * 0.3, T * 3.0)).a, w * 2.0));
  }
  let p = rot2(0.25 * sin(floor(T * 15.0) * 1.7)) * q;
  let f1 = max(0.0, 1.0 - abs(p.x) / 0.07 / max(0.05, 1.0 - abs(p.y) / 2.0)) * step(abs(p.y), 2.0);
  let f2 = max(0.0, 1.0 - abs(p.y) / 0.07 / max(0.05, 1.0 - abs(p.x) / 2.0)) * step(abs(p.x), 2.0);
  over(&o, PAL[P].core.rgb * 4.0 * s.k * sat(max(f1, f2)), 0.0, 1.0);
  return o;
}

// long tapered streak along x, fattest near the leading end
fn needle(s : Sp, q : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let P = s.pal; let t = s.t;
  let prof = select((1.0 - q.x) / 0.35, (q.x + 1.0) / 1.65, q.x < 0.65);
  let half = sat(prof) * (1.0 - t * 0.7);
  let d = abs(q.y) / max(half, 1e-4);
  let cut = aa(-1.0 + 2.0 * t * t, q.x, 0.04);
  over(&o, PAL[P].main.rgb * 2.8 * s.k, 0.9, aa(d, 1.0, 0.25) * cut);
  over(&o, PAL[P].core.rgb * 5.5 * s.k, 1.0, aa(d, 0.42, 0.15) * cut);
  return o;
}

// a crown of pointed petals around a hollow centre (muzzle, beam hit, eruptions)
fn petals(s : Sp, q : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let P = s.pal; let t = s.t; let n = s.p0;
  let r = length(q); if (r > 1.0) { return o; }
  let a = atan2(q.y, q.x) + s.seed * TAU + r * s.p1;
  let wob = nz(vec2f(a * 0.3, r * 0.8 - frame.time.x * 3.0 + s.seed)).r - 0.5;
  var cover = 0.0; var rel = 0.0; var rim = 0.0;
  for (var layer = 0; layer < 2; layer++) {
    let x = a / TAU * n + f32(layer) * 0.5 + wob * 0.35;
    let c = fract(x); let id = floor(x);
    let h = fract(sin((id - n * floor(id / n)) * 12.9898 + s.seed * 7.0) * 43758.5453);
    let len = (0.55 + 0.45 * h) * select(0.72, 1.0, layer == 0);
    let edge = len * (0.34 + 0.66 * pow(sat(1.0 - abs(c - 0.5) * 2.0), 1.6));
    cover = max(cover, aa(r, edge, w)); rim = max(rim, aa(r, edge + 0.035, w));
    rel = max(rel, sat(1.0 - r / max(edge, 1e-3)));
  }
  let hole = mix(s.p2, 0.95, smoothstep(0.1, 1.0, t));
  let keep = aa(hole + wob * 0.3, r, w * 2.0) * step(smoothstep(0.55, 1.0, t), nz(q * 0.5 + s.seed).g + 0.02);
  over(&o, PAL[P].deep.rgb, 0.8, rim * keep * (1.0 - cover));
  var c = PAL[P].fringe.rgb * 1.7;
  if (rel > 0.14) { c = PAL[P].main.rgb * 2.6; }
  if (rel > 0.34) { c = PAL[P].hot.rgb * 4.2; }
  if (rel > 0.56 && t < 0.5) { c = PAL[P].core.rgb * 6.0; }
  over(&o, c * s.k, 0.93, cover * keep);
  return o;
}

// teleport: vertical slices that shear apart
fn slices(s : Sp, q : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let P = s.pal; let t = s.t;
  for (var layer = 0; layer < 2; layer++) {
    let n = select(6.0, 17.0, layer == 1);
    let x = (q.x * 0.5 + 0.5) * n; let col = floor(x);
    let h = hash33(vec3i(i32(col), i32(s.seed * 91.0), 5 + layer)); let g = hash33(vec3i(i32(col), i32(s.seed * 37.0), 11 + layer));
    if (g.x < select(0.10, 0.38, layer == 1)) { continue; }
    let c = 0.5 + (g.y - 0.5) * 0.5;
    let body = 1.0 - sq((col + c) / n * 2.0 - 1.0);
    let y = q.y - select(-1.0, 1.0, h.x > 0.5) * s.p0 * t * t * (0.4 + 1.2 * h.y);
    let len = body * mix(0.22, 1.0, h.z) * (1.0 - t * 0.5);
    let thick = (1.0 - t * t) * mix(0.08, select(0.85, 0.42, layer == 1), sq(h.y)) * sat((1.0 - abs(y) / max(len, 1e-3)) * 1.5);
    let d = abs(fract(x) - c) * 2.0 / max(thick, 1e-3);
    over(&o, PAL[P].main.rgb * 2.6 * s.k, 0.9, aa(d, 1.0, 0.25) * step(abs(y), len));
    over(&o, PAL[P].core.rgb * 6.0 * s.k, 1.0, aa(d, 0.42, 0.18) * step(abs(y), len * 0.8));
  }
  return o;
}

// charge-up: streaks rushing into the centre
fn converge(s : Sp, q : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let P = s.pal; let T = frame.time.x;
  let r = length(q); if (r > 1.0 || r < 0.04) { return o; }
  let a = atan2(q.y, q.x) / TAU + 0.5;
  for (var layer = 0; layer < 2; layer++) {
    let n = select(29.0, 53.0, layer == 1);
    let id = floor(a * n);
    let h = hash33(vec3i(i32(id), layer, i32(s.seed * 31.0)));
    if (h.z > s.p0) { continue; }
    let c = abs(fract(a * n) - 0.5) * 2.0;
    let ph = fract(T * (1.9 + h.x * 1.8) + h.y);
    let head = 1.0 - ph * ph;
    let len = 0.10 + 0.35 * ph;
    let x = (r - head) / len;
    if (x < 0.0 || x > 1.0) { continue; }
    let half = (1.0 - x) * sat(x * 9.0) * (0.35 + 0.3 * h.x) * sat(1.0 - head * head * head);
    let d = c * r * 3.0 / max(half * 0.9, 1e-4);
    over(&o, PAL[P].main.rgb * 2.8 * s.k, 0.85, aa(d, 1.0, 0.25));
    over(&o, PAL[P].core.rgb * 5.0 * s.k, 1.0, aa(d, 0.4, 0.2));
  }
  return o;
}

// javelin: layered flame cones streaming back from a white tip (+x forward)
fn spear(s : Sp, q : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let P = s.pal; let T = frame.time.x;
  let x = q.x; let back = sat((0.82 - x) / 1.82);
  let n = nz(vec2f(x * 0.55 + T * 4.2, q.y * 0.22 + s.seed));
  let y = q.y + (n.r - 0.5) * 0.8 * back + sin(x * 7.0 + T * 31.0) * 0.12 * back;
  let saw = fract(x * 2.3 + T * 9.0 + select(0.0, 0.5, y > 0.0));
  let tip = select(sat((1.0 - x) / 0.18), 1.0, x < 0.82);
  let half = tip * mix(0.22, 0.62, sat(back * 2.2)) * (1.0 - back * back * 0.72) * (0.72 + 0.55 * saw * sat(back * 3.0));
  let d = abs(y) / max(half, 1e-4);
  let keep = step(back * back * 0.75, n.g + 0.12);
  over(&o, PAL[P].deep.rgb, 0.92, aa(d, 1.34, 0.06) * keep);
  over(&o, PAL[P].fringe.rgb * 2.0, 0.95, aa(d, 1.1, 0.05) * keep);
  over(&o, PAL[P].main.rgb * 3.0, 0.95, aa(d + back * 0.55, 0.95, 0.05) * keep);
  over(&o, PAL[P].hot.rgb * 4.4, 1.0, aa(d + back * 1.15, 0.76, 0.05));
  over(&o, PAL[P].core.rgb * 8.0, 1.0, aa(d + back * 2.1, 0.56, 0.05));
  return o;
}

// one curling flame tongue, root at x = -1; near-black torn edge
fn tongue(s : Sp, q : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let P = s.pal; let t = s.t;
  let u = q.x * 0.5 + 0.5;
  let y = q.y - sin(u * 5.2 + s.seed * 6.0 - frame.time.x * 11.0) * 0.55 * u * u;
  let n = nz(vec2f(u * 0.5 - frame.time.x * 2.0 + s.seed, y * 0.3)).r;
  let half = pow(1.0 - u, 1.25) * sat(u * 4.0 + 0.1) * 0.95 * (0.5 + n * 1.0) * (1.0 - t * 0.5);
  let d = abs(y) / max(half, 1e-4);
  let keep = step(smoothstep(0.25, 1.0, t) * u * 1.3, n + 0.05) * aa(t * t * 1.5 - 0.5, u, 0.03);
  over(&o, PAL[P].deep.rgb, 0.55, aa(d, 1.45, 0.45) * keep);      // a soft smouldering edge, no hard outline
  over(&o, PAL[P].main.rgb * 2.4 * s.k, 0.95, aa(d, 1.0, 0.06) * keep);
  over(&o, PAL[P].hot.rgb * 4.0 * s.k, 1.0, aa(d + u * 0.5 + t * 0.7, 0.66, 0.06) * keep);
  return o;
}
