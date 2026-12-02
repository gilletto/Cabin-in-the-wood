#[compute]
#version 450
// Coarse grid (blocks of 4^3 cells) with the maximum of temperature and smoke: the
// raymarch skips the empty blocks instead of sampling them all. The margin of 2 cells covers
// the trilinear filter and the detail deformation in the raymarch.

#include "sim_common.glsli"

layout(set = 0, binding = 0, rgba16f) uniform restrict readonly image3D scal_in;
layout(set = 0, binding = 1, r16f) uniform restrict writeonly image3D occ_out;

void main() {
	ivec3 id = ivec3(gl_GlobalInvocationID);
	ivec3 N = pc.size.xyz;
	ivec3 C = (N + 3) / 4;
	if (any(greaterThanEqual(id, C))) return;
	ivec3 lo = max(id * 4 - 2, ivec3(0));
	ivec3 hi = min(id * 4 + 6, N); // exclusive
	float m = 0.0;
	for (int z = lo.z; z < hi.z; z++) {
		for (int y = lo.y; y < hi.y; y++) {
			for (int x = lo.x; x < hi.x; x++) {
				vec4 s = imageLoad(scal_in, ivec3(x, y, z));
				m = max(m, s.g + s.b);
			}
		}
	}
	imageStore(occ_out, id, vec4(m));
}
