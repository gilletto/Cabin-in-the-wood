#[compute]
#version 450
// Divergenza della velocità. Ciocchi e pareti hanno velocità nulla; i bordi aperti
// (sopra, davanti) hanno gradiente nullo.

#include "sim_common.glsli"

layout(set = 0, binding = 0, rgba16f) uniform restrict readonly image3D vel_in;
layout(set = 0, binding = 1, rg16f) uniform restrict readonly image3D obs_in;
layout(set = 0, binding = 2, r32f) uniform restrict writeonly image3D div_out;

vec3 Vn(ivec3 p, vec3 vc, uint flags, uint bit) {
	if ((flags & bit) != 0u) return vec3(0.0);
	if (outside(p)) return open_boundary(p) ? vc : vec3(0.0);
	return imageLoad(vel_in, p).xyz;
}

void main() {
	ivec3 id = ivec3(gl_GlobalInvocationID);
	if (any(greaterThanEqual(id, pc.size.xyz))) return;
	uint flags = uint(imageLoad(obs_in, id).g + 0.5);
	if ((flags & F_SOLID) != 0u) {
		imageStore(div_out, id, vec4(0.0));
		return;
	}
	vec3 vc = imageLoad(vel_in, id).xyz;
	vec3 l = Vn(id - ivec3(1, 0, 0), vc, flags, 1u), r = Vn(id + ivec3(1, 0, 0), vc, flags, 2u);
	vec3 d = Vn(id - ivec3(0, 1, 0), vc, flags, 4u), u = Vn(id + ivec3(0, 1, 0), vc, flags, 8u);
	vec3 b = Vn(id - ivec3(0, 0, 1), vc, flags, 16u), f = Vn(id + ivec3(0, 0, 1), vc, flags, 32u);
	imageStore(div_out, id, vec4(0.5 * ((r.x - l.x) + (u.y - d.y) + (f.z - b.z))));
}
