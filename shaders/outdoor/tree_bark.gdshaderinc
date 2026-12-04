// Common body of the bark shaders (tree_bark and tree_bark_clip).
// In the lower part of the trunk (up to ~3 m) the bark uses a cylindrical
// projection around the trunk's centre line, the same as the SDF band of the trees
// to fell (felling_wood.gdshader, bark_cyl.gdshaderinc): when a tree
// goes from the forest to the axe, the trunk does not change its look. Higher up and on
// the branches: the EZ-Tree UVs.
#include "res://shaders/outdoor/wind.gdshaderinc"
#include "res://shaders/outdoor/bark_cyl.gdshaderinc"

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
uniform float cyl_until = 3.0;   // real metres: the cylindrical projection goes up to here
uniform float cyl_fade = 0.6;
uniform float cyl_tile = 0.6;    // metres of bark per repetition (like the SDF band)
// the tree being felled: between clip_below and clip_above the trunk is drawn by the SDF band
uniform float clip_below = -100.0;
uniform float clip_above = 1000.0;
// where north is in the mesh's own system (w = 1: use it). The felled tree
// (felling_tree.gd) sets it, so the moss stays on its side of the bark while the trunk
// falls and lies down, instead of following the world's north across the bark.
instance uniform vec4 moss_north = vec4(0.0);

varying vec3 v_local;
varying vec3 v_wn;
varying vec3 v_ln;
varying float v_scale;

void vertex() {
	float phase = INSTANCE_CUSTOM.y * 6.2831;
	vec3 origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	v_local = VERTEX;
	v_scale = length(MODEL_MATRIX[1].xyz);
	// the thick branches move less than the leaves: no flutter
	VERTEX += wind_offset(VERTEX, origin, tree_height, phase, bend, branch * 0.6, 0.0)
		+ shake_offset(v_local, tree_height, phase, INSTANCE_CUSTOM.w);
	v_wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_ln = NORMAL;
	// in the lower part (cylindrical projection) the tangent turns around the axis,
	// as in the SDF band: the bark relief catches the light in the same way
	vec3 pm = bark_on_axis(v_local * v_scale, v_scale);
	float rr = length(pm.xz);
	if (pm.y < cyl_until - cyl_fade * 0.5 && rr < 0.5) {
		vec2 rd = pm.xz / max(rr, 1e-4);
		TANGENT = normalize(vec3(-rd.y, 0.0, rd.x));
		BINORMAL = vec3(0.0, 1.0, 0.0);
	}
}

void fragment() {
	vec3 pm = v_local * v_scale; // real metres, tree's system
#ifdef CLIP_BELOW
	// in real metres: the same material works for trees of different scale
	if (pm.y < clip_below || pm.y > clip_above) {
		discard;
	}
#endif
	// the projection turns around the trunk's real centre line (leaning trunks)
	pm = bark_on_axis(pm, v_scale);
	// how much the model's UVs rule (on the branches, away from the axis, and high up)
	float k = 1.0;
	if (pm.y < cyl_until) {
		k = clamp(smoothstep(cyl_until - cyl_fade, cyl_until, pm.y) + smoothstep(0.45, 0.6, length(pm.xz)), 0.0, 1.0);
	}
	vec3 c = vec3(0.0);
	vec3 arm = vec3(0.0);
	vec3 nm = vec3(0.0);
	float g37 = 0.0;
	if (k < 0.999) {
		vec2 ua;
		vec2 ub;
		float wb;
		bark_cyl_uv(pm, cyl_tile, ua, ub, wb);
		float wc = 1.0 - k;
		c += BARK_CYL(bark_albedo, ua, ub, wb).rgb * wc;
		arm += BARK_CYL(bark_arm, ua, ub, wb).rgb * wc;
		nm += BARK_CYL(bark_normal, ua, ub, wb).rgb * wc;
		g37 += BARK_CYL(bark_albedo, ua * 0.37, ub * 0.37, wb).g * wc;
	}
	if (k > 0.001) {
		vec2 uv = UV * uv_scale;
		c += texture(bark_albedo, uv).rgb * k;
		arm += texture(bark_arm, uv).rgb * k;
		nm += texture(bark_normal, uv).rgb * k;
		g37 += texture(bark_albedo, uv * 0.37).g * k;
	}
	float l = dot(c, vec3(0.2126, 0.7152, 0.0722));
	c = mix(c, vec3(l), desaturate) * tint;
	// moss: north side (negative z) and the first decimetres of the trunk
	float to_north = moss_north.w > 0.5 ? dot(normalize(v_ln), moss_north.xyz) : -v_wn.z;
	float north = smoothstep(0.1, 0.8, to_north) * smoothstep(6.0, 0.5, v_local.y);
	float base = smoothstep(0.9, 0.0, v_local.y);
	float moss = clamp(max(north, base) * moss_amount * smoothstep(0.35, 0.6, g37 + l * 0.3), 0.0, 1.0);
	c = mix(c, moss_color * (0.7 + 0.6 * l), moss);
	ALBEDO = c;
	arm = mix(vec3(1.0, 0.85, 0.0), arm, use_arm);
	AO = arm.r;
	ROUGHNESS = mix(arm.g, 0.95, moss);
	NORMAL_MAP = nm;
	NORMAL_MAP_DEPTH = normal_strength;
}
