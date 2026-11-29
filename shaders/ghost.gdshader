// Translucent smoky figure (shadow people, ghost of your homie).
shader_type spatial;
render_mode unshaded, cull_back;

global uniform float fumes;

uniform vec3 rim_color : source_color = vec3(0.55, 0.1, 1.0);
uniform vec3 core_color : source_color = vec3(0.0);
uniform float base_alpha = 0.55;
uniform float presence = 1.0;
// world-space heights: fully gone below fade_y0, fully there above fade_y1 (legs dissolve into smoke)
uniform float fade_y0 = -1000.0;
uniform float fade_y1 = -999.0;
// 0..1: rolling scanline bands, like a bad VHS of someone who used to be here
uniform float scan = 0.0;
// 0..1: occasional low-poly vertex snapping
uniform float snap = 0.0;
instance uniform float flash = 0.0;

varying vec3 wpos;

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

void vertex() {
	VERTEX += NORMAL * sin(TIME * 3.0 + VERTEX.y * 6.0) * 0.03;
	// every so often the mesh drops to a coarser grid for a few frames
	float glitch_on = step(0.93, fract(sin(floor(TIME * 6.0) * 12.9898) * 43758.5453)) * snap;
	VERTEX = mix(VERTEX, floor(VERTEX * 22.0 + 0.5) / 22.0, glitch_on);
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.0);
	float n = vnoise(wpos * 3.0 + vec3(0.0, TIME * 1.2, 0.0));
	float band = step(0.5, fract(wpos.y * 22.0 - TIME * 1.5));
	float roll = smoothstep(0.0, 0.04, abs(fract(wpos.y * 0.6 - TIME * 0.35) - 0.5) - 0.02);
	vec3 col = mix(core_color, rim_color * 2.5, fres) * (0.15 + 1.25 * fumes);
	col += rim_color * (1.0 - roll) * scan * 1.5;
	ALBEDO = col + vec3(flash * 1.6);
	float a = base_alpha * (0.6 + 0.6 * fumes) + fres * 0.5 - n * 0.25 + flash;
	a *= 1.0 - scan * 0.35 * band;
	a *= smoothstep(fade_y0, fade_y1, wpos.y + (n - 0.5) * 0.25);
	ALPHA = clamp(a, 0.0, 1.0) * presence;
}
