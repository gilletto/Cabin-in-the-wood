// Sagoma guida vista "ai raggi X": si vede attraverso il legno come un contorno
// luminoso (più forte sui bordi, quasi invisibile di fronte).
shader_type spatial;
render_mode unshaded, cull_back, depth_test_disabled, depth_draw_never, blend_mix;

uniform vec3 tint : source_color = vec3(0.3, 0.75, 1.0);
uniform float strength = 1.0;

void fragment() {
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	// bordo della sagoma netto e ben visibile, interno appena velato
	float rim = smoothstep(0.55, 0.15, facing);
	ALBEDO = mix(tint * 0.8, vec3(0.85, 0.97, 1.0), rim);
	ALPHA = (0.1 + rim * 0.75) * strength;
}
