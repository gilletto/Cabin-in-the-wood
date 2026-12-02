// Volumetric wood grain.
// The color does not come from a "pasted" texture: it is computed from the
// 3D position of the point inside the log (rings around the pith, fibers
// along the local X axis). So every cut, hole or hollow shows the right grain.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform vec2 pith_yz = vec2(0.0365, 0.0);   // where the pith passes (axis along X)
uniform float log_radius = 0.065;
uniform float bark_thickness = 0.0045;
uniform float sapwood_width = 0.014;
uniform float ring_density = 210.0;         // rings per meter
uniform float ring_wobble = 0.0025;
uniform vec3 early_color : source_color = vec3(0.86, 0.71, 0.52);
uniform vec3 late_color : source_color = vec3(0.64, 0.44, 0.27);
uniform vec3 sap_color : source_color = vec3(0.92, 0.82, 0.65);
uniform vec3 bark_color : source_color = vec3(0.33, 0.25, 0.18);
uniform vec3 bark_dark : source_color = vec3(0.12, 0.09, 0.07);
uniform float fiber_strength = 0.12;
uniform float wood_roughness = 0.7;

// Photographic bark (optional, look presets): CC0 texture wrapped
// around the log with a cylindrical projection (no UVs on the piece).
// Only on the outer surface of the bark: the cut faces that
// cross the bark layer keep the procedural ring.
// With bark_tex_mix = 0 nothing is sampled: same look and cost as always.
uniform sampler2D bark_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
// normal map without anisotropic filter: on the bark it is not visible and costs bandwidth
uniform sampler2D bark_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D bark_arm : filter_linear_mipmap, repeat_enable;
uniform float bark_tex_mix = 0.0;
uniform float bark_tile = 0.12;           // meters of bark per repetition
uniform float bark_normal_strength = 1.0;  // 0 = the normal map is not even read
uniform float bark_use_arm = 1.0;          // 0 = no AO/roughness read (Low quality)
// photo color correction: desaturation (0..1, which also removes the green
// of the moss: green no longer exceeds red) and a tint that multiplies it.
// The default values change nothing.
uniform vec3 bark_tint : source_color = vec3(1.0);
uniform float bark_desat = 0.0;
// 0..1: softer, "drawn" wood (fewer fibers and spots, fainter rings,
// light color a bit warmer, flatter bark). 0 = as always.
uniform float stylize = 0.0;

// The detached cut-outs use the same material: with this offset
// the grain stays continuous with the piece they come from.
instance uniform vec3 grain_offset = vec3(0.0);
// 0 on the sample spoon: no pencil marks
instance uniform float marks_on = 1.0;

// Guide shape as "pencil" marks on the wood (3D texture: distance from the
// shape in voxels, + outside, up to ~10). Graphite-gray outline where the
// surface meets the shape, blue contour lines (how much is missing), and
// red only for the error: where it was carved into the shape.
uniform float guide_marks = 0.0;
uniform sampler3D guide_tex : filter_linear, repeat_disable;
uniform sampler2D guide_top : filter_linear, repeat_disable;  // shape seen from above (x, z)
uniform sampler2D guide_side : filter_linear, repeat_disable; // side profile (x, y)
uniform sampler2D guide_end : filter_linear, repeat_disable;  // shape seen from the end (y, z)
uniform vec3 guide_origin = vec3(0.0);
uniform vec3 guide_dims = vec3(1.0);
uniform float guide_voxel = 0.0015;
uniform float guide_over = 0.67; // tolerance: red starts beyond this (voxels, TOL_OVER in wood_piece.gd)
uniform vec3 pencil_color : source_color = vec3(0.27, 0.28, 0.30); // graphite gray
uniform vec3 excess_color : source_color = vec3(0.86, 0.32, 0.22);
uniform vec3 iso_color : source_color = vec3(0.22, 0.36, 0.62);

varying vec3 v_pos;
varying vec3 v_nrm;

// Pencil line about 2 pixels wide where the field d crosses zero.
float pencil(float d) {
	return 1.0 - smoothstep(1.0, 2.2, abs(d) / max(fwidth(d), 1e-4));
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
	for (int k = 0; k < 4; k++) {
		s += a * vnoise(p);
		p = p * 2.07 + vec3(11.3, 5.7, 3.1);
		a *= 0.5;
	}
	return s;
}

void vertex() {
	v_pos = VERTEX + grain_offset;
	v_nrm = NORMAL;
}

void fragment() {
	vec3 p = v_pos;
	vec2 d = p.yz - pith_yz;
	float r = length(d);
	// slightly deformed rings: the log is not a perfect cylinder
	float warp = fbm(vec3(p.x * 4.0, p.y * 28.0, p.z * 28.0)) - 0.5;
	float ring = fract((r + warp * ring_wobble * 4.0) * ring_density);
	float late = smoothstep(0.6, 0.9, ring) * (1.0 - smoothstep(0.95, 1.0, ring));
	// style: fainter rings and light wood a bit warmer and brighter
	float sty = clamp(stylize, 0.0, 1.0);
	late *= 1.0 - 0.45 * sty;
	vec3 early = mix(early_color, min(early_color * vec3(1.06, 1.02, 0.94) + vec3(0.03, 0.02, 0.0), vec3(1.0)), sty);
	vec3 col = mix(early, late_color, late);
	// fibers: fine noise, stretched along the grain (X axis)
	float fib = vnoise(vec3(p.x * 45.0, p.y * 650.0, p.z * 650.0));
	float fib2 = vnoise(vec3(p.x * 9.0, p.y * 160.0, p.z * 160.0));
	float detail = 1.0 - 0.7 * sty;
	col *= 1.0 - fiber_strength * detail * (fib - 0.5) - 0.1 * detail * (fib2 - 0.5);
	// large-scale color patches
	float blotch = 1.0 - 0.75 * sty;
	col *= 1.0 - 0.1 * blotch + 0.2 * blotch * fbm(p * 9.0 + vec3(3.0));
	// sapwood lighter toward the outside
	float inner = log_radius - bark_thickness;
	float sap = smoothstep(inner - sapwood_width, inner - sapwood_width * 0.35, r);
	col = mix(col, sap_color * (0.96 + 0.08 * fib), sap * 0.55);
	// bark, with cracks elongated along the log (with the style, less dark
	// cracks: flatter bark)
	float bn = fbm(vec3(p.x * 14.0, p.y * 95.0, p.z * 95.0));
	float bark = smoothstep(inner - 0.0006, inner + 0.0006, r + (bn - 0.5) * 0.003);
	// with the style: light flat plates, dark, narrow and sharp cracks (two tones)
	vec3 bdark = mix(bark_dark, bark_color * 0.8, 0.3 * sty);
	vec3 bcol = mix(bdark, mix(bark_color, bark_color * vec3(1.25, 1.15, 1.0), sty),
			mix(smoothstep(0.3, 0.7, bn), smoothstep(0.37, 0.42, bn), sty));
	col = mix(col, bcol, bark);
	float rough = mix(wood_roughness - 0.12 * late, 0.95, bark);
	if (bark_tex_mix > 0.001) {
		// log axis = local X; d = (y, z) relative to the pith.
		// Angle measured from the bottom (-Y): the atan seam falls at the top,
		// where the half log has no bark.
		vec3 radial = vec3(0.0, d.x, d.y) / max(r, 1e-5);
		vec3 n_geo = normalize(v_nrm);
		float facing = abs(dot(n_geo, radial));
		// only the outer surface, not the cut faces; the bark noise
		// breaks the edge a little
		float w = bark * smoothstep(0.5, 0.85, facing + (bn - 0.5) * 0.25);
		w *= clamp(bark_tex_mix, 0.0, 1.0);
		float ang = atan(-d.y, -d.x);
		// integer number of repetitions around the log: the atan seam is not
		// visible on any piece (even on the logs with bark all around)
		float k = max(floor(TAU * log_radius / bark_tile + 0.5), 1.0) / TAU;
		vec2 uv = vec2(ang * k, -p.x / bark_tile);
		// hand-computed derivatives (continuous also across the atan seam)
		vec2 dd_x = dFdx(d);
		vec2 dd_y = dFdy(d);
		float r2 = max(r * r, 1e-10);
		vec2 g_x = vec2((d.x * dd_x.y - d.y * dd_x.x) / r2 * k, -dFdx(p.x) / bark_tile);
		vec2 g_y = vec2((d.x * dd_y.y - d.y * dd_y.x) / r2 * k, -dFdy(p.x) / bark_tile);
		vec3 t_alb = textureGrad(bark_albedo, uv, g_x, g_y).rgb;
		t_alb.g = mix(t_alb.g, min(t_alb.g, t_alb.r * 0.92), clamp(bark_desat * 2.0, 0.0, 1.0));
		t_alb = mix(vec3(dot(t_alb, vec3(0.2126, 0.7152, 0.0722))), t_alb, 1.0 - bark_desat) * bark_tint;
		col = mix(col, t_alb, w);
		if (bark_use_arm > 0.5) {
			vec3 t_arm = textureGrad(bark_arm, uv, g_x, g_y).rgb;
			rough = mix(rough, t_arm.g, w);
			AO = mix(1.0, t_arm.r, w);
			AO_LIGHT_AFFECT = 0.25 * w;
		}
		// tangent basis in object space: T = direction in which u grows (around the
		// log), B = image up direction (= -v = +X), N = mesh normal
		// (only where there is bark: on the cut faces the basis degenerates)
		if (w > 0.001 && bark_normal_strength > 0.001) {
			vec2 t_nxy = textureGrad(bark_normal, uv, g_x, g_y).rg * 2.0 - 1.0;
			t_nxy *= bark_normal_strength;
			// the (OpenGL) map may arrive compressed to two channels: z is reconstructed
			vec3 t_n = normalize(vec3(t_nxy, sqrt(max(1.0 - dot(t_nxy, t_nxy), 0.0))));
			vec3 tan_dir = vec3(0.0, -d.y, d.x) / max(r, 1e-5);
			vec3 T = tan_dir - n_geo * dot(tan_dir, n_geo);
			T /= max(length(T), 1e-4);
			vec3 B = cross(n_geo, T);
			if (dot(B, vec3(1.0, 0.0, 0.0)) < 0.0) {
				B = -B;
			}
			vec3 n_obj = normalize(T * t_n.x + B * t_n.y + n_geo * t_n.z);
			n_obj = normalize(mix(n_geo, n_obj, w));
			vec3 n_view = normalize(mat3(VIEW_MATRIX) * (mat3(MODEL_MATRIX) * n_obj));
			// same direction as the interpolated normal (faces seen from behind)
			NORMAL = dot(n_view, NORMAL) < 0.0 ? -n_view : n_view;
		}
	}
	float graphite = 0.0;
	if (guide_marks * marks_on > 0.5) {
		vec3 uvw = ((p - guide_origin) / guide_voxel + 0.5) / guide_dims;
		float g = texture(guide_tex, uvw).r;
		float top = texture(guide_top, uvw.xz).r;
		float side = texture(guide_side, uvw.xy).r;
		float endv = texture(guide_end, uvw.yz).r;
		vec3 n = normalize(v_nrm);
		// wood surely to be removed (outside the shape seen from above or from
		// the side, more than 3 mm from the form): not marked, the pencil outline
		// is enough; it only serves to avoid filling it with contour lines
		float waste = smoothstep(0.4, 1.2, max(max(top, side), endv)) * smoothstep(1.6, 2.6, g);
		// contour lines: how much is missing to the shape, every 1.5 mm (bolder every
		// 3 mm), like on a map. When carving the rings tighten and disappear.
		float lv = g / 2.0;
		float iso = pencil((fract(g + 0.5) - 0.5) * 1.0) * 0.35;
		iso = max(iso, pencil((fract(lv + 0.5) - 0.5) * 2.0) * 0.7);
		iso *= smoothstep(0.6, 1.0, g) * (1.0 - smoothstep(8.0, 9.5, g)) * (1.0 - waste);
		col = mix(col, iso_color, iso);
		// error, the only red: it was carved into the shape
		// only beyond the tolerance (1 mm), full half a millimeter further
		float deep = 1.0 - smoothstep(-guide_over - 0.35, -guide_over, g);
		col = mix(col, excess_color * 0.8, deep * 0.6);
		// pencil outlines: shape from above on the top/bottom faces, profile
		// on the side faces, and the real form where the surface meets it
		float line = pencil(top) * smoothstep(0.35, 0.6, abs(n.y));
		line = max(line, pencil(side) * smoothstep(0.35, 0.6, abs(n.z)));
		line = max(line, pencil(endv) * smoothstep(0.35, 0.6, abs(n.x)));
		line = max(line, pencil(g));
		// graphite on the wood: slightly irregular stroke (the lead skips on the fibers)
		line *= 0.6 + 0.4 * vnoise(vec3(p.x * 900.0, p.y * 2600.0, p.z * 2600.0));
		col = mix(col, pencil_color, line * 0.85);
		graphite = line;
	}
	ALBEDO = col;
	// the graphite is slightly glossy compared to the wood
	ROUGHNESS = mix(rough, 0.45, graphite * 0.6);
	SPECULAR = 0.4;
}
