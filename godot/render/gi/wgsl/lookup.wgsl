// Irradiance divided by PI (the radiance a white surface would show). Chebyshev visibility keeps walls opaque.
fn giGather(P : vec3f, N : vec3f, V : vec3f) -> vec3f {
  let bias = N * 0.20 + V * 0.25;
  let Pb = P + bias;
  let g = (Pb - GI_ORIGIN) / GI_SPACING;
  let base = clamp(vec3i(floor(g)), vec3i(0), GI_N - 2);
  let f = clamp(g - vec3f(base), vec3f(0.0), vec3f(1.0));
  // beyond the lattice the depth moments say nothing about visibility
  let outside = any(g < vec3f(-0.5)) || any(g > vec3f(GI_N) - 0.5);
  var sum = vec3f(0.0); var wsum = 0.0; var plain = vec3f(0.0); var psum = 0.0;
  for (var k = 0; k < 8; k++) {
    let o = vec3i(k & 1, (k >> 1) & 1, (k >> 2) & 1);
    let c = base + o;
    let pd = giProbes[giProbeIndex(c)];
    if (pd.w < 0.5) { continue; }
    let pp = GI_ORIGIN + vec3f(c) * GI_SPACING + pd.xyz;
    let tri = mix(1.0 - f, f, vec3f(o));
    let wt = max(tri.x * tri.y * tri.z, 0.001);
    let irr = textureSampleLevel(giIrr, sLinear, giIrrUV(c, N), 0.0).rgb;
    plain += irr * wt; psum += wt;
    var w = 1.0;
    let toProbe = normalize(pp - P);
    w *= sq(dot(toProbe, N) * 0.5 + 0.5) + 0.05;
    let d = Pb - pp; let dist = max(length(d), 1e-3);
    let m = textureSampleLevel(giDep, sLinear, giDepUV(c, d / dist), 0.0).rg;
    if (!outside && dist > m.x) {
      let variance = abs(m.x * m.x - m.y) + 0.004;
      let t = dist - m.x;
      let ch = variance / (variance + t * t);
      w *= ch * ch * ch;
    }
    w = max(w, 0.0002);
    if (w < 0.2) { w *= w * w / 0.04; }        // crush near-zero weights so a hidden probe cannot leak in
    w *= wt;
    sum += irr * w;
    wsum += w;
  }
  // every probe hidden (crevices): plain interpolation is a better guess than black
  let blind = plain / max(psum, 1e-4) * 0.7;
  return mix(blind, sum / max(wsum, 1e-12), sat(wsum * 2e5));
}

fn giHemi(N : vec3f) -> vec3f { return mix(frame.skyAmbient.rgb * vec3f(0.62, 0.45, 0.34), frame.skyAmbient.rgb, N.y * 0.5 + 0.5); }
