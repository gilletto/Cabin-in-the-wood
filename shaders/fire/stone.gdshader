// Fireplace masonry: irregular stones with mortar, fire bricks, slabs.
// All procedural: the pattern comes from the position in the fireplace's local
// system (the meshes are built in those coordinates), projected onto the
// dominant plane of the face. Relief computed with finite differences of the height
// (domed stone, recessed mortar), soot that rises in the firebox and
// a dark stain above the mouth.
// Optional: photographic texture (CC0) on the stones (detail_mix > 0), shifted
// for each stone so they do not repeat; mortar, soot and ash stay on top.
// "Stylised" rendering with stylize > 0. With the default values the result is
// identical to the procedural-only version.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform int style = 0;              // 0 split stone, 1 fire bricks, 2 slabs
uniform float stone_size = 0.16;    // average side of the stone (m)
uniform float mortar_width = 0.011; // half width of the joint (m)
uniform float stone_relief = 0.012; // how much the stone protrudes from the mortar (m)
uniform vec3 stone_a : source_color = vec3(0.50, 0.47, 0.43);
uniform vec3 stone_b : source_color = vec3(0.37, 0.35, 0.33);
uniform vec3 stone_c : source_color = vec3(0.55, 0.46, 0.36);
uniform vec3 mortar_color : source_color = vec3(0.56, 0.52, 0.46);
uniform float seed = 0.0;
uniform float bump_strength = 1.0;

// soot: inside the firebox (inner = 1) and stain above the mouth (outer)
uniform float soot_inner = 0.0;
uniform float soot_outer = 0.0;
uniform float ash_floor = 0.0;      // firebox floor: light ash + soot
uniform vec3 soot_color : source_color = vec3(0.022, 0.020, 0.019);
uniform vec3 ash_color : source_color = vec3(0.33, 0.31, 0.29);
uniform float floor_y = 0.18;
uniform float open_top = 0.93;
uniform float open_half = 0.45;
uniform float back_z = 0.06;
uniform float flue_dark_y = 9.0;    // above this height the flue goes to black

// --- detail texture (look preset); only on the stones, the mortar stays procedural ---
uniform sampler2D detail_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_normal : hint_normal, filter_linear_mipmap, repeat_enable; // anisotropic only on the colour
uniform sampler2D detail_arm : filter_linear_mipmap, repeat_enable; // R = AO, G = roughness, B = metallic
uniform float detail_mix = 0.0;              // 0 = procedural only, 1 = the texture rules
uniform float detail_tile = 0.5;             // metres per repetition of the texture
uniform float detail_normal_strength = 1.0;  // 0 = the normal map is not even read
uniform float detail_use_arm = 1.0;          // 0 = no AO/roughness reading (Low quality)
uniform vec3 detail_tint : source_color = vec3(1.0);
// 0..1: flatter and softer colours, less relief and noise, more regular joints
uniform float stylize = 0.0;

varying vec3 v_pos;
varying vec3 v_nrm;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.xx + p3.yz) * p3.zy);
}

float vnoise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), u.x),
			mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm2(vec2 p) {
	float s = 0.0;
	float a = 0.5;
	for (int k = 0; k < 4; k++) {
		s += a * vnoise2(p);
		p = p * 2.03 + vec2(7.1, 3.7);
		a *= 0.5;
	}
	return s;
}

// Voronoi with distance from the cell edge (Quilez two-pass method).
// Returns (distance from the edge, cell id x, cell id y) in cell units.
vec3 voronoi_border(vec2 x, float jitter) {
	vec2 n = floor(x);
	vec2 f = fract(x);
	vec2 mg = vec2(0.0);
	vec2 mr = vec2(0.0);
	float md = 8.0;
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 g = vec2(float(i), float(j));
			vec2 o = 0.5 + (hash22(n + g + seed) - 0.5) * jitter;
			vec2 r = g + o - f;
			float d = dot(r, r);
			if (d < md) {
				md = d;
				mr = r;
				mg = g;
			}
		}
	}
	md = 8.0;
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 g = mg + vec2(float(i), float(j));
			vec2 o = 0.5 + (hash22(n + g + seed) - 0.5) * jitter;
			vec2 r = g + o - f;
			vec2 dr = r - mr;
			if (dot(dr, dr) > 0.00001) {
				md = min(md, dot(0.5 * (mr + r), normalize(dr)));
			}
		}
	}
	return vec3(md, n + mg);
}

// The masonry pattern in the (u, v) plane in metres.
// Returns (height in metres, joint 0..1, stone id hash 0..1, variation)
vec4 masonry(vec2 uv) {
	if (style == 1) {
		// fire bricks with staggered joints
		float bw = 0.225;
		float bh = 0.072;
		float row = floor(uv.y / bh);
		float uu = uv.x / bw + 0.5 * mod(row, 2.0);
		float col = floor(uu);
		vec2 f = vec2(fract(uu) * bw, fract(uv.y / bh) * bh);
		float ex = min(f.x, bw - f.x);
		float ey = min(f.y, bh - f.y);
		float e = min(ex, ey);
		float id = hash12(vec2(col, row) + seed * 3.1);
		float mortar = 1.0 - smoothstep(mortar_width * 0.55, mortar_width * 0.55 + 0.003, e);
		float h = stone_relief * smoothstep(0.0, 0.012, e - mortar_width * 0.55);
		h += 0.0015 * (vnoise2(uv * 90.0) - 0.5);
		return vec4(h, mortar, id, fbm2(uv * 14.0 + id * 9.0));
	}
	float size = stone_size;
	float jit = 0.85;
	vec2 aniso = vec2(0.72, 1.0); // stones wider than tall
	if (style == 2) {
		jit = 0.6;
		aniso = vec2(0.8, 0.8);
	}
	// irregular edges: domain warping
	vec2 w = vec2(fbm2(uv * 9.0 + seed), fbm2(uv * 9.0 + 17.3 + seed)) - 0.5;
	vec2 p = (uv + w * size * 0.28) * aniso / size;
	vec3 vb = voronoi_border(p, jit);
	float e = vb.x * size; // distance from the edge in metres (approximately)
	float id = hash12(vb.yz + seed * 1.7);
	float mw = mortar_width * (0.8 + 0.5 * vnoise2(uv * 25.0) * (1.0 - stylize) + 0.25 * stylize);
	float mortar = 1.0 - smoothstep(mw, mw + 0.004, e);
	// domed stone: rises quickly from the joint and then stays almost flat
	float dome = smoothstep(mw * 0.5, mw + size * 0.13, e);
	float face = fbm2(uv * 22.0 + id * 31.0); // split face, irregular
	float h = stone_relief * (dome * (0.75 + 0.5 * face));
	h += 0.0012 * (vnoise2(uv * 140.0) - 0.5) * (1.0 - mortar); // grain
	h += 0.0006 * (vnoise2(uv * 220.0) - 0.5) * mortar;         // sand in the mortar
	return vec4(h, mortar, id, face);
}

void vertex() {
	v_pos = VERTEX;
	v_nrm = NORMAL;
}

void fragment() {
	vec3 n = normalize(v_nrm);
	vec3 an = abs(n);
	vec2 uv;
	vec3 t1;
	vec3 t2;
	if (an.y >= an.x && an.y >= an.z) {
		uv = v_pos.xz;
		t1 = vec3(1.0, 0.0, 0.0);
		t2 = vec3(0.0, 0.0, 1.0);
	} else if (an.x >= an.z) {
		uv = vec2(v_pos.z, v_pos.y);
		t1 = vec3(0.0, 0.0, 1.0);
		t2 = vec3(0.0, 1.0, 0.0);
	} else {
		uv = v_pos.xy;
		t1 = vec3(1.0, 0.0, 0.0);
		t2 = vec3(0.0, 1.0, 0.0);
	}
	vec4 m = masonry(uv);
	// relief: finite differences (stable even up close, no 2x2 blocks)
	float eps = 0.0025;
	float hx = masonry(uv + vec2(eps, 0.0)).x;
	float hy = masonry(uv + vec2(0.0, eps)).x;
	vec2 g = vec2(hx - m.x, hy - m.x) / eps * bump_strength * (1.0 - 0.6 * stylize);
	vec3 nm = normalize(n - g.x * t1 - g.y * t2);
	float flat_k = 1.0 - stylize;
	float id = m.z;
	vec3 t_alb = vec3(1.0);
	vec3 t_arm = vec3(1.0);
	float dm = 0.0; // how much the texture rules here (zero in the joints)
	if (detail_mix > 0.001) {
		dm = detail_mix * (1.0 - m.y);
		// every stone takes a different piece of the photo
		vec2 tc = (uv + vec2(id * 7.31, fract(id * 13.7) * 5.17)) / detail_tile;
		// plain texture(): the coordinate jumps only on the edge between two stones,
		// which is mortar (dm = 0), so the wrong mip is not seen there
		t_alb = texture(detail_albedo, tc).rgb;
		if (detail_use_arm > 0.5) {
			t_arm = texture(detail_arm, tc).rgb;
		} else {
			t_arm = vec3(1.0, 0.82, 0.0);
		}
		if (detail_normal_strength > 0.001) {
			vec2 t_n = (texture(detail_normal, tc).rg * 2.0 - 1.0) * detail_normal_strength;
			// U along t1, V along t2; green of the OpenGL normal map = toward decreasing V
			nm = normalize(nm + (t1 * t_n.x - t2 * t_n.y) * dm);
		}
	}
	NORMAL = normalize((VIEW_MATRIX * (MODEL_MATRIX * vec4(nm, 0.0))).xyz);

	vec3 col = mix(stone_a, stone_b, smoothstep(0.2, 0.8, id));
	col = mix(col, stone_c, step(0.82, fract(id * 7.31)) * 0.8);
	vec3 base = col;
	col *= 0.82 + 0.36 * m.w * flat_k + 0.18 * stylize;
	if (detail_mix < 0.999) { // with the full photo this noise is not seen: skipped
		col *= 0.9 + 0.2 * vnoise2(uv * 60.0 + id * 5.0) * flat_k + 0.1 * stylize;
	}
	if (detail_mix > 0.001) {
		// colour of the photo with the stone-to-stone variation of the procedural one:
		// all the brightness, only a bit of the tint (the photo already has its own colour)
		const vec3 LUM = vec3(0.2126, 0.7152, 0.0722);
		float base_l = max(dot(base, LUM), 0.005);
		vec3 hue = mix(vec3(1.0), base / base_l, 0.3);
		vec3 vary = hue * (base_l / max(dot((stone_a + stone_b) * 0.5, LUM), 0.005));
		col = mix(col, t_alb * detail_tint * vary, detail_mix);
	}
	vec3 mcol = mortar_color * (0.85 + 0.3 * vnoise2(uv * 40.0) * flat_k + 0.15 * stylize);
	col = mix(col, mcol, m.y);
	float ao = mix(1.0, 0.55, m.y) * (0.75 + 0.25 * smoothstep(0.0, stone_relief, m.x));
	if (detail_mix > 0.001) {
		ao *= mix(1.0, t_arm.r, dm);
	}
	if (stylize > 0.001) {
		// pastel colours: slightly desaturated and lighter (before the soot)
		float l = dot(col, vec3(0.299, 0.587, 0.114));
		col = mix(col, mix(vec3(l), col, 0.8) * 1.08, stylize);
	}

	float y = v_pos.y;
	float soot = 0.0;
	if (soot_inner > 0.0) {
		// rises with height, denser at the bottom and in the centre; in patches
		float hgt = smoothstep(floor_y + 0.02, open_top + 0.05, y);
		float center = 1.0 - smoothstep(0.1, open_half + 0.1, abs(v_pos.x));
		float back = 1.0 - smoothstep(back_z, back_z + 0.45, v_pos.z);
		float patchy = fbm2(uv * 7.0 + 3.0);
		// years of fire: the fire brick is almost black, only at the bottom and in patches
		// the brick shows through (with the flame close it must stay dark, not bright red)
		soot = clamp(0.8 + 0.6 * hgt * (0.6 + 0.4 * center) + 0.2 * back + 0.45 * (patchy - 0.5), 0.0, 1.0);
		soot = mix(soot, 1.0, smoothstep(open_top - 0.1, open_top + 0.3, y));
		soot *= soot_inner;
	}
	if (soot_outer > 0.0 && y > open_top - 0.02) {
		// stain above the mouth: the smoke that "licks" the lintel
		float dx = v_pos.x / (open_half * 0.85);
		float dy = (y - open_top) / 0.42;
		float streak = vnoise2(vec2(v_pos.x * 30.0, y * 3.0));
		float s = exp(-dx * dx * 1.6) * (1.0 - smoothstep(0.0, 1.0, dy + 0.3 * (streak - 0.5)));
		soot = max(soot, s * soot_outer * (0.55 + 0.45 * fbm2(uv * 6.0)));
	}
	// the soot covers the stone more than the raised mortar... and the opposite in the joints
	vec3 sc = soot_color * (0.8 + 0.4 * vnoise2(uv * 50.0));
	col = mix(col, sc, soot * (0.92 + 0.08 * m.y));
	if (ash_floor > 0.0) {
		float ashm = smoothstep(0.35, 0.75, fbm2(uv * 11.0 + 5.0));
		float centre = 1.0 - smoothstep(0.15, open_half, abs(v_pos.x));
		col = mix(col, ash_color * (0.8 + 0.4 * vnoise2(uv * 120.0)), ash_floor * clamp(ashm * 0.8 + centre * 0.35, 0.0, 0.85));
	}
	// the flue disappears into the dark
	col *= 1.0 - smoothstep(flue_dark_y - 0.35, flue_dark_y, y);

	ALBEDO = col;
	float rough = 0.82 + 0.12 * soot + 0.1 * m.y - 0.08 * (1.0 - m.w);
	if (detail_mix > 0.001) {
		// photo roughness on the clean stone; soot and joints stay matte
		rough = mix(rough, t_arm.g + 0.12 * soot, dm);
	}
	ROUGHNESS = clamp(rough, 0.0, 1.0);
	SPECULAR = mix(0.35, 0.15, soot);
	AO = ao;
	AO_LIGHT_AFFECT = 0.35;
}
