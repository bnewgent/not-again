// Translucent smoky figure (shadow people, ghost of your homie).
shader_type spatial;
render_mode unshaded, cull_back;

global uniform float fumes;

uniform vec3 rim_color : source_color = vec3(0.55, 0.1, 1.0);
uniform vec3 core_color : source_color = vec3(0.0);
uniform float base_alpha = 0.55;
uniform float presence = 1.0;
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
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX += NORMAL * sin(TIME * 3.0 + VERTEX.y * 6.0) * 0.03;
}

void fragment() {
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.0);
	float n = vnoise(wpos * 3.0 + vec3(0.0, TIME * 1.2, 0.0));
	ALBEDO = mix(core_color, rim_color * 2.5, fres) * (0.15 + 1.25 * fumes) + vec3(flash * 3.0);
	ALPHA = clamp(base_alpha * (0.6 + 0.6 * fumes) + fres * 0.5 - n * 0.25 + flash, 0.05, 1.0) * presence;
}
