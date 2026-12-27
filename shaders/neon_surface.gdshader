// Grimy real-world surface that turns into breathing neon wireframe the higher you get.
shader_type spatial;
render_mode world_vertex_coords;

global uniform float fumes;
global uniform float trip;
global uniform float hue_fumes;   // fumes and trip for anything times TIME, see g.gd
global uniform float hue_trip;
global uniform float vis_hue;       // center of hue range (turns, 0..1)
global uniform float vis_hue_range; // how wide the hue cycling is (radians); TAU = full spectrum

uniform vec3 base_color : source_color = vec3(0.2);
uniform vec3 line_color : source_color = vec3(1.0, 0.2, 0.9);
uniform float grid = 2.0;
uniform float base_line = 0.1;
uniform float wobble = 1.0;
uniform float grime = 0.5;
uniform float rough = 0.85;
uniform float metallic_v = 0.0;
uniform float blotch = 1.0;  // how much spilled paint is on it
uniform float check = 0.0;   // tile size in meters, 0 = no checkerboard
uniform vec3 check_color : source_color = vec3(0.2);

varying vec3 wpos;
varying vec3 wnrm;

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

vec3 hue_shift(vec3 c, float a) {
	const vec3 k = vec3(0.57735);
	float ca = cos(a);
	return c * ca + cross(k, c) * sin(a) + k * dot(k, c) * (1.0 - ca);
}

void vertex() {
	float h = clamp(fumes + trip * 0.8, 0.0, 1.5);
	vec3 w = VERTEX;
	wpos = w;
	wnrm = NORMAL;
	vec3 off = vec3(sin(w.y * 1.1 + TIME * 1.9 + w.z * 0.6),
	                sin(w.x * 0.7 + w.z * 0.5 + TIME * 1.3),
	                cos(w.z * 0.9 + TIME * 1.6 + w.x * 0.4));
	VERTEX += off * 0.18 * h * h * wobble;
}

void fragment() {
	vec3 n = abs(normalize(wnrm));
	vec2 uv;
	if (n.x > n.y && n.x > n.z) {
		uv = wpos.zy;
	} else if (n.y > n.z) {
		uv = wpos.xz;
	} else {
		uv = wpos.xy;
	}
	vec3 tile = base_color;
	if (check > 0.0) {
		vec2 ck = floor(uv / check);
		tile = mix(base_color, check_color, mod(ck.x + ck.y, 2.0));
	}
	uv /= grid;
	vec2 fw = fwidth(uv) + 1e-4;
	vec2 g = abs(fract(uv - 0.5) - 0.5) / fw;
	float line = 1.0 - min(min(g.x, g.y) / 1.5, 1.0);

	float h = clamp(fumes + trip * 0.7, 0.0, 1.5);
	float gn = vnoise(wpos * 1.7) * 0.6 + vnoise(wpos * 6.0) * 0.4;
	vec3 base = tile * mix(1.0, 0.45 + gn, grime);

	// paint blotches that bloom when you're high
	float blot = smoothstep(0.8, 0.82, vnoise(wpos * 1.4 + 3.1) * 0.8 + vnoise(wpos * 5.0) * 0.2) * blotch;
	vec3 blot_col = hue_shift(vec3(1.0, 0.1, 0.6), floor(vnoise(wpos * 0.3 + 7.0) * 6.0) * 1.05);
	base = mix(base, blot_col * 0.5, blot * 0.5);

	// hue cycling: full spectrum or restricted to a palette band
	float raw_cycle = clamp(hue_fumes + hue_trip * 0.7, 0.0, 1.5) * (TIME * 0.8 + dot(wpos, vec3(0.07, 0.11, 0.05)) * 3.0) + trip * 2.0;
	float hue_angle;
	if (vis_hue_range < 5.0) {
		// restricted: oscillate within a band centred on vis_hue
		hue_angle = vis_hue * TAU + sin(raw_cycle) * vis_hue_range;
	} else {
		// full spectrum (default)
		hue_angle = raw_cycle + vis_hue * TAU;
	}
	vec3 lc = hue_shift(line_color, hue_angle);

	float strength = base_line + 3.5 * h * h + 0.8 * h;
	float pulse = 0.75 + 0.25 * sin(TIME * 3.0 + dot(wpos, vec3(0.3, 0.5, 0.2)) * (1.0 + h * 3.0));

	ALBEDO = base;
	ROUGHNESS = rough;
	METALLIC = metallic_v;
	EMISSION = lc * line * strength * pulse + blot_col * blot * h * 0.6;
}
