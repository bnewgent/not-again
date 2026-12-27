// Block creatures: rotten meat and bone sober, lit along the block edges and glitching the higher you get.
shader_type spatial;

global uniform float fumes;
global uniform float trip;
global uniform float hue_fumes;   // fumes and trip for anything times TIME, see g.gd
global uniform float hue_trip;
global uniform float look_high;   // the dev room's high look: creatures as if high, the camera sober

instance uniform float flash = 0.0;

varying vec3 local;
varying vec3 wpos;

float h1(float n) {
	return fract(sin(n) * 43758.5453);
}

vec3 hue_shift(vec3 c, float a) {
	const vec3 k = vec3(0.57735);
	float ca = cos(a);
	return c * ca + cross(k, c) * sin(a) + k * dot(k, c) * (1.0 - ca);
}

void vertex() {
	local = VERTEX;
	float h = clamp(fumes + trip * 0.8, 0.0, 1.0);
	// whole rows of blocks slip sideways for a moment
	float q = floor(TIME * 12.0);
	float row = floor(MODEL_MATRIX[3].y * 5.0);
	VERTEX.x += step(0.93, h1(q * 1.7 + row * 7.3)) * (h1(q + row) - 0.5) * 3.0 * h;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float h = max(clamp((fumes + trip) * 1.3, 0.0, 1.0), look_high);
	vec3 a = abs(local);
	float mid = a.x + a.y + a.z - max(a.x, max(a.y, a.z)) - min(a.x, min(a.y, a.z));
	float edge = smoothstep(0.40, 0.46, mid);
	float l = dot(COLOR.rgb, vec3(0.4, 0.5, 0.1));
	vec3 neon = hue_shift(vec3(0.25, 1.0, 0.3), dot(wpos, vec3(0.5, 0.35, 0.4)) + clamp(hue_fumes + hue_trip * 0.7, 0.0, 1.5) * TIME * 0.8);
	neon = mix(neon, hue_shift(vec3(1.0, 0.1, 0.5), hue_trip * 2.0), step(COLOR.g * 1.6, COLOR.r));   // raw meat goes pink
	ALBEDO = mix(COLOR.rgb, COLOR.rgb * 0.5 + neon * 0.1, h);
	ROUGHNESS = 0.75;
	EMISSION = neon * h * (edge * 0.9 + 0.1 + l * 0.6) + vec3(flash * 3.0);
}
