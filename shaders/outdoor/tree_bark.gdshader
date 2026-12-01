// Corteccia degli alberi del bosco: foto CC0 della specie (le stesse dei ciocchi
// del camino), UV di EZ-Tree (U attorno al ramo, V lungo il ramo, ~1 m per
// ripetizione). Il vento è lo stesso delle foglie (stesse formule), così rami e
// foglie si muovono insieme. Muschio sul lato nord e alla base.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://shaders/outdoor/tree_bark.gdshaderinc"
