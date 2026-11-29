// Cinema screen / CRT: glitch blocks over a synthwave horizon.
shader_type spatial;
render_mode unshaded;

global uniform float fumes;

float h2(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec2 uv = UV;
	float tq = floor(TIME * 6.0);
	vec2 b = floor(uv * vec2(32.0, 14.0));
	float r = h2(b + tq * 1.37);
	float big = h2(floor(uv * vec2(5.0, 3.0)) + floor(TIME * 1.5) * 3.1);
	vec3 pink = vec3(1.0, 0.1, 0.75);
	vec3 green = vec3(0.3, 1.0, 0.35);
	vec3 deep = vec3(0.15, 0.02, 0.3);
	vec3 c = mix(deep, pink, step(0.6, r));
	c = mix(c, green, step(0.88, r));
	c = mix(c, mix(pink, green, big), step(0.78, big) * 0.8);
	float horizon = 0.5;
	if (uv.y > horizon) {
		float d = uv.y - horizon + 0.001;
		vec2 g = vec2((uv.x - 0.5) / d, 1.0 / d + TIME * 2.0);
		float gl = step(0.9, fract(g.x * 0.5)) + step(0.85, fract(g.y * 0.25));
		c = mix(c, vec3(0.2, 1.0, 1.0), clamp(gl, 0.0, 1.0) * 0.7);
	} else {
		float sun = smoothstep(0.2, 0.18, length((uv - vec2(0.5, 0.42)) * vec2(1.6, 1.0)));
		float stripes = step(0.5, fract(uv.y * 30.0 - TIME));
		c = mix(c, mix(vec3(1.0, 0.8, 0.1), vec3(1.0, 0.1, 0.5), (0.42 - uv.y) * 3.0), sun * (uv.y < 0.3 ? 1.0 : stripes));
	}
	c *= 0.8 + 0.2 * sin(uv.y * 400.0 + TIME * 10.0);
	ALBEDO = c * (1.6 + fumes * 1.5);
}
