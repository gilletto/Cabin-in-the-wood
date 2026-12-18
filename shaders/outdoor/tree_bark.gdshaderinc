// Common body of the bark shaders (tree_bark and tree_bark_clip).
// One bark mapping for the whole tree (bark_map.gdshaderinc): the round trunk tube and the
// EZ-Tree branches carry the same coordinates as the felling band and the pieces cut from it,
// so the bark never changes look when a tree goes from the forest to the axe.
// COLOR = (limb id, cluster id lo, cluster id hi, kind) from tools/eztree/skeleton.mjs:
// kind 0 = the main trunk tube, 1 = branch bark.
#include "res://shaders/outdoor/wind.gdshaderinc"
#include "res://shaders/outdoor/bark_map.gdshaderinc"
#ifdef CLIP_BELOW
#define PIECE_SLABS
#include "res://shaders/outdoor/tree_piece.gdshaderinc"
#endif

uniform sampler2D bark_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D bark_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D bark_arm : filter_linear_mipmap, repeat_enable;
uniform vec3 tint : source_color = vec3(1.0);
uniform float desaturate = 0.0;
uniform float normal_strength = 1.0;
uniform float use_arm = 1.0;
uniform vec3 moss_color : source_color = vec3(0.24, 0.29, 0.12);
uniform float moss_amount = 0.6;
uniform float tree_height = 20.0;
uniform float bend = 0.35;
uniform float branch = 0.12;
// the tree being felled: the trunk tube is not drawn below clip_below (real metres, tree frame:
// the SDF band is there); nothing is drawn above clip_above (the Foot copy of the model, which
// stays with the stump, keeps only the trunk's foot: no branches left hanging after the fall)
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
varying vec4 v_map;
varying float v_kind;

void vertex() {
	float phase = INSTANCE_CUSTOM.y * 6.2831;
	vec3 origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	v_local = VERTEX;
	v_scale = length(MODEL_MATRIX[1].xyz);
	v_map = vec4(UV, UV2);
	v_kind = COLOR.a * 255.0;
	// the thick branches move less than the leaves: no flutter
	VERTEX += wind_offset(VERTEX, origin, tree_height, phase, bend, branch * 0.6, 0.0)
		+ shake_offset(v_local, tree_height, phase, INSTANCE_CUSTOM.w);
	v_wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_ln = NORMAL;
	if (limb_hidden(COLOR.r * 255.0)) {
		VERTEX = vec3(0.0); // a broken branch: its triangles collapse to nothing
	}
#ifdef CLIP_BELOW
	// a piece of a felled tree (tree_piece.gdshaderinc): branches of other pieces collapse; the
	// tube far outside the piece's stretch too (two rings away at most 0.7 apart: whole triangles)
	if (v_kind > 0.5) {
		if (piece_branch_gone(piece_root(COLOR)) || piece_cluster_gone(COLOR)) {
			VERTEX = vec3(0.0);
		}
	} else if (UV2.x < piece_s.x - 0.8 || UV2.x > piece_s.y + 0.8) {
		VERTEX = vec3(0.0);
	}
#endif
}

void fragment() {
#ifdef CLIP_BELOW
	// in real metres: the same material works for trees of different scale
	float h = v_local.y * v_scale;
	if ((v_kind < 0.5 && h < clip_below) || h > clip_above) {
		discard;
	}
	if (v_kind < 0.5) {
		// the trunk tube: only the piece's stretch, and not where a window of wood replaces it
		if (v_map.z < piece_s.x || v_map.z > piece_s.y || piece_tube_hidden(v_local)) {
			discard;
		}
	} else if (piece_buried(v_local)) {
		discard; // a twig's base buried in the trunk, inside a cut
	}
#endif
	BarkMap bm = bark_map(v_map, v_scale);
	vec3 c = BARK_SAMPLE(bark_albedo, bm).rgb;
	vec3 arm = BARK_SAMPLE(bark_arm, bm).rgb;
	vec3 nm = BARK_SAMPLE(bark_normal, bm).rgb;
	float g37 = BARK_SAMPLE_K(bark_albedo, bm, 0.37).g;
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
