// Stream water, High quality: like Medium, plus blurred refraction where
// the water is deep, caustics (the flickering lights) on the bed, richer ripples and
// foam.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_burley, specular_schlick_ggx, fog_disabled;

#define WATER_HIGH
#include "res://shaders/outdoor/stream_water.gdshaderinc"

#include "res://shaders/outdoor/stream_water_screen.gdshaderinc"
