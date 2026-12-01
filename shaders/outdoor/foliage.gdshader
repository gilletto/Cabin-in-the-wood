// Foglie degli alberi del bosco (carte con trasparenza "a ritaglio").
// - Colori d'autunno: la foto della foglia (verde, da EZ-Tree) dà forma, luminosità
//   e dettaglio; la tinta viene da una tavolozza per specie, diversa per albero
//   (INSTANCE_CUSTOM.x) e per zona della chioma, con un po' di verde rimasto.
// - Normali "a cupola": piegate verso l'esterno della chioma, così la chioma si
//   illumina come un volume morbido e non come migliaia di cartoncini.
// - Luce che passa attraverso le foglie in controluce (BACKLIGHT).
// - Vento (wind.gdshaderinc). Ogni albero: INSTANCE_CUSTOM.x caso, .y fase del vento.
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx, depth_prepass_alpha;

#include "res://shaders/outdoor/wind.gdshaderinc"

uniform sampler2D leaf_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float alpha_cut = 0.45;
uniform float leaf_lum = 0.33;          // luminanza media della foto (per non scurire)
uniform vec3 col_a : source_color = vec3(0.78, 0.42, 0.12);
uniform vec3 col_b : source_color = vec3(0.55, 0.27, 0.08);
uniform vec3 col_c : source_color = vec3(0.86, 0.66, 0.22);
uniform vec3 col_green : source_color = vec3(0.34, 0.4, 0.14);
uniform float green_amount = 0.15;      // quanto verde resta (0 = tutto autunno)
uniform float recolor = 1.0;            // 0 = colori della foto (abeti), 1 = tavolozza
uniform float tint_strength = 1.0;      // stile: 1 neutro, un filo più caldo nello stile caldo
uniform vec3 look_tint : source_color = vec3(1.0);
uniform vec3 crown_center = vec3(0.0, 12.0, 0.0);
uniform float dome_normals = 0.75;
uniform float tree_height = 20.0;
uniform float bend = 0.35;
uniform float branch = 0.12;
uniform float flutter = 0.025;
uniform vec3 backlight_color : source_color = vec3(0.55, 0.38, 0.12);

varying float v_var;
varying float v_zone;
varying float v_ao;

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

void vertex() {
	float rnd = INSTANCE_CUSTOM.x;
	float phase = INSTANCE_CUSTOM.y * 6.2831;
	vec3 origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec3 v = VERTEX;
	// normale a cupola (prima del vento)
	vec3 out_dir = normalize(v - crown_center + vec3(0.0, 0.001, 0.0));
	NORMAL = normalize(mix(NORMAL, out_dir, dome_normals));
	// le foglie all'interno della chioma sono più in ombra
	float r = length((v - crown_center) * vec3(1.0, 1.4, 1.0)) / max(tree_height * 0.4, 1.0);
	v_ao = clamp(0.55 + 0.6 * r, 0.55, 1.0);
	VERTEX += wind_offset(v, origin, tree_height, phase, bend, branch, flutter);
	VERTEX += shake_offset(v, tree_height, phase, INSTANCE_CUSTOM.w);
	v_var = rnd;
	v_zone = hash13(floor(v * 0.45) + vec3(rnd * 37.0));
}

void fragment() {
	vec4 tex = texture(leaf_tex, UV);
	if (tex.a < alpha_cut) {
		discard;
	}
	float lum = dot(tex.rgb, vec3(0.2126, 0.7152, 0.0722)) / max(leaf_lum, 0.05);
	// tavolozza: tre toni d'autunno, scelti per zona e per albero; un po' di verde
	float z = fract(v_zone + v_var * 0.61);
	vec3 pal = z < 0.45 ? mix(col_a, col_b, z / 0.45) : mix(col_b, col_c, (z - 0.45) / 0.55);
	pal = mix(pal, col_a, 0.35 * fract(v_var * 7.3));
	float g = step(1.0 - green_amount, fract(v_zone * 3.7 + v_var * 1.9));
	pal = mix(pal, col_green, g * 0.85);
	vec3 col = mix(tex.rgb, pal * clamp(lum, 0.35, 1.6), recolor);
	col *= mix(vec3(1.0), look_tint, tint_strength);
	ALBEDO = col * v_ao;
	ROUGHNESS = 0.78;
	SPECULAR = 0.3;
	BACKLIGHT = backlight_color * mix(1.0, lum, 0.5) * (0.6 + 0.4 * v_ao);
	AO = v_ao;
	AO_LIGHT_AFFECT = 0.3;
}
