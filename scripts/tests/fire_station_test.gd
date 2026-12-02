extends Node3D
## Test of the fireplace station (module D2), from a window:
##   godot --path . res://scenes/tests/fire_station_test.tscn -- --shots=<dir> [--standin] [--time-scale=30]
## Sets up the fireplace as in the cabin (world (-4, 0, 3), rotated +90° on Y),
## puts the camera at the FIRE view, takes 4 logs from the bag and places them
## (two parallel, a kindling stick, one crossed on top), then tests the grab with
## synthetic mouse events (hover, click, drag, turn with the
## wheel, release), the click-grab from the bag, the poker, lights and
## speeds up. Measures interpenetrations and jitter, saves the screenshots.

const FIREPLACE_SCENE := "res://scenes/fireplace.tscn"
const PLANKS_SHADER := preload("res://shaders/planks.gdshader")
const HearthBuilder := preload("res://scripts/fire/hearth_builder.gd")

var fp: Node3D
var cam: Camera3D
var shots := ""
var time_scale := 30.0
var _fail := 0


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots = a.trim_prefix("--shots=")
		elif a.begins_with("--time-scale="):
			time_scale = float(a.trim_prefix("--time-scale="))
	if shots != "":
		DirAccess.make_dir_recursive_absolute(shots)
	_build_room()
	fp = (load(FIREPLACE_SCENE) as PackedScene).instantiate()
	fp.name = "Fireplace"
	fp.transform = Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(-4.0, 0.0, 3.0))
	add_child(fp)
	cam = Camera3D.new()
	cam.fov = fp.get_view_fov()
	cam.near = 0.02
	add_child(cam)
	cam.make_current()
	cam.global_transform = fp.get_view_transform()
	if fp.fire_fx == null:
		# without fire effects: a test light inside the hearth
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.6, 0.3)
		l.light_energy = 0.9
		l.omni_range = 3.0
		l.shadow_enabled = true
		fp.add_child(l)
		l.position = Vector3(0.0, 0.62, 0.62)
	_run.call_deferred()


func _build_room() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.03, 0.025, 0.02)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.8, 0.68, 0.55)
	env.ambient_light_energy = 0.22
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.ssao_enabled = true
	env.ssao_radius = 0.25
	env.ssao_intensity = 1.4
	env.glow_enabled = true
	env.glow_intensity = 0.5
	env.glow_hdr_threshold = 1.0
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var floor_body := StaticBody3D.new()
	floor_body.collision_layer = 1
	var cs := CollisionShape3D.new()
	cs.shape = WorldBoundaryShape3D.new()
	floor_body.add_child(cs)
	add_child(floor_body)
	var floor_mat := ShaderMaterial.new()
	floor_mat.shader = PLANKS_SHADER
	floor_mat.set_shader_parameter("plank_width", 0.16)
	floor_mat.set_shader_parameter("light_color", Color(0.33, 0.27, 0.22))
	floor_mat.set_shader_parameter("dark_color", Color(0.21, 0.16, 0.12))
	floor_mat.set_shader_parameter("seed", 7.0)
	var fm := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(8, 8)
	fm.mesh = pm
	fm.material_override = floor_mat
	add_child(fm)
	var wall_mat := floor_mat.duplicate() as ShaderMaterial
	wall_mat.set_shader_parameter("plank_width", 0.14)
	wall_mat.set_shader_parameter("light_color", Color(0.5, 0.42, 0.34))
	wall_mat.set_shader_parameter("dark_color", Color(0.36, 0.28, 0.21))
	var wm := MeshInstance3D.new()
	var wp := PlaneMesh.new()
	wp.size = Vector2(2.6, 6.6)
	wm.mesh = wp
	wm.material_override = wall_mat
	# west wall at x = -4, face toward +x
	wm.transform = Transform3D(Basis(Vector3.BACK, -PI * 0.5), Vector3(-4.0, 1.3, 2.7))
	add_child(wm)
	var lamp := OmniLight3D.new()
	lamp.light_color = Color(1.0, 0.75, 0.5)
	lamp.light_energy = 0.5
	lamp.omni_range = 5.0
	lamp.position = Vector3(-1.0, 2.2, 3.5)
	add_child(lamp)


func _run() -> void:
	await _frames(20)
	if "--quick" in OS.get_cmdline_user_args():
		var q: RigidBody3D = fp.take_log_from_bag("")
		fp.place_log(q, Vector3(0.0, 0.4, 0.3), 0.0)
		await _frames(30)
		get_tree().quit()
		return
	fp.enter_station(cam)
	await _frames(10)
	await _shot("01_empty_view")
	var st: Node = fp.station

	# --- 4 logs from the bag, placed ---
	var t0 := Time.get_ticks_usec()
	# two parallel logs (front and back), three kindling sticks bridging, one crossed on top
	var a: RigidBody3D = fp.take_log_from_bag("round")
	fp.place_log(a, Vector3(0.0, 0.4, 0.17), 3.0)
	var b: RigidBody3D = fp.take_log_from_bag("half")
	fp.place_log(b, Vector3(0.02, 0.4, 0.42), -3.0)
	var kind: Array[RigidBody3D] = []
	for i in 3:
		var k: RigidBody3D = fp.take_log_from_bag("kindling")
		fp.place_log(k, Vector3(-0.07 + 0.07 * i, 0.5, 0.3), 90.0 + 8.0 * (i - 1))
		kind.append(k)
	var c: RigidBody3D = kind[1]
	var d: RigidBody3D = fp.take_log_from_bag("quarter")
	fp.place_log(d, Vector3(0.03, 0.6, 0.3), 12.0)
	print("[D2] grab+place 4 logs: %.1f ms" % ((Time.get_ticks_usec() - t0) / 1000.0))
	for l in fp.logs():
		print("[D2]  ", fp.describe_log(l), "  mass %.2f kg" % l.mass, "  pos ", _lp(l))
	await _settle_report("after placing", 3.0)
	await _shot("02_placed")

	# --- grab with the mouse: hover over the top log, drag, turn, release ---
	var top := _highest([a, b, c, d])
	print("[D2] grabbing: ", fp.describe_log(top))
	var p0 := _aim_at(top)
	_motion(p0)
	await _phys(3)
	await _frames(2)
	print("[D2] under the cursor: ", st._hover_log == top, "  label: ", st._tip_label.text.replace("\n", " | "))
	await _shot("03_hover")
	_button(MOUSE_BUTTON_LEFT, true, p0)
	await _phys(2)
	if st.held_log():
		top = st.held_log()
	print("[D2] grabbed: ", fp.describe_log(top) if top else "nothing")
	# where it should end up: on the left at the back of the grate, floating
	var target := fp.to_global(Vector3(-0.13, HearthBuilder.GRATE_TOP, 0.24))
	var p1 := cam.unproject_position(target)
	for i in 40:
		_motion(p0.lerp(p1, float(i + 1) / 40.0))
		await _phys(1)
		if i % 10 == 9:
			print("[D2]   dragging: pos ", _lp(top), "  target ", fp.to_local(st._tgt_com))
	await _phys(20)
	print("[D2] grab cost: %.0f µs per physics step" % st.carry_us)
	print("[D2] in hand: ", st.held_log() == top, "  halo: ", st._marker.visible, "  landing ", fp.to_local(st._land_com))
	await _shot("04_dragged")
	_button(MOUSE_BUTTON_WHEEL_UP, true, p1)
	_button(MOUSE_BUTTON_WHEEL_UP, true, p1)
	_button(MOUSE_BUTTON_WHEEL_UP, true, p1, true)
	await _phys(40)
	await _shot("05_rotated")
	_key(KEY_R) # horizontal again before placing it
	await _phys(30)
	_button(MOUSE_BUTTON_LEFT, false, p1)
	await _phys(40)
	print("[D2] released: in hand = ", st.held_log() != null, "  pos ", _lp(top))
	await _settle_report("after dragging", 2.5)
	await _shot("06_placed")

	# --- from the bag with a click (sticky grab), then place with another click ---
	var mouth: Vector3 = fp.bag.mouth_position() - Vector3(0, 0.12, 0)
	var pb := cam.unproject_position(mouth)
	_motion(pb)
	await _phys(3)
	print("[D2] bag under the cursor: ", st._hover_bag, "  label: ", st._tip_label.text.replace("\n", " | "))
	await _shot("07_bag_hover")
	_button(MOUSE_BUTTON_LEFT, true, pb)
	await _phys(1)
	_button(MOUSE_BUTTON_LEFT, false, pb)
	var bag_log: RigidBody3D = st.held_log()
	print("[D2] from the bag: ", bag_log != null)
	var t2 := fp.to_global(Vector3(0.1, 0.0, 0.47))
	t2.y = fp.to_global(Vector3(0, 0.38, 0)).y
	var p2 := cam.unproject_position(t2)
	for i in 30:
		_motion(pb.lerp(p2, float(i + 1) / 30.0))
		await _phys(1)
	for i in 6:
		await _phys(15)
		if bag_log:
			print("[D2]   from the bag: pos ", _lp(bag_log), "  target ", fp.to_local(st._tgt_com), "  landing ", fp.to_local(st._land_com))
	await _shot("08_from_bag")
	_button(MOUSE_BUTTON_LEFT, true, p2)
	await _phys(2)
	_button(MOUSE_BUTTON_LEFT, false, p2)
	await _settle_report("after the log from the bag", 2.5)
	await _shot("09_five_logs")

	# --- Shift+click on the bag: a kindling stick; right click near the bag: it goes back in ---
	var n_before: int = fp.logs().size()
	_motion(pb)
	await _phys(3)
	_button(MOUSE_BUTTON_LEFT, true, pb, true)
	await _phys(1)
	_button(MOUSE_BUTTON_LEFT, false, pb)
	var kl: RigidBody3D = st.held_log()
	print("[D2] kindling in hand: ", fp.describe_log(kl) if kl else "nothing")
	await _phys(20)
	_button(MOUSE_BUTTON_RIGHT, true, pb)
	_button(MOUSE_BUTTON_RIGHT, false, pb)
	await _phys(40)
	print("[D2] put back in the bag: ", fp.logs().size() == n_before, "  (logs %d)" % fp.logs().size())
	# --- Space: light throw of a log taken from the bag ---
	_button(MOUSE_BUTTON_LEFT, true, pb)
	await _phys(1)
	_button(MOUSE_BUTTON_LEFT, false, pb)
	var thrown: RigidBody3D = st.held_log()
	var t3 := fp.to_global(Vector3(-0.3, 0.0, 0.85))
	var p3 := cam.unproject_position(t3)
	for i in 20:
		_motion(pb.lerp(p3, float(i + 1) / 20.0))
		await _phys(1)
	await _phys(30)
	_key(KEY_SPACE)
	await _phys(5)
	print("[D2] thrown: v %.2f m/s" % (thrown.linear_velocity.length() if thrown else -1.0))
	await _settle_report("after the throw", 3.0)
	await _shot("09b_thrown")

	# --- poker ---
	var poke_target := _highest(fp.logs())
	var pp := _aim_at(poke_target)
	_motion(pp)
	await _phys(2)
	var before := poke_target.global_position
	_button(MOUSE_BUTTON_LEFT, true, pp, false, true)
	await _phys(6)
	await _shot("10_poker")
	_button(MOUSE_BUTTON_LEFT, false, pp)
	await _phys(60)
	print("[D2] poked: displacement %.1f cm" % (before.distance_to(poke_target.global_position) * 100.0))
	await _settle_report("after the poker", 2.0)

	# --- lighting and time ---
	_key(KEY_F)
	_key(KEY_2)
	_motion(Vector2(40, 40))
	for i in 5:
		await _wait(6.0)
		_fire_report()
		if i == 2:
			await _shot("11_fire_x3")
	# a burning log is picked up with the tongs
	var burning: RigidBody3D = null
	for l in fp.logs():
		if l.has_method("is_flaming") and l.call("is_flaming") and l.mass > 0.3:
			burning = l
	if burning:
		var pf := _aim_at(burning)
		_motion(pf)
		await _phys(3)
		_button(MOUSE_BUTTON_LEFT, true, pf)
		await _phys(2)
		print("[D2] with the tongs: ", st.held_log() == burning, " tongs visible: ", st._tongs.visible)
		for i in 20:
			_motion(pf + Vector2(-3.0 * i, -2.0 * i))
			await _phys(1)
		await _phys(20)
		await _shot("11b_tongs")
		_button(MOUSE_BUTTON_LEFT, false, pf + Vector2(-57, -38))
		await _phys(40)
	_key(KEY_4 if time_scale >= 30.0 else KEY_3)
	for i in 3:
		await _wait(6.0)
		_fire_report()
		await _shot("12_fire_fast_%d" % i)
	fp.exit_station()
	cam.global_transform = fp.get_seat_transform()
	await _frames(5)
	await _shot("13_from_chair")
	cam.global_transform = Transform3D(Basis.looking_at(Vector3(-3.6, 0.6, 3.0) - Vector3(-1.0, 1.65, 4.6)), Vector3(-1.0, 1.65, 4.6))
	await _frames(5)
	await _shot("14_room")
	print("[D2] END  problems: %d" % _fail)
	get_tree().quit()


# --- measurements ---

func _fire_report() -> void:
	print("[D2] ", fp.status_text())
	if fp.combustion and fp.combustion.has_method("debug_text"):
		print(fp.combustion.call("debug_text"))
	if fp.combustion and fp.combustion.has_method("log_lines"):
		print(fp.combustion.call("log_lines"))


## After "secs" s: residual velocities, jitter (displacement in the last second)
## and maximum interpenetration between pairs (contact points of collide_shape).
func _settle_report(label: String, secs: float) -> void:
	await _wait(secs - 1.0)
	var logs: Array = fp.logs()
	var pos0 := {}
	for l in logs:
		pos0[l] = l.global_position
	await _wait(1.0)
	var jitter := 0.0
	var vmax := 0.0
	var asleep := 0
	for l in logs:
		jitter = maxf(jitter, (l.global_position - pos0[l]).length())
		vmax = maxf(vmax, l.linear_velocity.length())
		if l.sleeping:
			asleep += 1
	var pen := _max_penetration(logs)
	var floating := 0
	for l in logs:
		if _support_gap(l) > 0.01:
			floating += 1
	print("[D2] %s: logs %d, still %d, jitter %.2f mm, v max %.3f m/s, max interpenetration %.1f mm, floating %d" \
			% [label, logs.size(), asleep, jitter * 1000.0, vmax, pen * 1000.0, floating])
	if jitter > 0.002 or pen > 0.004 or floating > 0:
		_fail += 1
		print("[D2]   WARNING: settling is not clean")


func _max_penetration(logs: Array) -> float:
	var space := get_world_3d().direct_space_state
	var worst := 0.0
	var who := ""
	for l in logs:
		for cs in l.get_children():
			if not (cs is CollisionShape3D):
				continue
			var q := PhysicsShapeQueryParameters3D.new()
			q.shape = cs.shape
			q.transform = l.global_transform * cs.transform
			q.collision_mask = 1 | 16
			q.exclude = [l.get_rid()]
			var pts := space.collide_shape(q, 32)
			for i in range(0, pts.size() - 1, 2):
				var dd: float = pts[i].distance_to(pts[i + 1])
				if dd > worst:
					worst = dd
					var other := ""
					for r in space.intersect_shape(q, 8):
						other += String(r.collider.name) + " "
					who = "%s @ %s with %s" % [fp.describe_log(l), str(fp.to_local(pts[i])), other]
	if worst > 0.003:
		print("[D2]   interpenetration: ", who)
	return worst


## 0 if the log rests on something (lowered by 1 cm it touches), otherwise 1.
func _support_gap(l: RigidBody3D) -> float:
	var space := get_world_3d().direct_space_state
	for cs in l.get_children():
		if not (cs is CollisionShape3D):
			continue
		var q := PhysicsShapeQueryParameters3D.new()
		q.shape = cs.shape
		q.transform = Transform3D(Basis.IDENTITY, Vector3(0, -0.01, 0)) * l.global_transform * cs.transform
		q.collision_mask = 1 | 16
		q.exclude = [l.get_rid()]
		if not space.intersect_shape(q, 1).is_empty():
			return 0.0
	return 1.0


## A screen point where the cursor ray really hits that log.
func _aim_at(l: RigidBody3D) -> Vector2:
	var space := get_world_3d().direct_space_state
	var up := Vector3.UP
	for k in [0.9, 0.6, 0.3, 0.0, -0.3]:
		for t in [0.0, 0.25, -0.25, 0.4, -0.4]:
			var axis: Vector3 = l.global_basis.x.normalized()
			var p: Vector3 = l.global_position + up * 0.04 * k + axis * 0.1 * t
			var sp := cam.unproject_position(p)
			var ro := cam.project_ray_origin(sp)
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(ro, ro + cam.project_ray_normal(sp) * 4.0, 1 | 16))
			if not hit.is_empty() and hit.collider == l:
				return sp
	return cam.unproject_position(l.global_position)


func _highest(logs: Array) -> RigidBody3D:
	var best: RigidBody3D = null
	for l in logs:
		if best == null or l.global_position.y > best.global_position.y:
			best = l
	return best


func _lp(l: Node3D) -> String:
	var p: Vector3 = fp.to_local(l.global_position)
	return "(%.3f, %.3f, %.3f)" % [p.x, p.y, p.z]


# --- synthetic events ---

var _last_motion := Vector2.ZERO


func _motion(p: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.relative = p - _last_motion
	_last_motion = p
	e.position = p
	e.global_position = p
	fp.station_input(e)


func _button(idx: MouseButton, pressed: bool, p: Vector2, shift := false, alt := false) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = idx
	e.pressed = pressed
	e.position = p
	e.global_position = p
	e.shift_pressed = shift
	e.alt_pressed = alt
	e.factor = 1.0
	fp.station_input(e)


func _key(k: Key) -> void:
	var e := InputEventKey.new()
	e.keycode = k
	e.pressed = true
	fp.station_input(e)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _phys(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _shot(shot_name: String) -> void:
	if shots == "":
		return
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var path := shots.path_join(shot_name + ".png")
	img.save_png(path)
	print("screenshot: ", path)
