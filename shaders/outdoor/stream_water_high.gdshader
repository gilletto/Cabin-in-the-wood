// Acqua del torrente, qualità Alta: come la Media, più la rifrazione sfocata dove
// l'acqua è fonda, le caustiche (le luci tremolanti) sul fondo, increspature e
// schiuma più ricche.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_burley, specular_schlick_ggx, fog_disabled;

#define WATER_HIGH
#include "res://shaders/outdoor/stream_water.gdshaderinc"

#include "res://shaders/outdoor/stream_water_screen.gdshaderinc"
