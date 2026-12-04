// The trunk of the tree being felled (SDF band around the point of the hits) and the
// pieces that come from it (stump, base of the fallen trunk, chips).
// The colour comes from the 3D position in the tree's frame (vertical axis
// through the pith, slightly tilted if the tree leans):
//  - outside, on the original surface: the photo of the species' bark,
//    wrapped around the trunk (cylindrical projection, no UVs);
//  - in the cuts: the bark in section, the dark inner bark, the light
//    sapwood, the heartwood and the growth rings (ellipses on oblique cuts).
// The tree frame arrives as a uniform (wood_to_tree): this way it also works
// on the pieces that fall and move.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://shaders/outdoor/bark_cyl.gdshaderinc"

uniform mat4 wood_to_tree = mat4(1.0);   // from the mesh frame to the tree frame
uniform vec2 lean = vec2(0.0);           // pith offset per metre of height (x, z)
uniform vec2 center0 = vec2(0.0);        // the pith at y = 0
uniform float radius_base = 0.25;        // radius at y = band_y0
uniform float radius_top = 0.2;          // radius at y = band_y1
uniform float band_y0 = 0.3;
uniform float band_y1 = 1.3;
// real profile of the model's trunk (felling_tree.gd): radius by angle (u) and
// height (v), centre by height; if use_profile = 0 the radius_base/top cone is used
uniform sampler2D prof_radius : filter_linear, repeat_enable;
uniform sampler2D prof_center : filter_linear, repeat_disable;
uniform float use_profile = 0.0;
uniform float bark_thickness = 0.012;
uniform float inner_bark = 0.005;        // inner bark (phloem): dark band
uniform float sapwood = 0.035;
uniform float ring_density = 90.0;       // rings per metre
uniform vec3 sap_color : source_color = vec3(0.9, 0.78, 0.62);
uniform vec3 heart_color : source_color = vec3(0.82, 0.66, 0.48);
uniform vec3 late_color : source_color = vec3(0.66, 0.5, 0.34);
uniform vec3 inner_bark_color : source_color = vec3(0.32, 0.17, 0.09);
uniform vec3 bark_cut_color : source_color = vec3(0.24, 0.19, 0.15);
uniform sampler2D bark_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D bark_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D bark_arm : filter_linear_mipmap, repeat_enable;
uniform float bark_tile = 0.6;           // metres of bark per repeat
uniform vec3 bark_tint : source_color = vec3(1.0);
uniform float bark_desat = 0.0;
uniform float use_normal = 1.0;
uniform float fresh = 1.0;               // freshly cut wood: lighter and slightly glossy
// like the forest bark (tree_bark.gdshaderinc), for an invisible swap
uniform vec3 moss_color : source_color = vec3(0.24, 0.29, 0.12);
uniform float moss_amount = 0.0;
uniform float model_scale = 1.0;         // scale of the EZ-Tree model (for the moss heights)
uniform float normal_strength = 1.0;
// north in the tree frame (use_north_tree = 1): the moss stays on its side of the bark
// when the trunk falls (as in tree_bark.gdshaderinc, moss_north); otherwise world north
uniform vec3 north_tree = vec3(0.0, 0.0, -1.0);
uniform float use_north_tree = 0.0;

varying vec3 v_tree;
varying vec3 v_tn;
varying vec3 v_wn;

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

float radius_at(float y) {
	return mix(radius_base, radius_top, clamp((y - band_y0) / max(band_y1 - band_y0, 0.01), -0.6, 1.6));
}

void vertex() {
	v_tree = (wood_to_tree * vec4(VERTEX, 1.0)).xyz;
	v_tn = normalize((wood_to_tree * vec4(NORMAL, 0.0)).xyz);
	v_wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	// tangent along the trunk's circumference around its centre line (like the
	// forest bark, tree_bark.gdshaderinc): same light on the relief
	vec2 rd = normalize(bark_on_axis(v_tree, model_scale).xz + vec2(1e-5));
	vec3 t_tree = vec3(-rd.y, 0.0, rd.x);
	mat3 inv = mat3(inverse(wood_to_tree));
	TANGENT = normalize(inv * t_tree);
	BINORMAL = normalize(inv * vec3(0.0, 1.0, 0.0));
}

void fragment() {
	vec3 p = v_tree;
	vec2 c = center0 + lean * p.y;
	float kv = 0.5;
	if (use_profile > 0.5) {
		float kf = clamp((p.y - band_y0) / max(band_y1 - band_y0, 0.01), 0.0, 1.0);
		vec2 ksz = vec2(textureSize(prof_center, 0));
		kv = (kf * (ksz.x - 1.0) + 0.5) / ksz.x;
		c = texture(prof_center, vec2(kv, 0.5)).rg;
	}
	vec2 d = p.xz - c;
	float r = length(d);
	float R = radius_at(p.y);
	if (use_profile > 0.5) {
		R = texture(prof_radius, vec2(atan(d.y, d.x) / 6.2831853 + 0.5, kv)).r;
	}
	float depth = R - r; // how deep inside the trunk (0 = original surface)
	vec2 rd = d / max(r, 1e-4);
	float radial = dot(normalize(v_tn), vec3(rd.x, 0.0, rd.y));
	float ang = atan(d.y, d.x);
	vec3 col;
	float rough = 0.85;
	vec3 nmap = vec3(0.5, 0.5, 1.0);
	bool outer = depth < bark_thickness * 0.6 && radial > 0.55;
	if (outer) {
		// bark seen from outside: the photo, wrapped around the trunk
		// same projection as the forest bark: around the trunk's centre line
		vec2 ua;
		vec2 ub;
		float wb;
		bark_cyl_uv(bark_on_axis(p, model_scale), bark_tile, ua, ub, wb);
		vec3 b = BARK_CYL(bark_albedo, ua, ub, wb).rgb;
		float l = dot(b, vec3(0.2126, 0.7152, 0.0722));
		col = mix(b, vec3(l), bark_desat) * bark_tint;
		float ym = p.y / model_scale;
		float to_north = use_north_tree > 0.5 ? dot(normalize(v_tn), north_tree) : -v_wn.z;
		float north = smoothstep(0.1, 0.8, to_north) * smoothstep(6.0, 0.5, ym);
		float base = smoothstep(0.9, 0.0, ym);
		float moss = clamp(max(north, base) * moss_amount * smoothstep(0.35, 0.6, BARK_CYL(bark_albedo, ua * 0.37, ub * 0.37, wb).g + l * 0.3), 0.0, 1.0);
		col = mix(col, moss_color * (0.7 + 0.6 * l), moss);
		vec3 arm = BARK_CYL(bark_arm, ua, ub, wb).rgb;
		rough = mix(arm.g, 0.95, moss);
		AO = arm.r;
		nmap = BARK_CYL(bark_normal, ua, ub, wb).rgb;
	} else if (depth < bark_thickness) {
		// bark in section: dark, grainy
		col = bark_cut_color * (0.75 + 0.5 * vnoise2(vec2(ang * 60.0, p.y * 80.0)));
		rough = 0.95;
	} else if (depth < bark_thickness + inner_bark) {
		// phloem (inner bark): reddish-brown band
		col = inner_bark_color * (0.85 + 0.3 * vnoise2(vec2(ang * 40.0, p.y * 30.0)));
		rough = 0.7;
	} else {
		// wood: rings around the pith, slightly wavy, fibres along the axis
		float wob = (vnoise2(vec2(ang * 3.0, p.y * 2.0)) - 0.5) * 0.004 + (vnoise2(vec2(ang * 11.0, p.y * 7.0)) - 0.5) * 0.0015;
		float ring = fract((r + wob) * ring_density);
		float late = smoothstep(0.62, 0.9, ring) * (1.0 - smoothstep(0.96, 1.0, ring));
		float sap = 1.0 - smoothstep(bark_thickness + inner_bark + sapwood * 0.8, bark_thickness + inner_bark + sapwood * 1.2, depth);
		vec3 base = mix(heart_color, sap_color, sap);
		col = mix(base, late_color, late * 0.6);
		float fib = vnoise2(vec2(ang * 260.0 * r, p.y * 9.0));
		col *= 0.92 + 0.12 * fib;
		// the pith: a small dark dot
		col = mix(col * 0.55, col, smoothstep(0.004, 0.012, r));
		col *= mix(1.0, 1.08, fresh);
		rough = mix(0.8, 0.62, fresh);
	}
	ALBEDO = col;
	ROUGHNESS = rough;
	if (use_normal > 0.5 && outer) {
		NORMAL_MAP = nmap;
		NORMAL_MAP_DEPTH = normal_strength;
	}
}
