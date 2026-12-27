// A creek of runoff: black and oily sober. High, contour lines of every colour sliding downstream.
shader_type spatial;

global uniform float fumes;
global uniform float trip;

varying vec3 wpos;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// same wave as neon_surface, and a bit above it, so the floor doesn't swallow it
	float h = clamp(fumes + trip * 0.8, 0.0, 1.5);
	vec3 w = wpos;
	VERTEX += vec3(sin(w.y * 1.1 + TIME * 1.9 + w.z * 0.6), sin(w.x * 0.7 + w.z * 0.5 + TIME * 1.3), cos(w.z * 0.9 + TIME * 1.6 + w.x * 0.4)) * 0.18 * h * h;
	VERTEX.y += 0.1 * h;
}

void fragment() {
	// UV.x across, UV.y in metres downstream. the bank is ragged
	float side = abs(UV.x - 0.5) * 2.0;
	if (side > 0.72 + 0.28 * noise(wpos.xz * 1.6)) {
		discard;
	}
	float h = clamp(fumes + trip * 0.7, 0.0, 1.0);
	vec2 p = vec2(UV.x * 3.0, UV.y * 0.55 - TIME * 0.22);
	p += 0.9 * vec2(noise(p * 1.3 + 4.0), noise(p * 1.1 + 9.0));
	float n = noise(p) + 0.45 * noise(p * 2.3 + 2.0);
	float bands = n * 7.0;
	float f = fract(bands);
	float fw = fwidth(bands) * 1.5;
	float line = smoothstep(0.5 - fw, 0.5, f) - smoothstep(1.0 - fw, 1.0, f);
	vec3 hue = 0.5 + 0.5 * cos(6.2831 * (floor(bands) * 0.23 + vec3(0.0, 0.33, 0.67)));
	vec3 sheen = 0.5 + 0.5 * cos(6.2831 * (n * 1.2 + vec3(0.0, 0.33, 0.67)));
	float e = 0.12;
	vec3 wn = normalize(vec3(n - noise(p + vec2(e, 0.0)) - 0.45 * noise(p * 2.3 + 2.0), 5.0, 0.2));
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	ALBEDO = mix(vec3(0.025, 0.03, 0.028) + sheen * 0.018, hue * 0.1, h);
	ROUGHNESS = 0.07;
	SPECULAR = 0.6;
	EMISSION = hue * (0.12 + 1.5 * line) * h;
}
