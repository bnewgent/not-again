// Bat wing: thin dark leather a lamp shines through when sober. High, the skin goes violet and the veins light up.
shader_type spatial;
render_mode cull_disabled;

global uniform float fumes;
global uniform float trip;

instance uniform float flash = 0.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	float h = clamp((fumes + trip) * 1.4, 0.0, 1.0);
	// creases running out from the wrist, and a little grain
	float a = atan(UV.y + 0.2, UV.x + 0.05);
	float crease = smoothstep(0.75, 1.0, abs(sin(a * 16.0 + sin(length(UV) * 22.0) * 0.5)));
	float grain = hash(floor(UV * 90.0));
	vec3 real = vec3(0.105, 0.07, 0.058) * (0.75 + 0.4 * grain) * (1.0 - 0.35 * crease);
	vec3 neon = mix(vec3(0.3, 0.02, 0.75), vec3(1.0, 0.15, 0.75), crease);
	ALBEDO = mix(real, neon * 0.3, h);
	ROUGHNESS = 0.75;
	vec3 n = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	NORMAL = dot(n, VIEW) < 0.0 ? -n : n;
	BACKLIGHT = vec3(0.17, 0.055, 0.035);
	EMISSION = neon * h * (0.5 + 1.3 * crease) + vec3(flash * 4.0);
}
