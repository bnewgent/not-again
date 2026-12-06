// A shell around a dropped bullet that pulses the world behind it into its photo negative.
// Whatever the trip has done to the colors, an inverted blob still stands out.
shader_type spatial;
render_mode unshaded, cull_back, depth_draw_never, shadows_disabled;

global uniform float fumes;
global uniform float trip;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear;

void fragment() {
	float high = clamp((fumes + trip) * 1.4, 0.0, 1.0);
	vec3 w = NODE_POSITION_WORLD;
	float pulse = smoothstep(0.35, 0.75, 0.5 + 0.5 * sin(TIME * 5.0 + w.x * 3.1 + w.z * 1.7));
	float rim = smoothstep(0.0, 0.6, clamp(dot(NORMAL, VIEW), 0.0, 1.0));
	vec3 s = texture(screen_tex, SCREEN_UV).rgb;
	ALBEDO = mix(s, vec3(1.0) - s, pulse * rim * mix(0.3, 1.0, high));
	ALPHA = 1.0;
}
