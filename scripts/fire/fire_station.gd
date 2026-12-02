extends Node
## Fireplace station (FIRE mode): this is where you handle the logs.
## - Visible cursor; hovering over a log (or the bag) highlights it and a
##   label appears.
## - Click on the bag: a log comes out and stays in hand (Shift: a kindling stick).
## - Click and drag a log: you grab it at the touched point (if it is burning, with
##   the tongs). Short click: it stays in hand until you click again.
## - The log in hand is NOT teleported: it is guided by velocity
##   (proportional control, gravity off), so it bumps into and pushes the others.
##   It hovers 4 cm above the point where it would land: that point is found
##   by "dropping" its collision shape from above (shape cast), and a
##   dark halo (decal) marks it below.
## - On release it descends gently until contact, then gravity comes back with
##   almost zero velocity: it settles by itself on the others (it may roll).
## - Wheel = rotate by 15°, Shift+wheel = tilt, Q/E = continuous rotation,
##   R = horizontal again, across the mouth. Right button = let go (or
##   put it back in the bag if it is close), Space = light throw.
## - Alt+click / middle wheel: poker (a push at the point; on the embers it
##   stirs them). F lights, 1-4 time speed, H hints.

const HearthBuilder := preload("res://scripts/fire/hearth_builder.gd")

enum Hold { NONE, CARRY, SETDOWN }

const RAY_LEN := 4.0
const MASK_BODIES := 1 | 16
const MASK_SOLID := 1 | 2 | 16
const HOVER_CLEAR := 0.04
const K_LIN := 14.0          # 1/s: position gain
const V_MAX := 2.2           # m/s
const V_MAX_BOX := 1.2       # m/s inside the hearth (thin bars and andirons)
const PILE_SPEED := 0.35     # m/s of the target while the log touches other wood
const GRAB_STILL_PX := 8.0   # px: until the cursor moves, the grabbed log stays where it is
const GRAB_STILL_T := 0.6    # s: ...or until this time has passed
const CCD_AFTER := 1.5       # s of continuous collision after the release (throw, fall)
const K_ROT := 11.0
const W_MAX := 9.0           # rad/s
const TARGET_RATE := 22.0    # 1/s: smoothness of the target
const SETDOWN_TIME := 0.3
const CLICK_TIME := 0.22
const YAW_STEP := deg_to_rad(15.0)
const QE_SPEED := deg_to_rad(110.0)
const MAX_TILT := deg_to_rad(80.0)
const HELD_LAYER := 1 << 19
const START_HEIGHTS: Array[float] = [0.84, 0.7, 0.58, 0.47, 0.38, 0.3, 0.24]

var fp: Node3D
var cam: Camera3D
var active := false
var hints_visible := true
## average cost of a grab step (µs), for the measurements
var carry_us := 0.0

# view
var _base_xf := Transform3D.IDENTITY
var _look := Vector2.ZERO
var _look_s := Vector2.ZERO
var _zoom := 0.0
var _zoom_target := 0.0
var _rdrag := false

# pointer (from the events, so synthetic test events count too)
var _pointer := Vector2.ZERO
var _pointer_valid := false

# under the cursor
var _hover_log: RigidBody3D
var _hover_bag := false
var _hover_point := Vector3.ZERO

# grab
var _held: RigidBody3D
var _hold := Hold.NONE
var _grab_local := Vector3.ZERO
var _tgt_basis := Basis.IDENTITY
var _tgt_com := Vector3.ZERO
var _land_com := Vector3.ZERO
var _land_ok := false
var _land_age := 0.0
var _land_pt := Vector3.ZERO
var _land_basis := Basis.IDENTITY
var _q := PhysicsShapeQueryParameters3D.new()
var _drag_point := Vector3.ZERO
var _bias := Vector3.ZERO     # horizontal offset at the moment of the grab
var _bias_init := false
var _press_ms := 0
var _sticky := false
var _sd_t := 0.0
var _sd_from := Vector3.ZERO
var _sd_to := Vector3.ZERO
var _saved := {}
var _layers := {}
var _layer_t := 0.0
var _hot := false
var _pending_exc: Array[RigidBody3D] = []
var _grab_still := false      # just grabbed: the target stays still (no jump over the pile)
var _grab_t := 0.0
var _grab_px := Vector2.ZERO
var _ccd := {}                # body -> seconds of continuous collision left after the release
var _half_x := 0.1            # half extent of the log in hand along the fireplace x

# nodes
var _marker: Decal
var _tongs: Node3D
var _poker: Node3D
var _poke_t := 1.0
var _poke_point := Vector3.ZERO
var _poke_dir := Vector3.FORWARD
var _ui: CanvasLayer
var _tip: PanelContainer
var _tip_label: Label
var _overlay: ShaderMaterial
var _iron: StandardMaterial3D
var _shape_pts := {}


func setup(fireplace: Node3D) -> void:
	fp = fireplace
	_iron = StandardMaterial3D.new()
	_iron.albedo_color = Color(0.06, 0.055, 0.05)
	_iron.metallic = 0.65
	_iron.roughness = 0.5
	_make_marker()
	_make_tongs()
	_make_poker()
	_make_ui()
	var sh := Shader.new()
	sh.code = OVERLAY_CODE
	_overlay = ShaderMaterial.new()
	_overlay.shader = sh


# --- entry / exit -------------------------------------------------------

func enter(camera: Camera3D) -> void:
	cam = camera
	active = true
	_base_xf = fp.get_view_transform()
	_look = Vector2.ZERO
	_look_s = Vector2.ZERO
	_zoom = 0.0
	_zoom_target = 0.0
	_rdrag = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var vp := fp.get_viewport()
	_pointer = vp.get_mouse_position()
	_pointer_valid = true
	_ui.visible = true


func exit() -> void:
	if _held:
		# whoever leaves with a log in hand puts it down where it is
		if _hold == Hold.CARRY and _land_ok:
			_held.global_position = _land_com + Vector3(0, 0.003, 0)
		_finish_hold("drop")
	_set_hover(null, false)
	active = false
	_rdrag = false
	_ui.visible = false
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)


func held_log() -> RigidBody3D:
	return _held


func get_camera() -> Camera3D:
	return cam


# --- input ---------------------------------------------------------------------

func handle_input(event: InputEvent) -> bool:
	if not active:
		return false
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		_pointer = mm.position
		_pointer_valid = true
		if _held and _hold == Hold.CARRY:
			# by moving the mouse the initial offset is reabsorbed: then the log goes
			# exactly where you point (with the mouse still it does not slide)
			_bias *= exp(-mm.relative.length() / 70.0)
		if _rdrag:
			_look.x = clampf(_look.x - mm.relative.x * 0.0022, -0.45, 0.45)
			_look.y = clampf(_look.y - mm.relative.y * 0.0022, -0.3, 0.25)
		return true
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		_pointer = mb.position
		_pointer_valid = true
		match mb.button_index:
			MOUSE_BUTTON_LEFT:
				if mb.pressed:
					if mb.alt_pressed:
						_poke_at_pointer()
					else:
						_left_press(mb.shift_pressed)
				else:
					_left_release()
				return true
			MOUSE_BUTTON_MIDDLE:
				if mb.pressed:
					_poke_at_pointer()
				return true
			MOUSE_BUTTON_RIGHT:
				if mb.pressed:
					if _held and _hold == Hold.CARRY:
						_right_click_held()
					else:
						_rdrag = true
				else:
					_rdrag = false
				return true
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				if mb.pressed:
					var d := 1.0 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0
					if mb.factor > 0.0:
						d *= clampf(mb.factor, 0.2, 3.0)
					if _held and _hold == Hold.CARRY:
						if mb.shift_pressed:
							rotate_held(0.0, d * YAW_STEP)
						else:
							rotate_held(d * YAW_STEP, 0.0)
					else:
						_zoom_target = clampf(_zoom_target + d * 0.07, -0.15, 0.45)
				return true
			MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT:
				# some systems turn Shift+wheel into a horizontal wheel
				if mb.pressed and _held and _hold == Hold.CARRY:
					var dh := 1.0 if mb.button_index == MOUSE_BUTTON_WHEEL_LEFT else -1.0
					rotate_held(0.0, dh * YAW_STEP)
				return true
		return false
	if event is InputEventKey:
		var k := event as InputEventKey
		if not k.pressed or k.echo:
			return k.keycode in [KEY_Q, KEY_E, KEY_R, KEY_SPACE, KEY_F, KEY_H, KEY_1, KEY_2, KEY_3, KEY_4]
		match k.keycode:
			KEY_R:
				if _held:
					reset_held_orientation()
				else:
					_look = Vector2.ZERO
					_zoom_target = 0.0
				return true
			KEY_SPACE:
				if _held and _hold == Hold.CARRY:
					_finish_hold("throw")
				return true
			KEY_F:
				fp.ignite()
				return true
			KEY_1, KEY_2, KEY_3, KEY_4:
				fp.set_time_index(k.keycode - KEY_1)
				return true
			KEY_H:
				hints_visible = not hints_visible
				return true
			KEY_Q, KEY_E:
				return true # handled by polling (continuous rotation)
	return false


func _left_press(shift: bool) -> void:
	if _held:
		# "sticky" grab: this click puts the log down
		if _hold == Hold.CARRY:
			_begin_setdown()
		return
	_update_hover()
	if _hover_bag:
		var b: RigidBody3D = fp.take_log_from_bag("kindling" if shift else "")
		begin_hold(b, b.global_position, true)
		_sticky = true
		return
	if _hover_log:
		begin_hold(_hover_log, _hover_point, false)
		_press_ms = Time.get_ticks_msec()
		_sticky = false


func _left_release() -> void:
	if _held == null or _hold != Hold.CARRY or _sticky:
		return
	if Time.get_ticks_msec() - _press_ms < CLICK_TIME * 1000.0:
		_sticky = true # short click: the log stays in hand
	else:
		_begin_setdown()


func _right_click_held() -> void:
	var g := _held.global_transform * _grab_local
	if fp.bag.is_near(g, 0.5):
		var b := _held
		cancel_hold()
		fp.return_log_to_bag(b)
	else:
		_finish_hold("drop")


# --- grab ---------------------------------------------------------------------

## Grabs a log at the point grab_world (world). from_bag: just out of the
## bag, it turns across the mouth while it reaches the cursor.
func begin_hold(b: RigidBody3D, grab_world: Vector3, from_bag := false) -> void:
	if _held:
		_finish_hold("drop")
	_set_hover(null, false)
	_held = b
	_hold = Hold.CARRY
	_sticky = false
	_grab_local = b.global_transform.affine_inverse() * grab_world
	_tgt_basis = b.global_basis.orthonormalized()
	_tgt_com = b.global_position
	_drag_point = grab_world
	_bias = Vector3.ZERO
	_bias_init = not from_bag
	_land_ok = false
	# grabbed from the pile: the "from above" landing would sit above the pile and the
	# target would jump through the logs resting on top. It stays still
	# until the cursor really moves (or a moment passes).
	_grab_still = not from_bag
	_grab_t = 0.0
	_grab_px = _pointer
	_saved = {"gravity": b.gravity_scale, "can_sleep": b.can_sleep, "freeze": b.freeze}
	b.freeze = false
	# in hand it moves fast between bars and andirons of 1.5-3 cm: continuous collision
	b.continuous_cd = true
	_ccd.erase(b)
	b.gravity_scale = 0.0
	b.can_sleep = false
	b.sleeping = false
	if from_bag:
		b.add_collision_exception_with(fp.bag.body)
		_pending_exc.erase(b)
		_grab_local = Vector3.ZERO
		_tgt_basis = stable_basis(b, _across_basis())
	if b.has_method("knock_ash"):
		b.call("knock_ash") # by moving it the ash falls and the embers are uncovered
	_hot = fp.is_hot(b)
	_set_layers(b, true)
	_set_log_highlight(b, true)
	if b.has_method("set_held"):
		b.call("set_held", true)
	fp.sfx.play("grate_tap" if _hot else "log_knock", -22.0, 0.2)


## Lets go of the log without touching its velocity (tests, removed log...).
func cancel_hold() -> void:
	if _held == null:
		return
	var b := _held
	_restore(b)
	_held = null
	_hold = Hold.NONE
	_marker.visible = false
	_tongs.visible = false


func _restore(b: RigidBody3D) -> void:
	if not is_instance_valid(b):
		return
	# continuous collision stays for the flight (throw, fall) and then switches off
	_ccd[b] = CCD_AFTER
	b.gravity_scale = float(_saved.get("gravity", 1.0))
	b.can_sleep = bool(_saved.get("can_sleep", true))
	_set_layers(b, false)
	if b.has_method("set_held"):
		b.call("set_held", false)
	if b != _hover_log:
		_set_log_highlight(b, false)
	if b.get_collision_exceptions().size() > 0 and not _pending_exc.has(b):
		_pending_exc.append(b)


## mode: "gentle" (after the descent), "drop" (let it fall), "throw".
func _finish_hold(mode: String) -> void:
	var b := _held
	if b == null:
		return
	_restore(b)
	_held = null
	_hold = Hold.NONE
	_marker.visible = false
	_tongs.visible = false
	if not is_instance_valid(b):
		return
	match mode:
		"gentle":
			b.linear_velocity = b.linear_velocity * 0.12 + Vector3(0, -0.02, 0)
			b.angular_velocity *= 0.1
		"drop":
			b.linear_velocity *= 0.3
			b.angular_velocity *= 0.3
		"throw":
			var f := -cam.global_basis.z if cam else Vector3.FORWARD
			f.y = 0.0
			f = f.normalized()
			b.linear_velocity = f * 1.3 + Vector3(0, 1.1, 0)
			b.angular_velocity = b.global_basis.y * randf_range(-3.0, 3.0)
			fp.sfx.play("bag_rustle", -24.0, 0.2)
	b.sleeping = false


func _begin_setdown() -> void:
	if not _land_ok:
		_finish_hold("drop")
		return
	_hold = Hold.SETDOWN
	_sd_t = 0.0
	_sd_from = _tgt_com
	_sd_to = _land_com + Vector3(0, 0.002, 0)


func rotate_held(yaw: float, pitch: float) -> void:
	if _held == null:
		return
	if yaw != 0.0:
		_tgt_basis = (Basis(Vector3.UP, yaw) * _tgt_basis).orthonormalized()
	if pitch != 0.0:
		var ax := _tgt_basis.x
		var flat := Vector3(ax.x, 0.0, ax.z)
		if flat.length() < 0.05:
			flat = cam.global_basis.x if cam else Vector3.RIGHT
			flat.y = 0.0
		var axis := Vector3.UP.cross(flat.normalized()).normalized()
		var nb := (Basis(axis, pitch) * _tgt_basis).orthonormalized()
		if asin(clampf(absf(nb.x.normalized().y), 0.0, 1.0)) <= MAX_TILT:
			_tgt_basis = nb


## R: horizontal again and across the mouth (without turning it by 180°).
func reset_held_orientation() -> void:
	if _held == null:
		return
	var across := _across_basis().x
	if _tgt_basis.x.dot(across) < 0.0:
		across = -across
	var y := _tgt_basis.y
	y = y - across * y.dot(across)
	if y.length() < 0.2 or y.normalized().y < 0.0:
		y = Vector3.UP
	y = y.normalized()
	_tgt_basis = Basis(across, y, across.cross(y)).orthonormalized()


func _across_basis() -> Basis:
	var x := fp.global_basis.x.normalized()
	x.y = 0.0
	x = x.normalized()
	return Basis(x, Vector3.UP, x.cross(Vector3.UP))


## Among the rotations around the long axis, the most stable one (lowest center
## of mass): a half log comes out of the bag with the flat face down.
func stable_basis(b: RigidBody3D, base: Basis) -> Basis:
	var pts := _body_points(b)
	if pts.is_empty():
		return base
	var best := base
	var best_h := INF
	for k in 16:
		var cand := base * Basis(Vector3.RIGHT, TAU * k / 16.0)
		var low := INF
		for p in pts:
			low = minf(low, (cand * p).y)
		var h := -low
		if h < best_h - 0.0005:
			best_h = h
			best = cand
	return best


# --- cycle -----------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	_check_exceptions()
	_update_ccd(delta)
	if _held:
		if not is_instance_valid(_held) or _held.is_queued_for_deletion():
			_held = null
			_hold = Hold.NONE
			_marker.visible = false
			_tongs.visible = false
			return
		if active:
			var spin := 0.0
			if Input.is_key_pressed(KEY_Q):
				spin -= 1.0
			if Input.is_key_pressed(KEY_E):
				spin += 1.0
			if spin != 0.0 and _hold == Hold.CARRY:
				rotate_held(spin * QE_SPEED * delta, 0.0)
		match _hold:
			Hold.CARRY:
				_carry(delta)
			Hold.SETDOWN:
				_setdown(delta)
	elif active and _pointer_valid and cam:
		_update_hover()


func _update_ccd(delta: float) -> void:
	if _ccd.is_empty():
		return
	for b in _ccd.keys():
		if not is_instance_valid(b):
			_ccd.erase(b)
			continue
		var rb := b as RigidBody3D
		var left: float = float(_ccd[b]) - delta
		if rb == _held:
			_ccd.erase(b)
		elif left <= 0.0 or rb.sleeping:
			rb.continuous_cd = false
			_ccd.erase(b)
		else:
			_ccd[b] = left


func _carry(delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	if _grab_still:
		_grab_t += delta
		if _grab_t > GRAB_STILL_T or _pointer.distance_to(_grab_px) > GRAB_STILL_PX:
			_grab_still = false
			_land_ok = false
		else:
			_steer(delta)
			return
	if active and _pointer_valid and cam:
		_drag_from_pointer()
	# the landing is recomputed only if the point or the orientation change (or
	# every now and then, because the other logs may move)
	_land_age += delta
	if not _land_ok or _land_age > 0.15 or _drag_point.distance_squared_to(_land_pt) > 1e-6 \
			or not _tgt_basis.is_equal_approx(_land_basis):
		var land := find_landing(_held, _tgt_basis, _drag_point, _grab_local)
		_land_age = 0.0
		_land_pt = _drag_point
		_land_basis = _tgt_basis
		if land.ok:
			_land_com = land.com
			_land_ok = true
	var hover := (_land_com + Vector3(0, HOVER_CLEAR, 0)) if _land_ok else _tgt_com
	_half_x = _half_extent_x(_held, _tgt_basis)
	var goal := route(_held.global_position, hover)
	var next := _tgt_com.lerp(goal, 1.0 - exp(-delta * TARGET_RATE))
	# in contact with other wood the target advances slowly: the log slides
	# out of the pile pushing the neighbors, instead of throwing them off
	if _touching_wood(_held):
		next = _tgt_com.move_toward(next, PILE_SPEED * delta)
	_tgt_com = next
	_steer(delta)
	carry_us = lerpf(carry_us, float(Time.get_ticks_usec() - t0), 0.1)


func _setdown(delta: float) -> void:
	_sd_t += delta / SETDOWN_TIME
	var k := smoothstep(0.0, 1.0, minf(_sd_t, 1.0))
	_tgt_com = _sd_from.lerp(_sd_to, k)
	_steer(delta)
	var pos := _held.global_position
	var blocked := _sd_t > 0.5 and pos.y > _tgt_com.y + 0.012
	var arrived := _sd_t >= 1.0 and pos.distance_to(_sd_to) < 0.006
	if blocked or arrived or _sd_t >= 1.35:
		_finish_hold("gentle")
		fp.sfx.play("log_knock", -20.0, 0.2)


func _touching_wood(b: RigidBody3D) -> bool:
	if not b.contact_monitor:
		return false
	for o in b.get_colliding_bodies():
		if o is RigidBody3D and (o as Node).is_in_group("firewood"):
			return true
	return false


## Drives with a limited force (no teleport and no imposed velocity):
## the log in hand follows the target but pushes the others with a
## finite force (~2 times its weight), so it moves them without throwing them.
func _steer(delta: float) -> void:
	var b := _held
	var err := _tgt_com - b.global_position
	var vmax := V_MAX
	if HearthBuilder.in_firebox(fp.to_local(b.global_position), 0.05) 			or HearthBuilder.in_firebox(fp.to_local(_tgt_com), 0.05):
		vmax = V_MAX_BOX
	var dt := maxf(delta, 1.0 / 240.0)
	var dv := (err * K_LIN).limit_length(vmax) - b.linear_velocity
	var fmax := b.mass * 9.8 * 2.0 + 10.0
	b.apply_central_force((dv * b.mass / dt).limit_length(fmax))
	var q_cur := b.global_basis.orthonormalized().get_rotation_quaternion()
	var q_t := _tgt_basis.get_rotation_quaternion()
	var dq := q_t * q_cur.inverse()
	if dq.w < 0.0:
		dq = -dq
	var ang := 2.0 * acos(clampf(dq.w, -1.0, 1.0))
	var w := Vector3.ZERO
	if ang > 0.0005:
		w = Vector3(dq.x, dq.y, dq.z).normalized() * ang * K_ROT
	w = w.limit_length(W_MAX)
	# torque to reach w in one step, with a cap (a lever of ~15 cm
	# with the same maximum force): when turning it does not slap the neighbors
	var st := PhysicsServer3D.body_get_direct_state(b.get_rid())
	if st != null:
		var inv_i := st.inverse_inertia_tensor
		var dw := w - b.angular_velocity
		var torque := Vector3.ZERO
		if absf(inv_i.determinant()) > 1e-12:
			torque = inv_i.inverse() * (dw / dt)
		b.apply_torque(torque.limit_length(fmax * 0.15))
	else:
		b.angular_velocity = w
	b.sleeping = false


## Where the log in hand goes: the point indicated by the cursor on the scene
## (grate, bottom, slab, other logs; the one in hand excluded). The grabbed
## point of the log goes above that point, floating 4 cm above where it would land:
## the cursor indicates the arrival place and the halo confirms it. Right after the grab,
## the ray passes where the log was and would hit the bottom behind it:
## the initial offset is kept (no jump) and is reabsorbed by moving the mouse.
func _drag_from_pointer() -> void:
	var ro := cam.project_ray_origin(_pointer)
	var rd := cam.project_ray_normal(_pointer)
	var space := _held.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(ro, ro + rd * RAY_LEN, MASK_SOLID)
	q.exclude = [_held.get_rid()]
	var hit := space.intersect_ray(q)
	var p: Vector3
	if hit.is_empty():
		# nothing under the cursor: same distance as before along the ray
		p = ro + rd * ro.distance_to(_drag_point)
	else:
		p = hit.position
	if _bias_init:
		_bias_init = false
		_bias = _drag_point - p
		_bias.y = 0.0
	_drag_point = clamp_to_region(p + _bias)


## Path of the log in hand: in a straight line it would get stuck against the
## pillars or the edge of the grate while passing between inside and outside the hearth.
## So it goes by stages: out in the room, in front of the mouth, above the
## arrival point, and only there it descends. Returns the next target (world).
func route(cur: Vector3, goal: Vector3) -> Vector3:
	var lc := fp.to_local(cur)
	var lg := fp.to_local(goal)
	var in_c := HearthBuilder.in_firebox(lc, 0.0)
	var in_g := HearthBuilder.in_firebox(lg, 0.0)
	var mouth_z := HearthBuilder.FRONT_Z + 0.24
	# the whole log counts, not just the center: the ends of a long log
	# must pass the mouth without catching andirons and jambs
	var lim := maxf(HearthBuilder.OPEN_HALF - maxf(0.16, _half_x + 0.04), 0.0)
	if in_g and not in_c:
		var y := maxf(lc.y, lg.y + 0.07)
		var beside := absf(lc.x) + _half_x > HearthBuilder.OPEN_HALF + 0.04 and lc.z < HearthBuilder.FRONT_Z + 0.18
		if beside:
			return fp.to_global(Vector3(lc.x, y, mouth_z)) # first out, into the room
		var wx := clampf(lg.x, -lim, lim)
		if absf(lc.x - wx) > 0.1 and lc.z > HearthBuilder.FRONT_Z - 0.02:
			return fp.to_global(Vector3(wx, y, maxf(lc.z, mouth_z - 0.1))) # in front of the mouth
		return fp.to_global(Vector3(lg.x, y, lg.z)) # above the arrival (beyond the edge of the grate)
	if in_c and not in_g:
		var y := maxf(maxf(lc.y, lg.y), HearthBuilder.GRATE_TOP + 0.16)
		if lc.y < y - 0.03:
			return fp.to_global(Vector3(lc.x, y, lc.z)) # first up, above the others
		if lc.z < HearthBuilder.FRONT_Z + 0.08:
			return fp.to_global(Vector3(clampf(lc.x, -lim, lim), y, mouth_z)) # then out of the mouth
		return goal
	# out -> out: if it passes in front of the pillars staying too close, it moves aside
	if lc.z < HearthBuilder.FRONT_Z + 0.18 and lg.z < HearthBuilder.FRONT_Z + 0.18 \
			and signf(lc.x) != signf(lg.x) and absf(lc.x) > 0.3:
		return fp.to_global(Vector3(lc.x, maxf(lc.y, lg.y), mouth_z))
	return goal


## The grabbed point stays in the fireplace zone: inside the hearth, on the
## slab in front, or near the bag.
func clamp_to_region(world: Vector3) -> Vector3:
	var lp := fp.to_local(world)
	var a := lp
	a.z = clampf(a.z, HearthBuilder.BACK_Z + 0.05, HearthBuilder.FRONT_Z)
	var hw := HearthBuilder.half_width_at(a.z) - 0.05
	a.x = clampf(a.x, -hw, hw)
	var b := lp
	b.x = clampf(b.x, -1.35, 1.0)
	b.z = clampf(b.z, HearthBuilder.FRONT_Z + 0.03, 1.5)
	var da := Vector2(a.x - lp.x, a.z - lp.z).length()
	var db := Vector2(b.x - lp.x, b.z - lp.z).length()
	return fp.to_global(a if da <= db else b)


## Where the log lowered from above would stop, with orientation "basis" and
## grabbed point (grab_local) above "point": tries free starts from above and
## lowers its shape until the first contact. -> {ok, com}
func find_landing(b: RigidBody3D, basis: Basis, point: Vector3, grab_local: Vector3) -> Dictionary:
	var shapes := _body_shapes(b)
	if shapes.is_empty():
		return {"ok": false}
	var space := b.get_world_3d().direct_space_state
	var com := point - basis * grab_local
	var base_y := fp.global_position.y
	var q := _q
	q.collision_mask = MASK_SOLID
	q.exclude = [b.get_rid()]
	q.margin = 0.0
	for h in START_HEIGHTS:
		var start := Vector3(com.x, base_y + h, com.z)
		var free := true
		for s in shapes:
			q.shape = s[0]
			q.transform = Transform3D(basis, start) * (s[1] as Transform3D)
			q.motion = Vector3.ZERO
			if not space.intersect_shape(q, 1).is_empty():
				free = false
				break
		if not free:
			continue
		var motion := Vector3(0, -(h + 0.3), 0)
		var safe := 1.0
		for s in shapes:
			q.shape = s[0]
			q.transform = Transform3D(basis, start) * (s[1] as Transform3D)
			q.motion = motion
			var r := space.cast_motion(q)
			if r.size() >= 1:
				safe = minf(safe, r[0])
		return {"ok": true, "com": start + motion * safe}
	return {"ok": false}


func _body_shapes(b: RigidBody3D) -> Array:
	var out := []
	for c in b.get_children():
		var cs := c as CollisionShape3D
		if cs and cs.shape and not cs.disabled:
			out.append([cs.shape, cs.transform])
	return out


## Half extent of the body (with orientation basis) along the fireplace x.
func _half_extent_x(b: RigidBody3D, basis: Basis) -> float:
	var ax := fp.global_basis.x.normalized()
	var h := 0.0
	for p in _body_points(b):
		h = maxf(h, absf((basis * p).dot(ax)))
	return h if h > 0.0 else 0.1


## Points of the collision shape in the body's system (for the extents).
func _body_points(b: RigidBody3D) -> PackedVector3Array:
	var out := PackedVector3Array()
	for s in _body_shapes(b):
		var shape: Shape3D = s[0]
		var xf: Transform3D = s[1]
		var key := shape.get_instance_id()
		var pts: PackedVector3Array
		if _shape_pts.has(key):
			pts = _shape_pts[key]
		else:
			if shape is ConvexPolygonShape3D:
				pts = (shape as ConvexPolygonShape3D).points
			else:
				var m := shape.get_debug_mesh()
				var aabb := m.get_aabb() if m else AABB(Vector3(-0.1, -0.05, -0.05), Vector3(0.2, 0.1, 0.1))
				for i in 8:
					pts.append(aabb.get_endpoint(i))
			if _shape_pts.size() > 256:
				_shape_pts.clear()
			_shape_pts[key] = pts
		for p in pts:
			out.append(xf * p)
	return out


func _check_exceptions() -> void:
	if _pending_exc.is_empty():
		return
	for i in range(_pending_exc.size() - 1, -1, -1):
		var b := _pending_exc[i]
		if not is_instance_valid(b) or b == _held:
			_pending_exc.remove_at(i)
			continue
		# the exception with the bag drops as soon as the log has completely left it
		var q := PhysicsShapeQueryParameters3D.new()
		q.collision_mask = 1
		var touching := false
		for s in _body_shapes(b):
			q.shape = s[0]
			q.transform = b.global_transform * (s[1] as Transform3D)
			for hit in b.get_world_3d().direct_space_state.intersect_shape(q, 4):
				if hit.collider == fp.bag.body:
					touching = true
		if not touching:
			for e in b.get_collision_exceptions():
				b.remove_collision_exception_with(e)
			_pending_exc.remove_at(i)


# --- under the cursor ------------------------------------------------------------

func _update_hover() -> void:
	if cam == null:
		return
	var space := cam.get_world_3d().direct_space_state
	var ro := cam.project_ray_origin(_pointer)
	var rd := cam.project_ray_normal(_pointer)
	var q := PhysicsRayQueryParameters3D.create(ro, ro + rd * RAY_LEN, MASK_BODIES)
	var hit := space.intersect_ray(q)
	var lg: RigidBody3D = null
	var body_dist := INF
	if not hit.is_empty():
		body_dist = ro.distance_to(hit.position)
		var rb := hit.collider as RigidBody3D
		if rb and rb.is_in_group("firewood"):
			lg = rb
			_hover_point = hit.position
	var on_bag := false
	if lg == null:
		var qa := PhysicsRayQueryParameters3D.create(ro, ro + rd * RAY_LEN, 32)
		qa.collide_with_areas = true
		qa.collide_with_bodies = false
		qa.exclude = [fp.hearth_area.get_rid(), fp.chair_area.get_rid()]
		var ha := space.intersect_ray(qa)
		if not ha.is_empty() and ha.collider == fp.bag.area and ro.distance_to(ha.position) <= body_dist + 0.05:
			on_bag = true
	_set_hover(lg, on_bag)


func _set_hover(lg: RigidBody3D, on_bag: bool) -> void:
	if lg != _hover_log:
		if is_instance_valid(_hover_log) and _hover_log != _held:
			_set_log_highlight(_hover_log, false)
		_hover_log = lg
		if lg:
			_set_log_highlight(lg, true)
	if on_bag != _hover_bag:
		_hover_bag = on_bag
		fp.bag.set_hover(on_bag)


func _set_log_highlight(b: RigidBody3D, on: bool) -> void:
	if not is_instance_valid(b):
		return
	if b.has_method("set_highlight"):
		b.call("set_highlight", on)
		return
	# fallback for logs without a dedicated shader: overlaid hot edge
	for c in b.find_children("*", "GeometryInstance3D", true, false):
		(c as GeometryInstance3D).material_overlay = _overlay if on else null


## The log in hand leaves visual layer 1: the landing halo does not
## dirty it (the decal acts only on the others).
func _set_layers(b: RigidBody3D, held: bool) -> void:
	for c in b.find_children("*", "VisualInstance3D", true, false):
		var vi := c as VisualInstance3D
		if held:
			if not _layers.has(vi.get_instance_id()):
				_layers[vi.get_instance_id()] = vi.layers
			vi.layers = HELD_LAYER
		else:
			vi.layers = int(_layers.get(vi.get_instance_id(), 1))
			_layers.erase(vi.get_instance_id())
	if not held:
		_layers.clear()


# --- poker ------------------------------------------------------------------

func _poke_at_pointer() -> void:
	if cam == null or _held:
		return
	var space := cam.get_world_3d().direct_space_state
	var ro := cam.project_ray_origin(_pointer)
	var rd := cam.project_ray_normal(_pointer)
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(ro, ro + rd * RAY_LEN, MASK_BODIES))
	if hit.is_empty():
		return
	poke(hit.position, rd, hit.collider as Node)


## Poker stroke at the point (world) along dir. On logs an impulse at the
## point; on the hearth bottom it stirs the embers.
func poke(point: Vector3, dir: Vector3, target: Node = null) -> void:
	_poke_point = point
	_poke_dir = dir.normalized()
	_poke_t = 0.0
	var push := Vector3(dir.x, 0.0, dir.z).normalized() * 0.85 + Vector3(0, 0.35, 0)
	var rb := target as RigidBody3D
	if rb and rb.is_in_group("firewood"):
		rb.sleeping = false
		rb.apply_impulse(push.normalized() * rb.mass * 0.4, point - rb.global_position)
		if rb.has_method("knock_ash"):
			rb.call("knock_ash")
		fp.sfx.play("grate_tap", -14.0, 0.2) # poker iron on the log
	else:
		fp.sfx.play("grate_tap", -16.0, 0.2)
	var lp := fp.to_local(point)
	if HearthBuilder.in_firebox(lp, 0.0) and lp.y < HearthBuilder.FLOOR_Y + 0.25:
		if fp.ember_bed and fp.ember_bed.has_method("stir"):
			var bed_pt := fp.to_global(Vector3(lp.x, HearthBuilder.FLOOR_Y, lp.z))
			fp.ember_bed.call("stir", bed_pt, 0.08)


# --- visuals: view, halo, tongs, poker, label --------------------------

func _process(delta: float) -> void:
	if active and cam:
		_update_camera(delta)
	_update_marker()
	_update_tongs()
	_update_poker(delta)
	_update_tip()
	if _held:
		_layer_t += delta
		if _layer_t > 0.5:
			_layer_t = 0.0
			_set_layers(_held, true) # meshes rebuilt by erosion
	if active:
		var shape := Input.CURSOR_ARROW
		if _held:
			shape = Input.CURSOR_DRAG
		elif _hover_log or _hover_bag:
			shape = Input.CURSOR_POINTING_HAND
		Input.set_default_cursor_shape(shape)


func _update_camera(delta: float) -> void:
	# the gaze follows the cursor a little near the screen edges
	var vs := fp.get_viewport().get_visible_rect().size
	var edge := Vector2.ZERO
	# only right on the edge, and never while aiming or holding something: the bag
	# is on the left and the view must not slide away under the cursor
	var aiming := _held != null or _hover_bag or _hover_log != null
	if not aiming and _pointer_valid and vs.x > 0.0 and Rect2(Vector2.ZERO, vs).has_point(_pointer):
		var n := (_pointer / vs) * 2.0 - Vector2.ONE
		edge.x = -signf(n.x) * smoothstep(0.93, 1.0, absf(n.x)) * 0.12
		edge.y = -signf(n.y) * smoothstep(0.93, 1.0, absf(n.y)) * 0.06
	_look_s = _look_s.lerp(_look + edge, 1.0 - exp(-delta * 5.0))
	_zoom = lerpf(_zoom, _zoom_target, 1.0 - exp(-delta * 8.0))
	var basis := Basis(Vector3.UP, _look_s.x) * _base_xf.basis
	basis = basis * Basis(Vector3.RIGHT, _look_s.y)
	var origin := _base_xf.origin - basis.z * _zoom
	cam.global_transform = Transform3D(basis.orthonormalized(), origin)


func _update_marker() -> void:
	if _held == null or _hold != Hold.CARRY or not _land_ok:
		_marker.visible = false
		return
	var pts := _body_points(_held)
	if pts.is_empty():
		_marker.visible = false
		return
	var x := _tgt_basis.x
	x.y = 0.0
	if x.length() < 0.05:
		x = _tgt_basis.y
		x.y = 0.0
	x = x.normalized()
	var mb := Basis(x, Vector3.UP, x.cross(Vector3.UP))
	var inv := mb.inverse()
	var lo := Vector3(INF, INF, INF)
	var hi := -lo
	for p in pts:
		var w := inv * (_tgt_basis * p)
		lo = lo.min(w)
		hi = hi.max(w)
	var c := mb * ((lo + hi) * 0.5)
	var size := hi - lo
	_marker.global_transform = Transform3D(mb, Vector3(_land_com.x + c.x, _land_com.y + lo.y + 0.06, _land_com.z + c.z))
	_marker.size = Vector3(size.x * 1.25 + 0.04, 0.3, size.z * 1.6 + 0.04)
	_marker.visible = true


func _update_tongs() -> void:
	if _held == null or not _hot or cam == null:
		_tongs.visible = false
		return
	var tip := _held.global_transform * _grab_local
	var back := (_hand_point() - tip).normalized()
	var side := Vector3.UP.cross(back).normalized()
	var up := back.cross(side).normalized()
	_tongs.global_transform = Transform3D(Basis(side, up, back), tip)
	_tongs.visible = true


## Where the hand is: bottom right of the view, a bit forward.
func _hand_point() -> Vector3:
	if cam == null:
		return _poke_point + Vector3(0, 0.5, 0.5)
	var b := cam.global_basis
	return cam.global_position + b.x * 0.3 - b.y * 0.32 - b.z * 0.15


func _update_poker(delta: float) -> void:
	if _poke_t >= 1.0:
		_poker.visible = false
		return
	_poke_t = minf(_poke_t + delta / 0.42, 1.0)
	# fast forward, slower backward
	var reach := smoothstep(0.0, 0.3, _poke_t) * (1.0 - smoothstep(0.35, 1.0, _poke_t))
	var back := (_hand_point() - _poke_point).normalized()
	var side := Vector3.UP.cross(back).normalized()
	if side.length() < 0.1:
		side = Vector3.RIGHT
	var up := back.cross(side).normalized()
	var tip := _poke_point + back * (0.22 * (1.0 - reach) + 0.005)
	_poker.global_transform = Transform3D(Basis(side, up, back), tip)
	_poker.visible = true


func _update_tip() -> void:
	if not active:
		_tip.visible = false
		return
	var text := ""
	if _held:
		text = fp.describe_log(_held)
		if _hot:
			text += "\n" + tr("(with the tongs)")
		text += "\n" + tr("Click: put down · Right: let go / into the bag · Space: throw")
	elif _hover_log:
		text = fp.describe_log(_hover_log) + "\n" + tr("Drag to move it · Alt+click: poke")
	elif _hover_bag:
		text = tr("Firewood bag") + "\n" + tr("Click: take a log · Shift+click: kindling")
	if text == "":
		_tip.visible = false
		return
	_tip_label.text = text
	_tip.visible = true
	_tip.reset_size()
	var vs := fp.get_viewport().get_visible_rect().size
	var pos := _pointer + Vector2(20, 18)
	pos.x = minf(pos.x, vs.x - _tip.size.x - 8.0)
	pos.y = minf(pos.y, vs.y - _tip.size.y - 8.0)
	_tip.position = pos


func _make_marker() -> void:
	# landing halo: a soft shadow and a thread of warm light on the edge,
	# so it reads also on the dark iron and ash
	_marker = Decal.new()
	_marker.name = "LandingMarker"
	var g := Gradient.new()
	g.set_color(0, Color(0, 0, 0, 0.7))
	g.set_color(1, Color(0, 0, 0, 0.0))
	g.add_point(0.6, Color(0, 0, 0, 0.45))
	g.add_point(0.82, Color(0, 0, 0, 0.3))
	_marker.texture_albedo = _radial(g)
	var ge := Gradient.new()
	ge.set_color(0, Color(0, 0, 0))
	ge.set_color(1, Color(0, 0, 0))
	ge.add_point(0.62, Color(0, 0, 0))
	ge.add_point(0.8, Color(0.85, 0.7, 0.5))
	ge.add_point(0.94, Color(0, 0, 0))
	_marker.texture_emission = _radial(ge)
	_marker.emission_energy = 0.3
	_marker.modulate = Color(1, 1, 1, 0.9)
	_marker.upper_fade = 0.25
	_marker.lower_fade = 0.35
	_marker.cull_mask = 0xFFFFF & ~HELD_LAYER
	_marker.visible = false
	fp.add_child(_marker)


static func _radial(g: Gradient) -> GradientTexture2D:
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = 128
	tex.height = 128
	return tex


func _make_tongs() -> void:
	# fireplace tongs: two hinged arms, tips that squeeze at the "origin",
	# handles toward +Z (toward whoever looks)
	_tongs = Node3D.new()
	_tongs.name = "Tongs"
	for s in [-1.0, 1.0]:
		var arm := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.007, 0.012, 0.5)
		arm.mesh = bm
		arm.material_override = _iron
		var spread: float = 0.05 * s
		arm.transform = Transform3D(Basis(Vector3.UP, -spread * 0.5), Vector3(s * 0.016, 0.0, 0.25))
		_tongs.add_child(arm)
		var pad := MeshInstance3D.new()
		var pm := BoxMesh.new()
		pm.size = Vector3(0.006, 0.03, 0.028)
		pad.mesh = pm
		pad.material_override = _iron
		pad.position = Vector3(s * 0.01, 0.0, 0.01)
		_tongs.add_child(pad)
	var pin := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.008
	cm.bottom_radius = 0.008
	cm.height = 0.05
	pin.mesh = cm
	pin.material_override = _iron
	pin.position = Vector3(0, 0, 0.3)
	pin.rotation = Vector3(0, 0, PI * 0.5)
	_tongs.add_child(pin)
	_tongs.visible = false
	fp.add_child(_tongs)
	_tongs.top_level = true


func _make_poker() -> void:
	_poker = Node3D.new()
	_poker.name = "Poker"
	var rod := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.0065
	cm.bottom_radius = 0.0065
	cm.height = 0.7
	cm.radial_segments = 8
	rod.mesh = cm
	rod.material_override = _iron
	rod.transform = Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 0, 0.35))
	_poker.add_child(rod)
	var hook := MeshInstance3D.new()
	var hm := CylinderMesh.new()
	hm.top_radius = 0.005
	hm.bottom_radius = 0.006
	hm.height = 0.07
	hm.radial_segments = 8
	hook.mesh = hm
	hook.material_override = _iron
	hook.transform = Transform3D(Basis(Vector3.RIGHT, 0.5), Vector3(0, 0.028, 0.02))
	_poker.add_child(hook)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.018
	tm.outer_radius = 0.026
	ring.mesh = tm
	ring.material_override = _iron
	ring.transform = Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 0, 0.72))
	_poker.add_child(ring)
	_poker.visible = false
	fp.add_child(_poker)
	_poker.top_level = true


func _make_ui() -> void:
	_ui = CanvasLayer.new()
	_ui.name = "StationUI"
	_ui.layer = 6
	_ui.visible = false
	add_child(_ui)
	_tip = PanelContainer.new()
	_tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.05, 0.04, 0.82)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	sb.border_color = Color(0.85, 0.55, 0.25, 0.35)
	sb.set_border_width_all(1)
	_tip.add_theme_stylebox_override("panel", sb)
	_tip_label = Label.new()
	_tip_label.add_theme_font_size_override("font_size", 15)
	_tip_label.add_theme_color_override("font_color", Color(0.97, 0.92, 0.84))
	_tip_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tip.add_child(_tip_label)
	_tip.visible = false
	_ui.add_child(_tip)


const OVERLAY_CODE := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled;
uniform vec3 color : source_color = vec3(1.0, 0.62, 0.3);
void fragment() {
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.2);
	ALBEDO = color * (0.05 + 0.5 * rim);
}
"""
