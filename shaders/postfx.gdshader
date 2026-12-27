// Full-screen trip: chromatic aberration, melt, swirl, double vision, hue drift.
shader_type canvas_item;

global uniform float fumes;
global uniform float trip;
global uniform float hue_fumes;   // fumes and trip for anything times TIME, see g.gd
global uniform float hue_trip;
global uniform float vis_hue;       // hue center (turns 0..1) for restricted palette modes
global uniform float vis_hue_range; // TAU = full spectrum; smaller = oscillate within a band

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float hurt = 0.0;
uniform float blackout = 0.0;

// visual dev room
uniform int vis_mode = 0;        // 0 = normal, 1-6 = named presets
uniform float ripple_t = -1.0;   // 1.0 -> 0.0 as it plays out, negative = off
uniform vec2 ripple_pos = vec2(0.5);

vec3 hue_shift(vec3 c, float a) {
	const vec3 k = vec3(0.57735);
	float ca = cos(a);
	return c * ca + cross(k, c) * sin(a) + k * dot(k, c) * (1.0 - ca);
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	float f = clamp(fumes, 0.0, 1.0);
	float tr = clamp(trip, 0.0, 1.0);
	float hi = clamp(f + tr * 0.8, 0.0, 1.2);

	float m_speed  = 1.0;
	float m_breathe = 1.0;
	float m_swirl  = 1.0;
	float m_melt   = 1.0;
	float m_mfreq  = 1.0;
	float m_ca     = 1.0;
	float m_dv     = 1.0;
	float m_kal    = 1.0;
	float m_hdrift = 1.0;
	float m_scan   = 1.0;
	float m_sat    = 1.0;

	if (vis_mode == 1) {
		// Cold Snap: locked to cyan/blue band, heavy reversed swirl, sharp aberration
		m_speed   = 0.65;
		m_breathe = 2.2;
		m_swirl   = -1.3;
		m_melt    = 0.6;
		m_ca      = 3.5;
		m_dv      = 0.5;
		m_kal     = 0.4;
		m_hdrift  = 0.15;
		m_scan    = 0.6;
	} else if (vis_mode == 2) {
		// Toxic: green, very fast movement, heavy scanlines, tight swirl
		m_speed   = 2.8;
		m_breathe = 0.6;
		m_swirl   = 0.3;
		m_melt    = 0.4;
		m_mfreq   = 3.5;
		m_ca      = 0.8;
		m_dv      = 0.3;
		m_kal     = 0.2;
		m_hdrift  = 2.5;
		m_scan    = 5.0;
	} else if (vis_mode == 3) {
		// Molten: amber/red band only, slow heavy breathing, big double vision
		m_speed   = 0.3;
		m_breathe = 3.5;
		m_swirl   = 0.6;
		m_melt    = 2.5;
		m_mfreq   = 0.5;
		m_ca      = 0.7;
		m_dv      = 3.0;
		m_kal     = 0.4;
		m_hdrift  = 2.0;
		m_scan    = 0.5;
		m_sat     = 1.5;
	} else if (vis_mode == 4) {
		// Void: near still, monochrome drift only, hard aberration fringing
		m_speed   = 0.12;
		m_breathe = 0.0;
		m_swirl   = 0.0;
		m_melt    = 0.0;
		m_ca      = 4.5;
		m_dv      = 0.0;
		m_kal     = 0.0;
		m_hdrift  = 0.0;
		m_scan    = 0.3;
		m_sat     = 0.1;
	} else if (vis_mode == 5) {
		// Kaleidoscope: maxed but kaleido blended, never flashing
		m_speed   = 2.0;
		m_breathe = 2.0;
		m_swirl   = 2.2;
		m_melt    = 2.0;
		m_mfreq   = 1.5;
		m_ca      = 1.8;
		m_dv      = 2.5;
		m_kal     = 0.5;
		m_hdrift  = 3.5;
		m_scan    = 1.2;
		m_sat     = 1.6;
	} else if (vis_mode == 6) {
		m_ca      = 2.8;
		m_melt    = 1.0;
		m_breathe = 1.0;
		m_swirl   = 0.0;
	}

	float T = TIME * m_speed;

	vec2 uv = SCREEN_UV;
	float aspect = SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x;

	vec2 c = uv - 0.5;
	c *= 1.0 - (sin(T * 1.1) * 0.5 + 0.5) * 0.035 * hi * m_breathe;
	vec2 ca2 = vec2(c.x * aspect, c.y);
	float r = length(ca2);
	float ang = (tr * 0.9 + f * 0.25) * m_swirl * sin(T * 0.35) * smoothstep(0.8, 0.0, r);
	float sa = sin(ang);
	float co = cos(ang);
	ca2 = vec2(co * ca2.x - sa * ca2.y, sa * ca2.x + co * ca2.y);
	c = vec2(ca2.x / aspect, ca2.y);
	c += vec2(sin(uv.y * 13.0 * m_mfreq + T * 2.3), cos(uv.x * 9.0 * m_mfreq + T * 1.7)) * 0.007 * hi * hi * m_melt;
	c.y += sin(uv.x * 30.0 * m_mfreq + T * 4.0) * 0.002 * f * m_melt;
	uv = c + 0.5;

	// gunshot ripple — a soft Gaussian ring expands outward from the shot
	if (ripple_t >= 0.0) {
		vec2 rdir = uv - ripple_pos;
		float d = length(rdir);
		float ring_r = (1.0 - ripple_t) * 0.85;
		float ring = exp(-pow((d - ring_r) / 0.07, 2.0)) * ripple_t;
		uv += normalize(rdir + vec2(0.0001)) * ring * 0.022;
	}

	float blur = blackout * 4.5 + f * 0.6;
	vec2 dir = uv - 0.5;
	float caamt = (0.002 + 0.028 * f * f + 0.012 * tr + hurt * 0.025) * m_ca;
	vec3 col;
	col.r = textureLod(screen_tex, uv + dir * caamt, blur).r;
	col.g = textureLod(screen_tex, uv, blur).g;
	col.b = textureLod(screen_tex, uv - dir * caamt, blur).b;

	// double vision
	vec2 eo = vec2(sin(T * 0.7), cos(T * 0.53)) * 0.025 * hi * m_dv;
	vec3 echo = textureLod(screen_tex, uv + eo, blur + 1.0).rgb;
	col = mix(col, max(col, hue_shift(echo, 2.0)), 0.45 * hi * min(m_dv, 1.0));
	// mirrored kaleido bleed — blended only, capped to prevent strobing
	if (tr > 0.01 && m_kal > 0.01) {
		vec3 k = textureLod(screen_tex, vec2(1.0 - uv.x, uv.y), blur).rgb;
		float kal_amt = clamp(smoothstep(0.3, 1.0, tr) * 0.35 * m_kal, 0.0, 0.5);
		col = mix(col, hue_shift(k, TIME), kal_amt);
	}

	// saturation + hue drift, restricted to palette band when vis_hue_range < full spectrum
	float l = dot(col, vec3(0.299, 0.587, 0.114));
	col = mix(vec3(l), col, 1.0 + 1.1 * hi * m_sat);
	float hue_hi = clamp(clamp(hue_fumes, 0.0, 1.0) + clamp(hue_trip, 0.0, 1.0) * 0.8, 0.0, 1.2);
	float raw_drift = hue_hi * (TIME * 0.5 * m_hdrift + r * 3.0) * 0.6;
	float drift_angle;
	if (vis_hue_range < 5.0) {
		drift_angle = vis_hue * TAU + sin(raw_drift) * vis_hue_range;
	} else {
		drift_angle = raw_drift;
	}
	col = hue_shift(col, drift_angle);

	// edge glow, also palette-restricted
	float raw_edge = TIME + r * 6.0;
	float edge_angle;
	if (vis_hue_range < 5.0) {
		edge_angle = vis_hue * TAU + sin(raw_edge * 0.4) * vis_hue_range;
	} else {
		edge_angle = raw_edge;
	}
	col += hue_shift(vec3(0.6, 0.0, 0.4), edge_angle) * smoothstep(0.35, 0.9, r) * 0.25 * hi;

	// cold snap: push the whole screen toward deep cyan
	if (vis_mode == 1) {
		float lum = dot(col, vec3(0.299, 0.587, 0.114));
		col = mix(col, vec3(lum * 0.55, lum * 0.9, lum * 1.2 + 0.04), 0.35 * hi);
	}

	// vignette
	float vig = smoothstep(0.95, 0.3, r * (1.0 + 0.3 * f));
	col *= mix(1.0, vig, 0.55);
	col = mix(col, vec3(0.9, 0.0, 0.08), hurt * 0.45 * smoothstep(0.15, 0.75, r));
	float g = hash(FRAGCOORD.xy + fract(TIME) * 100.0) - 0.5;
	col += g * (0.035 + 0.05 * hi);
	col *= 1.0 - 0.05 * hi * m_scan * (0.5 + 0.5 * sin(FRAGCOORD.y * 3.14159));
	col *= 1.0 - 0.08 * smoothstep(0.5, 1.0, hi);
	col *= 1.0 - blackout * 0.9;
	col = mix(col, col * vec3(0.4, 0.1, 0.2), blackout * 0.5);
	COLOR = vec4(col, 1.0);
}
