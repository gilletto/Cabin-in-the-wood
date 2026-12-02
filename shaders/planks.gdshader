// Procedural wooden boards (table, floor, wall, table legs).
// Convention: grain along local X, boards side by side along local Z,
// visible face toward local +Y. Each board "comes" from a different log.
// Optional: photographic texture (CC0) in place of the procedural color
// (detail_mix > 0) and "stylized" rendering (stylize > 0). With the default values
// the result is identical to the procedural-only version.
shader_type spatial;

uniform float plank_width = 0.125;
uniform float plank_offset = 0.0;
uniform float seam_width = 0.0016;
uniform vec3 light_color : source_color = vec3(0.6, 0.44, 0.29);
uniform vec3 dark_color : source_color = vec3(0.4, 0.27, 0.16);
uniform float ring_density = 110.0;
uniform float seed = 1.0;
uniform float roughness_base = 0.62;

// --- detail textures (look presets) ---
uniform sampler2D detail_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_normal : hint_normal, filter_linear_mipmap, repeat_enable; // anisotropic only on the color
uniform sampler2D detail_arm : filter_linear_mipmap, repeat_enable; // R = AO, G = roughness, B = metallic
uniform float detail_mix = 0.0;              // 0 = procedural only, 1 = the texture rules
uniform float detail_tile = 0.5;             // meters per texture repetition
uniform float detail_normal_strength = 1.0;  // 0 = the normal map is not even read
uniform float detail_use_arm = 1.0;          // 0 = no AO/roughness read (Low quality)
uniform vec3 detail_tint : source_color = vec3(1.0);
// If the texture already contains boards (e.g. wood_floor_worn: 13 boards per
// repetition, first joint at v = 0.034) each of our boards uses a SINGLE board of the
// texture, so the photo's joints do not fall in the middle of ours.
// 0 = continuous texture (grain without joints).
uniform float detail_boards = 0.0;
uniform float detail_board_phase = 0.0;      // v (0..1) of the texture's first joint
// The photo's grain runs along V (vertical in the image, e.g. rough_wood)
// instead of along U (wood_table_worn, wood_floor_worn): the axes are swapped.
uniform bool detail_grain_v = false;
// 0..1: flatter and softer colors, less noise, cleaner joints
uniform float stylize = 0.0;

varying vec3 v_pos;
varying vec3 v_nrm;

float hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

float hash13(vec3 p3) {
	p3 = fract(p3 * 0.1031);
	p3 += dot(p3, p3.zyx + 31.32);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	vec3 u = f * f * (3.0 - 2.0 * f);
	float n000 = hash13(i);
	float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
	float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
	float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
	float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
	float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
	float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
	float n111 = hash13(i + vec3(1.0, 1.0, 1.0));
	return mix(mix(mix(n000, n100, u.x), mix(n010, n110, u.x), u.y),
			mix(mix(n001, n101, u.x), mix(n011, n111, u.x), u.y), u.z);
}

float fbm(vec3 p) {
	float s = 0.0;
	float a = 0.5;
	for (int k = 0; k < 3; k++) {
		s += a * vnoise(p);
		p = p * 2.07 + vec3(11.3, 5.7, 3.1);
		a *= 0.5;
	}
	return s;
}

void vertex() {
	v_pos = VERTEX;
	v_nrm = NORMAL;
}

void fragment() {
	vec3 p = v_pos;
	float u = p.z / plank_width + plank_offset;
	float idx = floor(u);
	float r1 = hash11(idx * 1.37 + seed * 7.13);
	float r2 = hash11(idx * 3.11 + seed * 1.91);
	float r3 = hash11(idx * 5.77 + seed * 3.33);
	float along = p.x + r3 * 10.0;
	// joints between the boards
	float fu = fract(u);
	float edge = min(fu, 1.0 - fu) * plank_width;
	float seam = 1.0 - smoothstep(seam_width * 0.4, seam_width, edge);
	// how much the photo rules here: the board ends (grain facing the viewer)
	// keep the procedural rings
	vec3 nl = normalize(v_nrm);
	vec3 an = abs(nl);
	float dm = 0.0;
	if (detail_mix > 0.001) {
		dm = detail_mix * (1.0 - smoothstep(0.55, 0.8, an.x));
	}
	vec3 col = vec3(0.0);
	float rough = 0.0;
	// procedural pattern: skipped where the photo covers it entirely (faces and sides)
	if (dm < 0.999) {
		// center of this board's rings (under the visible face)
		float cz = (idx + 0.5 - plank_offset + (r1 - 0.5) * 1.2) * plank_width;
		float cy = -0.12 - r2 * 0.4;
		float rr = length(vec2(p.y - cy, p.z - cz));
		float warp = fbm(vec3(along * 2.5, p.y * 18.0, p.z * 18.0)) - 0.5;
		float ring = fract((rr + warp * 0.012) * ring_density * (0.75 + 0.5 * r3));
		float late = smoothstep(0.55, 0.9, ring) * (1.0 - smoothstep(0.95, 1.0, ring));
		// stylized: less contrast between the rings and less noise
		float flat_k = 1.0 - stylize;
		col = mix(light_color, dark_color, late * 0.85 * (1.0 - 0.5 * stylize));
		float fib = vnoise(vec3(along * 30.0, p.y * 420.0, p.z * 420.0));
		col *= 1.0 - 0.14 * (1.0 - 0.7 * stylize) * (fib - 0.5);
		col *= mix(0.82 + 0.32 * r1, 0.9 + 0.16 * r1, stylize);
		col *= 0.88 + 0.24 * fbm(vec3(along * 3.0, p.y * 6.0, p.z * 6.0) + vec3(seed)) * flat_k + 0.12 * stylize;
		rough = roughness_base + 0.25 * (1.0 - 0.6 * stylize) * (vnoise(p * 30.0) - 0.5);
	}
	if (dm > 0.0) {
		bool top = an.y >= an.z;
		// transverse coordinate in meters: from the board center (face) or the thickness (side)
		float across = top ? (fu - 0.5) * plank_width : p.y;
		vec2 tc;
		if (detail_boards > 0.5) {
			// one texture board for each of our boards, away from its joints:
			// the width of our board is rescaled onto 84% of the photo's
			float j = floor(r2 * detail_boards);
			float off = top ? (fu - 0.5) * (0.84 / detail_boards) : clamp(across / detail_tile, -0.42 / detail_boards, 0.42 / detail_boards);
			tc = vec2(along / detail_tile, detail_board_phase + (j + 0.5) / detail_boards + off);
		} else {
			tc = vec2(along, across + r2 * 5.3) / detail_tile;
		}
		if (detail_grain_v) {
			tc = tc.yx;
		}
		// plain texture(): where the coordinate jumps (the joints) the wrong
		// pixel stays under the joint's darkening
		vec3 t_alb = texture(detail_albedo, tc).rgb;
		vec3 t_arm = vec3(1.0, roughness_base, 0.0);
		if (detail_use_arm > 0.5) {
			t_arm = texture(detail_arm, tc).rgb;
		}
		// each board a bit different, as in the procedural one
		vec3 t_col = t_alb * detail_tint * (0.86 + 0.28 * r1) * mix(1.0, t_arm.r, 0.7);
		col = mix(col, t_col, dm);
		rough = mix(rough, t_arm.g, dm);
		if (detail_normal_strength > 0.001) {
			vec2 t_n = (texture(detail_normal, tc).rg * 2.0 - 1.0) * detail_normal_strength;
			// texture relief: U = grain (local X), V = transverse (local Z or Y)
			mat3 mv = mat3(VIEW_MATRIX) * mat3(MODEL_MATRIX);
			vec3 ax_u = normalize(mv * vec3(1.0, 0.0, 0.0));
			vec3 ax_v = normalize(mv * (top ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0)));
			if (detail_grain_v) {
				// photo U = transverse, V = grain
				NORMAL = normalize(NORMAL + (ax_v * t_n.x - ax_u * t_n.y) * dm);
			} else {
				NORMAL = normalize(NORMAL + (ax_u * t_n.x - ax_v * t_n.y) * dm);
			}
		}
	}
	col *= 1.0 - 0.7 * (1.0 - 0.3 * stylize) * seam;
	if (stylize > 0.001) {
		// pastel colors: slightly desaturated and lighter
		float l = dot(col, vec3(0.299, 0.587, 0.114));
		col = mix(col, mix(vec3(l), col, 0.8) * 1.08, stylize);
	}
	ALBEDO = col;
	ROUGHNESS = clamp(rough + 0.2 * seam, 0.0, 1.0);
}
