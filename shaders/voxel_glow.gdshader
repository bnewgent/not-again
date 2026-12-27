// Blocks with their own neon colour (the roach's mushrooms). Sober they're the real colour.
// High they're pastel neon lit from inside: the glow evens the shading out, light comes through
// from behind, and the brightest bits (spots, veins, gills) glow the most.
shader_type spatial;

global uniform float fumes;
global uniform float trip;
global uniform float look_high;

instance uniform float flash = 0.0;

varying vec3 local;
varying vec4 neon;      // rgb its colour when high, a how much it glows

void vertex() {
	local = VERTEX;
	neon = INSTANCE_CUSTOM;
}

void fragment() {
	float h = max(clamp((fumes + trip) * 1.3, 0.0, 1.0), look_high);
	vec3 a = abs(local);
	float mid = a.x + a.y + a.z - max(a.x, max(a.y, a.z)) - min(a.x, min(a.y, a.z));
	float edge = smoothstep(0.40, 0.46, mid);
	ALBEDO = mix(COLOR.rgb, neon.rgb * 0.55, h);
	ROUGHNESS = mix(0.8, 0.5, h);
	BACKLIGHT = mix(COLOR.rgb * 0.25, neon.rgb * 0.7, h);
	EMISSION = neon.rgb * h * (neon.a * 0.7 + 0.03 + edge * neon.a * 0.5) + vec3(flash * 3.0);
}
