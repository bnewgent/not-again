// A mirror ball: little square mirrors, each tilted its own way, some catching a light and flashing.
shader_type spatial;

float h2(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec2 g = UV * vec2(48.0, 24.0);
	vec2 cell = floor(g);
	vec2 f = fract(g);
	float seam = smoothstep(0.0, 0.1, f.x) * smoothstep(1.0, 0.9, f.x) * smoothstep(0.0, 0.1, f.y) * smoothstep(1.0, 0.9, f.y);
	vec3 tilt = vec3(h2(cell) - 0.5, h2(cell + 7.1) - 0.5, 0.0) * 0.5;
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(tilt, 0.0)).xyz);
	ALBEDO = vec3(0.75) * seam + vec3(0.05);
	METALLIC = 1.0;
	ROUGHNESS = mix(0.6, 0.04, seam);
	float flash = step(0.985, h2(cell + floor(TIME * 9.0) * 0.37));
	EMISSION = vec3(1.0, 0.95, 1.0) * flash * 6.0 * seam;
}
