// Big mushrooms: pale, spotted and damp sober. High, the whole thing lights up from inside.
shader_type spatial;
render_mode cull_disabled;

global uniform float fumes;
global uniform float trip;

uniform vec3 real_color : source_color = vec3(0.4, 0.3, 0.2);
uniform vec3 real_spot : source_color = vec3(0.62, 0.57, 0.46);
uniform vec3 color : source_color = vec3(0.6, 0.1, 1.0);
uniform vec3 spot_color : source_color = vec3(0.9, 0.7, 1.0);
uniform float glow = 1.3;
uniform float spots = 1.0;
uniform float gills = 0.0;
uniform float wobble = 1.0;
instance uniform float flash = 0.0;

varying flat float phase;

vec2 h2(vec2 p) {
	return fract(sin(vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)))) * 43758.5453);
}

void vertex() {
	float h = clamp(fumes + trip * 0.8, 0.0, 1.5);
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 off = vec3(sin(w.y * 1.1 + TIME * 1.9 + w.z * 0.6),
	                sin(w.x * 0.7 + w.z * 0.5 + TIME * 1.3),
	                cos(w.z * 0.9 + TIME * 1.6 + w.x * 0.4));
	VERTEX += inverse(mat3(MODEL_MATRIX)) * (off * 0.18 * h * h * wobble);
	phase = color.r * 5.0 + color.g * 3.0;
}

void fragment() {
	float h = clamp((fumes + trip) * 1.3, 0.0, 1.0);
	vec2 p = UV * vec2(9.0, 5.0);
	vec2 j = h2(floor(p));
	float sp = spots * smoothstep(0.3, 0.24, length(fract(p) - 0.3 - j * 0.4)) * step(0.35, j.x);
	float g = gills * step(0.5, fract(UV.x * 42.0));
	float mott = 0.75 + 0.25 * sin(UV.x * 31.0 + sin(UV.y * 23.0) * 2.0);
	vec3 real = mix(real_color * mott, real_spot, sp) * (1.0 - 0.45 * g);
	vec3 neon = mix(color, spot_color, max(sp, g * 0.6));
	float pulse = 0.8 + 0.2 * sin(TIME * 2.2 + phase);
	ALBEDO = mix(real, neon * 0.35, h);
	ROUGHNESS = 0.55;
	EMISSION = neon * h * glow * pulse * (0.6 + 0.6 * max(sp, g)) + vec3(1.0, 0.9, 0.7) * flash * 2.5;
}
