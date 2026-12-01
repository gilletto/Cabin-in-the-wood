// Trucioli e schegge. Il colore arriva per istanza:
// - trucioli ancora in movimento: parametro "chip_tint"
// - trucioli fermi sul tavolo (MultiMesh): colore di istanza (COLOR)
// I colori sono già convertiti in spazio lineare dallo script.
shader_type spatial;
render_mode cull_disabled;

instance uniform vec3 chip_tint = vec3(1.0);

varying vec3 v_col;

void vertex() {
	v_col = COLOR.rgb;
}

void fragment() {
	ALBEDO = chip_tint * v_col;
	ROUGHNESS = 0.85;
	SPECULAR = 0.3;
}
