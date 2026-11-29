shader_type spatial;
render_mode unshaded, cull_disabled;

void fragment() {
	vec2 p = UV - 0.5;
	float r = length(p);
	float a = atan(p.y, p.x);
	float sw = sin(a * 5.0 + r * 30.0 - TIME * 6.0);
	vec3 c = 0.5 + 0.5 * cos(vec3(0.0, 2.0, 4.0) + r * 10.0 - TIME * 3.0 + sw);
	float edge = smoothstep(0.5, 0.38, r);
	ALBEDO = c * 2.2 * edge + vec3(1.0) * smoothstep(0.08, 0.0, r) * 3.0;
	ALPHA = edge;
}
