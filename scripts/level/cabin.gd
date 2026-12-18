extends Node3D
## The cabin: you walk in first person; near the workbench E = work the wood
## (the existing workbench), near the fireplace E = fireplace mode, on the chair
## E = sit down to watch the fire. It handles the modes, the smooth camera
## transitions, the evening environment, the graphics quality (F4), the graphics style
## (F6, see look_presets.gd) and the tests (--cabin, --fireplace, --looks; any
## other "--" flag goes to the workbench, as before).

const CabinBuilder := preload("res://scripts/level/cabin_builder.gd")
const CabinExterior := preload("res://scripts/level/cabin_exterior.gd")
const Player := preload("res://scripts/level/player.gd")
const CabinHud := preload("res://scripts/level/cabin_hud.gd")
const LookPresets := preload("res://scripts/level/look_presets.gd")
const WorkbenchScript := preload("res://scripts/workbench.gd")
const SKY_SHADER := preload("res://shaders/level/dusk_sky.gdshader")
const FIREPLACE_SCENE := "res://scenes/fireplace.tscn"
const FOREST_SCENE := "res://scenes/forest.tscn"
const OutdoorLight := preload("res://scripts/outdoor/outdoor_light.gd")
const AxeScript := preload("res://scripts/felling/axe.gd")
const WoodRulesS := preload("res://scripts/felling/wood_rules.gd")
const BrushBundleS := preload("res://scripts/felling/brush_bundle.gd")
const LoadingScreen := preload("res://scripts/ui/loading_screen.gd")
const FellingTreeScript := preload("res://scripts/felling/felling_tree.gd")
const WOOD_SHADER := preload("res://shaders/felling/felling_wood.gdshader")
const BandCacheScript := preload("res://scripts/felling/band_cache.gd")
## The chopping block with the axe stuck in it, next to the door (outside).
const AXE_BLOCK_POS := Vector2(6.3, 9.4)

enum Mode { WALK, BENCH, FIRE, SEATED, TRANSIT }
const MODE_NAMES := ["walk", "bench", "fireplace", "seated", "transition"]

## Command-line flags that belong to the cabin; all the other
## "--something" are workbench tests and start the workbench mode right away.
const OWN_FLAGS := ["--fireplace", "--cabin", "--no-fireplace", "--looks", "--forest", "--no-forest", "--fell", "--axe", "--prepare", "--bark", "--buck", "--limb"]
const OWN_PREFIXES := ["--lang=", "--seed=", "--autostart=", "--timeout=", "--stall=", "--shots=", "--time-scale=", "--look=", "--time-of-day=", "--quality=", "--species=", "--only-views="]

const QUALITY_NAMES := ["Low", "Medium", "High"]
const TIME_SCALES := [1.0, 3.0, 10.0, 30.0]
const SPAWN := Vector3(2.0, 0.0, 4.5)
const BENCH_STAND := Vector3(0.0, 0.0, 0.95)
const FIREPLACE_XFORM := Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(-4.0, 0.0, 3.0))
const TRANSITION_TIME := 0.6
const WALK_FOV := 72.0
const FIRE_FOV := 58.0
const SEAT_FOV := 64.0
const INTERACT_DIST := 2.2
const SEAT_YAW_LIMIT := 75.0
const SEAT_PITCH_LIMIT := 40.0
## Keys read continuously by the workbench (Input.is_key_pressed): the workbench
## turns back on only when they are all released, otherwise E would rotate the piece.
const LATCH_KEYS := [KEY_E, KEY_Q, KEY_W, KEY_A, KEY_S, KEY_D, KEY_Z]
const AMBIENT_EVENING := 0.26

@onready var wb: Node3D = $Workbench
@onready var player: Player = $Player
@onready var hud: CabinHud = $CabinHUD

var mode := Mode.WALK
var fireplace: Node3D = null
var view_cam: Camera3D
var quality := 1
var time_index := 0

var _env_walk: Environment
var _env_view: Environment
var _bench_env: Environment
var _shell: Dictionary = {}
var _sun: DirectionalLight3D
var _sun_energy := 1.6
var _bench_latch := false
var _target: Area3D = null
var _perf_timer := 0.0
var _shots_dir := ""
var _mouse_released := false
## Graphics styles (F6): here for the whole cabin, workbench included.
var looks: LookPresets

# front door (pivot on the hinge side, see cabin_builder._door)
const DOOR_OPEN_ANGLE := deg_to_rad(100.0)
const DOOR_TIME := 0.9
var _door: Node3D = null
var _door_open := false
var _door_t := 0.0 ## 0 closed .. 1 open

## The forest outside and its light (Sun, sky, time of day F7). Null in the workbench
## tests and with --no-forest: then everything as before (evening, no Sun).
var forest: Node3D = null
var outdoor: OutdoorLight = null
## The axe (only with the forest): taken from the chopping block with E.
var axe: AxeScript = null
var holding_axe := false
var twigs_held := 0 ## twigs picked up towards the next bundle of brushwood
var _twig_material: Material = null ## bark of the last twigs picked up (for the bundle)
var _block_axe: Node3D = null
var _axe_shown := false
var _shake := 0.0

# camera transition in progress
var _trans_active := false
var _trans_from := Transform3D()
var _trans_to := Transform3D()
var _trans_fov := Vector2(70.0, 70.0)
var _trans_env := Vector2.ZERO ## blend towards the workbench environment (0 = evening, 1 = workbench)
var _trans_sun := Vector2.ZERO ## Sun energy at the start and at the end
var _trans_t := 0.0
var _trans_dur := TRANSITION_TIME
var _trans_done := Callable()

# seated on the chair
var _seat_base := Transform3D()
var _seat_yaw0 := 0.0
var _seat_pitch0 := 0.0
var _seat_look := Vector2.ZERO ## target (yaw, pitch) in radians relative to the chair pose
var _seat_look_s := Vector2.ZERO
var _seat_time := 0.0


func _ready() -> void:
	_sun = wb.get_node_or_null("Sun") as DirectionalLight3D
	if _sun != null:
		_sun_energy = _sun.light_energy
		# the workbench Sun must not see the cabin as an obstacle (the ceiling
		# would cover the table): the cabin meshes are on layer 2
		if "shadow_caster_mask" in _sun:
			_sun.set("shadow_caster_mask", 0xFFFFF & ~CabinBuilder.SHELL_LAYER)
	var wenv := wb.get_node_or_null("WorldEnvironment") as WorldEnvironment
	if wenv != null:
		_bench_env = wenv.environment
	# the workbench floor and wall are replaced by the cabin (the collision stays)
	var floor_mesh := wb.get_node_or_null("Floor/Mesh") as Node3D
	if floor_mesh != null:
		floor_mesh.visible = false
	var wall := wb.get_node_or_null("Wall") as Node3D
	if wall != null:
		wall.visible = false
	# the workbench's infinite plane becomes the only floor of the cabin (up to the
	# threshold): outside is the forest terrain, lower down
	var floor_shape := wb.get_node_or_null("Floor/Shape") as CollisionShape3D
	if floor_shape != null:
		var fb := BoxShape3D.new()
		fb.size = Vector3(CabinBuilder.X1 - CabinBuilder.X0 + 0.2, 1.0, CabinBuilder.Z1 + 0.42 - CabinBuilder.Z0)
		floor_shape.shape = fb
		floor_shape.position = Vector3(0.0, -0.5, (CabinBuilder.Z0 + CabinBuilder.Z1 + 0.42) * 0.5)
	_shell = CabinBuilder.build(self)
	CabinExterior.build(self)
	_door = _shell.get("door") as Node3D
	_make_bench_area()
	_make_environments()
	# graphics quality before the forest (the forest reads it when it is born): --quality=N for tests
	var q0: Variant = wb.get("quality")
	quality = int(q0) if q0 != null else 1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--quality="):
			quality = clampi(a.trim_prefix("--quality=").to_int(), 0, QUALITY_NAMES.size() - 1)
			if wb.has_method("set_quality"):
				wb.call("set_quality", quality)
	if _foreign_flags().is_empty() and not ("--no-forest" in OS.get_cmdline_user_args()):
		outdoor = OutdoorLight.new()
		outdoor.setup(self, [_env_walk, _env_view] as Array[Environment], _shell.get("window_lights", []))
		outdoor.apply_time(_start_time_index())
		_spawn_forest()
	view_cam = Camera3D.new()
	view_cam.name = "ViewCam"
	view_cam.environment = _env_view
	view_cam.near = 0.03
	view_cam.fov = WALK_FOV
	add_child(view_cam)
	player.eyes.environment = _env_walk
	player.eyes.fov = WALK_FOV
	player.eyes.near = 0.04
	_spawn_fireplace()
	if forest != null:
		_make_axe_block()
		axe = AxeScript.new()
		axe.name = "Axe"
		player.eyes.add_child(axe)
		axe.forest = forest
		axe.message.connect(func(t: String) -> void: hud.toast(t))
		axe.shake.connect(func(s: float) -> void: _shake = maxf(_shake, s))
		axe.report_ready.connect(_show_felling_report)
	var q: Variant = wb.get("quality")
	quality = int(q) if q != null else 1
	_apply_quality(quality)
	# after the fireplace: so it also finds its stones and the chair
	looks = LookPresets.new()
	looks.quality = quality
	looks.setup(self)
	_apply_look(LookPresets.start_index_from_args(), false)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			_shots_dir = a.trim_prefix("--shots=")
	var foreign := _foreign_flags()
	if not foreign.is_empty():
		# workbench tests (--views, --spoon, ...): straight to the workbench, like the previous scene
		print("Cabin: workbench flags %s -> workbench mode" % [foreign])
		_enter_bench_immediate()
		return
	_set_bench_processing(false)
	_set_bench_visuals(false)
	player.place(SPAWN, 0.0)
	player.look_toward(Vector3(-1.0, 1.1, 2.6))
	_to_walk()
	if "--cabin" in OS.get_cmdline_user_args():
		_cabin_test.call_deferred()
	elif "--fireplace" in OS.get_cmdline_user_args():
		_fireplace_test.call_deferred()
	elif "--looks" in OS.get_cmdline_user_args():
		_looks_test.call_deferred()
	elif "--forest" in OS.get_cmdline_user_args():
		_forest_test.call_deferred()
	elif "--fell" in OS.get_cmdline_user_args():
		_fell_test.call_deferred()
	elif "--axe" in OS.get_cmdline_user_args():
		_axe_test.call_deferred()
	elif "--prepare" in OS.get_cmdline_user_args():
		_prepare_test.call_deferred()
	elif "--bark" in OS.get_cmdline_user_args():
		_bark_test.call_deferred()
	elif "--buck" in OS.get_cmdline_user_args():
		_buck_test.call_deferred()
	elif "--limb" in OS.get_cmdline_user_args():
		_limb_test.call_deferred()
	else:
		hud.set_fade(1.0)
		_start_after_loading()


func _foreign_flags() -> Array[String]:
	var out: Array[String] = []
	for a in OS.get_cmdline_user_args():
		if not a.begins_with("--") or a in OWN_FLAGS:
			continue
		var own := false
		for p: String in OWN_PREFIXES:
			if a.begins_with(p):
				own = true
		if not own:
			out.append(a)
	return out


# --- Construction ----------------------------------------------------------------------

func _make_bench_area() -> void:
	var a := Area3D.new()
	a.name = "BenchArea"
	a.collision_layer = 32
	a.collision_mask = 0
	a.monitoring = false
	a.monitorable = true
	a.add_to_group("interact_bench")
	a.set_meta("prompt", tr("E — Work at the workbench"))
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	# around the table; in front it stops at z = 0.45, before where the player arrives
	box.size = Vector3(1.75, 1.3, 1.1)
	cs.shape = box
	cs.position = Vector3(0.0, 0.65, -0.1)
	a.add_child(cs)
	add_child(a)


## Evening environment for the player's camera (the workbench one keeps its
## own WorldEnvironment): low warm ambient light, AgX, SSAO, glow only
## for what is brighter than white (embers, flames), twilight sky
## from the windows. No sky reflections: we are indoors.
func _make_environments() -> void:
	var e := Environment.new()
	e.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sm := ShaderMaterial.new()
	sm.shader = SKY_SHADER
	sky.sky_material = sm
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.62, 0.5, 0.4)
	e.ambient_light_energy = AMBIENT_EVENING
	e.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	e.tonemap_mode = Environment.TONE_MAPPER_AGX
	e.tonemap_exposure = 1.05
	e.ssao_enabled = true
	e.ssao_radius = 0.6
	e.ssao_intensity = 1.6
	e.ssao_power = 1.4
	e.glow_enabled = true
	e.glow_intensity = 0.7
	e.glow_strength = 1.0
	e.glow_bloom = 0.0
	# threshold above white (bright orange embers reach ~2-4) and a cap on the
	# luminance: the flames (HDR up to tens) give a soft halo instead of
	# spreading into a white blotch that erases tongues and logs
	e.glow_hdr_threshold = 1.5
	e.glow_hdr_scale = 2.0
	e.glow_hdr_luminance_cap = 8.0
	e.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	# no level 1 (the narrowest one smears the shape), halo on the wide levels
	for i in 7:
		e.set_glow_level(i, [0.0, 0.0, 1.0, 0.85, 0.6, 0.25, 0.0][i])
	e.volumetric_fog_enabled = false
	e.volumetric_fog_density = 0.012
	e.volumetric_fog_albedo = Color(0.85, 0.8, 0.75)
	e.volumetric_fog_length = 9.0
	e.volumetric_fog_ambient_inject = 0.0
	e.adjustment_enabled = true
	e.adjustment_saturation = 1.06
	e.adjustment_contrast = 1.03
	_env_walk = e
	_env_view = e.duplicate() as Environment


## Starting time of day: --time-of-day=N (0 afternoon, 1 sunset, 2 evening).
func _start_time_index() -> int:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--time-of-day="):
			return clampi(a.trim_prefix("--time-of-day=").to_int(), 0, OutdoorLight.TIME_NAMES.size() - 1)
	return 1


func _spawn_forest() -> void:
	if not ResourceLoader.exists(FOREST_SCENE):
		print("Cabin: scenes/forest.tscn does not exist yet, no forest")
		return
	var ps := load(FOREST_SCENE) as PackedScene
	if ps == null:
		push_warning("Cabin: cannot load " + FOREST_SCENE)
		return
	forest = ps.instantiate() as Node3D
	forest.name = "Forest"
	if outdoor != null:
		forest.set("time_index", outdoor.time_index)
	add_child(forest)
	if forest.has_signal("edge_reached"):
		forest.connect("edge_reached", func() -> void:
			if mode == Mode.WALK:
				hud.toast(tr("The forest is too dense here: you can't go any further."), 2.8))


## F7: time of day. The graphics styles remember the new base of lights and environments.
func _cycle_time() -> void:
	if outdoor == null:
		return
	var next := outdoor.time_index + 1
	looks.rebase_lighting(func() -> void: outdoor.apply_time(next))
	outdoor.apply_look(looks.current)
	if forest != null and forest.has_method("set_time"):
		forest.call("set_time", outdoor.time_index)
	hud.toast(tr("Time: %s") % outdoor.time_name())


func _spawn_fireplace() -> void:
	if "--no-fireplace" in OS.get_cmdline_user_args():
		print("Cabin: --no-fireplace, no fireplace")
		return
	if not ResourceLoader.exists(FIREPLACE_SCENE):
		print("Cabin: scenes/fireplace.tscn does not exist yet, no fireplace")
		return
	var ps := load(FIREPLACE_SCENE) as PackedScene
	if ps == null:
		push_warning("Cabin: cannot load " + FIREPLACE_SCENE)
		return
	fireplace = ps.instantiate() as Node3D
	if fireplace == null:
		return
	fireplace.name = "Fireplace"
	fireplace.transform = FIREPLACE_XFORM
	add_child(fireplace)
	if fireplace.has_signal("notice"):
		fireplace.connect("notice", func(text: String) -> void: hud.toast(text))


# --- Workbench: switching on and off without ever stopping the root node ---------------
# (the wood scraps are children of the workbench: with the node DISABLED they would stay
# frozen in mid-air)

func _set_bench_processing(on: bool) -> void:
	for n: Node in [wb, wb.get_node_or_null("Tools"), wb.get_node_or_null("Camera")]:
		if n == null:
			continue
		n.set_process(on)
		n.set_process_unhandled_input(on)
		n.set_process_input(on)


func _set_bench_visuals(on: bool) -> void:
	var bh := wb.get_node_or_null("HUD") as CanvasLayer
	if bh != null:
		bh.visible = on
	var tools := wb.get_node_or_null("Tools") as Node3D
	if tools != null:
		# the tool preview is drawn without depth test: it would be seen through the walls
		tools.visible = on


## Closes gestures left half-done before switching the workbench off.
func _bench_cleanup() -> void:
	var tools := wb.get_node_or_null("Tools")
	if tools != null and tools.has_method("is_busy") and tools.call("is_busy"):
		var ptr: Variant = tools.get("_pointer")
		tools.call("release", ptr if ptr is Vector2 else Vector2.ZERO)
	for p: String in ["_rotating", "_alt_rotating", "_panning"]:
		if p in wb:
			wb.set(p, false)
	if tools != null and "fine" in tools:
		tools.set("fine", false)


func _bench_camera() -> Camera3D:
	return wb.get_node_or_null("Camera") as Camera3D


func _enter_bench_immediate() -> void:
	mode = Mode.BENCH
	_reset_time_speed()
	player.set_active(false)
	var cam := _bench_camera()
	if cam != null:
		cam.make_current()
	_set_bench_visuals(true)
	_set_bench_processing(true)
	_bench_latch = false
	if _sun != null:
		_sun.visible = true
		_sun.light_energy = _sun_energy
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	hud.visible = false


func _enter_bench() -> void:
	var cam := _bench_camera()
	if cam == null:
		return
	_reset_time_speed()
	var from := player.eyes.global_transform
	var from_fov := player.eyes.fov
	player.set_active(false)
	player.place(BENCH_STAND, 0.0, deg_to_rad(-22.0))
	if _sun != null:
		_sun.light_energy = 0.0
		_sun.visible = true
	_start_transition(from, from_fov, cam.global_transform, cam.fov, Vector2(0.0, 1.0), Vector2(0.0, _sun_energy), _bench_arrived)


func _bench_arrived() -> void:
	var cam := _bench_camera()
	if cam != null:
		cam.make_current()
	_set_bench_visuals(true)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Input.warp_mouse(get_viewport().get_visible_rect().size * 0.5)
	_bench_latch = true
	mode = Mode.BENCH
	hud.set_crosshair(false)
	hud.set_prompt("")
	hud.set_hints("")
	hud.set_status("")
	hud.toast(tr("Esc: back to the room"), 3.0)


func _exit_bench() -> void:
	var cam := _bench_camera()
	_bench_cleanup()
	_set_bench_processing(false)
	_set_bench_visuals(false)
	_bench_latch = false
	# the workbench may have changed quality with F4: the cabin aligns
	var q: Variant = wb.get("quality")
	if q != null and int(q) != quality:
		quality = int(q)
		_apply_quality(quality)
	player.place(BENCH_STAND, 0.0, deg_to_rad(-22.0))
	var from := cam.global_transform if cam != null else player.eye_transform()
	var fov := cam.fov if cam != null else WALK_FOV
	_start_transition(from, fov, player.eye_transform(), WALK_FOV, Vector2(1.0, 0.0), Vector2(_sun_energy, 0.0), _to_walk)


# --- Fireplace and chair -----------------------------------------------------------------

## Centre of the hearth (world coordinates), to orient the gaze.
func _fire_center() -> Vector3:
	var local := Vector3(0.0, 0.45, 0.3)
	if fireplace != null:
		return fireplace.global_transform * local
	return FIREPLACE_XFORM * local


func _enter_fire() -> void:
	if fireplace == null:
		return
	var to: Transform3D
	if fireplace.has_method("get_view_transform"):
		to = fireplace.call("get_view_transform")
	else:
		to = Transform3D(Basis(), fireplace.global_transform * Vector3(0.0, 0.85, 1.15)).looking_at(_fire_center(), Vector3.UP)
	var from := player.eyes.global_transform
	var from_fov := player.eyes.fov
	if mode == Mode.SEATED:
		from = view_cam.global_transform
		from_fov = view_cam.fov
	player.set_active(false)
	var fov := FIRE_FOV
	if fireplace.has_method("get_view_fov"):
		fov = float(fireplace.call("get_view_fov"))
	_start_transition(from, from_fov, to, fov, Vector2.ZERO, Vector2.ZERO, _fire_arrived)


func _fire_arrived() -> void:
	mode = Mode.FIRE
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	hud.set_crosshair(false)
	hud.set_prompt("")
	if fireplace != null and fireplace.has_method("enter_station"):
		fireplace.call("enter_station", view_cam)
	_update_hints()


func _exit_fire() -> void:
	if fireplace != null and fireplace.has_method("exit_station"):
		fireplace.call("exit_station")
	hud.set_tooltip("", Vector2.ZERO)
	var eye := _stand_at_fireplace()
	_start_transition(view_cam.global_transform, view_cam.fov, eye, WALK_FOV, Vector2.ZERO, Vector2.ZERO, _to_walk)


## Places the player in front of the hearth (where the fireplace says) and returns the eye pose.
func _stand_at_fireplace() -> Transform3D:
	var st: Transform3D
	if fireplace != null and fireplace.has_method("get_stand_transform"):
		st = fireplace.call("get_stand_transform")
	else:
		st = FIREPLACE_XFORM * Transform3D(Basis(), Vector3(0.0, 0.0, 1.35))
	var pos := Vector3(st.origin.x, 0.0, st.origin.z)
	if not _capsule_free(pos):
		# a step back towards the centre of the room until there is room
		var away := (Vector3(0.0, 0.0, 2.7) - pos)
		away.y = 0.0
		away = away.normalized()
		for i in 6:
			pos += away * 0.15
			if _capsule_free(pos):
				break
	_place_facing(pos, _fire_center(), -14.0)
	return player.eye_transform()


func _enter_seated() -> void:
	if fireplace == null or not fireplace.has_method("get_seat_transform"):
		return
	var from := player.eyes.global_transform
	var from_fov := player.eyes.fov
	if mode == Mode.FIRE:
		if fireplace.has_method("exit_station"):
			fireplace.call("exit_station")
		hud.set_tooltip("", Vector2.ZERO)
		from = view_cam.global_transform
		from_fov = view_cam.fov
	player.set_active(false)
	_seat_base = fireplace.call("get_seat_transform")
	var fwd := -_seat_base.basis.z
	_seat_yaw0 = atan2(-fwd.x, -fwd.z)
	_seat_pitch0 = asin(clampf(fwd.normalized().y, -1.0, 1.0))
	_seat_look = Vector2.ZERO
	_seat_look_s = Vector2.ZERO
	_start_transition(from, from_fov, _seat_pose(0.0), SEAT_FOV, Vector2.ZERO, Vector2.ZERO, _seat_arrived)


func _seat_arrived() -> void:
	mode = Mode.SEATED
	_seat_time = 0.0
	_capture_mouse()
	hud.set_crosshair(true)
	hud.set_prompt("")
	_update_hints()


## Camera pose when seated: free gaze within limits + slow breathing.
func _seat_pose(t: float) -> Transform3D:
	var b := Basis(Vector3.UP, _seat_yaw0 + _seat_look_s.x) * Basis(Vector3.RIGHT, _seat_pitch0 + _seat_look_s.y)
	var breath := sin(t * TAU / 4.6)
	var o := _seat_base.origin + Vector3.UP * breath * 0.005 + b.z * breath * 0.003
	b = b * Basis(Vector3.RIGHT, sin(t * TAU / 4.6 + 0.8) * 0.0025)
	return Transform3D(b, o)


func _stand_up() -> void:
	var o := Vector3(_seat_base.origin.x, 0.0, _seat_base.origin.z)
	var b := _seat_base.basis
	var right := Vector3(b.x.x, 0.0, b.x.z).normalized()
	var back := Vector3(b.z.x, 0.0, b.z.z).normalized()
	var spot := o + back * 0.85
	for c: Vector3 in [o + right * 0.62, o - right * 0.62, o + back * 0.7, o + (right + back) * 0.5, o + (back - right) * 0.5]:
		if _capsule_free(c):
			spot = c
			break
	_place_facing(spot, _fire_center(), -12.0)
	_start_transition(view_cam.global_transform, view_cam.fov, player.eye_transform(), WALK_FOV, Vector2.ZERO, Vector2.ZERO, _to_walk)


func _place_facing(pos: Vector3, look_point: Vector3, pitch_deg: float) -> void:
	var d := look_point - pos
	player.place(pos, atan2(-d.x, -d.z), deg_to_rad(pitch_deg))


## Is there room for the player standing at that point? (walls, table, hearth, chair)
func _capsule_free(pos: Vector3) -> bool:
	if pos.x < CabinBuilder.X0 + 0.35 or pos.x > CabinBuilder.X1 - 0.35 or pos.z < CabinBuilder.Z0 + 0.35 or pos.z > CabinBuilder.Z1 - 0.35:
		return false
	var shape_node := player.get_node_or_null("Shape") as CollisionShape3D
	if shape_node == null or shape_node.shape == null:
		return true
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape_node.shape
	q.transform = Transform3D(Basis(), pos + Vector3.UP * (shape_node.position.y + 0.03))
	q.collision_mask = 1
	q.exclude = [player.get_rid()]
	return get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()


## Captures the mouse and discards the first movements: on switching to "captured"
## Godot may send a big cursor jump that would turn the view.
func _capture_mouse() -> void:
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		player.ignore_motion(0.12)


func _to_walk() -> void:
	mode = Mode.WALK
	_reset_time_speed()
	player.eyes.make_current()
	player.set_active(true)
	if _sun != null:
		_sun.visible = false
		_sun.light_energy = _sun_energy
	_mouse_released = false
	_capture_mouse()
	hud.visible = true
	hud.set_crosshair(true)
	_update_hints()


# --- Camera transitions ---------------------------------------------------

func _start_transition(from: Transform3D, from_fov: float, to: Transform3D, to_fov: float,
		env_blend: Vector2, sun: Vector2, done: Callable) -> void:
	view_cam.global_transform = from
	view_cam.fov = from_fov
	view_cam.make_current()
	_trans_from = from
	_trans_to = to
	_trans_fov = Vector2(from_fov, to_fov)
	_trans_env = env_blend
	_trans_sun = sun
	_trans_t = 0.0
	# long trips a bit slower, small moves faster
	var dist := from.origin.distance_to(to.origin)
	_trans_dur = clampf(TRANSITION_TIME * (0.7 + dist * 0.25), 0.45, 0.9)
	_trans_done = done
	_trans_active = true
	mode = Mode.TRANSIT
	hud.set_crosshair(false)
	hud.set_prompt("")
	_blend_env(env_blend.x)


func _update_transition(delta: float) -> void:
	_trans_t = minf(_trans_t + delta / _trans_dur, 1.0)
	var e := _trans_t * _trans_t * (3.0 - 2.0 * _trans_t) # ease in-out
	var xf := _trans_from.interpolate_with(_trans_to, e)
	view_cam.global_transform = xf.orthonormalized()
	view_cam.fov = lerpf(_trans_fov.x, _trans_fov.y, e)
	_blend_env(lerpf(_trans_env.x, _trans_env.y, e))
	if _sun != null and _sun.visible:
		_sun.light_energy = lerpf(_trans_sun.x, _trans_sun.y, e)
	if _trans_t >= 1.0:
		_trans_active = false
		view_cam.global_transform = _trans_to
		if _trans_done.is_valid():
			_trans_done.call()


## Brings the transit camera's environment closer to the workbench one (k = 1),
## so that on arrival the camera switch doesn't make the light "jump".
func _blend_env(k: float) -> void:
	if _bench_env == null:
		return
	# (from the current evening environment: the graphics style may have changed it)
	_env_view.ambient_light_energy = lerpf(_env_walk.ambient_light_energy, _bench_env.ambient_light_energy, k)
	_env_view.ambient_light_color = _env_walk.ambient_light_color.lerp(_bench_env.ambient_light_color, k)
	_env_view.glow_intensity = lerpf(_env_walk.glow_intensity, _bench_env.glow_intensity, k)


# --- Loop --------------------------------------------------------------------------

func _process(delta: float) -> void:
	if _trans_active:
		_update_transition(delta)
	_update_door(delta)
	_sync_axe(delta)
	match mode:
		Mode.BENCH:
			if _bench_latch and not _any_latch_key():
				_bench_latch = false
				_set_bench_processing(true)
		Mode.SEATED:
			_seat_time += delta
			_seat_look_s = _seat_look_s.lerp(_seat_look, 1.0 - exp(-delta * 10.0))
			view_cam.global_transform = _seat_pose(_seat_time)
		Mode.FIRE:
			if fireplace != null and fireplace.has_method("tooltip_text"):
				hud.set_tooltip(str(fireplace.call("tooltip_text")), get_viewport().get_mouse_position())
	_perf_timer += delta
	if _perf_timer >= 0.25:
		_perf_timer = 0.0
		_update_status()
		if hud.perf_visible():
			hud.set_perf(_perf_text())


func _physics_process(_delta: float) -> void:
	if mode == Mode.WALK and player.active:
		_update_target()


func _any_latch_key() -> bool:
	for k: int in LATCH_KEYS:
		if Input.is_key_pressed(k as Key) or Input.is_physical_key_pressed(k as Key):
			return true
	return false


## What is under the crosshair: ray from the eyes against the interactive areas
## (layer 32); walls and the table (layer 1) stop it.
func _update_target() -> void:
	var cam := player.eyes
	var from := cam.global_position
	var to := from - cam.global_transform.basis.z * INTERACT_DIST
	var q := PhysicsRayQueryParameters3D.create(from, to, 1 | 32, [player.get_rid()])
	q.collide_with_areas = true
	q.collide_with_bodies = true
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	var area: Area3D = null
	if not hit.is_empty() and hit["collider"] is Area3D:
		var a := hit["collider"] as Area3D
		if a.is_in_group("interact_bench") or a.is_in_group("interact_fireplace") or a.is_in_group("interact_chair") \
				or a.is_in_group("interact_door") or a.is_in_group("interact_axe") or a.is_in_group("interact_twig") \
				or a.is_in_group("interact_bundle"):
			area = a
	_target = area
	if area == null:
		hud.set_prompt("")
		hud.set_crosshair(not _mouse_released, false)
		return
	var text := str(area.get_meta("prompt", tr("E — Interact")))
	if area.is_in_group("interact_door"):
		text = tr("E — Close the door") if _door_open else tr("E — Open the door")
	elif area.is_in_group("interact_axe"):
		text = tr("E — Put the axe down") if holding_axe else tr("E — Take the axe")
	elif area.is_in_group("interact_twig"):
		text = tr("E — Pick up the twigs (%d/%d)") % [twigs_held, WoodRulesS.BUNDLE_N]
	elif area.is_in_group("interact_bundle"):
		text = tr("A bundle of brushwood (carrying it comes later)")
	if area.is_in_group("interact_fireplace") and fireplace != null and fireplace.has_method("is_lit") and not fireplace.call("is_lit"):
		text += tr("     F — Light the fire")
	hud.set_prompt(text)
	hud.set_crosshair(not _mouse_released, true)


func _interact() -> void:
	if _target == null:
		return
	if _target.is_in_group("interact_bench"):
		_enter_bench()
	elif _target.is_in_group("interact_fireplace"):
		_enter_fire()
	elif _target.is_in_group("interact_chair"):
		_enter_seated()
	elif _target.is_in_group("interact_door"):
		toggle_door()
	elif _target.is_in_group("interact_twig"):
		_pick_up_twigs(_target)
	elif _target.is_in_group("interact_axe"):
		holding_axe = not holding_axe
		if _block_axe != null:
			_block_axe.visible = not holding_axe
		hud.toast(tr("You took the axe") if holding_axe else tr("Axe put back on the block"))
		_update_hints()


## Twigs picked up (twig_item.gd, or a thin piece of branch): counted; every WoodRules.BUNDLE_N
## they become a bundle of brushwood on the ground in front of you.
func _pick_up_twigs(area: Area3D) -> void:
	var owner_node: Node = area.get_meta("twig_owner", null)
	if owner_node == null or not is_instance_valid(owner_node):
		return
	var ft: Node = owner_node.get("tree")
	if ft != null and is_instance_valid(ft) and ft.has_method("stick_material"):
		_twig_material = ft.call("stick_material")
	twigs_held += int(owner_node.call("pick_up"))
	_target = null
	if twigs_held >= WoodRulesS.BUNDLE_N:
		twigs_held -= WoodRulesS.BUNDLE_N
		var fwd := -player.eyes.global_transform.basis.z
		fwd.y = 0.0
		fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
		var at := player.global_position + fwd * 0.9
		at.y = _ground_y(at.x, at.z)
		var b: Node3D = BrushBundleS.make(at, fwd.cross(Vector3.UP), _twig_material, WoodRulesS.BUNDLE_N)
		add_child(b)
		hud.toast(tr("A bundle of brushwood! (%d twigs)") % WoodRulesS.BUNDLE_N)
	else:
		hud.toast(tr("Twigs: %d/%d") % [twigs_held, WoodRulesS.BUNDLE_N])


## Normal start: the loading screen (bar, phase, waiting phrases) until
## the forest is ready, then the fade.
func _start_after_loading() -> void:
	# the start screen's loading screen, kept up during the scene change: ours replaces it
	var pre := get_node_or_null("/root/StartLoading")
	if forest == null or not forest.has_signal("loaded") or bool(forest.get("loading_done")):
		if pre != null:
			pre.queue_free()
		hud.fade_to(0.0, 1.4)
		return
	var screen: CanvasLayer = LoadingScreen.new()
	add_child(screen)
	if pre != null:
		print("CABIN: loading screen of the cabin up %d ms after Play (%d ms after the scene change)" % [Time.get_ticks_msec() - int(pre.get_meta("t0", 0)), Time.get_ticks_msec() - int(pre.get_meta("t_change", 0))])
		pre.queue_free()
	forest.connect("loading_step", func(f: float, phase: String) -> void:
		if is_instance_valid(screen):
			screen.call("set_progress", f, phase))
	if _shots_dir != "":
		# to check the screen: a photo halfway through loading
		get_tree().create_timer(2.5).timeout.connect(func() -> void: _shot("loading"))
	await forest.loaded
	screen.call("finish", 0.8)
	hud.set_fade(0.0)
	# a forest from a seed: say which one (to find it again)
	var ws := int(forest.get("world_seed"))
	if ws != 0:
		get_tree().create_timer(1.2).timeout.connect(func() -> void:
			hud.toast(tr("Forest seed: %d") % ws, 4.0))


## In tests: waits for the forest to be ready (or a few seconds if there is none).
func _forest_ready() -> void:
	if forest != null and forest.has_signal("loaded") and not bool(forest.get("loading_done")):
		await forest.loaded
	else:
		await _wait(1.0)


## The axe is seen and works only while walking (not at the workbench, the fireplace, seated).
## Here also the shaking of the view on hits.
func _sync_axe(delta: float) -> void:
	if axe == null:
		return
	var show := holding_axe and mode == Mode.WALK and not _mouse_released
	if forest != null and "prepare_enabled" in forest:
		forest.set("prepare_enabled", holding_axe)
	if show != _axe_shown:
		_axe_shown = show
		axe.set_enabled(show)
	if _shake > 0.0:
		_shake = maxf(_shake - delta * 3.0, 0.0)
		var k := _shake * _shake * 0.02
		player.eyes.h_offset = randf_range(-k, k)
		player.eyes.v_offset = randf_range(-k, k)
	elif player.eyes.h_offset != 0.0:
		player.eyes.h_offset = 0.0
		player.eyes.v_offset = 0.0


## The chopping block outside the door, with the axe stuck in it.
func _make_axe_block() -> void:
	var y := _ground_y(AXE_BLOCK_POS.x, AXE_BLOCK_POS.y)
	var root := Node3D.new()
	root.name = "ChoppingBlock"
	root.position = Vector3(AXE_BLOCK_POS.x, y, AXE_BLOCK_POS.y)
	add_child(root)
	var h := 0.48
	var r := 0.27
	var mi := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = r
	cyl.bottom_radius = r * 1.06
	cyl.height = h + 0.15
	cyl.radial_segments = 28
	mi.mesh = cyl
	mi.position = Vector3(0.0, (h - 0.15) * 0.5, 0.0)
	var m := ShaderMaterial.new()
	m.shader = WOOD_SHADER
	m.set_shader_parameter("radius_base", r)
	m.set_shader_parameter("radius_top", r)
	m.set_shader_parameter("ring_density", 80.0)
	m.set_shader_parameter("fresh", 0.0)
	# old wood, greyed on top
	m.set_shader_parameter("sap_color", Color(0.62, 0.55, 0.47))
	m.set_shader_parameter("heart_color", Color(0.56, 0.48, 0.4))
	m.set_shader_parameter("late_color", Color(0.42, 0.35, 0.28))
	var dir := "res://assets/textures/logs/oak/"
	for f in DirAccess.get_files_at(dir):
		var low := f.to_lower()
		if low.ends_with(".import"):
			continue
		if "diff" in low:
			m.set_shader_parameter("bark_albedo", load(dir + f))
		elif "nor_gl" in low:
			m.set_shader_parameter("bark_normal", load(dir + f))
		elif "arm" in low:
			m.set_shader_parameter("bark_arm", load(dir + f))
	mi.material_override = m
	root.add_child(mi)
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = r
	shape.height = h
	cs.shape = shape
	cs.position = Vector3(0.0, h * 0.5, 0.0)
	body.add_child(cs)
	root.add_child(body)
	var ps := load(AxeScript.AXE_SCENE) as PackedScene
	if ps != null:
		_block_axe = ps.instantiate() as Node3D
		var b := Basis(Vector3.UP, 0.5) * Basis(Vector3.RIGHT, deg_to_rad(118.0))
		_block_axe.transform = Transform3D(b, Vector3(0.0, h - 0.025, 0.0) - b * Vector3(0.0, 0.36, 0.17))
		root.add_child(_block_axe)
	var area := Area3D.new()
	area.collision_layer = 32
	area.collision_mask = 0
	area.monitoring = false
	area.monitorable = true
	area.add_to_group("interact_axe")
	var acs := CollisionShape3D.new()
	var abox := BoxShape3D.new()
	abox.size = Vector3(0.9, 1.1, 0.9)
	acs.shape = abox
	acs.position = Vector3(0.0, 0.6, 0.0)
	area.add_child(acs)
	root.add_child(area)


## The report card of the felled tree (wide tolerances: it is a relaxed game).
func _show_felling_report(r: Dictionary) -> void:
	var lines: Array[String] = [tr("Tree felled! (%s, Ø %d cm)") % [tr(str(r.get("species", "")).capitalize()), int(float(r.get("diameter", 0.0)) * 100.0)]]
	var nd := float(r.get("notch_depth", 0.0)) * 100.0
	var na := float(r.get("notch_angle", 0.0))
	var ht := float(r.get("hinge_thickness", 0.0)) * 100.0
	var de := float(r.get("direction_error", 0.0))
	lines.append(tr("Notch: %d%% of the diameter %s · opening %d° %s") % [int(nd), "✓" if nd >= 15.0 and nd <= 45.0 else "·", int(na), "✓" if na >= 35.0 else "·"])
	lines.append(tr("Hinge: %d%% %s · direction: %d° from the notch %s") % [int(ht), "✓" if ht >= 4.0 and ht <= 20.0 else "·", int(de), "✓" if de <= 20.0 else "·"])
	var secs := int(float(r.get("time", 0.0)))
	lines.append(tr("%d hits · %d:%02d") % [int(r.get("hits", 0)), secs / 60, secs % 60])
	hud.toast("\n".join(lines), 9.0)


func toggle_door() -> void:
	_door_open = not _door_open


## Animates the door towards open/closed (slows down at the end, like a heavy door).
func _update_door(delta: float) -> void:
	if _door == null:
		return
	var goal := 1.0 if _door_open else 0.0
	if is_equal_approx(_door_t, goal):
		return
	_door_t = move_toward(_door_t, goal, delta / DOOR_TIME)
	var e := 1.0 - pow(1.0 - _door_t, 2.2) if _door_open else pow(_door_t, 1.6)
	_door.rotation.y = DOOR_OPEN_ANGLE * e


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	var pressed := key != null and key.pressed and not key.echo
	if pressed and key.keycode == KEY_F7 and outdoor != null:
		_cycle_time()
		get_viewport().set_input_as_handled()
		return
	if pressed and key.keycode == KEY_F6:
		# in all modes, even at the workbench (the workbench inside the cabin doesn't handle it)
		_apply_look(looks.current + 1, true)
		get_viewport().set_input_as_handled()
		return
	if mode == Mode.TRANSIT:
		if pressed and key.keycode == KEY_F3:
			hud.toggle_perf()
		return
	if mode == Mode.BENCH:
		# the workbench handles the rest (F3 and F4 too)
		if pressed and key.keycode == KEY_ESCAPE:
			_exit_bench()
		return
	if pressed and key.keycode == KEY_F3:
		hud.toggle_perf()
		return
	if pressed and key.keycode == KEY_F4:
		_cycle_quality()
		return
	match mode:
		Mode.WALK:
			_walk_input(event, key, pressed)
		Mode.FIRE:
			if pressed and key.keycode == KEY_ESCAPE:
				_exit_fire()
				return
			var used := false
			if fireplace != null and fireplace.has_method("station_input"):
				used = bool(fireplace.call("station_input", event))
			if not used and pressed:
				_fire_keys(key)
		Mode.SEATED:
			if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and player.motion_ok():
				var rel := (event as InputEventMouseMotion).relative * player.mouse_sensitivity
				_seat_look.x = clampf(_seat_look.x - rel.x, -deg_to_rad(SEAT_YAW_LIMIT), deg_to_rad(SEAT_YAW_LIMIT))
				_seat_look.y = clampf(_seat_look.y - rel.y, -deg_to_rad(SEAT_PITCH_LIMIT), deg_to_rad(SEAT_PITCH_LIMIT))
			elif pressed and (key.keycode == KEY_E or key.keycode == KEY_ESCAPE):
				_stand_up()
			elif pressed:
				_fire_keys(key)
			elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
				_capture_mouse()


func _walk_input(event: InputEvent, key: InputEventKey, pressed: bool) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed and _mouse_released:
		_mouse_released = false
		_capture_mouse()
		_update_hints()
		return
	if not pressed:
		return
	match key.keycode:
		KEY_ESCAPE:
			# releases the mouse (to leave the window); a click takes it back
			_mouse_released = Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
			if _mouse_released:
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			else:
				_capture_mouse()
			_update_hints()
		KEY_E:
			_interact()
		KEY_F:
			if _target != null and _target.is_in_group("interact_fireplace"):
				_ignite()


## F and 1-4 in the fire modes (if the fireplace hasn't already used them).
func _fire_keys(key: InputEventKey) -> void:
	if key.keycode == KEY_F:
		_ignite()
	elif key.keycode >= KEY_1 and key.keycode <= KEY_4:
		_set_time_index(key.keycode - KEY_1)


func _ignite() -> void:
	if fireplace != null and fireplace.has_method("ignite"):
		fireplace.call("ignite")


## The accelerated time applies only in front of the fire (FIRE and seated): leaving the
## fireplace it returns to x1, otherwise the stack left there would burn 30 times
## faster while working at the workbench (where the cabin HUD isn't visible).
func _reset_time_speed() -> void:
	if fireplace == null or not ("time_scale" in fireplace):
		return
	if float(fireplace.get("time_scale")) > 1.0:
		_set_time_index(0)


func _set_time_index(i: int) -> void:
	time_index = clampi(i, 0, TIME_SCALES.size() - 1)
	if fireplace != null and fireplace.has_method("set_time_scale"):
		fireplace.call("set_time_scale", TIME_SCALES[time_index])
	hud.toast(tr("Time x%d") % int(TIME_SCALES[time_index]))


# --- Quality, style, status, hints ---------------------------------------------------

## Graphics style (F6): environment, lights and materials of cabin, workbench and fireplace.
## The quality (F4) stays in charge of the expensive switches; the style only changes
## colours, intensity and textures.
func _apply_look(i: int, with_toast: bool) -> void:
	looks.apply(i)
	if outdoor != null:
		outdoor.apply_look(looks.current)
	if forest != null and forest.has_method("set_look"):
		forest.call("set_look", looks.current)
	if "look_name" in wb:
		wb.set("look_name", looks.current_name())
	if with_toast:
		var text := tr("Graphics style: %s") % looks.current_name()
		# when entering the workbench in tests the cabin HUD is hidden: the workbench one is used
		if hud.visible or not wb.has_method("show_toast"):
			hud.toast(text)
		else:
			wb.call("show_toast", text)


func _cycle_quality() -> void:
	quality = (quality + 1) % QUALITY_NAMES.size()
	if wb.has_method("set_quality"):
		wb.call("set_quality", quality)
	_apply_quality(quality)
	hud.toast(tr("Graphics quality: %s") % tr(QUALITY_NAMES[quality]))


## Part of the quality that concerns the cabin (the workbench adjusts the resolution
## and the Sun shadows): ambient occlusion, volumetric fog, lantern
## shadows, and the fireplace.
func _apply_quality(q: int) -> void:
	for e: Environment in [_env_walk, _env_view]:
		if e == null:
			continue
		# ambient occlusion costs ~8 ms on the integrated card at full screen:
		# in the cabin only on High (the walls already have the shadow between the logs in the shader)
		e.ssao_enabled = q >= 2
		e.volumetric_fog_enabled = q >= 2
	for l: Light3D in _shell.get("shadow_lights", []):
		l.shadow_enabled = q >= 1
	if fireplace != null and fireplace.has_method("set_quality"):
		fireplace.call("set_quality", q)
	# levels of detail: on Low the simplified versions are used sooner
	get_viewport().mesh_lod_threshold = [4.0, 2.0, 1.0][q]
	# on Low the styles with photos read only the colour (no normal map)
	if looks != null:
		looks.set_quality(q)
	if outdoor != null:
		outdoor.apply_quality(q)
	if forest != null and forest.has_method("set_quality"):
		forest.call("set_quality", q)


func _update_hints() -> void:
	match mode:
		Mode.WALK:
			if _mouse_released:
				hud.set_hints(tr("Click in the window to resume"))
			else:
				var t := tr("WASD: walk   Shift: run   Space: jump   C / Ctrl: crouch   Mouse: look around\nE: interact   Esc: release the mouse   F3: performance   F4: quality   F6: style   F7: time")
				if holding_axe and axe != null:
					t = axe.hint_text() + "\n" + t
				hud.set_hints(t)
		Mode.FIRE:
			var t := ""
			if fireplace != null and fireplace.has_method("hints_text"):
				t = str(fireplace.call("hints_text"))
			if t == "":
				t = tr("F: light   1-4: time speed\nEsc: back to the room")
			hud.set_hints(t + "\n" + tr("F3: performance · F4: quality · F6: style"))
		Mode.SEATED:
			var t := ""
			if fireplace != null and fireplace.has_method("hints_text"):
				t = str(fireplace.call("hints_text", "seated"))
			if t == "":
				t = tr("F: light the fire   1-4: time speed   E / Esc: stand up")
			hud.set_hints(tr("Mouse: look around   F6: style") + "\n" + t)
		_:
			hud.set_hints("")


func _update_status() -> void:
	if mode == Mode.BENCH or mode == Mode.TRANSIT:
		return
	var t := ""
	if fireplace != null and fireplace.has_method("status_text"):
		var lit: bool = fireplace.call("is_lit") if fireplace.has_method("is_lit") else true
		if mode != Mode.WALK or lit:
			t = str(fireplace.call("status_text"))
	hud.set_status(t)
	if mode == Mode.FIRE:
		_update_hints()


func _perf_text() -> String:
	var vp := get_viewport().get_viewport_rid()
	return "FPS %d   frame %.1f ms   GPU %.1f ms   CPU %.1f ms\ndraw calls %d   objects %d   quality %s   mode %s" % [
		Engine.get_frames_per_second(), 1000.0 / maxf(Engine.get_frames_per_second(), 1.0),
		RenderingServer.viewport_get_measured_render_time_gpu(vp), RenderingServer.viewport_get_measured_render_time_cpu(vp),
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME), QUALITY_NAMES[quality], MODE_NAMES[mode]]


# --- Test: godot --path . res://scenes/cabin.tscn -- --cabin --shots=<folder> ----

func _cabin_test() -> void:
	print("CABIN: start (fireplace present: %s)" % (fireplace != null))
	player.mouse_sensitivity = 0.0 # the real mouse must not move the test poses
	await _wait(1.0)
	var poses := [
		["cabin_01_entrance", SPAWN, Vector3(-1.0, 1.1, 2.6)],
		["cabin_02_toward_fireplace", Vector3(0.4, 0.0, 3.6), Vector3(-3.8, 0.9, 3.0)],
		["cabin_03_toward_workbench", Vector3(1.4, 0.0, 3.0), Vector3(0.0, 0.95, 0.0)],
		["cabin_04_door", Vector3(-1.2, 0.0, 2.4), Vector3(2.5, 1.1, 6.0)],
		["cabin_05_corner", Vector3(3.4, 0.0, 0.1), Vector3(-3.0, 0.9, 4.6)],
		["cabin_06_lantern", Vector3(-0.6, 0.0, 5.0), Vector3(0.9, 2.2, 3.9)],
		["cabin_07_east_window", Vector3(2.2, 0.0, 2.6), Vector3(4.0, 1.4, 2.75)],
		["cabin_07b_window_straight", Vector3(3.0, 0.0, 2.75), Vector3(4.0, 1.65, 2.75)],
	]
	for p: Array in poses:
		player.place(p[1], 0.0)
		player.look_toward(p[2])
		await _wait(0.6)
		await _shot(p[0])
	# real walk into the table: the collision must stop the player
	player.place(Vector3(0.0, 0.0, 2.4), 0.0, deg_to_rad(-25.0))
	player.scripted_input = Vector2(0.0, 1.0)
	var t0 := player.global_position
	await _wait(0.5)
	print("CABIN walking speed: %.2f m/s (expected %.1f)" % [Vector2(player.velocity.x, player.velocity.z).length(), player.walk_speed])
	await _wait(2.2)
	player.scripted_input = Vector2.ZERO
	await _wait(0.4)
	print("CABIN collision with the workbench: z = %.3f (table edge 0.375 + radius 0.28 = 0.655), covered %.2f m" % [
		player.global_position.z, t0.distance_to(player.global_position)])
	print("CABIN crosshair on the workbench: '%s'" % _target_prompt())
	await _shot("cabin_08_crosshair_workbench")
	# run
	player.place(Vector3(3.3, 0.0, 5.4), PI * 0.5)
	player.scripted_input = Vector2(0.0, 1.0)
	player.scripted_run = true
	await _wait(1.2)
	print("CABIN running speed: %.2f m/s (expected %.1f)" % [Vector2(player.velocity.x, player.velocity.z).length(), player.run_speed])
	player.scripted_input = Vector2.ZERO
	player.scripted_run = false
	await _wait(0.5)
	# workbench: enter, check that the workbench switches on only with keys released, leave
	player.place(Vector3(0.0, 0.0, 1.0), 0.0, deg_to_rad(-30.0))
	await _wait(0.3)
	_interact()
	await _until_mode(Mode.BENCH, 3.0)
	await _wait(0.4)
	print("CABIN workbench: mode=%s, workbench active=%s, tools active=%s, workbench HUD=%s, Sun=%s" % [
		MODE_NAMES[mode], wb.is_processing(), wb.get_node("Tools").is_processing(), (wb.get_node("HUD") as CanvasLayer).visible,
		_sun.visible if _sun != null else false])
	await _shot("cabin_09_workbench")
	_exit_bench()
	await _until_mode(Mode.WALK, 3.0)
	await _wait(0.3)
	print("CABIN leaving the workbench: mode=%s, workbench active=%s, Sun=%s, player z=%.2f" % [
		MODE_NAMES[mode], wb.is_processing(), _sun.visible if _sun != null else false, player.global_position.z])
	await _shot("cabin_10_after_workbench")
	if fireplace != null:
		player.place(Vector3(-2.2, 0.0, 3.0), 0.0)
		_place_facing(Vector3(-2.2, 0.0, 3.0), _fire_center(), -20.0)
		await _wait(0.6)
		print("CABIN crosshair on the fireplace: '%s'" % _target_prompt())
		await _shot("cabin_11_crosshair_fireplace")
		if _target != null and _target.is_in_group("interact_fireplace"):
			_interact()
			await _until_mode(Mode.FIRE, 3.0)
			await _wait(0.6)
			print("CABIN fireplace: mode=%s, mouse=%d" % [MODE_NAMES[mode], Input.mouse_mode])
			await _shot("cabin_12_fireplace")
			_exit_fire()
			await _until_mode(Mode.WALK, 3.0)
		var chairs := get_tree().get_nodes_in_group("interact_chair")
		if not chairs.is_empty():
			var c := (chairs[0] as Node3D).global_position
			var spot := Vector3(c.x + 1.1, 0.0, c.z + 0.4)
			_place_facing(spot, Vector3(c.x, 0.6, c.z), -25.0)
			await _wait(0.6)
			print("CABIN crosshair on the chair: '%s'" % _target_prompt())
			if _target != null and _target.is_in_group("interact_chair"):
				_interact()
				await _until_mode(Mode.SEATED, 3.0)
				await _wait(0.8)
				await _shot("cabin_13_seated")
				_stand_up()
				await _until_mode(Mode.WALK, 3.0)
				print("CABIN standing after the chair: (%.2f, %.2f)" % [player.global_position.x, player.global_position.z])
				await _wait(0.4)
				await _shot("cabin_14_standing")
	else:
		print("CABIN: no fireplace, skipping the fireplace and chair tests")
	# performance per quality, from the entrance pose (after the shaders compile)
	player.place(SPAWN, 0.0)
	player.look_toward(Vector3(-1.0, 1.1, 2.6))
	for i in 3:
		_cycle_quality()
		await _wait(2.5)
		var vp := get_viewport().get_viewport_rid()
		print("CABIN quality %s: FPS %d, GPU %.1f ms, CPU %.1f ms, draw calls %d" % [QUALITY_NAMES[quality],
			Engine.get_frames_per_second(), RenderingServer.viewport_get_measured_render_time_gpu(vp),
			RenderingServer.viewport_get_measured_render_time_cpu(vp), Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)])
		await _shot("cabin_15_quality_%s" % QUALITY_NAMES[quality])
	await _perf_breakdown()
	print("CABIN: end")
	get_tree().quit()


## How much each part of the scene costs on the video card (Medium quality).
func _perf_breakdown() -> void:
	quality = 0
	_cycle_quality() # -> Media
	var vp := get_viewport().get_viewport_rid()
	var measure := func(label: String) -> void:
		# the minimum over many frames: other programs may use the same video card
		await _wait(1.0)
		var best := INF
		var acc := 0.0
		for i in 40:
			await get_tree().process_frame
			var g := RenderingServer.viewport_get_measured_render_time_gpu(vp)
			best = minf(best, g)
			acc += g
		print("PERF %-28s GPU min %.1f ms, average %.1f ms" % [label, best, acc / 40.0])
	await measure.call("all (Medium)")
	_env_walk.ssao_enabled = false
	await measure.call("without SSAO")
	_env_walk.glow_enabled = false
	await measure.call("without SSAO and glow")
	var lan: Light3D = _shell.get("lantern")
	lan.shadow_enabled = false
	await measure.call("+ lantern without shadows")
	var plain := StandardMaterial3D.new()
	var saved := {}
	for n in (_shell["root"] as Node).find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		saved[mi] = mi.material_override
		mi.material_override = plain
	await measure.call("+ plain materials")
	for mi: MeshInstance3D in saved:
		mi.material_override = saved[mi]
	_env_walk.ssao_enabled = true
	_env_walk.glow_enabled = true
	lan.shadow_enabled = true


func _target_prompt() -> String:
	if _target == null:
		return "(nothing)"
	return str(_target.get_meta("prompt", "?"))


# --- Test: godot --path . res://scenes/cabin.tscn -- --fireplace --shots=<folder> [--time-scale=10]

func _fireplace_test() -> void:
	var time_scale := 10.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--time-scale="):
			time_scale = maxf(a.trim_prefix("--time-scale=").to_float(), 1.0)
	print("FIREPLACE: start, time x%.0f" % time_scale)
	player.mouse_sensitivity = 0.0 # the real mouse must not move the test poses
	await _wait(0.8)
	_place_facing(Vector3(-0.4, 0.0, 3.3), _fire_center(), -12.0)
	await _wait(0.6)
	await _shot("fireplace_00_room")
	if fireplace == null:
		print("FIREPLACE: scenes/fireplace.tscn does not exist yet: end")
		get_tree().quit()
		return
	_place_facing(Vector3(-2.3, 0.0, 3.0), _fire_center(), -20.0)
	_enter_fire()
	await _until_mode(Mode.FIRE, 3.0)
	await _wait(0.8)
	await _shot("fireplace_01_fireplace_view")
	await _stack_logs()
	await _wait(2.0)
	if fireplace.has_method("logs"):
		print("FIREPLACE: logs in the fireplace: %d" % (fireplace.call("logs") as Array).size())
	await _shot("fireplace_02_stack")
	_fire_report("before lighting", 0.0)
	_ignite()
	if fireplace.has_method("set_time_scale"):
		fireplace.call("set_time_scale", time_scale)
	var shots := {3: "fireplace_03_ignition", 8: "fireplace_04_flames", 12: "fireplace_05_lively"}
	for sec in range(1, 13):
		await _wait(1.0)
		if sec % 4 == 0:
			_fire_report("after %d s" % sec, sec * time_scale)
			_print_frame_cost("station")
		if shots.has(sec):
			await _shot(shots[sec])
	_enter_seated()
	await _until_mode(Mode.SEATED, 3.0)
	await _wait(1.0)
	_print_frame_cost("seated")
	await _shot("fireplace_06_seated")
	_seat_look = Vector2(deg_to_rad(28.0), deg_to_rad(10.0))
	await _wait(1.2)
	await _shot("fireplace_07_seated_look")
	_seat_look = Vector2.ZERO
	# High quality: volumetric fog lit by the fire
	var q0 := quality
	while quality != 2:
		_cycle_quality()
	await _wait(2.0)
	await _shot("fireplace_08_seated_high")
	while quality != q0:
		_cycle_quality()
	for sec in range(1, 21):
		await _wait(1.0)
		if sec % 5 == 0:
			_fire_report("seated, after %d s" % sec, (15 + sec) * time_scale)
	await _shot("fireplace_09_seated_after")
	_stand_up()
	await _until_mode(Mode.WALK, 3.0)
	await _wait(0.5)
	await _shot("fireplace_10_standing")
	print("FIREPLACE: end")
	get_tree().quit()


## Classic stack in the fireplace, always the same (--fireplace and --looks tests):
## two kindling sticks on the grate across the bars (parallel to the bars they would
## fall in between), two logs parallel ~3.5 cm from each other, a
## kindling stick in the gap, a quarter log across on top and a kindling stick beside it.
## Neighbouring logs heat each other and the flames below lick the one
## above: with wide gaps or all parallel the fire dies with the firelighter.
## Grate: plane 0.18 m, bars up to 0.255, z 0.10..0.47 (centre 0.30).
func _stack_logs() -> void:
	if not (fireplace.has_method("take_log_from_bag") and fireplace.has_method("place_log")):
		print("FIREPLACE: the fireplace does not have take_log_from_bag/place_log yet")
		return
	var zc := 0.30
	var put := func(kind: String, pos: Vector3, yaw: float) -> Node3D:
		var lg: Variant = fireplace.call("take_log_from_bag", kind)
		if not (lg is Node3D):
			print("FIREPLACE: the bag did not give a log (%s)" % kind)
			return null
		fireplace.call("place_log", lg, pos, yaw, 0.0)
		print("FIREPLACE: placed %s" % _log_desc(lg))
		return lg
	put.call("kindling", Vector3(0.0, 0.29, zc - 0.015), 0.0)
	await _wait(0.6)
	put.call("kindling", Vector3(0.0, 0.29, zc + 0.02), 0.0)
	await _wait(0.6)
	# the two base logs: distance from the real radii, ~3.5 cm of air between them
	var a: Variant = fireplace.call("take_log_from_bag", "half")
	var b: Variant = fireplace.call("take_log_from_bag", "round")
	var ra: float = a.call("radius_avg") if a is Object and a.has_method("radius_avg") else 0.05
	var rb: float = b.call("radius_avg") if b is Object and b.has_method("radius_avg") else 0.05
	var span := ra + rb + 0.035
	for pair: Array in [[a, zc - span * 0.5], [b, zc + span * 0.5]]:
		if pair[0] is Node3D:
			fireplace.call("place_log", pair[0], Vector3(0.0, 0.36, pair[1]), 0.0, 0.0)
			print("FIREPLACE: placed %s" % _log_desc(pair[0]))
			await _wait(0.8)
	put.call("kindling", Vector3(0.0, 0.42, zc), 0.0)
	await _wait(0.6)
	put.call("quarter", Vector3(0.0, 0.55, zc), 90.0)
	await _wait(0.8)
	put.call("kindling", Vector3(0.09, 0.6, zc), 90.0)
	await _wait(0.9)


## Frame cost with the fire lit (GPU and CPU, current quality).
func _print_frame_cost(where: String) -> void:
	var vp := get_viewport().get_viewport_rid()
	var comb: Node = fireplace.get_node_or_null("Combustion") if fireplace != null else null
	var tick: Variant = comb.get("avg_tick_ms") if comb != null else null
	print("FIREPLACE cost (%s, %s): FPS %d, GPU %.1f ms, CPU %.1f ms, combustion %.2f ms/tick" % [where,
			QUALITY_NAMES[quality], Engine.get_frames_per_second(), RenderingServer.viewport_get_measured_render_time_gpu(vp),
			RenderingServer.viewport_get_measured_render_time_cpu(vp), float(tick) if tick != null else -1.0])


func _fire_report(phase: String, game_s: float) -> void:
	var line := "FIREPLACE [%s, ~%.0f game s]" % [phase, game_s]
	if fireplace.has_method("status_text"):
		line += " status: " + str(fireplace.call("status_text"))
	print(line)
	var comb := fireplace.get_node_or_null("Combustion")
	if comb != null and comb.has_method("debug_text"):
		print(str(comb.call("debug_text")))


func _log_desc(lg: Variant) -> String:
	if lg is Object and (lg as Object).get("params") is Dictionary:
		var p: Dictionary = (lg as Object).get("params")
		return "%s %s" % [p.get("species", "?"), p.get("kind", "?")]
	return str(lg)


# --- Test: godot --path . res://scenes/cabin.tscn -- --looks --shots=<folder> -----
# Comparison of the graphics styles: the same photos with each style (0..3), one after
# the other for each framing, so fire and piece are the same in all:
# a) the room from the entrance towards workbench and fireplace, b) the fireplace (lit),
# c) the raw piece at the workbench (top face + bark), d) after a few passes.

# --- Test: godot --path . -- --forest --shots=<folder> [--time-of-day=N] [--look=N] ---------
## Tour of photos outside (and one from inside towards the open door), with the
## video card timings for each framing. The poses are free cameras (no physics).
func _forest_test() -> void:
	print("FOREST-TEST: start (forest: %s, time: %s, style: %s, quality: %s)" % [forest != null,
		outdoor.time_name() if outdoor != null else "-", looks.current_name(), QUALITY_NAMES[quality]])
	player.mouse_sensitivity = 0.0
	hud.set_fade(0.0)
	hud.visible = false
	_door_open = true
	await _forest_ready()
	var views := [
		["01_inside_toward_door", Vector3(1.2, 1.6, 2.4), Vector3(2.6, 1.2, 8.0)],
		["02_threshold_toward_south", Vector3(2.5, 1.45, 7.4), Vector3(8.0, 0.6, 24.0)],
		["03_cabin_from_southeast", Vector3(13.0, 1.7, 15.0), Vector3(0.5, 1.8, 2.5)],
		["04_cabin_from_west", Vector3(-14.0, 2.2, 8.0), Vector3(-3.0, 2.2, 2.8)],
		["05_clearing_from_north", Vector3(-2.0, 2.0, -12.0), Vector3(1.0, 1.0, 8.0)],
		["06_path_in_the_forest", Vector3(8.5, 1.7, 21.5), Vector3(13.0, 0.5, 33.0)],
		["07_ford", Vector3(11.0, 1.5, 30.5), Vector3(14.0, -0.5, 35.0)],
		["08_stream_upstream", Vector3(-14.0, 1.6, 24.0), Vector3(-36.0, 0.5, 14.0)],
		["09_beech_wood", Vector3(-35.0, 1.7, 40.0), Vector3(-60.0, 3.0, 55.0)],
		["10_spruces", Vector3(-30.0, 1.7, -40.0), Vector3(-50.0, 5.0, -60.0)],
		["11_from_above", Vector3(30.0, 28.0, 45.0), Vector3(0.0, 0.0, 5.0)],
		["12_water_close_up", Vector3(17.5, 1.3, 35.0), Vector3(20.0, -0.6, 37.8)],
		["13_stream_downstream", Vector3(26.0, 1.6, 38.5), Vector3(40.0, -0.3, 53.0)],
		["14_path_at_the_edge", Vector3(37.0, 1.7, 104.0), Vector3(43.0, 0.8, 125.0)],
		["15_edge_toward_outside", Vector3(-20.0, 1.7, -104.0), Vector3(-24.0, 3.0, -160.0)],
		["16_edge_from_above", Vector3(60.0, 30.0, 70.0), Vector3(128.0, 0.0, 128.0)],
		["17_beyond_the_border", Vector3(100.0, 45.0, 40.0), Vector3(175.0, 0.0, 40.0)],
	]
	# --only-views=07,12: only the framings that start like this
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only-views="):
			var keep := a.trim_prefix("--only-views=").split(",")
			views = views.filter(func(v: Array) -> bool:
				for k in keep:
					if str(v[0]).begins_with(k):
						return true
				return false)
	view_cam.make_current()
	view_cam.fov = WALK_FOV
	view_cam.environment = _env_walk
	for v: Array in views:
		var pos: Vector3 = v[1]
		var target: Vector3 = v[2]
		pos.y += _ground_y(pos.x, pos.z)
		target.y += _ground_y(target.x, target.z)
		view_cam.global_position = pos
		view_cam.look_at(target, Vector3.UP)
		await _wait(1.2)
		await _shot("forest_" + v[0])
		var vp := get_viewport().get_viewport_rid()
		print("FOREST-TEST %s: GPU %.1f ms, CPU %.1f ms, draw calls %d, objects %d, triangles %dk" % [v[0],
			RenderingServer.viewport_get_measured_render_time_gpu(vp), RenderingServer.viewport_get_measured_render_time_cpu(vp),
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
			int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000.0)])
	print("FOREST-TEST: end")
	get_tree().quit()


## Terrain height (0 if there is no forest; inside the cabin the floor).
func _ground_y(x: float, z: float) -> float:
	if x > CabinBuilder.X0 and x < CabinBuilder.X1 and z > CabinBuilder.Z0 and z < CabinBuilder.Z1:
		return 0.0
	if forest == null or not ("terrain" in forest) or forest.get("terrain") == null:
		return 0.0
	var h: float = (forest.get("terrain") as Node).get("data").call("get_height", Vector3(x, 0.0, z))
	return 0.0 if is_nan(h) else h


# --- Test: godot --path . -- --fell --shots=<folder> [--species=beech] ------------
## Fells a tree near the cabin by itself: notch on the player's side
## (straight and tilted hits alternating), then the felling cut from the other
## side until it falls. Photos and timings of the thread work.
func _fell_test() -> void:
	var want := "beech"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--species="):
			want = a.trim_prefix("--species=")
	print("FELL: start (species wanted: %s)" % want)
	hud.set_fade(0.0)
	player.mouse_sensitivity = 0.0
	await _forest_ready()
	var sc: Variant = forest.get("scatter")
	if sc == null:
		print("FELL: no forest")
		get_tree().quit()
		return
	var trees: Array = sc.get("trees")
	var best := -1
	var bd := 1e9
	for i in trees.size():
		var t: Dictionary = trees[i]
		if t.get("young", false) or str(t["species"]) != want or not t.has("xf"):
			continue
		var p: Vector2 = t["pos"]
		var d := p.distance_to(Vector2(0.0, 3.0))
		if d > 12.0 and d < bd:
			bd = d
			best = i
	if best < 0:
		print("FELL: no suitable tree")
		get_tree().quit()
		return
	# photo of the tree still "from the forest", then the same one after the swap
	var t_pre: Dictionary = trees[best]
	var b_pre: Vector3 = (t_pre["xf"] as Transform3D).origin
	var tw := Vector3(-b_pre.x, 0.0, 3.0 - b_pre.z).normalized()
	var st_pre := b_pre + tw * 1.25
	st_pre.y = _ground_y(st_pre.x, st_pre.z)
	player.place(st_pre, 0.0)
	player.look_toward(b_pre + Vector3.UP * 1.3)
	await _wait(1.0)
	await _shot("fell_00_forest")
	var ft: Node3D = forest.call("activate_tree", best)
	var t0 := Time.get_ticks_msec()
	while not ft.call("is_ready") or not ft.visible:
		await get_tree().process_frame
	var ready_ms := Time.get_ticks_msec() - t0
	await _wait(0.3)
	await _shot("fell_00_swapped")
	print("FELL: tree %d (%s) at %.1f m, grid ready in %d ms, radius %.2f-%.2f m, lean %s" % [best,
		ft.get("species"), bd, ready_ms, ft.get("radius_base"), ft.get("radius_top"), ft.get("lean")])
	holding_axe = true
	if axe != null:
		axe.hook_tree(ft as FellingTreeScript) # the sounds of the fall, as with real strokes
	# timing of the fall and the branches it breaks (the sound of the fall lines up with these)
	var fall_t := [0.0, 0.0]
	ft.connect("fall_started", func(t_land: float) -> void:
		fall_t[0] = Time.get_ticks_msec() / 1000.0
		fall_t[1] = t_land
		print("FELL: the trunk moves, impact expected in %.2f s, mass %.0f kg" % [t_land, ft.get("mass_kg")]))
	ft.connect("branch_broke", func(pt: Vector3, r: float) -> void:
		print("FELL: branch broke, radius %.1f cm, at %.1f s" % [r * 100.0, Time.get_ticks_msec() / 1000.0 - fall_t[0]]))
	ft.connect("landed", func(_st: float) -> void:
		print("FELL: impact after %.2f s (expected %.2f)" % [Time.get_ticks_msec() / 1000.0 - fall_t[0], fall_t[1]]))
	var base: Vector3 = ft.global_position
	var toward := Vector3(-base.x, 0.0, 3.0 - base.z).normalized() # from the trunk towards the cabin
	var side := toward.cross(Vector3.UP).normalized()
	var r: float = ft.get("radius_top")
	var stand := base + toward * (r + 0.85)
	stand.y = _ground_y(stand.x, stand.z)
	player.place(stand, 0.0)
	player.look_toward(base + Vector3.UP * 0.9)
	await _wait(0.6)
	await _shot("fell_01_before")
	# notch: towards the player, ~1/3 of the diameter
	var eye := stand + Vector3.UP * 1.62
	var n_hits := 0
	for round_i in 9:
		for lat: float in [-0.55, -0.2, 0.2, 0.55]:
			var level := round_i % 2 == 0
			var h := 0.72 if level else 0.8 + 0.05 * (round_i / 2)
			TEST_TILT = 0.0 if level else 45.0
			var aim := base + Vector3.UP * h + side * lat * r
			var p: Variant = ft.call("raycast", eye, (aim - eye).normalized(), 3.0)
			if p == null:
				continue
			var sw := (aim - eye)
			sw.y = 0.0
			var tilt_now := TEST_TILT
			var e2: Variant = ft.call("blade_entry", p, sw.normalized(), tilt_now)
			if e2 != null:
				p = e2
			ft.call("chop", p, sw.normalized(), tilt_now, 0.85)
			ft.call("add_litter", p, sw.normalized(), 0.85)
			n_hits += 1
			await _wait(0.12)
	await _until_idle(ft)
	print("FELL: notch done, %d hits, whole fibres %.0f%%" % [n_hits, float(ft.get("held_frac")) * 100.0])
	player.look_toward(base + Vector3.UP * 0.6)
	await _wait(0.4)
	await _shot("fell_02_notch")
	# felling cut from the other side, slightly higher than the base of the notch
	var stand2 := base - toward * (r + 0.85)
	stand2.y = _ground_y(stand2.x, stand2.z)
	player.place(stand2, 0.0)
	player.look_toward(base + Vector3.UP * 0.9)
	var eye2 := stand2 + Vector3.UP * 1.62
	TEST_TILT = 0.0
	var guard := 0
	while ft.get("state") != "falling" and ft.get("state") != "fallen" and guard < 90:
		for lat: float in [-0.6, -0.3, 0.0, 0.3, 0.6]:
			var aim := base + Vector3.UP * 0.78 + side * lat * r
			var p: Variant = ft.call("raycast", eye2, (aim - eye2).normalized(), 3.0)
			if p == null:
				continue
			var sw := (aim - eye2)
			sw.y = 0.0
			var tilt_now := TEST_TILT
			var e2: Variant = ft.call("blade_entry", p, sw.normalized(), tilt_now)
			if e2 != null:
				p = e2
			ft.call("chop", p, sw.normalized(), tilt_now, 0.9)
			ft.call("add_litter", p, sw.normalized(), 0.9)
			guard += 1
			n_hits += 1
			await _wait(0.12)
			if ft.get("state") == "creaking" and guard % 5 == 0:
				print("FELL: creaking, whole fibres %.0f%%" % (float(ft.get("held_frac")) * 100.0))
		await _until_idle(ft)
		if guard == 25:
			await _shot("fell_03_hinge")
	print("FELL: state %s after %d hits" % [ft.get("state"), n_hits])
	print("FELL: report %s" % [ft.get("report")])
	# the fall, seen from far away from the side
	var far := base + side * 9.0 + toward * 4.0
	far.y = _ground_y(far.x, far.z)
	player.place(far, 0.0)
	player.look_toward(base + Vector3.UP * 5.0)
	await _wait(1.0)
	await _shot("fell_04_falls")
	var w := 0.0
	while ft.get("state") != "fallen" and w < 15.0:
		await _wait(0.25)
		w += 0.25
	print("FELL: on the ground after %.1f s" % w)
	await _wait(1.0)
	await _shot("fell_05_on_ground")
	# the same view a moment later: the trunk on the ground must not move (no wind)
	await _wait(0.9)
	await _shot("fell_05b_on_ground_later")
	# close-up of the fallen trunk where the SDF band meets the model (Y1)
	var stem: Node3D = ft.get_node_or_null("Trunk")
	if stem != null:
		var y1: float = (ft.get_script() as Script).get_script_constant_map()["Y1"]
		var joint := stem.global_transform * (Vector3(0.0, y1, 0.0) - stem.position)
		var look_from := joint + side * 1.6 + Vector3.UP * 0.2
		look_from.y = _ground_y(look_from.x, look_from.z)
		player.place(look_from, 0.0)
		player.look_toward(joint)
		await _wait(0.6)
		await _shot("fell_05c_joint")
		await _wait(0.9)
		await _shot("fell_05d_joint_later")
	var near := base + toward * 1.3 + side * 0.4
	near.y = _ground_y(near.x, near.z)
	player.place(near, 0.0)
	player.look_toward(base + Vector3.UP * 0.4)
	await _wait(0.6)
	await _shot("fell_06_stump")
	# the lying trunk as a target: physics ray vs the skeleton surface, 2-6 m from the butt
	await _wait(1.0)
	var lstem: Node3D = ft.get_node_or_null("Trunk")
	if lstem != null:
		var hinge3: Vector3 = ft.get("_hinge3")
		var worst := 0.0
		var hits_ok := 0
		for along: float in [2.0, 3.0, 4.0, 5.0, 6.0]:
			var on_axis := lstem.global_transform * (Vector3(0.0, along, 0.0))
			var from := on_axis + side * 1.5 + Vector3.UP * 0.6
			var dir := (on_axis - from).normalized()
			var q := PhysicsRayQueryParameters3D.create(from, from + dir * 3.0, 64)
			var hit := get_world_3d().direct_space_state.intersect_ray(q)
			var p2: Variant = ft.call("lying_raycast", from, dir, 3.0)
			if not hit.is_empty() and p2 != null:
				hits_ok += 1
				worst = maxf(worst, (hit["position"] as Vector3).distance_to(p2))
		print("FELL: lying trunk aimed %d/5, physics vs surface at most %.1f cm (hinge %s)" % [hits_ok, worst * 100.0, hinge3])
	# the torn wood, close: the stump top from above and the butt end of the fallen trunk
	# from the side opposite the fall (the fallen trunk often lies across the stump)
	var fdir: Vector3 = ft.get("_fall_dir")
	fdir.y = 0.0
	fdir = fdir.normalized() if fdir.length() > 0.01 else toward
	var top_from := base - fdir * 0.6
	top_from.y = _ground_y(top_from.x, top_from.z)
	player.place(top_from, 0.0)
	player.look_toward(base + Vector3.UP * 0.7)
	await _wait(0.6)
	await _shot("fell_07_stump_top")
	var stem2: Node3D = ft.get_node_or_null("Trunk")
	if stem2 != null:
		var butt := stem2.global_transform * Vector3(0.0, 0.05, 0.0)
		var bfrom := butt - (stem2.global_transform.basis.y).normalized() * 1.1 + side * 0.3
		bfrom.y = _ground_y(bfrom.x, bfrom.z)
		player.place(bfrom, 0.0)
		player.look_toward(butt)
		await _wait(0.6)
		await _shot("fell_08_butt_end")
	print("FELL: end")
	get_tree().quit()


var TEST_TILT := 0.0


# --- Test: godot --path . -- --buck --shots=<folder> [--species=beech] ---------------------------
## Fells a tree near the cabin, then cuts the lying trunk across (bucking) at 2, 3 and 4 m from the
## butt as a player would: standing beside the cut, strokes alternating on the two faces of a V
## (blade leaning 35° towards the middle), moving across the log's width (tree_piece.gd buck_aim +
## chop). Prints hits per cut, timings, the pieces (size, mass, what they are good for) and how
## they rest on the ground.
func _buck_test() -> void:
	var want := "beech"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--species="):
			want = a.trim_prefix("--species=")
	print("BUCK: start (species wanted: %s)" % want)
	hud.set_fade(0.0)
	player.mouse_sensitivity = 0.0
	await _forest_ready()
	var ft: Node3D = await _fell_quick(want)
	if ft == null:
		get_tree().quit()
		return
	var t_wait := 0.0
	while ft.call("pieces").is_empty() and t_wait < 10.0:
		await _wait(0.25)
		t_wait += 0.25
	var pieces: Array = ft.call("pieces")
	if pieces.is_empty():
		print("BUCK: no piece after the fall")
		get_tree().quit()
		return
	var p0: Node3D = pieces[0]
	var sk: RefCounted = ft.get("_skel")
	var sc: float = ft.get("_scale")
	var s_butt: float = p0.get("s_lo")
	print("BUCK: tree %s, first piece %s" % [ft.get("species"), p0.call("info")])
	await _buck_overview(ft, p0, "buck_00_lying")
	var TreePieceS: GDScript = load("res://scripts/felling/tree_piece.gd")
	var cut_no := 0
	for along: float in [2.0, 3.0, 4.0]:
		cut_no += 1
		var s_cut := s_butt + along / sc
		var piece: Node3D = null
		for pc: Node3D in ft.call("pieces"):
			var lo: float = -1e9 if pc.get("open_lo") else float(pc.get("s_lo"))
			var hi: float = 1e9 if pc.get("open_hi") else float(pc.get("s_hi"))
			if s_cut > lo and s_cut < hi:
				piece = pc
		if piece == null:
			print("BUCK: cut %d at %.1f m: no piece there" % [cut_no, along])
			continue
		var space: Node3D = piece.get("space")
		var fr: Array = sk.call("frame", s_cut)
		var axis_w: Vector3 = space.global_transform * ((fr[0] as Vector3) * sc)
		var tan_w: Vector3 = (space.global_transform.basis * (fr[1] as Vector3)).normalized()
		var r: float = float(fr[4]) * sc
		var side := tan_w.cross(Vector3.UP)
		side.y = 0.0
		side = side.normalized()
		var stand := axis_w + side * (r + 0.75)
		stand.y = _ground_y(stand.x, stand.z)
		player.place(stand, 0.0)
		player.look_toward(axis_w + Vector3.UP * r)
		var eye := stand + Vector3.UP * 1.62
		await _wait(0.5)
		var top := axis_w + Vector3.UP * r * 0.95
		var n_before: int = ft.call("pieces").size()
		var hits := 0
		var t0 := Time.get_ticks_msec()
		var msg := ""
		var misses := 0
		const LAT: Array[float] = [0.0, -0.6, 0.6]
		var k35 := deg_to_rad(35.0)
		while hits < 90 and misses < 6 and ft.call("pieces").size() == n_before:
			# the two faces of the V: their edges 1.3 radii either side of the cut, leaning 35° to the
			# middle; aimed at the face, half a radius down (into an open cut the blade finds the bottom)
			var face := -1.0 if (hits + misses) % 2 == 0 else 1.0
			var lat: float = LAT[((hits + misses) / 2) % 3]
			var edge := top + tan_w * face * r * 1.3 + side * lat * r
			var aim := edge + (Vector3.DOWN * cos(k35) - tan_w * face * sin(k35)) * r * 0.5 / cos(k35)
			var hp: Variant = piece.call("raycast", eye, (aim - eye).normalized(), 3.5)
			if hp == null:
				misses += 1
				msg = "ray missed"
				continue
			var info: Dictionary = piece.call("buck_aim", hp, eye, 35.0)
			if not info.get("ok", false):
				msg = str(info.get("msg", "?"))
				if info.has("off"):
					var sp: Vector3 = space.global_transform.affine_inverse() * (hp as Vector3)
					msg += " (%.2f m from the cut; aimed %.2f m from the planned cut)" % [float(info["off"]), (sk.call("project", sp / sc, sp.y / sc).x - s_cut) * sc]
				misses += 1
				await _until_idle(piece)
				continue
			piece.call("chop", info, 0.85)
			ft.call("add_litter", info["point"], -side, 0.85)
			hits += 1
			await _wait(0.12)
			await _until_idle(piece)
			if hits % 6 == 0:
				var hw := 1.0
				for w2: RefCounted in piece.get("windows"):
					if not w2.band and not w2.sealed:
						hw = w2.held_frac
				print("BUCK:   %d hits, fibres holding %.0f%%" % [hits, hw * 100.0])
			if hits == 10:
				player.look_toward(top)
				await _wait(0.2)
				await _shot("buck_%02d_cut_%d_notch" % [cut_no * 10, cut_no])
		await _until_idle(piece)
		var parted: bool = ft.call("pieces").size() > n_before
		var held := -1.0
		for w: RefCounted in piece.get("windows"):
			if not w.band:
				held = w.held_frac
		print("BUCK: cut %d at %.1f m (diameter %.0f cm): %s after %d hits, %.1f s, %s" % [cut_no, along, r * 200.0,
			"parted" if parted else "NOT parted (held %.0f%%)" % (held * 100.0), hits, (Time.get_ticks_msec() - t0) / 1000.0, msg])
		await _wait(0.6)
		player.look_toward(axis_w)
		await _wait(0.2)
		await _shot("buck_%02d_cut_%d_parted" % [cut_no * 10 + 1, cut_no])
	await _wait(1.0)
	print("BUCK: worker job max %.0f ms, split max %.0f ms, main thread max %.2f ms %s (us)" % [TreePieceS.get("job_ms_max"),
		TreePieceS.get("split_ms_max"), float(TreePieceS.get("main_us_max")) / 1000.0, TreePieceS.get("main_us")])
	var total_bytes := 0
	for pc: Node3D in ft.call("pieces"):
		var inf: Dictionary = pc.call("info")
		total_bytes += int(pc.call("window_bytes"))
		# how it rests: the trunk axis at its ends against the ground
		var space: Node3D = pc.get("space")
		var gaps: Array[String] = []
		for sv: float in [float(inf["s_lo"]) if not pc.get("open_lo") else s_butt + 0.3 / sc, float(inf["s_hi"]) if not pc.get("open_hi") else s_butt + 6.0 / sc]:
			var f2: Array = sk.call("frame", sv)
			var wp: Vector3 = space.global_transform * ((f2[0] as Vector3) * sc)
			gaps.append("%.0f" % ((wp.y - float(f2[4]) * sc - _ground_y(wp.x, wp.z)) * 100.0))
		print("BUCK: %s  %.2f-%.2f m from the butt  length %.2f m  d %.0f-%.0f cm  %.0f kg  %s  carry %s  fire %s  limbs %s twigs %d  windows %d  under it %s cm" % [pc.name,
			(float(inf["s_lo"]) - s_butt) * sc, (float(inf["s_hi"]) - s_butt) * sc, inf["length"], float(inf["d_min"]) * 100.0, float(inf["d_max"]) * 100.0,
			inf["mass"], inf["label"], inf["carry"], inf["fire_ok"], inf["branches"], inf["twigs"], inf["windows"], ", ".join(gaps)])
	print("BUCK: pieces %d, window grids %.2f MB" % [ft.call("pieces").size(), total_bytes / 1048576.0])
	await _buck_overview(ft, p0, "buck_90_pieces")
	# the cut ends, close
	var k := 0
	for pc: Node3D in ft.call("pieces"):
		for w: RefCounted in pc.get("windows"):
			if w.band or k >= 3:
				continue
			var space: Node3D = pc.get("space")
			var c: Vector3 = space.global_transform * (w.xf as Transform3D).origin
			var ax: Vector3 = (space.global_transform.basis * (w.xf as Transform3D).basis.y).normalized()
			var side2 := ax.cross(Vector3.UP).normalized()
			# from beyond the cut end (the side of the piece that is not there), a little aside
			var from := c + ax * (0.75 if float(w.s_k) >= float(pc.get("s_hi")) - 0.01 else -0.75) + side2 * 0.35
			from.y = _ground_y(from.x, from.z)
			player.place(from, 0.0)
			player.look_toward(c)
			await _wait(0.4)
			await _shot("buck_%02d_end_%d" % [91 + k, k])
			k += 1
	# the chopping block by the door: its top is end grain in the same wood shader
	var blk := Vector3(AXE_BLOCK_POS.x, _ground_y(AXE_BLOCK_POS.x, AXE_BLOCK_POS.y), AXE_BLOCK_POS.y)
	var bfrom := blk + Vector3(0.55, 0.0, 0.3)
	bfrom.y = _ground_y(bfrom.x, bfrom.z)
	player.place(bfrom, 0.0)
	player.look_toward(blk + Vector3.UP * 0.5)
	await _wait(0.6)
	await _shot("buck_99_axe_block")
	print("BUCK: end")
	get_tree().quit()


## --limb [--species=X]: fells a tree, then cuts every thick limb off the trunk with scripted strokes
## (standing where its base can be reached), strikes the twigs off the trunk, works one branch that
## came off (twigs off, one cut across), picks up twigs until a bundle is made. Prints per limb:
## diameter, strokes, how it rests; then pieces, twigs, timings. Photos in --shots.
func _limb_test() -> void:
	var want := "beech"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--species="):
			want = a.trim_prefix("--species=")
	print("LIMB: start (species wanted: %s)" % want)
	hud.set_fade(0.0)
	player.mouse_sensitivity = 0.0
	await _forest_ready()
	var ft: Node3D = await _fell_quick(want)
	if ft == null:
		get_tree().quit()
		return
	var t_wait := 0.0
	while ft.call("pieces").is_empty() and t_wait < 10.0:
		await _wait(0.25)
		t_wait += 0.25
	if ft.call("pieces").is_empty():
		print("LIMB: no piece after the fall")
		get_tree().quit()
		return
	await _wait(1.0)
	var p0: Node3D = ft.call("pieces")[0]
	var sk: RefCounted = ft.get("_skel")
	var sc: float = ft.get("_scale")
	var all_ch: Array = sk.header["chains"]
	var TreePartsS: GDScript = load("res://scripts/felling/tree_parts.gd")
	var LimbPieceS: GDScript = load("res://scripts/felling/limb_piece.gd")
	var TreePieceS: GDScript = load("res://scripts/felling/tree_piece.gd")
	print("LIMB: tree %s, first piece %s, limbs on the trunk %d" % [ft.get("species"), p0.call("info"), (p0.call("_live_limbs") as PackedInt32Array).size()])
	await _buck_overview(ft, p0, "limb_00_lying")
	# --- limbs off the trunk
	var done := 0
	var unreachable := 0
	var shot_notch := false
	var limbs: PackedInt32Array = p0.call("_live_limbs")
	for ci in limbs:
		var ch: Dictionary = all_ch[ci]
		var lid := int(ch["limb"])
		if bool(ft.call("limb_gone", lid)):
			continue
		var piece: Node3D = null
		for pc: Node3D in ft.call("pieces"):
			if (pc.call("_live_limbs") as PackedInt32Array).has(ci):
				piece = pc
		if piece == null:
			continue
		# the trunk may still be settling after the last limb came off
		await _wait(0.2)
		var sw := 0.0
		while not bool(piece.get("settled")) and sw < 3.0:
			await get_tree().process_frame
			sw += get_process_delta_time()
		var space: Node3D = piece.get("space")
		var s_aim := float(ch["s_emerge"]) + 0.12 / sc
		var sec: Array = TreePartsS.section_at(sk, ch, s_aim)
		var base_w: Vector3 = space.global_transform * ((sec[0] as Vector3) * sc)
		var r := float(sec[2]) * sc
		var tan_w: Vector3 = (space.global_transform.basis * ((sec[1] as Quaternion) * Vector3.UP)).normalized()
		var ok := false
		var strokes := 0
		var why := ""
		var t0 := Time.get_ticks_msec()
		# try standing on four sides of the limb's base
		for k in 4:
			if bool(ft.call("limb_gone", lid)):
				break
			var side := tan_w.cross(Vector3.UP).normalized() if absf(tan_w.y) < 0.95 else Vector3.RIGHT
			side = side.rotated(Vector3.UP, k * PI * 0.5)
			side.y = 0.0
			side = side.normalized()
			var stand := base_w + side * (r + 0.85)
			stand.y = _ground_y(stand.x, stand.z)
			if base_w.y - stand.y > 2.3 or base_w.y < stand.y - 0.2:
				why = "out of reach (%.1f m up)" % (base_w.y - stand.y)
				continue
			player.place(stand, 0.0)
			player.look_toward(base_w)
			await _wait(0.25)
			var eye := stand + Vector3.UP * 1.62
			var misses := 0
			while strokes < 20 and misses < 3 and not bool(ft.call("limb_gone", lid)):
				var target := base_w + Vector3.UP * r * 0.5
				var hp: Variant = piece.call("raycast", eye, (target - eye).normalized(), 3.5)
				if hp == null:
					misses += 1
					why = "ray missed"
					continue
				var info: Dictionary = piece.call("buck_aim", hp, eye, 0.0)
				var mode := str((info.get("tree", {}) as Dictionary).get("mode", ""))
				if not info.get("ok", false) or mode != "limb" or int(info["tree"]["lid"]) != lid:
					misses += 1
					why = "%s (%s)" % [str(info.get("msg", "?")), mode]
					continue
				piece.call("chop", info, 0.85)
				strokes += 1
				await _wait(0.1)
				if strokes == 2 and not shot_notch:
					shot_notch = true
					await _shot("limb_10_notch")
		ok = bool(ft.call("limb_gone", lid))
		if ok:
			done += 1
		else:
			unreachable += 1
		print("LIMB: limb %d (chain %d) Ø %.0f cm at %.1f m: %s, %d strokes, %.1f s%s" % [lid, ci, r * 200.0,
			(float(ch["parent_s"]) - float(p0.get("s_lo"))) * sc, "OFF" if ok else "still on", strokes,
			(Time.get_ticks_msec() - t0) / 1000.0, "" if ok else " (" + why + ")"])
		if ok and done == 1:
			await _wait(0.7)
			await _shot("limb_11_first_off")
	await _wait(0.8)
	var lps: Array = ft.call("limb_pieces")
	print("LIMB: limbs off %d, not reached %d; limb pieces %d; twig items %d" % [done, unreachable, lps.size(), (ft.call("twig_items") as Array).size()])
	await _buck_overview(ft, p0, "limb_20_limbed")
	# --- twigs on the trunk (spruce: all of its branches)
	var swept := 0
	for cl: Dictionary in sk.header.get("clusters", []):
		if int(cl["on_chain"]) != 0 or (ft.get("swept_twigs") as Dictionary).has(int(cl["id"])):
			continue
		var s_cl := float(cl["attach_s"])
		var piece: Node3D = null
		for pc: Node3D in ft.call("pieces"):
			var lo: float = -1e9 if pc.get("open_lo") else float(pc.get("s_lo"))
			var hi: float = 1e9 if pc.get("open_hi") else float(pc.get("s_hi"))
			if s_cl > lo and s_cl < hi:
				piece = pc
		if piece == null:
			continue
		var tw_wait := 0.0
		while not bool(piece.get("settled")) and tw_wait < 3.0:
			await get_tree().process_frame
			tw_wait += get_process_delta_time()
		var space: Node3D = piece.get("space")
		var fr: Array = sk.call("frame", s_cl)
		var axis_w: Vector3 = space.global_transform * ((fr[0] as Vector3) * sc)
		var rr: float = float(fr[4]) * sc
		var tan2: Vector3 = (space.global_transform.basis * (fr[1] as Vector3)).normalized()
		var side2 := tan2.cross(Vector3.UP).normalized()
		var stand2 := axis_w + side2 * (rr + 0.8)
		stand2.y = _ground_y(stand2.x, stand2.z)
		player.place(stand2, 0.0)
		player.look_toward(axis_w)
		await get_tree().physics_frame
		var eye2 := stand2 + Vector3.UP * 1.62
		var hp2: Variant = piece.call("raycast", eye2, (axis_w + Vector3.UP * rr - eye2).normalized(), 3.5)
		if hp2 == null:
			continue
		var info2: Dictionary = piece.call("buck_aim", hp2, eye2, 0.0)
		if info2.get("ok", false) and str(info2["tree"].get("mode", "")) == "sweep":
			piece.call("chop", info2, 0.85)
			swept += 1
			await _wait(0.05)
	print("LIMB: sweeps on the trunk %d, twigs struck off it %d of %d" % [swept, (ft.get("swept_twigs") as Dictionary).size(),
		(sk.header.get("clusters", []) as Array).filter(func(c: Dictionary) -> bool: return int(c["on_chain"]) == 0).size()])
	# --- one branch: twigs off, then a cut across
	lps = ft.call("limb_pieces")
	if not lps.is_empty():
		var lp: Node3D = lps[0]
		for cand: Node3D in lps:
			if float(cand.get("d_max")) > float(lp.get("d_max")):
				lp = cand
		print("LIMB: the biggest branch: %s" % lp.call("info"))
		var lspace: Node3D = lp.get("space")
		var hits_sw := 0
		var guard := 0
		while (lp.get("clusters") as PackedInt32Array).size() > 0 and guard < 60:
			guard += 1
			var cid: int = (lp.get("clusters") as PackedInt32Array)[0]
			var cl2: Dictionary = {}
			for c2: Dictionary in sk.header.get("clusters", []):
				if int(c2["id"]) == cid:
					cl2 = c2
			var och: Dictionary = all_ch[int(cl2["on_chain"])]
			var at_sec: Array = TreePartsS.section_at(sk, och, float(cl2["attach_s"]))
			var at_w: Vector3 = lspace.global_transform * ((at_sec[0] as Vector3) * sc)
			var eye3 := at_w + Vector3(0.6, 1.0, 0.4)
			var hp3: Variant = lp.call("raycast", eye3, (at_w - eye3).normalized(), 3.0)
			if hp3 == null:
				# not reachable this way: it falls off with the next cut
				var cl_arr: PackedInt32Array = lp.get("clusters")
				cl_arr.remove_at(0)
				lp.set("clusters", cl_arr)
				continue
			var info3: Dictionary = lp.call("buck_aim", hp3, eye3, 0.0)
			if info3.get("ok", false) and str(info3["tree"].get("mode", "")) == "sweep":
				lp.call("chop", info3, 0.85)
				hits_sw += 1
			else:
				var cl_arr2: PackedInt32Array = lp.get("clusters")
				cl_arr2.remove_at(0)
				lp.set("clusters", cl_arr2)
			await get_tree().process_frame
		lp.call("rebuild_visual")
		print("LIMB: branch twigs struck off with %d strokes; twig items %d" % [hits_sw, (ft.call("twig_items") as Array).size()])
		# a cut across its own chain, in the middle of its stretch
		var root_ci := -1
		for c3: int in (lp.get("chains") as Dictionary):
			if not (lp.get("chains") as Dictionary).has(int((all_ch[c3] as Dictionary)["parent"])):
				root_ci = c3
		if root_ci >= 0:
			var rg: Vector2 = (lp.get("chains") as Dictionary)[root_ci]
			var s_mid := lerpf(rg.x, rg.y, 0.35)
			var msec: Array = TreePartsS.section_at(sk, all_ch[root_ci], s_mid)
			var m_w: Vector3 = lspace.global_transform * ((msec[0] as Vector3) * sc)
			var eye4 := m_w + Vector3(0.5, 1.2, 0.3)
			player.place(Vector3(m_w.x + 0.5, _ground_y(m_w.x + 0.5, m_w.z + 0.3), m_w.z + 0.3), 0.0)
			player.look_toward(m_w)
			var n_before: int = (ft.call("limb_pieces") as Array).size()
			var st := 0
			var msg4 := ""
			while st < 15 and (ft.call("limb_pieces") as Array).size() == n_before:
				var hp4: Variant = lp.call("raycast", eye4, (m_w - eye4).normalized(), 3.0)
				if hp4 == null:
					msg4 = "ray missed"
					break
				var info4: Dictionary = lp.call("buck_aim", hp4, eye4, 0.0)
				if not info4.get("ok", false):
					msg4 = str(info4.get("msg", "?"))
					break
				lp.call("chop", info4, 0.85)
				st += 1
				if st == 2:
					await _wait(0.1)
					await _shot("limb_30_branch_notch")
				await _wait(0.08)
			print("LIMB: cut across the branch (Ø %.0f cm): %s after %d strokes %s" % [float(msec[2]) * sc * 200.0,
				"parted" if (ft.call("limb_pieces") as Array).size() > n_before else "NOT parted", st, msg4])
			await _wait(0.7)
			await _shot("limb_31_branch_parted")
	# --- twigs picked up: a bundle
	var twig_list: Array = ft.call("twig_items")
	var picked := 0
	for tw: Node3D in twig_list:
		if picked >= WoodRulesS.BUNDLE_N:
			break
		var area: Area3D = null
		for c4 in tw.get_children():
			if c4 is Area3D:
				area = c4
		if area != null:
			_pick_up_twigs(area)
			picked += 1
	await _wait(0.3)
	var bundles := get_tree().get_nodes_in_group("brush_bundle")
	print("LIMB: twigs picked up %d, held %d, bundles %d %s" % [picked, twigs_held, bundles.size(),
		"OK" if picked < WoodRulesS.BUNDLE_N or bundles.size() >= 1 else "FAIL"])
	if not bundles.is_empty():
		var bn: Node3D = bundles[0]
		var away := (bn.global_position - p0.global_position)
		away.y = 0.0
		away = away.normalized() if away.length() > 0.1 else Vector3.RIGHT
		var bf := bn.global_position + away * 1.6
		bf.y = _ground_y(bf.x, bf.z)
		player.place(bf, 0.0)
		player.look_toward(bn.global_position)
		await _wait(0.4)
		await _shot("limb_40_bundle")
	# --- how the trunk rests, and the cost
	for pc: Node3D in ft.call("pieces"):
		var inf: Dictionary = pc.call("info")
		var space: Node3D = pc.get("space")
		var gaps: Array[String] = []
		for sv: float in [float(pc.call("_solid_range").x) + 0.3 / sc, float(pc.call("_solid_range").y) - 0.3 / sc]:
			var f2: Array = sk.call("frame", sv)
			var wp: Vector3 = space.global_transform * ((f2[0] as Vector3) * sc)
			gaps.append("%.0f" % ((wp.y - float(f2[4]) * sc - _ground_y(wp.x, wp.z)) * 100.0))
		print("LIMB: trunk piece %s length %.1f m, limbs %s, twigs %d, under it %s cm" % [pc.name, inf["length"], inf["branches"], inf["twigs"], ", ".join(gaps)])
	for lp2: Node3D in ft.call("limb_pieces"):
		var li: Dictionary = lp2.call("info")
		var lo2 := 1e9
		for sg: Array in (lp2.get("segs") as Array):
			for pnt: Vector3 in [sg[0], sg[1]]:
				var wq: Vector3 = (lp2.get("space") as Node3D).global_transform * pnt
				lo2 = minf(lo2, wq.y - _ground_y(wq.x, wq.z))
		print("LIMB: %s  Ø %.0f cm  %.1f m  %.0f kg  %s  chains %d  twigs %d  lowest point %.0f cm over the ground" % [lp2.name,
			float(li["d_max"]) * 100.0, li["length"], li["mass"], li["label"], li["chains"], li["twigs"], lo2 * 100.0])
	print("LIMB: main thread max: trunk %.2f ms %s, branch %.2f ms; parts build %.2f ms, mesh %.2f ms" % [float(TreePieceS.get("main_us_max")) / 1000.0,
		TreePieceS.get("main_us"), float(LimbPieceS.get("main_us_max")) / 1000.0, float(TreePartsS.get("build_us_max")) / 1000.0,
		float(TreePartsS.get("mesh_us_max")) / 1000.0])
	await _buck_overview(ft, p0, "limb_90_end")
	# the stub on the trunk, close
	var stubs: Array = []
	for pc: Node3D in ft.call("pieces"):
		for c5 in (pc.get("space") as Node3D).get_children():
			if c5.has_meta("stub_s"):
				stubs.append(c5)
	if not stubs.is_empty():
		var stub: MultiMeshInstance3D = stubs[0]
		var c6 := stub.global_transform * stub.get_aabb().get_center()
		var sf := c6 + Vector3(0.9, 0.0, 0.6)
		sf.y = _ground_y(sf.x, sf.z)
		player.place(sf, 0.0)
		player.look_toward(c6)
		await _wait(0.4)
		await _shot("limb_91_stub")
	print("LIMB: end")
	get_tree().quit()


## A wide view of the felled tree from the side.
func _buck_overview(ft: Node3D, p0: Node3D, shot_name: String) -> void:
	var space: Node3D = p0.get("space")
	var sk: RefCounted = ft.get("_skel")
	var sc: float = ft.get("_scale")
	var s_mid: float = float(p0.get("s_lo")) + 3.0 / sc
	var fr: Array = sk.call("frame", s_mid)
	var mid: Vector3 = space.global_transform * ((fr[0] as Vector3) * sc)
	var tan_w: Vector3 = (space.global_transform.basis * (fr[1] as Vector3)).normalized()
	var side := tan_w.cross(Vector3.UP).normalized()
	var from := mid + side * 4.5 - tan_w * 1.0
	from.y = _ground_y(from.x, from.z)
	player.place(from, 0.0)
	player.look_toward(mid)
	await _wait(0.6)
	await _shot(shot_name)


## Fells the nearest adult tree of a species (12+ m from the cabin) as --fell does, without the
## photos; returns it once it lies on the ground (or null).
func _fell_quick(want: String) -> Node3D:
	var sc: Variant = forest.get("scatter")
	if sc == null:
		print("FELL: no forest")
		return null
	var trees: Array = sc.get("trees")
	var best := -1
	var bd := 1e9
	for i in trees.size():
		var t: Dictionary = trees[i]
		if t.get("young", false) or str(t["species"]) != want or not t.has("xf"):
			continue
		var d := (t["pos"] as Vector2).distance_to(Vector2(0.0, 3.0))
		if d > 12.0 and d < bd:
			bd = d
			best = i
	if best < 0:
		print("FELL: no suitable tree")
		return null
	var ft: Node3D = forest.call("activate_tree", best)
	while not ft.call("is_ready"):
		await get_tree().process_frame
	holding_axe = true
	var base: Vector3 = ft.global_position
	var toward := Vector3(-base.x, 0.0, 3.0 - base.z).normalized()
	var side := toward.cross(Vector3.UP).normalized()
	var r: float = ft.get("radius_top")
	var stand := base + toward * (r + 0.85)
	stand.y = _ground_y(stand.x, stand.z)
	player.place(stand, 0.0)
	player.look_toward(base + Vector3.UP * 0.9)
	await _wait(0.3)
	var eye := stand + Vector3.UP * 1.62
	for round_i in 9:
		for lat: float in [-0.55, -0.2, 0.2, 0.55]:
			var level := round_i % 2 == 0
			var h := 0.72 if level else 0.8 + 0.05 * (round_i / 2)
			var tilt := 0.0 if level else 45.0
			var aim := base + Vector3.UP * h + side * lat * r
			var p: Variant = ft.call("raycast", eye, (aim - eye).normalized(), 3.0)
			if p == null:
				continue
			var sw := (aim - eye)
			sw.y = 0.0
			var e2: Variant = ft.call("blade_entry", p, sw.normalized(), tilt)
			ft.call("chop", e2 if e2 != null else p, sw.normalized(), tilt, 0.85)
			await _wait(0.05)
	await _until_idle(ft)
	var stand2 := base - toward * (r + 0.85)
	stand2.y = _ground_y(stand2.x, stand2.z)
	player.place(stand2, 0.0)
	var eye2 := stand2 + Vector3.UP * 1.62
	var guard := 0
	while ft.get("state") != "falling" and ft.get("state") != "fallen" and guard < 90:
		for lat: float in [-0.6, -0.3, 0.0, 0.3, 0.6]:
			var aim := base + Vector3.UP * 0.78 + side * lat * r
			var p: Variant = ft.call("raycast", eye2, (aim - eye2).normalized(), 3.0)
			if p == null:
				continue
			var sw := (aim - eye2)
			sw.y = 0.0
			var e2: Variant = ft.call("blade_entry", p, sw.normalized(), 0.0)
			ft.call("chop", e2 if e2 != null else p, sw.normalized(), 0.0, 0.9)
			guard += 1
			await _wait(0.05)
		await _until_idle(ft)
	var w := 0.0
	while not bool(ft.get("landed_settled")) and w < 20.0:
		await _wait(0.25)
		w += 0.25
	print("FELL: %s down after %d back-cut hits, on the ground %s" % [ft.get("species"), guard, ft.get("landed_settled")])
	return ft


# --- Test: godot --path . -- --axe --shots=<folder> ---------------------------------
## The axe poses in front of a tree (side, tilt, charge, strike).
func _axe_test() -> void:
	hud.set_fade(0.0)
	player.mouse_sensitivity = 0.0
	await _forest_ready()
	var sc: Variant = forest.get("scatter")
	var trees: Array = sc.get("trees")
	var best := -1
	var bd := 1e9
	for i in trees.size():
		var t: Dictionary = trees[i]
		if t.get("young", false) or str(t["species"]) != "beech" or not t.has("xf"):
			continue
		var d := (t["pos"] as Vector2).distance_to(Vector2(0.0, 3.0))
		if d > 12.0 and d < bd:
			bd = d
			best = i
	var base: Vector3 = (trees[best]["xf"] as Transform3D).origin
	var toward := Vector3(-base.x, 0.0, 3.0 - base.z).normalized()
	var stand := base + toward * 1.25
	stand.y = _ground_y(stand.x, stand.z)
	player.place(stand, 0.0)
	player.look_toward(base + Vector3.UP * 0.75)
	holding_axe = true
	await _wait(3.0) # the trunk wood is being prepared
	# we aim at the right or left part of the trunk: the axe chooses the side by itself
	var right := toward.cross(Vector3.UP).normalized() * -1.0
	var poses := [["a_right_straight", 1.0, 0.0], ["b_right_45", 1.0, 45.0], ["c_left_straight", -1.0, 0.0], ["d_left_45", -1.0, 45.0]]
	for ps: Array in poses:
		player.look_toward(base + Vector3.UP * 0.8 + right * float(ps[1]) * 0.17)
		axe.tilt_deg = ps[2]
		await _wait(0.9)
		await _shot("axe_" + ps[0])
	player.look_toward(base + Vector3.UP * 0.8 + right * 0.17)
	axe.tilt_deg = 0.0
	await _wait(0.8)
	axe.call("_begin_charge")
	axe.power = 0.85
	await _wait(0.6)
	await _shot("axe_e_charge")
	axe.call("_release")
	await _wait(STRIKE_WAIT)
	await _shot("axe_f_stuck")
	await _wait(1.0)
	await _shot("axe_g_after")
	get_tree().quit()


const STRIKE_WAIT := 0.2


# --- Test: godot --path . -- --bark --shots=<folder> [--quality=N] ---------------------
## Close-ups of the bark above the felling band (1.5-3 m, where the projection around
## the trunk ends), for the leaning species too: once as a forest tree and once
## swapped for the tree to fell (the two must look the same). Then the ground and a
## corner of the cabin up close, for screen-space patterns (shadow noise).
func _bark_test() -> void:
	print("BARK: start (quality %s)" % QUALITY_NAMES[quality])
	hud.set_fade(0.0)
	hud.visible = false
	player.mouse_sensitivity = 0.0
	await _forest_ready()
	var sc: Variant = forest.get("scatter")
	if sc == null:
		print("BARK: no forest")
		get_tree().quit()
		return
	var trees: Array = sc.get("trees")
	for sp: String in ["oak", "birch", "beech"]:
		var best := -1
		var bd := 1e9
		for i in trees.size():
			var t: Dictionary = trees[i]
			if t.get("young", false) or str(t["species"]) != sp or not t.has("xf"):
				continue
			var d := (t["pos"] as Vector2).distance_to(Vector2(0.0, 3.0))
			if d > 10.0 and d < bd:
				bd = d
				best = i
		if best < 0:
			print("BARK: no %s" % sp)
			continue
		var base: Vector3 = (trees[best]["xf"] as Transform3D).origin
		# from the side the trunk leans to (where the streaks showed) and from the front
		for side: int in 2:
			var dir := Vector3(-base.x, 0.0, 3.0 - base.z).normalized()
			if side == 1:
				dir = dir.cross(Vector3.UP)
			var st := base + dir * 1.3
			st.y = _ground_y(st.x, st.z)
			player.place(st, 0.0)
			player.look_toward(base + Vector3.UP * 2.3)
			await _wait(1.0)
			await _shot("bark_%s_%d_forest" % [sp, side])
		var ft: Node3D = forest.call("activate_tree", best)
		while not ft.call("is_ready") or not ft.visible:
			await get_tree().process_frame
		for side: int in 2:
			var dir := Vector3(-base.x, 0.0, 3.0 - base.z).normalized()
			if side == 1:
				dir = dir.cross(Vector3.UP)
			var st := base + dir * 1.3
			st.y = _ground_y(st.x, st.z)
			player.place(st, 0.0)
			player.look_toward(base + Vector3.UP * 2.3)
			await _wait(0.6)
			await _shot("bark_%s_%d_swapped" % [sp, side])
		print("BARK: %s tree %d at %.1f m" % [sp, best, bd])
	# the ground up close, in the sun
	var g := Vector3(9.0, 0.0, 18.0)
	g.y = _ground_y(g.x, g.z)
	player.place(g, 0.0)
	player.look_toward(g + Vector3(1.5, -1.2, 1.5))
	await _wait(1.0)
	await _shot("bark_ground")
	# a corner of the cabin in the sun (the log ends)
	var cn := Vector3(CabinBuilder.X1 + 1.6, 0.0, CabinBuilder.Z1 + 1.6)
	cn.y = _ground_y(cn.x, cn.z)
	player.place(cn, 0.0)
	player.look_toward(Vector3(CabinBuilder.X1, 1.1, CabinBuilder.Z1))
	await _wait(1.0)
	await _shot("bark_cabin_corner")
	print("BARK: end")
	get_tree().quit()


# --- Test: godot --path . -- --prepare [--quality=N] -----------------------------------
## With the axe in hand in the forest: how many trees get prepared in the background, in
## how much time, and whether the game stutters while doing it.
func _prepare_test() -> void:
	hud.set_fade(0.0)
	player.mouse_sensitivity = 0.0
	await _forest_ready()
	var spot := Vector3(-58.0, 0.0, 62.0)
	spot.y = _ground_y(spot.x, spot.z)
	player.place(spot, 0.0)
	player.look_toward(spot + Vector3(-10.0, 1.5, 8.0))
	await _wait(1.0)
	# first without the axe (no preparation): the reference
	var bt := 0.0
	var bworst := 0.0
	var bslow := 0
	var bframes := 0
	while bt < 10.0:
		await get_tree().process_frame
		var bdt := get_process_delta_time()
		bt += bdt
		bframes += 1
		bworst = maxf(bworst, bdt)
		if bdt > 0.0334:
			bslow += 1
	print("PREPARE: without axe: worst frame %.0f ms, %d/%d over 33 ms" % [bworst * 1000.0, bslow, bframes])
	holding_axe = true
	var t := 0.0
	var worst := 0.0
	var slow := 0
	var frames := 0
	var first_ready := -1.0
	while t < 20.0:
		await get_tree().process_frame
		var dt := get_process_delta_time()
		t += dt
		frames += 1
		worst = maxf(worst, dt)
		if dt > 0.0334:
			slow += 1
		if first_ready < 0.0:
			for ft: Node in (forest.get("felling") as Dictionary).values():
				if ft.call("is_ready"):
					first_ready = t
	var fel: Dictionary = forest.get("felling")
	var ready := 0
	var near_spot := 0
	for ft: Node in fel.values():
		if ft.call("is_ready"):
			ready += 1
		if Vector2((ft as Node3D).global_position.x - spot.x, (ft as Node3D).global_position.z - spot.z).length() < 25.0:
			near_spot += 1
	print("PREPARE: %d of them around the player (the others are kept near the cabin)" % near_spot)
	print("PREPARE: main thread: preparing a tree at most %.1f ms, meshes per frame at most %.1f ms" % [
		float(FellingTreeScript.setup_us_max) / 1000.0, float(FellingTreeScript.main_us_max) / 1000.0])
	print("PREPARE: quality %s, %d trees prepared (%d ready) in 20 s, the first after %.1f s; worst frame %.0f ms, %d/%d frames over 33 ms" % [
		QUALITY_NAMES[quality], fel.size(), ready, first_ready, worst * 1000.0, slow, frames])
	var bc0: Vector3i = BandCacheScript.counts()
	print("PREPARE: band cache while working: %d ready, %d building, %d queued, %.1f MB" % [bc0.x, bc0.y, bc0.z, BandCacheScript.memory_mb()])
	# moving away: they are freed
	var away := spot + Vector3(40.0, 0.0, -40.0)
	away.y = _ground_y(away.x, away.z)
	player.place(away, 0.0)
	holding_axe = false
	await _wait(2.0)
	print("PREPARE: after moving away %d prepared trees remain" % (forest.get("felling") as Dictionary).size())
	# the band cache: what is ready, being built, queued; memory; then after the release grace
	var bc: Vector3i = BandCacheScript.counts()
	print("PREPARE: band cache %d ready, %d building, %d queued, %.1f MB (cap %.0f), built %d, evicted %d" % [bc.x, bc.y, bc.z,
		BandCacheScript.memory_mb(), BandCacheScript.cap_mb, BandCacheScript.built, BandCacheScript.evicted])
	await _wait(3.0)
	bc = BandCacheScript.counts()
	print("PREPARE: 3 s later: band cache %d ready, %.1f MB, evicted %d" % [bc.x, BandCacheScript.memory_mb(), BandCacheScript.evicted])
	get_tree().quit()


func _until_idle(ft: Node) -> void:
	var t := 0.0
	while bool(ft.get("_busy")) and t < 20.0:
		await get_tree().process_frame
		t += get_process_delta_time()


func _looks_test() -> void:
	print("LOOKS: start (fireplace present: %s)" % (fireplace != null))
	var start := looks.current
	player.mouse_sensitivity = 0.0 # the real mouse must not move the test poses
	hud.set_fade(0.0)
	await _wait(1.0)
	if fireplace != null:
		await _stack_logs()
		_ignite()
		# a few fast seconds so the flames take hold, then normal time
		if fireplace.has_method("set_time_scale"):
			fireplace.call("set_time_scale", 8.0)
		await _wait(6.0)
		if fireplace.has_method("set_time_scale"):
			fireplace.call("set_time_scale", 1.0)
	hud.visible = false # clean photos: no crosshair or hints
	var views := [
		["a_cabin", SPAWN, Vector3(-1.0, 1.1, 2.6)],
		["b_fireplace", Vector3(-1.5, 0.0, 3.0), Vector3(-3.9, 0.8, 3.0)],
	]
	for v: Array in views:
		player.place(v[1], 0.0)
		player.look_toward(v[2])
		for i in LookPresets.NAMES.size():
			await _looks_shot(i, v[0])
	_enter_bench_immediate()
	var bench_hud := wb.get_node_or_null("HUD") as CanvasLayer
	if bench_hud != null:
		bench_hud.visible = false
	var bench := wb as WorkbenchScript
	bench.looks_pose()
	await _wait(0.8)
	for i in LookPresets.NAMES.size():
		await _looks_shot(i, "c_workbench")
	await bench.looks_carve()
	bench.looks_pose()
	await _wait(0.8)
	for i in LookPresets.NAMES.size():
		await _looks_shot(i, "d_carving")
	_apply_look(0, false)
	print("LOOKS: %s; values different from the start with style 0: %d (must be 0)" % [looks.summary(), looks.count_differences()])
	_apply_look(start, false)
	print("LOOKS: end")
	get_tree().quit()


func _looks_shot(i: int, shot_name: String) -> void:
	_apply_look(i, false)
	await _wait(1.0) # lights, textures and shaders settle
	print("LOOKS photo %s, style %d (%s)" % [shot_name, i, looks.current_name()])
	await _shot("look%d_%s" % [i, shot_name])


func _until_mode(m: Mode, timeout: float) -> void:
	var t := 0.0
	while mode != m and t < timeout:
		await get_tree().process_frame
		t += get_process_delta_time()
	if mode != m:
		print("TEST: mode %s not reached (now %s)" % [MODE_NAMES[m], MODE_NAMES[mode]])


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _shot(shot_name: String) -> void:
	if _shots_dir == "":
		return
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	# the folder may not exist yet (first run with a new --shots)
	DirAccess.make_dir_recursive_absolute(_shots_dir)
	var path := _shots_dir.path_join(shot_name + ".png")
	img.save_png(path)
	print("screenshot: ", path)
