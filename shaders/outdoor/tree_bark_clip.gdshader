// Like tree_bark.gdshader, but below clip_below the trunk is not drawn
// (the tree being felled: the SDF band of felling_tree.gd is there).
// Bark of the forest trees: CC0 photo of the species (the same as the fireplace
// logs), EZ-Tree UVs (U around the branch, V along the branch, ~1 m per
// repetition). The wind is the same as the leaves' (same formulas), so branches and
// leaves move together. Moss on the north side and at the base.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#define CLIP_BELOW
#include "res://shaders/outdoor/tree_bark.gdshaderinc"
