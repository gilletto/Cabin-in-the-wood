#[compute]
#version 450
// Griglia grossolana (blocchi di 4^3 celle) con il massimo di temperatura e fumo: il
// raymarch salta i blocchi vuoti invece di campionarli tutti. Il margine di 2 celle copre
// il filtro trilineare e la deformazione del dettaglio nel raymarch.

#include "sim_common.glsli"

layout(set = 0, binding = 0, rgba16f) uniform restrict readonly image3D scal_in;
layout(set = 0, binding = 1, r16f) uniform restrict writeonly image3D occ_out;

void main() {
	ivec3 id = ivec3(gl_GlobalInvocationID);
	ivec3 N = pc.size.xyz;
	ivec3 C = (N + 3) / 4;
	if (any(greaterThanEqual(id, C))) return;
	ivec3 lo = max(id * 4 - 2, ivec3(0));
	ivec3 hi = min(id * 4 + 6, N); // esclusivo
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
