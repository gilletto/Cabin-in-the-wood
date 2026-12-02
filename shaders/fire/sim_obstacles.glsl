#[compute]
#version 450
// Voxelises the logs (capsules) into a mask: a single pass, then the other kernels
// read a texel instead of looping over the capsules.
// r = signed distance from the nearest capsule (cells, ±4), g = flags (see sim_common).

#include "sim_common.glsli"

layout(set = 0, binding = 0, rg16f) uniform restrict writeonly image3D obs_out;

struct Capsule {
	vec4 a_r; // end A (cells), radius (cells)
	vec4 b;   // end B (cells), -
};
layout(set = 0, binding = 1, std430) restrict readonly buffer Capsules {
	Capsule c[];
} caps;

float sd_all(vec3 p) {
	float d = 4.0;
	int n = pc.info.x;
	for (int i = 0; i < n; i++) {
		vec3 a = caps.c[i].a_r.xyz;
		vec3 ba = caps.c[i].b.xyz - a;
		vec3 pa = p - a;
		float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
		d = min(d, length(pa - ba * h) - caps.c[i].a_r.w);
	}
	return d;
}

void main() {
	ivec3 id = ivec3(gl_GlobalInvocationID);
	if (any(greaterThanEqual(id, pc.size.xyz))) return;
	vec3 p = vec3(id) + 0.5;
	float d = sd_all(p);
	uint flags = 0u;
	if (d < 0.0) {
		flags |= F_SOLID;
	}
	// The neighbours can be solid only if we are within one cell (the SDF is 1-Lipschitz).
	if (d < 1.0) {
		const vec3 dirs[6] = vec3[](vec3(-1, 0, 0), vec3(1, 0, 0), vec3(0, -1, 0), vec3(0, 1, 0), vec3(0, 0, -1), vec3(0, 0, 1));
		for (int k = 0; k < 6; k++) {
			if (sd_all(p + dirs[k]) < 0.0) {
				flags |= (1u << uint(k));
			}
		}
	}
	imageStore(obs_out, id, vec4(clamp(d, -4.0, 4.0), float(flags), 0.0, 0.0));
}
