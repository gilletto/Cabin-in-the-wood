// Acqua del torrente: corpo comune dei tre shader (stream_water_low/mid/high).
// La mesh (forest_scatter.gd) è un nastro lungo l'alveo con 9 vertici di traverso:
//   UV = metri (x di traverso, y lungo la corrente, verso valle)
//   COLOR.r = profondità dell'acqua / 0.6 m (0 = riva asciutta)
//   COLOR.g = schiuma (guado, rapide, rive)    COLOR.b = velocità (dalla pendenza)
// Le increspature scorrono con la corrente senza stirarsi: due campionamenti
// sfasati di mezzo periodo, con pesi a triangolo ("flow map" a due fasi).
//   WATER_MID  : rifrazione del fondo (copia dello schermo) e assorbimento vero
//   WATER_HIGH : in più rifrazione sfocata, caustiche sul fondo, più dettaglio
// Senza le due definizioni (Bassa) non si legge né lo schermo né la profondità.

uniform sampler2D ripple_a : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D ripple_b : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D foam_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 shallow_col : source_color = vec3(0.15, 0.12, 0.065); // acqua bassa: ambra scura (tannini d'autunno)
uniform vec3 deep_col : source_color = vec3(0.035, 0.035, 0.02);
uniform vec3 foam_col : source_color = vec3(0.86, 0.85, 0.8);
uniform float flow_speed = 0.55;     // m/s nel filone
uniform float ripple_scale = 0.5;    // ripetizioni per metro
uniform float ripple_strength = 0.65;
uniform float foam_amount = 1.0;
uniform vec3 look_tint : source_color = vec3(1.0);
// Il riflesso del bosco (lineare, già "illuminato"): forest_scatter.gd lo cambia con l'ora.
uniform vec3 canopy_col = vec3(0.32, 0.15, 0.05);
uniform float canopy_top = 0.45; // seno dell'altezza a cui finiscono le chiome nel riflesso
uniform float reflect_min = 0.12; // riflesso guardando giù dritti
#ifdef WATER_HIGH
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap; // con le mipmap: fondo sfocato
#elif defined(WATER_MID)
uniform sampler2D screen_tex : hint_screen_texture, filter_linear;        // senza: costa meno
#endif
#if defined(WATER_MID) || defined(WATER_HIGH)
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform vec3 absorb = vec3(0.7, 1.1, 1.9);   // per metro: il blu se ne va prima (acqua ambrata)
uniform float refraction = 0.012;
#endif
#ifdef WATER_HIGH
uniform sampler2D caustic_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 caustic_col : source_color = vec3(1.0, 0.86, 0.6);
uniform float caustic_strength = 1.4;
#endif

varying vec4 v_data;

void vertex() {
	v_data = COLOR;
}

// Due fasi dello scorrimento: pesi e spostamenti (in metri) delle due letture.
void flow_phases(float spd, float period, out vec2 off0, out vec2 off1, out float w0) {
	float t = TIME / period;
	float p0 = fract(t);
	float p1 = fract(t + 0.5);
	w0 = 1.0 - abs(1.0 - 2.0 * p0);
	vec2 v = vec2(0.0, spd * flow_speed * period);
	off0 = v * p0;
	off1 = v * p1;
}

vec3 unpack_n(vec4 c) {
	return c.rgb * 2.0 - 1.0;
}

// Normale delle increspature (spazio tangente), che scorre verso valle (+V).
vec3 ripple_normal(vec2 uv, float spd) {
	vec2 o0;
	vec2 o1;
	float w0;
	flow_phases(spd, 2.2, o0, o1, w0);
	vec2 a = uv * ripple_scale;
	vec3 n = unpack_n(texture(ripple_a, a - o0 * ripple_scale)) * w0
		+ unpack_n(texture(ripple_a, a - o1 * ripple_scale + vec2(0.37, 0.61))) * (1.0 - w0);
#if defined(WATER_MID) || defined(WATER_HIGH)
	// increspature fini, più veloci (dove l'acqua corre si "rompono" di più)
	vec2 b = uv * ripple_scale * 2.7;
	flow_phases(spd * 1.4, 1.3, o0, o1, w0);
	vec3 m = unpack_n(texture(ripple_b, b - o0 * ripple_scale * 2.7)) * w0
		+ unpack_n(texture(ripple_b, b - o1 * ripple_scale * 2.7 + vec2(0.13, 0.29))) * (1.0 - w0);
	n = vec3(n.xy + m.xy * (0.5 + 0.6 * spd), n.z * m.z); // somma "UDN"
#endif
	return normalize(n);
}

// Riflesso. Il motore riflette solo il cielo, ovunque: sul torrente in mezzo al
// bosco il raggio riflesso basso incontra tronchi e chiome, scuri e caldi. Quindi:
// cielo vero (SPECULAR) solo dove il raggio sale oltre le chiome, a chiazze come
// fra le foglie; sotto, il colore del bosco in EMISSION. fres = quanto riflette.
void water_reflection(vec3 n_ts, float nm_depth, vec3 N, vec3 T, vec3 B, vec3 V, mat4 inv_view,
		out float spec, out vec3 forest, out float fres) {
	vec3 pn = normalize(N + (T * n_ts.x + B * n_ts.y) * nm_depth * 0.5);
	float nv = clamp(dot(pn, V), 0.0, 1.0);
	// più riflettente del vero (0,02): senza rifrazione è il riflesso che fa "acqua"
	fres = reflect_min + (1.0 - reflect_min) * pow(1.0 - nv, 4.0);
	vec3 r = (inv_view * vec4(reflect(-V, pn), 0.0)).xyz;
	float gaps = texture(foam_tex, r.xz / max(r.y, 0.15) * 0.08).r;
	float sky = smoothstep(canopy_top * 0.35, canopy_top * 1.4, r.y + (gaps - 0.5) * 0.35);
	spec = 0.42 * mix(0.3, 1.0, sky);
	// appena sopra l'orizzonte tronchi e terra (scuri), più su le chiome (chiare)
	float leaves = smoothstep(0.03, 0.3, r.y);
	forest = canopy_col * fres * (1.0 - sky) * mix(0.25, 1.0, leaves) * (0.6 + 0.8 * gaps);
}

// Schiuma: la maschera della mesh, sfrangiata da un rumore che scorre.
float foam_at(vec2 uv, float spd, float mask) {
	if (mask < 0.01) {
		return 0.0;
	}
	vec2 o0;
	vec2 o1;
	float w0;
	flow_phases(spd, 1.6, o0, o1, w0);
	float f = texture(foam_tex, uv * 1.7 - o0 * 1.7).r * w0 + texture(foam_tex, uv * 1.7 - o1 * 1.7 + vec2(0.5)).r * (1.0 - w0);
	// solo le creste del rumore: fiocchi e strisce, mai una coperta bianca
	return smoothstep(1.0 - mask * 0.55, 1.0 - mask * 0.3, f) * foam_amount;
}
