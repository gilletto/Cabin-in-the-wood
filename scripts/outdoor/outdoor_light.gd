extends RefCounted
## World light when the forest is outside: the real Sun (with the shadows of the
## cabin and the trees), the autumn sky, the ambient light from the sky, the
## haze, and the time of day (F7): afternoon, sunset, evening.
## Inside the cabin an "interior" ReflectionProbe keeps the low, warm ambient light
## from before (otherwise the sky would light the room as if it had no roof).
## "Evening" restores the cabin's earlier sky and ambient light, with the Sun off.

const SKY_SHADER := preload("res://shaders/level/autumn_sky.gdshader")
const CB := preload("res://scripts/level/cabin_builder.gd")

const TIME_NAMES := ["Afternoon", "Sunset", "Evening"]
## Sun elevation and azimuth (degrees; azimuth 0 = north (-z), 90 = east (+x)),
## Sun colour and energy, ambient light from the sky, sky "night", haze
const TIMES := [
	{"el": 24.0, "az": 228.0, "sun": Color(1.0, 0.9, 0.78), "energy": 2.3, "amb": 0.7, "night": 0.0,
		"fog": Color(0.7, 0.68, 0.64), "window": Color(0.82, 0.84, 0.9), "window_e": 0.5, "clouds": 0.4},
	{"el": 7.5, "az": 248.0, "sun": Color(1.0, 0.7, 0.42), "energy": 2.0, "amb": 0.5, "night": 0.0,
		"fog": Color(0.78, 0.62, 0.48), "window": Color(0.9, 0.78, 0.66), "window_e": 0.42, "clouds": 0.45},
	{"el": -6.0, "az": 262.0, "sun": Color(0.5, 0.4, 0.5), "energy": 0.0, "amb": 0.0, "night": 1.0,
		"fog": Color(0.18, 0.2, 0.28), "window": Color(0.42, 0.52, 0.85), "window_e": 0.32, "clouds": 0.3},
]

var time_index := 1
var sun: DirectionalLight3D
var probe: ReflectionProbe
var _envs: Array[Environment] = []
var _orig := {} ## Environment -> starting values (the cabin's evening)
var _sky_mat: ShaderMaterial
var _sky: Sky
var _window_lights: Array = []
var _quality := 1
var _look := 2


func setup(root: Node3D, envs: Array[Environment], window_lights: Array) -> void:
	_envs = envs
	_window_lights = window_lights
	for e in envs:
		_orig[e] = {"sky": e.sky, "ambient_light_source": e.ambient_light_source,
			"ambient_light_energy": e.ambient_light_energy, "ambient_light_color": e.ambient_light_color,
			"ambient_light_sky_contribution": e.ambient_light_sky_contribution,
			"reflected_light_source": e.reflected_light_source, "fog_enabled": e.fog_enabled}
	_sky_mat = ShaderMaterial.new()
	_sky_mat.shader = SKY_SHADER
	_sky = Sky.new()
	_sky.sky_material = _sky_mat
	_sky.radiance_size = Sky.RADIANCE_SIZE_64
	_sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	sun = DirectionalLight3D.new()
	sun.name = "ForestSun"
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_blend_splits = true
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.2
	# no variable penumbra (PCSS, light_angular_distance > 0): its blocker search is
	# noisy and, without TAA, the noise stays on screen as a fine dark grid on everything
	# under the half-open shadow of the crowns (trunks, ground, cabin logs); it also cost
	# ~4-9 ms on the GPU. The soft edge comes from shadow_blur (apply_quality).
	sun.light_angular_distance = 0.0
	root.add_child(sun)
	probe = ReflectionProbe.new()
	probe.name = "InsideLight"
	probe.interior = true
	probe.update_mode = ReflectionProbe.UPDATE_ONCE
	probe.ambient_mode = ReflectionProbe.AMBIENT_COLOR
	probe.ambient_color = Color(0.62, 0.5, 0.4)
	probe.ambient_color_energy = 0.26
	probe.size = Vector3(CB.X1 - CB.X0, CB.H, CB.Z1 - CB.Z0)
	probe.position = Vector3((CB.X0 + CB.X1) * 0.5, CB.H * 0.5, (CB.Z0 + CB.Z1) * 0.5)
	probe.blend_distance = 0.25
	probe.intensity = 0.35
	probe.max_distance = 12.0
	root.add_child(probe)


func time_name() -> String:
	return TranslationServer.translate(TIME_NAMES[time_index])


## Which time it is (0 afternoon, 1 sunset, 2 evening). Changes Sun, sky, ambient.
func apply_time(i: int) -> void:
	time_index = posmod(i, TIMES.size())
	var t: Dictionary = TIMES[time_index]
	var night: bool = float(t["night"]) > 0.5
	var el := deg_to_rad(float(t["el"]))
	var az := deg_to_rad(float(t["az"]))
	# direction toward the Sun; the light points from the Sun downward (light's -Z)
	var to_sun := Vector3(sin(az) * cos(el), sin(el), -cos(az) * cos(el))
	sun.look_at_from_position(Vector3.ZERO, -to_sun, Vector3.UP if absf(to_sun.y) < 0.99 else Vector3.FORWARD)
	sun.visible = not night
	sun.light_color = t["sun"]
	sun.light_energy = float(t["energy"]) * _look_sun_gain()
	_sky_mat.set_shader_parameter("night", float(t["night"]))
	_sky_mat.set_shader_parameter("cloud_cover", float(t["clouds"]))
	_sky_mat.set_shader_parameter("fallback_sun", to_sun)
	for e in _envs:
		var o: Dictionary = _orig[e]
		if night:
			# the cabin's evening, as it was before the forest
			for k: String in o:
				e.set(k, o[k])
			e.fog_enabled = false
		else:
			e.sky = _sky
			e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
			e.ambient_light_sky_contribution = 1.0
			e.ambient_light_energy = float(t["amb"])
			e.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
			e.fog_enabled = true
			e.fog_mode = Environment.FOG_MODE_EXPONENTIAL
			e.fog_light_color = t["fog"]
			e.fog_light_energy = 1.0
			e.fog_density = 0.0045
			e.fog_sky_affect = 0.0
			e.fog_sun_scatter = 0.25
			e.fog_aerial_perspective = 0.35
			e.fog_height = -2.0
			e.fog_height_density = 0.06
	probe.visible = not night
	for l: Variant in _window_lights:
		if is_instance_valid(l):
			(l as Light3D).light_color = t["window"]
			(l as Light3D).light_energy = float(t["window_e"])
	apply_quality(_quality)


## Sun shadows by quality: distance and resolution (the integrated card struggles).
func apply_quality(q: int) -> void:
	_quality = q
	if sun == null:
		return
	sun.directional_shadow_max_distance = [30.0, 50.0, 90.0][q]
	# fewer shadow splits on Low and Medium: each split redraws everything that casts a shadow
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if q >= 2 		else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_split_1 = 0.06 if q >= 2 else 0.22
	sun.directional_shadow_split_2 = 0.18
	sun.directional_shadow_split_3 = 0.45
	sun.directional_shadow_fade_start = 0.85
	# the blur is measured in shadow-map texels: on Low the map is coarse and a full
	# blur spreads its sampling noise over several screen pixels (grain at the edges)
	sun.shadow_blur = [0.5, 1.0, 1.0][q]


## Graphic styles: in the forest only the two realistic ones count; "Current" and
## "Stylized" use the warm one (the procedural version no longer exists outside).
func apply_look(look_index: int) -> void:
	_look = 1 if look_index == 1 else 2
	if sun == null:
		return
	var t: Dictionary = TIMES[time_index]
	var c: Color = t["sun"]
	if _look == 1:
		c = c.lerp(Color(1.0, 0.95, 0.9), 0.55)
	sun.light_color = c
	sun.light_energy = float(t["energy"]) * _look_sun_gain()


func _look_sun_gain() -> float:
	return 1.0 if _look == 1 else 1.05
