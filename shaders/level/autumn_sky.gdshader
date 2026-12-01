// Cielo d'autunno per il bosco: azzurro che si scalda verso l'orizzonte dalla
// parte del sole, disco e alone del sole (preso dalla prima luce direzionale),
// velature di nuvole illuminate di taglio, colline lontane nella foschia.
// Con il sole sotto l'orizzonte diventa un crepuscolo (blu profondo, ultimo
// arancio e qualche stella), come il vecchio cielo della casetta.
// Nella passata per la luce ambiente (cubemap) salta i dettagli piccoli.
shader_type sky;

uniform vec3 zenith_day : source_color = vec3(0.16, 0.3, 0.62);
uniform vec3 horizon_day : source_color = vec3(0.62, 0.68, 0.78);
uniform vec3 sun_glow : source_color = vec3(1.0, 0.62, 0.3);
uniform vec3 zenith_night : source_color = vec3(0.025, 0.04, 0.1);
uniform vec3 horizon_night : source_color = vec3(0.36, 0.31, 0.44);
uniform vec3 haze_color : source_color = vec3(0.66, 0.6, 0.55);
uniform vec3 hills_color : source_color = vec3(0.24, 0.27, 0.3);
uniform vec3 cloud_lit : source_color = vec3(1.0, 0.8, 0.62);
uniform vec3 cloud_shade : source_color = vec3(0.42, 0.43, 0.5);
uniform float cloud_cover = 0.45;
uniform float sun_size = 0.9;      // gradi (apparenti, un po' più grande del vero)
uniform float energy = 1.0;
uniform float night = 0.0;         // 0 giorno .. 1 crepuscolo inoltrato
uniform vec3 fallback_sun = vec3(-0.85, 0.15, 0.5); // se non c'è una luce direzionale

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

float vnoise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), u.x),
			mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p, int oct) {
	float a = 0.5;
	float s = 0.0;
	for (int i = 0; i < 6; i++) {
		if (i >= oct) break;
		s += a * vnoise2(p);
		p = p * 2.07 + vec2(1.7, 9.2);
		a *= 0.5;
	}
	return s;
}

// sagome di abeti lontani (elevazione in radianti per azimut)
float tree_line(float az, float density, float base, float tall, float seed) {
	float x = az * density;
	float h = 0.0;
	for (int o = -1; o <= 1; o++) {
		float cell = floor(x) + float(o);
		float r = hash11(cell * 1.31 + seed);
		float cx = cell + 0.2 + 0.6 * hash11(cell * 2.17 + seed * 3.0);
		float top = base + tall * (0.45 + 0.55 * r);
		float half_w = 0.75 + 0.5 * hash11(cell * 4.3 + seed);
		float u = clamp(abs(x - cx) / half_w, 0.0, 1.0);
		float tier = fract(u * 4.0 + r * 3.0);
		h = max(h, top - pow(u, 0.8) * tall * 0.9 - tier * tall * 0.06);
	}
	return h;
}

void sky() {
	vec3 d = normalize(EYEDIR);
	vec3 sd = LIGHT0_ENABLED ? normalize(LIGHT0_DIRECTION) : normalize(fallback_sun);
	float el = asin(clamp(d.y, -1.0, 1.0));
	float az = atan(d.x, d.z);
	float sun_el = asin(clamp(sd.y, -1.0, 1.0));
	vec2 hd = normalize(d.xz + vec2(1e-5));
	vec2 hs = normalize(sd.xz + vec2(1e-5));
	float toward = dot(hd, hs) * 0.5 + 0.5; // 1 dalla parte del sole
	float mu = dot(d, sd);
	// quanto è "basso" il sole: scalda l'orizzonte
	float low = 1.0 - smoothstep(0.0, 0.5, sun_el);
	float t = clamp(el / 0.9, 0.0, 1.0);
	vec3 zen = mix(zenith_day, zenith_night, night);
	vec3 hor = mix(horizon_day, horizon_night, night);
	vec3 warm = sun_glow * (0.35 + 0.65 * pow(toward, 3.0)) * low;
	vec3 hz = mix(hor, hor * 0.5 + warm, 0.75 * low);
	vec3 col = mix(hz, zen, pow(t, 0.55));
	// fascia calda appena sopra l'orizzonte e alone del sole (Mie)
	col += sun_glow * pow(toward, 4.0) * low * 0.5 * exp(-max(el, 0.0) * 7.0) * (1.0 - night * 0.4);
	float mie = pow(max(mu, 0.0), 12.0) * 0.6 + pow(max(mu, 0.0), 200.0) * 2.5;
	col += sun_glow * mie * (1.0 - night) * (0.6 + 0.4 * low);
	// disco del sole (solo sopra l'orizzonte)
	if (!AT_CUBEMAP_PASS) {
		float disk = smoothstep(cos(radians(sun_size)), cos(radians(sun_size * 0.8)), mu);
		col += vec3(1.0, 0.85, 0.65) * disk * 18.0 * smoothstep(-0.01, 0.02, sun_el) * step(0.0, el);
	}
	// nuvole: velature su un piano alto, illuminate di taglio dal sole basso
	if (el > 0.0) {
		vec2 cp = d.xz / max(d.y, 0.06) * 1.3;
		int oct = AT_CUBEMAP_PASS ? 3 : 5;
		float c = fbm(cp * vec2(0.55, 1.1) + vec2(3.0, 0.0), oct);
		float cov = smoothstep(1.0 - cloud_cover, 1.05 - cloud_cover * 0.4, c);
		cov *= smoothstep(0.0, 0.12, el);
		float edge_lit = pow(max(mu, 0.0), 3.0) * 0.8 + toward * 0.35;
		vec3 cc = mix(cloud_shade, cloud_lit * (0.6 + 1.2 * edge_lit), 0.35 + 0.5 * low);
		cc = mix(cc, cc * vec3(0.4, 0.35, 0.5), night);
		col = mix(col, cc, cov * 0.85);
	}
	// stelle a crepuscolo inoltrato
	if (night > 0.3 && el > 0.15 && !AT_CUBEMAP_PASS) {
		vec2 g = vec2(az * 120.0, el * 120.0);
		vec2 cell = floor(g);
		float s = hash12(cell);
		vec2 f = fract(g) - vec2(hash12(cell + 7.0), hash12(cell + 13.0));
		float star = step(0.985, s) * smoothstep(0.08, 0.0, length(f)) * smoothstep(0.15, 0.6, el);
		col += vec3(0.8, 0.85, 1.0) * star * (0.4 + 1.2 * hash12(cell + 3.0)) * (night - 0.3) / 0.7;
	}
	// colline e boschi lontani nella foschia (oltre il terreno del gioco)
	float hills = 0.02 + 0.035 * noise1(az * 2.2 + 3.0) + 0.015 * noise1(az * 7.0);
	vec3 haze = mix(haze_color * (0.75 + 0.5 * warm), hz, 0.35);
	if (el < hills) {
		col = mix(hills_color * mix(1.0, 0.25, night) + warm * 0.08, haze, 0.55 * (1.0 - smoothstep(0.0, hills, el)));
	}
	float trees = tree_line(az, 22.0, 0.006, 0.05, 1.0);
	trees = max(trees, tree_line(az + 0.37, 38.0, 0.0, 0.03, 7.0));
	if (el < trees) {
		col = mix(hills_color * 0.45 * mix(1.0, 0.2, night), haze, 0.3);
	}
	if (el < -0.005) {
		col = mix(col, hills_color * 0.3 * mix(1.0, 0.15, night), smoothstep(-0.005, -0.2, el));
	}
	COLOR = col * energy;
}
