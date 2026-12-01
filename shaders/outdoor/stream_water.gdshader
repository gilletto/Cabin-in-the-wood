// Acqua del torrente: un nastro che segue l'alveo (UV.x = di traverso 0..1,
// UV.y = metri lungo la corrente). Increspature procedurali che scorrono con la
// corrente (più veloci al centro), acqua limpida: si vede il fondo, sempre più
// scura e colorata dove è profonda (dalla profondità dietro l'acqua), riflesso
// del cielo dai lati, schiuma leggera vicino alle sponde e ai sassi.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform vec3 shallow : source_color = vec3(0.5, 0.47, 0.36);
uniform vec3 deep : source_color = vec3(0.12, 0.14, 0.1);
uniform float clarity = 3.5;     // metri: oltre, il fondo non si vede più
uniform float speed = 0.55;      // m/s al centro
uniform float refraction = 0.025;
uniform float foam_amount = 0.6;
uniform float use_screen = 1.0;  // 0 in qualità Bassa: niente rifrazione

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

float ripples(vec2 p, float t) {
	float a = vnoise2(p * vec2(3.0, 1.6) + vec2(0.0, -t * 1.0));
	float b = vnoise2(p * vec2(6.5, 3.2) + vec2(3.1, -t * 1.6));
	float c = vnoise2(p * vec2(13.0, 7.0) + vec2(7.7, -t * 2.3));
	return a * 0.55 + b * 0.3 + c * 0.15;
}

void fragment() {
	float across = UV.x * 2.0 - 1.0;
	float centre = 1.0 - across * across;
	float t = TIME * speed * (0.45 + 0.55 * centre);
	vec2 p = vec2(UV.x * 2.0, UV.y);
	float e = 0.06;
	float h0 = ripples(p, t);
	float hx = ripples(p + vec2(e, 0.0), t);
	float hy = ripples(p + vec2(0.0, e), t);
	vec3 n_ts = normalize(vec3((h0 - hx) * 2.2, (h0 - hy) * 2.2, 1.0));
	NORMAL_MAP = n_ts * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 0.6;
	// profondità dell'acqua lungo la vista
	float d_raw = texture(depth_tex, SCREEN_UV).r;
	vec4 ndc = vec4(SCREEN_UV * 2.0 - 1.0, d_raw, 1.0);
	vec4 vpos = INV_PROJECTION_MATRIX * ndc;
	vpos.xyz /= vpos.w;
	float thick = max(-vpos.z + VERTEX.z, 0.0);
	float k = 1.0 - exp(-thick / clarity);
	vec2 off = n_ts.xy * refraction * clamp(thick * 4.0, 0.0, 1.0);
	vec3 below = texture(screen_tex, SCREEN_UV + off * use_screen).rgb;
	vec3 water = mix(shallow, deep, smoothstep(0.0, 1.0, k * 1.4));
	vec3 col = mix(below, water, clamp(k * 0.8 + 0.04, 0.0, 0.85));
	// schiuma: vicino alle sponde (bordo del nastro) e dove l'acqua è sottilissima
	float edge = smoothstep(0.75, 1.0, abs(across)) + (1.0 - smoothstep(0.0, 0.06, thick));
	float foam = smoothstep(0.55, 0.85, ripples(p * 2.3, t * 1.3)) * clamp(edge, 0.0, 1.0) * foam_amount;
	col = mix(col, vec3(0.82, 0.82, 0.78), foam * 0.6);
	ALBEDO = col * (use_screen > 0.5 ? 1.0 : 1.0);
	EMISSION = vec3(0.0);
	ROUGHNESS = 0.14 + foam * 0.5;
	SPECULAR = 0.35;
	METALLIC = 0.0;
	ALPHA = use_screen > 0.5 ? 1.0 : mix(0.55, 0.92, k);
	// i bordi del nastro sfumano dentro le sponde
	ALPHA *= 1.0 - smoothstep(0.88, 1.0, abs(across));
}
