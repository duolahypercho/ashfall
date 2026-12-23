// Rocks: rigid bodies. Support points of each mesh variant are tested against the heightfield with sequential impulses.
#include <frame>
#include <common>
#include "shared.wgsl"

struct Body { p : vec3f, r : f32, v : vec3f, vol : f32, q : vec4f, w : vec3f, sleep : f32, heat : f32, damp : f32, age : f32, kind : f32, prevP : vec4f, prevQ : vec4f };
struct Variant { inertia : vec4f, pts : array<vec4f, 20> };   // inertia: unit-mass, unit-scale diagonal

@group(1) @binding(0) var<uniform> P : Sim;
@group(1) @binding(1) var<storage, read_write> body : array<Body>;
@group(1) @binding(2) var<storage, read_write> vis : array<u32>;
@group(1) @binding(3) var<storage, read_write> args : array<atomic<u32>>;
@group(1) @binding(4) var<storage, read_write> dep : array<atomic<u32>>;
@group(1) @binding(5) var<storage, read_write> tileUntil : array<atomic<u32>>;
@group(1) @binding(6) var<storage, read_write> inst : array<vec4f>;
@group(1) @binding(7) var<uniform> shapes : array<Variant, 4>;

#include "deposit.wgsl"
#include "particle.wgsl"

const COUNT : u32 = 384u;
const SUB : u32 = 3u;

fn conj(q : vec4f) -> vec4f { return vec4f(-q.xyz, q.w); }
fn applyInvI(q : vec4f, inv : vec3f, x : vec3f) -> vec3f { return quatRotate(q, inv * quatRotate(conj(q), x)); }

@compute @workgroup_size(16) fn main(@builtin(global_invocation_id) id : vec3u) {
  let i = id.x; if (i >= COUNT) { return; }
  var b = body[i];
  let slot = (i % 4u) * 96u + i / 4u;
  if (b.r <= 0.0) { inst[slot * 3u] = vec4f(0.0); inst[slot * 3u + 1u] = vec4f(0.0); inst[slot * 3u + 2u] = vec4f(0.0); return; }
  b.prevP = vec4f(b.p, b.r); b.prevQ = b.q;
  let variant = i % 4u;
  let dt = P.dt;
  if (dt > 1e-6) {
    b.heat *= exp(-dt * 0.45);
    let r = rnd4(i, 71u);
    // heavier rocks answer impulses less
    let respond = clamp(0.075 / b.r, 0.28, 1.1);
    var fo = applyForces(b.p, b.v, i, dt, respond);
    if (b.kind > 1.5) { fo.flag = 0.0; }
    var awake = b.sleep < 0.35;
    if (fo.flag > 0.0) {
      b.v = fo.v; awake = true; b.sleep = 0.0;
      if (fo.flag < 2.0) { b.w += (r.xyz - 0.5) * 9.0 * respond; }
    }
    if (!awake) {
      let push = bodyPush(b.p, b.v, b.r * 0.7);
      if (push.flag > 0.0 && length(push.v) > 0.4) { b.v = push.v * respond; awake = true; b.sleep = 0.0; }
      // resting on another rock is fine; only wake when the ground under it has gone (v.x stores the resting height)
      else if (b.p.y - heightAt(b.p.xz) > b.v.x + b.r * 0.35 + 0.04) { awake = true; b.sleep = 0.0; b.v = vec3f(0.0); }
    }
    if (awake) {
      if (b.sleep > 0.0 && length(b.v) > 2.0) { b.sleep = 0.0; }
      let h = dt / f32(SUB);
      let invI = 1.0 / (shapes[variant].inertia.xyz * b.r * b.r);
      var contacts = 0u;
      for (var s = 0u; s < SUB; s++) {
        if (b.kind > 1.5) { b.v.y -= select(LOB_G.x, LOB_G.y, b.v.y > 0.0) * h; }
        else if (fo.flag < 2.0) { b.v.y -= 9.81 * h; }
        b.p += b.v * h;
        b.q = normalize(b.q + 0.5 * h * quatMul(vec4f(b.w, 0.0), b.q));
        var deepest = 0.0; var dn = vec3f(0.0, 1.0, 0.0);
        contacts = 0u;
        for (var k = 0u; k < 20u; k++) {
          let rp = quatRotate(b.q, shapes[variant].pts[k].xyz) * b.r;
          let x = b.p + rp;
          let pen = heightAt(x.xz) - x.y;
          if (pen <= -0.004) { continue; }
          contacts++;
          let n = heightNormal(x.xz);
          if (pen > deepest) { deepest = pen; dn = n; }
          let vp = b.v + cross(b.w, rp);
          let vn = dot(vp, n);
          if (vn >= 0.0) { continue; }
          let e = select(0.0, 0.18, vn < -1.5);
          let rn = cross(rp, n);
          let jn = -(1.0 + e) * vn / (1.0 + dot(rn, applyInvI(b.q, invI, rn)));
          b.v += n * jn; b.w += applyInvI(b.q, invI, rn) * jn;
          let vp2 = b.v + cross(b.w, rp);
          let vt = vp2 - n * dot(vp2, n);
          let tl = length(vt);
          if (tl > 1e-4) {
            let t = vt / tl; let rt = cross(rp, t);
            let jt = min(tl / (1.0 + dot(rt, applyInvI(b.q, invI, rt))), 0.85 * jn);
            b.v -= t * jt; b.w -= applyInvI(b.q, invI, rt) * jt;
          }
        }
        b.p += dn * min(deepest, b.r * 0.5) * 0.7;
        if (contacts > 0u && b.kind > 1.5 && b.v.y <= 0.5) { b.kind = 1.0; b.v *= 0.3; }          // thud
        if (contacts >= 3u) { b.w *= 1.0 / (1.0 + h * 5.0); b.v *= 1.0 / (1.0 + h * 2.5); }
        else if (contacts > 0u) { b.w *= 1.0 / (1.0 + h * 0.6); }
      }
      // rock against rock, as spheres
      for (var j = 0u; j < COUNT; j++) {
        if (j == i) { continue; }
        let rj = body[j].r;
        if (rj <= 0.0) { continue; }
        let pj = body[j].p;
        let d = b.p - pj; let reach = (b.r + rj) * 0.78;
        let l2 = dot(d, d);
        if (l2 >= reach * reach || l2 < 1e-6) { continue; }
        let l = sqrt(l2); let n = d / l;
        let share = rj * rj * rj / (rj * rj * rj + b.r * b.r * b.r);
        b.p += n * (reach - l) * share * 0.6;
        let vn = dot(b.v - body[j].v, n);
        if (vn < 0.0) { b.v -= n * vn * share * 1.2; b.w += cross(n, b.v) * 0.8; }
      }
      let push = bodyPush(b.p, b.v, b.r * 0.8);
      if (push.flag > 0.0) { b.p = push.p; b.v = mix(b.v, push.v, respond); }
      let sp = length(b.v); if (sp > 14.0 && b.kind < 1.5) { b.v *= 14.0 / sp; }
      let wl = length(b.w); if (wl > 22.0) { b.w *= 22.0 / wl; }
      if (sp < 0.14 && length(b.w) < 0.9 && contacts >= 3u) { b.sleep += dt; } else { b.sleep = max(0.0, b.sleep - dt); }
      if (b.sleep >= 0.35) { b.sleep = 1.0; b.w = vec3f(0.0); b.v = vec3f(b.p.y - heightAt(b.p.xz), 0.0, 0.0); }
    } else {
      b.sleep = 1.0;
    }
    // a stone coming to rest between the fight and the camera settles into the soil until it no longer hides the feet
    if (b.p.z > 0.15 && b.p.z < 3.0 && abs(b.p.x) < 14.0 && length(select(b.v, vec3f(0.0), b.sleep > 0.35)) < 1.5 && b.kind > 0.5) {
      let most = 0.035 + 0.025 * b.p.z;
      if (b.r > most) { let less = min(b.r - most, dt * 0.35); b.r -= less; b.p.y -= less * 0.7; }
    }
    if (b.kind > 0.5) {
      b.age += dt;
      if (b.age > 16.0 + r.w * 14.0 && b.sleep > 0.35) {
        b.r -= dt * 0.06;
        b.p.y -= dt * 0.07;
        if (b.r <= 0.02) { depositVol(b.p.xz, b.vol); b.r = 0.0; b.vol = 0.0; }
      }
    }
    if (abs(b.p.x) > 23.0 || abs(b.p.z) > 23.0 || b.p.y < -4.0) { b.r = 0.0; b.vol = 0.0; }
  }
  body[i] = b;
  let x = quatRotate(b.q, vec3f(b.r, 0.0, 0.0)); let y = quatRotate(b.q, vec3f(0.0, b.r, 0.0)); let z = quatRotate(b.q, vec3f(0.0, 0.0, b.r));
  inst[slot * 3u] = vec4f(x.x, y.x, z.x, b.p.x);
  inst[slot * 3u + 1u] = vec4f(x.y, y.y, z.y, b.p.y);
  inst[slot * 3u + 2u] = vec4f(x.z, y.z, z.z, b.p.z);
  if (b.r > 0.0) {
    let k = atomicAdd(&args[30u + variant * 5u + 1u], 1u);
    vis[variant * 384u + k] = i;
  }
}
