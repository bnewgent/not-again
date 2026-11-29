shader_type sky;

global uniform float fumes;
global uniform float trip;

uniform vec3 neb_a : source_color = vec3(0.5, 0.05, 0.6);
uniform vec3 neb_b : source_color = vec3(0.05, 0.35, 0.6);

float hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float vnoise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i + vec3(0, 0, 0)), hash(i + vec3(1, 0, 0)), f.x),
	               mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
	           mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x),
	               mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

float fbm(vec3 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 5; i++) {
		v += vnoise(p) * a;
		p *= 2.03;
		a *= 0.5;
	}
	return v;
}

vec3 hue_shift(vec3 c, float a) {
	const vec3 k = vec3(0.57735);
	float ca = cos(a);
	return c * ca + cross(k, c) * sin(a) + k * dot(k, c) * (1.0 - ca);
}

void sky() {
	vec3 d = EYEDIR;
	float h = clamp(fumes + trip, 0.0, 1.5);
	float n = fbm(d * 2.5 + vec3(TIME * 0.01));
	float n2 = fbm(d * 5.0 - vec3(TIME * 0.015) + n);
	vec3 neb = mix(neb_a, neb_b, n2) * smoothstep(0.35, 0.85, n) * 1.6;
	vec3 sp = d * 220.0;
	vec3 cell = floor(sp);
	vec3 fr = fract(sp) - 0.5;
	float rnd = hash(cell);
	float star = step(0.985, rnd) * smoothstep(0.35, 0.0, length(fr));
	star *= 0.6 + 0.4 * sin(TIME * 3.0 + rnd * 100.0);
	vec3 col = vec3(0.005, 0.0, 0.02) + neb + vec3(star) * 3.0;
	col = hue_shift(col, h * TIME * 0.5);
	COLOR = col;
}
