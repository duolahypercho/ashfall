// Lighting shared by every raw draw of the ground debris. The including shader declares the frame, vsm, gi and screenlight chunks.
fn flatNormal(world : vec3f) -> vec3f {
  var n = normalize(cross(dpdx(world), dpdy(world)) + vec3f(0.0, 1e-9, 0.0));
  if (dot(n, frame.camPos.xyz - world) < 0.0) { n = -n; }
  return n;
}

// Same terms as the spatial ground (surface.gdshaderinc + light.wgsl), so a lump and the soil it lies on match.
fn light(world : vec3f, pix : vec2f, size : f32, albedo : vec3f, N : vec3f, rough : f32, glow : f32) -> vec4f {
  let toCam = frame.camPos.xyz - world; let dist = length(toCam); let V = toCam / dist;
  // grains sitting on or in the soil get darkened where they meet it
  let above = world.y - heightAt(world.xz);
  let ao = mix(0.5, 1.0, sat(above / max(size * 1.4, 0.008)));
  let L = frame.sunDir.xyz; let NoL = sat(dot(N, L)); let NoV = max(dot(N, V), 0.02);
  var sun = 0.0;
  if (NoL > 0.0) { sun = sunShadow(world + N * 0.004, N, pix, dist); }
  let a = rough * rough; let H = normalize(L + V);
  let spec = D_GGX(sat(dot(N, H)), a) * V_Smith(NoV, max(NoL, 0.01), a) * F_Schlick(vec3f(0.04), sat(dot(V, H)));
  var col = (albedo * INV_PI + spec) * frame.sunColor.rgb * NoL * sun * mix(1.0, ao, 0.5);
  var E = giProbe(world, N);
  let R = reflect(-V, N);
  for (var k = 0u; k < frame.counts.x; k++) {
    let l = lights[k];
    if (l.kind == 1.0) { continue; }
    let s = sampleLight(l, world, R);
    E += l.color * s.atten * sat(dot(N, s.L));
  }
  col += albedo * INV_PI * E * ao;
  let hot = sat(glow);
  col += vec3f(1.0, 0.27, 0.045) * hot * hot * 7.0;
  return vec4f(col, 1.0);
}

