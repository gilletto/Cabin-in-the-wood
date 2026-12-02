// Oval rug of woven cloth (as in mountain cabins): concentric rings
// of three-strand braid in warm colors. It goes on a PlaneMesh; outside the oval
// the fragments are discarded.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform vec2 half_size = vec2(0.75, 0.55); // semi-axes of the oval (meters)
uniform float braid_width = 0.026;
uniform vec3 col_a : source_color = vec3(0.45, 0.12, 0.08);
uniform vec3 col_b : source_color = vec3(0.55, 0.4, 0.22);
uniform vec3 col_c : source_color = vec3(0.2, 0.22, 0.2);
uniform vec3 col_d : source_color = vec3(0.62, 0.55, 0.43);

varying vec3 v_pos;

float hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

float vnoise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash11(i.x * 17.0 + i.y * 131.0);
	float b = hash11(i.x * 17.0 + 17.0 + i.y * 131.0);
	float c = hash11(i.x * 17.0 + (i.y + 1.0) * 131.0);
	float d = hash11(i.x * 17.0 + 17.0 + (i.y + 1.0) * 131.0);
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

void vertex() {
	v_pos = VERTEX;
}

void fragment() {
	vec2 p = v_pos.xz;
	// "distance" from the edge of an elongated oval: rings parallel to the outline
	float ex = half_size.x - half_size.y; // central straight stretch
	vec2 q = vec2(max(abs(p.x) - ex, 0.0), p.y);
	float r = length(q);
	float edge = half_size.y - r;
	if (edge < 0.0) {
		discard;
	}
	float ring = r / braid_width;
	float idx = floor(ring);
	float f = fract(ring);
	// three woven strands: alternating oblique segments along the ring
	float ang = (abs(p.x) <= ex) ? (p.x + sign(p.y) * 0.0) : (ex * sign(p.x) + atan(q.y, q.x) * r);
	float s = ang / braid_width * 1.6 + (f - 0.5) * 1.4 * (mod(idx, 2.0) * 2.0 - 1.0);
	float strand = fract(s);
	float which = mod(floor(s), 3.0);
	// ring color: in blocks, like strips of recycled cloth
	float band = floor(idx / 3.0);
	float pick = hash11(band * 3.7 + 1.0);
	vec3 base = pick < 0.3 ? col_a : (pick < 0.55 ? col_b : (pick < 0.8 ? col_c : col_d));
	vec3 alt = mix(base, col_d, 0.35);
	vec3 col = which < 0.5 ? base : (which < 1.5 ? alt : base * 0.85);
	// relief of the strands: each strand is a small cylinder
	float bump = sin(strand * PI) * sin(f * PI);
	col *= 0.55 + 0.55 * bump;
	col *= 0.85 + 0.3 * vnoise2(p * 140.0);
	// slightly worn and dark edge
	col *= mix(0.7, 1.0, smoothstep(0.0, 0.03, edge));
	ALBEDO = col;
	ROUGHNESS = 0.95;
	float h = bump;
	NORMAL_MAP = normalize(vec3(cos(strand * PI) * 0.6, cos(f * PI) * 0.6, 1.0)) * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 0.6;
	AO = 0.6 + 0.4 * h;
}
