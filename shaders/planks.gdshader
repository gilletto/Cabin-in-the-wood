// Assi di legno procedurali (tavolo, pavimento, parete, gambe del tavolo).
// Convenzione: fibra lungo X locale, assi affiancate lungo Z locale,
// faccia in vista verso +Y locale. Ogni asse "viene" da un tronco diverso.
// Opzionale: texture fotografica (CC0) al posto del colore procedurale
// (detail_mix > 0) e resa "stilizzata" (stylize > 0). Con i valori di default
// il risultato è identico alla versione solo procedurale.
shader_type spatial;

uniform float plank_width = 0.125;
uniform float plank_offset = 0.0;
uniform float seam_width = 0.0016;
uniform vec3 light_color : source_color = vec3(0.6, 0.44, 0.29);
uniform vec3 dark_color : source_color = vec3(0.4, 0.27, 0.16);
uniform float ring_density = 110.0;
uniform float seed = 1.0;
uniform float roughness_base = 0.62;

// --- texture di dettaglio (preset di look) ---
uniform sampler2D detail_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_normal : hint_normal, filter_linear_mipmap, repeat_enable; // anisotropo solo sul colore
uniform sampler2D detail_arm : filter_linear_mipmap, repeat_enable; // R = AO, G = rugosità, B = metallo
uniform float detail_mix = 0.0;              // 0 = solo procedurale, 1 = comanda la texture
uniform float detail_tile = 0.5;             // metri per ripetizione della texture
uniform float detail_normal_strength = 1.0;  // 0 = la normal map non si legge nemmeno
uniform float detail_use_arm = 1.0;          // 0 = niente lettura AO/rugosità (qualità Bassa)
uniform vec3 detail_tint : source_color = vec3(1.0);
// Se la texture contiene già delle assi (es. wood_floor_worn: 13 assi per
// ripetizione, prima fuga a v = 0.034) ogni asse nostra usa UNA sola asse della
// texture, così le fughe della foto non cadono a metà delle nostre.
// 0 = texture continua (venatura senza fughe).
uniform float detail_boards = 0.0;
uniform float detail_board_phase = 0.0;      // v (0..1) della prima fuga della texture
// La venatura della foto corre lungo V (verticale nell'immagine, es. rough_wood)
// invece che lungo U (wood_table_worn, wood_floor_worn): si scambiano gli assi.
uniform bool detail_grain_v = false;
// 0..1: colori più piatti e morbidi, meno rumore, fughe più pulite
uniform float stylize = 0.0;

varying vec3 v_pos;
varying vec3 v_nrm;

float hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

float hash13(vec3 p3) {
	p3 = fract(p3 * 0.1031);
	p3 += dot(p3, p3.zyx + 31.32);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	vec3 u = f * f * (3.0 - 2.0 * f);
	float n000 = hash13(i);
	float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
	float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
	float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
	float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
	float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
	float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
	float n111 = hash13(i + vec3(1.0, 1.0, 1.0));
	return mix(mix(mix(n000, n100, u.x), mix(n010, n110, u.x), u.y),
			mix(mix(n001, n101, u.x), mix(n011, n111, u.x), u.y), u.z);
}

float fbm(vec3 p) {
	float s = 0.0;
	float a = 0.5;
	for (int k = 0; k < 3; k++) {
		s += a * vnoise(p);
		p = p * 2.07 + vec3(11.3, 5.7, 3.1);
		a *= 0.5;
	}
	return s;
}

void vertex() {
	v_pos = VERTEX;
	v_nrm = NORMAL;
}

void fragment() {
	vec3 p = v_pos;
	float u = p.z / plank_width + plank_offset;
	float idx = floor(u);
	float r1 = hash11(idx * 1.37 + seed * 7.13);
	float r2 = hash11(idx * 3.11 + seed * 1.91);
	float r3 = hash11(idx * 5.77 + seed * 3.33);
	float along = p.x + r3 * 10.0;
	// fughe tra le assi
	float fu = fract(u);
	float edge = min(fu, 1.0 - fu) * plank_width;
	float seam = 1.0 - smoothstep(seam_width * 0.4, seam_width, edge);
	// quanto comanda la foto qui: le teste delle assi (fibra verso chi guarda)
	// restano con gli anelli procedurali
	vec3 nl = normalize(v_nrm);
	vec3 an = abs(nl);
	float dm = 0.0;
	if (detail_mix > 0.001) {
		dm = detail_mix * (1.0 - smoothstep(0.55, 0.8, an.x));
	}
	vec3 col = vec3(0.0);
	float rough = 0.0;
	// motivo procedurale: si salta dove la foto lo copre tutto (facce e fianchi)
	if (dm < 0.999) {
		// centro degli anelli di questa asse (sotto la faccia in vista)
		float cz = (idx + 0.5 - plank_offset + (r1 - 0.5) * 1.2) * plank_width;
		float cy = -0.12 - r2 * 0.4;
		float rr = length(vec2(p.y - cy, p.z - cz));
		float warp = fbm(vec3(along * 2.5, p.y * 18.0, p.z * 18.0)) - 0.5;
		float ring = fract((rr + warp * 0.012) * ring_density * (0.75 + 0.5 * r3));
		float late = smoothstep(0.55, 0.9, ring) * (1.0 - smoothstep(0.95, 1.0, ring));
		// stilizzato: meno contrasto tra gli anelli e meno rumore
		float flat_k = 1.0 - stylize;
		col = mix(light_color, dark_color, late * 0.85 * (1.0 - 0.5 * stylize));
		float fib = vnoise(vec3(along * 30.0, p.y * 420.0, p.z * 420.0));
		col *= 1.0 - 0.14 * (1.0 - 0.7 * stylize) * (fib - 0.5);
		col *= mix(0.82 + 0.32 * r1, 0.9 + 0.16 * r1, stylize);
		col *= 0.88 + 0.24 * fbm(vec3(along * 3.0, p.y * 6.0, p.z * 6.0) + vec3(seed)) * flat_k + 0.12 * stylize;
		rough = roughness_base + 0.25 * (1.0 - 0.6 * stylize) * (vnoise(p * 30.0) - 0.5);
	}
	if (dm > 0.0) {
		bool top = an.y >= an.z;
		// coordinata trasversale in metri: dal centro dell'asse (faccia) o lo spessore (fianco)
		float across = top ? (fu - 0.5) * plank_width : p.y;
		vec2 tc;
		if (detail_boards > 0.5) {
			// un'asse della texture per ogni asse nostra, lontano dalle sue fughe:
			// la larghezza della nostra asse si riscala sull'84% di quella della foto
			float j = floor(r2 * detail_boards);
			float off = top ? (fu - 0.5) * (0.84 / detail_boards) : clamp(across / detail_tile, -0.42 / detail_boards, 0.42 / detail_boards);
			tc = vec2(along / detail_tile, detail_board_phase + (j + 0.5) / detail_boards + off);
		} else {
			tc = vec2(along, across + r2 * 5.3) / detail_tile;
		}
		if (detail_grain_v) {
			tc = tc.yx;
		}
		// texture() semplice: dove la coordinata salta (le fughe) il pixel
		// sbagliato resta sotto lo scurimento della fuga
		vec3 t_alb = texture(detail_albedo, tc).rgb;
		vec3 t_arm = vec3(1.0, roughness_base, 0.0);
		if (detail_use_arm > 0.5) {
			t_arm = texture(detail_arm, tc).rgb;
		}
		// ogni asse un po' diversa, come nel procedurale
		vec3 t_col = t_alb * detail_tint * (0.86 + 0.28 * r1) * mix(1.0, t_arm.r, 0.7);
		col = mix(col, t_col, dm);
		rough = mix(rough, t_arm.g, dm);
		if (detail_normal_strength > 0.001) {
			vec2 t_n = (texture(detail_normal, tc).rg * 2.0 - 1.0) * detail_normal_strength;
			// rilievo della texture: U = fibra (X locale), V = trasversale (Z o Y locale)
			mat3 mv = mat3(VIEW_MATRIX) * mat3(MODEL_MATRIX);
			vec3 ax_u = normalize(mv * vec3(1.0, 0.0, 0.0));
			vec3 ax_v = normalize(mv * (top ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0)));
			if (detail_grain_v) {
				// U della foto = trasversale, V = fibra
				NORMAL = normalize(NORMAL + (ax_v * t_n.x - ax_u * t_n.y) * dm);
			} else {
				NORMAL = normalize(NORMAL + (ax_u * t_n.x - ax_v * t_n.y) * dm);
			}
		}
	}
	col *= 1.0 - 0.7 * (1.0 - 0.3 * stylize) * seam;
	if (stylize > 0.001) {
		// colori pastello: un filo desaturati e più chiari
		float l = dot(col, vec3(0.299, 0.587, 0.114));
		col = mix(col, mix(vec3(l), col, 0.8) * 1.08, stylize);
	}
	ALBEDO = col;
	ROUGHNESS = clamp(rough + 0.2 * seam, 0.0, 1.0);
}
