#[compute]
#version 450
// Forces and chemistry of a cell: vorticity confinement, buoyancy, turbulence,
// emitters (pyrolysis gas from the logs), oxygen-limited combustion,
// cooling, dissipation, walls, draft at the mouth and numerical safeguards.
// Scalars: r gaseous fuel, g temperature (1 = 1000 K above ambient),
// b smoke/soot, a combustion products (air without oxygen, 0..1).

#include "sim_common.glsli"

layout(set = 0, binding = 0, rgba16f) uniform restrict readonly image3D vel_in;
layout(set = 0, binding = 1, rgba16f) uniform restrict readonly image3D scal_in;
layout(set = 0, binding = 2, rgba16f) uniform restrict readonly image3D curl_in;
layout(set = 0, binding = 3, rg16f) uniform restrict readonly image3D obs_in;
layout(set = 0, binding = 4, rgba16f) uniform restrict writeonly image3D vel_out;
layout(set = 0, binding = 5, rgba16f) uniform restrict writeonly image3D scal_out;

struct Emitter {
	vec4 pos_radius; // centre (cells), radius (cells)
	vec4 params;     // fuel 0..1, heat 0..1, smoke 0..1, seed
	vec4 vel;        // velocity of the outgoing gas (cells/s), -
};
layout(set = 0, binding = 6, std430) restrict readonly buffer Emitters {
	Emitter e[];
} emitters;

float CW(ivec3 p) {
	p = clamp(p, ivec3(0), pc.size.xyz - 1);
	return imageLoad(curl_in, p).w;
}

void main() {
	ivec3 id = ivec3(gl_GlobalInvocationID);
	ivec3 N = pc.size.xyz;
	if (any(greaterThanEqual(id, N))) return;
	float dt = pc.p0.x;
	float time = pc.p0.y;

	uint flags = uint(imageLoad(obs_in, id).g + 0.5);
	if ((flags & F_SOLID) != 0u) {
		// Inside a log: no motion, but the scalars are extrapolated from the fluid neighbours.
		// If they were zero, every backtrace brushing the log would fetch cold gas and the
		// flame would die exactly where it should lick the wood.
		vec4 acc = vec4(0.0);
		float n = 0.0;
		const ivec3 dirs[6] = ivec3[](ivec3(-1, 0, 0), ivec3(1, 0, 0), ivec3(0, -1, 0), ivec3(0, 1, 0), ivec3(0, 0, -1), ivec3(0, 0, 1));
		for (int k = 0; k < 6; k++) {
			ivec3 q = id + dirs[k];
			if (!outside(q) && (uint(imageLoad(obs_in, q).g + 0.5) & F_SOLID) == 0u) {
				acc += imageLoad(scal_in, q);
				n += 1.0;
			}
		}
		vec4 se = n > 0.0 ? acc / n : imageLoad(scal_in, id) * 0.9;
		if (any(isnan(se)) || any(isinf(se))) se = vec4(0.0);
		imageStore(vel_out, id, vec4(0.0));
		imageStore(scal_out, id, clamp(se, vec4(0.0), vec4(8.0, 3.0, 4.0, 1.0)));
		return;
	}

	vec4 v = imageLoad(vel_in, id);
	vec4 s = imageLoad(scal_in, id);
	vec3 pos = vec3(id) + 0.5;

	// Vorticity confinement (Fedkiw 2001): f = eps * h * (N x w); in cells h = 1.
	// Scale-selective: the weight |grad|w|| / |w| ~ 1/radius of the vortex (in cells) leaves
	// the push intact on curls of 1-2 cells and removes it from large vortices, which
	// would otherwise grow until the whole fire sways as in the wind. And only in the
	// hot gas: the cold air around must not accumulate rotation.
	vec4 wc = imageLoad(curl_in, id);
	vec3 grad = 0.5 * vec3(CW(id + ivec3(1, 0, 0)) - CW(id - ivec3(1, 0, 0)),
			CW(id + ivec3(0, 1, 0)) - CW(id - ivec3(0, 1, 0)),
			CW(id + ivec3(0, 0, 1)) - CW(id - ivec3(0, 0, 1)));
	float gl = length(grad);
	if (gl > 1e-5 && wc.w > 1e-5) {
		float small_scale = clamp(2.0 * gl / wc.w, 0.0, 1.0);
		float in_flame = smoothstep(0.1, 0.45, s.g);
		v.xyz += dt * pc.p0.w * small_scale * in_flame * cross(grad / gl, wc.xyz);
	}

	// Boussinesq buoyancy: the hot gas rises, the soot weighs a little.
	v.y += dt * (pc.p0.z * s.g - pc.p2.z * s.b);

	// Turbulence where the gas is hot: curl of a noise that EVOLVES (not a belt that
	// scrolls), two octaves with incommensurable evolution and rise speeds.
	// Divergence-free and zero mean: on a flame ~30 cm wide there is room for many vortices,
	// so no net sideways push.
	float hot = smoothstep(0.05, 0.5, s.g);
	if (hot > 0.0 && pc.p3.w > 0.0) {
		float f1 = pc.p4.x;
		float f2 = intBitsToFloat(pc.info.z);
		vec3 q1 = pos * f1 - vec3(0.0, time * 9.0 * f1, 0.0); // rises at ~9 cells/s (~0.2 m/s at Medium quality)
		vec3 q2 = pos * f2 - vec3(0.0, time * 15.0 * f2, 0.0);
		vec3 tn = 1.5 * curl_noise_t(q1, time * 2.3, 0) + curl_noise_t(q2, time * 3.7 + 11.3, 1); // RMS ~0.6 per axis
		v.xyz += dt * pc.p3.w * hot * tn;
	}

	// Emitters: pyrolysis gas coming out of the log surface. A noise that rises with the
	// gas and meanwhile changes shape breaks the source into separate tongues; params.x already arrives
	// pulsed from the CPU, vel.w is the sudden jet (puff, resin pop, collapse).
	int count = pc.size.w;
	for (int i = 0; i < count; i++) {
		vec4 pr = emitters.e[i].pos_radius;
		vec3 dp = pos - pr.xyz;
		float r = pr.w;
		float d2 = dot(dp, dp);
		if (d2 < r * r) {
			vec4 ep = emitters.e[i].params;
			float d = sqrt(d2);
			float fall = 1.0 - smoothstep(0.3 * r, r, d);
			vec4 ev = emitters.e[i].vel;
			// rises with the outgoing gas (~0.35 m/s) and evolves: the tongues do not repeat
			vec3 qe = pos * 0.55 + vec3(ep.w * 13.7, -time * 4.5, ep.w * 5.1);
			float n = 0.5 + 0.9 * gnoised_t(qe, time * 1.9 + ep.w * 3.1, 7).x;
			n = smoothstep(0.25, 0.8, n);
			float jt = ev.w;
			float amt = fall * (0.2 + 0.8 * n) * (1.0 + 1.5 * jt);
			s.r += pc.p5.x * ep.x * amt * dt;
			s.g = max(s.g, pc.p5.z * ep.y * min(amt, 1.0));
			s.b += pc.p5.y * ep.z * amt * dt;
			s.a *= 1.0 - clamp(4.0 * dt * fall, 0.0, 1.0); // fresh air drawn in at the base
			vec3 jet = ev.xyz * ((0.6 + 0.8 * n) * (1.0 + 1.3 * jt));
			v.xyz = mix(v.xyz, jet, clamp(6.0 * dt * fall * max(max(ep.x, ep.z), 0.6 * jt), 0.0, 1.0));
		}
	}

	// Oxygen-limited combustion: the gas burns at the edges where fresh air enters,
	// so the flames become tall tongues instead of balls (diffusion flame).
	float ign = smoothstep(pc.p3.x * 0.6, pc.p3.x, s.g);
	float oxy = clamp(1.0 - s.a, 0.0, 1.0);
	float burned = s.r * (1.0 - exp(-pc.p1.x * ign * oxy * dt));
	s.r -= burned;
	s.g += burned * pc.p1.y;
	// Soot: more when the combustion is cold or air-poor (incomplete).
	s.b += burned * pc.p1.w * (1.0 + 2.0 * (1.0 - oxy) + 1.5 * (1.0 - clamp(s.g, 0.0, 1.0)));
	s.a += burned * pc.p4.z;

	// Cooling: radiation (T^4) + mixing with the air (linear).
	float T = s.g;
	s.g = max(0.0, T - dt * (pc.p1.z * T * T * T * T + pc.p5.w * T));

	// Dissipation.
	s.r *= exp(-pc.p2.w * dt);
	s.b *= exp(-pc.p2.y * dt);
	s.a *= exp(-pc.p3.y * dt);
	v.xyz *= exp(-pc.p2.x * dt);

	// Draft: at the mouth air always enters, so the smoke does not come out into the room. The room
	// air (slow, variable, zero mean) enters a bit sideways: it, not the
	// noise, makes the flame sway gently.
	if (id.z >= N.z - 2) {
		v.z = mix(v.z, min(v.z, -pc.p3.z), 0.5);
		v.x = mix(v.x, intBitsToFloat(pc.info.w), 0.3);
	}
	// Walls: bottom, sides and back closed. Top and front open.
	if (id.x == 0 || id.x == N.x - 1 || id.z == 0 || id.y == 0) {
		v.xyz = vec3(0.0);
	}
	// Exit at the top: it fades before the edge, which stays hidden in the flue.
	if (id.y >= N.y - 2) {
		s.rgb *= 0.85;
	}

	// Safeguards (fp16 overflows at 65504 -> inf -> NaN everywhere).
	float vl = length(v.xyz);
	if (vl > pc.p4.y) v.xyz *= pc.p4.y / vl;
	if (any(isnan(v)) || any(isinf(v))) v = vec4(0.0);
	if (any(isnan(s)) || any(isinf(s))) s = vec4(0.0);
	s = clamp(s, vec4(0.0), vec4(8.0, 3.0, 4.0, 1.0));
	v.w = 0.0;
	imageStore(vel_out, id, v);
	imageStore(scal_out, id, s);
}
