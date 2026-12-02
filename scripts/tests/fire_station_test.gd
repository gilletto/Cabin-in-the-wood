extends Node3D
## Prova della postazione del camino (modulo D2), da finestra:
##   godot --path . res://scenes/tests/fire_station_test.tscn -- --shots=<dir> [--standin] [--tempo=30]
## Monta il camino come nella casetta (mondo (-4, 0, 3), ruotato di +90° su Y),
## mette la camera alla vista FUOCO, prende 4 ciocchi dalla sacca e li posa
## (due paralleli, un legnetto, uno incrociato sopra), poi prova la presa con
## eventi del mouse sintetici (passa sopra, clic, trascina, gira con la
## rotella, rilascia), la presa dalla sacca a clic, l'attizzatoio, accende e
## accelera. Misura compenetrazioni e tremolii, salva le schermate.

const FIREPLACE_SCENE := "res://scenes/fireplace.tscn"
const PLANKS_SHADER := preload("res://shaders/planks.gdshader")
const HearthBuilder := preload("res://scripts/fire/hearth_builder.gd")

var fp: Node3D
var cam: Camera3D
var shots := ""
var tempo := 30.0
var _fail := 0


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots = a.trim_prefix("--shots=")
		elif a.begins_with("--time-scale="):
			tempo = float(a.trim_prefix("--time-scale="))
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
		# senza effetti del fuoco: una luce di prova dentro il focolare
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
	# parete ovest a x = -4, faccia verso +x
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
	await _shot("01_vista_vuota")
	var st: Node = fp.station

	# --- 4 ciocchi dalla sacca, posati ---
	var t0 := Time.get_ticks_usec()
	# due ciocchi paralleli (fronte e fondo), tre legnetti a ponte, uno incrociato sopra
	var a: RigidBody3D = fp.take_log_from_bag("tondo")
	fp.place_log(a, Vector3(0.0, 0.4, 0.17), 3.0)
	var b: RigidBody3D = fp.take_log_from_bag("mezzo")
	fp.place_log(b, Vector3(0.02, 0.4, 0.42), -3.0)
	var kind: Array[RigidBody3D] = []
	for i in 3:
		var k: RigidBody3D = fp.take_log_from_bag("legnetto")
		fp.place_log(k, Vector3(-0.07 + 0.07 * i, 0.5, 0.3), 90.0 + 8.0 * (i - 1))
		kind.append(k)
	var c: RigidBody3D = kind[1]
	var d: RigidBody3D = fp.take_log_from_bag("quarto")
	fp.place_log(d, Vector3(0.03, 0.6, 0.3), 12.0)
	print("[D2] presa+posa 4 ciocchi: %.1f ms" % ((Time.get_ticks_usec() - t0) / 1000.0))
	for l in fp.logs():
		print("[D2]  ", fp.describe_log(l), "  massa %.2f kg" % l.mass, "  pos ", _lp(l))
	await _settle_report("dopo la posa", 3.0)
	await _shot("02_posati")

	# --- presa con il mouse: passa sopra il ciocco in cima, trascina, gira, rilascia ---
	var top := _highest([a, b, c, d])
	print("[D2] prendo: ", fp.describe_log(top))
	var p0 := _aim_at(top)
	_motion(p0)
	await _phys(3)
	await _frames(2)
	print("[D2] sotto il cursore: ", st._hover_log == top, "  etichetta: ", st._tip_label.text.replace("\n", " | "))
	await _shot("03_hover")
	_button(MOUSE_BUTTON_LEFT, true, p0)
	await _phys(2)
	if st.held_log():
		top = st.held_log()
	print("[D2] preso: ", fp.describe_log(top) if top else "niente")
	# dove dovrebbe finire: a sinistra sul fondo della griglia, a galla
	var target := fp.to_global(Vector3(-0.13, HearthBuilder.GRATE_TOP, 0.24))
	var p1 := cam.unproject_position(target)
	for i in 40:
		_motion(p0.lerp(p1, float(i + 1) / 40.0))
		await _phys(1)
		if i % 10 == 9:
			print("[D2]   trascino: pos ", _lp(top), "  bersaglio ", fp.to_local(st._tgt_com))
	await _phys(20)
	print("[D2] costo della presa: %.0f µs per passo di fisica" % st.carry_us)
	print("[D2] in mano: ", st.held_log() == top, "  alone: ", st._marker.visible, "  atterraggio ", fp.to_local(st._land_com))
	await _shot("04_trascinato")
	_button(MOUSE_BUTTON_WHEEL_UP, true, p1)
	_button(MOUSE_BUTTON_WHEEL_UP, true, p1)
	_button(MOUSE_BUTTON_WHEEL_UP, true, p1, true)
	await _phys(40)
	await _shot("05_ruotato")
	_key(KEY_R) # di nuovo orizzontale prima di posarlo
	await _phys(30)
	_button(MOUSE_BUTTON_LEFT, false, p1)
	await _phys(40)
	print("[D2] rilasciato: in mano = ", st.held_log() != null, "  pos ", _lp(top))
	await _settle_report("dopo trascinamento", 2.5)
	await _shot("06_posato")

	# --- dalla sacca con un clic (presa appiccicosa), poi posa con un altro clic ---
	var mouth: Vector3 = fp.bag.mouth_position() - Vector3(0, 0.12, 0)
	var pb := cam.unproject_position(mouth)
	_motion(pb)
	await _phys(3)
	print("[D2] sacca sotto il cursore: ", st._hover_bag, "  etichetta: ", st._tip_label.text.replace("\n", " | "))
	await _shot("07_sacca_hover")
	_button(MOUSE_BUTTON_LEFT, true, pb)
	await _phys(1)
	_button(MOUSE_BUTTON_LEFT, false, pb)
	var bag_log: RigidBody3D = st.held_log()
	print("[D2] dalla sacca: ", bag_log != null)
	var t2 := fp.to_global(Vector3(0.1, 0.0, 0.47))
	t2.y = fp.to_global(Vector3(0, 0.38, 0)).y
	var p2 := cam.unproject_position(t2)
	for i in 30:
		_motion(pb.lerp(p2, float(i + 1) / 30.0))
		await _phys(1)
	for i in 6:
		await _phys(15)
		if bag_log:
			print("[D2]   dalla sacca: pos ", _lp(bag_log), "  bersaglio ", fp.to_local(st._tgt_com), "  atterraggio ", fp.to_local(st._land_com))
	await _shot("08_dalla_sacca")
	_button(MOUSE_BUTTON_LEFT, true, p2)
	await _phys(2)
	_button(MOUSE_BUTTON_LEFT, false, p2)
	await _settle_report("dopo il ciocco dalla sacca", 2.5)
	await _shot("09_cinque_ciocchi")

	# --- Maiusc+clic sulla sacca: un legnetto; tasto destro vicino alla sacca: torna dentro ---
	var n_before: int = fp.logs().size()
	_motion(pb)
	await _phys(3)
	_button(MOUSE_BUTTON_LEFT, true, pb, true)
	await _phys(1)
	_button(MOUSE_BUTTON_LEFT, false, pb)
	var kl: RigidBody3D = st.held_log()
	print("[D2] legnetto in mano: ", fp.describe_log(kl) if kl else "niente")
	await _phys(20)
	_button(MOUSE_BUTTON_RIGHT, true, pb)
	_button(MOUSE_BUTTON_RIGHT, false, pb)
	await _phys(40)
	print("[D2] rimesso nella sacca: ", fp.logs().size() == n_before, "  (ciocchi %d)" % fp.logs().size())
	# --- Spazio: lancio leggero di un ciocco preso dalla sacca ---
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
	print("[D2] lanciato: v %.2f m/s" % (thrown.linear_velocity.length() if thrown else -1.0))
	await _settle_report("dopo il lancio", 3.0)
	await _shot("09b_lanciato")

	# --- attizzatoio ---
	var poke_target := _highest(fp.logs())
	var pp := _aim_at(poke_target)
	_motion(pp)
	await _phys(2)
	var before := poke_target.global_position
	_button(MOUSE_BUTTON_LEFT, true, pp, false, true)
	await _phys(6)
	await _shot("10_attizzatoio")
	_button(MOUSE_BUTTON_LEFT, false, pp)
	await _phys(60)
	print("[D2] attizzato: spostamento %.1f cm" % (before.distance_to(poke_target.global_position) * 100.0))
	await _settle_report("dopo l'attizzatoio", 2.0)

	# --- accensione e tempo ---
	_key(KEY_F)
	_key(KEY_2)
	_motion(Vector2(40, 40))
	for i in 5:
		await _wait(6.0)
		_fire_report()
		if i == 2:
			await _shot("11_fuoco_x3")
	# un ciocco che brucia si prende con le molle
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
		print("[D2] con le molle: ", st.held_log() == burning, " molle visibili: ", st._tongs.visible)
		for i in 20:
			_motion(pf + Vector2(-3.0 * i, -2.0 * i))
			await _phys(1)
		await _phys(20)
		await _shot("11b_molle")
		_button(MOUSE_BUTTON_LEFT, false, pf + Vector2(-57, -38))
		await _phys(40)
	_key(KEY_4 if tempo >= 30.0 else KEY_3)
	for i in 3:
		await _wait(6.0)
		_fire_report()
		await _shot("12_fuoco_veloce_%d" % i)
	fp.exit_station()
	cam.global_transform = fp.get_seat_transform()
	await _frames(5)
	await _shot("13_dalla_sedia")
	cam.global_transform = Transform3D(Basis.looking_at(Vector3(-3.6, 0.6, 3.0) - Vector3(-1.0, 1.65, 4.6)), Vector3(-1.0, 1.65, 4.6))
	await _frames(5)
	await _shot("14_stanza")
	print("[D2] FINE  problemi: %d" % _fail)
	get_tree().quit()


# --- misure ---

func _fire_report() -> void:
	print("[D2] ", fp.status_text())
	if fp.combustion and fp.combustion.has_method("debug_text"):
		print(fp.combustion.call("debug_text"))
	if fp.combustion and fp.combustion.has_method("log_lines"):
		print(fp.combustion.call("log_lines"))


## Dopo "secs" s: velocità residue, tremolio (spostamento nell'ultimo secondo)
## e compenetrazione massima tra le coppie (punti di contatto di collide_shape).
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
	print("[D2] %s: ciocchi %d, fermi %d, tremolio %.2f mm, v max %.3f m/s, compenetrazione max %.1f mm, sospesi %d" \
			% [label, logs.size(), asleep, jitter * 1000.0, vmax, pen * 1000.0, floating])
	if jitter > 0.002 or pen > 0.004 or floating > 0:
		_fail += 1
		print("[D2]   ATTENZIONE: assestamento non pulito")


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
					who = "%s @ %s con %s" % [fp.describe_log(l), str(fp.to_local(pts[i])), other]
	if worst > 0.003:
		print("[D2]   compenetrazione: ", who)
	return worst


## 0 se il ciocco poggia su qualcosa (abbassato di 1 cm tocca), altrimenti 1.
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


## Un punto dello schermo dove il raggio del cursore colpisce davvero quel ciocco.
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


# --- eventi sintetici ---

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
