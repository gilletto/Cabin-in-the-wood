// Stream water: common body of the three shaders (stream_water_low/mid/high).
// The mesh (forest_scatter.gd) is a ribbon along the channel with 9 vertices across:
//   UV = metres (x across, y along the current, downstream)
//   COLOR.r = water depth / 0.6 m (0 = dry bank)
//   COLOR.g = foam (ford, rapids, banks)    COLOR.b = speed (from the slope)
// The ripples flow with the current without stretching: two samples
// offset by half a period, with triangle weights (two-phase "flow map").
//   WATER_MID  : refraction of the bed (screen copy) and true absorption
//   WATER_HIGH : plus blurred refraction, caustics on the bed, more detail
// Without the two definitions (Low) neither the screen nor the depth is read.

uniform sampler2D ripple_a : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D ripple_b : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D foam_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 shallow_col : source_color = vec3(0.15, 0.12, 0.065); // shallow water: dark amber (autumn tannins)
uniform vec3 deep_col : source_color = vec3(0.035, 0.035, 0.02);
uniform vec3 foam_col : source_color = vec3(0.86, 0.85, 0.8);
uniform float flow_speed = 0.55;     // m/s in the main current
uniform float ripple_scale = 0.5;    // repetitions per metre
uniform float ripple_strength = 0.65;
uniform float foam_amount = 1.0;
uniform vec3 look_tint : source_color = vec3(1.0);
// The forest reflection (linear, already "lit"): forest_scatter.gd changes it with the time of day.
uniform vec3 canopy_col = vec3(0.32, 0.15, 0.05);
uniform float canopy_top = 0.45; // sine of the height at which the crowns end in the reflection
uniform float reflect_min = 0.12; // reflection when looking straight down
#ifdef WATER_HIGH
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap; // with mipmaps: blurred bed
#elif defined(WATER_MID)
uniform sampler2D screen_tex : hint_screen_texture, filter_linear;        // without: costs less
#endif
#if defined(WATER_MID) || defined(WATER_HIGH)
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform vec3 absorb = vec3(0.7, 1.1, 1.9);   // per metre: the blue goes first (amber water)
uniform float refraction = 0.012;
#endif
#ifdef WATER_HIGH
uniform sampler2D caustic_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 caustic_col : source_color = vec3(1.0, 0.86, 0.6);
uniform float caustic_strength = 1.4;
#endif

varying vec4 v_data;

void vertex() {
	v_data = COLOR;
}

// Two phases of the flow: weights and offsets (in metres) of the two reads.
void flow_phases(float spd, float period, out vec2 off0, out vec2 off1, out float w0) {
	float t = TIME / period;
	float p0 = fract(t);
	float p1 = fract(t + 0.5);
	w0 = 1.0 - abs(1.0 - 2.0 * p0);
	vec2 v = vec2(0.0, spd * flow_speed * period);
	off0 = v * p0;
	off1 = v * p1;
}

vec3 unpack_n(vec4 c) {
	return c.rgb * 2.0 - 1.0;
}

// Ripple normal (tangent space), flowing downstream (+V).
vec3 ripple_normal(vec2 uv, float spd) {
	vec2 o0;
	vec2 o1;
	float w0;
	flow_phases(spd, 2.2, o0, o1, w0);
	vec2 a = uv * ripple_scale;
	vec3 n = unpack_n(texture(ripple_a, a - o0 * ripple_scale)) * w0
		+ unpack_n(texture(ripple_a, a - o1 * ripple_scale + vec2(0.37, 0.61))) * (1.0 - w0);
#if defined(WATER_MID) || defined(WATER_HIGH)
	// fine ripples, faster (where the water runs they "break" more)
	vec2 b = uv * ripple_scale * 2.7;
	flow_phases(spd * 1.4, 1.3, o0, o1, w0);
	vec3 m = unpack_n(texture(ripple_b, b - o0 * ripple_scale * 2.7)) * w0
		+ unpack_n(texture(ripple_b, b - o1 * ripple_scale * 2.7 + vec2(0.13, 0.29))) * (1.0 - w0);
	n = vec3(n.xy + m.xy * (0.5 + 0.6 * spd), n.z * m.z); // "UDN" blend
#endif
	return normalize(n);
}

// Reflection. The engine reflects only the sky, everywhere: on the stream in the middle of the
// forest the low reflected ray meets trunks and crowns, dark and warm. So:
// real sky (SPECULAR) only where the ray rises above the crowns, in patches as
// between the leaves; below, the colour of the forest in EMISSION. fres = how much it reflects.
void water_reflection(vec3 n_ts, float nm_depth, vec3 N, vec3 T, vec3 B, vec3 V, mat4 inv_view,
		out float spec, out vec3 forest, out float fres) {
	vec3 pn = normalize(N + (T * n_ts.x + B * n_ts.y) * nm_depth * 0.5);
	float nv = clamp(dot(pn, V), 0.0, 1.0);
	// more reflective than real (0.02): without refraction it is the reflection that makes "water"
	fres = reflect_min + (1.0 - reflect_min) * pow(1.0 - nv, 4.0);
	vec3 r = (inv_view * vec4(reflect(-V, pn), 0.0)).xyz;
	float gaps = texture(foam_tex, r.xz / max(r.y, 0.15) * 0.08).r;
	float sky = smoothstep(canopy_top * 0.35, canopy_top * 1.4, r.y + (gaps - 0.5) * 0.35);
	spec = 0.42 * mix(0.3, 1.0, sky);
	// just above the horizon trunks and ground (dark), higher up the crowns (light)
	float leaves = smoothstep(0.03, 0.3, r.y);
	forest = canopy_col * fres * (1.0 - sky) * mix(0.25, 1.0, leaves) * (0.6 + 0.8 * gaps);
}

// Foam: the mesh mask, frayed by a flowing noise.
float foam_at(vec2 uv, float spd, float mask) {
	if (mask < 0.01) {
		return 0.0;
	}
	vec2 o0;
	vec2 o1;
	float w0;
	flow_phases(spd, 1.6, o0, o1, w0);
	float f = texture(foam_tex, uv * 1.7 - o0 * 1.7).r * w0 + texture(foam_tex, uv * 1.7 - o1 * 1.7 + vec2(0.5)).r * (1.0 - w0);
	// only the noise crests: flecks and streaks, never a white blanket
	return smoothstep(1.0 - mask * 0.55, 1.0 - mask * 0.3, f) * foam_amount;
}
