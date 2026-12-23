#include <frame>
#include <common>
#include <post.tonemap>
// The one output pass: lens effects, bloom, exposure, grade, tone map, anime screen language, grain, canvas encoding.
struct U {
  look : vec4f,        // x exposure (user * kick), y saturation, z bloom strength, w sharpen
  hdr : vec4f,         // x peak (paper white units), y canvas value of paper white, z peak nits, w paper white nits
  chroma : vec4f,      // x amount, y radial blur amount, zw radial centre uv
  flash : vec4f,       // rgb additive scene light, w desaturation
  lines : vec4f,       // x amount, y drawing number, zw centre uv
  impact : vec4f,      // x amount, y drawing (0 ink on paper, 1 inverted, 2 two colour), zw hit uv
  impactColor : vec4f, // rgb energy colour, w drawing seed
  focus : vec4f,       // x amount, y focus distance, z letterbox 0..1, w test pattern
};
@group(1) @binding(0) var<uniform> u : U;
@group(1) @binding(1) var src : texture_2d<f32>;
@group(1) @binding(2) var bloomTex : texture_2d<f32>;
@group(1) @binding(3) var haloTex : texture_2d<f32>;
@group(1) @binding(4) var glareTex : texture_2d<f32>;
@group(1) @binding(5) var distortTex : texture_2d<f32>;
@group(1) @binding(6) var linTex : texture_2d<f32>;
@group(1) @binding(7) var albedoTex : texture_2d<f32>;
override HDR : bool = false;

struct O { @builtin(position) p : vec4f, @location(0) uv : vec2f };
@vertex fn vs(@builtin(vertex_index) i : u32) -> O { var o : O; o.p = fsTriangle(i); o.uv = vec2f(o.p.x * 0.5 + 0.5, 0.5 - o.p.y * 0.5); return o; }

// mirrored at the borders, so lens offsets never smear the edge row into stripes
fn tex(uv : vec2f) -> vec3f { return max(textureSampleLevel(src, sLinear, vec2f(1.0) - abs(vec2f(1.0) - abs(uv)), 0.0).rgb, vec3f(0.0)); }
fn depthAt(uv : vec2f) -> f32 {
  let d = vec2i(textureDimensions(linTex));
  return textureLoad(linTex, clamp(vec2i(uv * vec2f(d)), vec2i(0), d - 1), 0).r;
}
fn isFighter(uv : vec2f) -> bool {
  let d = vec2i(textureDimensions(albedoTex));
  let id = u32(textureLoad(albedoTex, clamp(vec2i(uv * vec2f(d)), vec2i(0), d - 1), 0).a * 255.0 + 0.5);
  return id >= 10u && id <= 15u;
}

fn sceneColor(uv : vec2f) -> vec3f {
  // refraction and chroma split from the distortion buffer
  let d = textureSampleLevel(distortTex, sLinear, uv, 0.0);
  // any number of overlapping ripples bends the picture by 2.6 % at most, and always smoothly: a per-pixel depth test
  // here would cut every silhouette inside the ripple
  let border = min(min(uv.x, 1.0 - uv.x), min(uv.y, 1.0 - uv.y));
  var off = d.rg / (1.0 + length(d.rg) / 0.026) * smoothstep(0.0, 0.07, border);
  var split = d.b / (1.0 + abs(d.b));
  if (abs(off.x) + abs(off.y) + abs(split) < 2e-4) { off = vec2f(0.0); split = 0.0; }
  let p = uv + off;
  // lens fringe grows toward the corners and stays a few pixels wide even at full strength
  let rc = uv - 0.5;
  let radial = rc * dot(rc, rc) * u.chroma.x * 0.014;
  let cs = radial + off * split * 0.35 + vec2f(split * 0.0012, 0.0);
  var c : vec3f;
  let lensed = abs(cs.x) + abs(cs.y) > 0.25 * frame.outRes.z;
  if (u.chroma.y > 0.002) {
    let to = (u.chroma.zw - uv) * u.chroma.y * 0.065 * smoothstep(0.06, 0.45, length((uv - u.chroma.zw) * vec2f(frame.misc.y, 1.0)));   // the point of impact stays sharp
    let n = ign(uv * frame.outRes.xy, f32(frame.counts.z));
    var s = vec3f(0.0);
    for (var i = 0; i < 9; i++) {
      let q = p + to * ((f32(i) + n) / 9.0);
      s += vec3f(tex(q + cs).r, tex(q).g, tex(q - cs).b);
    }
    c = s / 9.0;
  } else if (lensed) {
    c = vec3f(tex(p + cs).r, tex(p).g, tex(p - cs).b);
  } else {
    c = tex(p);
    if (u.look.w > 0.0) {
      // contrast adaptive sharpening after TAA
      let t = frame.res.zw;
      let n = tex(p + vec2f(0.0, -t.y)); let s = tex(p + vec2f(0.0, t.y));
      let w = tex(p + vec2f(-t.x, 0.0)); let e = tex(p + vec2f(t.x, 0.0));
      let lo = min(min(n, s), min(w, min(e, c))); let hi = max(max(n, s), max(w, max(e, c)));
      let sharp = c + (c * 4.0 - n - s - w - e) * u.look.w / (1.0 + luma(c) * 1.5);
      c = clamp(sharp, lo, hi);
    }
  }
  // background-only focus
  if (u.focus.x > 0.01) {
    let z = depthAt(p);
    let coc = smoothstep(u.focus.y + 1.2, u.focus.y + 9.0, z) * u.focus.x;
    if (coc > 0.01) {
      let rad = coc * 0.008;
      let a0 = ign(uv * frame.outRes.xy, 3.0) * TAU;
      var s = c; var w = 1.0;
      for (var i = 0; i < 12; i++) {
        let a = a0 + f32(i) * 2.39996;
        let q = p + vec2f(cos(a) / frame.misc.y, sin(a)) * rad * sqrt((f32(i) + 0.5) / 12.0);
        let k = select(0.0, 1.0, depthAt(q) > u.focus.y + 1.0);
        s += tex(q) * k; w += k;
      }
      c = s / w;
    }
  }
  return c;
}

// ---- impact frame: a drawing, not a filter ----
fn inkLum(uv : vec2f) -> f32 { let c = luma(tex(uv)) * u.look.x * frame.sunColor.w; return c / (1.0 + c); }
fn hatch(px : vec2f, angle : f32, pitch : f32, duty : f32, wob : f32) -> f32 {
  let d = dot(px, vec2f(cos(angle), sin(angle))) + vnoise2(px * 0.02) * wob;
  return select(0.0, 1.0, abs(fract(d / pitch) - 0.5) < duty * 0.5);
}
fn drawImpact(uv : vec2f, scene : vec3f, peak : f32) -> vec3f {
  let unit = frame.outRes.y / 720.0;          // line weights in 720p pixels
  let px = uv * frame.outRes.xy / unit;
  let seed = u.impactColor.w;
  let asp = vec2f(frame.misc.y, 1.0);
  let d = (uv - u.impact.zw) * asp;
  let r = length(d);
  let a = atan2(d.y, d.x);
  // hand wobble, redrawn every drawing
  let wob = vec2f(vnoise2(px * 0.045 + seed * 13.1), vnoise2(px * 0.045 + seed * 29.7)) - 0.5;
  let st = frame.outRes.zw * unit * 1.6;
  let q = uv + wob * st * 2.0;
  let l = inkLum(q);
  let lx = inkLum(q + vec2f(st.x, 0.0)) - inkLum(q - vec2f(st.x, 0.0));
  let ly = inkLum(q + vec2f(0.0, st.y)) - inkLum(q - vec2f(0.0, st.y));
  let edge = length(vec2f(lx, ly));
  let z = depthAt(q);
  let zn = depthAt(q + vec2f(st.x, 0.0)) + depthAt(q - vec2f(st.x, 0.0)) + depthAt(q + vec2f(0.0, st.y)) + depthAt(q - vec2f(0.0, st.y));
  let ledge = abs(zn - 4.0 * z) / (z + 0.3);
  let fighter = isFighter(q);
  let energy = max3(tex(q)) * u.look.x * frame.sunColor.w;
  var ink = 0.0;
  if (fighter) {
    // solid blacks, one hatched half tone, clean paper highlights, a heavy silhouette line
    if (l < 0.27) { ink = 1.0; }
    else if (l < 0.44) { ink = hatch(px, 0.72, 5.0, 0.48, 3.0); }
    if (edge > 0.2 || ledge > 0.06) { ink = 1.0; }
    let k = st * 3.2;
    if (!(isFighter(q + vec2f(k.x, 0.0)) && isFighter(q - vec2f(k.x, 0.0)) && isFighter(q + vec2f(0.0, k.y)) && isFighter(q - vec2f(0.0, k.y)))) { ink = 1.0; }
  } else {
    let k = st * 3.2;
    let rim = isFighter(q + vec2f(k.x, 0.0)) || isFighter(q - vec2f(k.x, 0.0)) || isFighter(q + vec2f(0.0, k.y)) || isFighter(q - vec2f(0.0, k.y));
    // background is kept sparse: contour lines and broken hatching in the deep shade only
    if (z < 60.0 && l < 0.07) { ink = hatch(px, -0.55, 8.0, 0.34, 9.0) * step(0.34, vnoise2(px * vec2f(0.013, 0.05) + seed)); }
    if (ledge > 0.09 || (z < 40.0 && edge > 0.3)) { ink = 1.0; }
    // focus lines: long tapered wedges aimed at the hit
    for (var layer = 0; layer < 2; layer++) {
      let n = select(46.0, 137.0, layer == 1);
      let cell = a / TAU * n + seed * 0.37 + f32(layer) * 0.5;
      let h = hash33(vec3i(i32(floor(cell + 4000.0)), i32(seed), layer));
      if (h.x < select(0.42, 0.36, layer == 1)) {
        let r0 = 0.2 + 0.45 * h.y * h.y;
        let half = 0.5 * (0.2 + 0.75 * h.z) * sat((r - r0) / 0.55);
        if (abs(fract(cell) - 0.5) < half) { ink = 1.0; }
      }
    }
    if (rim) { ink = 0.0; }        // a paper halo separates figures from the lines
  }
  var hot = 0.0;
  if (energy > 3.5) { ink = select(0.0, 1.0, energy < 5.0); hot = 1.0; }
  // the burst at the point of contact: a jagged star with an inked edge
  let spikes = 13.0;
  let cell = a / TAU * spikes + seed * 0.61;
  let tri = 1.0 - abs(fract(cell) - 0.5) * 2.0;
  let len = hash21(vec2i(i32(floor(cell + 100.0)), i32(seed)));
  let br = 0.035 + pow(tri, 3.0) * (0.05 + 0.13 * len) + vnoise2(vec2f(a * 9.0, seed)) * 0.012;
  if (r < br) { ink = 0.0; hot = 1.0; } else if (r < br * 1.22 + 0.006) { ink = 1.0; }

  let tint = u.impactColor.rgb / max(max3(u.impactColor.rgb), 1e-3);
  var paper = vec3f(0.93, 0.92, 0.89);
  var pen = vec3f(0.006, 0.004, 0.008);
  let white = vec3f(min(peak, 2.4));
  if (u.impact.y > 1.5) {
    paper = tint * 0.82 + 0.06;
    pen = tint * 0.012;
  }
  var col = mix(paper, pen, ink);
  if (hot > 0.5 && ink < 0.5) { col = white; }
  if (u.impact.y > 0.5 && u.impact.y < 1.5) {
    // inverted drawing: white line work on black, the burst stays black in white
    col = mix(pen, paper, ink);
    if (hot > 0.5 && ink < 0.5) { col = select(white, pen, r < br * 0.55); }
  }
  return mix(scene, col, u.impact.x);
}

// ---- manga speed lines, animated on twos ----
fn speedLines(uv : vec2f, c : vec3f, peak : f32) -> vec3f {
  let asp = vec2f(frame.misc.y, 1.0);
  let d = (uv - u.lines.zw) * asp;
  let r = length(d);
  let n = 260.0;
  let cell = (atan2(d.y, d.x) / TAU + 0.5) * n;
  let id = i32(floor(cell));
  let h = hash33(vec3i(id, i32(u.lines.y), 5));
  if (h.x > 0.14 + 0.32 * u.lines.x) { return c; }
  // inked in from the frame edge (every side, wherever the focus is), aimed at the focus
  let e = length((uv - 0.5) * asp);
  let r0 = 0.36 + 0.4 * h.y + (1.0 - u.lines.x) * 0.2;
  if (e < r0 || r < 0.22) { return c; }
  let width = (0.14 + 0.55 * h.z * h.z) * sat((e - r0) / 0.4);
  let pxCell = n / (TAU * r * frame.outRes.y);        // one pixel, in cell units
  let dist = abs(fract(cell) - 0.5);
  let cover = sat((width * 0.5 - dist) / pxCell + 0.5) * sat(width / pxCell);
  let dark = hash21(vec2i(id, 31)) < 0.22;
  let col = select(vec3f(min(peak, 1.15)), vec3f(0.015, 0.01, 0.025), dark);
  return mix(c, col, cover * sat(u.lines.x * 1.8) * select(0.78, 0.7, dark));
}

// ---- calibration ----
fn testPattern(uv : vec2f) -> vec3f {      // returns display-linear Rec.2020 in paper-white units
  let peak = u.hdr.x; let pw = u.hdr.w;
  if (uv.y < 0.22) { return vec3f(uv.x * peak); }                                   // linear nit ramp 0..peak
  if (uv.y < 0.34) { return vec3f(floor(uv.x * 16.0) / 15.0); }                    // 16 steps up to paper white
  if (uv.y < 0.60) {                                                               // patches in nits, inner square +10 %
    var nits = array<f32, 9>(0.5, 5.0, 50.0, 100.0, 200.0, 400.0, 600.0, 1000.0, 2000.0);
    let i = i32(floor(uv.x * 9.0));
    let f = vec2f(fract(uv.x * 9.0), (uv.y - 0.34) / 0.26);
    if (f.x < 0.06 || f.x > 0.94 || f.y < 0.08 || f.y > 0.92) { return vec3f(0.0); }
    let inner = abs(f.x - 0.5) < 0.18 && abs(f.y - 0.5) < 0.2;
    return vec3f(min(nits[i] * select(1.0, 1.1, inner) / pw, peak));
  }
  // tone mapped ramps: grey, blue energy, crimson energy, gold; scene intensity 0.05 .. 40, log scale
  var cols = array<vec3f, 5>(vec3f(1.0), vec3f(0.07, 0.46, 1.0), vec3f(1.0, 0.115, 0.018), vec3f(1.0, 0.46, 0.05), vec3f(0.36, 0.2, 1.0));
  let row = i32(floor((uv.y - 0.60) / 0.08));
  let k = 0.05 * pow(800.0, uv.x);
  return toneMap(cols[clamp(row, 0, 4)] * k, peak);
}

fn toCanvas(c2020 : vec3f) -> vec3f {            // to the canvas primaries
  if (HDR) { return max(M2020_P3 * c2020, vec3f(0.0)); }
  return max(M2020_709 * c2020, vec3f(0.0));
}

@fragment fn fs(i : O) -> @location(0) vec4f {
  let uv = i.uv;
  let peak = u.hdr.x;
  var col : vec3f;                 // display linear, canvas primaries, 1.0 = paper white
  if (u.focus.w > 0.5) {
    col = toCanvas(testPattern(uv));
  } else {
    var c = sceneColor(uv);
    if (u.look.z > 0.0) {
      // energy conserving bloom, warm halation around hot things, streak and star on extreme ones
      let b = textureSampleLevel(bloomTex, sLinear, uv, 0.0).rgb;
      c = mix(c, b, u.look.z);
      let h = textureSampleLevel(haloTex, sLinear, uv, 0.0).rgb;
      let ex = u.look.x * frame.sunColor.w;
      c += vec3f(1.0, 0.30, 0.08) * max(luma(h) - 1.6 / ex, 0.0) * u.look.z * 0.55;
      c += textureSampleLevel(glareTex, sLinear, uv, 0.0).rgb * u.look.z * 0.7;
    }
    c *= u.look.x * frame.sunColor.w;
    c += u.flash.rgb;
    // grade in scene light so SDR and HDR share it
    // a little extra contrast around mid grey
    c *= pow(max(luma(c), 1e-4) / 0.18, 0.12);
    let Y = luma(c);
    let shade = 1.0 / (1.0 + sq(Y / 0.13));
    let lit = smoothstep(0.22, 1.1, Y);
    c *= mix(vec3f(1.0), vec3f(0.82, 0.97, 1.17), shade);
    c *= mix(vec3f(1.0), vec3f(1.055, 1.0, 0.92), lit);
    c += vec3f(0.0014, 0.0008, 0.0036) * shade;
    let Y2 = luma(c);
    let satAmt = u.look.y * 1.15 * (1.0 - u.flash.w);
    c = max(vec3f(Y2) + (c - Y2) * satAmt, vec3f(0.0));
    c *= mix(vec3f(1.0), vec3f(0.92, 0.95, 1.06), u.flash.w);
    let v = (uv - 0.5) * vec2f(frame.misc.y, 1.0) / length(vec2f(frame.misc.y, 1.0)) * 2.0;
    c *= 1.0 - 0.26 * smoothstep(0.45, 1.15, length(v));
    col = toCanvas(toneMap(c, peak));
    if (u.impact.x > 0.001) { col = drawImpact(uv, col, peak); }
    if (u.lines.x > 0.01 && u.impact.x < 0.001) { col = speedLines(uv, col, peak); }
  }
  col = min(col, vec3f(peak));
  var enc = linearToSrgb(col * u.hdr.y);
  if (u.focus.w < 0.5) {
    // fine grain, strongest in the mid tones, gone in pure black and in highlights
    let p = vec2u(i.p.xy);
    let g = hash33(vec3i(vec2i(p), i32(frame.counts.z & 1023u)));
    let l = sat(luma(enc));
    enc += (g.x + g.y - 1.0) * 0.022 * sqrt(l) * sat(1.0 - l);
    // triangular dither against banding in the sky
    let n = blueNoise(p, 1u);
    enc += (n.r + n.g - 1.0) * select(1.0 / 255.0, 1.0 / 1023.0, HDR);
  }
  // letterbox
  if (u.focus.z > 0.001) {
    let bar = u.focus.z * 0.105;
    let edge = min(uv.y, 1.0 - uv.y) - bar;
    enc *= sat(edge * frame.outRes.y + 0.5);
  }
  return vec4f(max(enc, vec3f(0.0)), 1.0);
}
