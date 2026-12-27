// The wall behind it. Sober: stained striped wallpaper. High: the op-art from the pictures.
shader_type spatial;
render_mode unshaded;
uniform int kind = 0;      // 0 scalloped rings, 1 bent stripes, 2 torn web
uniform float high = 0.0;
varying vec3 w;
void vertex() { w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
vec2 h2(vec2 p) { return fract(sin(vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)))) * 43758.5); }
float n2(vec2 p) {
	vec2 i = floor(p); vec2 f = smoothstep(0.0, 1.0, fract(p));
	return mix(mix(h2(i).x, h2(i + vec2(1, 0)).x, f.x), mix(h2(i + vec2(0, 1)).x, h2(i + vec2(1, 1)).x, f.x), f.y);
}
void fragment() {
	vec2 p = w.xy - vec2(0.0, 5.0);
	float stain = n2(w.xy * 0.7) * 0.6 + n2(w.xy * 3.0) * 0.4;
	float paper = step(0.5, fract(w.x * 1.1));
	vec3 sober = mix(vec3(0.05, 0.045, 0.035), vec3(0.10, 0.09, 0.07), paper) * (0.35 + stain) * smoothstep(9.0, 2.0, length(p));
	float ink;
	if (kind == 0) {
		float a = atan(p.y, p.x); float r = length(p * vec2(0.9, 1.0));
		float s = r - 0.55 * abs(sin(a * 5.0 + 0.4)) * smoothstep(1.0, 4.0, r) * r * 0.45 - TIME * 0.25;
		ink = smoothstep(-0.15, 0.15, sin(s * 15.0));
	} else if (kind == 1) {
		float x = p.x + sin(p.y * 0.8 + p.x * 0.35 + TIME * 0.4) * 0.9 + sin(p.y * 0.37 - p.x * 0.6) * 0.8;
		ink = smoothstep(-0.15, 0.15, sin(x * 9.0));
	} else if (kind == 3) {   // the bent stripes, swelling into rings behind the head
		float x = p.x + sin(p.y * 0.8 + p.x * 0.35 + TIME * 0.4) * 0.9 + sin(p.y * 0.37 - p.x * 0.6) * 0.8;
		float a = atan(p.y, p.x); float r = length(p);
		float s = mix(r + 0.25 * sin(a * 5.0) * r * 0.3 - TIME * 0.2, x, smoothstep(3.0, 6.5, r));
		ink = smoothstep(-0.15, 0.15, sin(s * 9.0));
	} else {
		float a = atan(p.y, p.x); float r = length(p);
		vec2 q = vec2(a * 5.0, log(r + 0.3) * 6.0 - TIME * 0.1);
		vec2 i = floor(q); float d1 = 9.0; float d2 = 9.0;
		for (int x = -1; x <= 1; x++) for (int y = -1; y <= 1; y++) {
			vec2 g = vec2(float(x), float(y));
			float d = length(g + h2(i + g) * 0.8 - fract(q));
			if (d < d1) { d2 = d1; d1 = d; } else if (d < d2) { d2 = d; }
		}
		ink = smoothstep(0.06, 0.16, d2 - d1) * smoothstep(7.5, 3.0, r);
	}
	vec3 hi = mix(vec3(0.006), vec3(0.62, 0.58, 0.48), ink) * mix(1.0, 0.45, smoothstep(4.0, 9.0, length(p)));
	ALBEDO = mix(sober, hi, high);
}
