// Venatura volumetrica del legno.
// Il colore non arriva da una texture "incollata": viene calcolato dalla
// posizione 3D del punto dentro il tronco (anelli attorno al midollo, fibre
// lungo l'asse X locale). Così ogni taglio, buco o scavo mostra la venatura giusta.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform vec2 pith_yz = vec2(0.0365, 0.0);   // dove passa il midollo (asse lungo X)
uniform float log_radius = 0.065;
uniform float bark_thickness = 0.0045;
uniform float sapwood_width = 0.014;
uniform float ring_density = 210.0;         // anelli per metro
uniform float ring_wobble = 0.0025;
uniform vec3 early_color : source_color = vec3(0.86, 0.71, 0.52);
uniform vec3 late_color : source_color = vec3(0.64, 0.44, 0.27);
uniform vec3 sap_color : source_color = vec3(0.92, 0.82, 0.65);
uniform vec3 bark_color : source_color = vec3(0.33, 0.25, 0.18);
uniform vec3 bark_dark : source_color = vec3(0.12, 0.09, 0.07);
uniform float fiber_strength = 0.12;
uniform float wood_roughness = 0.7;

// Corteccia fotografica (facoltativa, preset di look): texture CC0 avvolta
// attorno al tronco con una proiezione cilindrica (niente UV sul pezzo).
// Solo sulla superficie esterna della corteccia: le facce tagliate che
// attraversano lo strato di corteccia tengono l'anello procedurale.
// Con bark_tex_mix = 0 non si campiona niente: aspetto e costo di sempre.
uniform sampler2D bark_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
// normal map senza filtro anisotropo: sulla corteccia non si vede e costa banda
uniform sampler2D bark_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D bark_arm : filter_linear_mipmap, repeat_enable;
uniform float bark_tex_mix = 0.0;
uniform float bark_tile = 0.12;           // metri di corteccia per ogni ripetizione
uniform float bark_normal_strength = 1.0;  // 0 = la normal map non si legge nemmeno
uniform float bark_use_arm = 1.0;          // 0 = niente lettura AO/rugosità (qualità Bassa)
// correzione del colore della foto: desaturazione (0..1, che toglie anche il verde
// del muschio: il verde non supera più il rosso) e tinta che la moltiplica.
// I valori di default non cambiano niente.
uniform vec3 bark_tint : source_color = vec3(1.0);
uniform float bark_desat = 0.0;
// 0..1: legno più morbido e "disegnato" (meno fibre e macchie, anelli più
// tenui, colore chiaro un po' più caldo, corteccia più piatta). 0 = come sempre.
uniform float stylize = 0.0;

// I ritagli staccati usano lo stesso materiale: con questo spostamento
// la venatura resta continua con il pezzo da cui vengono.
instance uniform vec3 grain_offset = vec3(0.0);
// 0 sul cucchiaio campione: niente segni a matita
instance uniform float marks_on = 1.0;

// Sagoma guida come segni "a matita" sul legno (texture 3D: distanza dalla
// sagoma in voxel, + fuori, fino a ~10). Contorno grigio-grafite dove la
// superficie incontra la sagoma, curve di livello blu (quanto manca), e il
// rosso solo per l'errore: dove si è scavato dentro la sagoma.
uniform float guide_marks = 0.0;
uniform sampler3D guide_tex : filter_linear, repeat_disable;
uniform sampler2D guide_top : filter_linear, repeat_disable;  // sagoma vista dall'alto (x, z)
uniform sampler2D guide_side : filter_linear, repeat_disable; // profilo di lato (x, y)
uniform sampler2D guide_end : filter_linear, repeat_disable;  // sagoma vista di testa (y, z)
uniform vec3 guide_origin = vec3(0.0);
uniform vec3 guide_dims = vec3(1.0);
uniform float guide_voxel = 0.0015;
uniform float guide_over = 0.67; // tolleranza: il rosso comincia oltre questo (voxel, TOL_OVER in wood_piece.gd)
uniform vec3 pencil_color : source_color = vec3(0.27, 0.28, 0.30); // grigio grafite
uniform vec3 excess_color : source_color = vec3(0.86, 0.32, 0.22);
uniform vec3 iso_color : source_color = vec3(0.22, 0.36, 0.62);

varying vec3 v_pos;
varying vec3 v_nrm;

// Linea a matita larga circa 2 pixel dove il campo d passa per lo zero.
float pencil(float d) {
	return 1.0 - smoothstep(1.0, 2.2, abs(d) / max(fwidth(d), 1e-4));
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
	for (int k = 0; k < 4; k++) {
		s += a * vnoise(p);
		p = p * 2.07 + vec3(11.3, 5.7, 3.1);
		a *= 0.5;
	}
	return s;
}

void vertex() {
	v_pos = VERTEX + grain_offset;
	v_nrm = NORMAL;
}

void fragment() {
	vec3 p = v_pos;
	vec2 d = p.yz - pith_yz;
	float r = length(d);
	// anelli leggermente deformati: il tronco non è un cilindro perfetto
	float warp = fbm(vec3(p.x * 4.0, p.y * 28.0, p.z * 28.0)) - 0.5;
	float ring = fract((r + warp * ring_wobble * 4.0) * ring_density);
	float late = smoothstep(0.6, 0.9, ring) * (1.0 - smoothstep(0.95, 1.0, ring));
	// stile: anelli più tenui e legno chiaro un po' più caldo e luminoso
	float sty = clamp(stylize, 0.0, 1.0);
	late *= 1.0 - 0.45 * sty;
	vec3 early = mix(early_color, min(early_color * vec3(1.06, 1.02, 0.94) + vec3(0.03, 0.02, 0.0), vec3(1.0)), sty);
	vec3 col = mix(early, late_color, late);
	// fibre: rumore fine, allungato lungo la venatura (asse X)
	float fib = vnoise(vec3(p.x * 45.0, p.y * 650.0, p.z * 650.0));
	float fib2 = vnoise(vec3(p.x * 9.0, p.y * 160.0, p.z * 160.0));
	float detail = 1.0 - 0.7 * sty;
	col *= 1.0 - fiber_strength * detail * (fib - 0.5) - 0.1 * detail * (fib2 - 0.5);
	// macchie di colore su larga scala
	float blotch = 1.0 - 0.75 * sty;
	col *= 1.0 - 0.1 * blotch + 0.2 * blotch * fbm(p * 9.0 + vec3(3.0));
	// alburno più chiaro verso l'esterno
	float inner = log_radius - bark_thickness;
	float sap = smoothstep(inner - sapwood_width, inner - sapwood_width * 0.35, r);
	col = mix(col, sap_color * (0.96 + 0.08 * fib), sap * 0.55);
	// corteccia, con fessure allungate lungo il tronco (con lo stile, fessure
	// meno scure: corteccia più piatta)
	float bn = fbm(vec3(p.x * 14.0, p.y * 95.0, p.z * 95.0));
	float bark = smoothstep(inner - 0.0006, inner + 0.0006, r + (bn - 0.5) * 0.003);
	// con lo stile: placche chiare e piatte, fessure scure, strette e nette (due toni)
	vec3 bdark = mix(bark_dark, bark_color * 0.8, 0.3 * sty);
	vec3 bcol = mix(bdark, mix(bark_color, bark_color * vec3(1.25, 1.15, 1.0), sty),
			mix(smoothstep(0.3, 0.7, bn), smoothstep(0.37, 0.42, bn), sty));
	col = mix(col, bcol, bark);
	float rough = mix(wood_roughness - 0.12 * late, 0.95, bark);
	if (bark_tex_mix > 0.001) {
		// asse del tronco = X locale; d = (y, z) rispetto al midollo.
		// Angolo misurato dal basso (-Y): la cucitura dell'atan cade in alto,
		// dove il mezzo tronco non ha corteccia.
		vec3 radial = vec3(0.0, d.x, d.y) / max(r, 1e-5);
		vec3 n_geo = normalize(v_nrm);
		float facing = abs(dot(n_geo, radial));
		// solo la superficie esterna, non le facce tagliate; il rumore della
		// corteccia rompe un po' il bordo
		float w = bark * smoothstep(0.5, 0.85, facing + (bn - 0.5) * 0.25);
		w *= clamp(bark_tex_mix, 0.0, 1.0);
		float ang = atan(-d.y, -d.x);
		// numero intero di ripetizioni attorno al tronco: la cucitura dell'atan non
		// si vede su nessun pezzo (anche sui ciocchi con la corteccia tutta intorno)
		float k = max(floor(TAU * log_radius / bark_tile + 0.5), 1.0) / TAU;
		vec2 uv = vec2(ang * k, -p.x / bark_tile);
		// derivate calcolate a mano (continue anche sulla cucitura dell'atan)
		vec2 dd_x = dFdx(d);
		vec2 dd_y = dFdy(d);
		float r2 = max(r * r, 1e-10);
		vec2 g_x = vec2((d.x * dd_x.y - d.y * dd_x.x) / r2 * k, -dFdx(p.x) / bark_tile);
		vec2 g_y = vec2((d.x * dd_y.y - d.y * dd_y.x) / r2 * k, -dFdy(p.x) / bark_tile);
		vec3 t_alb = textureGrad(bark_albedo, uv, g_x, g_y).rgb;
		t_alb.g = mix(t_alb.g, min(t_alb.g, t_alb.r * 0.92), clamp(bark_desat * 2.0, 0.0, 1.0));
		t_alb = mix(vec3(dot(t_alb, vec3(0.2126, 0.7152, 0.0722))), t_alb, 1.0 - bark_desat) * bark_tint;
		col = mix(col, t_alb, w);
		if (bark_use_arm > 0.5) {
			vec3 t_arm = textureGrad(bark_arm, uv, g_x, g_y).rgb;
			rough = mix(rough, t_arm.g, w);
			AO = mix(1.0, t_arm.r, w);
			AO_LIGHT_AFFECT = 0.25 * w;
		}
		// base tangente in spazio oggetto: T = verso in cui cresce u (attorno al
		// tronco), B = verso l'alto dell'immagine (= -v = +X), N = normale della mesh
		// (solo dove c'è corteccia: sulle facce tagliate la base degenera)
		if (w > 0.001 && bark_normal_strength > 0.001) {
			vec2 t_nxy = textureGrad(bark_normal, uv, g_x, g_y).rg * 2.0 - 1.0;
			t_nxy *= bark_normal_strength;
			// la mappa (OpenGL) può arrivare compressa a due canali: ricostruisco z
			vec3 t_n = normalize(vec3(t_nxy, sqrt(max(1.0 - dot(t_nxy, t_nxy), 0.0))));
			vec3 tan_dir = vec3(0.0, -d.y, d.x) / max(r, 1e-5);
			vec3 T = tan_dir - n_geo * dot(tan_dir, n_geo);
			T /= max(length(T), 1e-4);
			vec3 B = cross(n_geo, T);
			if (dot(B, vec3(1.0, 0.0, 0.0)) < 0.0) {
				B = -B;
			}
			vec3 n_obj = normalize(T * t_n.x + B * t_n.y + n_geo * t_n.z);
			n_obj = normalize(mix(n_geo, n_obj, w));
			vec3 n_view = normalize(mat3(VIEW_MATRIX) * (mat3(MODEL_MATRIX) * n_obj));
			// stesso verso della normale interpolata (facce viste da dietro)
			NORMAL = dot(n_view, NORMAL) < 0.0 ? -n_view : n_view;
		}
	}
	float graphite = 0.0;
	if (guide_marks * marks_on > 0.5) {
		vec3 uvw = ((p - guide_origin) / guide_voxel + 0.5) / guide_dims;
		float g = texture(guide_tex, uvw).r;
		float top = texture(guide_top, uvw.xz).r;
		float side = texture(guide_side, uvw.xy).r;
		float endv = texture(guide_end, uvw.yz).r;
		vec3 n = normalize(v_nrm);
		// legno sicuramente da togliere (fuori dalla sagoma vista dall'alto o di
		// lato, a più di 3 mm dalla forma): non si segna, basta il contorno a
		// matita; serve solo a non riempirlo di curve di livello
		float waste = smoothstep(0.4, 1.2, max(max(top, side), endv)) * smoothstep(1.6, 2.6, g);
		// curve di livello: quanto manca alla forma, ogni 1,5 mm (più marcate ogni
		// 3 mm), come su una mappa. Scavando gli anelli si stringono e spariscono.
		float lv = g / 2.0;
		float iso = pencil((fract(g + 0.5) - 0.5) * 1.0) * 0.35;
		iso = max(iso, pencil((fract(lv + 0.5) - 0.5) * 2.0) * 0.7);
		iso *= smoothstep(0.6, 1.0, g) * (1.0 - smoothstep(8.0, 9.5, g)) * (1.0 - waste);
		col = mix(col, iso_color, iso);
		// errore, l'unico rosso: si è scavato dentro la sagoma
		// solo oltre la tolleranza (1 mm), pieno mezzo millimetro più in là
		float deep = 1.0 - smoothstep(-guide_over - 0.35, -guide_over, g);
		col = mix(col, excess_color * 0.8, deep * 0.6);
		// contorni a matita: sagoma dall'alto sulle facce sopra/sotto, profilo
		// sulle facce laterali, e la forma vera dove la superficie la incontra
		float line = pencil(top) * smoothstep(0.35, 0.6, abs(n.y));
		line = max(line, pencil(side) * smoothstep(0.35, 0.6, abs(n.z)));
		line = max(line, pencil(endv) * smoothstep(0.35, 0.6, abs(n.x)));
		line = max(line, pencil(g));
		// grafite sul legno: tratto un po' irregolare (la mina salta sulle fibre)
		line *= 0.6 + 0.4 * vnoise(vec3(p.x * 900.0, p.y * 2600.0, p.z * 2600.0));
		col = mix(col, pencil_color, line * 0.85);
		graphite = line;
	}
	ALBEDO = col;
	// la grafite è leggermente lucida rispetto al legno
	ROUGHNESS = mix(rough, 0.45, graphite * 0.6);
	SPECULAR = 0.4;
}
