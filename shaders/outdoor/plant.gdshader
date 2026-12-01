// Piante basse del bosco (felci, erba, cespugli, ortiche: modelli Poly Haven).
// Prende le texture del materiale originale del modello; trasparenza "a ritaglio"
// (più leggera della trasparenza vera sulla scheda integrata), un filo di vento,
// tinta d'autunno per pianta (INSTANCE_CUSTOM.x) e luce in controluce.
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

#include "res://shaders/outdoor/wind.gdshaderinc"

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float has_normal = 1.0;
uniform vec4 albedo_color : source_color = vec4(1.0);
uniform float alpha_cut = 0.4;
uniform float roughness = 0.85;
uniform vec3 autumn : source_color = vec3(0.72, 0.45, 0.16);
uniform float autumn_amount = 0.5;   // media; ogni pianta varia attorno a questo
uniform float plant_height = 0.5;
uniform float bend = 0.08;
uniform vec3 look_tint : source_color = vec3(1.0);
uniform vec3 backlight_color : source_color = vec3(0.35, 0.28, 0.12);

varying float v_var;

void vertex() {
	vec3 origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float phase = INSTANCE_CUSTOM.y * 6.2831;
	VERTEX += wind_offset(VERTEX, origin, plant_height, phase, bend, bend * 0.5, 0.004);
	v_var = INSTANCE_CUSTOM.x;
}

void fragment() {
	vec4 tex = texture(albedo_tex, UV) * albedo_color;
	if (tex.a < alpha_cut) {
		discard;
	}
	float l = dot(tex.rgb, vec3(0.2126, 0.7152, 0.0722));
	float a = clamp(autumn_amount + (v_var - 0.5) * 0.8, 0.0, 1.0);
	vec3 col = mix(tex.rgb, autumn * l * 2.2, a);
	ALBEDO = col * look_tint;
	ROUGHNESS = roughness;
	if (has_normal > 0.5) {
		NORMAL_MAP = texture(normal_tex, UV).rgb;
	}
	BACKLIGHT = backlight_color * (0.5 + l);
}
