// Scandole di legno del tetto della casetta: file sovrapposte di tavolette
// spaccate a mano, legno di larice ingrigito, muschio verso la gronda (di più
// sulla falda nord), qualche foglia d'autunno caduta dagli alberi.
// La mesh (cabin_exterior.gd) dà UV in metri: x lungo il colmo, y dal colmo
// verso la gronda. UV2.x: 0 falda nord, 1 falda sud.
// Facoltativa: una foto di legno (photo_wood) per la grana delle tavolette.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform vec3 wood_a : source_color = vec3(0.40, 0.35, 0.29);
uniform vec3 wood_b : source_color = vec3(0.30, 0.26, 0.22);
uniform vec3 grey : source_color = vec3(0.47, 0.45, 0.42);
uniform vec3 moss_color : source_color = vec3(0.24, 0.29, 0.13);
uniform vec3 leaf_a : source_color = vec3(0.62, 0.31, 0.08);
uniform vec3 leaf_b : source_color = vec3(0.47, 0.28, 0.12);
uniform float exposure = 0.17;  // metri di scandola in vista per fila
uniform float width = 0.19;     // larghezza media di una scandola
uniform float moss_amount = 1.0;
uniform float leaves_amount = 1.0;
uniform sampler2D photo_wood : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float photo_mix = 0.0;
uniform float photo_avg = 0.4;  // luminanza media della foto (per non scurire)

varying vec2 v_uv;
varying float v_side;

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

float fbm(vec2 p) {
	float a = 0.5;
	float s = 0.0;
	for (int i = 0; i < 4; i++) {
		s += a * vnoise2(p);
		p *= 2.03;
		a *= 0.5;
	}
	return s;
}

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
	v_side = UV2.x;
}

void fragment() {
	float row = floor(v_uv.y / exposure);
	float fv = fract(v_uv.y / exposure); // 0 = sotto la fila di sopra, 1 = bordo in basso
	// ogni fila sfalsata, scandole di larghezza diversa (cella irregolare)
	float x = v_uv.x + hash11(row * 1.7) * 3.0;
	float cell = floor(x / width);
	float jitter = (hash11(cell * 3.1 + row * 7.7) - 0.5) * 0.45;
	float xs = x / width - jitter;
	cell = floor(xs);
	float fu = fract(xs);
	float r1 = hash12(vec2(cell, row));
	float r2 = hash12(vec2(cell + 11.0, row * 3.0));
	// fessure tra le scandole e ombra del bordo della fila di sopra
	float gap = 1.0 - smoothstep(0.0, 0.035, min(fu, 1.0 - fu));
	float shadow = 1.0 - smoothstep(0.0, 0.28, fv);
	// legno: fibra lungo la falda, crepe da spacco
	float grain = vnoise2(vec2(xs * 24.0 + r1 * 7.0, v_uv.y * 2.2));
	float split = smoothstep(0.82, 0.97, vnoise2(vec2(xs * 9.0 + r2 * 13.0, v_uv.y * 0.9)));
	vec3 col = mix(wood_a, wood_b, r1);
	col = mix(col, grey, 0.35 + 0.45 * r2);
	col *= 0.86 + 0.24 * grain;
	if (photo_mix > 0.001) {
		vec3 ph = texture(photo_wood, vec2(fu * width * 1.3 + r1 * 3.0, v_uv.y * 0.6 + r2 * 5.0)).rgb;
		float l = dot(ph, vec3(0.2126, 0.7152, 0.0722)) / max(photo_avg, 0.05);
		col *= mix(1.0, clamp(l, 0.55, 1.5), photo_mix);
	}
	// il bordo in basso di ogni scandola è più scuro e un po' consumato
	col *= 1.0 - 0.18 * smoothstep(0.75, 1.0, fv);
	col *= 1.0 - 0.55 * shadow;
	col = mix(col, col * 0.2, max(gap, split * 0.8));
	// muschio: chiazze verso la gronda, di più a nord
	float eave = smoothstep(1.0, 4.0, v_uv.y);
	float m = fbm(v_uv * 1.6 + vec2(v_side * 17.0, 0.0));
	float moss = smoothstep(0.62 - 0.22 * eave * (1.0 - 0.6 * v_side), 0.78, m + 0.08 * fbm(v_uv * 14.0)) * moss_amount;
	moss *= 1.0 - 0.6 * gap;
	vec3 mc = moss_color * (0.7 + 0.6 * vnoise2(v_uv * 40.0));
	col = mix(col, mc, moss * 0.85);
	// foglie cadute: macchie ellittiche rade, arancio e marroni
	float leaf = 0.0;
	vec3 lc = leaf_a;
	vec2 g = v_uv * 3.2;
	vec2 lcell = floor(g);
	float lh = hash12(lcell);
	if (lh > 0.72) {
		vec2 c = lcell + vec2(hash12(lcell + 3.0), hash12(lcell + 7.0));
		float a = hash12(lcell + 9.0) * 6.28;
		vec2 d = g - c;
		d = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a))) * d;
		float e = length(d * vec2(1.0, 1.9)) / (0.13 + 0.08 * hash12(lcell + 5.0));
		leaf = (1.0 - smoothstep(0.8, 1.0, e)) * leaves_amount;
		lc = mix(leaf_a, leaf_b, hash12(lcell + 1.0)) * (0.8 + 0.3 * vnoise2(g * 30.0));
	}
	col = mix(col, lc, leaf);
	float h = fv * 0.012 - gap * 0.006 - split * 0.003 + grain * 0.0012 + moss * 0.004 + leaf * 0.002;
	ALBEDO = col;
	ROUGHNESS = mix(0.86, 0.95, moss);
	NORMAL = bump_normal(VERTEX, NORMAL, h, 1.0);
}
