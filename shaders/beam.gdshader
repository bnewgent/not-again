// A light beam through haze: additive, brightest near the fixture, soft at the edges.
shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled;

global uniform float fumes;
uniform vec3 color : source_color = vec3(1.0);
uniform float strength = 0.3;

void fragment() {
	float rim = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float fade = 1.0 - smoothstep(0.0, 1.0, UV.y);
	ALBEDO = color * strength * fade * rim * rim * mix(1.0, 2.2, fumes);
}
