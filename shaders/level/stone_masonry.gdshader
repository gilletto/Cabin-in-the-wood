// Muratura di pietre (basamento e comignolo della casetta, lastra della
// soglia): corsi irregolari di pietre squadrate a mano, malta arretrata,
// muschio in basso, fuliggine in cima al comignolo. Coordinate del mondo:
// funziona su qualunque parallelepipedo senza UV.
// Facoltative: foto di roccia (photo_albedo, photo_normal) per la grana.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform vec3 tint : source_color = vec3(1.0);
uniform vec3 stone_a : source_color = vec3(0.47, 0.45, 0.41);
uniform vec3 stone_b : source_color = vec3(0.40, 0.36, 0.31);
uniform vec3 stone_c : source_color = vec3(0.52, 0.46, 0.36);
uniform vec3 mortar : source_color = vec3(0.36, 0.34, 0.31);
uniform vec3 moss_color : source_color = vec3(0.22, 0.27, 0.12);
uniform float course = 0.2;
uniform float moss_amount = 0.6;
uniform float moss_top_y = 0.3;    // il muschio sale fino a qui
uniform float soot_top = 0.0;
uniform float soot_from_y = 5.2;
uniform sampler2D photo_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D photo_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float photo_mix = 1.0;
uniform float photo_avg = 0.42;

varying vec3 v_wp;
varying vec3 v_wn;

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
	v_wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 an = abs(v_wn);
	vec2 q; // (lungo il corso, su)
	if (an.y > 0.7) {
		q = v_wp.xz; // facce in alto: lastre
	} else if (an.x > an.z) {
		q = vec2(v_wp.z, v_wp.y);
	} else {
		q = vec2(v_wp.x, v_wp.y);
	}
	float row = floor(q.y / course);
	float fv = fract(q.y / course);
	float len = 0.28 + 0.26 * hash11(row * 5.1);
	float xs = (q.x + hash11(row * 1.3) * 2.0) / len;
	float cell = floor(xs);
	float fu = fract(xs);
	// distanza dal bordo della pietra in metri
	float du = min(fu, 1.0 - fu) * len;
	float dv = min(fv, 1.0 - fv) * course;
	float wob = (vnoise2(q * 18.0) - 0.5) * 0.018;
	float edge = min(du, dv) + wob;
	float is_mortar = 1.0 - smoothstep(0.006, 0.016, edge);
	float r1 = hash12(vec2(cell, row));
	float r2 = hash12(vec2(cell * 3.0 + 1.0, row + 5.0));
	vec3 col = r1 < 0.4 ? stone_a : (r1 < 0.75 ? stone_b : stone_c);
	col *= 0.82 + 0.3 * r2;
	if (photo_mix > 0.001) {
		vec2 tc = q * 0.9 + vec2(r1 * 7.0, r2 * 5.0);
		vec3 ph = texture(photo_albedo, tc).rgb;
		float l = dot(ph, vec3(0.2126, 0.7152, 0.0722)) / max(photo_avg, 0.05);
		col *= mix(1.0, clamp(l, 0.5, 1.6), photo_mix);
	}
	col *= tint;
	float bulge = smoothstep(0.0, 0.06, edge);
	vec3 mcol = mortar * (0.85 + 0.3 * vnoise2(q * 60.0));
	col = mix(col, mcol, is_mortar);
	// muschio: in basso e nelle fughe, chiazze
	float m = vnoise2(q * 2.5 + 3.0) * 0.7 + vnoise2(q * 11.0) * 0.3;
	float low = 1.0 - smoothstep(moss_top_y - 0.5, moss_top_y + 0.2, v_wp.y);
	float moss = smoothstep(0.55, 0.75, m + 0.25 * is_mortar) * low * moss_amount;
	moss = max(moss, smoothstep(0.7, 0.9, m) * smoothstep(0.6, 0.95, v_wn.y) * moss_amount);
	col = mix(col, moss_color * (0.75 + 0.5 * vnoise2(q * 50.0)), moss * 0.85);
	// fuliggine in cima al comignolo
	float soot = smoothstep(soot_from_y, soot_from_y + 0.9, v_wp.y) * soot_top;
	col *= 1.0 - 0.75 * soot * (0.7 + 0.3 * vnoise2(q * 6.0));
	float h = bulge * 0.012 + (vnoise2(q * 30.0) - 0.5) * 0.004 * (1.0 - is_mortar) - is_mortar * 0.006;
	ALBEDO = col;
	ROUGHNESS = mix(0.8, 0.95, max(is_mortar, moss));
	NORMAL = bump_normal(VERTEX, NORMAL, h, 1.0);
}
