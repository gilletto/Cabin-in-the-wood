// Muratura del camino: pietre irregolari con malta, mattoni refrattari, lastre.
// Tutto procedurale: il disegno viene dalla posizione nel sistema locale del
// camino (le mesh sono costruite in quelle coordinate), proiettato sul piano
// dominante della faccia. Rilievo calcolato con differenze finite dell'altezza
// (pietra bombata, malta incassata), fuliggine che sale nel focolare e
// una macchia scura sopra la bocca.
// Opzionale: texture fotografica (CC0) sulle pietre (detail_mix > 0), spostata
// per ogni pietra così non si ripetono; malta, fuliggine e cenere restano sopra.
// Resa "stilizzata" con stylize > 0. Con i valori di default il risultato è
// identico alla versione solo procedurale.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform int style = 0;              // 0 pietra a spacco, 1 mattoni refrattari, 2 lastre
uniform float stone_size = 0.16;    // lato medio della pietra (m)
uniform float mortar_width = 0.011; // metà larghezza del giunto (m)
uniform float stone_relief = 0.012; // quanto sporge la pietra dalla malta (m)
uniform vec3 stone_a : source_color = vec3(0.50, 0.47, 0.43);
uniform vec3 stone_b : source_color = vec3(0.37, 0.35, 0.33);
uniform vec3 stone_c : source_color = vec3(0.55, 0.46, 0.36);
uniform vec3 mortar_color : source_color = vec3(0.56, 0.52, 0.46);
uniform float seed = 0.0;
uniform float bump_strength = 1.0;

// fuliggine: dentro il focolare (inner = 1) e macchia sopra la bocca (outer)
uniform float soot_inner = 0.0;
uniform float soot_outer = 0.0;
uniform float ash_floor = 0.0;      // fondo del focolare: cenere chiara + fuliggine
uniform vec3 soot_color : source_color = vec3(0.022, 0.020, 0.019);
uniform vec3 ash_color : source_color = vec3(0.33, 0.31, 0.29);
uniform float floor_y = 0.18;
uniform float open_top = 0.93;
uniform float open_half = 0.45;
uniform float back_z = 0.06;
uniform float flue_dark_y = 9.0;    // sopra questa quota la canna va al nero

// --- texture di dettaglio (preset di look); solo sulle pietre, la malta resta procedurale ---
uniform sampler2D detail_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_normal : hint_normal, filter_linear_mipmap, repeat_enable; // anisotropo solo sul colore
uniform sampler2D detail_arm : filter_linear_mipmap, repeat_enable; // R = AO, G = rugosità, B = metallo
uniform float detail_mix = 0.0;              // 0 = solo procedurale, 1 = comanda la texture
uniform float detail_tile = 0.5;             // metri per ripetizione della texture
uniform float detail_normal_strength = 1.0;  // 0 = la normal map non si legge nemmeno
uniform float detail_use_arm = 1.0;          // 0 = niente lettura AO/rugosità (qualità Bassa)
uniform vec3 detail_tint : source_color = vec3(1.0);
// 0..1: colori più piatti e morbidi, meno rilievo e rumore, giunti più regolari
uniform float stylize = 0.0;

varying vec3 v_pos;
varying vec3 v_nrm;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.xx + p3.yz) * p3.zy);
}

float vnoise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), u.x),
			mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm2(vec2 p) {
	float s = 0.0;
	float a = 0.5;
	for (int k = 0; k < 4; k++) {
		s += a * vnoise2(p);
		p = p * 2.03 + vec2(7.1, 3.7);
		a *= 0.5;
	}
	return s;
}

// Voronoi con distanza dal bordo della cella (metodo a due passate di Quilez).
// Ritorna (distanza dal bordo, id cella x, id cella y) in unità di cella.
vec3 voronoi_border(vec2 x, float jitter) {
	vec2 n = floor(x);
	vec2 f = fract(x);
	vec2 mg = vec2(0.0);
	vec2 mr = vec2(0.0);
	float md = 8.0;
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 g = vec2(float(i), float(j));
			vec2 o = 0.5 + (hash22(n + g + seed) - 0.5) * jitter;
			vec2 r = g + o - f;
			float d = dot(r, r);
			if (d < md) {
				md = d;
				mr = r;
				mg = g;
			}
		}
	}
	md = 8.0;
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 g = mg + vec2(float(i), float(j));
			vec2 o = 0.5 + (hash22(n + g + seed) - 0.5) * jitter;
			vec2 r = g + o - f;
			vec2 dr = r - mr;
			if (dot(dr, dr) > 0.00001) {
				md = min(md, dot(0.5 * (mr + r), normalize(dr)));
			}
		}
	}
	return vec3(md, n + mg);
}

// Il motivo della muratura nel piano (u, v) in metri.
// Ritorna (altezza in metri, giunto 0..1, id pietra hash 0..1, variazione)
vec4 masonry(vec2 uv) {
	if (style == 1) {
		// mattoni refrattari a giunti sfalsati
		float bw = 0.225;
		float bh = 0.072;
		float row = floor(uv.y / bh);
		float uu = uv.x / bw + 0.5 * mod(row, 2.0);
		float col = floor(uu);
		vec2 f = vec2(fract(uu) * bw, fract(uv.y / bh) * bh);
		float ex = min(f.x, bw - f.x);
		float ey = min(f.y, bh - f.y);
		float e = min(ex, ey);
		float id = hash12(vec2(col, row) + seed * 3.1);
		float mortar = 1.0 - smoothstep(mortar_width * 0.55, mortar_width * 0.55 + 0.003, e);
		float h = stone_relief * smoothstep(0.0, 0.012, e - mortar_width * 0.55);
		h += 0.0015 * (vnoise2(uv * 90.0) - 0.5);
		return vec4(h, mortar, id, fbm2(uv * 14.0 + id * 9.0));
	}
	float size = stone_size;
	float jit = 0.85;
	vec2 aniso = vec2(0.72, 1.0); // pietre più larghe che alte
	if (style == 2) {
		jit = 0.6;
		aniso = vec2(0.8, 0.8);
	}
	// bordi irregolari: deformazione del dominio
	vec2 w = vec2(fbm2(uv * 9.0 + seed), fbm2(uv * 9.0 + 17.3 + seed)) - 0.5;
	vec2 p = (uv + w * size * 0.28) * aniso / size;
	vec3 vb = voronoi_border(p, jit);
	float e = vb.x * size; // distanza dal bordo in metri (circa)
	float id = hash12(vb.yz + seed * 1.7);
	float mw = mortar_width * (0.8 + 0.5 * vnoise2(uv * 25.0) * (1.0 - stylize) + 0.25 * stylize);
	float mortar = 1.0 - smoothstep(mw, mw + 0.004, e);
	// pietra bombata: sale in fretta dal giunto e poi resta quasi piatta
	float dome = smoothstep(mw * 0.5, mw + size * 0.13, e);
	float face = fbm2(uv * 22.0 + id * 31.0); // faccia a spacco, irregolare
	float h = stone_relief * (dome * (0.75 + 0.5 * face));
	h += 0.0012 * (vnoise2(uv * 140.0) - 0.5) * (1.0 - mortar); // grana
	h += 0.0006 * (vnoise2(uv * 220.0) - 0.5) * mortar;         // sabbia nella malta
	return vec4(h, mortar, id, face);
}

void vertex() {
	v_pos = VERTEX;
	v_nrm = NORMAL;
}

void fragment() {
	vec3 n = normalize(v_nrm);
	vec3 an = abs(n);
	vec2 uv;
	vec3 t1;
	vec3 t2;
	if (an.y >= an.x && an.y >= an.z) {
		uv = v_pos.xz;
		t1 = vec3(1.0, 0.0, 0.0);
		t2 = vec3(0.0, 0.0, 1.0);
	} else if (an.x >= an.z) {
		uv = vec2(v_pos.z, v_pos.y);
		t1 = vec3(0.0, 0.0, 1.0);
		t2 = vec3(0.0, 1.0, 0.0);
	} else {
		uv = v_pos.xy;
		t1 = vec3(1.0, 0.0, 0.0);
		t2 = vec3(0.0, 1.0, 0.0);
	}
	vec4 m = masonry(uv);
	// rilievo: differenze finite (stabili anche da vicino, niente blocchi 2x2)
	float eps = 0.0025;
	float hx = masonry(uv + vec2(eps, 0.0)).x;
	float hy = masonry(uv + vec2(0.0, eps)).x;
	vec2 g = vec2(hx - m.x, hy - m.x) / eps * bump_strength * (1.0 - 0.6 * stylize);
	vec3 nm = normalize(n - g.x * t1 - g.y * t2);
	float flat_k = 1.0 - stylize;
	float id = m.z;
	vec3 t_alb = vec3(1.0);
	vec3 t_arm = vec3(1.0);
	float dm = 0.0; // quanto comanda la texture qui (zero nei giunti)
	if (detail_mix > 0.001) {
		dm = detail_mix * (1.0 - m.y);
		// ogni pietra prende un pezzo diverso della foto
		vec2 tc = (uv + vec2(id * 7.31, fract(id * 13.7) * 5.17)) / detail_tile;
		// texture() semplice: la coordinata salta solo sul bordo tra due pietre,
		// che è malta (dm = 0), quindi il mip sbagliato lì non si vede
		t_alb = texture(detail_albedo, tc).rgb;
		if (detail_use_arm > 0.5) {
			t_arm = texture(detail_arm, tc).rgb;
		} else {
			t_arm = vec3(1.0, 0.82, 0.0);
		}
		if (detail_normal_strength > 0.001) {
			vec2 t_n = (texture(detail_normal, tc).rg * 2.0 - 1.0) * detail_normal_strength;
			// U lungo t1, V lungo t2; verde della normal map OpenGL = verso V decrescente
			nm = normalize(nm + (t1 * t_n.x - t2 * t_n.y) * dm);
		}
	}
	NORMAL = normalize((VIEW_MATRIX * (MODEL_MATRIX * vec4(nm, 0.0))).xyz);

	vec3 col = mix(stone_a, stone_b, smoothstep(0.2, 0.8, id));
	col = mix(col, stone_c, step(0.82, fract(id * 7.31)) * 0.8);
	vec3 base = col;
	col *= 0.82 + 0.36 * m.w * flat_k + 0.18 * stylize;
	if (detail_mix < 0.999) { // con la foto piena questo rumore non si vede: si salta
		col *= 0.9 + 0.2 * vnoise2(uv * 60.0 + id * 5.0) * flat_k + 0.1 * stylize;
	}
	if (detail_mix > 0.001) {
		// colore della foto con la variazione da pietra a pietra del procedurale:
		// tutta la luminosità, solo un po' della tinta (la foto ha già il suo colore)
		const vec3 LUM = vec3(0.2126, 0.7152, 0.0722);
		float base_l = max(dot(base, LUM), 0.005);
		vec3 hue = mix(vec3(1.0), base / base_l, 0.3);
		vec3 vary = hue * (base_l / max(dot((stone_a + stone_b) * 0.5, LUM), 0.005));
		col = mix(col, t_alb * detail_tint * vary, detail_mix);
	}
	vec3 mcol = mortar_color * (0.85 + 0.3 * vnoise2(uv * 40.0) * flat_k + 0.15 * stylize);
	col = mix(col, mcol, m.y);
	float ao = mix(1.0, 0.55, m.y) * (0.75 + 0.25 * smoothstep(0.0, stone_relief, m.x));
	if (detail_mix > 0.001) {
		ao *= mix(1.0, t_arm.r, dm);
	}
	if (stylize > 0.001) {
		// colori pastello: un filo desaturati e più chiari (prima della fuliggine)
		float l = dot(col, vec3(0.299, 0.587, 0.114));
		col = mix(col, mix(vec3(l), col, 0.8) * 1.08, stylize);
	}

	float y = v_pos.y;
	float soot = 0.0;
	if (soot_inner > 0.0) {
		// sale con la quota, più densa in fondo e nel centro; a chiazze
		float hgt = smoothstep(floor_y + 0.02, open_top + 0.05, y);
		float center = 1.0 - smoothstep(0.1, open_half + 0.1, abs(v_pos.x));
		float back = 1.0 - smoothstep(back_z, back_z + 0.45, v_pos.z);
		float patchy = fbm2(uv * 7.0 + 3.0);
		// anni di fuoco: il refrattario è quasi nero, solo in basso e a chiazze si
		// intravede il mattone (con la fiamma vicina deve restare scuro, non rosso vivo)
		soot = clamp(0.8 + 0.6 * hgt * (0.6 + 0.4 * center) + 0.2 * back + 0.45 * (patchy - 0.5), 0.0, 1.0);
		soot = mix(soot, 1.0, smoothstep(open_top - 0.1, open_top + 0.3, y));
		soot *= soot_inner;
	}
	if (soot_outer > 0.0 && y > open_top - 0.02) {
		// macchia sopra la bocca: il fumo che "lecca" l'architrave
		float dx = v_pos.x / (open_half * 0.85);
		float dy = (y - open_top) / 0.42;
		float streak = vnoise2(vec2(v_pos.x * 30.0, y * 3.0));
		float s = exp(-dx * dx * 1.6) * (1.0 - smoothstep(0.0, 1.0, dy + 0.3 * (streak - 0.5)));
		soot = max(soot, s * soot_outer * (0.55 + 0.45 * fbm2(uv * 6.0)));
	}
	// la fuliggine copre più la pietra che la malta in rilievo... e il contrario nei giunti
	vec3 sc = soot_color * (0.8 + 0.4 * vnoise2(uv * 50.0));
	col = mix(col, sc, soot * (0.92 + 0.08 * m.y));
	if (ash_floor > 0.0) {
		float ashm = smoothstep(0.35, 0.75, fbm2(uv * 11.0 + 5.0));
		float centre = 1.0 - smoothstep(0.15, open_half, abs(v_pos.x));
		col = mix(col, ash_color * (0.8 + 0.4 * vnoise2(uv * 120.0)), ash_floor * clamp(ashm * 0.8 + centre * 0.35, 0.0, 0.85));
	}
	// la canna fumaria sparisce nel buio
	col *= 1.0 - smoothstep(flue_dark_y - 0.35, flue_dark_y, y);

	ALBEDO = col;
	float rough = 0.82 + 0.12 * soot + 0.1 * m.y - 0.08 * (1.0 - m.w);
	if (detail_mix > 0.001) {
		// rugosità della foto sulla pietra pulita; fuliggine e giunti restano opachi
		rough = mix(rough, t_arm.g + 0.12 * soot, dm);
	}
	ROUGHNESS = clamp(rough, 0.0, 1.0);
	SPECULAR = mix(0.35, 0.15, soot);
	AO = ao;
	AO_LIGHT_AFFECT = 0.35;
}
