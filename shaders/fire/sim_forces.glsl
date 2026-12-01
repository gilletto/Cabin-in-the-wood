#[compute]
#version 450
// Forze e chimica di una cella: vorticity confinement, galleggiamento, turbolenza,
// emettitori (gas di pirolisi dai ciocchi), combustione limitata dall'ossigeno,
// raffreddamento, dissipazione, pareti, tiraggio della bocca e protezioni numeriche.
// Scalari: r combustibile gassoso, g temperatura (1 = 1000 K sopra l'ambiente),
// b fumo/fuliggine, a prodotti di combustione (aria senza ossigeno, 0..1).

#include "sim_common.glsli"

layout(set = 0, binding = 0, rgba16f) uniform restrict readonly image3D vel_in;
layout(set = 0, binding = 1, rgba16f) uniform restrict readonly image3D scal_in;
layout(set = 0, binding = 2, rgba16f) uniform restrict readonly image3D curl_in;
layout(set = 0, binding = 3, rg16f) uniform restrict readonly image3D obs_in;
layout(set = 0, binding = 4, rgba16f) uniform restrict writeonly image3D vel_out;
layout(set = 0, binding = 5, rgba16f) uniform restrict writeonly image3D scal_out;

struct Emitter {
	vec4 pos_radius; // centro (celle), raggio (celle)
	vec4 params;     // combustibile 0..1, calore 0..1, fumo 0..1, seme
	vec4 vel;        // velocità del gas uscente (celle/s), -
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
		// Dentro un ciocco: niente moto, ma gli scalari si estrapolano dai vicini fluidi.
		// Se fossero zero, ogni ritraccia che sfiora il ciocco pescherebbe gas freddo e la
		// fiamma morirebbe proprio dove dovrebbe lambire il legno.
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

	// Vorticity confinement (Fedkiw 2001): f = eps * h * (N x w); in celle h = 1.
	// Selettivo in scala: il peso |grad|w|| / |w| ~ 1/raggio del vortice (in celle) lascia
	// intera la spinta ai riccioli di 1-2 celle e la toglie ai vortici grandi, che
	// altrimenti crescono fino a far ondeggiare tutto il fuoco come col vento. E solo nel
	// gas caldo: l'aria fredda attorno non deve accumulare rotazione.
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

	// Galleggiamento di Boussinesq: il gas caldo sale, la fuliggine pesa un poco.
	v.y += dt * (pc.p0.z * s.g - pc.p2.z * s.b);

	// Turbolenza dove il gas è caldo: rotore di un rumore che EVOLVE (non un nastro che
	// scorre), due ottave con velocità di evoluzione e di salita non commensurabili.
	// A divergenza nulla e media zero: su una fiamma larga ~30 cm ci stanno molti vortici,
	// quindi nessuna spinta netta di lato.
	float hot = smoothstep(0.05, 0.5, s.g);
	if (hot > 0.0 && pc.p3.w > 0.0) {
		float f1 = pc.p4.x;
		float f2 = intBitsToFloat(pc.info.z);
		vec3 q1 = pos * f1 - vec3(0.0, time * 9.0 * f1, 0.0); // sale a ~9 celle/s (~0.2 m/s a qualità Media)
		vec3 q2 = pos * f2 - vec3(0.0, time * 15.0 * f2, 0.0);
		vec3 tn = 1.5 * curl_noise_t(q1, time * 2.3, 0) + curl_noise_t(q2, time * 3.7 + 11.3, 1); // RMS ~0.6 per asse
		v.xyz += dt * pc.p3.w * hot * tn;
	}

	// Emettitori: gas di pirolisi che esce dalla superficie del ciocco. Un rumore che sale col
	// gas e intanto cambia forma spezza la sorgente in lingue separate; params.x arriva già
	// pulsato dalla CPU, vel.w è il getto improvviso (sbuffo, scoppio di resina, crollo).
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
			// sale con il gas uscente (~0.35 m/s) ed evolve: le lingue non si ripetono
			vec3 qe = pos * 0.55 + vec3(ep.w * 13.7, -time * 4.5, ep.w * 5.1);
			float n = 0.5 + 0.9 * gnoised_t(qe, time * 1.9 + ep.w * 3.1, 7).x;
			n = smoothstep(0.25, 0.8, n);
			float jt = ev.w;
			float amt = fall * (0.2 + 0.8 * n) * (1.0 + 1.5 * jt);
			s.r += pc.p5.x * ep.x * amt * dt;
			s.g = max(s.g, pc.p5.z * ep.y * min(amt, 1.0));
			s.b += pc.p5.y * ep.z * amt * dt;
			s.a *= 1.0 - clamp(4.0 * dt * fall, 0.0, 1.0); // aria fresca richiamata alla base
			vec3 jet = ev.xyz * ((0.6 + 0.8 * n) * (1.0 + 1.3 * jt));
			v.xyz = mix(v.xyz, jet, clamp(6.0 * dt * fall * max(max(ep.x, ep.z), 0.6 * jt), 0.0, 1.0));
		}
	}

	// Combustione limitata dall'ossigeno: il gas brucia sui bordi dove entra aria fresca,
	// così le fiamme diventano lingue alte invece di palle (fiamma di diffusione).
	float ign = smoothstep(pc.p3.x * 0.6, pc.p3.x, s.g);
	float oxy = clamp(1.0 - s.a, 0.0, 1.0);
	float burned = s.r * (1.0 - exp(-pc.p1.x * ign * oxy * dt));
	s.r -= burned;
	s.g += burned * pc.p1.y;
	// Fuliggine: di più quando la combustione è fredda o povera d'aria (incompleta).
	s.b += burned * pc.p1.w * (1.0 + 2.0 * (1.0 - oxy) + 1.5 * (1.0 - clamp(s.g, 0.0, 1.0)));
	s.a += burned * pc.p4.z;

	// Raffreddamento: irraggiamento (T^4) + mescolamento con l'aria (lineare).
	float T = s.g;
	s.g = max(0.0, T - dt * (pc.p1.z * T * T * T * T + pc.p5.w * T));

	// Dissipazione.
	s.r *= exp(-pc.p2.w * dt);
	s.b *= exp(-pc.p2.y * dt);
	s.a *= exp(-pc.p3.y * dt);
	v.xyz *= exp(-pc.p2.x * dt);

	// Tiraggio: alla bocca l'aria entra sempre, così il fumo non esce nella stanza. L'aria
	// della stanza (lenta, variabile, media zero) entra un po' di sbieco: è lei, non il
	// rumore, a far ondeggiare piano la fiamma.
	if (id.z >= N.z - 2) {
		v.z = mix(v.z, min(v.z, -pc.p3.z), 0.5);
		v.x = mix(v.x, intBitsToFloat(pc.info.w), 0.3);
	}
	// Pareti: fondo, lati e retro chiusi. Sopra e davanti aperti.
	if (id.x == 0 || id.x == N.x - 1 || id.z == 0 || id.y == 0) {
		v.xyz = vec3(0.0);
	}
	// Uscita in cima: svanisce prima del bordo, che resta nascosto nella canna fumaria.
	if (id.y >= N.y - 2) {
		s.rgb *= 0.85;
	}

	// Protezioni (fp16 trabocca a 65504 -> inf -> NaN ovunque).
	float vl = length(v.xyz);
	if (vl > pc.p4.y) v.xyz *= pc.p4.y / vl;
	if (any(isnan(v)) || any(isinf(v))) v = vec4(0.0);
	if (any(isnan(s)) || any(isinf(s))) s = vec4(0.0);
	s = clamp(s, vec4(0.0), vec4(8.0, 3.0, 4.0, 1.0));
	v.w = 0.0;
	imageStore(vel_out, id, v);
	imageStore(scal_out, id, s);
}
