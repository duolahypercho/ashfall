struct GIParams {
  rot   : vec4f,               // ray rotation quaternion, new every frame
  a     : vec4f,               // x rays per probe, y hysteresis, z reaction 0..1, w frames since bake
  flags : vec4f,               // x probes on, y screen space on, z history reset, w furnace test
  half  : vec4f,               // half resolution w, h, 1/w, 1/h
  cl    : array<vec4f, 8>,     // bounding sphere of each capsule cluster
  clr   : array<vec4u, 8>,     // first capsule, count
  n     : vec4u,               // x clusters, y proxies, z quality tier
};
