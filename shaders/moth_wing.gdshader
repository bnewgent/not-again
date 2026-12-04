// Moth wing: lint grey with dull eye spots sober, orange and violet with staring yellow eyes when high.
shader_type spatial;
render_mode cull_disabled;

global uniform float fumes;
global uniform float trip;

uniform vec2 eye = vec2(0.8, -0.3);   // eye spot center, in meters along the wing
uniform float eye_r = 0.19;
instance uniform float flash = 0.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	float h = clamp((fumes + trip) * 1.4, 0.0, 1.0);
	float d = length(UV - eye) / eye_r;
	float band = step(0.5, fract(UV.x * 3.2 + sin(UV.y * 11.0) * 0.22));
	float lint = hash(floor(UV * 45.0));
	float vein = step(0.93, fract(atan(UV.y - 0.1, UV.x + 0.15) * 4.5));

	vec3 real = mix(vec3(0.34, 0.31, 0.27), vec3(0.2, 0.17, 0.14), band) * (0.7 + 0.5 * lint);
	real *= 1.0 - 0.35 * vein;
	vec3 neon = mix(vec3(1.0, 0.4, 0.04), vec3(0.4, 0.08, 1.0), band) * (0.75 + 0.35 * lint);
	neon *= 1.0 - 0.6 * vein;
	if (d < 1.0) {
		real = vec3(0.09, 0.075, 0.06);
		neon = vec3(0.2, 0.02, 0.45);
	}
	if (d < 0.72) {
		real = vec3(0.4, 0.34, 0.2);
		neon = vec3(1.0, 0.85, 0.1);
	}
	if (d < 0.34) {
		real = vec3(0.03);
		neon = vec3(0.0);
	}
	ALBEDO = mix(real, neon * 0.3, h);
	ROUGHNESS = 1.0;
	// paper thin: light both sides the same, and let a lamp shine through
	vec3 n = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	NORMAL = dot(n, VIEW) < 0.0 ? -n : n;
	BACKLIGHT = real * 0.6;
	EMISSION = neon * h * 1.5 + vec3(flash * 4.0);
}
