// The thing behind the ribs: a slow coal-coloured swirl sober, every colour there is when you're high.
shader_type spatial;

global uniform float fumes;
global uniform float trip;

instance uniform float flash = 0.0;

varying vec3 local;

void vertex() {
	local = VERTEX;
}

void fragment() {
	float h = clamp((fumes + trip) * 1.3, 0.0, 1.0);
	vec3 n = normalize(local);
	float r = acos(clamp(abs(n.x), 0.0, 1.0));   // the swirl faces out of both sides
	float a = atan(n.y, n.z);
	float s = a * 2.0 + r * 8.0 - TIME * 4.0;
	float band = 0.5 + 0.5 * sin(s);
	vec3 coal = mix(vec3(0.25, 0.02, 0.0), vec3(1.0, 0.42, 0.08), band * band);
	vec3 all = 0.5 + 0.5 * cos(vec3(0.0, 2.1, 4.2) + s);
	ALBEDO = vec3(0.05, 0.01, 0.01);
	ROUGHNESS = 0.3;
	EMISSION = mix(coal * 1.3, all * 2.4, h) + vec3(flash * 4.0);
}
