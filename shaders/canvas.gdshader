// Tent canvas: faded red and cream stripes, filthy at the bottom, water-stained, seams.
// Walls stripe along their length in world space; a cone roof or awning stripes by its UV.
// High: the cloth goes black and the seams burn.
shader_type spatial;
render_mode cull_disabled;

global uniform float fumes;
uniform vec3 red : source_color = vec3(0.4, 0.06, 0.05);
uniform vec3 cream : source_color = vec3(0.52, 0.47, 0.37);
uniform float width = 0.55;
uniform float use_uv = 0.0;     // 1: stripe by UV.x (cones)
uniform float stripes = 24.0;
uniform vec3 neon_a : source_color = vec3(1.0, 0.12, 0.45);
uniform vec3 neon_b : source_color = vec3(0.15, 1.0, 0.8);

float h2(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h2(i), h2(i + vec2(1, 0)), f.x), mix(h2(i + vec2(0, 1)), h2(i + vec2(1, 1)), f.x), f.y);
}

void fragment() {
	vec3 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 wn = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
	float u = abs(wn.x) > abs(wn.z) ? wp.z : wp.x;
	float k = u / width;
	if (use_uv > 0.5) {
		k = UV.x * stripes;
	}
	float s = step(0.5, fract(k * 0.5));
	vec3 c = mix(red, cream, s);
	float y = use_uv > 0.5 ? 2.0 : wp.y;
	float dirt = smoothstep(1.4, 0.0, y) * 0.55;
	float stain = smoothstep(0.55, 0.75, vnoise(vec2(u * 0.8, wp.y * 0.5) + 3.1)) * 0.35;
	float weave = 0.9 + 0.1 * h2(floor(vec2(u * 40.0, wp.y * 40.0)));
	c *= (1.0 - dirt) * (1.0 - stain) * weave;
	c = mix(c, vec3(0.16, 0.12, 0.08), dirt * 0.6);
	float e = abs(fract(k) - 0.5);
	float seam = smoothstep(0.47, 0.5, e);
	c *= 1.0 - seam * 0.5;
	float hi = clamp(fumes, 0.0, 1.0);
	vec3 neon = mix(neon_a, neon_b, s);
	ALBEDO = mix(c, vec3(0.015), hi * 0.85);
	ROUGHNESS = 0.95;
	EMISSION = neon * (seam * 3.0 + 0.08 * s) * hi;
}
