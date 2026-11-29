// The trip palette. Mostly black; colour is for emphasis.
// Sodium-lamp amber and deep teal carry it, bone and blood-coral are accents.
// Keep in sync with G.PAL in scripts/g.gd.
const vec3 PAL_AMBER = vec3(1.0, 0.52, 0.16);
const vec3 PAL_TEAL = vec3(0.06, 0.7, 0.64);
const vec3 PAL_BONE = vec3(0.95, 0.87, 0.7);
const vec3 PAL_CORAL = vec3(1.0, 0.26, 0.3);
const vec3 PAL_NIGHT = vec3(0.05, 0.02, 0.03);   // what "black" leans toward

// Cyclic gradient through the palette, weighted toward the two main colours:
// amber (0 - .35), coral (.35 - .5), teal (.5 - .85), bone (.85 - 1), back to amber.
vec3 pal(float t) {
	t = fract(t);
	if (t < 0.35) return mix(PAL_AMBER, PAL_CORAL, smoothstep(0.25, 0.35, t));
	if (t < 0.5) return mix(PAL_CORAL, PAL_TEAL, smoothstep(0.4, 0.5, t));
	if (t < 0.85) return mix(PAL_TEAL, PAL_BONE, smoothstep(0.75, 0.85, t));
	return mix(PAL_BONE, PAL_AMBER, smoothstep(0.9, 1.0, t));
}

// Gradient-map a colour into the palette: shadows sink to night, mids go teal, highlights amber.
vec3 pal_grade(vec3 c, float drift) {
	float l = dot(c, vec3(0.299, 0.587, 0.114));
	vec3 mid = mix(PAL_TEAL, PAL_CORAL, 0.5 + 0.5 * sin(drift));
	vec3 g = mix(PAL_NIGHT, mid, smoothstep(0.02, 0.35, l));
	g = mix(g, PAL_AMBER, smoothstep(0.35, 0.75, l));
	g = mix(g, PAL_BONE, smoothstep(0.8, 1.2, l));
	return g * (0.6 + l * 0.8);
}
