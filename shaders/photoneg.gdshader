// Everything within `radius` of a dropped bullet flips to its photo negative, in pulses.
// Drawn as the inside of a sphere with no depth test, so it works from any angle, even
// standing in it. Each pixel looks up what the scene there really is (from the depth
// buffer) and only inverts it if that point is inside the sphere.
shader_type spatial;
render_mode unshaded, cull_front, depth_test_disabled, depth_draw_never, shadows_disabled;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform float radius = 1.4;

void fragment() {
	float depth = texture(depth_tex, SCREEN_UV).r;
	vec4 view = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	view.xyz /= view.w;
	vec3 world = (INV_VIEW_MATRIX * vec4(view.xyz, 1.0)).xyz;
	vec3 c = NODE_POSITION_WORLD;
	float inside = 1.0 - smoothstep(radius * 0.75, radius, distance(world, c));
	float pulse = smoothstep(0.3, 0.7, 0.5 + 0.5 * sin(TIME * 5.0 + c.x * 3.1 + c.z * 1.7));
	vec3 s = clamp(texture(screen_tex, SCREEN_UV).rgb, 0.0, 1.0);
	// blend in rather than overwrite, so two bullets close together don't cut each other off
	ALBEDO = vec3(1.0) - s;
	ALPHA = inside * pulse;
}
