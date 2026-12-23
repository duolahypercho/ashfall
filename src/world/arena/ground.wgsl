// The fight floor: displaced by the heightfield, parallax occlusion mapped, crust breaking into fresh soil.
#include <frame>
#include <common>
#include <terrain>
#include <sky>
#include <arena>

@group(1) @binding(0) var setA : texture_2d_array<f32>;
@group(1) @binding(1) var setB : texture_2d_array<f32>;
@group(1) @binding(2) var skyTex : texture_2d<f32>;

override POM : bool = true;

const CRUST_TILE = 3.2;
const SOIL_TILE = 2.0;
const DEPTH = 0.048;             // metres of relief the parallax march digs below the mesh

fn farLand(p : vec2f) -> f32 {   // the land climbs toward the caldera wall, only outside the simulated square
  let m = max(abs(p.x), abs(p.y));
  if (m <= 24.0) { return 0.0; }
  let k = smoothstep(24.0, 55.0, m);
  return k * ((vnoise2(p * 0.085) - 0.45) * 2.4 + (vnoise2(p * 0.23 + 7.0) - 0.5) * 0.8) + smoothstep(48.0, 125.0, length(p)) * 5.0;
}
fn groundH(p : vec2f) -> f32 {
  if (max(abs(p.x), abs(p.y)) < 23.97) { return textureSampleLevel(heightTex, sLinear, fieldUV(p), 0.0).r; }
  return baseHeight(p) + farLand(p);
}

struct VOut { @builtin(position) pos : vec4f, @location(0) world : vec3f };
@vertex fn vs(@location(0) xz : vec2f) -> VOut {
  var o : VOut;
  o.world = vec3f(xz.x, groundH(xz), xz.y);
  o.pos = frame.viewProj * vec4f(o.world, 1.0);
  return o;
}

struct Ctx { p : vec2f, warp : vec2f, mixB : f32, soilW : f32, dustFill : f32, lod : f32 };
const ROT_B = mat2x2f(-0.5048, 0.8632, -0.8632, -0.5048);
fn uvA(c : Ctx, o : vec2f) -> vec2f { return (c.p + o) / CRUST_TILE + c.warp; }
fn uvB(c : Ctx, o : vec2f) -> vec2f { return ROT_B * ((c.p + o) / CRUST_TILE * 1.13) + vec2f(0.37, 0.61) + c.warp; }
fn uvS(c : Ctx, o : vec2f) -> vec2f { return (c.p + o) / SOIL_TILE + c.warp * 1.3; }
fn soilLevel(hs : f32, w : f32) -> f32 { return hs * 0.65 + w * 0.95 - 0.52; }

// surface height 0..1 at a horizontal offset (m) from the shaded point
fn surf(c : Ctx, o : vec2f) -> f32 {
  var h = 0.0;
  if (c.mixB < 0.999) { h = textureSampleLevel(setA, sRepeat, uvA(c, o), 0, c.lod).r * (1.0 - c.mixB); }
  if (c.mixB > 0.001) { h += textureSampleLevel(setA, sRepeat, uvB(c, o), 0, c.lod).r * c.mixB; }
  h = max(h, c.dustFill);
  if (c.soilW > 0.002) {
    let hs = textureSampleLevel(setA, sRepeat, uvS(c, o), 1, c.lod).r;
    h = h * (1.0 - 0.45 * sat(c.soilW * 2.2 - 0.25));
    h = max(h, min(soilLevel(hs, c.soilW), 1.0));
  }
  return h;
}

@fragment fn fs(i : VOut) -> GOut {
  let p = i.world.xz;
  let dxp = dpdx(p); let dyp = dpdy(p);
  let toCam = frame.camPos.xyz - i.world; let dist = length(toCam); let V = toCam / dist;

  let e = 0.047;
  let Ng = normalize(vec3f(groundH(p - vec2f(e, 0.0)) - groundH(p + vec2f(e, 0.0)), 2.0 * e, groundH(p - vec2f(0.0, e)) - groundH(p + vec2f(0.0, e))));
  var field = vec4f(0.0);
  if (max(abs(p.x), abs(p.y)) < 23.97) { field = fieldAt(p); }

  var c : Ctx;
  c.p = p;
  c.warp = (vec2f(vnoise2(p * 0.42), vnoise2(p * 0.42 + 17.3)) - 0.5) * 0.11;
  c.mixB = smoothstep(0.45, 0.55, vnoise2(p * 0.47 + 3.1) * 0.75 + vnoise2(p * 1.9) * 0.25);
  c.soilW = smoothstep(0.03, 1.0, max(field.g * 0.9, field.b));
  // drifts of fine dust fill the cracks in low places and in broad wind-blown patches
  let drift = vnoise2(p * vec2f(0.33, 0.55) + 41.0) * 0.7 + vnoise2(p * 1.7 + 5.0) * 0.3;
  let low = sat((baseHeight(p) - i.world.y) * 8.0);
  let dust = max(smoothstep(0.47, 0.70, drift), low) * (1.0 - sat(c.soilW * 4.0));
  c.dustFill = dust * 0.56;

  let lx = length(dxp); let ly = length(dyp);
  let footprint = max(min(lx, ly), max(lx, ly) / 8.0);
  c.lod = max(log2(footprint * 2048.0 / CRUST_TILE), 0.0);

  // ---- parallax occlusion march: linear search then secant refinement
  var off = vec2f(0.0); var t = 0.0;
  var shadow = 0.16;               // average relief shadow, kept where the march has faded out
  let fade = 1.0 - smoothstep(16.0, 28.0, dist);
  if (POM && fade > 0.01) {
    let depth = DEPTH * fade;
    let dirM = -V.xz / max(V.y, 0.16) * depth;      // metres moved sideways per unit of normalized depth
    // one step per few millimetres of sideways travel (or per pixel, farther out): fewer would cut thin crack walls into combs
    let n = i32(clamp(length(dirM) / max(0.0046, footprint * 2.4), 8.0, 60.0));
    let dt = 1.0 / f32(n);
    var prevT = 0.0; var prevD = 1.0 - surf(c, vec2f(0.0));   // ray depth minus surface depth is negative while above
    var curT = 0.0; var curD = prevD;
    if (prevD > 0.001) {
      prevD = -prevD;
      for (var k = 1; k <= n; k++) {
        curT = f32(k) * dt;
        curD = curT - (1.0 - surf(c, dirM * curT));
        if (curD >= 0.0) { break; }
        prevT = curT; prevD = curD;
      }
      for (var k = 0; k < 5; k++) {
        let mid = 0.5 * (prevT + curT);
        let midD = mid - (1.0 - surf(c, dirM * mid));
        if (midD >= 0.0) { curT = mid; curD = midD; } else { prevT = mid; prevD = midD; }
      }
      t = mix(prevT, curT, sat(-prevD / max(curD - prevD, 1e-4)));
    }
    off = dirM * t;
    // self shadow: walk from the hit point toward the sun and keep the worst occlusion
    let L = frame.sunDir.xyz;
    if (L.y > 0.0 && dist < 20.0) {
      let toSun = L.xz / max(L.y, 0.2) * depth;
      var occ = 0.0;
      for (var k = 1; k <= 5; k++) {
        let s = (f32(k) - 0.3) / 4.7;
        let rayDepth = t * (1.0 - s);
        let over = rayDepth - (1.0 - surf(c, off + toSun * (t * s)));
        occ = max(occ, over * (1.0 - s * 0.6));
      }
      shadow = mix(shadow, sat(occ * 5.5), fade);
    }
  }

  // ---- material at the displaced point
  let ga = dxp / CRUST_TILE; let gb = dyp / CRUST_TILE;
  var a = vec4f(0.0); var slope = vec2f(0.0); var crack = 0.0;
  if (c.mixB < 0.999) {
    let uv = uvA(c, off);
    let ta = textureSampleGrad(setA, sRepeat, uv, 0, ga, gb); let tb = textureSampleGrad(setB, sRepeat, uv, 0, ga, gb);
    let w = 1.0 - c.mixB;
    a = ta * w; slope = (tb.rg - 0.5) * 4.0 * w; crack = tb.b * w;
  }
  if (c.mixB > 0.001) {
    let uv = uvB(c, off);
    let ta = textureSampleGrad(setA, sRepeat, uv, 0, ROT_B * ga * 1.13, ROT_B * gb * 1.13); let tb = textureSampleGrad(setB, sRepeat, uv, 0, ROT_B * ga * 1.13, ROT_B * gb * 1.13);
    a += ta * c.mixB; slope += transpose(ROT_B) * ((tb.rg - 0.5) * 4.0) * c.mixB; crack += tb.b * c.mixB;
  }
  var hgt = a.r;

  // crust color: pale curled edges, warm and cool patches, dark in the cracks
  let v = a.g;
  var col = mix(SOIL_DRY * 0.64, SOIL_LIGHT * 0.92, smoothstep(0.16, 0.90, v));
  let m1 = vnoise2(p * 0.23 + 11.0); let m2 = vnoise2(p * 0.83 + 29.0); let m3 = vnoise2(p * 3.1 + 7.0);
  col *= mix(0.64, 1.12, m1) * mix(0.90, 1.10, m3);
  col = mix(col, col * vec3f(1.10, 0.92, 0.80), smoothstep(0.35, 0.75, m2));
  let pebble = smoothstep(0.835, 0.79, a.b);
  col = mix(col, mix(SOIL_ROCKDARK, SOIL_LIGHT * 0.9, v), pebble);
  col = mix(col, SOIL_DAMP * 0.8, crack * 0.55);
  col *= 0.80;
  var rough = a.b;
  var ao = a.a;

  let dustHere = dust * sat((c.dustFill + 0.14 - hgt) * 4.0);
  col = mix(col, SOIL_DUST * mix(0.66, 0.86, m3), dustHere * 0.85);
  slope *= 1.0 - dustHere * 0.85;
  ao = mix(ao, 1.0, dustHere * 0.8);
  crack *= 1.0 - dustHere;
  col = mix(col, SOIL_DUST * 0.8, dust * 0.22);
  hgt = max(hgt, c.dustFill);

  var soilK = 0.0;
  if (c.soilW > 0.002) {
    let uv = uvS(c, off); let sx = dxp / SOIL_TILE; let sy = dyp / SOIL_TILE;
    let s = textureSampleGrad(setA, sRepeat, uv, 1, sx, sy); let sn = textureSampleGrad(setB, sRepeat, uv, 1, sx, sy);
    let sunk = hgt * (1.0 - 0.45 * sat(c.soilW * 2.2 - 0.25));
    soilK = smoothstep(-0.05, 0.05, soilLevel(s.r, c.soilW) - sunk) * smoothstep(0.0, 0.08, c.soilW);
    let damp = sat(field.b * 1.35);
    let loose = mix(SOIL_DRY * 0.30, SOIL_DRY * 0.92, s.g);
    let wet = mix(SOIL_DAMP * 0.5, SOIL_DAMP * 1.9, s.g);
    var sc = mix(loose, wet, damp);
    sc = mix(sc, SOIL_DUST * 0.85, sn.b * 0.7 * (1.0 - damp * 0.6));     // grit catches the light
    col = mix(col, sc, soilK);
    // broken plate edges around the crater lip read as separate slabs
    col *= 1.0 - 0.35 * sat(c.soilW * 2.0) * (1.0 - soilK) * sat((0.6 - hgt) * 3.0);
    slope = mix(slope, (sn.rg - 0.5) * 4.0, soilK);
    rough = mix(rough, mix(s.b, 0.72, damp * 0.6), soilK);
    ao = mix(ao, s.a, soilK);
    crack *= 1.0 - soilK;
    hgt = mix(hgt, s.r, soilK);
  }

  // heat from the dirt sim lives in the cracks
  let heat = field.a;
  var emissive = vec3f(0.0);
  if (heat > 0.002) {
    // only the deepest fissures glow; the rest of the hot patch stays dark crumbs with a dull red cast
    let veins = sat(max(crack * 1.4, (0.30 - hgt) * 4.0)) * smoothstep(0.45, 0.75, vnoise2(p * 7.0) * 0.6 + vnoise2(p * 2.3) * 0.4 + heat * 0.15);
    emissive = mix(vec3f(1.0, 0.17, 0.015), vec3f(1.0, 0.45, 0.10), sat(heat * veins)) * (veins * veins * heat * 9.0 + heat * heat * 0.06);
  }

  slope *= mix(1.0, 0.6, sat((dist - 7.0) / 14.0));      // far lips would sparkle against the low sun
  // basalt scree and ash beyond the arena floor, so the middle distance is not one pale sheet
  let wild = smoothstep(13.0, 30.0, max(abs(p.x) - 8.0, -p.y));
  let scree = smoothstep(0.34, 0.56, vnoise2(p * 0.11 + 63.0) * 0.65 + vnoise2(p * 0.47) * 0.35);
  col *= 1.0 - wild * 0.22;
  col = mix(col, SOIL_ROCKDARK * (0.6 + 0.9 * m3), wild * scree * 0.9);
  if (wild > 0.01) {                                          // broken bedrock: the strata set laid flat at a large scale
    let uv = ROT_B * p / 11.0; let rx = ROT_B * dxp / 11.0; let ry = ROT_B * dyp / 11.0;
    let ra = textureSampleGrad(setA, sRepeat, uv, 2, rx, ry); let rb = textureSampleGrad(setB, sRepeat, uv, 2, rx, ry);
    col *= mix(1.0, 0.55 + 0.9 * ra.g, wild * 0.7);
    col *= 1.0 - rb.b * wild * 0.45;
    slope += transpose(ROT_B) * ((rb.rg - 0.5) * 3.2) * wild;
    ao *= mix(1.0, ra.a, wild * 0.7);
  }
  let N = normalize(Ng + vec3f(slope.x, 0.0, slope.y) * Ng.y);
  return packG(i.world, col, 1.0, N, rough, emissive, mix(1.0, ao, 0.92), -t * DEPTH * fade, shadow, skyTex);
}
