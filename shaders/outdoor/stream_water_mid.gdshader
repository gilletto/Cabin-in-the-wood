// Stream water, Medium quality: the bed is seen through the water,
// shifted by the ripples (refraction), with the colour changing according to the
// true water thickness (from the scene depth): almost clear where it is
// shallow, amber and dark where it is deep. The light passing through is in EMISSION (it is already
// lit), the surface reflects sky and sun; foam on the banks and at the ford.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_burley, specular_schlick_ggx, fog_disabled;

#define WATER_MID
#include "res://shaders/outdoor/stream_water.gdshaderinc"

#include "res://shaders/outdoor/stream_water_screen.gdshaderinc"
