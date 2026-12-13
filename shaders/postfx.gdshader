// Full-screen trip: chromatic aberration, melt, swirl, double vision, hue drift.
shader_type canvas_item;

global uniform float fumes;
global uniform float trip;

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
	vec3 col;
	col.r = textureLod(screen_tex, uv + dir * caamt, blur).r;
	col.g = textureLod(screen_tex, uv, blur).g;
	col.b = textureLod(screen_tex, uv - dir * caamt, blur).b;

	// double vision
	vec2 eo = vec2(sin(TIME * 0.7), cos(TIME * 0.53)) * 0.025 * hi;
	vec3 echo = textureLod(screen_tex, uv + eo, blur + 1.0).rgb;
	col = mix(col, max(col, hue_shift(echo, 2.0)), 0.45 * hi);
	// mirrored kaleido bleed from shrooms
	if (tr > 0.01) {
		vec3 k = textureLod(screen_tex, vec2(1.0 - uv.x, uv.y), blur).rgb;
		col = mix(col, max(col, hue_shift(k, TIME)), smoothstep(0.3, 1.0, tr) * 0.35);
	}

	// saturation + hue drift
	float l = dot(col, vec3(0.299, 0.587, 0.114));
	col = mix(vec3(l), col, 1.0 + 1.1 * hi);
	col = hue_shift(col, hi * (TIME * 0.5 + r * 3.0) * 0.6);
	col += hue_shift(vec3(0.6, 0.0, 0.4), TIME + r * 6.0) * smoothstep(0.35, 0.9, r) * 0.25 * hi;

	// vignette
	float vig = smoothstep(0.95, 0.3, r * (1.0 + 0.3 * f));
	col *= mix(1.0, vig, 0.55);
	// hurt
	col = mix(col, vec3(0.9, 0.0, 0.08), hurt * 0.45 * smoothstep(0.15, 0.75, r));
	// grain + scanlines
	float g = hash(FRAGCOORD.xy + fract(TIME) * 100.0) - 0.5;
	col += g * (0.035 + 0.05 * hi);
	col *= 1.0 - 0.05 * hi * (0.5 + 0.5 * sin(FRAGCOORD.y * 3.14159));
	// a touch less light right at the top. only that: the strobing is the point
	col *= 1.0 - 0.08 * smoothstep(0.5, 1.0, hi);
	// blackout
	col *= 1.0 - blackout * 0.9;
	col = mix(col, col * vec3(0.4, 0.1, 0.2), blackout * 0.5);
	COLOR = vec4(col, 1.0);
}
