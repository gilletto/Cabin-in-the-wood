// Far trees: a single quad that turns around the vertical axis toward the
// camera, with the "photo" of the real tree taken at start (forest_impostors.gd).
// All the species in one atlas: INSTANCE_CUSTOM.z = cell index,
// INSTANCE_CUSTOM.x = randomness (mirrors the photo half of the time).
// The photo is taken with only uniform ambient light (≈ colour × internal shadows of the
// crown); here the real Sun lights it with a "dome" normal.
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_disabled;

uniform sampler2D atlas : source_color, filter_linear_mipmap, repeat_disable;
uniform vec2 grid = vec2(6.0, 3.0);
uniform float alpha_cut = 0.42;
uniform float gain = 1.0;
uniform vec3 look_tint : source_color = vec3(1.0);
uniform vec3 backlight_color : source_color = vec3(0.4, 0.28, 0.1);

varying vec2 v_cell;
varying float v_flip;
varying vec3 v_out;

void vertex() {
	// toward the camera, in the tree's system (which already has scale and rotation)
	vec3 cam = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
	vec2 d = normalize(cam.xz + vec2(1e-4));
	vec3 right = vec3(d.y, 0.0, -d.x);
	VERTEX = right * VERTEX.x + vec3(0.0, VERTEX.y, 0.0);
	v_out = normalize(vec3(d.x, 0.0, d.y) * 0.45 + vec3(0.0, 0.9, 0.0));
	NORMAL = v_out;
	float idx = INSTANCE_CUSTOM.z;
	v_cell = vec2(mod(idx, grid.x), floor(idx / grid.x));
	v_flip = step(0.5, INSTANCE_CUSTOM.x);
}

void fragment() {
	vec2 uv = UV;
	uv.x = mix(uv.x, 1.0 - uv.x, v_flip);
	uv = (v_cell + clamp(uv, vec2(0.002), vec2(0.998))) / grid;
	vec4 c = texture(atlas, uv);
	if (c.a < alpha_cut) {
		discard;
	}
	// the empty pixels around the leaves are black: in the mipmaps the colour comes out
	// "premultiplied" by the coverage; divided by the alpha it returns to the true colour
	ALBEDO = c.rgb / max(c.a, 0.05) * gain * look_tint;
	ROUGHNESS = 0.85;
	BACKLIGHT = backlight_color * c.rgb * 2.0;
}
