// Still water in the woods and the jungle. Sober: black, with slow ripples in what it reflects.
// High: the ripples glow, thin rings drifting over dark water. Everything comes from the world
// position, so pieces that overlap read as one sheet.
shader_type spatial;
render_mode world_vertex_coords;

global uniform float fumes;
global uniform float trip;

uniform vec3 real_color : source_color = vec3(0.03, 0.045, 0.03);
uniform vec3 glow_a : source_color = vec3(0.05, 0.75, 0.7);
uniform vec3 glow_b : source_color = vec3(0.6, 0.15, 0.85);
uniform float ragged = 0.6;
uniform float lift = 0.06;

varying vec3 wpos;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

float ripple(vec2 p) {
	return noise(p * 0.9 + vec2(TIME * 0.12, TIME * 0.07)) + 0.5 * noise(p * 2.1 - vec2(TIME * 0.1, -TIME * 0.16));
}

void vertex() {
	float h = clamp(fumes + trip * 0.8, 0.0, 1.5);
	vec3 w = VERTEX;
	wpos = w;
	// same wave as neon_surface, so it stays glued to the ground
	vec3 off = vec3(sin(w.y * 1.1 + TIME * 1.9 + w.z * 0.6),
	                sin(w.x * 0.7 + w.z * 0.5 + TIME * 1.3),
	                cos(w.z * 0.9 + TIME * 1.6 + w.x * 0.4));
	VERTEX += off * 0.18 * h * h;
	VERTEX.y += lift * h;
}

void fragment() {
	float r = length((UV - 0.5) * 2.0);
	float edge = 1.0 - ragged * 0.6 * noise(wpos.xz * 1.6);
	if (r > edge) {
		discard;
	}
	float h = clamp(fumes + trip * 0.7, 0.0, 1.0);
	vec2 p = wpos.xz;
	float n = ripple(p);
	float e = 0.08;
	vec3 wn = normalize(vec3(n - ripple(p + vec2(e, 0.0)), 1.6, n - ripple(p + vec2(0.0, e))));
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	float v = n * 5.0;
	float fw = max(fwidth(v), 0.001);
	float line = 1.0 - smoothstep(0.03, 0.03 + fw * 1.5, abs(fract(v) - 0.5));
	line *= 1.0 - smoothstep(0.35, 0.9, fw);   // far off they'd only shimmer
	vec3 hue = mix(glow_a, glow_b, smoothstep(0.3, 0.7, noise(p * 0.25 + TIME * 0.03)));
	ALBEDO = mix(real_color, real_color * 0.4, h);
	ROUGHNESS = 0.08;
	SPECULAR = 0.5;
	EMISSION = hue * h * (line * 0.9 + 0.03);
}
