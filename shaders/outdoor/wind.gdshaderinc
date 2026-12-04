// Wind for the forest's trees and plants (included by foliage, tree_bark, plant).
// Three movements added together, all in the mesh's system (before the transform):
//  - swaying of the whole tree, stronger at the top (quadratic curve);
//  - oscillation of the branches, out of phase per zone of the crown;
//  - flutter of the leaves (only where leaf_flutter > 0).
// The gust travels through the world: nearby trees move together, not in unison.
global uniform vec3 wind_dir = vec3(0.8, 0.0, 0.6);
global uniform float wind_strength = 0.6;
// 1 = standing tree; 0 = felled (felling_tree.gd fades it out during the fall). The
// movements are computed in the mesh's system with Y = up: on a tree lying on the
// ground they would lift and slide the whole trunk. Only the leaves' flutter stays.
instance uniform float wind_amount = 1.0;
// Limbs broken off in the fall (felling_tree.gd): bit L set = the thick branch L (with its twigs
// and leaves: COLOR.r of the tree meshes is the owner limb, tools/eztree/skeleton.mjs) is gone.
// 24 bits per component (floats hold integers exactly up to 2^24): limbs 1..95.
instance uniform vec4 hidden_limbs = vec4(0.0);

bool limb_hidden(float owner) {
	if (owner < 0.5) {
		return false; // the trunk
	}
	int L = int(owner + 0.5);
	int comp = L / 24;
	float v = comp == 0 ? hidden_limbs.x : (comp == 1 ? hidden_limbs.y : (comp == 2 ? hidden_limbs.z : hidden_limbs.w));
	return mod(floor(v / exp2(float(L - comp * 24))), 2.0) >= 1.0;
}

vec3 wind_offset(vec3 v, vec3 world_origin, float height, float phase, float bend, float branch, float leaf_flutter) {
	float t = TIME;
	vec3 wd = normalize(vec3(wind_dir.x, 0.0, wind_dir.z) + vec3(1e-4));
	// slow gusts crossing the forest
	float gust_phase = dot(world_origin.xz, wd.xz) * 0.035 - t * 0.55;
	float gust = 0.55 + 0.45 * sin(gust_phase) * sin(gust_phase * 0.37 + 1.3);
	float s = wind_strength * gust;
	float hn = clamp(v.y / max(height, 0.1), 0.0, 1.2);
	// the foot of the trunk stays still (as in reality): the SDF felling band (up to
	// 1.5 m, felling_tree.gd) does not move, and the model above it must meet it exactly
	float still = smoothstep(0.13, 0.3, hn) * wind_amount;
	bend *= still;
	branch *= still;
	// trunk: bends under the wind and sways gently
	float sway = sin(t * 0.9 + phase) * 0.35 + 0.65;
	vec3 off = wd * (hn * hn) * bend * s * sway;
	off += cross(wd, vec3(0.0, 1.0, 0.0)) * (hn * hn) * bend * s * 0.25 * sin(t * 0.67 + phase * 1.7);
	// branches: zone by zone (from the position in the crown)
	float zone = dot(floor(v * 0.6), vec3(1.7, 3.1, 2.3));
	float br = sin(t * 1.9 + zone + phase) * branch * s * hn;
	off += vec3(br * 0.6, br * 0.25, br * 0.5);
	// leaves: fast, small flutter
	if (leaf_flutter > 0.0) {
		float lf = sin(t * 7.3 + dot(v, vec3(13.1, 7.7, 11.3)) + phase) * leaf_flutter * (0.4 + s);
		off += vec3(lf, lf * 0.6, -lf * 0.8);
	}
	return off;
}

// A shaken tree (hit by a falling tree): INSTANCE_CUSTOM.w from 1 to 0 in
// a few seconds; strong oscillation at the top that dies out.
vec3 shake_offset(vec3 v, float height, float phase, float shake) {
	if (shake <= 0.0) {
		return vec3(0.0);
	}
	float hn = clamp(v.y / max(height, 0.1), 0.0, 1.2);
	float a = shake * hn * hn * 0.9;
	return vec3(sin(TIME * 7.0 + phase) * a, sin(TIME * 11.0 + phase) * a * 0.2, cos(TIME * 6.1 + phase) * a);
}
