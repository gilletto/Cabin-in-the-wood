#[compute]
#version 450
// MacCormack correction of the scalars (Selle et al. 2008), limited to the min/max of the
// 8 neighbours of the traced-back point: sharper flames without oscillations.
// hat = semi-Lagrangian result (sim_advect), scal_n = field before the advection.

#include "sim_common.glsli"

layout(set = 0, binding = 0) uniform sampler3D vel_tex;
layout(set = 0, binding = 1) uniform sampler3D hat_tex;
layout(set = 0, binding = 2, rgba16f) uniform restrict readonly image3D scal_n;
layout(set = 0, binding = 3, rg16f) uniform restrict readonly image3D obs_in;
layout(set = 0, binding = 4, rgba16f) uniform restrict writeonly image3D scal_out;

void main() {
	ivec3 id = ivec3(gl_GlobalInvocationID);
	ivec3 N = pc.size.xyz;
	if (any(greaterThanEqual(id, N))) return;
	uint flags = uint(imageLoad(obs_in, id).g + 0.5);
	if ((flags & F_SOLID) != 0u) {
		imageStore(scal_out, id, imageLoad(scal_n, id)); // extrapolated by sim_forces
		return;
	}
	float dt = pc.p0.x;
	vec3 inv = 1.0 / vec3(N);
	vec3 pos = vec3(id) + 0.5;
	vec3 v = texelFetch(vel_tex, id, 0).xyz;
	vec3 vm = texture(vel_tex, (pos - 0.5 * dt * v) * inv).xyz;
	vec3 back = pos - dt * vm;

	vec4 hat1 = texelFetch(hat_tex, id, 0);
	vec4 hat0 = texture(hat_tex, (pos + dt * vm) * inv); // backward return of the result
	vec4 phi = imageLoad(scal_n, id);
	vec4 res = hat1 + 0.5 * (phi - hat0);

	// Limiter: inside the min/max of the samples used by the backtrace.
	ivec3 i0 = clamp(ivec3(floor(back - 0.5)), ivec3(0), N - 1);
	ivec3 i1 = min(i0 + 1, N - 1);
	vec4 mn = vec4(1e9), mx = vec4(-1e9);
	for (int k = 0; k < 8; k++) {
		ivec3 c = ivec3((k & 1) != 0 ? i1.x : i0.x, (k & 2) != 0 ? i1.y : i0.y, (k & 4) != 0 ? i1.z : i0.z);
		vec4 q = imageLoad(scal_n, c);
		mn = min(mn, q);
		mx = max(mx, q);
	}
	res = clamp(res, mn, mx);
	if (any(isnan(res)) || any(isinf(res))) res = hat1;
	imageStore(scal_out, id, res);
}
