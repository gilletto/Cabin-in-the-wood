// Shavings and splinters. The color arrives per instance:
// - shavings still moving: parameter "chip_tint"
// - shavings resting on the table (MultiMesh): instance color (COLOR)
// The colors are already converted to linear space by the script.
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
