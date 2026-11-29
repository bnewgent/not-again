// Full-screen trip: chromatic aberration, melt, swirl, double vision, hue drift.
shader_type canvas_item;

global uniform float fumes;
global uniform float trip;
#include "res://shaders/palette.gdshaderinc"

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float hurt = 0.0;
uniform float blackout = 0.0;

vec3 hue_shift(vec3 c, float a) {
	const vec3 k = vec3(0.57735);
	float ca = cos(a);
	return c * ca + cross(k, c) * sin(a) + k * dot(k, c) * (1.0 - ca);
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	float f = clamp(fumes, 0.0, 1.0);
	float tr = clamp(trip, 0.0, 1.0);
	float hi = clamp(f + tr * 0.8, 0.0, 1.2);
	vec2 uv = SCREEN_UV;
	float aspect = SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x;

	vec2 c = uv - 0.5;
	// breathing zoom
	c *= 1.0 - (sin(TIME * 1.1) * 0.5 + 0.5) * 0.035 * hi;
	// swirl around the center
	vec2 ca2 = vec2(c.x * aspect, c.y);
	float r = length(ca2);
	float ang = (tr * 0.9 + f * 0.25) * sin(TIME * 0.35) * smoothstep(0.8, 0.0, r);
	float sa = sin(ang);
	float co = cos(ang);
	ca2 = vec2(co * ca2.x - sa * ca2.y, sa * ca2.x + co * ca2.y);
	c = vec2(ca2.x / aspect, ca2.y);
	// melt waves
	c += vec2(sin(uv.y * 13.0 + TIME * 2.3), cos(uv.x * 9.0 + TIME * 1.7)) * 0.007 * hi * hi;
	c.y += sin(uv.x * 30.0 + TIME * 4.0) * 0.002 * f;
	uv = c + 0.5;

	float blur = blackout * 4.5 + f * 0.6;
	vec2 dir = uv - 0.5;
	float caamt = 0.002 + 0.028 * f * f + 0.012 * tr + hurt * 0.025;
	// colour fringing in palette colours (amber one side, teal the other) instead of a raw R/B split
	vec3 col = textureLod(screen_tex, uv, blur).rgb;
	vec3 fa = textureLod(screen_tex, uv + dir * caamt, blur).rgb;
	vec3 fb = textureLod(screen_tex, uv - dir * caamt, blur).rgb;
	float lc = dot(col, vec3(0.333));
	col += PAL_AMBER * max(0.0, dot(fa, vec3(0.333)) - lc) * 0.9;
	col += PAL_TEAL * max(0.0, dot(fb, vec3(0.333)) - lc) * 0.9;
	col -= vec3(0.5) * max(0.0, lc - dot(fa + fb, vec3(0.1667))) * 0.4;

	// double vision
	vec2 eo = vec2(sin(TIME * 0.7), cos(TIME * 0.53)) * 0.025 * hi;
	vec3 echo = textureLod(screen_tex, uv + eo, blur + 1.0).rgb;
	col = mix(col, max(col, PAL_TEAL * dot(echo, vec3(0.45))), 0.45 * hi);
	// mirrored kaleido bleed from shrooms
	if (tr > 0.01) {
		vec3 k = textureLod(screen_tex, vec2(1.0 - uv.x, uv.y), blur).rgb;
		col = mix(col, max(col, pal(TIME * 0.05) * dot(k, vec3(0.4))), smoothstep(0.3, 1.0, tr) * 0.35);
	}

	// colour grade: the higher you are, the more the whole frame is pulled into the palette
	// (a gradient map, not a hue rotation - so it never goes rainbow)
	float l = dot(col, vec3(0.299, 0.587, 0.114));
	col = mix(vec3(l), col, 1.0 + 0.35 * hi);
	col = mix(col, pal_grade(col, TIME * 0.2 + r * 2.0), smoothstep(0.05, 0.6, hi) * 0.42);
	col += PAL_CORAL * smoothstep(0.45, 0.95, r) * 0.08 * hi;

	// vignette
	float vig = smoothstep(0.95, 0.3, r * (1.0 + 0.3 * f));
	col *= mix(1.0, vig, 0.55 + 0.3 * hi);   // mostly black at the edges when high
	// hurt
	col = mix(col, vec3(0.9, 0.0, 0.08), hurt * 0.45 * smoothstep(0.15, 0.75, r));
	// grain + scanlines
	float g = hash(FRAGCOORD.xy + fract(TIME) * 100.0) - 0.5;
	col += g * (0.035 + 0.05 * hi);
	col *= 1.0 - 0.05 * hi * (0.5 + 0.5 * sin(FRAGCOORD.y * 3.14159));
	// blackout
	col *= 1.0 - blackout * 0.9;
	col = mix(col, col * vec3(0.4, 0.1, 0.2), blackout * 0.5);
	COLOR = vec4(col, 1.0);
}
