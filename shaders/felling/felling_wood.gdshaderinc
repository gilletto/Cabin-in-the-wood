// The trunk of the tree being felled (SDF band around the point of the hits) and the
// pieces that come from it (stump, base of the fallen trunk).
// With use_attrs (the felling band, felling_tree.gd _bark_attrs) every vertex carries the same
// bark coordinates as the tree's round trunk tube (tools/eztree/skeleton.mjs):
//   UV = (px, pz) around the pith, UV2 = (s, r_nom) along the trunk (model units),
//   COLOR.r = how much the face looks outwards, COLOR.g = 1 on the original bark surface,
//   COLOR.b = how open the place is (0 = deep in a crack or the bottom of a notch),
//   COLOR.a = 1 where the wood was torn (the hinge), 0 where the axe cut it.
// The colour then comes from the depth under the original surface, R(s, θ) - |pxz|:
//  - on the original surface: the photo of the species' bark (bark_map.gdshaderinc, exactly
//    as on the forest tree: no seam where the band meets the tube);
//  - in the cuts: the bark in section, the dark inner bark, the light sapwood, the heartwood
//    and the growth rings around the real pith (ellipses on oblique cuts).
// Without use_attrs (the chopping block by the door, a plain cylinder) the same is computed
// around a vertical pith from the vertex position.
// Body shared by felling_wood.gdshader and felling_wood_high.gdshader (HIGH_QUALITY: fibre
// highlights stretched along the grain, crisper cut edges).

#include "res://shaders/outdoor/bark_map.gdshaderinc"

uniform mat4 wood_to_tree = mat4(1.0);   // from the mesh frame to the tree frame
uniform float use_attrs = 0.0;           // 1: bark coordinates from the vertex attributes
// R(s, θ) = r_nom · (1 + amp·e^(-s/decay)·(1 + 0.6·cos(lobes·θ + phase)) + k2·cos(2θ + ph2)·ell(s))
uniform vec4 flare_a = vec4(0.0, 5.0, 0.0, 0.45);  // amp, lobes, phase, decay
uniform vec4 flare_b = vec4(0.04, 0.0, 1.0, 0.6);  // k2, ph2, ell_end, underground depth
// without attributes: a cone around center0 + lean·y
uniform vec2 lean = vec2(0.0);           // pith offset per metre of height (x, z)
uniform vec2 center0 = vec2(0.0);        // the pith at y = 0
uniform float radius_base = 0.25;        // radius at y = band_y0
uniform float radius_top = 0.2;          // radius at y = band_y1
uniform float band_y0 = 0.3;
uniform float band_y1 = 1.3;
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
uniform vec3 bark_tint : source_color = vec3(1.0);
uniform float bark_desat = 0.0;
uniform float use_normal = 1.0;
uniform float fresh = 1.0;               // (unused: kept for the chopping block's material)
// like the forest bark (tree_bark.gdshaderinc), for an invisible swap
uniform vec3 moss_color : source_color = vec3(0.24, 0.29, 0.12);
uniform float moss_amount = 0.0;
uniform float model_scale = 1.0;         // real metres per model unit
uniform float normal_strength = 1.0;
// north in the tree frame (use_north_tree = 1): the moss stays on its side of the bark
// when the trunk falls (as in tree_bark.gdshaderinc, moss_north); otherwise world north
uniform vec3 north_tree = vec3(0.0, 0.0, -1.0);
uniform float use_north_tree = 0.0;
// the trunk's direction in the tree frame: Y for the standing band; a window cut on a felled trunk
// (tree_piece.gd) has its own material with the chain's tangent there (faces across it show the end
// grain). A material uniform, not an instance one: every band chunk in the forest would take a slot
// of the global instance buffer, which the forest already nearly fills.
uniform vec3 grain_axis = vec3(0.0, 1.0, 0.0);
// 1: the grain direction comes with each vertex (CUSTOM0.xyz, mesh frame): the cut ends of limbs
// (tree_parts.gd), where one mesh holds the faces of several branches going different ways
uniform float grain_custom = 0.0;

varying vec3 v_tree;
varying vec3 v_tn;
varying vec3 v_wn;
varying vec4 v_map;
varying float v_radial;
varying float v_surface;
varying float v_open;
varying float v_torn;
varying vec3 v_grain;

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

float cone_radius(float y) {
	return mix(radius_base, radius_top, clamp((y - band_y0) / max(band_y1 - band_y0, 0.01), -0.6, 1.6));
}

// the tube's surface radius (model units), as tree_skeleton.gd radius()
float tube_radius(float s, float th, float r0) {
	float ell = clamp(flare_b.z - s, 0.0, 1.0);
	float f = 1.0 + flare_a.x * exp(-max(s, 0.0) / flare_a.w) * (1.0 + 0.6 * cos(flare_a.y * th + flare_a.z))
		+ flare_b.x * cos(2.0 * th + flare_b.y) * ell;
	float u = s < 0.0 ? 1.0 + 0.05 * clamp(-s / max(flare_b.w, 0.001), 0.0, 1.0) : 1.0;
	return r0 * f * u;
}

void vertex() {
	v_tree = (wood_to_tree * vec4(VERTEX, 1.0)).xyz;
	v_tn = normalize((wood_to_tree * vec4(NORMAL, 0.0)).xyz);
	v_wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_grain = grain_custom > 0.5 ? normalize((wood_to_tree * vec4(CUSTOM0.xyz, 0.0)).xyz + vec3(0.0, 1e-6, 0.0)) : grain_axis;
	if (use_attrs > 0.5) {
		v_map = vec4(UV, UV2);
		v_radial = COLOR.r;
		v_surface = COLOR.g;
		v_open = COLOR.b;
		v_torn = COLOR.a;
		// TANGENT comes with the mesh (around the trunk, binormal along it)
	} else {
		// a vertical pith: coordinates from the position (model units = metres here)
		vec2 c = center0 + lean * v_tree.y;
		vec2 d = v_tree.xz - c;
		v_map = vec4(d, v_tree.y, cone_radius(v_tree.y)) / max(model_scale, 1e-4);
		vec2 rd = normalize(d + vec2(1e-5));
		v_radial = dot(v_tn, vec3(rd.x, 0.0, rd.y));
		v_surface = -1.0;
		v_open = 1.0;
		v_torn = 0.0;
		vec3 t_tree = vec3(-rd.y, 0.0, rd.x);
		mat3 inv = mat3(inverse(wood_to_tree));
		TANGENT = normalize(inv * t_tree);
		BINORMAL = normalize(inv * vec3(0.0, 1.0, 0.0));
	}
}

void fragment() {
	vec2 pxz = v_map.xy * model_scale;           // metres around the pith
	float r = length(pxz);
	float th = atan(v_map.y, v_map.x);
	float s_m = v_map.z * model_scale;           // metres along the trunk
	float R = use_attrs > 0.5 ? tube_radius(v_map.z, th, v_map.w) * model_scale : cone_radius(v_tree.y);
	float depth = R - r; // how deep inside the trunk (0 = original surface)
	// gradients outside the branches below (bark_map.gdshaderinc)
	BarkMap bm = bark_map(v_map, model_scale);
	vec3 col;
	float rough = 0.85;
	vec3 nmap = vec3(0.5, 0.5, 1.0);
	// with attributes the vertices say where the original surface is; otherwise the depth does
	bool outer = v_surface >= 0.0 ? v_surface > 0.5 : (depth < bark_thickness * 0.6 && v_radial > 0.55);
	depth = max(depth, 0.0);
	if (outer) {
		// bark seen from outside: the photo, exactly as on the forest tree
		vec3 b = BARK_SAMPLE(bark_albedo, bm).rgb;
		float l = dot(b, vec3(0.2126, 0.7152, 0.0722));
		col = mix(b, vec3(l), bark_desat) * bark_tint;
		float ym = v_tree.y / model_scale;
		float to_north = use_north_tree > 0.5 ? dot(normalize(v_tn), north_tree) : -v_wn.z;
		float north = smoothstep(0.1, 0.8, to_north) * smoothstep(6.0, 0.5, ym);
		float base = smoothstep(0.9, 0.0, ym);
		float moss = clamp(max(north, base) * moss_amount * smoothstep(0.35, 0.6, BARK_SAMPLE_K(bark_albedo, bm, 0.37).g + l * 0.3), 0.0, 1.0);
		col = mix(col, moss_color * (0.7 + 0.6 * l), moss);
		vec3 arm = BARK_SAMPLE(bark_arm, bm).rgb;
		rough = mix(arm.g, 0.95, moss);
		AO = arm.r;
		nmap = BARK_SAMPLE(bark_normal, bm).rgb;
	} else {
		// cut or torn wood. The three layers (bark in section, inner bark, wood) are thinner than
		// a voxel: blended over a pixel, not chosen per triangle (no dark teeth on the rim)
		float fw = max(fwidth(depth), 0.0005);
		float in_bark = v_radial > 0.3 ? 1.0 : 0.0; // faces looking along the trunk show wood
		float kb = mix(1.0, smoothstep(bark_thickness - fw, bark_thickness + fw, depth), in_bark);
		float kp = mix(1.0, smoothstep(bark_thickness + inner_bark - fw, bark_thickness + inner_bark + fw, depth), in_bark);
		vec3 bark_c = bark_cut_color * (0.75 + 0.5 * vnoise2(pxz * 400.0 + vec2(0.0, s_m * 80.0)));
		vec3 phloem_c = inner_bark_color * (0.85 + 0.3 * vnoise2(pxz * 250.0 + vec2(0.0, s_m * 30.0)));
		// end grain (faces across the trunk) or side grain (along it): grain_axis is the trunk
		// (nearly straight here); BINORMAL would not do: it comes from the vertex normal
		float e = smoothstep(0.55, 0.9, abs(dot(normalize(v_tn), normalize(v_grain))));
		float torn = v_torn;
		// wood: rings around the pith, slightly wavy (noise from the position, not the angle: the
		// angle jumps at ±180° and drew a line through the pith); torn wood breaks them up
		float wob = (vnoise2(pxz * 18.0 + vec2(s_m * 2.0)) - 0.5) * 0.004 + (vnoise2(pxz * 66.0 + vec2(s_m * 7.0, 0.0)) - 0.5) * 0.0015;
		float rr = (r + wob) * ring_density + torn * 0.6 * (vnoise2(pxz * 90.0) - 0.5);
		float ring = fract(rr);
		float late = smoothstep(0.62, 0.9, ring) * (1.0 - smoothstep(0.96, 1.0, ring));
		late = mix(late, 0.3, smoothstep(0.25, 0.6, fwidth(rr))); // no moire at a distance
		late *= mix(0.4, 1.0, e) * mix(1.0, 0.55, torn); // rings strong on the end grain only
		float sap = 1.0 - smoothstep(bark_thickness + inner_bark + sapwood * 0.8, bark_thickness + inner_bark + sapwood * 1.2, depth);
		vec3 wood = mix(mix(heart_color, sap_color, sap), late_color, late * 0.6);
		// the pith: a small dark dot
		wood = mix(wood * 0.55, wood, smoothstep(0.004, 0.012, r));
		// side grain: ridged fibres along the trunk; end grain: pores, darker
		float fs = 1.0 - abs(2.0 * vnoise2(vec2(th * r * 520.0, s_m * 14.0)) - 1.0);
		fs *= fs;
		float pores = vnoise2(pxz * 700.0 + vec2(s_m * 3.0));
		wood *= mix(mix(1.0, 0.78 + 0.34 * fs, mix(0.4, 1.0, torn)) * 1.04, (0.88 + 0.14 * pores) * 0.86, e);
		// torn fibres are a little lighter and yellower; axe facets satin and even
		wood = mix(wood, wood * vec3(1.1, 1.06, 0.95), torn);
		col = mix(mix(bark_c, phloem_c, kb), wood, kp);
		rough = mix(mix(0.95, 0.7, kb), mix(mix(0.6, 0.9, e), 0.9, torn), kp);
		// never paper-white: a cap on the brightness of the cut wood (albedo is linear here: 0.32
		// is about 0.6 in sRGB), and a touch warmer, as fresh wood is
		col *= min(1.0, 0.32 / max(dot(col, vec3(0.2126, 0.7152, 0.0722)), 1e-3));
		col *= vec3(1.08, 0.98, 0.84);
#ifdef HIGH_QUALITY
		ANISOTROPY = 0.6 * (1.0 - e) * (1.0 - torn * 0.5);
		ANISOTROPY_FLOW = vec2(0.0, 1.0);
		// crisper edges: part of the flat face normal (the 12 mm triangles must not show)
		vec3 fn = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
		fn = dot(fn, NORMAL) < 0.0 ? -fn : fn;
		NORMAL = normalize(mix(NORMAL, fn, 0.45));
#endif
	}
	// cracks and the bottom of the notches are in shadow
	if (!outer) {
		col *= mix(0.55, 1.0, smoothstep(0.0, 0.85, v_open));
		AO = mix(0.5, 1.0, v_open);
	}
	ALBEDO = col;
	ROUGHNESS = rough;
	if (use_normal > 0.5 && outer) {
		NORMAL_MAP = nmap;
		NORMAL_MAP_DEPTH = normal_strength;
	} else if (!outer) {
		// cut and torn wood is not smooth: the fibres (long along the trunk) catch the light. The
		// tangent runs around the trunk: streaks along the trunk bend the normal sideways (x). On the
		// end grain the fibres are seen end-on: plain noise from the position there (keyed on the
		// angle it drew spirals around the pith and a seam where the angle jumps at ±180°)
		float e_n = smoothstep(0.55, 0.9, abs(dot(normalize(v_tn), normalize(v_grain))));
		float f1 = mix(vnoise2(vec2(th * r * 420.0, s_m * 14.0)), vnoise2(pxz * 150.0 + vec2(s_m * 22.0, 0.0)), e_n);
		float f2 = vnoise2(pxz * 150.0 + vec2(17.3, s_m * 22.0));
		// fine grain (2.4 mm): faded where a pixel covers several cells (it would shimmer)
		vec2 p3 = pxz * 420.0 + vec2(s_m * 60.0, 3.1);
		vec2 fw3 = fwidth(p3);
		float f3 = mix(vnoise2(p3), 0.5, smoothstep(0.3, 0.8, max(fw3.x, fw3.y)));
		// end grain cut clean is nearly smooth (strong relief there reads as stains under a low sun)
		float amp = mix(0.4, 1.0, v_torn) * mix(1.0, 0.35, e_n * (1.0 - v_torn));
		NORMAL_MAP = vec3(0.5 + ((f1 - 0.5) * 0.7 + (f3 - 0.5) * 0.25) * amp, 0.5 + (f2 - 0.5) * 0.45 * amp, 1.0);
		NORMAL_MAP_DEPTH = 1.0;
	}
}
