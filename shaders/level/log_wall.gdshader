// Pareti della casetta: tronchi squadrati a mano (mezzi tondi verso l'interno)
// con la malta di calce tra un tronco e l'altro.
// La mesh è generata da cabin_builder.gd:
//   UV.x = metri lungo il tronco, UV.y = 0..1 attorno al profilo (0 = sotto, 1 = sopra)
//   UV2.x = numero casuale del tronco, UV2.y = 1 per la malta, 0 per il legno
//   TANGENT = direzione del tronco
// Opzionale: texture fotografica (CC0) sul legno dei tronchi (detail_mix > 0),
// venatura lungo il tronco; resa "stilizzata" (stylize > 0). Con i valori di
// default il risultato è identico alla versione solo procedurale.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform vec3 wood_light : source_color = vec3(0.47, 0.33, 0.2);
uniform vec3 wood_dark : source_color = vec3(0.26, 0.17, 0.1);
uniform vec3 wood_grey : source_color = vec3(0.36, 0.31, 0.26); // legno vecchio, ingrigito
uniform vec3 chink_color : source_color = vec3(0.6, 0.55, 0.47);
uniform float bump_strength = 1.0;

// --- texture di dettaglio (preset di look); solo sul legno, la malta resta procedurale ---
uniform sampler2D detail_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_normal : hint_normal, filter_linear_mipmap, repeat_enable; // anisotropo solo sul colore
uniform sampler2D detail_arm : filter_linear_mipmap, repeat_enable; // R = AO, G = rugosità, B = metallo
uniform float detail_mix = 0.0;              // 0 = solo procedurale, 1 = comanda la texture
uniform float detail_tile = 0.5;             // metri per ripetizione della texture
uniform float detail_normal_strength = 1.0;  // 0 = la normal map non si legge nemmeno
uniform float detail_use_arm = 1.0;          // 0 = niente lettura AO/rugosità (qualità Bassa)
uniform vec3 detail_tint : source_color = vec3(1.0);
// 0..1: colori più piatti e morbidi, meno rilievo e rumore, malta più pulita
uniform float stylize = 0.0;

// lunghezza (m) di mezzo profilo del tronco: mezza ellisse 0.118 x 0.09 di cabin_builder.gd
const float PROFILE_ARC = 0.33;

varying vec2 v_uv;
varying vec2 v_info;
varying vec3 v_pos;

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

float vnoise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), u.x),
			mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), u.x), u.y);
}

// Rilievo del tronco (metri, + = in fuori): fibre lunghe, spaccature da
// stagionatura lungo la fibra, sfaccettature della scure, nodi.
// Restituisce anche quanto "crepa" e quanto "nodo" c'è (per il colore).
float log_height(vec2 uv, float seed, out float crack, out float knot) {
	float along = uv.x;
	float around = uv.y * 0.36; // circa metri attorno al profilo
	// fibre: rumore molto allungato lungo il tronco
	float fib = vnoise2(vec2(along * 7.0 + seed * 31.0, around * 260.0)) - 0.5;
	// sfaccettature della scure: bande larghe a gradini lungo il tronco
	float adze = vnoise2(vec2(along * 3.2 + seed * 5.0, around * 9.0)) - 0.5;
	// spaccature: un paio di linee sottili e serpeggianti lungo la fibra
	crack = 0.0;
	for (int k = 0; k < 2; k++) {
		float fk = float(k);
		float centre = 0.32 + 0.36 * hash11(seed * 13.0 + fk * 7.1);
		float wobble = (vnoise2(vec2(along * 1.6 + fk * 4.0, seed * 3.0 + fk)) - 0.5) * 0.1;
		float d = abs(uv.y - centre - wobble);
		// la crepa si apre e si chiude lungo il tronco
		float open = smoothstep(0.42, 0.7, vnoise2(vec2(along * 1.3 + fk * 11.0, seed * 2.0)));
		float w = 0.004 + 0.006 * open;
		crack = max(crack, (1.0 - smoothstep(w * 0.3, w, d)) * open);
	}
	// nodi: macchie ellittiche rade
	knot = 0.0;
	float cell = floor(along * 1.4 + seed * 3.0);
	float kh = hash11(cell * 1.7 + seed * 19.0);
	if (kh > 0.55) {
		float kx = (cell + 0.25 + 0.5 * hash11(cell * 3.3 + seed)) / 1.4 - seed * 3.0 / 1.4;
		float ky = 0.25 + 0.5 * hash11(cell * 5.9 + seed * 2.0);
		vec2 dd = vec2((along - kx) * 26.0, (uv.y - ky) * 7.0);
		knot = 1.0 - smoothstep(0.35, 1.0, length(dd));
	}
	return fib * 0.0008 + adze * 0.0035 - crack * 0.004 + knot * 0.0012;
}

float chink_height(vec2 p) {
	return (vnoise2(p * 60.0) - 0.5) * 0.003 + (vnoise2(p * 340.0) - 0.5) * 0.0008;
}

// Rilievo senza tangenti né campioni extra: si deriva l'altezza nello spazio
// dello schermo (Mikkelsen, "bump mapping unparametrized surfaces").
// Un solo calcolo dell'altezza per pixel invece di tre.
vec3 bump_normal(vec3 pos, vec3 n, float h, float strength) {
	vec3 dpdx = dFdx(pos);
	vec3 dpdy = dFdy(pos);
	float dhdx = dFdx(h);
	float dhdy = dFdy(h);
	vec3 r1 = cross(dpdy, n);
	vec3 r2 = cross(n, dpdx);
	float det = dot(dpdx, r1);
	vec3 grad = sign(det) * (dhdx * r1 + dhdy * r2) * strength;
	return normalize(abs(det) * n - grad);
}

void vertex() {
	v_uv = UV;
	v_info = UV2;
	v_pos = VERTEX;
}

void fragment() {
	float seed = v_info.x;
	vec3 col;
	float rough;
	float h;
	float ao = 1.0;
	float flat_k = 1.0 - stylize;
	// texture: V lungo il tronco (la venatura della foto è verticale), U attorno
	// al profilo; ogni tronco parte da un punto diverso, anche lungo il tronco
	// (così le crepe della foto non cadono alla stessa distanza su tutti).
	// Coordinate e derivate qui (controllo uniforme), letture solo sul legno.
	vec2 tc = vec2(0.0);
	vec2 tc_dx = vec2(0.0);
	vec2 tc_dy = vec2(0.0);
	vec2 t_n = vec2(0.0);
	if (detail_mix > 0.001) {
		tc = vec2(v_uv.y * PROFILE_ARC + hash11(seed * 23.0) * 3.1, v_uv.x + hash11(seed * 31.0) * 7.3) / detail_tile;
		tc_dx = dFdx(tc);
		tc_dy = dFdy(tc);
	}
	if (v_info.y > 0.5) {
		// malta di calce: granulosa, chiara, un po' sporca
		vec2 p = vec2(v_pos.x + v_pos.z, v_pos.y);
		h = chink_height(p);
		float dirt = vnoise2(p * 9.0) * 0.6 + vnoise2(p * 23.0) * 0.4;
		col = chink_color * (0.78 + 0.3 * dirt * flat_k + 0.15 * stylize);
		col *= 0.9 + 0.2 * vnoise2(p * 300.0) * flat_k + 0.1 * stylize;
		rough = 0.95;
	} else {
		float crack;
		float knot;
		h = log_height(v_uv, seed, crack, knot);
		float knot_c = knot;
		float crack_c = crack;
		col = vec3(0.0);
		rough = 0.74 - 0.1 * knot;
		// colore procedurale: si salta quando la foto lo copre tutto
		if (detail_mix < 0.999) {
			// colore: ogni tronco un po' diverso; legno più grigio e scuro sui bordi
			float tone = vnoise2(vec2(v_uv.x * 0.8 + seed * 9.0, v_uv.y * 2.0)) * 0.65
					+ vnoise2(vec2(v_uv.x * 2.3 + seed * 4.0, v_uv.y * 5.0)) * 0.35;
			col = mix(wood_light, wood_dark, smoothstep(0.25, 0.8, tone) * (1.0 - 0.5 * stylize));
			col = mix(col, wood_grey, 0.25 + 0.35 * hash11(seed * 41.0));
			col *= mix(0.82 + 0.36 * hash11(seed * 7.7), 0.92 + 0.16 * hash11(seed * 7.7), stylize);
			float streak = vnoise2(vec2(v_uv.x * 5.0 + seed * 3.0, v_uv.y * 70.0));
			col *= 0.88 + 0.22 * streak * flat_k + 0.11 * stylize;
			rough += 0.12 * streak;
		}
		if (detail_mix > 0.001) {
			vec3 t_alb = textureGrad(detail_albedo, tc, tc_dx, tc_dy).rgb;
			vec3 t_arm = vec3(1.0, 0.8, 0.0);
			if (detail_use_arm > 0.5) {
				t_arm = textureGrad(detail_arm, tc, tc_dx, tc_dy).rgb;
			}
			if (detail_normal_strength > 0.001) {
				t_n = (textureGrad(detail_normal, tc, tc_dx, tc_dy).rg * 2.0 - 1.0) * detail_normal_strength;
			}
			// stessa variazione da tronco a tronco del procedurale (luminosità e grigio);
			// l'AO della foto solo in parte nel colore (la foto ha già le sue ombre)
			vec3 t_col = t_alb * detail_tint * (0.84 + 0.32 * hash11(seed * 7.7)) * mix(1.0, t_arm.r, 0.35);
			col = mix(col, t_col, detail_mix);
			rough = mix(rough, t_arm.g, detail_mix);
			// la foto ha già nodi e crepe: quelli procedurali si attenuano nel colore
			knot_c *= 1.0 - 0.6 * detail_mix;
			crack_c *= 1.0 - 0.4 * detail_mix;
		}
		// con lo stile i nodi sbiadiscono (macchie scure morbide = sembrano sporco)
		knot_c *= 1.0 - 0.5 * stylize;
		col = mix(col, wood_dark * 0.6, knot_c * 0.8);
		col *= 1.0 - 0.75 * crack_c;
		// sopra e sotto il profilo (dove tocca la malta) più scuro
		float edge = abs(v_uv.y - 0.5) * 2.0;
		ao = 1.0 - 0.4 * smoothstep(0.65, 1.0, edge);
	}
	NORMAL = bump_normal(VERTEX, NORMAL, h, bump_strength * (1.0 - 0.6 * stylize));
	if (detail_mix > 0.001 && detail_normal_strength > 0.001 && v_info.y < 0.5) {
		// rilievo della foto sopra quello procedurale (U = attorno, V = lungo il tronco)
		vec3 t_along = normalize(TANGENT - NORMAL * dot(NORMAL, TANGENT));
		vec3 t_around = cross(NORMAL, t_along);
		// verde della normal map OpenGL = verso V decrescente = indietro lungo il tronco
		NORMAL = normalize(NORMAL + (t_around * t_n.x - t_along * t_n.y) * detail_mix);
	}
	if (stylize > 0.001) {
		// colori pastello: un filo desaturati e più chiari
		float l = dot(col, vec3(0.299, 0.587, 0.114));
		col = mix(col, mix(vec3(l), col, 0.8) * 1.08, stylize);
	}
	ALBEDO = col * ao;
	ROUGHNESS = clamp(rough, 0.0, 1.0);
	AO = ao;
	AO_LIGHT_AFFECT = 0.3;
}
