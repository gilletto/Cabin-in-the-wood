// Twilight sky seen from the cabin windows: deep blue at the
// top, last orange on the western horizon, silhouettes of firs and hills,
// a few stars. It does not use TIME: Godot computes it only once.
// It serves only as a background (ambient light and reflections come from elsewhere).
shader_type sky;

uniform vec3 zenith : source_color = vec3(0.025, 0.04, 0.1);
uniform vec3 mid_sky : source_color = vec3(0.09, 0.11, 0.24);
uniform vec3 horizon_warm : source_color = vec3(0.85, 0.42, 0.2);
uniform vec3 horizon_cool : source_color = vec3(0.36, 0.31, 0.44);
uniform vec3 hills_color : source_color = vec3(0.05, 0.055, 0.09);
uniform vec3 trees_color : source_color = vec3(0.012, 0.016, 0.022);
uniform vec3 ground_color : source_color = vec3(0.02, 0.025, 0.03);
uniform vec3 warm_dir = vec3(-0.6, 0.0, -0.8); // where the sun has set
uniform float energy = 1.25;

float hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float noise1(float x) {
	float i = floor(x);
	float f = fract(x);
	float u = f * f * (3.0 - 2.0 * f);
	return mix(hash11(i), hash11(i + 1.0), u);
}

// Height (in radians of elevation) of the fir silhouettes at a given
// azimuth: one triangle per tree, trees of different heights and widths.
float tree_line(float az, float density, float base, float tall, float seed) {
	float x = az * density;
	float h = 0.0;
	for (int o = -1; o <= 1; o++) {
		float cell = floor(x) + float(o);
		float r = hash11(cell * 1.31 + seed);
		float cx = cell + 0.2 + 0.6 * hash11(cell * 2.17 + seed * 3.0);
		float top = base + tall * (0.45 + 0.55 * r);
		float half_w = 0.75 + 0.5 * hash11(cell * 4.3 + seed);
		float d = abs(x - cx) / half_w;
		// fir: narrow cone at the top that widens, with the tiers of branches
		// that make the jagged edge
		float u = clamp(d, 0.0, 1.0);
		float tier = fract(u * 4.0 + r * 3.0);
		float profile = top - pow(u, 0.8) * tall * 0.9 - tier * tall * 0.06;
		h = max(h, profile);
	}
	return h;
}

void sky() {
	vec3 d = normalize(EYEDIR);
	float el = asin(clamp(d.y, -1.0, 1.0));
	float az = atan(d.x, d.z);
	// toward the set sun the horizon stays warm
	float warm = pow(max(dot(normalize(vec3(d.x, 0.0, d.z)), normalize(warm_dir)), 0.0), 2.5);
	vec3 hz = mix(horizon_cool, horizon_warm, warm);
	float t = clamp(el / 0.6, 0.0, 1.0);
	vec3 col = mix(hz, mid_sky, smoothstep(0.0, 0.35, t));
	col = mix(col, zenith, smoothstep(0.3, 1.0, t));
	// warm halo just above the horizon
	col += horizon_warm * warm * 0.35 * exp(-max(el, 0.0) * 18.0);
	// stars: only where the sky is already dark
	if (el > 0.15) {
		vec2 g = vec2(az * 120.0, el * 120.0);
		vec2 cell = floor(g);
		float s = hash12(cell);
		vec2 f = fract(g) - vec2(hash12(cell + 7.0), hash12(cell + 13.0));
		float star = step(0.985, s) * smoothstep(0.08, 0.0, length(f)) * smoothstep(0.15, 0.6, el);
		col += vec3(0.8, 0.85, 1.0) * star * (0.4 + 1.2 * hash12(cell + 3.0));
	}
	// distant hills, bluish from the haze
	float hills = 0.035 + 0.05 * noise1(az * 2.2 + 3.0) + 0.02 * noise1(az * 7.0);
	if (el < hills) {
		col = mix(hills_color, hz * 0.25, 0.35 * (1.0 - smoothstep(0.0, hills, el)));
	}
	// near firs, almost black
	float trees = tree_line(az, 22.0, 0.012, 0.085, 1.0);
	trees = max(trees, tree_line(az + 0.37, 38.0, 0.0, 0.05, 7.0));
	if (el < trees) {
		col = trees_color + hz * 0.015;
	}
	// meadow below the horizon
	if (el < -0.01) {
		col = mix(trees_color, ground_color, smoothstep(-0.01, -0.25, el));
	}
	COLOR = col * energy;
}
