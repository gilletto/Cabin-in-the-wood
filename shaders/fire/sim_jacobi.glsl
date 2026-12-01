#[compute]
#version 450
// Un'iterazione di Jacobi per la pressione (partenza a caldo dal passo precedente).
// Neumann su pareti e ciocchi (si usa la pressione centrale), Dirichlet p = 0 sui bordi aperti.

#include "sim_common.glsli"

layout(set = 0, binding = 0, r32f) uniform restrict readonly image3D p_in;
layout(set = 0, binding = 1, r32f) uniform restrict readonly image3D div_in;
layout(set = 0, binding = 2, rg16f) uniform restrict readonly image3D obs_in;
layout(set = 0, binding = 3, r32f) uniform restrict writeonly image3D p_out;

float P(ivec3 p, float pcen, uint flags, uint bit) {
	if ((flags & bit) != 0u) return pcen;
	if (outside(p)) return open_boundary(p) ? 0.0 : pcen;
	return imageLoad(p_in, p).r;
}

void main() {
	ivec3 id = ivec3(gl_GlobalInvocationID);
	if (any(greaterThanEqual(id, pc.size.xyz))) return;
	uint flags = uint(imageLoad(obs_in, id).g + 0.5);
	float pcen = imageLoad(p_in, id).r;
	if ((flags & F_SOLID) != 0u) {
		imageStore(p_out, id, vec4(pcen));
		return;
	}
	float sum = P(id - ivec3(1, 0, 0), pcen, flags, 1u) + P(id + ivec3(1, 0, 0), pcen, flags, 2u)
			+ P(id - ivec3(0, 1, 0), pcen, flags, 4u) + P(id + ivec3(0, 1, 0), pcen, flags, 8u)
			+ P(id - ivec3(0, 0, 1), pcen, flags, 16u) + P(id + ivec3(0, 0, 1), pcen, flags, 32u);
	imageStore(p_out, id, vec4((sum - imageLoad(div_in, id).r) / 6.0));
}
