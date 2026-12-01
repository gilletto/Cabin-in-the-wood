// Legna da ardere che brucia. Un solo materiale per ciocco, dal pezzo fresco
// nella sacca alla brace coperta di cenere: lo stato arriva per "toppe" di
// superficie da state_tex (scritto da firewood.gd dopo ogni passo della
// combustione) e qui diventa abbrustolito → carbone nero con la tipica
// crettatura a "pelle di coccodrillo" → crepe incandescenti che respirano →
// velo di cenere grigia. La venatura e la corteccia sono volumetriche, in
// spazio locale del ciocco originale, così tagli, spacchi ed erosione mostrano
// sempre il legno giusto.
//
// state_tex (NA × NS, RGBA8): u = settore angolare attorno al midollo,
// v = posizione lungo X. R = carbonizzazione, G = incandescenza
// (0 = 450 °C, 1 = 900 °C), B = cenere, A = umidità.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://shaders/fire/wood_common.gdshaderinc"

uniform sampler2D state_tex : hint_default_black, filter_linear, repeat_enable;
// facoltativa, stessa griglia: R = fiamma sulla toppa, G = temperatura/1000 °C
uniform sampler2D flame_tex : hint_default_black, filter_linear, repeat_enable;
uniform float log_x0 = -0.14;        // X locale dell'estremità iniziale del ciocco originale
uniform float log_length = 0.28;
uniform vec2 pith_yz = vec2(0.0, 0.0);
uniform float log_radius = 0.05;     // raggio esterno originale (corteccia compresa)
uniform float bark_thickness = 0.005;
uniform vec3 frame_offset = vec3(0.0); // posizione del ciocco originale = VERTEX + frame_offset
uniform float seed = 0.0;
uniform int bark_style = 0;          // 0 faggio, 1 quercia, 2 betulla, 3 abete
uniform vec3 early_color : source_color = vec3(0.80, 0.62, 0.46);
uniform vec3 late_color : source_color = vec3(0.64, 0.45, 0.31);
uniform vec3 sap_color : source_color = vec3(0.86, 0.72, 0.56);
uniform vec3 bark_color : source_color = vec3(0.56, 0.56, 0.53);
uniform vec3 bark_dark : source_color = vec3(0.30, 0.30, 0.28);
uniform float sapwood_width = 0.012;
uniform float ring_density = 260.0;  // anelli per metro
uniform float ring_wobble = 0.0025;
uniform float fiber_strength = 0.14;
uniform float wood_roughness = 0.72;
uniform float check_amount = 1.0;    // fessure radiali da stagionatura (0 = legno verde)
uniform float emission_strength = 1.0;
uniform float hover = 0.0;
uniform float held = 0.0;
// Corteccia fotografica (bark_textures.gd): avvolta attorno al midollo, solo
// sulla superficie esterna; con bark_tex_mix = 0 non si campiona niente.
uniform sampler2D bark_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D bark_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D bark_arm : filter_linear_mipmap, repeat_enable;
uniform float bark_tex_mix = 0.0;
uniform vec2 bark_tile = vec2(0.25, 0.25); // metri per ripetizione: attorno, lungo il ciocco
uniform vec3 bark_tint = vec3(1.0);
uniform float bark_desat = 0.0;
uniform float bark_normal_strength = 1.0;
uniform float bark_use_arm = 1.0;

varying vec3 v_pos;
varying vec3 v_nrm;

void vertex() {
	v_pos = VERTEX + frame_offset;
	v_nrm = NORMAL;
}

void fragment() {
	vec3 p = v_pos;
	vec3 n = normalize(v_nrm);
	// impronta del pixel in metri: serve ad ammorbidire i dettagli lontani
	float px = max(length(fwidth(p)), 1e-5);
	vec2 d = p.yz - pith_yz;
	float r = length(d);
	float ang = atan(d.y, d.x);
	vec3 sp = p + vec3(seed * 1.7, seed * 0.9, seed * 1.3);

	// ---- stato della toppa, con il bordo tra toppe spezzato dal rumore ----
	vec2 ts = vec2(textureSize(state_tex, 0));
	float s = (p.x - log_x0) / max(log_length, 1e-3);
	vec2 wv = vec2(wc_fbm2(sp * vec3(22.0, 55.0, 55.0)), wc_fbm2(sp * vec3(22.0, 55.0, 55.0) + 11.0)) - 0.5;
	vec2 uv = vec2(ang / TAU + 0.5 + wv.x * 1.1 / ts.x,
			clamp(s + wv.y * 1.1 / ts.y, 0.5 / ts.y, 1.0 - 0.5 / ts.y));
	// interpolazione "smoothstep" tra i centri delle toppe: niente rombi
	// della bilineare sulla griglia grossolana
	vec2 tc = uv * ts - 0.5;
	vec2 ti = floor(tc);
	vec2 tf = fract(tc);
	tf = tf * tf * (3.0 - 2.0 * tf);
	vec2 suv = (ti + tf + 0.5) / ts;
	vec4 st = texture(state_tex, suv);
	vec2 fl = texture(flame_tex, suv).rg;
	float charv = st.r;
	float inc = st.g;
	float ash = st.b;
	float wet = st.a;

	// ---- che faccia è: testa, spacco o corteccia ----
	float endf = smoothstep(0.55, 0.85, abs(n.x));
	vec2 rad_dir = d / max(r, 1e-5);
	float facing = dot(normalize(n.yz + vec2(1e-5)), rad_dir) * (1.0 - abs(n.x));
	float inner = log_radius - bark_thickness;
	// ciocchi irregolari: anche una superficie esterna un po' più dentro del
	// raggio nominale è corteccia, se guarda verso l'esterno
	float bark_geo = max(step(inner, r), smoothstep(0.6, 0.85, facing) * smoothstep(0.78, 0.9, r / log_radius));

	// ---- fessure radiali di stagionatura: dal bordo verso il midollo,
	// più aperte vicino alle teste; sulla corteccia diventano crepe lungo X ----
	float checks = 0.0;
	float checks_core = 0.0; // fondo della fessura: l'unica parte che brilla
	float xa = p.x - log_x0;
	float to_end = min(xa, log_length - xa);
	float end_open = max(exp(-max(to_end, 0.0) / 0.07), 0.2);
	for (int i = 0; i < 4; i++) {
		vec3 h = wc_hash33(vec3(seed * 13.1, float(i) * 7.7, 2.3));
		float r_in = log_radius * (0.2 + 0.45 * h.y);
		if (h.z < 0.25 || r < r_in) {
			continue;
		}
		float a = h.x * TAU - PI;
		float wob = (wc_vnoise(vec3(r * 140.0, float(i) * 5.0, seed)) - 0.5) * 0.25;
		float da = abs(mod(ang - a - wob + PI, TAU) - PI) * r;
		float depth01 = clamp((r - r_in) / max(log_radius - r_in, 1e-3), 0.0, 1.0);
		float w = 0.0014 * depth01 * end_open * check_amount * (0.6 + 0.6 * h.z);
		checks = max(checks, 1.0 - smoothstep(w * 0.4, w + px * 0.7, da));
		checks_core = max(checks_core, 1.0 - smoothstep(w * 0.12, w * 0.3 + px * 0.7, da));
	}

	// ---- quanto è carbonizzato qui (serve prima: sotto il carbone pieno
	// il legno e la corteccia non si vedono e non si calcolano) ----
	float cn = wc_fbm2(sp * vec3(20.0, 64.0, 64.0) + 5.0);
	float c = clamp(charv * 1.3 + (cn - 0.5) * 0.5 - 0.12 + checks * 0.25 * charv, 0.0, 1.0);
	float toast = smoothstep(0.0, 0.25, c);
	float black = smoothstep(0.22, 0.55, c);
	float crk = smoothstep(0.42, 0.95, c);
	// dettagli fini solo se il pixel è abbastanza piccolo da vederli
	float fine = 1.0 - smoothstep(0.0012, 0.003, px);

	vec3 col = vec3(0.03);
	float rough = 0.9;
	vec3 hgrad = vec3(0.0);
	vec3 photo_dn = vec3(0.0); // spostamento della normale dato dalla foto (spazio locale)
	float photo_ao = 1.0;
	float late_amt = 0.5;
	float bark = bark_geo;
	if (black < 0.995) {
		// ---- legno ----
		col = wc_wood_interior(p, pith_yz, log_radius, bark_thickness, sapwood_width,
				ring_density, ring_wobble, early_color, late_color, sap_color, fiber_strength, late_amt);
		rough = wood_roughness - 0.12 * late_amt;
		float bn = wc_fbm(vec3(sp.x * 14.0, sp.y * 95.0, sp.z * 95.0));
		bark = max(smoothstep(inner - 0.0006, inner + 0.0006, r + (bn - 0.5) * 0.003),
				smoothstep(0.6, 0.85, facing) * smoothstep(0.78, 0.9, r / log_radius));
		// spacco: fibre strappate, rilievo filamentoso lungo X
		float split_face = (1.0 - endf) * (1.0 - bark);
		if (split_face > 0.01) {
			vec3 fq = sp * vec3(18.0, 900.0, 900.0);
			float tf0 = wc_vnoise(fq);
			float tf2 = wc_vnoise(fq * vec3(0.5, 0.31, 0.31) + 3.0);
			col *= 1.0 + split_face * (0.12 * (tf0 - 0.5) + 0.1 * (tf2 - 0.5));
			if (fine > 0.01) {
				float gx = wc_vnoise(fq + vec3(0.0, 1.8, 0.0)) - tf0;
				float gz = wc_vnoise(fq + vec3(0.0, 0.0, 1.8)) - tf0;
				hgrad += split_face * vec3(0.0, gx, gz) * 0.12 * fine;
			}
			rough += 0.1 * split_face;
		}
		// testa: un po' più scura e opaca (i vasi aperti assorbono)
		col *= 1.0 - 0.12 * endf;
		rough += 0.08 * endf;
		// ---- corteccia per specie ----
		if (bark > 0.01) {
			float bh;
			vec3 bg;
			float brough;
			vec3 bcol = wc_bark(p, seed, bark_style, bark_color, bark_dark, bh, bg, brough);
			// sulla testa la corteccia si vede in sezione: più scura, granulosa
			bcol = mix(bcol, mix(bark_dark, bark_color, bn) * 0.8, endf);
			col = mix(col, bcol, bark);
			rough = mix(rough, brough, bark);
			// foto: solo dove la superficie guarda fuori dal midollo, mai sulle teste
			float w = bark_tex_mix > 0.001 ? bark * smoothstep(0.5, 0.85, facing + (bn - 0.5) * 0.25)
					* (1.0 - endf) * clamp(bark_tex_mix, 0.0, 1.0) : 0.0;
			hgrad += bg * bark * (1.0 - endf) * (1.0 - w);
			if (w > 0.001) {
				// numero intero di ripetizioni attorno: la cucitura dell'atan non si vede;
				// ogni ciocco parte da un punto diverso della foto
				float k = max(floor(TAU * log_radius / bark_tile.x + 0.5), 1.0) / TAU;
				vec2 ofs = fract(vec2(seed * 0.618, seed * 0.377));
				vec2 buv = vec2(ang * k, -p.x / bark_tile.y) + ofs;
				// derivate a mano, continue anche sulla cucitura
				vec2 dd_x = dFdx(d);
				vec2 dd_y = dFdy(d);
				float r2 = max(r * r, 1e-10);
				vec2 g_x = vec2((d.x * dd_x.y - d.y * dd_x.x) / r2 * k, -dFdx(p.x) / bark_tile.y);
				vec2 g_y = vec2((d.x * dd_y.y - d.y * dd_y.x) / r2 * k, -dFdy(p.x) / bark_tile.y);
				vec3 t_alb = textureGrad(bark_albedo, buv, g_x, g_y).rgb;
				t_alb.g = mix(t_alb.g, min(t_alb.g, t_alb.r * 0.92), clamp(bark_desat * 2.0, 0.0, 1.0));
				t_alb = mix(vec3(dot(t_alb, vec3(0.2126, 0.7152, 0.0722))), t_alb, 1.0 - bark_desat) * bark_tint;
				col = mix(col, t_alb, w);
				if (bark_use_arm > 0.5) {
					vec3 t_arm = textureGrad(bark_arm, buv, g_x, g_y).rgb;
					rough = mix(rough, t_arm.g, w);
					photo_ao = mix(1.0, t_arm.r, w);
				}
				if (bark_normal_strength > 0.001) {
					vec2 t_nxy = (textureGrad(bark_normal, buv, g_x, g_y).rg * 2.0 - 1.0) * bark_normal_strength;
					vec3 t_n = normalize(vec3(t_nxy, sqrt(max(1.0 - dot(t_nxy, t_nxy), 0.0))));
					// T = verso in cui cresce l'angolo, B = +X (alto della foto), N = normale
					vec3 tan_dir = vec3(0.0, -d.y, d.x) / max(r, 1e-5);
					vec3 T = tan_dir - n * dot(tan_dir, n);
					T /= max(length(T), 1e-4);
					vec3 B = cross(n, T);
					if (B.x < 0.0) {
						B = -B;
					}
					photo_dn = (normalize(T * t_n.x + B * t_n.y + n * t_n.z) - n) * w;
				}
			}
		}
		col *= 1.0 - 0.75 * checks;
		rough = mix(rough, 1.0, checks);
		// ---- abbrustolito: prima imbrunisce (zuccheri ed emicellulosa), poi bruno scuro ----
		col = mix(col, col * vec3(0.5, 0.32, 0.18), toast);
		col = mix(col, vec3(0.075, 0.045, 0.028) * (0.8 + 0.4 * cn), smoothstep(0.1, 0.35, c) * (1.0 - black));
	} else {
		// sotto il carbone pieno basta l'anello per la testa
		float ring = fract(r * ring_density);
		late_amt = smoothstep(0.6, 0.9, ring) * (1.0 - smoothstep(0.95, 1.0, ring));
	}
	// ---- carbone: nero-grafite, con un riflesso satinato e le fibre ancora leggibili ----
	float cf = black > 0.0 ? wc_vnoise(sp * vec3(30.0, 260.0, 260.0)) : 0.5;
	vec3 char_col = vec3(0.034, 0.032, 0.031) * (0.8 + 0.4 * cf);
	char_col *= 1.0 + 0.35 * (late_amt - 0.5) * endf;
	float crack = 0.0;    // copertura della crepa nel pixel (0..1)
	float prof = 0.0;     // posizione nella crepa: 0 sul bordo, 1 nel mezzo (in fondo)
	float hb = 1.0;       // altezza del blocco (0 sul bordo, 1 sul dorso)
	float rim = 0.0;      // spigolo del blocco
	float cell = 0.5;
	float edge = 1.0;     // distanza dalla crepa, in metri
	float bid = 0.5;
	if (crk > 0.001) {
		vec3 g;
		float el;
		float et;
		vec3 gl;
		vec3 gt;
		float hw;
		float side = step(0.45, abs(facing)) + bark;
		edge = wc_char_cracks(p, n, pith_yz, log_radius, side, endf, crk, seed, g, bid, el, et, gl, gt, hw);
		cell = bid;
		float aa = px * 0.8;
		crack = 1.0 - smoothstep(-aa, aa, edge);
		prof = clamp(-edge / hw, 0.0, 1.0);
		// lontano la crepa è più sottile del pixel: il pixel vede la media tra
		// fondo vivo e pareti, non solo la parete fredda
		prof = mix(0.6, prof, clamp(hw * 2.0 / max(px, 1e-6), 0.0, 1.0));
		float lod = 1.0 - smoothstep(0.0015, 0.004, px);
		// blocchi bombati: il dorso è il prodotto di due rampe (dalla crepa lungo
		// la fibra e da quella trasversale), così gli angoli si arrotondano e sulle
		// diagonali non ci sono pieghe; il rilievo cresce col carbone
		const float RB = 0.005;
		float tl = clamp(el / RB, 0.0, 1.0);
		float tt = clamp(et / RB, 0.0, 1.0);
		float sl = tl * tl * (3.0 - 2.0 * tl);
		float st2 = tt * tt * (3.0 - 2.0 * tt);
		hb = sl * st2;
		float dsl = 6.0 * tl * (1.0 - tl) / RB;
		float dst = 6.0 * tt * (1.0 - tt) / RB;
		hgrad += 0.001 * crk * (dsl * st2 * gl + sl * dst * gt) * lod;
		// ogni blocco un po' inclinato a modo suo (non tutti alla stessa quota)
		vec3 tilt = wc_hash33(vec3(bid * 91.0, seed, 7.0)) - 0.5;
		hgrad += 0.12 * crk * tilt * hb * lod;
		// spigolo: solo una fascia stretta lungo la crepa, e non su tutti i blocchi
		// né per tutta la lunghezza (altrimenti sembrano piastrelle con la fuga)
		rim = (1.0 - smoothstep(0.0, 0.0008, min(el, et))) * (1.0 - crack);
		rim *= smoothstep(0.35, 0.7, wc_vnoise(sp * vec3(40.0, 70.0, 70.0) + bid * 5.0));
		// dorso del blocco: grana fine e opaca, non un cuscino liscio
		if (fine > 0.01) {
			vec3 mq = sp * vec3(260.0, 420.0, 420.0);
			float m0 = wc_vnoise(mq);
			hgrad += 0.2 * crk * fine * vec3(wc_vnoise(mq + vec3(0.6, 0.0, 0.0)) - m0,
					wc_vnoise(mq + vec3(0.0, 0.6, 0.0)) - m0, wc_vnoise(mq + vec3(0.0, 0.0, 0.6)) - m0);
		}
		crack *= mix(1.0, 0.4, 1.0 - lod);
		char_col *= 0.85 + 0.3 * bid;
	}
	// pareti della crepa: quasi nere (il fondo lo accende l'incandescenza)
	vec3 crack_col = vec3(0.005, 0.0045, 0.0045);
	char_col = mix(char_col, crack_col, crack * crk);
	col = mix(col, char_col, black);
	// il carbone ha un riflesso satinato sui dorsi; le crepe sono opache
	rough = mix(rough, mix(0.55, 1.0, crack), black);
	float spec = mix(0.45, 0.4, black);

	// ---- incandescenza: in fondo alle crepe la brace è viva e "respira" ----
	// (l'aria che entra nelle crepe tiene vivo il carbone lì dentro; le pareti
	// della crepa sono più fredde, i dorsi cedono calore alla stanza e si
	// scuriscono a chiazze che scorrono)
	vec3 emis = vec3(0.0);
	if (inc > 0.003) {
		float t_base = 450.0 + 450.0 * inc;
		float breath = sin(TIME * (0.45 + 0.9 * cell) + cell * 37.0);
		float air = wc_vnoise(sp * vec3(9.0, 16.0, 16.0) + vec3(TIME * 0.05, TIME * 0.35, -TIME * 0.22));
		float air2 = wc_vnoise(sp * vec3(25.0, 45.0, 45.0) + vec3(0.0, -TIME * 0.6, TIME * 0.4));
		float pulse = smoothstep(0.8, 1.0, wc_vnoise(sp * 7.0 + vec3(0.0, TIME * 0.5, cell * 3.0)));
		float t_eff = t_base + 35.0 * breath * (0.4 + 0.6 * crk) + 110.0 * (air - 0.5) + 100.0 * pulse;
		// appena sopra i 450 °C: nessun bagliore (il bordo resta morbido)
		t_eff *= smoothstep(0.0, 0.06, inc);
		// lungo la crepa la brace non è uniforme: tratti vivi e tratti spenti
		float along = wc_vnoise(sp * vec3(55.0, 75.0, 75.0) + vec3(0.0, TIME * 0.08, 0.0));
		float t_crack = t_eff + 40.0 + 160.0 * (along - 0.45) + 120.0 * prof;
		// la parete vicino al bordo è più fredda del fondo
		float wall = 1.0 - smoothstep(0.3, 0.95, prof);
		float t_in = t_crack - 320.0 * wall * wall;
		// a carbone pieno i dorsi sono neri o rosso cupo contro le crepe vive;
		// lo spigolo vicino alla crepa prende un po' di calore
		// lo spigolo vicino alla crepa viva prende calore dalla crepa e brilla
		float near = exp(-max(edge, 0.0) / 0.002) * crk;
		float t_top = t_eff - (160.0 + 140.0 * inc) * crk + 60.0 * (bid - 0.5) * crk + 170.0 * near
				+ 100.0 * (air2 - 0.5) * crk;
		float in_crack = max(crack * crk, checks_core);
		emis = wc_ember_emission(t_in) * in_crack + wc_ember_emission(t_top) * (1.0 - in_crack);
		// il calore ammorbidisce: il carbone che brilla non ha più riflessi
		rough = mix(rough, 1.0, smoothstep(0.2, 0.6, inc));
	}

	// ---- cenere: grigia sugli spigoli dei blocchi e a scaglie sui dorsi ----
	// (la cenere la fa la brace che cova, prima di tutto sugli spigoli, che sono
	// i più esposti all'aria; dove la fiamma lambisce il carbone il gas la porta
	// via: il carbone in fiamme resta nero; le crepe restano scure)
	float ash_mask = 0.0;
	float rim_ash = rim * crk * black * (0.25 + 0.75 * smoothstep(0.0, 0.5, ash)) * (1.0 - 0.6 * inc);
	if (ash > 0.003 || rim_ash > 0.003) {
		float an = wc_fbm2(sp * vec3(140.0, 240.0, 240.0) + 2.0);
		// scaglie: anche a cenere piena tra l'una e l'altra si vede il carbone
		float flk = wc_vnoise(sp * vec3(180.0, 320.0, 320.0) + 4.0);
		// velo abbastanza uniforme sui dorsi (più spesso al centro del blocco),
		// con poche variazioni: a pois sembrerebbe muffa
		float a = ash * 0.9 + (an - 0.5) * 0.25 + (flk - 0.5) * 0.18 + 0.2 * (hb - 0.5) * crk - 0.5 * crack * crk;
		ash_mask = smoothstep(0.35, 0.9, a) * smoothstep(0.0, 0.12, ash);
		ash_mask = max(ash_mask, smoothstep(0.1, 0.6, rim_ash * (0.6 + 0.8 * flk)) * 0.4);
		ash_mask *= (1.0 - 0.8 * fl.r) * (1.0 - crack * crk);
		// grigio cenere freddo, non bianco e non marrone: sotto 20 kW di luce il
		// bianco brucerebbe e il caldo della luce basta a scaldarlo
		vec3 ash_col = mix(vec3(0.24, 0.24, 0.245), vec3(0.50, 0.50, 0.50), wc_vnoise(sp * 700.0) * 0.5 + an * 0.5);
		col = mix(col, ash_col, ash_mask);
		rough = mix(rough, 1.0, ash_mask);
		spec = mix(spec, 0.25, ash_mask);
		// la cenere copre il bagliore ma, sottile, lo lascia trasparire rosato
		emis *= mix(1.0, 0.06, ash_mask);
		hgrad *= 1.0 - 0.5 * ash_mask;
	}

	// ---- umido: più scuro, più lucido; linfa che bolle sulle teste ----
	float wv2 = clamp(wet * (0.85 + 0.3 * cn), 0.0, 1.0);
	col *= mix(1.0, 0.55, wv2);
	rough = mix(rough, 0.28, wv2 * 0.75 * (1.0 - ash_mask));
	spec = mix(spec, 0.6, wv2 * 0.6);
	// linfa che bolle: testa umida e calda (temperatura da flame_tex se c'è,
	// altrimenti dall'inizio dell'imbrunimento)
	float hot = max(smoothstep(0.09, 0.16, fl.g), smoothstep(0.02, 0.12, c));
	float bub_amt = endf * smoothstep(0.15, 0.4, wet) * hot * (1.0 - smoothstep(0.5, 0.8, c));
	if (bub_amt > 0.01) {
		vec2 bq = p.yz / 0.0032;
		vec2 bi = floor(bq);
		vec2 bf = fract(bq);
		float bub = 0.0;
		vec2 bgrad = vec2(0.0);
		for (int j = -1; j <= 1; j++) {
			for (int i = -1; i <= 1; i++) {
				vec2 gg = vec2(float(i), float(j));
				vec3 h = wc_hash33(vec3(bi + gg, seed));
				vec2 dv = gg + h.xy - bf;
				float ph = fract(TIME * (0.18 + 0.35 * h.z) + h.x * 3.0);
				float rad = 0.45 * smoothstep(0.0, 0.85, ph) * (1.0 - step(0.93, ph)) * step(0.3, h.y);
				float dd = length(dv);
				if (dd < rad) {
					float k = sqrt(max(1.0 - (dd * dd) / (rad * rad), 0.0));
					bub = max(bub, smoothstep(0.0, 0.3, k));
					bgrad = dv / max(rad * rad * k, 0.05);
				}
			}
		}
		bub *= bub_amt;
		col = mix(col, vec3(0.20, 0.12, 0.05), bub * 0.8);
		rough = mix(rough, 0.08, bub);
		spec = mix(spec, 0.8, bub);
		hgrad += bub * vec3(0.0, bgrad.x, bgrad.y) * 0.25 * sign(n.x);
	}

	// ---- normale finale (rilievo analitico, in spazio locale) ----
	vec3 nl = wc_bump(n, hgrad, 1.0);
	// il rilievo della foto sparisce dove la corteccia è diventata carbone o cenere
	float photo_keep = (1.0 - black) * (1.0 - ash_mask);
	nl = normalize(nl + photo_dn * photo_keep);
	NORMAL = normalize((VIEW_MATRIX * (MODEL_MATRIX * vec4(nl, 0.0))).xyz);
	if (photo_ao < 0.999) {
		AO = mix(1.0, photo_ao, photo_keep);
		AO_LIGHT_AFFECT = 0.25 * (1.0 - photo_ao) * photo_keep;
	}

	ALBEDO = col;
	ROUGHNESS = clamp(rough, 0.05, 1.0);
	SPECULAR = spec;
	// evidenziazione quando il ciocco è sotto il cursore o in mano: un bordo
	// caldo e discreto, che non si confonde con le braci
	float view_rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	vec3 hl = vec3(1.0, 0.68, 0.36) * (view_rim * (0.45 * hover + 0.3 * held) + 0.025 * max(hover, held));
	// dove la fiamma lambisce il ciocco la superficie ne è illuminata da
	// vicinissimo (più di quanto faccia la luce del camino da lontano)
	float lick = fl.r * (0.55 + 0.45 * wc_vnoise(sp * 30.0 + vec3(0.0, -TIME * 3.0, 0.0)));
	vec3 wash = vec3(1.0, 0.42, 0.12) * lick * 0.35 * (1.0 - 0.6 * ash_mask);
	// il carbone sotto le fiamme riflette un arancio cupo (non emette bianco)
	EMISSION = (emis + wash * mix(col, vec3(0.05), black) * 2.0) * emission_strength + hl;
}
