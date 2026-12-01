#[compute]
#version 450
// Vorticità (rotore della velocità) per il vorticity confinement.

#include "sim_common.glsli"

layout(set = 0, binding = 0, rgba16f) uniform restrict readonly image3D vel_in;
layout(set = 0, binding = 1, rgba16f) uniform restrict writeonly image3D curl_out;

vec3 V(ivec3 p) {
	p = clamp(p, ivec3(0), pc.size.xyz - 1);
	return imageLoad(vel_in, p).xyz;
}

void main() {
	ivec3 id = ivec3(gl_GlobalInvocationID);
	if (any(greaterThanEqual(id, pc.size.xyz))) return;
	vec3 l = V(id - ivec3(1, 0, 0)), r = V(id + ivec3(1, 0, 0));
	vec3 d = V(id - ivec3(0, 1, 0)), u = V(id + ivec3(0, 1, 0));
	vec3 b = V(id - ivec3(0, 0, 1)), f = V(id + ivec3(0, 0, 1));
	vec3 w = 0.5 * vec3((u.z - d.z) - (f.y - b.y), (f.x - b.x) - (r.z - l.z), (r.y - l.y) - (u.x - d.x));
	imageStore(curl_out, id, vec4(w, length(w)));
}
