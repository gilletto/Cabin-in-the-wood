// Like tree_bark.gdshader, but the trunk tube is not drawn between clip_below and clip_above
// (the tree being felled: the SDF band of felling_tree.gd is there). Branches are drawn.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#define CLIP_BELOW
#include "res://shaders/outdoor/tree_bark.gdshaderinc"
