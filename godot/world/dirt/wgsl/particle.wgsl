// Forces, body collision and emitters shared by the three grain classes.
struct Force { p : vec4f, d : vec4f, k : vec4f };   // p: xyz centre, w radius. d: xyz direction, w strength. k: x type, y up speed
@group(2) @binding(0) var<uniform> forces : array<Force, 16>;

struct Pushed { p : vec3f, v : vec3f, flag : f32 };

// Impulses (blast, directional) act once; lift acts every frame while it is in the list and cancels gravity (flag = 2).
fn applyForces(p : vec3f, vIn : vec3f, seed : u32, dt : f32, respond : f32) -> Pushed {
  var o : Pushed; o.p = p; o.v = vIn; o.flag = 0.0;
  for (var i = 0u; i < P.forceCount; i++) {
    let f = forces[i];
    let d = p - f.p.xyz; let dist = length(d.xz);
    if (dist > f.p.w) { continue; }
    let r = rnd4(seed, 911u + i);
    let kind = u32(f.k.x);
    if (kind == 2u) {
      if (p.y > 3.2) { continue; }
      // every grain gets its own hover height, so the field reads as a volume instead of a flat sheet
      let hover = 0.15 + r.y * r.y * 0.9;
      let t = frame.time.x * (23.0 + r.z * 19.0) + r.w * 40.0;
      let jitter = vec3f(sin(t), sin(t * 1.37 + 2.0), sin(t * 0.83 + 4.0)) * 0.11;
      let inward = -vec3f(d.x, 0.0, d.z) * 0.10 + vec3f(-d.z, 0.0, d.x) * 0.16;
      let goal = vec3f(inward.x, clamp((hover - p.y) * 1.5, -0.25, 0.55 + r.x * 0.7), inward.z) + jitter;
      let k = 1.0 - exp(-dt * (1.2 + r.x * 3.0) * f.d.w);
      o.v = mix(o.v, goal, k);
      o.flag = 2.0;
    } else {
      if (p.y > f.p.y + 1.4) { continue; }
      let fall = 1.0 - 0.65 * dist / f.p.w;
      var push = vec3f(0.0);
      if (kind == 0u) { push = normalize(vec3f(d.x, 0.0, d.z) + vec3f(1e-4, 0.0, 0.0)) * f.d.w; }
      else { push = f.d.xyz * f.d.w; }
      o.v += (push * (0.5 + r.x) + vec3f(0.0, f.k.y * (0.35 + r.y), 0.0)) * fall * respond;
      // a shock under fresh ejecta adds sideways, not a second launch into the sky
      o.v.y = min(o.v.y, max(vIn.y, select(2.0 + 2.2 * r.z, 1.1 + 0.6 * r.z, o.v.z > 0.3)));
      o.flag = max(o.flag, 1.0);
    }
  }
  return o;
}

fn bodyPush(pIn : vec3f, vIn : vec3f, rad : f32) -> Pushed {
  var o : Pushed; o.p = pIn; o.v = vIn; o.flag = 0.0;
  for (var c = 0u; c < frame.counts.y; c++) {
    let k = capsules[c];
    if (k.emit > 0.0) { continue; }                       // energy volumes are handled by forces
    let ab = k.b - k.a;
    let t = sat(dot(o.p - k.a, ab) / max(dot(ab, ab), 1e-6));
    let d = o.p - (k.a + ab * t); let l = length(d); let reach = k.r + rad;
    if (l >= reach || l < 1e-5) { continue; }
    let n = d / l;
    var kv = mix(k.va, k.vb, t);
    let s = length(kv); if (s > 14.0) { kv *= 14.0 / s; }
    o.p += n * (reach - l);
    let vn = dot(o.v - kv, n);
    if (vn < 0.0) { o.v -= n * vn * 1.25; }
    if (s > 1.0) { o.v = mix(o.v, kv, 0.35) + n * 0.4 + vec3f(0.0, min(s, 8.0) * 0.12, 0.0); }
    o.flag = 1.0;
  }
  return o;
}

struct Spawned { p : vec3f, v : vec3f };

fn emitSpawn(e : Emit, r : vec4f, r2 : vec4f) -> Spawned {
  var o : Spawned;
  let kind = e.n.z; let R = e.p.w; let speed = e.d.w;
  if (kind == 0u) {                                        // ejecta: thrown in a fan along the blow, only a little all round
    var base = r.x * TAU; var low = 0.0;
    if (dot(e.d.xz, e.d.xz) > 0.01) {
      if (r2.x < 0.8) { base = atan2(e.d.z, e.d.x) + (r.x + r2.y - 1.0) * 0.95; } else { low = 1.0; }
    } else {
      // no direction to the blow: it still breaks out in a few clumps, never as an even shell
      base = (floor(r.x * 4.0) + 0.5) / 4.0 * TAU + e.e.w + (fract(r.x * 4.0) - 0.5) * 0.8;
    }
    let dir = vec3f(cos(base), 0.0, sin(base));
    let su = sqrt(r.y); let inner = 1.0 - su;
    let ray = 0.82 + 0.36 * pow(abs(sin(base * 5.0 + e.e.w * 2.0)), 3.0);
    let elev = mix(radians(24.0 + inner * 26.0 + (r.z - 0.5) * 12.0), radians(14.0), low);
    let sp = speed * (0.55 + 0.75 * inner) * (0.75 + 0.45 * r.w) * ray * mix(1.0, 0.45, low);
    o.p = e.p.xyz + dir * R * 0.92 * su;
    o.v = (dir * cos(elev) + vec3f(0.0, sin(elev), 0.0)) * sp;
  } else if (kind == 1u) {                                 // low fan thrown along d
    let yaw = (r.x + r2.x - 1.0) * e.e.w;
    let base = atan2(e.d.z, e.d.x) + yaw;
    let dir = vec3f(cos(base), 0.0, sin(base));
    let elev = 0.18 + r.y * r.y * 0.95;
    let sp = speed * (0.25 + 0.95 * r.z);
    o.p = e.p.xyz + vec3f(r.w - 0.5, 0.0, r2.y - 0.5) * R * 2.0;
    o.v = (dir * cos(elev) + vec3f(0.0, sin(elev), 0.0)) * sp;
  } else if (kind == 2u) {                                 // ring
    let a = r.x * TAU; let dir = vec3f(cos(a), 0.0, sin(a));
    let elev = 0.12 + r.y * 0.6; let sp = speed * (0.35 + 0.8 * r.z);
    o.p = e.p.xyz + dir * R * (0.5 + 0.6 * r.w);
    o.v = (dir * cos(elev) + vec3f(0.0, sin(elev), 0.0)) * sp;
  } else if (kind == 3u) {                                 // sideways spray along a trench
    let ab = e.q.xyz - e.p.xyz;
    let along = normalize(vec3f(ab.x, 0.0, ab.z) + vec3f(1e-5, 0.0, 0.0));
    let side = vec3f(-along.z, 0.0, along.x) * select(-1.0, 1.0, r.y > 0.5);
    // bias toward the advancing tip, where new ground is being torn
    let t = 1.0 - r.x * (0.55 + 0.45 * r.x);
    o.p = e.p.xyz + ab * t + side * R * (0.25 + 0.75 * r.z);
    o.v = side * speed * (0.2 + 0.75 * r.w) + vec3f(0.0, speed * (0.35 + 0.9 * r2.x * r2.x), 0.0) + along * speed * 0.7 * r2.y;
  } else if (kind == 4u) {                                 // loosened by levitation
    let a = r.x * TAU; let s = sqrt(r.y);
    o.p = e.p.xyz + vec3f(cos(a), 0.0, sin(a)) * R * s;
    o.v = vec3f(0.0, 0.3 + r.z * 0.7, 0.0);
  } else if (kind == 6u) {                                 // one tongue of a splash: d = velocity of its tip
    // everything leaves at once from one spot, the fast ahead of the slow: the tongue stretches from the ground to its tip.
    // Wide and dense at the foot, thinning to a ragged tip.
    let s = mix(e.q.x, 1.0, pow(r.y, e.q.y));
    let a = r.x * TAU; let foot = (1.0 - s) * (1.0 - s);
    let len = length(e.d.xyz);
    let jitter = vec3f(cos(a), r2.x - 0.5, sin(a)) * (0.012 + 0.11 * foot) * r.z;
    let across = normalize(vec3f(e.d.y, -e.d.x, 0.0) + vec3f(1e-5, 0.0, 0.0));
    let ragged = across * (sin(s * 17.0 + e.e.w * 3.0) * 0.028 + sin(s * 41.0 + e.e.w) * 0.012) * s;
    o.v = e.d.xyz * s + (jitter + ragged) * len;
    o.v.z = min(o.v.z, -0.15);                              // away from the camera: the splash stands behind the fighters
    o.p = e.p.xyz + vec3f(cos(a), 0.0, sin(a)) * R * (1.0 - 0.8 * s) * sqrt(r.w) * 1.8;
    o.p.y = heightAt(o.p.xz) + 0.05 + r2.z * 0.1;
    return o;
  } else if (kind == 7u) {                                 // one big stone lobbed exactly: d = its velocity
    o.p = vec3f(e.p.x, heightAt(e.p.xz) + 0.1, e.p.z);
    o.v = e.d.xyz;
    return o;
  } else {                                                 // air burst
    let a = r.x * TAU; let c = r.y * 2.0 - 1.0; let s = sqrt(max(0.0, 1.0 - c * c));
    let dir = vec3f(cos(a) * s, abs(c), sin(a) * s);
    o.p = e.p.xyz + dir * R * r.z;
    o.v = dir * speed * (0.3 + 0.8 * r.w) + e.d.xyz * speed * 0.6;
    return o;
  }
  o.p.y = heightAt(o.p.xz) + 0.012 + r2.z * 0.03;
  // nothing climbs into the sky: an arc of about a metre at most, back down within half a second or so
  if (kind != 4u) { o.v.y = min(o.v.y, 2.4 + 2.4 * r2.z); }
  // and toward the camera it stays at the ankles: nothing crosses in front of a body
  if (kind != 4u && o.v.z > 0.3) { o.v.y = min(o.v.y, 1.1 + 0.6 * r2.z); }
  return o;
}
