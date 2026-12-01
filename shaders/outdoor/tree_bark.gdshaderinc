// Corpo comune degli shader della corteccia (tree_bark e tree_bark_clip).
// Nella parte bassa del tronco (fino a ~3 m) la corteccia usa una proiezione
// cilindrica attorno all'asse del modello, la stessa della fascia SDF degli alberi
// da abbattere (felling_wood.gdshader): quando un albero passa dal bosco
// all'ascia, il tronco non cambia aspetto. Più in alto e sui rami: le UV di EZ-Tree.
#include "res://shaders/outdoor/wind.gdshaderinc"

uniform sampler2D bark_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D bark_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D bark_arm : filter_linear_mipmap, repeat_enable;
uniform vec2 uv_scale = vec2(1.0, 1.0);
uniform vec3 tint : source_color = vec3(1.0);
uniform float desaturate = 0.0;
uniform float normal_strength = 1.0;
uniform float use_arm = 1.0;
uniform vec3 moss_color : source_color = vec3(0.24, 0.29, 0.12);
uniform float moss_amount = 0.6;
uniform float tree_height = 20.0;
uniform float bend = 0.35;
uniform float branch = 0.12;
uniform float cyl_until = 3.0;   // metri veri: fin qui la proiezione cilindrica
uniform float cyl_fade = 0.6;
uniform float cyl_tile = 0.6;    // metri di corteccia per ripetizione (come la fascia SDF)
// l'albero che si sta abbattendo: sotto questa quota il tronco lo disegna la fascia SDF
uniform float clip_below = -100.0;

varying vec3 v_local;
varying vec3 v_wn;
varying float v_scale;

void vertex() {
	float phase = INSTANCE_CUSTOM.y * 6.2831;
	vec3 origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	v_local = VERTEX;
	v_scale = length(MODEL_MATRIX[1].xyz);
	// i rami grossi si muovono meno delle foglie: niente tremolio
	VERTEX += wind_offset(VERTEX, origin, tree_height, phase, bend, branch * 0.6, 0.0);
	v_wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
#ifdef CLIP_BELOW
	if (v_local.y < clip_below) {
		discard;
	}
#endif
	vec2 uv = UV * uv_scale;
	vec3 pm = v_local * v_scale; // metri veri, sistema dell'albero
	if (pm.y < cyl_until) {
		float r = length(pm.xz);
		vec2 cuv = vec2(atan(pm.z, pm.x) * r / cyl_tile, pm.y / cyl_tile);
		// sui rami (lontano dall'asse) e oltre cyl_until le UV del modello
		float k = smoothstep(cyl_until - cyl_fade, cyl_until, pm.y) + smoothstep(0.45, 0.6, r);
		uv = mix(cuv, uv, clamp(k, 0.0, 1.0));
	}
	vec3 c = texture(bark_albedo, uv).rgb;
	float l = dot(c, vec3(0.2126, 0.7152, 0.0722));
	c = mix(c, vec3(l), desaturate) * tint;
	// muschio: lato nord (z negativo) e primi decimetri del tronco
	float north = smoothstep(0.1, 0.8, -v_wn.z) * smoothstep(6.0, 0.5, v_local.y);
	float base = smoothstep(0.9, 0.0, v_local.y);
	float moss = clamp(max(north, base) * moss_amount * smoothstep(0.35, 0.6, texture(bark_albedo, uv * 0.37).g + l * 0.3), 0.0, 1.0);
	c = mix(c, moss_color * (0.7 + 0.6 * l), moss);
	ALBEDO = c;
	vec3 arm = mix(vec3(1.0, 0.85, 0.0), texture(bark_arm, uv).rgb, use_arm);
	AO = arm.r;
	ROUGHNESS = mix(arm.g, 0.95, moss);
	NORMAL_MAP = texture(bark_normal, uv).rgb;
	NORMAL_MAP_DEPTH = normal_strength;
}
