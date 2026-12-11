// The club's LED dance floor: 1 m glass tiles lit from under, on the music's beat.
// A new pattern every bar: sparkle, rings out from the middle, a diagonal sweep, a checkerboard flip.
shader_type spatial;

global uniform float fumes;
uniform float beat = 0.0;
uniform vec2 centre = vec2(0.0);

float h2(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

vec3 pal(float k) {
	k = fract(k);
	if (k < 0.2) return vec3(1.0, 0.08, 0.55);
	if (k < 0.4) return vec3(0.12, 0.35, 1.0);
	if (k < 0.6) return vec3(0.55, 0.12, 1.0);
	if (k < 0.8) return vec3(0.05, 1.0, 0.75);
	return vec3(1.0, 0.4, 0.05);
}

void fragment() {
	vec3 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 cell = floor(wp.xz);
	vec2 f = fract(wp.xz);
	float bt = floor(beat);
	float ph = fract(beat);
	float bar = floor(beat / 4.0);
	float mode = mod(bar + floor(h2(vec2(floor(bar / 4.0), 3.0)) * 4.0), 4.0);
	float on;
	float hue;
	if (mode < 1.0) {
		on = step(0.6, h2(cell + bt * 1.7));
		hue = h2(cell + bt * 0.31);
	} else if (mode < 2.0) {
		float r = length(cell + 0.5 - centre);
		on = step(0.55, fract((r - beat * 1.5) / 4.0));
		hue = bar * 0.2 + floor((r - beat * 1.5) / 4.0) * 0.2;
	} else if (mode < 3.0) {
		float d = cell.x + cell.y;
		on = step(0.65, fract((d - beat * 3.0) / 9.0));
		hue = bar * 0.37 + 0.1;
	} else {
		on = mod(cell.x + cell.y + bt, 2.0);
		hue = bar * 0.2 + on * 0.4;
	}
	float pulse = 0.35 + 0.65 * exp(-ph * 3.5);
	float grout = smoothstep(0.03, 0.08, f.x) * smoothstep(0.97, 0.92, f.x) * smoothstep(0.03, 0.08, f.y) * smoothstep(0.97, 0.92, f.y);
	// a dim glow in the off tiles, hot spot in the middle of lit ones
	float bulb = 1.0 - length(f - 0.5) * 0.9;
	vec3 col = pal(hue) * (on * pulse * bulb + 0.04) * grout;
	ALBEDO = vec3(0.015);
	ROUGHNESS = 0.08;
	SPECULAR = 0.8;
	EMISSION = col * mix(2.2, 4.0, fumes);
}
