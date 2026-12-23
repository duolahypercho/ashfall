// One instanced quad. The whole motion (drag, gravity, easing, delay) is a closed form of its age, so a one-shot costs the CPU
// one write when it spawns; things that follow gameplay are rewritten every frame with the age already in `birth`.
// p: xyz, kind   v: xyz velocity, birth   d: xyz dir or normal, life   s: size x0 y0 x1 y1   m: angle, spin, drag, gravity
// c: pal, intensity, p0, p1   e: alpha, pull, p2, fade   f: facing mode, seed, 0, 0
struct Inst { p : vec4f, v : vec4f, d : vec4f, s : vec4f, m : vec4f, c : vec4f, e : vec4f, f : vec4f };
@group(1) @binding(0) var<storage, read> S : array<Inst>;

struct O { @builtin(position) p : vec4f, @location(0) q : vec2f, @location(1) @interpolate(flat) i : u32, @location(2) z : f32, @location(3) t : f32 };

@vertex fn vs(@builtin(vertex_index) vi : u32, @builtin(instance_index) ii : u32) -> O {
  var corner = array<vec2f, 6>(vec2f(-1, -1), vec2f(1, -1), vec2f(-1, 1), vec2f(-1, 1), vec2f(1, -1), vec2f(1, 1));
  let s = S[ii]; let q = corner[vi];
  var o : O; o.p = vec4f(3.0, 3.0, 0.5, 1.0); o.q = q; o.i = ii; o.z = 1.0; o.t = 0.0;
  let age = frame.time.x - s.v.w; let life = s.d.w;
  if (age < 0.0 || age >= life) { return o; }
  let t = age / life;
  let e = 1.0 - (1.0 - t) * (1.0 - t) * (1.0 - t);
  let sx = mix(s.s.x, s.s.z, e); let sy = mix(s.s.y, s.s.w, e);
  let drag = s.m.z; let grav = s.m.w;
  let travel = select(age, (1.0 - exp(-drag * age)) / max(drag, 0.001), drag > 0.0);
  var c = s.p.xyz + s.v.xyz * travel;
  var vel = s.v.xyz * exp(-drag * age);
  if (grav != 0.0) { c.y -= 0.5 * grav * age * age; vel.y -= grav * age; if (grav > 0.0) { c.y = max(c.y, 0.03); } }
  let camR = frame.invView[0].xyz; let camU = frame.invView[1].xyz; let camF = -frame.invView[2].xyz;
  let ang = s.m.x + s.m.y * age;
  let ca = cos(ang); let sa = sin(ang);
  var U : vec3f; var V : vec3f;
  switch (i32(s.f.x)) {
    case 1 {       // lies along its flight (or along d), turned toward the camera
      var a = s.d.xyz;
      if ((drag > 0.0 || grav != 0.0) && dot(vel, vel) > 0.01) { a = vel; }
      a = normalize(a);
      U = a * sx; V = normalize(cross(frame.camPos.xyz - c, a)) * sy;
    }
    case 2, 3 {    // d is the normal; 3 lies on the ground
      var n = s.d.xyz; if (s.f.x > 2.5) { n = vec3f(0.0, 1.0, 0.0); }
      n = normalize(n);
      var up = vec3f(0.0, 1.0, 0.0); if (abs(n.y) > 0.95) { up = camF; }
      let a = normalize(cross(up, n)); let b = cross(n, a);
      U = (a * ca + b * sa) * sx; V = (b * ca - a * sa) * sy;
    }
    case 4 {       // upright: stands in the world, faces the camera
      U = normalize(vec3f(camR.x, 0.0, camR.z)) * sx; V = vec3f(0.0, sy, 0.0);
    }
    default { U = (camR * ca + camU * sa) * sx; V = (camU * ca - camR * sa) * sy; }
  }
  var w = c + U * q.x + V * q.y;
  if (s.e.y != 0.0) { let d = frame.camPos.xyz - w; let l = length(d); w += d * (min(s.e.y, l * 0.6) / l); }
  o.p = frame.viewProj * vec4f(w, 1.0); o.z = o.p.w; o.t = t;
  return o;
}
