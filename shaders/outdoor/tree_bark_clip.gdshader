// Come tree_bark.gdshader, ma sotto clip_below il tronco non si disegna
// (l'albero da abbattere: lì c'è la fascia SDF di felling_tree.gd).
// Corteccia degli alberi del bosco: foto CC0 della specie (le stesse dei ciocchi
// del camino), UV di EZ-Tree (U attorno al ramo, V lungo il ramo, ~1 m per
// ripetizione). Il vento è lo stesso delle foglie (stesse formule), così rami e
// foglie si muovono insieme. Muschio sul lato nord e alla base.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#define CLIP_BELOW
#include "res://shaders/outdoor/tree_bark.gdshaderinc"
