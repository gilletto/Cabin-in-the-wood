// Pezzi di brace del letto sotto la griglia (MultiMesh di ember_bed.gd).
// Carbone di legna: nero satinato, spaccato a cubetti lungo la fibra, crepe
// che pulsano rosso cupo → arancio col calore, crosta di cenere grigia.
// Per istanza (MultiMesh use_custom_data): INSTANCE_CUSTOM.r = calore 0..1
// (0 = freddo, 1 ≈ 950 °C), .g = cenere 0..1, .b = seme casuale.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://shaders/fire/wood_common.gdshaderinc"

uniform float emission_strength = 1.0;
uniform float cell_size = 0.012;          // cubetti di ~12 mm
uniform vec3 ash_color : source_color = vec3(0.38, 0.37, 0.35);
// per usarlo su una mesh singola (non MultiMesh): >= 0 forza calore/cenere
uniform float heat_override = -1.0;
uniform float ash_override = -1.0;

varying vec3 v_pos;
varying vec3 v_nrm;
varying vec3 v_custom;
varying float v_up; // componente verticale della normale nel mondo

void vertex() {
	v_custom = INSTANCE_CUSTOM.rgb;
	// in metri anche se la mesh del pezzo è unitaria e scalata per istanza
	// (MODEL_MATRIX comprende la trasformazione dell'istanza)
	float sc = length(MODEL_MATRIX[0].xyz);
	v_pos = VERTEX * sc + vec3(13.1, 7.7, 3.3) * v_custom.b;
	v_nrm = NORMAL;
	v_up = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz).y;
}

void fragment() {
	float heat = heat_override >= 0.0 ? heat_override : v_custom.r;
	float ash = ash_override >= 0.0 ? ash_override : v_custom.g;
	float sd = v_custom.b;
	vec3 p = v_pos;
	vec3 n = normalize(v_nrm);
	float px = max(length(fwidth(p)), 1e-5);

	// cubetti del carbone (un po' allungati: la fibra si vede ancora)
	vec3 S = vec3(0.8, 1.0, 1.0) / cell_size;
	vec3 g;
	float cell;
	float e = wc_voronoi(p * S, g, cell);
	float aa = px * S.y;
	float w = 0.01 + 0.015 * heat;
	float crack = 1.0 - smoothstep(w, w + aa + 0.03, e);
	float tb = clamp((e - w) / 0.25, 0.0, 1.0);
	float hb = tb * tb * (3.0 - 2.0 * tb);
	vec3 hgrad = 0.0012 * (6.0 * tb * (1.0 - tb) / 0.25) * g * S * (1.0 - smoothstep(0.3, 0.7, aa));
	float fib = wc_vnoise(p * vec3(60.0, 600.0, 600.0));
	vec3 col = vec3(0.032, 0.029, 0.027) * (0.7 + 0.6 * fib) * (0.8 + 0.4 * cell);
	col = mix(col, vec3(0.006), crack);
	float rough = mix(0.5, 1.0, crack);

	// bagliore: respira lento, ogni pezzo e ogni cubetto col suo ritmo
	vec3 emis = vec3(0.0);
	if (heat > 0.003) {
		float t = 450.0 + 500.0 * heat;
		float breath = sin(TIME * (0.35 + 0.5 * sd + 0.4 * cell) + sd * 50.0 + cell * 20.0);
		float air = wc_vnoise(p * 70.0 + vec3(0.0, TIME * 0.4, TIME * 0.15));
		float pulse = smoothstep(0.82, 1.0, wc_vnoise(vec3(sd * 31.0, TIME * 0.3, cell * 5.0)));
		float te = t + 45.0 * breath + 110.0 * (air - 0.5) + 90.0 * pulse;
		te *= smoothstep(0.0, 0.05, heat);
		// le facce in basso (verso il letto) sono più calde di quelle in alto
		te -= 40.0 * v_up;
		// arancio vivo, non bianco: oltre ~1050 °C il tono andrebbe al bianco
		te = min(te, 1050.0);
		float spot = wc_vnoise(p * 140.0 + vec3(TIME * 0.2, -TIME * 0.5, sd * 9.0));
		float t_crack = te + 35.0;
		float spot2 = wc_vnoise(p * 60.0 + vec3(-TIME * 0.15, TIME * 0.1, sd * 5.0));
		// (niente legame col rilievo: i dorsi non devono fare un guscio di tartaruga)
		float t_top = te - 60.0 + 200.0 * (spot - 0.5) + 160.0 * (spot2 - 0.5) + 60.0 * (cell - 0.5);
		emis = wc_ember_emission(t_crack) * crack + wc_ember_emission(t_top) * (1.0 - crack);
		rough = mix(rough, 1.0, heat);
	}

	// crosta di cenere: prima sulle facce rivolte in alto e sui dorsi
	// a chiazze larghe (non per cubetto: niente guscio di tartaruga).
	// La brace viva la perde (il tiraggio la soffia via, il pezzo si ritira
	// e la crepa) o la lascia trasparire: la crosta spessa è delle braci che muoiono.
	float an = wc_fbm2(p * 90.0 + sd * 9.0);
	float a = ash + (an - 0.5) * 0.5 + 0.08 * v_up - 0.15 * crack;
	float am = smoothstep(0.4, 0.75, a) * smoothstep(0.0, 0.1, ash);
	am *= 1.0 - 0.6 * smoothstep(0.5, 0.9, heat);
	col = mix(col, ash_color * (0.6 + 0.5 * wc_vnoise(p * 900.0)), am);
	rough = mix(rough, 1.0, am);
	// velo sottile: il bagliore passa ancora, rosato
	emis *= mix(1.0, 0.2, am);
	hgrad *= 1.0 - 0.7 * am;

	vec3 nl = wc_bump(n, hgrad, 1.0);
	NORMAL = normalize((VIEW_MATRIX * (MODEL_MATRIX * vec4(nl, 0.0))).xyz);
	ALBEDO = col;
	ROUGHNESS = rough;
	SPECULAR = 0.4;
	EMISSION = emis * emission_strength;
}
