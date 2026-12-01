// Acqua del torrente, qualità Media: si vede il fondo attraverso l'acqua,
// spostato dalle increspature (rifrazione), con il colore che cambia secondo lo
// spessore d'acqua vero (dalla profondità della scena): quasi limpida dove è
// bassa, ambrata e scura dove è fonda. La luce che passa sta in EMISSION (è già
// illuminata), la superficie riflette cielo e sole; schiuma sulle rive e al guado.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_burley, specular_schlick_ggx, fog_disabled;

#define WATER_MID
#include "res://shaders/outdoor/stream_water.gdshaderinc"

#include "res://shaders/outdoor/stream_water_screen.gdshaderinc"
