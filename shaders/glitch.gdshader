// Enemy material: looks like a plain real animal when sober, glitchy neon the higher you get.
shader_type spatial;

global uniform float fumes;
global uniform float trip;
global uniform float hue_fumes;   // fumes and trip for anything times TIME, see g.gd

uniform vec3 color : source_color = vec3(0.2, 1.0, 0.5);
uniform vec3 real_color : source_color = vec3(0.3, 0.27, 0.24);
uniform float glow = 1.6;
uniform float sober_glow = 0.0;
instance uniform float flash = 0.0;
instance uniform float seed = 0.0;

float h1(float n) {
	return fract(sin(n) * 43758.5453);
}

vec3 hue_shift(vec3 c, float a) {
	const vec3 k = vec3(0.57735);
	float ca = cos(a);
	return c * ca + cross(k, c) * sin(a) + k * dot(k, c) * (1.0 - ca);
}

void vertex() {
	float h = clamp(fumes + trip, 0.0, 1.0);
	float q = floor(TIME * 14.0 + seed * 10.0);
	float band = floor(VERTEX.y * 8.0);
	float j = step(0.85, h1(q + band * 7.0 + seed));
	VERTEX.x += (h1(q * 1.3 + band) - 0.5) * 0.25 * j * h;
}

void fragment() {
	float h = clamp((fumes + trip) * 1.4, 0.0, 1.0);
	vec3 c = hue_shift(color, TIME * hue_fumes * 2.0 + seed + trip * 3.0);
	float scan = 0.6 + 0.4 * step(0.5, fract(FRAGCOORD.y * 0.25));
	ALBEDO = mix(real_color, c * 0.25, h);
	ROUGHNESS = mix(0.9, 0.6, h);
	EMISSION = c * (glow * h * scan + sober_glow) + vec3(flash * 4.0);
}
