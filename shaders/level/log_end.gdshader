// Teste dei tronchi della casetta viste da fuori (sporgenze agli angoli, travi
// dei timpani): legno di testa ingrigito dalle intemperie, anelli, crepe
// radiali da stagionatura, la corteccia rimasta sul bordo.
// La mesh (cabin_exterior.gd) dà UV = posizione nel disco (-1..1) e
// UV2.x = numero casuale del tronco.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform vec3 wood_light : source_color = vec3(0.56, 0.47, 0.37);
uniform vec3 wood_dark : source_color = vec3(0.33, 0.26, 0.19);
uniform vec3 weather_grey : source_color = vec3(0.44, 0.42, 0.39);
uniform vec3 bark_color : source_color = vec3(0.16, 0.12, 0.09);

varying vec2 v_uv;
varying float v_seed;
varying vec3 v_pos;

float hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), u.x),
			mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), u.x), u.y);
}

vec3 bump_normal(vec3 pos, vec3 n, float h, float strength) {
	vec3 dpdx = dFdx(pos);
	vec3 dpdy = dFdy(pos);
	float dhdx = dFdx(h);
	float dhdy = dFdy(h);
	vec3 r1 = cross(dpdy, n);
	vec3 r2 = cross(n, dpdx);
	float det = dot(dpdx, r1);
	vec3 grad = sign(det) * (dhdx * r1 + dhdy * r2) * strength;
	return normalize(abs(det) * n - grad);
}

void vertex() {
	v_uv = UV;
	v_seed = UV2.x;
	v_pos = VERTEX;
}

void fragment() {
	// il midollo non è mai al centro esatto
	vec2 pith = vec2(hash11(v_seed * 17.0) - 0.5, hash11(v_seed * 29.0) - 0.5) * 0.3;
	vec2 p = v_uv - pith;
	float r = length(p);
	float ang = atan(p.y, p.x);
	float warp = (vnoise2(vec2(ang * 3.0, r * 4.0) + v_seed * 13.0) - 0.5) * 0.08;
	float rings = fract((r + warp) * (9.0 + 5.0 * hash11(v_seed * 7.0)));
	float late = smoothstep(0.6, 0.92, rings);
	vec3 col = mix(wood_light, wood_dark, late * 0.7);
	// crepe radiali: due o tre spicchi scuri che partono dal bordo
	float crack = 0.0;
	for (int k = 0; k < 3; k++) {
		float fk = float(k);
		float a0 = hash11(v_seed * 31.0 + fk * 5.3) * 6.2831;
		float da = abs(mod(ang - a0 + 3.14159, 6.2831) - 3.14159);
		float w = 0.035 * smoothstep(0.15, 1.0, r) * hash11(v_seed * 3.0 + fk);
		crack = max(crack, 1.0 - smoothstep(w * 0.3, w + 0.004, da));
	}
	// testa esposta: ingrigita, più scura al bordo e in basso (l'acqua cola lì)
	float weather = 0.55 + 0.3 * vnoise2(v_uv * 3.0 + v_seed * 9.0);
	col = mix(col, weather_grey * (0.85 + 0.3 * vnoise2(v_uv * 25.0)), weather);
	col *= 0.82 + 0.18 * smoothstep(-1.0, 0.4, v_uv.y);
	col = mix(col, col * 0.25, crack);
	// corteccia sul bordo
	float rim = smoothstep(0.86, 0.95, length(v_uv));
	col = mix(col, bark_color * (0.8 + 0.4 * vnoise2(v_uv * 30.0)), rim);
	float h = -crack * 0.004 + (vnoise2(v_uv * 40.0) - 0.5) * 0.0015 - late * 0.0006 + rim * 0.003;
	ALBEDO = col;
	ROUGHNESS = 0.88 - 0.05 * late;
	NORMAL = bump_normal(VERTEX, NORMAL, h, 1.0);
}
