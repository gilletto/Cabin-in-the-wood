// Funzioni comuni per legna da ardere e braci.
// Rumori, Voronoi 3D con gradiente analitico, venatura volumetrica (copiata da
// shaders/wood_grain.gdshader, che è del banco e non va toccato), cortecce per
// specie e colore del corpo nero. Tutto in spazio locale del ciocco, in metri:
// asse lungo = +X, midollo in (pith.x, pith.y) = (y, z).

float wc_hash13(vec3 p3) {
	p3 = fract(p3 * 0.1031);
	p3 += dot(p3, p3.zyx + 31.32);
	return fract((p3.x + p3.y) * p3.z);
}

vec3 wc_hash33(vec3 p3) {
	p3 = fract(p3 * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yxz + 33.33);
	return fract((p3.xxy + p3.yxx) * p3.zyx);
}

float wc_vnoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	vec3 u = f * f * (3.0 - 2.0 * f);
	float n000 = wc_hash13(i);
	float n100 = wc_hash13(i + vec3(1.0, 0.0, 0.0));
	float n010 = wc_hash13(i + vec3(0.0, 1.0, 0.0));
	float n110 = wc_hash13(i + vec3(1.0, 1.0, 0.0));
	float n001 = wc_hash13(i + vec3(0.0, 0.0, 1.0));
	float n101 = wc_hash13(i + vec3(1.0, 0.0, 1.0));
	float n011 = wc_hash13(i + vec3(0.0, 1.0, 1.0));
	float n111 = wc_hash13(i + vec3(1.0, 1.0, 1.0));
	return mix(mix(mix(n000, n100, u.x), mix(n010, n110, u.x), u.y),
			mix(mix(n001, n101, u.x), mix(n011, n111, u.x), u.y), u.z);
}

float wc_fbm(vec3 p) {
	float s = 0.0;
	float a = 0.5;
	for (int k = 0; k < 4; k++) {
		s += a * wc_vnoise(p);
		p = p * 2.07 + vec3(11.3, 5.7, 3.1);
		a *= 0.5;
	}
	return s;
}

// due ottave: per le maschere che non hanno bisogno di dettaglio fine
float wc_fbm2(vec3 p) {
	return 0.6667 * wc_vnoise(p) + 0.3333 * wc_vnoise(p * 2.13 + vec3(7.1, 3.3, 9.7));
}

// Voronoi 3D "a bordi" (Quilez): distanza dal bordo di cella più vicino, con
// il gradiente (verso l'interno della cella) per il rilievo senza derivate di
// schermo, e un numero casuale per cella. q in unità di cella.
float wc_voronoi(vec3 q, out vec3 grad, out float cell_id) {
	vec3 n = floor(q);
	vec3 f = fract(q);
	vec3 mg = vec3(0.0);
	vec3 mr = vec3(0.0);
	float md = 8.0;
	for (int k = -1; k <= 1; k++) {
		for (int j = -1; j <= 1; j++) {
			for (int i = -1; i <= 1; i++) {
				vec3 g = vec3(float(i), float(j), float(k));
				vec3 r = g + wc_hash33(n + g) - f;
				float d = dot(r, r);
				if (d < md) {
					md = d;
					mr = r;
					mg = g;
				}
			}
		}
	}
	md = 8.0;
	grad = vec3(0.0, 1.0, 0.0);
	for (int k = -1; k <= 1; k++) {
		for (int j = -1; j <= 1; j++) {
			for (int i = -1; i <= 1; i++) {
				vec3 g = mg + vec3(float(i), float(j), float(k));
				vec3 r = g + wc_hash33(n + g) - f;
				vec3 dr = r - mr;
				if (dot(dr, dr) > 0.00001) {
					vec3 nn = normalize(dr);
					float e = dot(0.5 * (mr + r), nn);
					if (e < md) {
						md = e;
						grad = -nn;
					}
				}
			}
		}
	}
	cell_id = wc_hash13(n + mg + vec3(17.0));
	return md;
}

// Colore del corpo nero: Planck a tre lunghezze d'onda (rosso 610, verde 549,
// blu 468 nm), normalizzato sul rosso. Sotto i 3000 K il rosso domina sempre.
vec3 wc_blackbody(float t_kelvin) {
	vec3 lam = vec3(610.0, 549.0, 468.0);
	vec3 x = 14388000.0 / (lam * max(t_kelvin, 300.0)); // hc/k in nm·K
	vec3 b = pow(lam.x / lam, vec3(5.0)) * exp(vec3(x.x) - x);
	return b / max(max(b.r, b.g), b.b);
}

// Quanto brilla una superficie a t_c °C (HDR, curva tarata a occhio sul fisico
// ~T^4 ristretto al visibile: invisibile sotto il punto di Draper, rosso cupo
// a 550, ciliegia a 700, arancio vivo a 900).
float wc_glow_radiance(float t_c) {
	float x = clamp((t_c - 480.0) / 420.0, 0.0, 2.0);
	return 2.8 * pow(x, 2.6);
}

vec3 wc_ember_emission(float t_c) {
	return wc_blackbody(t_c + 273.15) * wc_glow_radiance(t_c);
}

// Venatura dell'interno (stessa ricetta di wood_grain.gdshader): anelli
// deformati attorno al midollo, fibre lungo X, macchie, alburno più chiaro.
vec3 wc_wood_interior(vec3 p, vec2 pith, float radius, float bark_th, float sap_w,
		float ring_density, float ring_wobble, vec3 early_c, vec3 late_c, vec3 sap_c,
		float fiber_strength, out float late_amt) {
	vec2 d = p.yz - pith;
	float r = length(d);
	float warp = wc_fbm(vec3(p.x * 4.0, p.y * 28.0, p.z * 28.0)) - 0.5;
	float ring = fract((r + warp * ring_wobble * 4.0) * ring_density);
	float late = smoothstep(0.6, 0.9, ring) * (1.0 - smoothstep(0.95, 1.0, ring));
	vec3 col = mix(early_c, late_c, late);
	float fib = wc_vnoise(vec3(p.x * 45.0, p.y * 650.0, p.z * 650.0));
	float fib2 = wc_vnoise(vec3(p.x * 9.0, p.y * 160.0, p.z * 160.0));
	col *= 1.0 - fiber_strength * (fib - 0.5) - 0.1 * (fib2 - 0.5);
	col *= 0.9 + 0.2 * wc_fbm(p * 9.0 + vec3(3.0));
	float inner = radius - bark_th;
	float sap = smoothstep(inner - sap_w, inner - sap_w * 0.35, r);
	col = mix(col, sap_c * (0.96 + 0.08 * fib), sap * 0.55);
	late_amt = late;
	return col;
}

// Corteccia per specie. style: 0 faggio (grigia, liscia, chiazzata),
// 1 quercia (scura, solcata a rete), 2 betulla (bianca, lenticelle scure),
// 3 abete (bruna, a placche che si sfogliano).
// Ritorna il colore; height = rilievo in metri (0 = fondo dei solchi),
// hgrad = gradiente del rilievo in spazio locale, rough = rugosità.
vec3 wc_bark(vec3 p, float seed, int style, vec3 bark_c, vec3 bark_d,
		out float height, out vec3 hgrad, out float rough) {
	vec3 ps = p + vec3(seed * 3.7, seed * 1.3, seed * 2.1);
	vec3 col = bark_c;
	height = 0.0;
	hgrad = vec3(0.0);
	rough = 0.8;
	if (style == 1) {
		// quercia: creste lunghe e ruvide separate da solchi profondi che si
		// biforcano e si riuniscono lungo il tronco (isolinee di un rumore
		// molto allungato lungo X: danno proprio quella rete a maglie lunghe)
		vec3 sc = vec3(7.0, 75.0, 75.0);
		vec3 wq = ps + vec3(0.0, wc_fbm2(ps * vec3(4.0, 30.0, 30.0)), wc_fbm2(ps * vec3(4.0, 30.0, 30.0) + 5.0)) * 0.012;
		float v0 = wc_fbm(wq * sc) * 6.0;
		float fz = abs(fract(v0) - 0.5);
		float ridge = smoothstep(0.03, 0.17, fz);
		// gradiente con differenze finite (solo qui: la quercia ha rilievo vero)
		float e = 0.0012;
		float vy = wc_fbm((wq + vec3(0.0, e, 0.0)) * sc) * 6.0;
		float vz = wc_fbm((wq + vec3(0.0, 0.0, e)) * sc) * 6.0;
		float vx = wc_fbm((wq + vec3(e * 4.0, 0.0, 0.0)) * sc) * 6.0;
		float ry = smoothstep(0.03, 0.17, abs(fract(vy) - 0.5));
		float rz = smoothstep(0.03, 0.17, abs(fract(vz) - 0.5));
		float rx = smoothstep(0.03, 0.17, abs(fract(vx) - 0.5));
		float top = wc_fbm(ps * vec3(60.0, 220.0, 220.0));
		float depth = 0.004;
		height = depth * ridge * (0.8 + 0.2 * top);
		hgrad = depth * vec3((rx - ridge) / (e * 4.0), (ry - ridge) / e, (rz - ridge) / e);
		hgrad = clamp(hgrad, vec3(-3.0), vec3(3.0));
		vec3 ridge_c = bark_c * (0.75 + 0.5 * top);
		ridge_c = mix(ridge_c, ridge_c * vec3(0.9, 0.92, 0.95), smoothstep(0.5, 0.7, wc_vnoise(ps * vec3(20.0, 50.0, 50.0))));
		vec3 furrow_c = mix(bark_d, bark_d * vec3(1.9, 1.4, 1.0), wc_vnoise(ps * 300.0));
		col = mix(furrow_c, ridge_c, ridge);
		// licheni grigio-verdi sulle creste, qua e là
		float lich = smoothstep(0.64, 0.74, wc_fbm(ps * vec3(14.0, 30.0, 30.0))) * ridge;
		col = mix(col, vec3(0.45, 0.48, 0.38), lich * 0.55);
		rough = mix(1.0, 0.88, ridge);
	} else if (style == 2) {
		// betulla: bianco gessoso con sfumature calde, lenticelle orizzontali
		// scure (trattini corti attorno al tronco), fasce che si sfogliano,
		// chiazze nere ruvide (zone vecchie e cicatrici dei rami)
		float m = wc_fbm(ps * vec3(10.0, 25.0, 25.0));
		col = bark_c * (0.9 + 0.12 * m);
		col = mix(col, col * vec3(0.96, 0.9, 0.84), smoothstep(0.5, 0.8, wc_fbm2(ps * vec3(45.0, 6.0, 6.0))));
		vec3 s = vec3(1.0 / 0.008, 1.0 / 0.022, 1.0 / 0.022);
		vec3 q = ps * s;
		vec3 n = floor(q);
		vec3 f = fract(q);
		float dash = 0.0;
		for (int k = -1; k <= 1; k++) {
			for (int j = -1; j <= 1; j++) {
				for (int i = -1; i <= 1; i++) {
					vec3 gg = vec3(float(i), float(j), float(k));
					vec3 h = wc_hash33(n + gg + vec3(seed));
					vec3 r = gg + h - f;
					// trattino: sottile lungo X (~1 mm), corto attorno al tronco (3-12 mm)
					float len = 0.14 + 0.4 * h.x * h.x;
					float th = 0.08 + 0.07 * h.y;
					float dd = length(vec3(r.x / th, r.y / len, r.z / len));
					float keep = step(0.5, h.z);
					dash = max(dash, keep * (1.0 - smoothstep(0.65, 1.0, dd)));
				}
			}
		}
		col = mix(col, mix(bark_d * 1.6, vec3(0.35, 0.28, 0.24), 0.4), dash * 0.8);
		float blot = smoothstep(0.66, 0.74, wc_fbm(ps * vec3(7.0, 16.0, 16.0) + 2.0));
		float crack = wc_fbm(ps * vec3(40.0, 140.0, 140.0));
		col = mix(col, bark_d * (0.7 + 0.6 * crack), blot);
		height = 0.0004 * (1.0 - dash) + 0.0015 * blot * crack;
		rough = mix(0.7, 0.95, max(dash, blot));
	} else if (style == 3) {
		// abete: scaglie sottili e tondeggianti che si sovrappongono (il bordo
		// basso di ogni scaglia è sollevato e fa ombra), bruno-rossiccio con
		// zone grigie di scorza vecchia, qualche goccia di resina. Niente righe
		// scure tra le scaglie: la separazione la fa il rilievo.
		vec3 s = vec3(1.0 / 0.016, 1.0 / 0.012, 1.0 / 0.012);
		vec3 w = vec3(wc_fbm2(ps * 45.0), wc_fbm2(ps * 45.0 + 3.0), wc_fbm2(ps * 45.0 + 6.0)) - 0.5;
		vec3 g;
		float id;
		float e = wc_voronoi((ps + w * 0.006) * s, g, id);
		float gap = 1.0 - smoothstep(0.0, 0.035, e);
		float weather = smoothstep(0.45, 0.75, wc_fbm(ps * vec3(8.0, 20.0, 20.0)));
		col = bark_c * (0.88 + 0.24 * id);
		col = mix(col, vec3(0.40, 0.37, 0.35) * (0.9 + 0.2 * id), weather * 0.5);
		col *= 0.88 + 0.24 * wc_vnoise(ps * vec3(60.0, 260.0, 260.0));
		// orlo sollevato verso +X (le scaglie si embricano lungo il tronco)
		float lift = (1.0 - smoothstep(0.03, 0.22, e)) * smoothstep(-0.2, 0.6, g.x);
		col *= 1.0 + 0.18 * lift;
		col = mix(col, bark_d, gap * 0.55);
		height = 0.0009 * smoothstep(0.0, 0.25, e) + 0.0006 * lift;
		float tp = clamp(e / 0.25, 0.0, 1.0);
		hgrad = 0.0009 * (6.0 * tp * (1.0 - tp) / 0.25) * g * s;
		float resin = smoothstep(0.88, 0.92, wc_vnoise(ps * vec3(50.0, 80.0, 80.0) + 9.0)) * (1.0 - gap);
		col = mix(col, vec3(0.72, 0.42, 0.1), resin * 0.8);
		rough = mix(0.95, 0.85, 1.0 - gap) - resin * 0.6;
	} else {
		// faggio: grigio liscio quasi "pelle", chiazze più chiare/scure e
		// verdastre (alghe), puntini di licheni, sottili grinze orizzontali
		float m = wc_fbm(ps * vec3(5.0, 22.0, 22.0));
		float m2 = wc_fbm2(ps * vec3(30.0, 70.0, 70.0));
		col = mix(bark_d, bark_c, smoothstep(0.2, 0.8, m));
		col *= 0.86 + 0.28 * m2;
		float alga = smoothstep(0.58, 0.75, wc_fbm2(ps * vec3(9.0, 18.0, 18.0) + 4.0));
		col = mix(col, col * vec3(0.9, 0.96, 0.86), alga * 0.3);
		float dots = smoothstep(0.82, 0.9, wc_vnoise(ps * vec3(420.0, 520.0, 520.0)));
		col = mix(col, col * 1.25, dots * 0.5);
		float band = 1.0 - smoothstep(0.0, 0.05, abs(fract(ps.x * 9.0 + 0.6 * m) - 0.5) - 0.42);
		band *= smoothstep(0.4, 0.7, wc_vnoise(ps * vec3(3.0, 60.0, 60.0)));
		col = mix(col, bark_d * 0.75, band * 0.55);
		float grain = wc_vnoise(ps * vec3(400.0, 900.0, 900.0));
		col *= 0.95 + 0.1 * grain;
		height = 0.0003 * m2 - 0.0002 * band;
		rough = 0.68 + 0.12 * m2;
	}
	return col;
}

// Partizione irregolare di una coordinata: bordi in k + jitter(k), così le
// celle hanno larghezze diverse. period > 0 = coordinata periodica (angolo).
// idx = indice della cella, f = posizione 0..1 dentro, w = larghezza (unità).
void wc_jit_cells(float u, float seed, float period, out float idx, out float f, out float w) {
	float k = floor(u);
	float km = period > 0.0 ? mod(k, period) : k;
	float kl = period > 0.0 ? mod(k - 1.0, period) : k - 1.0;
	float kh = period > 0.0 ? mod(k + 1.0, period) : k + 1.0;
	float kh2 = period > 0.0 ? mod(k + 2.0, period) : k + 2.0;
	// bordo j in j + jitter(j), jitter entro ±0,35: il punto u sta tra i bordi
	// k e k+1, oppure prima del bordo k, oppure dopo il bordo k+1 (quando quel
	// bordo cade prima di k+1). L'ultimo caso va trattato a parte, altrimenti
	// f esce da 0..1 e la "crepa" diventa una fascia piena larga mezzo blocco.
	float b0 = k + 0.7 * (wc_hash13(vec3(km, seed, 1.0)) - 0.5);
	float b1 = k + 1.0 + 0.7 * (wc_hash13(vec3(kh, seed, 1.0)) - 0.5);
	float lo;
	float hi;
	if (u < b0) {
		lo = k - 1.0 + 0.7 * (wc_hash13(vec3(kl, seed, 1.0)) - 0.5);
		hi = b0;
		idx = kl;
	} else if (u >= b1) {
		lo = b1;
		hi = k + 2.0 + 0.7 * (wc_hash13(vec3(kh2, seed, 1.0)) - 0.5);
		idx = kh;
	} else {
		lo = b0;
		hi = b1;
		idx = km;
	}
	w = hi - lo;
	f = (u - lo) / w;
}

// Crettatura del carbone ("pelle di coccodrillo"). Il legno carbonizzato si
// ritira più di traverso che lungo la fibra: si apre in colonne parallele
// all'asse, poi ogni colonna si spezza di traverso con un passo suo, sfalsato
// rispetto alle vicine (blocchi rettangolari irregolari, non un nido d'ape).
// Le crepe trasversali sono le più aperte, quelle lungo la fibra più sottili.
// Sulle facce esterne le colonne girano attorno al midollo, sugli spacchi
// crescono col raggio, sulle teste diventano crepe radiali + qualche anello.
// crk 0..1: le crepe si aprono una a una e si allargano col carbone; una parte
// resta chiusa anche a carbone pieno.
// Ritorna la distanza in metri dal bordo della crepa più vicina (< 0 = dentro).
// Fuori: grad = direzione (locale) in cui cresce quella distanza, bid = caso per
// blocco, e_l/e_t e g_l/g_t = distanza e direzione dalla crepa lungo la fibra e
// da quella trasversale (servono al rilievo bombato senza pieghe sulle diagonali),
// hw = semi-larghezza della crepa più vicina (m) per il profilo della crepa.
float wc_char_cracks(vec3 p, vec3 n, vec2 pith, float radius, float side, float endf, float crk,
		float seed, out vec3 grad, out float bid, out float e_l, out float e_t, out vec3 g_l,
		out vec3 g_t, out float hw) {
	vec2 d = p.yz - pith;
	float r = max(length(d), 1e-4);
	float ang = atan(d.y, d.x);
	vec2 wn = vec2(wc_fbm2(p * vec3(25.0, 45.0, 45.0) + seed), wc_fbm2(p * vec3(30.0, 55.0, 55.0) + seed + 7.0)) - 0.5;
	// le colonne serpeggiano poco (±0,5 colonne): abbastanza per non sembrare
	// righe tirate, non tanto da diventare strisce oblique lungo il ciocco
	float drift = (wc_fbm2(p * vec3(7.0, 16.0, 16.0) + seed * 1.7 + 3.0) - 0.5) * 1.0;
	// larghezza delle colonne diversa da ciocco a ciocco (12-19 mm)
	float cw = mix(0.012, 0.019, wc_hash13(vec3(seed, 4.1, 9.3)));
	float u;
	float colw;
	vec3 du_dir;
	float period = 0.0;
	if (side > 0.5 && radius < 0.3) {
		// faccia esterna (o testa): colonne attorno al midollo
		float ncol = max(floor(TAU * radius / cw), 3.0);
		u = (ang / TAU + 0.5) * ncol + wn.x * 0.25 + drift;
		colw = TAU * r / ncol;
		du_dir = vec3(0.0, -d.y, d.x) / r;
		period = ncol;
	} else {
		// spacco o legnetto (raggio "infinito"): colonne lungo la faccia piana
		vec2 t = vec2(-n.z, n.y);
		float tl = length(t);
		t = tl > 0.2 ? t / tl : vec2(1.0, 0.0);
		u = dot(p.yz, t) / cw + wn.x * 0.25 + drift;
		colw = cw;
		du_dir = vec3(0.0, t);
	}
	float ci;
	float fu;
	float wu;
	wc_jit_cells(u, seed, period, ci, fu, wu);
	float hc = wc_hash13(vec3(ci, seed, 3.7));
	// blocchi lunghi da poco meno a poco più della larghezza della colonna
	float lt = cw * mix(0.75, 1.35, hc);
	// crepe trasversali un po' oblique, ogni colonna a modo suo
	float vrow = p.x / lt + hc * 7.0 + wn.y * 0.45 + (fu - 0.5) * (hc - 0.5) * 0.7;
	if (endf > 0.5) {
		// testa: qualche anello che si stacca al posto delle crepe trasversali
		lt = 0.013;
		vrow = r / lt + wn.y * 0.5;
	}
	float bi;
	float fv;
	float wv;
	wc_jit_cells(vrow, seed + ci * 0.37, 0.0, bi, fv, wv);
	bid = wc_hash13(vec3(ci, bi, seed + 5.0));
	float dl = min(fu, 1.0 - fu) * wu * colw;
	float dt = min(fv, 1.0 - fv) * wv * lt;
	float nu = fu < 0.5 ? ci : (period > 0.0 ? mod(ci + 1.0, period) : ci + 1.0);
	// crepa lungo la fibra a tratti di lunghezza variabile: l'apertura passa
	// morbida da un tratto all'altro, così una crepa che si chiude si assottiglia
	// fino a sparire invece di finire di colpo
	float lx = p.x / 0.03 + hc * 3.0 + wn.y * 0.8;
	float lk = floor(lx);
	float lf = smoothstep(0.15, 0.85, fract(lx));
	float seg_l0 = wc_hash13(vec3(nu, lk, seed + 1.0));
	float seg_l1 = wc_hash13(vec3(nu, lk + 1.0, seed + 1.0));
	float seg_l = mix(seg_l0, seg_l1, lf);
	float seg_t = wc_hash13(vec3(ci, fv < 0.5 ? bi : bi + 1.0, seed + 2.0));
	// lungo la fibra se ne apre solo una parte: le colonne restano unite a tratti
	// e i blocchi non diventano strisce lunghe quanto il ciocco
	float open_l = mix(clamp((crk * 0.62 - seg_l0) * 6.0, 0.0, 1.0), clamp((crk * 0.62 - seg_l1) * 6.0, 0.0, 1.0), lf);
	float open_t = clamp((crk * 0.95 - seg_t * 0.85 - 0.04) * 6.0, 0.0, 1.0);
	if (endf > 0.5) {
		open_t *= 0.35;
	}
	// semi-larghezze: sottili all'inizio (0,03-0,05 mm), col carbone profondo
	// fino a ~0,3 mm lungo la fibra e ~0,6 mm di traverso (crepe di 1-1,5 mm)
	float wl = 0.00003 + 0.0002 * crk * crk * (0.3 + seg_l);
	float wt = 0.00005 + 0.00045 * crk * crk * (0.3 + seg_t);
	// la crepa trasversale si assottiglia verso le estremità se lì non incontra
	// una crepa lungo la fibra aperta (niente T tronche)
	float tend = smoothstep(0.0, 0.35, min(fu, 1.0 - fu));
	wt *= mix(0.25 + 0.75 * tend, 1.0, open_l);
	// larghezza che cambia lungo la crepa e bordi frastagliati (in proporzione)
	float wv2 = 0.45 + 1.1 * wc_vnoise(p * vec3(70.0, 90.0, 90.0) + seed);
	float jag = (wc_vnoise(p * 900.0 + seed * 3.0) - 0.5);
	float hl = wl * open_l * wv2;
	float ht = wt * open_t * wv2;
	// crepa chiusa = nessun bordo (spinge via la distanza)
	e_l = dl - hl + (1.0 - open_l) * 0.012 + jag * (0.00006 + hl * 0.5);
	e_t = dt - ht + (1.0 - open_t) * 0.012 + jag * (0.00006 + ht * 0.5);
	g_l = du_dir * (fu < 0.5 ? 1.0 : -1.0);
	g_t = endf > 0.5 ? vec3(0.0, d.x, d.y) / r * (fv < 0.5 ? 1.0 : -1.0) : vec3(fv < 0.5 ? 1.0 : -1.0, 0.0, 0.0);
	if (e_l < e_t) {
		grad = g_l;
		hw = max(hl, 1e-6);
		return e_l;
	}
	grad = g_t;
	hw = max(ht, 1e-6);
	return e_t;
}

// Normale perturbata da un gradiente di rilievo (spazio locale): toglie la
// componente tangente del gradiente.
vec3 wc_bump(vec3 n, vec3 hgrad, float k) {
	vec3 t = hgrad - dot(hgrad, n) * n;
	return normalize(n - t * k);
}
