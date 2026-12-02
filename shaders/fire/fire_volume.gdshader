shader_type spatial;
// Raymarch of the simulated fire: black-body emission from the temperature, absorption
// by the soot in the flame and by the smoke, grey smoke lit by the fire.
// Back faces and no depth test: it also works with the camera inside the volume and
// does the occlusion by hand against the opaque depth (logs inside the flame cover it).
render_mode unshaded, cull_front, depth_test_disabled, depth_draw_never, blend_premul_alpha, shadows_disabled, fog_disabled;

uniform sampler3D sim_tex : filter_linear, repeat_disable; // r fuel, g temperature, b smoke, a products
uniform sampler2D bb_lut : filter_linear, repeat_disable, hint_default_black; // temperature -> HDR black body
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform sampler3D occ_tex : filter_nearest, repeat_disable; // maximum per block of 4^3 cells (empty-space skipping)
uniform sampler3D detail_tex : filter_linear, repeat_enable, hint_default_white;
uniform sampler2D blue_noise : filter_nearest, repeat_enable, hint_default_black; // 64×64 blue noise (jitter)
uniform int steps = 80; // maximum samples per ray
uniform float step_cells = 0.7; // step in the fire, in cells
uniform float hot_step = 0.6; // inside the flame (temperature > 0.3) the step shortens by this factor
uniform float lut_max_temp = 2.0;
uniform float emission_strength = 34.0;
uniform float fire_absorb = 1.5; // 1/m per unit of temperature (soot in the flame)
uniform float smoke_absorb = 8.0; // 1/m per unit of smoke
uniform vec3 smoke_color : source_color = vec3(0.16, 0.15, 0.14);
uniform float smoke_ambient = 0.25;
uniform vec3 glow_color : source_color = vec3(1.0, 0.42, 0.12);
uniform float smoke_glow = 0.0; // from the fire (light_hint), the low smoke lights up orange
uniform float detail_amount = 0.45; // rippling of the flame edges
uniform float warp_cells = 0.9; // deformation of the sampling, in cells (removes the blocky look)
uniform float detail_scale = 5.0; // repetitions per metre of the detail noise
uniform float detail_rise = 0.9; // m/s: the detail rises with the flames (faster at the top)
// 1/s: how often a new detail field is born. Two independent fields cross-fade
// (time as a fourth dimension): the rising texture no longer repeats every 0.2 s.
uniform float detail_evolve = 1.6;
uniform float blue_strength = 0.12;
uniform vec3 grid_size = vec3(36.0, 43.0, 20.0);
uniform vec3 occ_size = vec3(9.0, 11.0, 5.0);
uniform float top_fade = 0.14; // fraction of the height over which the fire fades out before the edge
uniform vec3 box_size_m = vec3(0.84, 1.0, 0.46);
uniform float intensity = 1.0; // fade before sleeping
// Dead layer near the surfaces (m): the flame stays detached from the wood (the pyrolysis
// gas comes out and pushes it away) and the walls cool it. Without it, with ~2 cm cells the
// hot shell around the logs veiled them in a light fog.
uniform float quench_m = 0.035;

varying vec3 local_pos;

void vertex() {
	local_pos = VERTEX;
}

vec4 hash41(float n) {
	return fract(sin(vec4(n, n + 1.7, n + 3.1, n + 5.3) * vec4(127.1, 311.7, 74.7, 269.5)) * 43758.5453);
}

// A detail field born at t_birth: random position in the tile, random rise
// speed (±20%) growing with height as in a real plume. It lives ~2 intervals,
// so the vertical stretching stays small and the same shape never comes back.
vec4 detail_field(vec3 pm, float age, vec4 h) {
	float rise = detail_rise * (0.8 + 0.4 * h.w) * (0.8 + 0.4 * pm.y);
	vec3 c = (pm - vec3(0.0, rise * age, 0.0)) * detail_scale + h.xyz * 8.0;
	return texture(detail_tex, c) * 2.0 - 1.0;
}

vec2 box_hit(vec3 ro, vec3 rd) {
	vec3 inv = 1.0 / rd;
	vec3 t0 = (vec3(-0.5) - ro) * inv;
	vec3 t1 = (vec3(0.5) - ro) * inv;
	vec3 tmin = min(t0, t1);
	vec3 tmax = max(t0, t1);
	return vec2(max(max(tmin.x, tmin.y), tmin.z), min(min(tmax.x, tmax.y), tmax.z));
}

void fragment() {
	mat4 inv_model = inverse(MODEL_MATRIX);
	vec3 ro = (inv_model * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
	vec3 rd = normalize(local_pos - ro);
	vec2 th = box_hit(ro, rd);
	float t0 = max(th.x, 0.0);
	float t1 = th.y;

	// Scene depth -> distance along the ray (reversed-Z handled by INV_PROJECTION_MATRIX).
	float depth = texture(depth_tex, SCREEN_UV).x;
	vec4 vpos = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	vpos.xyz /= vpos.w;
	vec3 scene_local = (inv_model * (INV_VIEW_MATRIX * vec4(vpos.xyz, 1.0))).xyz;
	float t_scene = dot(scene_local - ro, rd);
	bool hits_scene = t_scene < t1;
	t1 = min(t1, t_scene);
	if (t1 <= t0) {
		discard;
	}
	float m_per_t = length(rd * box_size_m); // metres per local unit along the ray

	// Cubic cells: in local units a cell is 1/N per axis -> step of step_cells cells.
	float dt_local = step_cells / length(rd * grid_size);
	float ds = dt_local * length(rd * box_size_m); // metres per step
	// Jitter fixed on the screen (no TAA in the project: an animated jitter would flicker).
	// Blue noise repeated every 64 pixels: no lattice (the R2 sequence on pixels leaves
	// a diagonal hatching) and no sandy grain of white noise.
	float jitter = texelFetch(blue_noise, ivec2(FRAGCOORD.xy) & ivec2(63), 0).r;
	float tb = t0 + dt_local * jitter; // the steps stay on the tb + k*dt grid even after the skips
	float t = tb;
	// Two detail fields cross-faded with cos/sin weights (constant variance).
	float tau = TIME * detail_evolve;
	float dk = floor(tau);
	float df = tau - dk;
	float dfs = df * df * (3.0 - 2.0 * df);
	float w_a = cos(dfs * 1.5707963);
	float w_b = sin(dfs * 1.5707963);
	float age_a = (df + 1.0) / max(detail_evolve, 0.01); // field A was born one interval earlier
	float age_b = df / max(detail_evolve, 0.01);
	vec4 h_a = hash41(mod(dk, 997.0));
	vec4 h_b = hash41(mod(dk + 1.0, 997.0));
	vec3 blk = 4.0 / grid_size; // a coarse block (4 cells) in local units
	vec3 inv_rd = 1.0 / (abs(rd) + 1e-6) * sign(rd + 1e-9);

	vec3 col = vec3(0.0);
	float trans = 1.0;
	vec3 last_blk = vec3(-1.0);
	for (int i = 0; i < steps + 60; i++) {
		if (t >= t1 || trans < 0.01) {
			break;
		}
		vec3 lp = ro + rd * t;
		// Empty-space skipping: the coarse grid is looked at only when entering a new block;
		// block without fire or smoke -> at the first step after leaving it.
		vec3 bi = floor((lp + 0.5) / blk);
		if (any(notEqual(bi, last_blk))) {
			if (texture(occ_tex, (bi + 0.5) / occ_size).r < 0.003) {
				vec3 te = ((bi + step(0.0, rd)) * blk - 0.5 - ro) * inv_rd;
				float t_exit = min(te.x, min(te.y, te.z));
				t = max(tb + ceil((t_exit - tb) / dt_local) * dt_local, t + dt_local);
				continue;
			}
			last_blk = bi;
		}
		// Sub-cell detail that rises with the fire: rgb deform the sampling point
		// (the grid is no longer seen as blocks), a ripples the temperature at the edges of the
		// flame, where the emission curve is steep -> tongues with sharp edges.
		vec4 dn = vec4(0.0);
		if (warp_cells + detail_amount > 0.0) {
			vec3 pm = (lp + 0.5) * box_size_m;
			dn = detail_field(pm, age_a, h_a) * w_a;
			if (w_b > 0.001) { // uniform for the whole frame: no divergence
				dn += detail_field(pm, age_b, h_b) * w_b;
			}
		}
		vec3 uvw = lp + 0.5 + dn.rgb * warp_cells / grid_size;
		vec4 s = texture(sim_tex, uvw);
		float fade = 1.0 - smoothstep(1.0 - top_fade, 1.0, uvw.y);
		float temp = max(s.g, 0.0) * fade;
		float smoke = max(s.b, 0.0) * fade;
		if (temp + smoke > 0.003) {
			float edge = 1.0 - smoothstep(0.7, 1.5, temp);
			temp *= max(0.0, 1.0 + detail_amount * edge * dn.a);
			smoke *= max(0.0, 1.0 + 0.6 * dn.a);

			float sigma = smoke * smoke_absorb + temp * fire_absorb;
			vec3 em = texture(bb_lut, vec2(clamp(temp / lut_max_temp, 0.0, 1.0), 0.5)).rgb * emission_strength;
			// Blue base (Nguyen 2002): gas still rich in fuel that is igniting.
			float fuel = max(s.r, 0.0);
			// Only a thin layer: rich gas just lit, not all the lukewarm fuel.
			em += vec3(0.1, 0.25, 1.0) * blue_strength * smoothstep(0.3, 1.5, fuel)
					* smoothstep(0.38, 0.5, temp) * (1.0 - smoothstep(0.55, 0.75, temp));
			if (hits_scene) {
				float qd = (t1 - t) * m_per_t / quench_m;
				em *= smoothstep(0.0, 1.0, qd);
			}
			// Smoke: ambient light + glow of the fire from below.
			float low = 1.0 - smoothstep(0.1, 0.8, uvw.y);
			em += smoke * smoke_color * (smoke_ambient + smoke_glow * glow_color * (0.35 + low));
			// The last stretch before an opaque object counts only for the part in front:
			// no grainy fringe along the edges of the logs.
			// in the flame (thin band) shorter steps: the jump between two samples,
			// which the jitter turns into grain, is almost halved
			float dti = dt_local * (temp > 0.3 ? hot_step : 1.0);
			float dss = ds * (dti / dt_local) * clamp((t1 - t) / dti, 0.0, 1.0);
			float a = exp(-sigma * dss);
			col += trans * em * ((sigma > 1e-4) ? (1.0 - a) / sigma : dss);
			trans *= a;
			t += dti;
		} else {
			t += 2.0 * dt_local; // clean air inside an occupied block: double step
		}
	}
	ALBEDO = col * intensity;
	ALPHA = (1.0 - trans) * intensity;
}
