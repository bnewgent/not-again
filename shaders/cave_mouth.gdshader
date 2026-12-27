// The cave going on behind the boss: cold grey light off wet rock sober, teal when you're high.
shader_type spatial;
render_mode unshaded, cull_disabled;

global uniform float fumes;
global uniform float trip;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

void fragment() {
	float h = clamp((fumes + trip) * 1.3, 0.0, 1.0);
	vec2 p = vec2((UV.x - 0.5) * 2.0, 1.0 - UV.y);          // x -1..1, y 0 at the floor
	float arch = length(vec2(p.x, max(0.0, p.y - 0.45) * 1.8)) + 0.16 * (noise(vec2(atan(p.x, p.y + 0.1) * 5.0, 1.0)) - 0.5);
	if (arch > 0.92) {
		discard;
	}
	// rows of hanging rock, each further off and paler
	float lit = 0.0;
	for (int i = 0; i < 4; i++) {
		float fi = float(i);
		float x = p.x * (5.0 + fi * 2.5) + fi * 7.3;
		float tooth = noise(vec2(x, fi)) * 0.35 + 0.22 * pow(noise(vec2(x * 3.0, fi + 5.0)), 2.0);
		float low = noise(vec2(x * 0.8, fi + 20.0)) * 0.16;
		float open = step(p.y, 0.96 - fi * 0.04 - tooth * (1.0 - fi * 0.18)) * step(low * (1.0 - fi * 0.2) + fi * 0.025, p.y);
		if (open < 0.5) {
			break;
		}
		lit = (fi + 1.0) / 4.0;
	}
	float glow = exp(-dot(p - vec2(0.1, 0.4), p - vec2(0.1, 0.4)) * 1.6);
	vec3 sober = mix(vec3(0.008, 0.01, 0.011), vec3(0.085, 0.11, 0.115), lit * glow);
	vec3 teal = mix(vec3(0.0, 0.03, 0.05), vec3(0.05, 0.75, 0.75), lit * glow);
	ALBEDO = mix(sober, teal, h) * smoothstep(0.92, 0.75, arch);
}
