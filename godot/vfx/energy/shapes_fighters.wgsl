// The fighters' own vocabulary: feathers, rocks, ice, cloud curls, jade, coins, slot symbols, ordnance, wind, smoke and props.
// Colors come only from the player's palette, so a shape means the fighter and a hue means the player slot.

// signed distance to a polygon-ish blob cut by seven random planes (< 0 inside), with the index of the nearest facet
fn chunk7(q : vec2f, seed : f32) -> vec2f {
  var d = -9.0; var id = 0.0;
  for (var k = 0; k < 7; k++) {
    let h = hash33(vec3i(k, i32(seed * 619.0), 17));
    let a = (f32(k) + h.x * 0.75) / 7.0 * TAU;
    let v = dot(q, vec2f(cos(a), sin(a))) - (0.62 + 0.3 * h.y);
    if (v > d) { d = v; id = f32(k); }
  }
  return vec2f(d, id);
}

// black feather with a violet rim and notched barbs, quill along x
fn feather(s : Sp, q : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let P = s.pal; let x = q.x;
  let y = q.y - 0.18 * (x * x - 0.3);
  var half = 0.62 * sqrt(sat(1.0 - x * x)) * sat(x + 1.15) * select(1.0, 0.8, y < 0.0);
  let notch = fract(x * 3.2 - abs(y) * 2.2 + s.seed * 5.0);
  half *= 1.0 - 0.45 * smoothstep(0.75, 1.0, notch) * step(x, 0.55);
  let d = abs(y) - half;
  let fade = 1.0 - smoothstep(0.7, 1.0, s.t);
  over(&o, PAL[P].main.rgb * 3.2 * s.k, 0.95, cov(d - 0.075, w) * fade);
  over(&o, PAL[P].alt.rgb, 1.0, cov(d + 0.015, w) * fade);
  over(&o, PAL[P].main.rgb * 0.5, 0.9, cov(abs(fract(x * 4.0 - abs(y) * 3.0) - 0.5) - 0.12, w * 3.0) * cov(d + 0.1, w) * fade);
  over(&o, PAL[P].hot.rgb * 2.6, 1.0, cov(abs(y) - 0.028 * sat(1.1 - x), w) * step(x, 0.8) * fade);
  return o;
}

// faceted earth shard with amber cracks
fn rock(s : Sp, q : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let P = s.pal;
  let c = chunk7(q, s.seed);
  let fade = 1.0 - smoothstep(0.75, 1.0, s.t);
  over(&o, PAL[P].deep.rgb * 0.4, 1.0, cov(c.x - 0.07, w) * fade);
  // the facet's own angle decides how much of the low sun it catches
  let a = (c.y + 0.4) / 7.0 * TAU;
  let lit = 0.55 + 0.75 * sat(dot(vec2f(cos(a), sin(a)), vec2f(0.55, 0.83)));
  let grain = 0.8 + 0.4 * nz(q * 0.45 + s.seed).g;
  var col = PAL[P].alt.rgb * lit * grain;
  if (c.x < -0.34) { col = PAL[P].alt.rgb * 0.85 * grain; }
  over(&o, col, 1.0, cov(c.x, w) * fade);
  let v = voronoi2(q * 1.55 + s.seed * 11.0);
  let crack = cov(v.y - 0.055 - 0.03 * s.p0, w * 1.5) * cov(c.x + 0.09, w);
  over(&o, PAL[P].ember.rgb * (3.2 + 2.0 * sin(frame.time.x * 9.0 + s.seed * 20.0)) * s.k, 1.0, crack * fade * step(0.01, s.k));
  over(&o, PAL[P].core.rgb * 4.0 * s.k, 1.0, crack * cov(v.y - 0.018, w) * fade * step(0.01, s.k));
  return o;
}

// hexagonal ice prism lying along x
fn crystal(s : Sp, q : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let P = s.pal; let x = q.x; let y = q.y;
  let half = min(0.62, (1.0 - abs(x)) * 2.2) * 0.9;
  let d = abs(y) - half * (1.0 - 0.15 * step(x, 0.0));
  let fade = 1.0 - smoothstep(0.75, 1.0, s.t);
  over(&o, PAL[P].deep.rgb, 0.9, cov(d - 0.09, w) * fade);
  var col = PAL[P].main.rgb * 1.5;
  if (y > 0.14) { col = PAL[P].hot.rgb * 2.6; }
  if (y < -0.18) { col = PAL[P].fringe.rgb * 1.6; }
  over(&o, col * s.k, 0.86, cov(d, w) * fade);
  let edge = min(min(abs(y - 0.14), abs(y + 0.18)), abs(abs(y) - half + 0.03));
  over(&o, PAL[P].core.rgb * 3.2 * s.k, 1.0, cov(edge - 0.028, w) * cov(d, w) * fade);
  let g = q - vec2f(0.55, 0.05);
  over(&o, PAL[P].core.rgb * 7.0, 1.0, cov(min(abs(g.x) * 5.0 + abs(g.y), abs(g.y) * 5.0 + abs(g.x)) - 0.35, w * 3.0) * step(0.55, sin(frame.time.x * 11.0 + s.seed * 30.0)) * fade);
  return o;
}

// six-armed frost flake
fn flake(s : Sp, q : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let P = s.pal;
  // a soft grain of snow, a little uneven; no six-armed icon
  let r = length(q * vec2f(1.0, 1.15 + 0.3 * fract(s.seed * 7.0)));
  if (r > 0.8) { return o; }
  let fade = 1.0 - smoothstep(0.6, 1.0, s.t);
  over(&o, PAL[P].hot.rgb * 1.6 * s.k, 0.85, smoothstep(0.75, 0.2, r) * fade);
  over(&o, PAL[P].core.rgb * 2.6 * s.k, 1.0, cov(r - 0.24, w) * fade);
  return o;
}

// auspicious cloud: three curled lobes and a tail toward -x
fn cloud(s : Sp, q : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let P = s.pal;
  let p = q * vec2f(1.0, 1.3);
  var d = length(p - vec2f(0.02, 0.1)) - 0.5;
  d = min(d, length(p - vec2f(0.52, -0.14)) - 0.34);
  d = min(d, length(p - vec2f(-0.48, -0.14)) - 0.36);
  d = min(d, length(p - vec2f(-0.08, -0.2)) - 0.42);
  let grain = nz(q * 0.55 + s.seed * 3.0 + vec2f(frame.time.x * 0.06, 0.0)).a;
  d += (grain - 0.5) * 0.28;
  if (d > 0.12) { return o; }
  // a thin vapour: very soft edge, the side toward the sun warm and bright, the far side in shade
  let thin = smoothstep(s.t * 1.3 - 0.55, s.t * 1.3 - 0.05, grain) * (1.0 - smoothstep(0.65, 1.0, s.t));
  let soft = smoothstep(0.12, -0.38, d) * thin;
  let sunV = (frame.view * vec4f(frame.sunDir.xyz, 0.0)).xy;
  let toSun = normalize(sunV + vec2f(0.0, 0.35));
  let billow = nz(q * 1.3 + s.seed * 7.0).a;
  let lit = sat(dot(p, toSun) * 0.95 + 0.5 + (billow - 0.5) * 1.1);
  let col = mix(vec3f(0.3, 0.16, 0.11), vec3f(1.05, 0.68, 0.36), lit);
  over(&o, col * s.k, 0.42, soft);
  over(&o, vec3f(1.5, 0.95, 0.42), 0.3, smoothstep(0.17, 0.0, abs(d + 0.12)) * sat(dot(p, toSun) * 2.0) * thin);
  // one faint curl
  let u = p - vec2f(0.05, 0.08); let r = length(u);
  if (r < 0.34) {
    let sp = abs(fract(r / 0.34 * 1.5 - atan2(u.y, u.x) / TAU) - 0.5);
    over(&o, vec3f(1.3, 0.85, 0.4), 0.22, smoothstep(0.2, 0.04, sp) * smoothstep(0.34, 0.2, r) * soft);
  }
  return o;
}

// jade bi disc: a polished ring with a lotus-pink outline and a travelling highlight
fn jade(s : Sp, q : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let P = s.pal;
  let r = length(q); if (r > 1.12) { return o; }
  let a = atan2(q.y, q.x);
  let fade = 1.0 - smoothstep(0.7, 1.0, s.t);
  let hole = select(0.46, 0.74, s.p0 > 0.5);
  let d = max(r - 0.92, hole - r);
  over(&o, PAL[P].main.rgb * 0.8 * sq(sat(1.0 - abs(r - 0.7) / 0.45)), 0.0, fade);
  over(&o, PAL[P].fringe.rgb * 2.2, 0.95, cov(d - 0.08, w) * fade);
  let swirl = nz(vec2f(a / TAU * 2.0 + r * 0.4, r * 0.7 - frame.time.x * 0.4 + s.seed)).r;
  var col = PAL[P].main.rgb * 1.2;
  if (swirl > 0.52) { col = PAL[P].main.rgb * 2.4; }
  if (swirl < 0.36) { col = PAL[P].deep.rgb * 2.5; }
  over(&o, col * s.k, 0.97, cov(d, w) * fade);
  over(&o, PAL[P].hot.rgb * 3.0, 1.0, cov(abs(r - hole - 0.07) - 0.028, w) * fade);
  let spin = a - frame.time.x * 4.0 - s.seed * TAU;
  let gl = step(0.86, cos(spin)) + step(0.95, cos(spin + 2.4));
  over(&o, PAL[P].core.rgb * 5.0, 1.0, cov(abs(r - 0.8) - 0.045, w) * sat(gl) * fade);
  return o;
}

// a lotus petal of light: thin bright rim, soft inside, a vein, brighter on the side the sun is on
fn petalSoft(s : Sp, q : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let P = s.pal;
  let u = sat((q.x + 1.0) * 0.5);
  let half = 1.75 * pow(u, 0.62) * (1.0 - u * u);
  let d = abs(q.y) - half;
  if (d > 0.1 || abs(q.x) > 1.0) { return o; }
  let fade = 1.0 - smoothstep(0.75, 1.0, s.t);
  let across = q.y / max(half, 0.05);
  let lit = 0.8 + 0.45 * sat(across * 0.5 + 0.5) + 0.25 * u;
  let col = mix(PAL[P].hot.rgb, PAL[P].fringe.rgb, smoothstep(0.35, 0.95, u)) * lit * 0.75;
  let soft = (0.04 + 0.22 * pow(sat(abs(across)), 3.0) + 0.14 * smoothstep(0.7, 1.0, u)) * s.k;
  over(&o, col * 0.75, soft * 0.8, cov(d, w) * fade);
  over(&o, col * 1.6, 0.75, cov(abs(d) - 0.014, w) * fade * smoothstep(0.03, 0.2, u));
  over(&o, PAL[P].core.rgb, 0.25, cov(abs(q.y) - 0.01, w) * step(u, 0.75) * fade);
  return o;
}

// a chat line as a small card: a round avatar and two strokes, nothing readable
fn card(s : Sp, q : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let p = q * vec2f(2.8, 1.0);
  let d = sdBox(p, vec2f(2.45, 0.62)) - 0.3;
  if (d > 0.1) { return o; }
  let fade = smoothstep(0.0, 0.1, s.t) * (1.0 - smoothstep(0.75, 1.0, s.t));
  let h = hash11(u32(s.seed * 4096.0));
  over(&o, vec3f(0.018, 0.016, 0.026), 0.82, cov(d, w * 2.8) * fade);
  over(&o, vec3f(0.5, 0.45, 0.65), 0.5, cov(abs(d) - 0.03, w * 2.8) * fade);
  let av = select(select(vec3f(0.2, 0.75, 0.6), vec3f(0.9, 0.55, 0.12), h > 0.33), vec3f(0.75, 0.2, 0.55), h > 0.66);
  over(&o, av, 1.0, cov(length(p - vec2f(-1.9, 0.0)) - 0.44, w * 2.8) * fade);
  over(&o, av * 1.2, 1.0, cov(sdBox(p - vec2f(-0.55 + h * 0.3, 0.28), vec2f(0.65 + h * 0.3, 0.07)) - 0.07, w * 2.8) * fade);
  over(&o, vec3f(0.62, 0.62, 0.68), 1.0, cov(sdBox(p - vec2f(0.35 + h * 0.35, -0.24), vec2f(1.55 + h * 0.35, 0.07)) - 0.07, w * 2.8) * fade);
  return o;
}

// square-holed gold coin, flipping
fn coin(s : Sp, q : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let P = s.pal;
  let flip = cos(frame.time.x * 11.0 + s.seed * 40.0);
  let sx = max(abs(flip), 0.14);
  let p = vec2f(q.x / sx, q.y);
  let r = length(p); if (r > 1.1) { return o; }
  let fade = 1.0 - smoothstep(0.75, 1.0, s.t);
  let ww = w / sx;
  over(&o, PAL[P].deep.rgb, 0.95, cov(r - 1.0, ww) * fade);
  over(&o, PAL[P].alt.rgb * (1.3 + 1.6 * sat(flip)), 1.0, cov(r - 0.9, ww) * fade);
  over(&o, PAL[P].alt.rgb * 0.45, 1.0, cov(abs(r - 0.68) - 0.05, ww) * fade);
  let sq0 = sdBox(p, vec2f(0.24));
  over(&o, PAL[P].alt.rgb * 2.8, 1.0, cov(sq0 - 0.09, ww) * fade);
  over(&o, PAL[P].deep.rgb, 1.0, cov(sq0, ww) * fade);
  over(&o, PAL[P].core.rgb * 4.0, 1.0, cov(abs(p.x + p.y * 0.6 - 0.45 * flip) - 0.07, ww) * cov(r - 0.88, ww) * step(0.6, flip) * fade);
  return o;
}

// slot symbols: 0 seven, 1 cherry, 2 bar, 3 star, 4 dud
fn symbolD(q : vec2f, id : i32) -> f32 {
  switch (id) {
    case 0 {
      var d = sdSeg(q, vec2f(-0.5, 0.6), vec2f(0.55, 0.6)) - 0.17;
      return min(d, sdSeg(q, vec2f(0.55, 0.6), vec2f(-0.14, -0.66)) - 0.19);
    }
    case 1 {
      var d = length(q - vec2f(-0.34, -0.34)) - 0.32;
      d = min(d, length(q - vec2f(0.4, -0.44)) - 0.32);
      d = min(d, sdSeg(q, vec2f(-0.3, -0.05), vec2f(0.2, 0.62)) - 0.07);
      d = min(d, sdSeg(q, vec2f(0.38, -0.14), vec2f(0.2, 0.62)) - 0.07);
      return min(d, sdSeg(q, vec2f(0.2, 0.62), vec2f(0.55, 0.7)) - 0.1);
    }
    case 2 {
      var d = sdBox(q - vec2f(0.0, 0.44), vec2f(0.62, 0.13));
      d = min(d, sdBox(q, vec2f(0.72, 0.13)));
      return min(d, sdBox(q + vec2f(0.0, 0.44), vec2f(0.62, 0.13)));
    }
    case 3 {
      let a = atan2(q.x, q.y); let seg = TAU / 5.0;
      let b = abs(a - seg * floor(a / seg + 0.5)) / seg * 2.0;
      return length(q) - mix(0.86, 0.38, b);
    }
    case 5 {
      return max(length(q) - 0.74, -sdBox(q, vec2f(0.2)));
    }
    case 6 {
      var d = sdBox(q - vec2f(0.0, 0.2), vec2f(0.76, 0.17));
      d = min(d, sdBox(q - vec2f(-0.56, -0.36), vec2f(0.13, 0.42)));
      return min(d, sdBox(q - vec2f(0.56, -0.36), vec2f(0.13, 0.42)));
    }
    case 7 {
      let p = vec2f(abs(q.x), q.y);
      return min(length(p - vec2f(0.33, 0.22)) - 0.42, sdSeg(p, vec2f(0.3, 0.02), vec2f(0.0, -0.52)) - 0.18 - 0.1 * sat(p.y + 0.4));
    }
    case 8 {
      let p = vec2f(abs(q.x), q.y);
      let head = min(length(q - vec2f(0.0, 0.16)) - 0.6, sdBox(q - vec2f(0.0, -0.4), vec2f(0.32, 0.25)));
      return max(max(head, 0.19 - length(p - vec2f(0.25, 0.08))), -sdBox(vec2f(abs(p.x - 0.13), q.y + 0.56), vec2f(0.035, 0.13)));
    }
    default {
      return min(sdSeg(q, vec2f(-0.5, -0.5), vec2f(0.5, 0.5)), sdSeg(q, vec2f(-0.5, 0.5), vec2f(0.5, -0.5))) - 0.14;
    }
  }
}
fn symbolInk(P : i32, id : i32) -> vec3f {
  if (id == 0) { return PAL[P].main.rgb * 3.2; }
  if (id == 1) { return PAL[P].main.rgb * 2.4 + PAL[P].hot.rgb; }
  if (id == 2) { return PAL[P].fringe.rgb * 4.0; }
  if (id == 3 || id == 5) { return PAL[P].alt.rgb * 3.2; }
  if (id == 6) { return PAL[P].hot.rgb * 3.0; }
  if (id == 7) { return PAL[P].fringe.rgb * 4.0; }
  if (id == 8) { return vec3f(0.75, 0.72, 0.8); }
  return vec3f(0.22, 0.2, 0.24);
}
fn symbol(s : Sp, q : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let id = i32(s.p0); let P = s.pal;
  let d = symbolD(q, id);
  let fade = 1.0 - smoothstep(0.7, 1.0, s.t);
  over(&o, PAL[P].deep.rgb, 0.95, cov(d - 0.13, w) * fade);
  over(&o, PAL[P].core.rgb * 3.0, 1.0, cov(d - 0.055, w) * fade);
  over(&o, symbolInk(P, id) * s.k, 1.0, cov(d, w) * fade);
  return o;
}

// one reel of the slot machine: neon frame, chasing bulbs, a spinning or stopped symbol. p0 = symbol, p1 = 1 while spinning
fn reel(s : Sp, q : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let P = s.pal; let T = frame.time.x;
  let box = sdBox(q, vec2f(0.82, 0.86)) - 0.1;
  let spin = s.p1 > 0.5;
  let fade = 1.0 - smoothstep(0.85, 1.0, s.t);
  over(&o, PAL[P].deep.rgb, 0.94, cov(box, w) * fade);
  if (!spin) { over(&o, PAL[P].deep.rgb + PAL[P].main.rgb * 0.35 * sq(sat(1.0 - length(q))), 1.0, cov(box + 0.14, w) * fade); }
  // window
  let win = sdBox(q, vec2f(0.64, 0.68));
  if (win < 0.0) {
    var id = i32(s.p0); var p = q * 1.5;
    if (spin) {
      let y = q.y * 1.15 + T * 6.0 + s.seed * 4.0;
      id = 5 + i32(floor(y)) % 4;
      p = vec2f(q.x * 1.5, (fract(y) - 0.5) * 2.4);
      let d = symbolD(p * vec2f(1.0, 0.55), id);
      over(&o, symbolInk(P, id) * 0.7, 0.85, cov(d, 0.14) * fade);
      over(&o, PAL[P].hot.rgb * 2.0, 0.6, cov(abs(fract(q.x * 5.0 + s.seed) - 0.5) - 0.06, 0.05) * step(0.5, fract(y * 2.3 + q.x * 3.0)) * fade);
    } else {
      let d = symbolD(p, id);
      over(&o, PAL[P].core.rgb * 3.0, 1.0, cov(d - 0.08, w * 1.5) * fade);
      over(&o, symbolInk(P, id) * s.k, 1.0, cov(d, w * 1.5) * fade);
    }
  }
  over(&o, PAL[P].main.rgb * 3.6, 1.0, cov(abs(box + 0.07) - 0.05, w) * fade);
  over(&o, PAL[P].core.rgb * 4.0, 1.0, cov(abs(box + 0.07) - 0.014, w) * fade);
  // bulbs
  let a = atan2(q.y, q.x) / TAU * 18.0;
  let on = step(0.5, fract((floor(a) + floor(T * 9.0)) / 3.0));
  over(&o, mix(PAL[P].alt.rgb * 0.5, PAL[P].alt.rgb * 6.0, on), 1.0, cov(abs(box - 0.01) - 0.045, w) * step(abs(fract(a) - 0.5), 0.2) * fade);
  return o;
}

// rocket, nose toward +x
fn rocket(s : Sp, q : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let P = s.pal; let p = vec2f(q.x, q.y * 0.5);       // the quad is twice as long as wide
  let body = sdBox(p - vec2f(-0.06, 0.0), vec2f(0.56, 0.13)) - 0.035;
  let nose = max(length(vec2f((p.x - 0.5) * 0.42, p.y)) - 0.165, 0.5 - p.x);
  let fin = max(max(abs(p.y) - (-0.42 - p.x) * 0.9 - 0.14, -0.86 - p.x), p.x + 0.38);
  let d = min(min(body, nose), fin);
  over(&o, PAL[P].deep.rgb * 0.4, 1.0, cov(d - 0.05, w));
  over(&o, vec3f(0.16, 0.17, 0.19) * (0.7 + 1.3 * sat(p.y * 5.0 + 0.4)), 1.0, cov(min(body, fin), w));
  over(&o, PAL[P].ember.rgb * (0.9 + 1.4 * sat(p.y * 6.0 + 0.4)), 1.0, cov(nose, w));
  over(&o, PAL[P].hot.rgb * 2.4, 1.0, cov(abs(p.x - 0.22) - 0.035, w) * cov(body, w));
  over(&o, PAL[P].main.rgb * 4.0, 1.0, cov(abs(p.x + 0.66) - 0.04, w) * cov(body - 0.03, w));
  return o;
}

// tracer round: hot slug at +x with a thin tail
fn bullet(s : Sp, q : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let P = s.pal; let x = q.x; let y = q.y;
  let tail = 0.34 * sat((x + 1.0) / 1.7);
  let d = abs(y) - tail * sq(sat((x + 1.0) / 1.7));
  over(&o, PAL[P].fringe.rgb * 2.4, 0.8, cov(d - 0.16 * sat(x + 0.9), w * 2.0) * step(x, 0.75));
  over(&o, PAL[P].main.rgb * 3.6, 0.95, cov(d, w) * step(x, 0.75));
  let head = length(vec2f((x - 0.7) * 2.6, y)) - 0.52;
  over(&o, PAL[P].deep.rgb, 0.9, cov(head - 0.14, w));
  over(&o, PAL[P].hot.rgb * 4.0, 1.0, cov(head, w));
  over(&o, PAL[P].core.rgb * 9.0 * s.k, 1.0, cov(min(head + 0.2, abs(y) - 0.09 * sat(x + 0.4)), w) * step(x, 0.85));
  return o;
}

// muzzle flash: barrel at x = -1, three forward spikes and two side jets
fn muzzle(s : Sp, q : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let P = s.pal; let t = s.t;
  let p = q - vec2f(-0.62, 0.0);
  let a = atan2(p.y, p.x); let r = length(p);
  var edge = 0.16;
  for (var k = 0; k < 5; k++) {
    var ang = 0.0; var len = 1.55; var wid = 0.22;
    if (k == 1) { ang = 0.42; len = 0.9; wid = 0.18; }
    if (k == 2) { ang = -0.42; len = 0.95; wid = 0.18; }
    if (k == 3) { ang = 1.6; len = 0.72; wid = 0.15; }
    if (k == 4) { ang = -1.6; len = 0.68; wid = 0.15; }
    len *= 0.8 + 0.4 * hash11(u32(s.seed * 511.0) + u32(k));
    let d = angDiff(a, ang);
    edge = max(edge, len * sat(1.0 - d / wid * 0.85));
  }
  let cover = aa(r, edge * (1.0 - t * t * 0.5), w) * aa(t * 0.9 - 0.1, r, w);
  let rel = r / max(edge, 0.01);
  var c = PAL[P].fringe.rgb * 2.2;
  if (rel < 0.82) { c = PAL[P].main.rgb * 3.2; }
  if (rel < 0.58) { c = PAL[P].hot.rgb * 4.6; }
  if (rel < 0.32) { c = PAL[P].core.rgb * 9.0; }
  over(&o, c * s.k, 0.96, cover);
  return o;
}

// wind blade: a thin, very sharp crescent travelling toward +x
fn windblade(s : Sp, q : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let P = s.pal; let t = s.t;
  let outer = length(q * vec2f(1.05, 1.0) - vec2f(-0.08, 0.0)) - 0.93;
  let innerD = length(q - vec2f(-0.52, 0.0)) - 0.98;
  let d = max(outer, -innerD);
  let fade = 1.0 - smoothstep(0.55, 1.0, t);
  let streak = nz(vec2f(q.y * 0.6 + s.seed, q.x * 0.12 - frame.time.x * 2.0)).r;
  over(&o, PAL[P].deep.rgb, 0.7, cov(d - 0.06, w) * fade);
  over(&o, PAL[P].main.rgb * 2.4 * s.k, 0.85, cov(d, w) * fade);
  over(&o, PAL[P].hot.rgb * 3.4 * s.k, 1.0, cov(d, w) * cov(-outer - 0.13, w) * fade);
  over(&o, PAL[P].core.rgb * 5.0 * s.k, 1.0, cov(d, w) * cov(-outer - 0.05, w) * fade);
  // loose air lines behind
  let line = cov(abs(fract(q.y * 4.0 + s.seed) - 0.5) - 0.07, w * 4.0) * step(q.x, 0.0) * step(0.55, streak) * step(abs(q.y), 0.8) * sat(q.x + 1.0);
  over(&o, PAL[P].hot.rgb * 2.2, 0.75, line * fade);
  return o;
}

// near-black smoke puff with a thin burning rim; p0 > 0 gives a pale powder smoke instead
fn smoke(s : Sp, q : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let P = s.pal; let t = s.t;
  let a = atan2(q.y, q.x);
  let n = nz(q * 0.34 + vec2f(s.seed, s.seed * 3.0 - t * 0.2)).r;
  let lobes = 0.62 + 0.2 * abs(sin(a * 2.5 + s.seed * 20.0)) + (n - 0.5) * 0.55;
  let d = length(q) - lobes;
  let keep = step(smoothstep(0.3, 1.0, t), nz(q * 0.8 + s.seed * 7.0).g + 0.06);
  let k = (1.0 - smoothstep(0.55, 1.0, t)) * keep;
  if (s.p0 > 1.5) {
    // moss: a matte tuft, lit by the sun like the stone it grows on
    let tuft = nz(q * 1.4 + s.seed * 9.0).a;
    let m = length(q * vec2f(1.0, 1.7)) - 0.6 - (tuft - 0.5) * 0.7;
    let green = vec3f(0.07, 0.17, 0.025) * (0.6 + 1.2 * tuft) * (frame.sunColor.rgb * (0.05 + 0.08 * sat(q.y + 0.4)) + frame.skyAmbient.rgb * 0.6);
    over(&o, green, 1.0, cov(m, w * 2.0));
  } else if (s.p0 > 0.5) {
    // dust and powder smoke: lit by the same sun and sky as the ground, no edge anywhere. p1 = 1 greys it (gun smoke)
    let albedo = mix(vec3f(0.56, 0.40, 0.275), vec3f(0.36, 0.34, 0.33), s.p1);
    let fine = nz(q * 0.85 + vec2f(s.seed * 5.0, -t * 0.35)).r;
    let puff = sat((lobes + 0.18 - length(q)) / 0.55) * sat(0.35 + 1.5 * (fine - 0.25)) * (1.0 - smoothstep(0.35, 1.0, t));
    let lit = albedo * (frame.sunColor.rgb * (0.035 + 0.05 * sat(q.y * 0.8 + 0.4)) + frame.skyAmbient.rgb * 0.45);
    over(&o, lit, 0.8, puff * puff * (3.0 - 2.0 * puff));
  } else {
    over(&o, PAL[P].main.rgb * 1.8, 0.8, cov(d - 0.035, w) * k * (1.0 - t));
    over(&o, PAL[P].deep.rgb * 0.12, 0.82, cov(d + 0.035, w) * k);
  }
  return o;
}

// funnel of spiralling wind bands; q.y bottom to top
fn tornado(s : Sp, q : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let P = s.pal; let T = frame.time.x;
  let h = q.y * 0.5 + 0.5;
  let grow = sat(s.p1);                                   // 0..1 spin-up
  let half = mix(0.16, 0.92, pow(h, 1.35)) * (0.35 + 0.65 * grow);
  let x = (q.x + sin(h * 7.0 - T * 6.0) * 0.07 * (1.0 - h * 0.4)) / max(half, 0.01);
  if (abs(x) > 1.25 || h > 0.99 * grow + 0.01) { return o; }
  let turn = asin(clamp(x, -1.0, 1.0)) / PI;              // wraps the bands around the funnel
  over(&o, PAL[P].main.rgb * 0.9, 0.3, cov(abs(x) - 1.0, 0.04) * sat(h * 5.0) * (0.35 + 0.65 * abs(x)));
  for (var k = 0; k < 2; k++) {
    let front = k == 1;
    let u = select(1.0 - turn, turn, front);
    let v = h * select(5.0, 6.5, front) - T * select(2.2, 3.4, front) + u * 0.9 + s.seed;
    let band = abs(fract(v) - 0.5);
    let gap = nz(vec2f(u * 0.5 - T * 1.3, floor(v) * 0.37 + f32(k) * 0.5)).r;
    let cut = step(0.34, gap) * step(abs(x), 1.0 + 0.22 * step(0.62, gap));
    let th = select(0.13, 0.19, front) * (0.5 + gap);
    let cover = cov(band - th, 0.03) * cut * sat(h * 9.0);
    if (front) {
      over(&o, PAL[P].deep.rgb, 0.75, cov(band - th - 0.07, 0.03) * cut * sat(h * 9.0));
      over(&o, PAL[P].main.rgb * 2.0, 0.85, cover);
      over(&o, PAL[P].hot.rgb * 2.8, 0.95, cov(band - th * 0.55, 0.03) * cut * sat(h * 9.0));
      over(&o, PAL[P].core.rgb * 4.0, 1.0, cov(band - th * 0.2, 0.02) * cut * step(0.55, gap) * sat(h * 9.0));
    } else { over(&o, PAL[P].fringe.rgb * 1.6, 0.55, cover); }
  }
  return o;
}

// stone wall: four boulders wide, coursed and jagged, shot out of the ground with amber heat in the joints; p0 = damage 0..1
fn wall(s : Sp, q : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let P = s.pal; let dmg = s.p0;
  let y = q.y * 0.5 + 0.5;                                // 0 ground, 1 top of the quad
  let rise = sat(s.p1);
  let jag = nz(vec2f(q.x * 0.9 + s.seed, 0.37)).a;
  let top = (0.93 - 0.3 * q.x * q.x - 0.22 * jag) * rise;
  let lean = (nz(vec2f(y * 1.3 + s.seed, 0.7)).a - 0.5) * 0.2;
  let side = abs(q.x + lean * 0.5) - (0.93 - 0.16 * y);
  let d = max(max(side, (y - top) * 2.0), -y * 2.0);
  if (d > 0.1) { return o; }
  over(&o, PAL[P].deep.rgb * 0.35, 1.0, cov(d - 0.06, w * 2.0));
  // coursed blocks: each row is offset from the one below
  let v = y * 3.3 + lean * 1.4 + s.seed;
  let row = floor(v);
  let u = q.x * 1.55 + hash11(u32(row + 40.0)) + (y - 0.5) * (hash11(u32(row + 90.0)) - 0.5);
  let h = hash33(vec3i(i32(floor(u)), i32(row), i32(s.seed * 77.0)));
  let grain = nz(q * vec2f(0.8, 1.1) + s.seed + h.x).g;
  var c = PAL[P].alt.rgb * (0.55 + 0.75 * h.x + 0.5 * grain);
  let fu = fract(u); let fv = fract(v);
  if (fv > 0.74 || fu > 0.8) { c *= 1.7; }                // chamfer that catches the low sun
  if (fv < 0.2) { c *= 0.6; }
  over(&o, c, 1.0, cov(d, w * 2.0));
  let joint = min(min(fv, 1.0 - fv) / 3.3, min(fu, 1.0 - fu) / 1.55);
  over(&o, PAL[P].deep.rgb * 0.5, 1.0, cov(joint - 0.012, w) * cov(d, w));
  let vn = voronoi2(q * vec2f(2.3, 2.0) + s.seed * 5.0);
  let crack = cov(vn.y - 0.012 - 0.07 * dmg, w * 2.0) * cov(d + 0.06, w) * step(vn.z, 0.22 + dmg * 0.75);
  over(&o, PAL[P].ember.rgb * (2.2 + 2.2 * dmg), 1.0, crack);
  return o;
}

// golden staff along x with banded caps
fn staff(s : Sp, q : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let P = s.pal; let x = q.x; let y = q.y;
  let cap = step(0.84, abs(x));
  let half = mix(0.34, 0.54, cap);
  let fade = 1.0 - smoothstep(0.7, 1.0, s.t);
  let d = max(abs(y) - half, abs(x) - 0.99);
  over(&o, PAL[P].main.rgb * 1.2 * sq(sat(1.0 - abs(y))), 0.0, sat(1.0 - abs(x)) * fade + 0.0);
  over(&o, PAL[P].deep.rgb, 1.0, cov(d - 0.14, w * 3.0) * fade);
  var c = mix(PAL[P].fringe.rgb * 2.4, PAL[P].main.rgb * 2.0, cap);
  if (y > -0.04) { c = mix(PAL[P].fringe.rgb * 3.6, PAL[P].hot.rgb * 3.2, cap); }
  over(&o, c, 1.0, cov(d, w * 3.0) * fade);
  over(&o, PAL[P].core.rgb * 4.0, 1.0, cov(abs(y - 0.14) - 0.06, w * 3.0) * cov(d, w) * fade);
  over(&o, PAL[P].hot.rgb * 3.6, 1.0, cov(abs(abs(x) - 0.82) - 0.014, w) * cov(d - 0.02, w * 3.0) * fade);
  return o;
}

// whiff: a pale, hollow, broken arc of displaced air. No flash, no core: nothing was touched
fn swoosh(s : Sp, q : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let t = s.t;
  let r = length(q); let a = atan2(q.y, q.x);
  let head = mix(-0.2, 1.25, sat(t * 3.0)); let tail = mix(-1.5, 1.15, smoothstep(0.15, 1.0, t));
  if (a > head || a < tail) { return o; }
  let u = sat((a - tail) / max(head - tail, 0.01));
  let half = 0.11 * sin(u * PI) * (1.0 - t * 0.5);
  let d = abs(r - 0.8) - half;
  let gap = step(0.34, nz(vec2f(a * 0.9, s.seed)).r);
  over(&o, PAL[2].deep.rgb, 0.45, cov(d - 0.03, w) * gap * (1.0 - t));
  over(&o, vec3f(0.75, 0.78, 0.84), 0.5, cov(d, w) * gap * (1.0 - t * t));
  over(&o, vec3f(0.62, 0.66, 0.74), 0.45, cov(abs(r - 0.57) - half * 0.28, w) * step(0.55, u) * (1.0 - t));
  return o;
}

// counter stance: a turning hexagonal frost mirror around the body
fn stance(s : Sp, q : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let P = s.pal; let T = frame.time.x;
  let p = q;
  let r = length(p); if (r > 1.15) { return o; }
  let a = atan2(p.y, p.x) + T * 0.5;
  let seg = TAU / 6.0;
  let hx = cos(floor(0.5 + a / seg) * seg - a) * r;
  let grow = sat(s.p1);
  let R = 0.92 * (0.6 + 0.4 * grow);
  over(&o, PAL[P].main.rgb * 0.7 * sq(sat(1.0 - abs(hx - R) / 0.34)), 0.0, grow);
  over(&o, PAL[P].deep.rgb, 0.8, cov(abs(hx - R) - 0.07, w) * grow);
  over(&o, PAL[P].hot.rgb * 2.6 * s.k, 0.95, cov(abs(hx - R) - 0.035, w) * grow);
  over(&o, PAL[P].core.rgb * 4.5 * s.k, 1.0, cov(abs(hx - R + 0.012) - 0.01, w) * grow);
  over(&o, PAL[P].hot.rgb * 1.8, 0.7, cov(abs(hx - R + 0.14) - 0.01, w) * step(0.4, fract(a / seg * 3.0 - T)) * grow);
  // an ice spike at each corner
  let ca = a - seg * floor(a / seg) - seg * 0.5;
  let tip = vec2f(cos(ca), sin(ca)) * r - vec2f(R * 1.14, 0.0);
  let spike = abs(tip.x) * 0.45 + abs(tip.y) * 1.8 - 0.085;
  over(&o, PAL[P].hot.rgb * 3.2 * s.k, 1.0, cov(spike, w) * grow);
  return o;
}

// one upright round, for the reload count; p0 = 1 when loaded
fn cartridge(s : Sp, q : vec2f, w : f32) -> Cel {
  var o = Cel(vec3f(0.0), 0.0);
  let P = s.pal;
  let p = vec2f(q.x * 0.5, q.y);
  let body = sdBox(p - vec2f(0.0, -0.25), vec2f(0.24, 0.58)) - 0.02;
  let tip = max(length(vec2f(p.x, (p.y - 0.34) * 0.5)) - 0.25, 0.34 - p.y);
  let rim = sdBox(p - vec2f(0.0, -0.87), vec2f(0.29, 0.07));
  let d = min(min(body, tip), rim);
  let fade = 1.0 - smoothstep(0.7, 1.0, s.t);
  over(&o, PAL[P].deep.rgb * 0.5, 0.95, cov(d - 0.1, w) * fade);
  if (s.p0 > 0.5) {
    over(&o, PAL[P].main.rgb * (1.6 + 1.2 * step(p.x, 0.0)), 1.0, cov(min(body, rim), w) * fade);
    over(&o, PAL[P].ember.rgb * (1.6 + 1.6 * step(p.x, 0.0)), 1.0, cov(tip, w) * fade);
    over(&o, PAL[P].core.rgb * 5.0, 1.0, cov(abs(p.x + 0.11) - 0.035, w) * cov(body, w) * fade);
  } else {
    over(&o, PAL[P].hot.rgb * 1.2, 0.8, cov(abs(d) - 0.035, w) * fade);
  }
  return o;
}
