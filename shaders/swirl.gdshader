// Washer portholes and soap puddles: dark glass / dirty water sober, spinning color when high.
shader_type spatial;
render_mode world_vertex_coords;

global uniform float fumes;
global uniform float trip;
global uniform float hue_fumes;   // fumes and trip for anything times TIME, see g.gd
global uniform float hue_trip;

uniform vec3 real_color : source_color = vec3(0.05, 0.06, 0.07);
uniform float ragged = 0.0;   // 0 = clean disc, 1 = puddle edge
uniform float lift = 0.0;     // keeps puddles above the floor when it ripples
uniform float rough = 0.12;

varying flat float seed;

void vertex() {
	float h = clamp(fumes + trip * 0.8, 0.0, 1.5);
	vec3 w = VERTEX;
	vec3 o = MODEL_MATRIX[3].xyz;
	seed = fract(sin(dot(o, vec3(12.99, 78.23, 37.72))) * 4375.85);
	// same wave as neon_surface, so it stays glued to what it sits on
	vec3 off = vec3(sin(w.y * 1.1 + TIME * 1.9 + w.z * 0.6),
	                sin(w.x * 0.7 + w.z * 0.5 + TIME * 1.3),
	                cos(w.z * 0.9 + TIME * 1.6 + w.x * 0.4));
	VERTEX += off * 0.18 * h * h;
	VERTEX.y += lift * h;
}

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float r = length(p);
	float a = atan(p.y, p.x);
	float s = seed * 6.283;
	float edge = 1.0 - ragged * (0.2 + 0.12 * sin(a * 3.0 + s) + 0.08 * sin(a * 7.0 - s * 2.0));
	if (r > edge) {
		discard;
	}
	float h = clamp(fumes + trip * 0.7, 0.0, 1.2);
	float dir = seed > 0.5 ? 1.0 : -1.0;
	float spin = a * 2.0 * dir + r * 7.0 - TIME * (1.5 + 2.0 * clamp(hue_fumes + hue_trip * 0.7, 0.0, 1.2)) + s;
	vec3 c = 0.5 + 0.5 * cos(vec3(0.0, 2.1, 4.2) + spin + sin(r * 9.0 + s));
	ALBEDO = mix(real_color, c * 0.3, min(h, 1.0));
	ROUGHNESS = rough;
	SPECULAR = 0.6;
	EMISSION = c * c * h * 1.5;
}
