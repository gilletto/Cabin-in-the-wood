#[compute]
#version 450
// Sottrae il gradiente di pressione (campo a divergenza nulla) e impone le pareti:
// la componente che entra in un ciocco o in una parete va a zero, così il fuoco
// gira attorno ai ciocchi invece di attraversarli.

#include "sim_common.glsli"

layout(set = 0, binding = 0, r32f) uniform restrict readonly image3D p_in;
layout(set = 0, binding = 1, rg16f) uniform restrict readonly image3D obs_in;
layout(set = 0, binding = 2, rgba16f) uniform restrict image3D vel_io;

float P(ivec3 p, float pcen, uint flags, uint bit) {
	if ((flags & bit) != 0u) return pcen;
	if (outside(p)) return open_boundary(p) ? 0.0 : pcen;
	return imageLoad(p_in, p).r;
}

void main() {
	ivec3 id = ivec3(gl_GlobalInvocationID);
	ivec3 N = pc.size.xyz;
	if (any(greaterThanEqual(id, N))) return;
	uint flags = uint(imageLoad(obs_in, id).g + 0.5);
	if ((flags & F_SOLID) != 0u) {
		imageStore(vel_io, id, vec4(0.0));
		return;
	}
	float pcen = imageLoad(p_in, id).r;
	vec3 g = 0.5 * vec3(P(id + ivec3(1, 0, 0), pcen, flags, 2u) - P(id - ivec3(1, 0, 0), pcen, flags, 1u),
			P(id + ivec3(0, 1, 0), pcen, flags, 8u) - P(id - ivec3(0, 1, 0), pcen, flags, 4u),
			P(id + ivec3(0, 0, 1), pcen, flags, 32u) - P(id - ivec3(0, 0, 1), pcen, flags, 16u));
	vec4 v = imageLoad(vel_io, id);
	v.xyz -= g;
	if ((flags & 1u) != 0u) v.x = max(v.x, 0.0);
	if ((flags & 2u) != 0u) v.x = min(v.x, 0.0);
	if ((flags & 4u) != 0u) v.y = max(v.y, 0.0);
	if ((flags & 8u) != 0u) v.y = min(v.y, 0.0);
	if ((flags & 16u) != 0u) v.z = max(v.z, 0.0);
	if ((flags & 32u) != 0u) v.z = min(v.z, 0.0);
	if (id.x == 0 || id.x == N.x - 1 || id.z == 0 || id.y == 0) {
		v.xyz = vec3(0.0);
	}
	if (any(isnan(v)) || any(isinf(v))) v = vec4(0.0);
	imageStore(vel_io, id, v);
}
