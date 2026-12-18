// Bark of the forest trees: CC0 photo of the species (the same as the fireplace
// logs), wrapped around every branch by the shared bark coordinates (bark_map.gdshaderinc).
// The wind is the same as the leaves' (same formulas), so branches and
// leaves move together. Moss on the north side and at the base.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://shaders/outdoor/tree_bark.gdshaderinc"
