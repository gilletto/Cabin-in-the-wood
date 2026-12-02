extends CharacterBody3D
## First-person player in the cabin: WASD to walk, Shift to run, mouse to
## look around. Soft acceleration, light head bob and recorded footsteps
## (assets/audio/footsteps/) that change with what is under the feet: wooden
## boards indoors, outside the terrain texture (leaves, grass, dirt, mud,
## gravel, rock), rocks and the stream water.
## Layer 8 (player), collides only with the static world (layer 1).

const SoundBank := preload("res://scripts/fx/sound_bank.gd")
const STEP_DIR := "res://assets/audio/footsteps/"
## Terrain texture (id of forest_layout.gd TEX) → footstep group.
const TERRAIN_STEPS := ["step_leaves", "step_dirt", "step_mud", "step_dirt", "step_grass",
	"step_rock", "step_gravel"]
## If a surface has no files, the most similar one is used.
const STEP_FALLBACK := {"step_leaves": "step_dirt", "step_grass": "step_dirt", "step_mud": "step_dirt",
	"step_gravel": "step_dirt", "step_rock": "step_dirt", "step_water": "step_mud",
	"step_dirt": "step_wood"}
## Volume of each surface (dB, walking): matches different recordings
## (measured in LUFS) to the volume of the old footsteps; leaves stay a bit
## louder and grass flatter, as in real life.
const STEP_DB := {"step_wood": -16.0, "step_leaves": -20.0, "step_grass": -16.5, "step_dirt": -16.0,
	"step_mud": -18.0, "step_gravel": -15.5, "step_rock": -15.5, "step_water": -14.5}
## Distance from the stream centre (m) within which you walk in the water.
const WATER_REACH := 0.5

@export var walk_speed := 1.9
@export var run_speed := 3.5
@export var accel := 9.0 ## how quickly the speed is reached (1/s)
@export var decel := 12.0
@export var mouse_sensitivity := 0.0022 ## radians per pixel
@export var eye_height := 1.65
@export var bob_amount := 0.018 ## metres, up and down at every step
@export var step_length := 0.68 ## metres between one step and the next (walking)
@export var gravity := 9.8

## If false the player stays still and ignores keyboard and mouse (workbench, fireplace, chair).
var active := true
## For tests: forced direction (x = right, y = forward) instead of the keys.
var scripted_input := Vector2.ZERO
var scripted_run := false

var yaw := 0.0
var pitch := 0.0

@onready var eyes: Camera3D = $Eyes

var _bob_phase := 0.0
var _bob_weight := 0.0
var _step_dist := 0.0
var _sounds := {}
var _last_variant := {}
var _step_players: Array[AudioStreamPlayer] = []
var _step_next := 0
var _surface := "step_wood"
var _last_step_side := 1.0
var _ignore_motion_until := 0


func _ready() -> void:
	collision_layer = 8
	collision_mask = 1
	floor_max_angle = deg_to_rad(40.0)
	floor_snap_length = 0.12
	yaw = rotation.y
	rotation = Vector3(0.0, yaw, 0.0)
	_apply_look()
	_sounds = SoundBank.load_dir(STEP_DIR)
	# two alternating voices: the tail of a step is not cut off by the next one
	for i in 2:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_step_players.append(p)


func set_active(on: bool) -> void:
	active = on
	if not on:
		velocity = Vector3.ZERO
		_bob_weight = 0.0
		_apply_look()


## Puts the player at a point (feet on the ground) with an orientation.
func place(pos: Vector3, yaw_rad: float, pitch_rad := 0.0) -> void:
	global_position = Vector3(pos.x, maxf(pos.y, 0.0), pos.z)
	yaw = yaw_rad
	pitch = clampf(pitch_rad, deg_to_rad(-85.0), deg_to_rad(85.0))
	rotation = Vector3(0.0, yaw, 0.0)
	velocity = Vector3.ZERO
	_bob_weight = 0.0
	_apply_look()


## Turns towards a point in the world (for tests and when standing up).
func look_toward(point: Vector3) -> void:
	var eye := global_position + Vector3.UP * eye_height
	var d := point - eye
	if d.length() < 0.01:
		return
	var flat := Vector2(d.x, d.z).length()
	place(global_position, atan2(-d.x, -d.z), atan2(d.y, flat))


## Eye pose (without bob) in world coordinates: it is the end point of the
## camera transitions when going back to walking.
func eye_transform() -> Transform3D:
	var b := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
	return Transform3D(b, global_position + Vector3.UP * eye_height)


## Eye pose for any point and orientation (without moving).
static func eye_transform_at(pos: Vector3, yaw_rad: float, pitch_rad: float, height := 1.65) -> Transform3D:
	var b := Basis(Vector3.UP, yaw_rad) * Basis(Vector3.RIGHT, pitch_rad)
	return Transform3D(b, Vector3(pos.x, 0.0, pos.z) + Vector3.UP * height)


## Ignores mouse movements for a moment (right after the cursor is captured).
func ignore_motion(seconds: float) -> void:
	_ignore_motion_until = Time.get_ticks_msec() + int(seconds * 1000.0)


func motion_ok() -> bool:
	return Time.get_ticks_msec() >= _ignore_motion_until


func _unhandled_input(event: InputEvent) -> void:
	if not active:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and motion_ok():
		var mm := event as InputEventMouseMotion
		yaw -= mm.relative.x * mouse_sensitivity
		pitch = clampf(pitch - mm.relative.y * mouse_sensitivity, deg_to_rad(-85.0), deg_to_rad(85.0))
		rotation = Vector3(0.0, yaw, 0.0)
		_apply_look()


func _physics_process(delta: float) -> void:
	var dir2 := Vector2.ZERO
	var run := false
	if active:
		dir2 = scripted_input
		run = scripted_run
		if dir2 == Vector2.ZERO and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			# physical keys: works with non-QWERTY keyboards too
			if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
				dir2.y += 1.0
			if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
				dir2.y -= 1.0
			if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
				dir2.x -= 1.0
			if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
				dir2.x += 1.0
			run = Input.is_physical_key_pressed(KEY_SHIFT)
	if dir2.length() > 1.0:
		dir2 = dir2.normalized()
	var fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))
	var right := Vector3(cos(yaw), 0.0, -sin(yaw))
	# run only forward: backwards and sideways you keep walking pace
	var speed := run_speed if run and dir2.y > 0.3 else walk_speed
	var want := (fwd * dir2.y + right * dir2.x) * speed
	var horiz := Vector3(velocity.x, 0.0, velocity.z)
	var rate := accel if want.length() > horiz.length() * 0.9 else decel
	horiz = horiz.lerp(want, 1.0 - exp(-rate * delta))
	if horiz.length() < 0.01 and want == Vector3.ZERO:
		horiz = Vector3.ZERO
	velocity.x = horiz.x
	velocity.z = horiz.z
	if is_on_floor():
		velocity.y = -0.1
	else:
		velocity.y -= gravity * delta
	move_and_slide()
	_head_bob(delta)


# Head bob tied to the distance covered (not to time), so that the steps
# always fall at the same point of the cycle; it fades out gently when standing still.
func _head_bob(delta: float) -> void:
	var v := Vector2(velocity.x, velocity.z).length()
	if not active or not is_on_floor():
		v = 0.0
	var target_w := clampf(v / walk_speed, 0.0, 1.35)
	_bob_weight = lerpf(_bob_weight, target_w, 1.0 - exp(-8.0 * delta))
	var stride := step_length * (1.0 + 0.25 * clampf((v - walk_speed) / (run_speed - walk_speed), 0.0, 1.0))
	var dist := v * delta
	_bob_phase += dist / stride * PI
	_step_dist += dist
	if _step_dist >= stride:
		_step_dist -= stride
		_play_step(v)
	_apply_look()


func _apply_look() -> void:
	if eyes == null:
		return
	var w := _bob_weight
	var bob_y := -absf(sin(_bob_phase)) * bob_amount * w + bob_amount * 0.5 * w
	var bob_x := sin(_bob_phase) * bob_amount * 0.45 * w
	eyes.position = Vector3(bob_x, eye_height + bob_y, 0.0)
	# a touch of roll with the step: you feel the weight without getting nauseous
	eyes.rotation = Vector3(pitch, 0.0, -sin(_bob_phase) * 0.0035 * w)


func _play_step(speed: float) -> void:
	_surface = _floor_surface(_surface)
	var group := _surface
	for i in 4:
		if _sounds.has(group) or not STEP_FALLBACK.has(group):
			break
		group = STEP_FALLBACK[group]
	if not _sounds.has(group):
		return
	_last_step_side = -_last_step_side
	var p := _step_players[_step_next]
	_step_next = (_step_next + 1) % _step_players.size()
	p.stream = SoundBank.pick(_sounds[group], group, _last_variant)
	p.pitch_scale = randf_range(0.96, 1.04) * (1.0 + 0.015 * _last_step_side)
	p.volume_db = float(STEP_DB.get(group, -20.0)) + clampf(speed - walk_speed, 0.0, 2.0) * 2.5 			+ randf_range(-1.5, 0.5)
	p.play()
	# every now and then a floor board creaks
	if group == "step_wood" and randf() < 0.07 and _sounds.has("board_creak"):
		var c := AudioStreamPlayer.new()
		c.stream = SoundBank.pick(_sounds["board_creak"], "board_creak", _last_variant)
		c.volume_db = -27.0
		c.pitch_scale = randf_range(0.92, 1.08)
		add_child(c)
		c.play()
		c.finished.connect(c.queue_free)


## What the feet are on (footstep group). If nothing is touched, the last one stays.
func _floor_surface(current: String) -> String:
	for i in get_slide_collision_count():
		var col := get_slide_collision(i)
		if col.get_normal().y >= 0.5 and col.get_collider() != null:
			return _surface_of(col.get_collider())
	# going downhill the ground snap keeps the player down without a collision:
	# so we look with a ray under the feet
	var from := global_position + Vector3.UP * 0.3
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 0.7, collision_mask, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty() and hit.collider != null:
		return _surface_of(hit.collider)
	return current


func _surface_of(obj: Object) -> String:
	if obj.is_class("Terrain3D"):
		return _terrain_surface(obj as Node)
	if obj is Node and (obj as Node).name == "Obstacles":
		return "step_rock" # boulders and stones of the ford (forest_scatter.gd)
	return "step_wood" # floor, porch, step, stumps and logs


func _terrain_surface(terrain: Node) -> String:
	var pos := global_position
	# in the stream: the forest knows the distance from the water centre
	var forest := terrain.get_parent()
	var scatter: Object = forest.get("scatter") if forest != null else null
	if scatter != null and scatter.has_method("stream_d") 			and float(scatter.call("stream_d", pos.x, pos.z)) < WATER_REACH:
		return "step_water"
	var data: Object = terrain.get("data")
	if data == null or not data.has_method("get_texture_id"):
		return "step_dirt"
	var t: Vector3 = data.call("get_texture_id", pos)
	if not t.is_finite():
		return "step_dirt"
	var blend := t.z / 255.0 if t.z > 1.0 else t.z
	var id := int(t.y if blend > 0.5 else t.x)
	return TERRAIN_STEPS[id] if id >= 0 and id < TERRAIN_STEPS.size() else "step_dirt"
