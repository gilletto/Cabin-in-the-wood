extends CharacterBody3D
## First-person player in the cabin: WASD to walk, Shift to run, Space to jump,
## C or Ctrl (held) to crouch, mouse to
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
@export var jump_height := 0.45 ## metres the feet rise (Space)
@export var crouch_eye_height := 1.0 ## eyes when crouched (C or Ctrl, held)
@export var crouch_speed := 1.0
@export var crouch_body_height := 1.15 ## capsule when crouched (standing: the scene's)

## If false the player stays still and ignores keyboard and mouse (workbench, fireplace, chair).
var active := true
## For tests: forced direction (x = right, y = forward) instead of the keys.
var scripted_input := Vector2.ZERO
var scripted_run := false
var scripted_crouch := false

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
## Jump and crouch
var _shape: CollisionShape3D
var _stand_height := 1.75
var _crouched := false
var _crouch := 0.0 ## 0 standing .. 1 crouched, smoothed for the eyes
var _jump_buffer := 0.0 ## Space pressed a moment before touching the ground still counts
var _coyote := 0.0 ## just walked off an edge: the jump still works for a moment
var _fall_speed := 0.0
var _land_dip := 0.0 ## the knees give a little on landing: depth (metres)
var _land_t := 1.0 ## 0..1 through the dip


func _ready() -> void:
	collision_layer = 8
	collision_mask = 1
	floor_max_angle = deg_to_rad(40.0)
	floor_snap_length = 0.12
	yaw = rotation.y
	rotation = Vector3(0.0, yaw, 0.0)
	_shape = get_node_or_null("Shape") as CollisionShape3D
	if _shape != null and _shape.shape is CapsuleShape3D:
		_shape.shape = _shape.shape.duplicate() # its height changes when crouching
		_stand_height = (_shape.shape as CapsuleShape3D).height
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
	_jump_buffer = 0.0
	_land_dip = 0.0
	_set_crouched(false, true)
	_crouch = 0.0
	_apply_look()


## Turns towards a point in the world (for tests and when standing up).
func look_toward(point: Vector3) -> void:
	var eye := global_position + Vector3.UP * _eye_now()
	var d := point - eye
	if d.length() < 0.01:
		return
	var flat := Vector2(d.x, d.z).length()
	place(global_position, atan2(-d.x, -d.z), atan2(d.y, flat))


## Eye pose (without bob) in world coordinates: it is the end point of the
## camera transitions when going back to walking.
func eye_transform() -> Transform3D:
	var b := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
	return Transform3D(b, global_position + Vector3.UP * _eye_now())


## Eye height now (between standing and crouched), without bob.
func _eye_now() -> float:
	return lerpf(eye_height, crouch_eye_height, _crouch)


func is_crouched() -> bool:
	return _crouched


## Crouch or stand up: the capsule shortens at once; standing up only if there is
## room above the head (under a trunk or a low beam you stay down).
func _set_crouched(on: bool, force := false) -> void:
	if on == _crouched or _shape == null or not (_shape.shape is CapsuleShape3D):
		return
	var h := crouch_body_height if on else _stand_height
	if not on and not force and not _room_to_stand():
		return
	var cap := _shape.shape as CapsuleShape3D
	cap.height = h
	_shape.position.y = h * 0.5
	_crouched = on


func _room_to_stand() -> bool:
	if not is_inside_tree():
		return true
	var q := PhysicsShapeQueryParameters3D.new()
	var probe := CapsuleShape3D.new()
	var cap := _shape.shape as CapsuleShape3D
	probe.radius = cap.radius * 0.95
	probe.height = _stand_height
	q.shape = probe
	# a little above the feet: the ground under the capsule does not count
	q.transform = Transform3D(Basis(), global_position + Vector3.UP * (_stand_height * 0.5 + 0.06))
	q.collision_mask = collision_mask
	q.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()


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
	if event is InputEventKey and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var k := event as InputEventKey
		if k.pressed and not k.echo and k.physical_keycode == KEY_SPACE:
			_jump_buffer = 0.12
			get_viewport().set_input_as_handled()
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
	# crouch while C or Ctrl is held (stands up again only with room above the head)
	var want_crouch := active and scripted_crouch
	if active and not want_crouch and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		want_crouch = Input.is_physical_key_pressed(KEY_C) or Input.is_physical_key_pressed(KEY_CTRL)
	_set_crouched(want_crouch)
	_crouch = move_toward(_crouch, 1.0 if _crouched else 0.0, delta * 5.0)
	if dir2.length() > 1.0:
		dir2 = dir2.normalized()
	var fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))
	var right := Vector3(cos(yaw), 0.0, -sin(yaw))
	# run only forward: backwards and sideways you keep walking pace
	var speed := run_speed if run and dir2.y > 0.3 else walk_speed
	if _crouched:
		speed = crouch_speed
	var want := (fwd * dir2.y + right * dir2.x) * speed
	var horiz := Vector3(velocity.x, 0.0, velocity.z)
	var rate := accel if want.length() > horiz.length() * 0.9 else decel
	horiz = horiz.lerp(want, 1.0 - exp(-rate * delta))
	if horiz.length() < 0.01 and want == Vector3.ZERO:
		horiz = Vector3.ZERO
	velocity.x = horiz.x
	velocity.z = horiz.z
	var grounded := is_on_floor()
	_coyote = 0.12 if grounded else maxf(_coyote - delta, 0.0)
	_jump_buffer = maxf(_jump_buffer - delta, 0.0) if active else 0.0
	if grounded:
		velocity.y = -0.1
	else:
		velocity.y -= gravity * delta
	# no jumping while crouched (the key is held: let go of it first)
	if _jump_buffer > 0.0 and _coyote > 0.0 and not _crouched:
		velocity.y = sqrt(2.0 * gravity * jump_height)
		_coyote = 0.0
		_jump_buffer = 0.0
	if not grounded:
		_fall_speed = maxf(_fall_speed, -velocity.y)
	move_and_slide()
	if is_on_ceiling() and velocity.y > 0.0:
		velocity.y = 0.0 # head against a beam: you fall back down
	if is_on_floor() and not grounded:
		_landed(_fall_speed)
	if is_on_floor():
		_fall_speed = 0.0
	_land_t = minf(_land_t + delta / 0.32, 1.0)
	_head_bob(delta)


## Back on the ground after a jump or a drop: the knees give a bit and the
## feet are heard (louder the harder you land). Small steps down are ignored.
func _landed(speed: float) -> void:
	if speed < 1.6:
		return
	var k := clampf((speed - 1.6) / 4.0, 0.0, 1.0)
	_land_dip = 0.03 + 0.06 * k
	_land_t = 0.0
	_play_step(walk_speed + 0.8 + 1.2 * k)
	_step_dist = 0.0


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
	var dip := _land_dip * sin(PI * _land_t) # down and back up, smoothly
	eyes.position = Vector3(bob_x, _eye_now() + bob_y - dip, 0.0)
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
	if _crouched:
		p.volume_db -= 6.0 # crouched you tread softly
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
