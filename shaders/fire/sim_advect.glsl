#[compute]
#version 450
// Avvezione semi-lagrangiana (ritraccia RK2 al punto medio, trilineare via sampler).
// Velocità sempre qui; gli scalari qui o, in qualità alta, corretti dopo da sim_mac.

#include "sim_common.glsli"

layout(set = 0, binding = 0) uniform sampler3D vel_tex;
layout(set = 0, binding = 1) uniform sampler3D scal_tex;
layout(set = 0, binding = 2, rg16f) uniform restrict readonly image3D obs_in;
layout(set = 0, binding = 3, rgba16f) uniform restrict writeonly image3D vel_out;
layout(set = 0, binding = 4, rgba16f) uniform restrict writeonly image3D scal_out;

void main() {
	ivec3 id = ivec3(gl_GlobalInvocationID);
	ivec3 N = pc.size.xyz;
	if (any(greaterThanEqual(id, N))) return;
	uint flags = uint(imageLoad(obs_in, id).g + 0.5);
	if ((flags & F_SOLID) != 0u) {
		// Velocità nulla nel ciocco; gli scalari estrapolati (sim_forces) restano.
		imageStore(vel_out, id, vec4(0.0));
		imageStore(scal_out, id, texelFetch(scal_tex, id, 0));
		return;
	}
	float dt = pc.p0.x;
	vec3 inv = 1.0 / vec3(N);
	vec3 pos = vec3(id) + 0.5;
	vec3 v = texelFetch(vel_tex, id, 0).xyz;
	vec3 vm = texture(vel_tex, (pos - 0.5 * dt * v) * inv).xyz;
	vec3 uvw = (pos - dt * vm) * inv;
	imageStore(vel_out, id, texture(vel_tex, uvw));
	imageStore(scal_out, id, texture(scal_tex, uvw));
}
