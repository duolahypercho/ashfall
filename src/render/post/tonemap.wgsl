// One tone curve family for SDR and HDR, after the structure of Gran Turismo 7's operator.
// Units: scene-linear in, display-linear out where 1.0 = paper white. `peak` is the display peak in the same units (1 in SDR).
// Input is Rec.709, output is Rec.2020 (the caller converts to the canvas primaries).
const M709_2020 = mat3x3f(0.627404, 0.069097, 0.016391,  0.329283, 0.919540, 0.088013,  0.043313, 0.011362, 0.895595);
const M2020_709 = mat3x3f(1.660491, -0.124550, -0.018151,  -0.587641, 1.132900, -0.100579,  -0.072850, -0.008349, 1.118730);
const M2020_P3 = mat3x3f(1.343578, -0.065297, 0.002822,  -0.282180, 1.075788, -0.019598,  -0.061399, -0.010491, 1.016777);
const PQ_UNIT : f32 = 0.02;     // 1.0 = 200 nits for the perceptual space

fn pqEnc(v : vec3f) -> vec3f {
  let p = pow(max(v, vec3f(0.0)), vec3f(0.1593017578));
  return pow((0.8359375 + 18.8515625 * p) / (1.0 + 18.6875 * p), vec3f(78.84375));
}
fn pqDec(v : vec3f) -> vec3f {
  let p = pow(max(v, vec3f(0.0)), vec3f(1.0 / 78.84375));
  return pow(max(p - 0.8359375, vec3f(0.0)) / (18.8515625 - 18.6875 * p), vec3f(1.0 / 0.1593017578));
}
fn toICtCp(c : vec3f) -> vec3f {
  let lms = vec3f(dot(c, vec3f(0.412109, 0.523926, 0.063965)), dot(c, vec3f(0.166748, 0.720459, 0.112793)), dot(c, vec3f(0.024170, 0.075439, 0.900391)));
  let p = pqEnc(lms * PQ_UNIT);
  return vec3f(0.5 * p.x + 0.5 * p.y, dot(p, vec3f(1.613770, -3.323486, 1.709717)), dot(p, vec3f(4.378174, -4.245605, -0.132568)));
}
fn fromICtCp(i : vec3f) -> vec3f {
  let p = vec3f(i.x + 0.008609 * i.y + 0.111030 * i.z, i.x - 0.008609 * i.y - 0.111030 * i.z, i.x + 0.560031 * i.y - 0.320627 * i.z);
  let l = pqDec(p) / PQ_UNIT;
  return vec3f(dot(l, vec3f(3.436607, -2.506452, 0.069845)), dot(l, vec3f(-0.791330, 1.983600, -0.192271)), dot(l, vec3f(-0.025950, -0.098914, 1.124864)));
}

// Toe below 0.18 (0.18 stays exactly put), straight line up to 0.5, then a soft shoulder that reaches paper white.
// HDR is the same curve plus an expansion that only starts above anything a lit surface or the sky produces,
// so the diffuse world is identical on both displays and only emitters and the sun go past paper white.
fn toneCurve(x : f32, peak : f32) -> f32 {
  if (x < 0.18) {
    let toe = 0.18 * pow(max(x, 0.0) / 0.18, 1.24);
    return mix(toe, x, smoothstep(0.0, 0.18, x));
  }
  var y = x;
  if (x > 0.5) {
    let t = (x - 0.5) / 0.53;
    y = min(1.0, 0.5 + 0.53 * t / pow(1.0 + pow(t, 1.25), 0.8));
  }
  let d = sq(max(x - 1.5, 0.0) / 3.5);
  return min(peak, y + (peak - 1.0) * d / (1.0 + d));
}

fn toneMap(c709 : vec3f, peak : f32) -> vec3f {
  let c = M709_2020 * clamp(c709, vec3f(0.0), vec3f(2000.0));
  // per channel: the filmic hue drift (blue toward cyan, crimson toward gold)
  let perChannel = vec3f(toneCurve(c.r, peak), toneCurve(c.g, peak), toneCurve(c.b, peak));
  // hue preserving: compress a norm between luminance and the largest channel, then bleach toward white in ICtCp
  let Y = dot(c, vec3f(0.2627, 0.6780, 0.0593));
  let M = max3(c);
  let n = mix(Y, M, 0.86);
  if (n < 1e-6) { return perChannel; }
  var ipt = toICtCp(c * (toneCurve(n, peak) / n));
  let white = toICtCp(vec3f(peak)).x;
  // bleaching starts well above the display peak and completes for cores
  let w = smoothstep(0.0, 1.0, sat((log2(max(M / peak, 1e-4)) - 1.7) / 3.2));
  ipt = vec3f(mix(ipt.x, white, w * w), ipt.yz * (1.0 - w * 0.94));
  var held = max(fromICtCp(ipt), vec3f(0.0));
  // out of range: pull toward the luminance instead of clipping one channel, which would shift the hue
  let hy = dot(held, vec3f(0.2627, 0.6780, 0.0593));
  let hm = max3(held);
  if (hm > peak) { held = select(vec3f(peak), vec3f(hy) + (held - hy) * ((peak - hy) / max(hm - hy, 1e-5)), hy < peak); }
  return clamp(mix(held, perChannel, 0.13), vec3f(0.0), vec3f(peak));
}
