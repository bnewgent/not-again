// The LED wall behind the DJ: a grid of dots playing visuals on the beat.
// Bars of an equaliser, a tunnel, a scanning stripe; a new one every bar.
shader_type spatial;
render_mode unshaded;

global uniform float fumes;
uniform float beat = 0.0;

float h2(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

vec3 pal(float k) {
	k = fract(k);
	if (k < 0.25) return vec3(1.0, 0.08, 0.55);
	if (k < 0.5) return vec3(0.12, 0.35, 1.0);
	if (k < 0.75) return vec3(0.55, 0.12, 1.0);
	return vec3(0.05, 1.0, 0.75);
}

void fragment() {
	vec2 res = vec2(72.0, 28.0);
	vec2 px = floor(UV * res);
	vec2 f = fract(UV * res);
	float led = smoothstep(0.5, 0.3, length(f - 0.5));
	vec2 uv = (px + 0.5) / res;
	float bar = floor(beat / 4.0);
	float ph = fract(beat);
	float kick = exp(-ph * 4.0);
	float mode = mod(bar, 3.0);
	vec3 c = vec3(0.0);
	float y = 1.0 - uv.y;
	if (mode < 1.0) {
		float col = floor(px.x / 3.0);
		float hgt = h2(vec2(col, floor(beat * 2.0)));
		hgt = hgt * hgt * (0.55 + 0.45 * kick) + 0.05;
		c = step(y, hgt) * mix(pal(bar * 0.25), pal(bar * 0.25 + 0.5), y / max(hgt, 0.01));
	} else if (mode < 2.0) {
		vec2 p = (uv - 0.5) * vec2(2.6, 1.0);
		float r = length(p) + 0.001;
		float a = atan(p.y, p.x);
		float ring = step(0.5, fract(0.35 / r - beat * 0.5));
		float spoke = step(0.5, fract(a * 6.0 / 6.2832 + beat * 0.125));
		c = pal(floor(0.35 / r - beat * 0.5) * 0.25) * mix(ring, ring * spoke, 0.5) * smoothstep(0.04, 0.2, r);
	} else {
		float s = step(0.82, fract(uv.x * 3.0 - beat * 0.5)) + step(0.9, fract(y * 2.0 + beat));
		c = pal(bar * 0.25 + 0.25) * clamp(s, 0.0, 1.0);
	}
	ALBEDO = c * led * (1.2 + 1.8 * kick) * mix(1.0, 1.6, fumes) + vec3(0.01) * led;
}
