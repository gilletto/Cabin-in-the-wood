// Tela di juta della sacca della legna. UV in metri (u lungo la circonferenza,
// v in altezza), così la trama ha la stessa scala ovunque. Trama a tela
// (sopra-sotto) con fili irregolari, peluria, sporco verso il fondo; le pieghe
// arrivano dal colore dei vertici (rosso = occlusione delle pieghe).
// L'interno della sacca è più scuro. "hover" accende un bordo caldo.
shader_type spatial;
render_mode cull_disabled, diffuse_lambert_wrap, specular_schlick_ggx;

uniform vec3 jute_light : source_color = vec3(0.62, 0.49, 0.32);
uniform vec3 jute_dark : source_color = vec3(0.40, 0.29, 0.17);
uniform vec3 dirt_color : source_color = vec3(0.22, 0.17, 0.12);
uniform float thread = 0.0055;   // passo della trama (m)
uniform float hover = 0.0;
uniform vec3 hover_color : source_color = vec3(1.0, 0.72, 0.38);

varying float v_fold;
varying float v_height;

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

// altezza della trama in (u, v) in unità di filo
float weave(vec2 q) {
	vec2 c = floor(q);
	vec2 f = fract(q);
	float over = mod(c.x + c.y, 2.0);
	// i fili non sono regolari: spessore che varia lungo il filo ("slub")
	float slub_u = 0.75 + 0.5 * vnoise2(vec2(c.y * 3.1, q.x * 0.35));
	float slub_v = 0.75 + 0.5 * vnoise2(vec2(c.x * 2.7, q.y * 0.35));
	float warp = sin(3.14159 * f.x) * slub_v;   // filo verticale
	float weft = sin(3.14159 * f.y) * slub_u;   // filo orizzontale
	return mix(weft, warp, over) * 0.8 + 0.2 * max(warp, weft);
}

void vertex() {
	v_fold = COLOR.r;
	v_height = UV2.y;
}

void fragment() {
	vec2 q = UV / thread;
	float h = weave(q);
	float e = 0.08;
	float hx = weave(q + vec2(e, 0.0));
	float hy = weave(q + vec2(0.0, e));
	vec2 g = vec2(hx - h, hy - h) / e;
	// normale perturbata nello spazio tangente approssimato con le derivate
	vec3 dpdx = dFdx(VERTEX);
	vec3 dpdy = dFdy(VERTEX);
	vec2 duvx = dFdx(UV);
	vec2 duvy = dFdy(UV);
	float det = duvx.x * duvy.y - duvx.y * duvy.x;
	vec3 T = normalize((dpdx * duvy.y - dpdy * duvx.y) * sign(det));
	vec3 B = normalize((dpdy * duvx.x - dpdx * duvy.x) * sign(det));
	vec3 N = normalize(NORMAL);
	float k = 0.22;
	vec3 nb = normalize(N - (g.x * T + g.y * B) * k);
	if (!FRONT_FACING) {
		nb = N;
	}
	NORMAL = nb;

	vec2 c = floor(q);
	float fiber = hash12(c * vec2(1.0, 0.0) + vec2(0.0, floor(q.y * 0.25)));
	float tone = vnoise2(UV * 9.0) * 0.6 + vnoise2(UV * 37.0) * 0.4;
	vec3 col = mix(jute_dark, jute_light, clamp(0.25 + 0.6 * h * (0.7 + 0.3 * fiber) + 0.3 * (tone - 0.5), 0.0, 1.0));
	// peluria: puntini chiari sparsi
	col += vec3(0.05, 0.04, 0.025) * step(0.93, hash12(floor(UV * 900.0)));
	// sporco e polvere di legno verso il fondo
	float dirt = (1.0 - smoothstep(0.0, 0.14, v_height)) * (0.6 + 0.4 * vnoise2(UV * 20.0));
	col = mix(col, dirt_color, dirt * 0.55);
	// pieghe
	float fold = clamp(v_fold, 0.0, 1.0);
	col *= 1.0 - 0.45 * fold;
	if (!FRONT_FACING) {
		col *= 0.28; // dentro la sacca
	}
	ALBEDO = col;
	ROUGHNESS = 0.93;
	SPECULAR = 0.2;
	AO = 1.0 - 0.6 * fold;
	AO_LIGHT_AFFECT = 0.5;
	// bordo caldo quando il cursore è sopra la sacca
	float rim = pow(1.0 - clamp(dot(nb, VIEW), 0.0, 1.0), 2.5);
	EMISSION = hover_color * hover * (0.012 + 0.16 * rim);
}
