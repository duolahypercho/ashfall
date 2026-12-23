shader_type canvas_item;
render_mode unshaded;

// Only the life and energy strips use this material. A stable screen-space
// grain in the paper and diagonal hatching in the graphite survive scaling.
void fragment() {
	vec2 p = floor(FRAGCOORD.xy);
	float fibre = fract(52.982 * fract(dot(p, vec2(0.06711056, 0.00583715))));
	float hatch = step(0.74, fract((p.x + p.y) * 0.25));
	float ink = 1.0 - smoothstep(0.02, 0.18, COLOR.r);
	COLOR.rgb *= 0.93 + 0.14 * fibre + ink * hatch * 0.45;
}
