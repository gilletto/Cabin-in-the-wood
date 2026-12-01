// Frammento comune di stream_water_mid e stream_water_high (lettura dello schermo).
// Questi due shader hanno fog_disabled: il fondo letto dallo schermo ha già la sua
// nebbia, e rimetterla sopra faceva l'acqua lattiginosa. Solo il riflesso non ne
// ha: si spegne piano con la distanza, dove la nebbia vera lo coprirebbe.

// Distanza (vista) fra la superficie dell'acqua e ciò che sta dietro, a un SCREEN_UV.
float thickness_at(vec2 suv, float water_z, mat4 inv_proj) {
	float d = texture(depth_tex, suv).r;
	vec4 v = inv_proj * vec4(suv * 2.0 - 1.0, d, 1.0);
	v.xyz /= v.w;
	return -v.z - water_z;
}

void fragment() {
	float spd = mix(0.3, 1.0, v_data.b);
	vec3 n = ripple_normal(UV, spd);
	NORMAL_MAP = n * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = ripple_strength * (0.7 + 0.5 * spd);
	float water_z = -VERTEX.z;
	float thick = thickness_at(SCREEN_UV, water_z, INV_PROJECTION_MATRIX);
	// rifrazione: lo spostamento cresce con lo spessore; se il punto spostato sta
	// davanti all'acqua (un sasso, la riva) si torna al punto diritto
	vec2 off = n.xy * refraction * clamp(thick * 3.0, 0.0, 1.0);
	vec2 suv = SCREEN_UV + off;
	float thick_r = thickness_at(suv, water_z, INV_PROJECTION_MATRIX);
	if (thick_r < 0.0) {
		suv = SCREEN_UV;
		thick_r = thick;
	}
	float t = max(thick_r, 0.0);
#ifdef WATER_HIGH
	vec3 bed = textureLod(screen_tex, suv, clamp(t * 5.0, 0.0, 3.0)).rgb;
	// caustiche: dove sta il fondo nel mondo, un disegno di luce che si muove
	float dz = texture(depth_tex, suv).r;
	vec4 vp = INV_PROJECTION_MATRIX * vec4(suv * 2.0 - 1.0, dz, 1.0);
	vp.xyz /= vp.w;
	vec3 wp = (INV_VIEW_MATRIX * vec4(vp.xyz, 1.0)).xyz;
	vec2 cuv = wp.xz * 0.55;
	float c1 = texture(caustic_tex, cuv + vec2(TIME * 0.05, TIME * 0.03)).r;
	float c2 = texture(caustic_tex, cuv * 1.37 - vec2(TIME * 0.04, -TIME * 0.06)).r;
	// solo dove i due disegni si incrociano: fili sottili, non un velo
	float caust = pow(c1 * c2, 6.0) * caustic_strength * exp(-t * 2.5) * smoothstep(0.0, 0.05, t);
	bed += bed * caustic_col * caust;
#else
	vec3 bed = texture(screen_tex, suv).rgb;
#endif
	vec3 trans = exp(-absorb * t);
	float spec;
	vec3 forest;
	float fres;
	water_reflection(n, NORMAL_MAP_DEPTH, NORMAL, TANGENT, BINORMAL, VIEW, INV_VIEW_MATRIX, spec, forest, fres);
	float foam = foam_at(UV, spd, v_data.g);
	float far = smoothstep(35.0, 130.0, water_z);
	forest *= 1.0 - far;
	spec *= 1.0 - 0.8 * far;
	foam *= 1.0 - far;
	// luce che attraversa l'acqua (già illuminata: niente seconda illuminazione),
	// più il riflesso del bosco
	EMISSION = (bed * mix(trans * (1.0 - fres), vec3(1.0), far) + forest) * (1.0 - foam);
	// l'acqua stessa: un po' di colore "dentro" dove è fonda, la schiuma sopra
	vec3 inner = mix(shallow_col, deep_col, 0.6) * (1.0 - trans.g) * 0.5 * (1.0 - far);
	ALBEDO = mix(inner, foam_col, foam) * look_tint;
	ROUGHNESS = mix(0.03, 0.45, foam);
	SPECULAR = mix(spec, 0.5, foam);
	// bordo morbido dove l'acqua incontra riva e sassi
	ALPHA = smoothstep(0.0, 0.03, thick);
}
