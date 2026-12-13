// Pale plaster drawn over in ink, like a lithograph. Each of the six ways a surface can face gets
// its own hatching angle, so you can tell which way is down on a surface before you step onto it.
// High, the ink turns to neon, one colour per facing.
shader_type spatial;
render_mode world_vertex_coords;

global uniform float fumes;
global uniform float trip;

uniform vec3 paper : source_color = vec3(0.8, 0.77, 0.7);
uniform vec3 ink : source_color = vec3(0.06, 0.055, 0.05);
uniform float block = 2.0;    // stone courses this many meters long, 0 for none
uniform float hatch = 0.55;   // how dark the hatching gets
uniform float check = 0.0;    // checkerboard tile size in meters, 0 for none
uniform float wobble = 1.0;
uniform float wrap_y = 0.0;   // repeat everything every this many meters up (the Penrose stair), 0 for never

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

// 1 on a thin line wherever x crosses a whole number, fading out once the lines get too fine to draw
float lines(float x) {
	float w = fwidth(x) + 1e-4;
	float l = 1.0 - min(abs(fract(x - 0.5) - 0.5) / w / 1.2, 1.0);
	return mix(l, 0.3, smoothstep(0.25, 0.6, w));
}

vec3 face_color(int f) {
	if (f == 0) return vec3(1.0, 0.2, 0.8);    // facing +x
	if (f == 1) return vec3(1.0, 0.85, 0.1);   // -x
	if (f == 2) return vec3(0.1, 0.9, 1.0);    // up: a floor
	if (f == 3) return vec3(1.0, 0.4, 0.1);    // down: a ceiling
	if (f == 4) return vec3(0.3, 1.0, 0.3);    // +z
	return vec3(0.55, 0.3, 1.0);               // -z
}

void vertex() {
	float h = clamp(fumes + trip * 0.8, 0.0, 1.5);
	vec3 w = VERTEX;
	if (wrap_y > 0.0) {
		w.y = mod(w.y, wrap_y);
	}
	wpos = VERTEX;
	wnrm = NORMAL;
	vec3 off = vec3(sin(w.y * 1.1 + TIME * 1.9 + w.z * 0.6),
	                sin(w.x * 0.7 + w.z * 0.5 + TIME * 1.3),
	                cos(w.z * 0.9 + TIME * 1.6 + w.x * 0.4));
	VERTEX += off * 0.18 * h * h * wobble;
}

void fragment() {
	vec3 p = wpos;
	if (wrap_y > 0.0) {
		p.y = mod(p.y, wrap_y);
	}
	vec3 n = normalize(wnrm);
	vec3 an = abs(n);
	vec2 uv;
	int f;
	if (an.x > an.y && an.x > an.z) {
		uv = p.zy;
		f = n.x > 0.0 ? 0 : 1;
	} else if (an.y > an.z) {
		uv = p.xz;
		f = n.y > 0.0 ? 2 : 3;
	} else {
		uv = p.xy;
		f = n.z > 0.0 ? 4 : 5;
	}
	vec3 tile = paper;
	if (check > 0.0) {
		vec2 ck = floor(uv / check);
		tile = mix(paper, ink * 2.5, mod(ck.x + ck.y, 2.0));
	}
	// hatching, 30 degrees apart per facing, heavier in patches like a hand-shaded print
	float ang = float(f) * 0.5236 + 0.35;
	float tone = smoothstep(0.25, 0.75, vnoise(p * 0.45 + float(f) * 3.7));
	float hl = lines(dot(uv, vec2(cos(ang), sin(ang))) * 6.0) * hatch * (0.35 + 0.65 * tone);
	// stone courses, every other row shifted half a block
	float edge = 0.0;
	if (block > 0.0) {
		vec2 b = uv / vec2(block, block * 0.5);
		b.x += 0.5 * mod(floor(b.y), 2.0);
		edge = max(lines(b.x), lines(b.y));
	}
	float amount = max(edge * 0.9, hl);

	float h = clamp(fumes + trip * 0.7, 0.0, 1.5);
	float hk = min(h, 1.0);
	vec3 base = tile * (0.92 + 0.16 * vnoise(p * 3.0));
	vec3 col = mix(base, ink, amount * (1.0 - hk * 0.8));
	float pulse = 0.75 + 0.25 * sin(TIME * 3.0 + dot(p, vec3(0.3, 0.5, 0.2)) * (1.0 + h * 3.0));
	ALBEDO = col * (1.0 - 0.65 * hk);
	ROUGHNESS = 0.92;
	EMISSION = face_color(f) * amount * (3.5 * h * h + 0.8 * h) * pulse;
}
