// Leaves of the forest trees (cards with "cutout" transparency).
// - Autumn colours: the leaf photo (green, from EZ-Tree) gives shape, brightness
//   and detail; the tint comes from a palette per species, different for each tree
//   (INSTANCE_CUSTOM.x) and for each zone of the crown, with a bit of green left.
// - "Dome" normals: bent toward the outside of the crown, so the crown is
//   lit like a soft volume and not like thousands of little cards.
// - Light passing through the leaves when backlit (BACKLIGHT).
// - Wind (wind.gdshaderinc). Each tree: INSTANCE_CUSTOM.x randomness, .y wind phase.
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx, depth_prepass_alpha;

#include "res://shaders/outdoor/foliage.gdshaderinc"
