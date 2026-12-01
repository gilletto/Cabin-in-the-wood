shader_type spatial;
// Raymarch del fuoco simulato: emissione di corpo nero dalla temperatura, assorbimento
// della fuliggine nella fiamma e del fumo, fumo grigio illuminato dal fuoco.
// Facce posteriori e niente depth test: funziona anche con la camera dentro il volume e
// fa l'occlusione a mano contro la profondità opaca (i ciocchi dentro la fiamma la coprono).
render_mode unshaded, cull_front, depth_test_disabled, depth_draw_never, blend_premul_alpha, shadows_disabled, fog_disabled;

uniform sampler3D sim_tex : filter_linear, repeat_disable; // r combustibile, g temperatura, b fumo, a prodotti
uniform sampler2D bb_lut : filter_linear, repeat_disable, hint_default_black; // temperatura -> corpo nero HDR
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform sampler3D occ_tex : filter_nearest, repeat_disable; // massimo per blocchi di 4^3 celle (salto del vuoto)
uniform sampler3D detail_tex : filter_linear, repeat_enable, hint_default_white;
uniform sampler2D blue_noise : filter_nearest, repeat_enable, hint_default_black; // 64×64 rumore blu (jitter)
uniform int steps = 80; // massimo di campioni per raggio
uniform float step_cells = 0.7; // passo nel fuoco, in celle
uniform float hot_step = 0.6; // dentro la fiamma (temperatura > 0.3) il passo si accorcia di questo fattore
uniform float lut_max_temp = 2.0;
uniform float emission_strength = 34.0;
uniform float fire_absorb = 1.5; // 1/m per unità di temperatura (fuliggine nella fiamma)
uniform float smoke_absorb = 8.0; // 1/m per unità di fumo
uniform vec3 smoke_color : source_color = vec3(0.16, 0.15, 0.14);
uniform float smoke_ambient = 0.25;
uniform vec3 glow_color : source_color = vec3(1.0, 0.42, 0.12);
uniform float smoke_glow = 0.0; // dal fuoco (light_hint), il fumo basso si accende d'arancio
uniform float detail_amount = 0.45; // increspatura dei bordi della fiamma
uniform float warp_cells = 0.9; // deformazione del campionamento, in celle (toglie l'aspetto a blocchi)
uniform float detail_scale = 5.0; // ripetizioni al metro del rumore di dettaglio
uniform float detail_rise = 0.9; // m/s: il dettaglio sale con le fiamme (più svelto in alto)
// 1/s: ogni quanto nasce un campo di dettaglio nuovo. Due campi indipendenti si sfumano
// (il tempo come quarta dimensione): la texture che sale non si ripete più ogni 0.2 s.
uniform float detail_evolve = 1.6;
uniform float blue_strength = 0.12;
uniform vec3 grid_size = vec3(36.0, 43.0, 20.0);
uniform vec3 occ_size = vec3(9.0, 11.0, 5.0);
uniform float top_fade = 0.14; // frazione dell'altezza in cui il fuoco svanisce prima del bordo
uniform vec3 box_size_m = vec3(0.84, 1.0, 0.46);
uniform float intensity = 1.0; // dissolvenza prima di dormire
// Strato spento vicino alle superfici (m): la fiamma sta staccata dal legno (il gas di
// pirolisi esce e la allontana) e le pareti la raffreddano. Senza, con celle da ~2 cm il
// guscio caldo attorno ai ciocchi li velava di una nebbia chiara.
uniform float quench_m = 0.035;

varying vec3 local_pos;

void vertex() {
	local_pos = VERTEX;
}

vec4 hash41(float n) {
	return fract(sin(vec4(n, n + 1.7, n + 3.1, n + 5.3) * vec4(127.1, 311.7, 74.7, 269.5)) * 43758.5453);
}

// Un campo di dettaglio nato in t_birth: posizione casuale nella tessera, velocità di salita
// casuale (±20%) e che cresce con la quota come in un pennacchio vero. Vive ~2 intervalli,
// quindi lo stiramento verticale resta piccolo e la stessa forma non torna mai.
vec4 detail_field(vec3 pm, float age, vec4 h) {
	float rise = detail_rise * (0.8 + 0.4 * h.w) * (0.8 + 0.4 * pm.y);
	vec3 c = (pm - vec3(0.0, rise * age, 0.0)) * detail_scale + h.xyz * 8.0;
	return texture(detail_tex, c) * 2.0 - 1.0;
}

vec2 box_hit(vec3 ro, vec3 rd) {
	vec3 inv = 1.0 / rd;
	vec3 t0 = (vec3(-0.5) - ro) * inv;
	vec3 t1 = (vec3(0.5) - ro) * inv;
	vec3 tmin = min(t0, t1);
	vec3 tmax = max(t0, t1);
	return vec2(max(max(tmin.x, tmin.y), tmin.z), min(min(tmax.x, tmax.y), tmax.z));
}

void fragment() {
	mat4 inv_model = inverse(MODEL_MATRIX);
	vec3 ro = (inv_model * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
	vec3 rd = normalize(local_pos - ro);
	vec2 th = box_hit(ro, rd);
	float t0 = max(th.x, 0.0);
	float t1 = th.y;

	// Profondità della scena -> distanza lungo il raggio (reversed-Z gestito da INV_PROJECTION_MATRIX).
	float depth = texture(depth_tex, SCREEN_UV).x;
	vec4 vpos = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	vpos.xyz /= vpos.w;
	vec3 scene_local = (inv_model * (INV_VIEW_MATRIX * vec4(vpos.xyz, 1.0))).xyz;
	float t_scene = dot(scene_local - ro, rd);
	bool hits_scene = t_scene < t1;
	t1 = min(t1, t_scene);
	if (t1 <= t0) {
		discard;
	}
	float m_per_t = length(rd * box_size_m); // metri per unità locale lungo il raggio

	// Celle cubiche: in unità locali una cella vale 1/N per asse -> passo di step_cells celle.
	float dt_local = step_cells / length(rd * grid_size);
	float ds = dt_local * length(rd * box_size_m); // metri per passo
	// Jitter fisso nello schermo (niente TAA nel progetto: un jitter animato sfarfallerebbe).
	// Rumore blu ripetuto ogni 64 pixel: niente reticolo (la sequenza R2 sui pixel lascia
	// un tratteggio diagonale) e niente grana sabbiosa del rumore bianco.
	float jitter = texelFetch(blue_noise, ivec2(FRAGCOORD.xy) & ivec2(63), 0).r;
	float tb = t0 + dt_local * jitter; // i passi restano sulla griglia tb + k*dt anche dopo i salti
	float t = tb;
	// Due campi di dettaglio sfumati con pesi cos/sin (varianza costante).
	float tau = TIME * detail_evolve;
	float dk = floor(tau);
	float df = tau - dk;
	float dfs = df * df * (3.0 - 2.0 * df);
	float w_a = cos(dfs * 1.5707963);
	float w_b = sin(dfs * 1.5707963);
	float age_a = (df + 1.0) / max(detail_evolve, 0.01); // il campo A è nato un intervallo prima
	float age_b = df / max(detail_evolve, 0.01);
	vec4 h_a = hash41(mod(dk, 997.0));
	vec4 h_b = hash41(mod(dk + 1.0, 997.0));
	vec3 blk = 4.0 / grid_size; // un blocco grossolano (4 celle) in unità locali
	vec3 inv_rd = 1.0 / (abs(rd) + 1e-6) * sign(rd + 1e-9);

	vec3 col = vec3(0.0);
	float trans = 1.0;
	vec3 last_blk = vec3(-1.0);
	for (int i = 0; i < steps + 60; i++) {
		if (t >= t1 || trans < 0.01) {
			break;
		}
		vec3 lp = ro + rd * t;
		// Salto del vuoto: si guarda la griglia grossolana solo entrando in un blocco nuovo;
		// blocco senza fuoco né fumo -> al primo passo dopo la sua uscita.
		vec3 bi = floor((lp + 0.5) / blk);
		if (any(notEqual(bi, last_blk))) {
			if (texture(occ_tex, (bi + 0.5) / occ_size).r < 0.003) {
				vec3 te = ((bi + step(0.0, rd)) * blk - 0.5 - ro) * inv_rd;
				float t_exit = min(te.x, min(te.y, te.z));
				t = max(tb + ceil((t_exit - tb) / dt_local) * dt_local, t + dt_local);
				continue;
			}
			last_blk = bi;
		}
		// Dettaglio sotto-cella che sale col fuoco: rgb deformano il punto di campionamento
		// (la griglia non si vede più a blocchi), a increspa la temperatura ai bordi della
		// fiamma, dove la curva di emissione è ripida -> lingue con bordi netti.
		vec4 dn = vec4(0.0);
		if (warp_cells + detail_amount > 0.0) {
			vec3 pm = (lp + 0.5) * box_size_m;
			dn = detail_field(pm, age_a, h_a) * w_a;
			if (w_b > 0.001) { // uniforme per tutto il frame: niente divergenza
				dn += detail_field(pm, age_b, h_b) * w_b;
			}
		}
		vec3 uvw = lp + 0.5 + dn.rgb * warp_cells / grid_size;
		vec4 s = texture(sim_tex, uvw);
		float fade = 1.0 - smoothstep(1.0 - top_fade, 1.0, uvw.y);
		float temp = max(s.g, 0.0) * fade;
		float smoke = max(s.b, 0.0) * fade;
		if (temp + smoke > 0.003) {
			float edge = 1.0 - smoothstep(0.7, 1.5, temp);
			temp *= max(0.0, 1.0 + detail_amount * edge * dn.a);
			smoke *= max(0.0, 1.0 + 0.6 * dn.a);

			float sigma = smoke * smoke_absorb + temp * fire_absorb;
			vec3 em = texture(bb_lut, vec2(clamp(temp / lut_max_temp, 0.0, 1.0), 0.5)).rgb * emission_strength;
			// Base blu (Nguyen 2002): gas ancora ricco di combustibile che si sta accendendo.
			float fuel = max(s.r, 0.0);
			// Solo uno strato sottile: gas ricco appena acceso, non tutto il combustibile tiepido.
			em += vec3(0.1, 0.25, 1.0) * blue_strength * smoothstep(0.3, 1.5, fuel)
					* smoothstep(0.38, 0.5, temp) * (1.0 - smoothstep(0.55, 0.75, temp));
			if (hits_scene) {
				float qd = (t1 - t) * m_per_t / quench_m;
				em *= smoothstep(0.0, 1.0, qd);
			}
			// Fumo: luce ambiente + bagliore del fuoco dal basso.
			float low = 1.0 - smoothstep(0.1, 0.8, uvw.y);
			em += smoke * smoke_color * (smoke_ambient + smoke_glow * glow_color * (0.35 + low));
			// L'ultimo tratto prima di un oggetto opaco vale solo per la parte davanti:
			// niente frangia granulosa lungo i bordi dei ciocchi.
			// nella fiamma (banda sottile) passi più corti: il gradino tra due campioni,
			// che il jitter trasforma in grana, si dimezza quasi
			float dti = dt_local * (temp > 0.3 ? hot_step : 1.0);
			float dss = ds * (dti / dt_local) * clamp((t1 - t) / dti, 0.0, 1.0);
			float a = exp(-sigma * dss);
			col += trans * em * ((sigma > 1e-4) ? (1.0 - a) / sigma : dss);
			trans *= a;
			t += dti;
		} else {
			t += 2.0 * dt_local; // aria pulita dentro un blocco occupato: passo doppio
		}
	}
	ALBEDO = col * intensity;
	ALPHA = (1.0 - trans) * intensity;
}
