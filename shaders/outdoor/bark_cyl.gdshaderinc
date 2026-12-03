// Cylindrical projection of the bark around the trunk axis, without a
// seam: two projections rotated by half a turn (each has its closure on the
// opposite side of the other) blended where each one closes. It is used both by the
// bark of the forest trees (tree_bark.gdshaderinc) and by the SDF band
// of the trees to fell (felling_wood.gdshader): same formulas, same look.
// p: point in metres in the tree's system (axis along Y), tile: metres per repetition.
// The axis is the trunk's real centre line (trunk_center, measured by trunk_axis.gd):
// p must already be taken relative to it (bark_on_axis). Around the model's
// vertical axis the leaning trunks (oak, birch) stretched into horizontal streaks.

// trunk centre (x, z) in model units, one sample every trunk_axis_step model units
// from the base; zero (the model's axis) if the material does not set it
uniform vec2 trunk_axis[16];
uniform float trunk_axis_step = 0.3;

vec2 trunk_center(float y_model) {
	float f = clamp(y_model / max(trunk_axis_step, 1e-3), 0.0, 15.0);
	int i = min(int(floor(f)), 14);
	return mix(trunk_axis[i], trunk_axis[i + 1], f - float(i));
}

// p (real metres, tree's system) relative to the trunk's centre line; scale = real
// metres per model unit
vec3 bark_on_axis(vec3 p, float scale) {
	vec2 c = trunk_center(p.y / scale) * scale;
	return vec3(p.x - c.x, p.y, p.z - c.y);
}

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
