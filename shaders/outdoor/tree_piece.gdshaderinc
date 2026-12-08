// A felled tree cut into pieces (scripts/felling/tree_piece.gd). Each piece draws the whole tree
// model and keeps only its own part:
//  - the trunk tube between piece_s.x and piece_s.y (s along the main chain, model units);
//  - the branches, twigs and leaves whose root grows on the main chain in that stretch (piece_lut:
//    the root's s for each owner limb, row 0, and each twig cluster, rows 1+; COLOR from
//    tools/eztree/skeleton.mjs);
//  - where an SDF window of wood replaces the tube (a cut in progress, or the cut end of the piece),
//    the tube is not drawn inside the window's slab, and branch bark inside the trunk there (the
//    buried base of a twig) is not drawn either: it would show in the notch. Twigs whose root is
//    in a cut's mouth fell off with the chips.
// Included by tree_bark.gdshaderinc (CLIP_BELOW variant) and foliage (TREE_PIECE variant).
// Defaults show everything: a standing tree is one piece.

uniform sampler2D piece_lut : filter_nearest;
instance uniform vec4 piece_s = vec4(-1e6, 1e6, 0.0, 0.0);
// windows 0..2: kerf centre s (model units), and the half length in s of the cut's mouth
instance uniform vec4 win_s = vec4(0.0);
instance uniform vec4 win_h = vec4(0.0);

// main chain s where this vertex's branch grows (owner limb or twig cluster)
float piece_root(vec4 col) {
	int owner = int(col.r * 255.0 + 0.5);
	if (owner > 0 && owner < 255) {
		return texelFetch(piece_lut, ivec2(owner, 0), 0).r;
	}
	int cid = int(col.g * 255.0 + 0.5) + 256 * int(col.b * 255.0 + 0.5);
	ivec2 sz = textureSize(piece_lut, 0);
	ivec2 at = ivec2(cid % 256, 1 + cid / 256);
	if (at.y >= sz.y) {
		return 0.0;
	}
	return texelFetch(piece_lut, at, 0).r;
}

// Twig clusters struck off the trunk with the axe (limbing, tree_piece.gd): bit c set = cluster c
// is gone (it lies on the ground as a twig item). Ids 1..191, 24 per component.
instance uniform vec4 hidden_cl0 = vec4(0.0);
instance uniform vec4 hidden_cl1 = vec4(0.0);

bool piece_cluster_gone(vec4 col) {
	int cid = int(col.g * 255.0 + 0.5) + 256 * int(col.b * 255.0 + 0.5);
	if (cid <= 0 || cid >= 192) {
		return false;
	}
	int comp = cid / 24;
	vec4 m = comp < 4 ? hidden_cl0 : hidden_cl1;
	int k = comp % 4;
	float v = k == 0 ? m.x : (k == 1 ? m.y : (k == 2 ? m.z : m.w));
	return mod(floor(v / exp2(float(cid - comp * 24))), 2.0) >= 1.0;
}

// the branch does not belong to this piece, or was chopped off in a cut's mouth
bool piece_branch_gone(float root) {
	if (root < piece_s.x || root >= piece_s.y) {
		return true;
	}
	return (win_h.x > 0.0 && abs(root - win_s.x) < win_h.x)
		|| (win_h.y > 0.0 && abs(root - win_s.y) < win_h.y)
		|| (win_h.z > 0.0 && abs(root - win_s.z) < win_h.z);
}

#ifdef PIECE_SLABS
// window i: a = (centre, half length of its slab), b = (trunk axis, trunk radius); model space
instance uniform vec4 win_a0 = vec4(0.0);
instance uniform vec4 win_b0 = vec4(0.0, 1.0, 0.0, 0.0);
instance uniform vec4 win_a1 = vec4(0.0);
instance uniform vec4 win_b1 = vec4(0.0, 1.0, 0.0, 0.0);
instance uniform vec4 win_a2 = vec4(0.0);
instance uniform vec4 win_b2 = vec4(0.0, 1.0, 0.0, 0.0);

// > 0: inside window w's slab; the value is the distance from its axis (for the trunk test)
float win_axis_dist(vec3 p, vec4 a, vec4 b) {
	if (a.w <= 0.0) {
		return -1.0;
	}
	vec3 d = p - a.xyz;
	float along = dot(d, b.xyz);
	if (abs(along) >= a.w) {
		return -1.0;
	}
	return max(length(d - b.xyz * along), 1e-6);
}

// tube fragment inside a window's slab: the window draws the wood there
bool piece_tube_hidden(vec3 p) {
	return win_axis_dist(p, win_a0, win_b0) > 0.0 || win_axis_dist(p, win_a1, win_b1) > 0.0
		|| win_axis_dist(p, win_a2, win_b2) > 0.0;
}

// branch bark inside the trunk in a window's slab (a twig's buried base)
bool piece_buried(vec3 p) {
	float d0 = win_axis_dist(p, win_a0, win_b0);
	float d1 = win_axis_dist(p, win_a1, win_b1);
	float d2 = win_axis_dist(p, win_a2, win_b2);
	return (d0 > 0.0 && d0 < win_b0.w) || (d1 > 0.0 && d1 < win_b1.w) || (d2 > 0.0 && d2 < win_b2.w);
}
#endif
