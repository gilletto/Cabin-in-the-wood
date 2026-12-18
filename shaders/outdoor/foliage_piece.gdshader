// Leaves of a felled tree cut into pieces: foliage.gdshader, keeping only the leaves of the
// piece's own branches (tree_piece.gdshaderinc).
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx, depth_prepass_alpha;

#define TREE_PIECE
#include "res://shaders/outdoor/foliage.gdshaderinc"
