// Common functions for firewood and embers.
// Noises, 3D Voronoi with analytic gradient, volumetric grain (copied from
// shaders/wood_grain.gdshader, which belongs to the bench and must not be touched), barks per
// species and black-body colour. All in local space of the log, in metres:
// long axis = +X, pith at (pith.x, pith.y) = (y, z).

float wc_hash13(vec3 p3) {
	p3 = fract(p3 * 0.1031);
	p3 += dot(p3, p3.zyx + 31.32);
	return fract((p3.x + p3.y) * p3.z);
}

vec3 wc_hash33(vec3 p3) {
	p3 = fract(p3 * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yxz + 33.33);
	return fract((p3.xxy + p3.yxx) * p3.zyx);
}

float wc_vnoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	vec3 u = f * f * (3.0 - 2.0 * f);
	float n000 = wc_hash13(i);
	float n100 = wc_hash13(i + vec3(1.0, 0.0, 0.0));
	float n010 = wc_hash13(i + vec3(0.0, 1.0, 0.0));
	float n110 = wc_hash13(i + vec3(1.0, 1.0, 0.0));
	float n001 = wc_hash13(i + vec3(0.0, 0.0, 1.0));
	float n101 = wc_hash13(i + vec3(1.0, 0.0, 1.0));
	float n011 = wc_hash13(i + vec3(0.0, 1.0, 1.0));
	float n111 = wc_hash13(i + vec3(1.0, 1.0, 1.0));
	return mix(mix(mix(n000, n100, u.x), mix(n010, n110, u.x), u.y),
			mix(mix(n001, n101, u.x), mix(n011, n111, u.x), u.y), u.z);
}

float wc_fbm(vec3 p) {
	float s = 0.0;
	float a = 0.5;
	for (int k = 0; k < 4; k++) {
		s += a * wc_vnoise(p);
		p = p * 2.07 + vec3(11.3, 5.7, 3.1);
		a *= 0.5;
	}
	return s;
}

// two octaves: for masks that do not need fine detail
float wc_fbm2(vec3 p) {
	return 0.6667 * wc_vnoise(p) + 0.3333 * wc_vnoise(p * 2.13 + vec3(7.1, 3.3, 9.7));
}

// 3D "edge" Voronoi (Quilez): distance to the nearest cell edge, with
// the gradient (toward the inside of the cell) for relief without screen-space
// derivatives, and a random number per cell. q in cell units.
float wc_voronoi(vec3 q, out vec3 grad, out float cell_id) {
	vec3 n = floor(q);
	vec3 f = fract(q);
	vec3 mg = vec3(0.0);
	vec3 mr = vec3(0.0);
	float md = 8.0;
	for (int k = -1; k <= 1; k++) {
		for (int j = -1; j <= 1; j++) {
			for (int i = -1; i <= 1; i++) {
				vec3 g = vec3(float(i), float(j), float(k));
				vec3 r = g + wc_hash33(n + g) - f;
				float d = dot(r, r);
				if (d < md) {
					md = d;
					mr = r;
					mg = g;
				}
			}
		}
	}
	md = 8.0;
	grad = vec3(0.0, 1.0, 0.0);
	for (int k = -1; k <= 1; k++) {
		for (int j = -1; j <= 1; j++) {
			for (int i = -1; i <= 1; i++) {
				vec3 g = mg + vec3(float(i), float(j), float(k));
				vec3 r = g + wc_hash33(n + g) - f;
				vec3 dr = r - mr;
				if (dot(dr, dr) > 0.00001) {
					vec3 nn = normalize(dr);
					float e = dot(0.5 * (mr + r), nn);
					if (e < md) {
						md = e;
						grad = -nn;
					}
				}
			}
		}
	}
	cell_id = wc_hash13(n + mg + vec3(17.0));
	return md;
}

// Black-body colour: Planck at three wavelengths (red 610, green 549,
// blue 468 nm), normalised on red. Below 3000 K red always dominates.
vec3 wc_blackbody(float t_kelvin) {
	vec3 lam = vec3(610.0, 549.0, 468.0);
	vec3 x = 14388000.0 / (lam * max(t_kelvin, 300.0)); // hc/k in nm·K
	vec3 b = pow(lam.x / lam, vec3(5.0)) * exp(vec3(x.x) - x);
	return b / max(max(b.r, b.g), b.b);
}

// How much a surface at t_c °C glows (HDR, curve tuned by eye on the physical
// ~T^4 restricted to the visible: invisible below the Draper point, dark red
// at 550, cherry at 700, bright orange at 900).
float wc_glow_radiance(float t_c) {
	float x = clamp((t_c - 480.0) / 420.0, 0.0, 2.0);
	return 2.8 * pow(x, 2.6);
}

vec3 wc_ember_emission(float t_c) {
	return wc_blackbody(t_c + 273.15) * wc_glow_radiance(t_c);
}

// Grain of the interior (same recipe as wood_grain.gdshader): rings
// deformed around the pith, fibres along X, blotches, lighter sapwood.
vec3 wc_wood_interior(vec3 p, vec2 pith, float radius, float bark_th, float sap_w,
		float ring_density, float ring_wobble, vec3 early_c, vec3 late_c, vec3 sap_c,
		float fiber_strength, out float late_amt) {
	vec2 d = p.yz - pith;
	float r = length(d);
	float warp = wc_fbm(vec3(p.x * 4.0, p.y * 28.0, p.z * 28.0)) - 0.5;
	float ring = fract((r + warp * ring_wobble * 4.0) * ring_density);
	float late = smoothstep(0.6, 0.9, ring) * (1.0 - smoothstep(0.95, 1.0, ring));
	vec3 col = mix(early_c, late_c, late);
	float fib = wc_vnoise(vec3(p.x * 45.0, p.y * 650.0, p.z * 650.0));
	float fib2 = wc_vnoise(vec3(p.x * 9.0, p.y * 160.0, p.z * 160.0));
	col *= 1.0 - fiber_strength * (fib - 0.5) - 0.1 * (fib2 - 0.5);
	col *= 0.9 + 0.2 * wc_fbm(p * 9.0 + vec3(3.0));
	float inner = radius - bark_th;
	float sap = smoothstep(inner - sap_w, inner - sap_w * 0.35, r);
	col = mix(col, sap_c * (0.96 + 0.08 * fib), sap * 0.55);
	late_amt = late;
	return col;
}

// Bark per species. style: 0 beech (grey, smooth, blotchy),
// 1 oak (dark, furrowed in a net), 2 birch (white, dark lenticels),
// 3 spruce (brown, in flaking plates).
// Returns the colour; height = relief in metres (0 = bottom of the furrows),
// hgrad = gradient of the relief in local space, rough = roughness.
vec3 wc_bark(vec3 p, float seed, int style, vec3 bark_c, vec3 bark_d,
		out float height, out vec3 hgrad, out float rough) {
	vec3 ps = p + vec3(seed * 3.7, seed * 1.3, seed * 2.1);
	vec3 col = bark_c;
	height = 0.0;
	hgrad = vec3(0.0);
	rough = 0.8;
	if (style == 1) {
		// oak: long rough ridges separated by deep furrows that
		// fork and rejoin along the trunk (isolines of a noise
		// strongly stretched along X: they give exactly that long-meshed net)
		vec3 sc = vec3(7.0, 75.0, 75.0);
		vec3 wq = ps + vec3(0.0, wc_fbm2(ps * vec3(4.0, 30.0, 30.0)), wc_fbm2(ps * vec3(4.0, 30.0, 30.0) + 5.0)) * 0.012;
		float v0 = wc_fbm(wq * sc) * 6.0;
		float fz = abs(fract(v0) - 0.5);
		float ridge = smoothstep(0.03, 0.17, fz);
		// gradient with finite differences (only here: the oak has real relief)
		float e = 0.0012;
		float vy = wc_fbm((wq + vec3(0.0, e, 0.0)) * sc) * 6.0;
		float vz = wc_fbm((wq + vec3(0.0, 0.0, e)) * sc) * 6.0;
		float vx = wc_fbm((wq + vec3(e * 4.0, 0.0, 0.0)) * sc) * 6.0;
		float ry = smoothstep(0.03, 0.17, abs(fract(vy) - 0.5));
		float rz = smoothstep(0.03, 0.17, abs(fract(vz) - 0.5));
		float rx = smoothstep(0.03, 0.17, abs(fract(vx) - 0.5));
		float top = wc_fbm(ps * vec3(60.0, 220.0, 220.0));
		float depth = 0.004;
		height = depth * ridge * (0.8 + 0.2 * top);
		hgrad = depth * vec3((rx - ridge) / (e * 4.0), (ry - ridge) / e, (rz - ridge) / e);
		hgrad = clamp(hgrad, vec3(-3.0), vec3(3.0));
		vec3 ridge_c = bark_c * (0.75 + 0.5 * top);
		ridge_c = mix(ridge_c, ridge_c * vec3(0.9, 0.92, 0.95), smoothstep(0.5, 0.7, wc_vnoise(ps * vec3(20.0, 50.0, 50.0))));
		vec3 furrow_c = mix(bark_d, bark_d * vec3(1.9, 1.4, 1.0), wc_vnoise(ps * 300.0));
		col = mix(furrow_c, ridge_c, ridge);
		// grey-green lichens on the ridges, here and there
		float lich = smoothstep(0.64, 0.74, wc_fbm(ps * vec3(14.0, 30.0, 30.0))) * ridge;
		col = mix(col, vec3(0.45, 0.48, 0.38), lich * 0.55);
		rough = mix(1.0, 0.88, ridge);
	} else if (style == 2) {
		// birch: chalky white with warm shades, horizontal lenticels
		// dark (short dashes around the trunk), flaking bands,
		// rough black blotches (old areas and branch scars)
		float m = wc_fbm(ps * vec3(10.0, 25.0, 25.0));
		col = bark_c * (0.9 + 0.12 * m);
		col = mix(col, col * vec3(0.96, 0.9, 0.84), smoothstep(0.5, 0.8, wc_fbm2(ps * vec3(45.0, 6.0, 6.0))));
		vec3 s = vec3(1.0 / 0.008, 1.0 / 0.022, 1.0 / 0.022);
		vec3 q = ps * s;
		vec3 n = floor(q);
		vec3 f = fract(q);
		float dash = 0.0;
		for (int k = -1; k <= 1; k++) {
			for (int j = -1; j <= 1; j++) {
				for (int i = -1; i <= 1; i++) {
					vec3 gg = vec3(float(i), float(j), float(k));
					vec3 h = wc_hash33(n + gg + vec3(seed));
					vec3 r = gg + h - f;
					// dash: thin along X (~1 mm), short around the trunk (3-12 mm)
					float len = 0.14 + 0.4 * h.x * h.x;
					float th = 0.08 + 0.07 * h.y;
					float dd = length(vec3(r.x / th, r.y / len, r.z / len));
					float keep = step(0.5, h.z);
					dash = max(dash, keep * (1.0 - smoothstep(0.65, 1.0, dd)));
				}
			}
		}
		col = mix(col, mix(bark_d * 1.6, vec3(0.35, 0.28, 0.24), 0.4), dash * 0.8);
		float blot = smoothstep(0.66, 0.74, wc_fbm(ps * vec3(7.0, 16.0, 16.0) + 2.0));
		float crack = wc_fbm(ps * vec3(40.0, 140.0, 140.0));
		col = mix(col, bark_d * (0.7 + 0.6 * crack), blot);
		height = 0.0004 * (1.0 - dash) + 0.0015 * blot * crack;
		rough = mix(0.7, 0.95, max(dash, blot));
	} else if (style == 3) {
		// spruce: thin rounded scales that overlap (the lower
		// edge of each scale is raised and casts a shadow), reddish brown with
		// grey areas of old bark, a few drops of resin. No dark
		// lines between the scales: the separation is made by the relief.
		vec3 s = vec3(1.0 / 0.016, 1.0 / 0.012, 1.0 / 0.012);
		vec3 w = vec3(wc_fbm2(ps * 45.0), wc_fbm2(ps * 45.0 + 3.0), wc_fbm2(ps * 45.0 + 6.0)) - 0.5;
		vec3 g;
		float id;
		float e = wc_voronoi((ps + w * 0.006) * s, g, id);
		float gap = 1.0 - smoothstep(0.0, 0.035, e);
		float weather = smoothstep(0.45, 0.75, wc_fbm(ps * vec3(8.0, 20.0, 20.0)));
		col = bark_c * (0.88 + 0.24 * id);
		col = mix(col, vec3(0.40, 0.37, 0.35) * (0.9 + 0.2 * id), weather * 0.5);
		col *= 0.88 + 0.24 * wc_vnoise(ps * vec3(60.0, 260.0, 260.0));
		// edge raised toward +X (the scales overlap along the trunk)
		float lift = (1.0 - smoothstep(0.03, 0.22, e)) * smoothstep(-0.2, 0.6, g.x);
		col *= 1.0 + 0.18 * lift;
		col = mix(col, bark_d, gap * 0.55);
		height = 0.0009 * smoothstep(0.0, 0.25, e) + 0.0006 * lift;
		float tp = clamp(e / 0.25, 0.0, 1.0);
		hgrad = 0.0009 * (6.0 * tp * (1.0 - tp) / 0.25) * g * s;
		float resin = smoothstep(0.88, 0.92, wc_vnoise(ps * vec3(50.0, 80.0, 80.0) + 9.0)) * (1.0 - gap);
		col = mix(col, vec3(0.72, 0.42, 0.1), resin * 0.8);
		rough = mix(0.95, 0.85, 1.0 - gap) - resin * 0.6;
	} else {
		// beech: smooth grey almost like "skin", lighter/darker blotches and
		// greenish ones (algae), lichen dots, thin horizontal wrinkles
		float m = wc_fbm(ps * vec3(5.0, 22.0, 22.0));
		float m2 = wc_fbm2(ps * vec3(30.0, 70.0, 70.0));
		col = mix(bark_d, bark_c, smoothstep(0.2, 0.8, m));
		col *= 0.86 + 0.28 * m2;
		float alga = smoothstep(0.58, 0.75, wc_fbm2(ps * vec3(9.0, 18.0, 18.0) + 4.0));
		col = mix(col, col * vec3(0.9, 0.96, 0.86), alga * 0.3);
		float dots = smoothstep(0.82, 0.9, wc_vnoise(ps * vec3(420.0, 520.0, 520.0)));
		col = mix(col, col * 1.25, dots * 0.5);
		float band = 1.0 - smoothstep(0.0, 0.05, abs(fract(ps.x * 9.0 + 0.6 * m) - 0.5) - 0.42);
		band *= smoothstep(0.4, 0.7, wc_vnoise(ps * vec3(3.0, 60.0, 60.0)));
		col = mix(col, bark_d * 0.75, band * 0.55);
		float grain = wc_vnoise(ps * vec3(400.0, 900.0, 900.0));
		col *= 0.95 + 0.1 * grain;
		height = 0.0003 * m2 - 0.0002 * band;
		rough = 0.68 + 0.12 * m2;
	}
	return col;
}

// Irregular partition of a coordinate: edges at k + jitter(k), so the
// cells have different widths. period > 0 = periodic coordinate (angle).
// idx = cell index, f = position 0..1 inside, w = width (units).
void wc_jit_cells(float u, float seed, float period, out float idx, out float f, out float w) {
	float k = floor(u);
	float km = period > 0.0 ? mod(k, period) : k;
	float kl = period > 0.0 ? mod(k - 1.0, period) : k - 1.0;
	float kh = period > 0.0 ? mod(k + 1.0, period) : k + 1.0;
	float kh2 = period > 0.0 ? mod(k + 2.0, period) : k + 2.0;
	// edge j at j + jitter(j), jitter within ±0.35: the point u lies between the edges
	// k and k+1, or before edge k, or after edge k+1 (when that
	// edge falls before k+1). The last case must be handled separately, otherwise
	// f leaves 0..1 and the "crack" becomes a full band half a block wide.
	float b0 = k + 0.7 * (wc_hash13(vec3(km, seed, 1.0)) - 0.5);
	float b1 = k + 1.0 + 0.7 * (wc_hash13(vec3(kh, seed, 1.0)) - 0.5);
	float lo;
	float hi;
	if (u < b0) {
		lo = k - 1.0 + 0.7 * (wc_hash13(vec3(kl, seed, 1.0)) - 0.5);
		hi = b0;
		idx = kl;
	} else if (u >= b1) {
		lo = b1;
		hi = k + 2.0 + 0.7 * (wc_hash13(vec3(kh2, seed, 1.0)) - 0.5);
		idx = kh;
	} else {
		lo = b0;
		hi = b1;
		idx = km;
	}
	w = hi - lo;
	f = (u - lo) / w;
}

// Cracking of the char ("crocodile skin"). Charred wood
// shrinks more across than along the grain: it opens in columns parallel
// to the axis, then each column breaks across with its own pitch, staggered
// relative to the neighbours (irregular rectangular blocks, not a honeycomb).
// The transverse cracks are the most open, those along the grain thinner.
// On the outer faces the columns wrap around the pith, on the splits
// they grow with the radius, on the heads they become radial cracks + a few rings.
// crk 0..1: the cracks open one by one and widen with the char; a part
// stays closed even with full char.
// Returns the distance in metres from the edge of the nearest crack (< 0 = inside).
// Outside: grad = direction (local) in which that distance grows, bid = random per
// block, e_l/e_t and g_l/g_t = distance and direction from the crack along the grain and
// from the transverse one (needed for the domed relief without creases on the diagonals),
// hw = half-width of the nearest crack (m) for the crack profile.
float wc_char_cracks(vec3 p, vec3 n, vec2 pith, float radius, float side, float endf, float crk,
		float seed, out vec3 grad, out float bid, out float e_l, out float e_t, out vec3 g_l,
		out vec3 g_t, out float hw) {
	vec2 d = p.yz - pith;
	float r = max(length(d), 1e-4);
	float ang = atan(d.y, d.x);
	vec2 wn = vec2(wc_fbm2(p * vec3(25.0, 45.0, 45.0) + seed), wc_fbm2(p * vec3(30.0, 55.0, 55.0) + seed + 7.0)) - 0.5;
	// the columns meander little (±0.5 columns): enough not to look like
	// ruled lines, not so much as to become oblique stripes along the log
	float drift = (wc_fbm2(p * vec3(7.0, 16.0, 16.0) + seed * 1.7 + 3.0) - 0.5) * 1.0;
	// width of the columns different from log to log (12-19 mm)
	float cw = mix(0.012, 0.019, wc_hash13(vec3(seed, 4.1, 9.3)));
	float u;
	float colw;
	vec3 du_dir;
	float period = 0.0;
	if (side > 0.5 && radius < 0.3) {
		// outer face (or head): columns around the pith
		float ncol = max(floor(TAU * radius / cw), 3.0);
		u = (ang / TAU + 0.5) * ncol + wn.x * 0.25 + drift;
		colw = TAU * r / ncol;
		du_dir = vec3(0.0, -d.y, d.x) / r;
		period = ncol;
	} else {
		// split or kindling ("infinite" radius): columns along the flat face
		vec2 t = vec2(-n.z, n.y);
		float tl = length(t);
		t = tl > 0.2 ? t / tl : vec2(1.0, 0.0);
		u = dot(p.yz, t) / cw + wn.x * 0.25 + drift;
		colw = cw;
		du_dir = vec3(0.0, t);
	}
	float ci;
	float fu;
	float wu;
	wc_jit_cells(u, seed, period, ci, fu, wu);
	float hc = wc_hash13(vec3(ci, seed, 3.7));
	// blocks long from a bit less to a bit more than the column width
	float lt = cw * mix(0.75, 1.35, hc);
	// slightly oblique transverse cracks, each column in its own way
	float vrow = p.x / lt + hc * 7.0 + wn.y * 0.45 + (fu - 0.5) * (hc - 0.5) * 0.7;
	if (endf > 0.5) {
		// head: a few rings that detach in place of the transverse cracks
		lt = 0.013;
		vrow = r / lt + wn.y * 0.5;
	}
	float bi;
	float fv;
	float wv;
	wc_jit_cells(vrow, seed + ci * 0.37, 0.0, bi, fv, wv);
	bid = wc_hash13(vec3(ci, bi, seed + 5.0));
	float dl = min(fu, 1.0 - fu) * wu * colw;
	float dt = min(fv, 1.0 - fv) * wv * lt;
	float nu = fu < 0.5 ? ci : (period > 0.0 ? mod(ci + 1.0, period) : ci + 1.0);
	// crack along the grain in stretches of variable length: the opening passes
	// smoothly from one stretch to the next, so a crack that closes thins
	// until it disappears instead of ending abruptly
	float lx = p.x / 0.03 + hc * 3.0 + wn.y * 0.8;
	float lk = floor(lx);
	float lf = smoothstep(0.15, 0.85, fract(lx));
	float seg_l0 = wc_hash13(vec3(nu, lk, seed + 1.0));
	float seg_l1 = wc_hash13(vec3(nu, lk + 1.0, seed + 1.0));
	float seg_l = mix(seg_l0, seg_l1, lf);
	float seg_t = wc_hash13(vec3(ci, fv < 0.5 ? bi : bi + 1.0, seed + 2.0));
	// along the grain only part of them open: the columns stay joined in stretches
	// and the blocks do not become stripes as long as the log
	float open_l = mix(clamp((crk * 0.62 - seg_l0) * 6.0, 0.0, 1.0), clamp((crk * 0.62 - seg_l1) * 6.0, 0.0, 1.0), lf);
	float open_t = clamp((crk * 0.95 - seg_t * 0.85 - 0.04) * 6.0, 0.0, 1.0);
	if (endf > 0.5) {
		open_t *= 0.35;
	}
	// half-widths: thin at the start (0.03-0.05 mm), with deep char
	// up to ~0.3 mm along the grain and ~0.6 mm across (cracks of 1-1.5 mm)
	float wl = 0.00003 + 0.0002 * crk * crk * (0.3 + seg_l);
	float wt = 0.00005 + 0.00045 * crk * crk * (0.3 + seg_t);
	// the transverse crack thins toward the ends if there it does not meet
	// an open crack along the grain (no truncated Ts)
	float tend = smoothstep(0.0, 0.35, min(fu, 1.0 - fu));
	wt *= mix(0.25 + 0.75 * tend, 1.0, open_l);
	// width that changes along the crack and jagged edges (in proportion)
	float wv2 = 0.45 + 1.1 * wc_vnoise(p * vec3(70.0, 90.0, 90.0) + seed);
	float jag = (wc_vnoise(p * 900.0 + seed * 3.0) - 0.5);
	float hl = wl * open_l * wv2;
	float ht = wt * open_t * wv2;
	// closed crack = no edge (pushes the distance away)
	e_l = dl - hl + (1.0 - open_l) * 0.012 + jag * (0.00006 + hl * 0.5);
	e_t = dt - ht + (1.0 - open_t) * 0.012 + jag * (0.00006 + ht * 0.5);
	g_l = du_dir * (fu < 0.5 ? 1.0 : -1.0);
	g_t = endf > 0.5 ? vec3(0.0, d.x, d.y) / r * (fv < 0.5 ? 1.0 : -1.0) : vec3(fv < 0.5 ? 1.0 : -1.0, 0.0, 0.0);
	if (e_l < e_t) {
		grad = g_l;
		hw = max(hl, 1e-6);
		return e_l;
	}
	grad = g_t;
	hw = max(ht, 1e-6);
	return e_t;
}

// Normal perturbed by a relief gradient (local space): removes the
// tangent component of the gradient.
vec3 wc_bump(vec3 n, vec3 hgrad, float k) {
	vec3 t = hgrad - dot(hgrad, n) * n;
	return normalize(n - t * k);
}
