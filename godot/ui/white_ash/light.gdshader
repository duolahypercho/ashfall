shader_type canvas_item;
render_mode unshaded, blend_disabled;

uniform vec2 extent = vec2(1.0);
uniform float cycle = 0.0;
uniform bool paper = false;
uniform float strength = 1.0;
varying vec2 art_uv;
varying vec2 home_uv;
varying vec2 light;

void vertex() {
	home_uv = (UV - 0.5) * extent + 0.5;
	// Uniform cover crop for the illustration. Keep its right edge just
	// to the left of the cursor and keep the logo in the menu's safe area.
	float zoom = min(1.38, max(extent.y, 1.0 + (extent.x - 1.0) / 1.4));
	vec2 pivot = vec2(0.70, 0.50);
	art_uv = (home_uv - pivot) / zoom + pivot;
	float t = cycle * TAU;
	light.x = 0.48 + 0.37 * sin(t * 2.0 - 0.6) + 0.14 * sin(t * 5.0);
	light.y = pow(max(0.0, cos(t * 2.0 + 0.4)), 8.0) * (0.75 + 0.25 * cos(t * 16.0));
}

float glow(vec2 delta) {
	return exp2(-dot(delta, delta));
}

// The gap between the mane and the wordmark follows the left leg of the A.
bool logo(vec2 p) {
	return p.x > max(0.674, 0.748 - 0.347 * p.y) && p.x < 0.996 && p.y > 0.094 && p.y < 0.266;
}

void fragment() {
	vec3 rgb;
	if (paper) {
		float tooth = fract(52.982 * fract(dot(floor(FRAGCOORD.xy), vec2(0.06711056, 0.00583715))));
		rgb = mix(vec3(0.84, 0.83, 0.81), vec3(0.68, 0.68, 0.69), UV.y) + vec3(0.025 * tooth);
	} else {
		vec2 uv = art_uv;
		if (extent.x > 1.001 || extent.y > 1.001) {
			if (logo(home_uv)) uv = home_uv;
			else if (logo(art_uv)) uv = vec2(0.75 + 0.71 * (uv.x - 0.674), uv.y + 0.33);
			if (uv.x > 1.0) {
				uv.x = 1.0 - abs(fract((uv.x - 1.0) * 2.0 + 0.5) - 0.5) * 0.46;
				uv.y = 0.33 + 0.65 * uv.y;
			}
		}
		rgb = texture(TEXTURE, clamp(uv, vec2(0.00045), vec2(0.99955))).rgb;
		vec2 p = art_uv * vec2(1672.0, 941.0);
		vec2 eye = p - vec2(550.0, 258.0);
		float bloom = glow(eye / vec2(27.0, 16.0)) * 0.24 + glow(eye / vec2(6.0, 7.0)) * 1.7;
		rgb += vec3(1.0, 0.065, 0.012) * bloom * light.x * strength;
		float storm = glow((p - vec2(120.0, 821.0)) / vec2(250.0, 160.0));
		float rim = glow((p - vec2(302.0, 297.0)) / vec2(180.0, 110.0));
		rgb += vec3(0.022, 0.057, 0.115) * (storm + rim * 0.6) * light.y * strength;
		if (art_uv.x < 0.0 || art_uv.y < 0.0 || art_uv.y > 1.0) rgb = vec3(0.012, 0.012, 0.014);
	}
	COLOR = vec4(rgb, 1.0);
}
