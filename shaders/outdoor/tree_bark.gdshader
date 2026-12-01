// Corteccia degli alberi del bosco: foto CC0 della specie (le stesse dei ciocchi
// del camino), UV di EZ-Tree (U attorno al ramo, V lungo il ramo, ~1 m per
// ripetizione). Il vento è lo stesso delle foglie (stesse formule), così rami e
// foglie si muovono insieme. Muschio sul lato nord e alla base.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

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

varying vec3 v_local;
varying vec3 v_wn;

void vertex() {
	float phase = INSTANCE_CUSTOM.y * 6.2831;
	vec3 origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	v_local = VERTEX;
	// i rami grossi si muovono meno delle foglie: niente tremolio
	VERTEX += wind_offset(VERTEX, origin, tree_height, phase, bend, branch * 0.6, 0.0);
	v_wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec2 uv = UV * uv_scale;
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
