// Cylindrical projection of the bark around the trunk axis, without a
// seam: two projections rotated by half a turn (each has its closure on the
// opposite side of the other) blended where each one closes. It is used both by the
// bark of the forest trees (tree_bark.gdshaderinc) and by the SDF band
// of the trees to fell (felling_wood.gdshader): same formulas, same look.
// p: point in metres in the tree's system (axis along Y), tile: metres per repetition.

void bark_cyl_uv(vec3 p, float tile, out vec2 uv_a, out vec2 uv_b, out float w_b) {
	float r = length(p.xz);
	float ang_a = atan(p.z, p.x);        // closes at -x
	float ang_b = atan(-p.z, -p.x);      // closes at +x
	uv_a = vec2(ang_a * r / tile, p.y / tile);
	uv_b = vec2(ang_b * r / tile + 0.37, p.y / tile + 0.21);
	// near the closure of a (|ang_a| -> pi) b is used
	w_b = smoothstep(0.55, 0.85, abs(ang_a) / 3.14159265);
}

// (a macro and not a function: Godot does not accept the same function with textures that
// have different filters or "hints", such as colour, normal map and ARM)
#define BARK_CYL(tex, ua, ub, wb) mix(texture(tex, ua), texture(tex, ub), wb)
