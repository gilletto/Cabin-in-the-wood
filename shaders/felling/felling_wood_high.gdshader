// felling_wood.gdshader for High quality: fibre highlights along the grain, crisper cut edges.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#define HIGH_QUALITY
#include "res://shaders/felling/felling_wood.gdshaderinc"
