// Vento per alberi e piante del bosco (incluso da foliage, tree_bark, plant).
// Tre movimenti sommati, tutti nel sistema della mesh (prima della trasformazione):
//  - ondeggiamento dell'intero albero, più forte in alto (curva quadratica);
//  - oscillazione dei rami, sfasata per zona della chioma;
//  - tremolio delle foglie (solo dove leaf_flutter > 0).
// La raffica viaggia nel mondo: alberi vicini si muovono insieme, non all'unisono.
global uniform vec3 wind_dir = vec3(0.8, 0.0, 0.6);
global uniform float wind_strength = 0.6;

vec3 wind_offset(vec3 v, vec3 world_origin, float height, float phase, float bend, float branch, float leaf_flutter) {
	float t = TIME;
	vec3 wd = normalize(vec3(wind_dir.x, 0.0, wind_dir.z) + vec3(1e-4));
	// raffiche lente che attraversano il bosco
	float gust_phase = dot(world_origin.xz, wd.xz) * 0.035 - t * 0.55;
	float gust = 0.55 + 0.45 * sin(gust_phase) * sin(gust_phase * 0.37 + 1.3);
	float s = wind_strength * gust;
	float hn = clamp(v.y / max(height, 0.1), 0.0, 1.2);
	// tronco: si piega sotto vento e oscilla piano
	float sway = sin(t * 0.9 + phase) * 0.35 + 0.65;
	vec3 off = wd * (hn * hn) * bend * s * sway;
	off += cross(wd, vec3(0.0, 1.0, 0.0)) * (hn * hn) * bend * s * 0.25 * sin(t * 0.67 + phase * 1.7);
	// rami: zona per zona (dalla posizione nella chioma)
	float zone = dot(floor(v * 0.6), vec3(1.7, 3.1, 2.3));
	float br = sin(t * 1.9 + zone + phase) * branch * s * hn;
	off += vec3(br * 0.6, br * 0.25, br * 0.5);
	// foglie: tremolio veloce e piccolo
	if (leaf_flutter > 0.0) {
		float lf = sin(t * 7.3 + dot(v, vec3(13.1, 7.7, 11.3)) + phase) * leaf_flutter * (0.4 + s);
		off += vec3(lf, lf * 0.6, -lf * 0.8);
	}
	return off;
}

// Un albero scosso (preso da un albero che cade): INSTANCE_CUSTOM.w da 1 a 0 in
// pochi secondi; oscillazione forte in alto che si spegne.
vec3 shake_offset(vec3 v, float height, float phase, float shake) {
	if (shake <= 0.0) {
		return vec3(0.0);
	}
	float hn = clamp(v.y / max(height, 0.1), 0.0, 1.2);
	float a = shake * hn * hn * 0.9;
	return vec3(sin(TIME * 7.0 + phase) * a, sin(TIME * 11.0 + phase) * a * 0.2, cos(TIME * 6.1 + phase) * a);
}
