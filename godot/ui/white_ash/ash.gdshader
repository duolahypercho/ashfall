shader_type canvas_item;
render_mode unshaded;

uniform float cycle = 0.0;
uniform vec2 extent = vec2(1.0);
varying vec4 pigment;
varying float soft;

void vertex() {
	vec2 seed = VERTEX + 0.5;
	vec3 r = fract(sin(vec3(dot(seed, vec2(71.9, 87.1)), dot(seed, vec2(9.7, 13.8)), dot(seed, vec2(33.4, 67.8)))) * 3813.73);
	float near = pow(r.z, 4.0);
	float t = cycle * TAU;
	float ember = step(0.77, r.x);
	float drift = 0.16 + near * 0.5;
	// Two staggered lifetimes in the foreground. Fade away before respawning.
	float age = fract(17.6 * r.y + 6.733 * r.z + cycle * (1.0 + step(0.81, near)));
	float gust = sin(t * 2.0 + seed.y * 6.28);
	vec2 center = seed - 0.5;
	center.y += (age - 0.5) * drift * mix(1.0, -1.0, ember) + gust * 0.027;
	center.x += (age - 0.5) * (0.18 + 0.31 * near) + sin(t + seed.y * 16.0) * 0.032;
	float angle = r.y * 6.28 + 0.7 * gust + t * floor(r.x * 3.0);
	vec2 dir = vec2(cos(angle), sin(angle));
	float radius = 1.4 + 1.9 * r.y + near * near * 10.5;
	vec2 offset = (UV * 2.0 - 1.0) * vec2(radius, radius * (0.27 + 0.37 * abs(gust)));
	offset = mat2(dir, vec2(-dir.y, dir.x)) * offset;
	VERTEX = center + offset / (vec2(1920.0, 1080.0) * extent);
	float a = smoothstep(0.0, 0.14, age) * (1.0 - smoothstep(0.76, 1.0, age));
	a *= 1.0 - smoothstep(0.11, 0.22, center.x * extent.x);
	float flicker = 0.70 + 0.30 * sin(t * 5.0 + r.x * 30.0);
	vec3 ash = mix(vec3(0.028, 0.025, 0.03), vec3(1.0), step(0.3, r.x));
	vec3 hot = vec3(1.8, 0.35, 0.08) * flicker;
	pigment = vec4(mix(ash, hot, ember), a * (0.7 - 0.35 * near) * flicker);
	soft = 0.26 + near * 0.74;
}

void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	float falloff = 1.0 - smoothstep(1.0 - soft, 1.0, length(q));
	COLOR = vec4(pigment.rgb, pigment.a * falloff);
}
