// Stream water, Low quality: no screen copy nor depth copy (the most
// expensive on the integrated card). Transparency from the depth
// stored in the mesh and from the view angle (Fresnel: at a grazing angle it reflects more),
// sky reflection, flowing ripples, foam.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_burley, specular_schlick_ggx;

#include "res://shaders/outdoor/stream_water.gdshaderinc"

void fragment() {
	float depth = v_data.r * 0.6;
	float spd = mix(0.3, 1.0, v_data.b);
	vec3 n = ripple_normal(UV, spd);
	NORMAL_MAP = n * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = ripple_strength * (0.7 + 0.5 * spd);
	float k = 1.0 - exp(-depth * 4.0);
	float spec;
	vec3 forest;
	float fres;
	water_reflection(n, NORMAL_MAP_DEPTH, NORMAL, TANGENT, BINORMAL, VIEW, INV_VIEW_MATRIX, spec, forest, fres);
	float foam = foam_at(UV, spd, v_data.g);
	vec3 col = mix(shallow_col, deep_col, k);
	ALBEDO = mix(col, foam_col, foam) * look_tint;
	EMISSION = forest * (1.0 - foam);
	ROUGHNESS = mix(0.05, 0.5, foam);
	SPECULAR = mix(spec, 0.5, foam);
	// the dark, transparent water "wets" the gravel below (darkens it like
	// wet stones); fuller where it is deep and at a grazing angle, where it reflects the sky
	float a = mix(0.3, 0.75, k) + fres * 0.6 + foam * 0.8;
	ALPHA = clamp(a, 0.0, 0.95) * smoothstep(0.0, 0.03, depth);
}
