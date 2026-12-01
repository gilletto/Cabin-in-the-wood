extends Node3D
## L'ascia in mano (prima persona), alla maniera di I Cut Trees, ma con l'oggetto
## che fa capire il colpo:
##  - mirando un tronco raggiungibile l'ascia si mette "pronta": di lato (destra o
##    sinistra), manico orizzontale, la lama già orientata come arriverà (dritta o
##    inclinata verso il basso). Il colpo è un arco nel piano della lama, dal lato
##    scelto: la lama entra muovendosi di traverso, come un colpo vero;
##  - tasto destro tenuto + mouse: sinistra/destra = da che lato arriva il colpo,
##    su/giù = inclinazione della lama (la visuale resta ferma); clic veloce del
##    destro = dritta <-> 45°; rotellina = inclinazione a passi di 15°;
##  - tasto sinistro tenuto + mouse tirato indietro (verso di sé) = alzare l'ascia
##    lungo l'arco: più si alza, più forte è il colpo (punto dolce poco prima del
##    massimo); lasciando il tasto l'ascia torna avanti sull'arco e si pianta;
##  - una linea sottile sul tronco segna dove entra il filo (bianca = va bene,
##    rossa = troppo lontano / troppo in alto o in basso).
## Si aggancia alla telecamera del giocatore.

const AXE_SCENE := "res://assets/nature/attrezzi/wooden_axe_02/wooden_axe_02.gltf"
const FellingTree := preload("res://scripts/felling/felling_tree.gd")
const REACH := 2.0 ## metri dagli occhi al punto colpito
const PULL := 230.0 ## pixel di mouse per alzare l'ascia del tutto
const STRIKE_TIME := 0.14
const STUCK_TIME := 0.25
const BACK_TIME := 0.35
const SOUND_DIR := "res://assets/audio/bosco/"
const TILT_MAX := 60.0
## Modello (wooden_axe_02): manico lungo +Y, impugnatura in basso, testa in alto,
## filo della lama verso +Z. Punti nel sistema del modello:
const EDGE_POINT := Vector3(0.0, 0.36, 0.17) ## a metà del filo
const GRIP_POINT := Vector3(0.0, -0.22, 0.0) ## dove la tengono le mani
## Angolo del colpo laterale rispetto alla vista: da destra la lama viaggia verso
## sinistra-avanti (e viceversa).
const SIDE_ANGLE := 32.0
## Arco: quanto è indietro l'ascia "pronta" e alzata del tutto (gradi).
const READY_BACK := 14.0
const RAISED_BACK := 58.0
## Quanto la lama "pronta" resta staccata dal legno (metri, all'indietro lungo il colpo).
const HOVER := 0.07

signal message(text: String)
signal report_ready(report: Dictionary)
signal shake(strength: float)

var forest: Node = null ## forest.gd (alberi da abbattere)
var enabled := false
var tilt_deg := 0.0 ## inclinazione della lama: 0 dritta, 60 molto inclinata
var side := 1.0 ## +1 colpo da destra, -1 da sinistra (fra i due: si sta spostando)
var state := "riposo" ## riposo, carica, colpo, piantata, ritorno
var power := 0.0

var _axe: Node3D
var _marker: MeshInstance3D
var _marker_mat: StandardMaterial3D
var _ui: Control
var _cam: Camera3D
var _pull := 0.0
var _t := 0.0
var _target_ok := false
var _target_point := Vector3.ZERO
var _target_tree: FellingTree = null
var _target_msg := ""
var _locked_point := Vector3.ZERO
var _locked_swing := Vector3.FORWARD
var _locked_tree: FellingTree = null
var _locked_tilt := 0.0
var _locked_side := 1.0
var _hit := false
var _from_back := 0.0 ## angolo d'arco da cui parte il movimento corrente
var _back := READY_BACK ## angolo d'arco attuale (0 = lama sul punto mirato)
var _side_shown := 1.0 ## lato mostrato (segue side con un po' di morbidezza)
var _tilt_shown := 0.0
var _rmb := false
var _rmb_moved := 0.0
var _rmb_time := 0
var _chips: CPUParticles3D
var _chip_mat: StandardMaterial3D
var _leaves: CPUParticles3D
var _audio: AudioStreamPlayer3D
var _sounds := {}
var _creak_cool := 0.0


func _ready() -> void:
	_cam = get_parent() as Camera3D
	var ps := load(AXE_SCENE) as PackedScene
	if ps != null:
		_axe = ps.instantiate() as Node3D
	else:
		_axe = Node3D.new()
	add_child(_axe)
	for mi: GeometryInstance3D in _axe.find_children("*", "GeometryInstance3D", true, false):
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_axe.transform = _hold_pose()
	_make_marker()
	_make_particles()
	_make_ui()
	_load_sounds()
	set_enabled(false)


func set_enabled(on: bool) -> void:
	enabled = on
	visible = on
	_marker.visible = false
	if _ui != null:
		_ui.visible = on
	if not on:
		state = "riposo"
		_pull = 0.0
		power = 0.0
		_rmb = false
		_axe.transform = _hold_pose()


func tilt() -> float:
	return tilt_deg


func hint_text() -> String:
	return "Ascia: sinistro tenuto + mouse indietro, poi lascia = colpo   " + \
		"Destro tenuto + mouse = lato e inclinazione (%s, %d°)" % ["da destra" if side > 0.0 else "da sinistra", int(tilt())]


# --- Mira ---------------------------------------------------------------------------

func _physics_process(_delta: float) -> void:
	if not enabled or state == "carica" or state == "colpo" or state == "piantata" or _cam == null:
		return
	_aim()


func _aim() -> void:
	_target_ok = false
	_target_tree = null
	_target_msg = ""
	var from := _cam.global_position
	var fwd := -_cam.global_transform.basis.z
	var q := PhysicsRayQueryParameters3D.create(from, from + fwd * (REACH + 1.5), 1)
	var hit := _cam.get_world_3d().direct_space_state.intersect_ray(q)
	var ft: FellingTree = null
	if not hit.is_empty() and forest != null and forest.has_method("tree_from_hit"):
		var idx: int = forest.call("tree_from_hit", hit["collider"], int(hit.get("shape", -1)))
		if idx >= 0:
			ft = forest.call("activate_tree", idx) as FellingTree
	if ft == null and forest != null and forest.has_method("felling_near"):
		ft = forest.call("felling_near", from + fwd * 1.2, 2.5) as FellingTree
	if ft == null:
		_marker.visible = false
		return
	_target_tree = ft
	if not ft.is_ready() or ft.state == "cade" or ft.state == "a_terra":
		_marker.visible = false
		return
	var p: Variant = ft.raycast(from, fwd, REACH + 1.2)
	if p == null:
		_marker.visible = false
		return
	var point: Vector3 = p
	var sw := _swing_dir(point, side)
	var entry: Variant = ft.blade_entry(point, sw, tilt())
	if entry != null:
		point = entry
	_target_point = point
	var dist := from.distance_to(point)
	var h := ft.local_height(point)
	if dist > REACH:
		_target_msg = "Avvicinati"
	elif h > FellingTree.CUT_MAX:
		_target_msg = "Più in basso"
	elif h < FellingTree.CUT_MIN:
		_target_msg = "Più in alto"
	else:
		_target_ok = true
	_place_marker(point, sw, tilt(), _target_ok)


## Direzione in cui viaggia la lama (orizzontale): verso il punto mirato, girata
## di SIDE_ANGLE dal lato da cui arriva il colpo.
func _swing_dir(point: Vector3, from_side: float) -> Vector3:
	var d := point - _cam.global_position
	d.y = 0.0
	if d.length() < 0.01:
		d = -_cam.global_transform.basis.z
		d.y = 0.0
	d = d.normalized()
	return d.rotated(Vector3.UP, deg_to_rad(SIDE_ANGLE) * clampf(from_side, -1.0, 1.0))


# --- Ingresso -----------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if not enabled or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	var mb := event as InputEventMouseButton
	if mb != null:
		match mb.button_index:
			MOUSE_BUTTON_LEFT:
				if mb.pressed and state == "riposo" and not _rmb:
					_begin_charge()
				elif not mb.pressed and state == "carica":
					_release()
				get_viewport().set_input_as_handled()
			MOUSE_BUTTON_RIGHT:
				if mb.pressed and state == "riposo":
					_rmb = true
					_rmb_moved = 0.0
					_rmb_time = Time.get_ticks_msec()
				elif not mb.pressed and _rmb:
					_rmb = false
					# clic veloce senza muovere: dritta <-> 45°
					if _rmb_moved < 6.0 and Time.get_ticks_msec() - _rmb_time < 300:
						tilt_deg = 45.0 if tilt_deg < 22.5 else 0.0
						_tilt_changed()
					else:
						side = 1.0 if side >= 0.0 else -1.0
				get_viewport().set_input_as_handled()
			MOUSE_BUTTON_WHEEL_UP:
				if mb.pressed:
					tilt_deg = minf(snappedf(tilt_deg + 15.0, 15.0), TILT_MAX)
					_tilt_changed()
				get_viewport().set_input_as_handled()
			MOUSE_BUTTON_WHEEL_DOWN:
				if mb.pressed:
					tilt_deg = maxf(snappedf(tilt_deg - 15.0, 15.0), 0.0)
					_tilt_changed()
				get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		var rel := (event as InputEventMouseMotion).relative
		if state == "carica":
			# alzare l'ascia: mouse verso di sé (in giù sullo schermo)
			_pull = clampf(_pull + rel.y, 0.0, PULL * 1.15)
			power = clampf(_pull / PULL, 0.0, 1.0)
			get_viewport().set_input_as_handled()
		elif _rmb:
			# lato (destra/sinistra) e inclinazione: si vede subito sull'ascia
			_rmb_moved += rel.length()
			side = clampf(side + rel.x * 0.012, -1.0, 1.0)
			if absf(side) < 0.05:
				side = 0.05 * signf(rel.x if rel.x != 0.0 else 1.0)
			tilt_deg = clampf(tilt_deg + rel.y * 0.35, 0.0, TILT_MAX)
			get_viewport().set_input_as_handled()


func _tilt_changed() -> void:
	message.emit("Lama: %s" % ("dritta" if tilt() < 1.0 else "inclinata %d°" % int(round(tilt()))))


func _begin_charge() -> void:
	state = "carica"
	_pull = 0.0
	power = 0.0
	_locked_side = 1.0 if side >= 0.0 else -1.0
	_locked_tilt = tilt()
	_locked_tree = _target_tree if _target_ok else null
	_locked_point = _target_point
	_locked_swing = _swing_dir(_target_point, _locked_side) if _target_ok else -_cam.global_transform.basis.z
	_from_back = _back


func _release() -> void:
	_from_back = _back
	_t = 0.0
	if power < 0.12:
		state = "ritorno"
		return
	state = "colpo"
	_hit = false


# --- Animazione ------------------------------------------------------------------------

func _process(delta: float) -> void:
	if not enabled:
		return
	_creak_cool = maxf(_creak_cool - delta, 0.0)
	var k := 1.0 - exp(-delta * 14.0)
	_side_shown = lerpf(_side_shown, side, k)
	_tilt_shown = lerpf(_tilt_shown, tilt_deg, k)
	var aiming := _target_ok and _target_tree != null
	match state:
		"riposo":
			if aiming:
				_back = lerpf(_back, READY_BACK, k)
				_set_world(_arc_pose(_target_point, _swing_dir(_target_point, _side_shown), _tilt_shown, _side_shown, _back, HOVER), k)
			else:
				_back = READY_BACK
				var bob := sin(Time.get_ticks_msec() * 0.0021) * 0.004
				_axe.transform = _axe.transform.interpolate_with(_hold_pose().translated_local(Vector3(0, bob, 0)), k)
		"carica":
			var goal := lerpf(READY_BACK, RAISED_BACK, power)
			_back = lerpf(_back, goal, 1.0 - exp(-delta * 18.0))
			if _locked_tree != null:
				_set_world(_arc_pose(_locked_point, _locked_swing, _locked_tilt, _locked_side, _back, HOVER), 1.0)
			else:
				_axe.transform = _axe.transform.interpolate_with(_hold_pose().rotated_local(Vector3.RIGHT, deg_to_rad(-60.0 * power)), k)
		"colpo":
			_t += delta / STRIKE_TIME
			var e := _ease_in(minf(_t, 1.0))
			_back = lerpf(_from_back, 0.0, e)
			if _locked_tree != null:
				_set_world(_arc_pose(_locked_point, _locked_swing, _locked_tilt, _locked_side, _back, HOVER * (1.0 - e)), 1.0)
			else:
				_axe.transform = _axe.transform.interpolate_with(_hold_pose().rotated_local(Vector3.RIGHT, deg_to_rad(40.0)), e)
			if _t >= 1.0:
				_impact()
				state = "piantata" if _hit else "ritorno"
				_t = 0.0
				_from_back = _back
		"piantata":
			_t += delta / STUCK_TIME
			var shake_k := (1.0 - _t) * 1.5
			_set_world(_arc_pose(_locked_point, _locked_swing, _locked_tilt, _locked_side, sin(_t * 50.0) * shake_k), 1.0)
			if _t >= 1.0:
				state = "ritorno"
				_t = 0.0
				_from_back = 0.0
		"ritorno":
			_t += delta / BACK_TIME
			_back = lerpf(_from_back, READY_BACK, _ease_out(minf(_t, 1.0)))
			if _locked_tree != null and aiming:
				_set_world(_arc_pose(_target_point, _swing_dir(_target_point, _side_shown), _tilt_shown, _side_shown, _back, HOVER * _ease_out(minf(_t, 1.0))), k)
			else:
				_axe.transform = _axe.transform.interpolate_with(_hold_pose(), _ease_out(minf(_t, 1.0)))
			if _t >= 1.0:
				state = "riposo"
	if _ui != null:
		_ui.queue_redraw()


static func _ease_in(x: float) -> float:
	return x * x * x


static func _ease_out(x: float) -> float:
	return 1.0 - pow(1.0 - x, 3.0)


## Posa a riposo (niente da colpire): ascia tenuta di fianco, testa in su.
func _hold_pose() -> Transform3D:
	var hands := Vector3(0.3, -0.44, -0.4)
	var head := Vector3(-0.22, 0.82, -0.52)
	var edge := Vector3(-0.35, 0.0, -1.0)
	var y := head.normalized()
	var z := (edge - y * edge.dot(y)).normalized()
	var b := Basis(y.cross(z).normalized(), y, z)
	return Transform3D(b, hands - b * GRIP_POINT)


## Posa dell'ascia nel mondo lungo l'arco del colpo.
##  point: dove il filo tocca il legno; swing: direzione in cui viaggia la lama
##  (orizzontale); tilt: inclinazione in gradi; from_side: +1 da destra, -1 da sinistra;
##  back: gradi d'arco indietro (0 = lama nel legno).
## A colpo arrivato: il manico è orizzontale, parallelo al filo (come in un'ascia
## vera), e va dal punto verso le mani, dal lato del colpo; la lama guarda nella
## direzione di viaggio, piegata in giù di tilt. Indietro sull'arco si ruota
## attorno alla normale del piano della lama, con perno vicino alle mani.
func _arc_pose(point: Vector3, swing: Vector3, tilt_d: float, from_side: float, back: float, hover := 0.0) -> Transform3D:
	var s := Vector3(swing.x, 0.0, swing.z).normalized()
	var a := deg_to_rad(tilt_d)
	var t := (s * cos(a) - Vector3.UP * sin(a)).normalized() # viaggio della lama
	var e := Vector3.UP.cross(s).normalized() # linea del filo (orizzontale)
	var sgn := 1.0 if from_side >= 0.0 else -1.0
	var h := e * sgn # dal lato delle mani verso la testa
	var y := h
	var z := (t - y * t.dot(y)).normalized()
	var x := y.cross(z).normalized()
	var b := Basis(x, y, z)
	point -= t * hover
	var hit_xf := Transform3D(b, point - b * EDGE_POINT)
	# perno dell'arco: un po' oltre le mani, lungo il manico
	var pivot := point - h * 0.95
	var n := t.cross(h).normalized() # normale del piano dell'arco
	# il verso: tornando indietro la testa deve allontanarsi dal legno (contro t)
	var probe := (point - pivot).rotated(n, 0.1) + pivot
	if (probe - point).dot(t) > 0.0:
		n = -n
	var rot := Transform3D(Basis(n, deg_to_rad(back)), Vector3.ZERO)
	var to_pivot := Transform3D(Basis(), pivot)
	return to_pivot * rot * to_pivot.affine_inverse() * hit_xf


## Mette l'ascia (figlia della telecamera) nella posa data nel mondo.
func _set_world(world: Transform3D, k: float) -> void:
	var local := _cam.global_transform.affine_inverse() * world
	_axe.transform = _axe.transform.interpolate_with(local, k)


# --- Il colpo arriva ----------------------------------------------------------------------

func _impact() -> void:
	var ft := _locked_tree
	if ft == null or not is_instance_valid(ft):
		_play("ascia_fruscio", _cam.global_position + -_cam.global_transform.basis.z, -12.0)
		return
	var ok := ft.chop(_locked_point, _locked_swing, _locked_tilt, power)
	if not ok:
		return
	_hit = true
	var light := power < 0.4
	_play("ascia_colpo_leggero" if light else "ascia_colpo", _locked_point, -2.0 if not light else -6.0)
	_burst_chips(_locked_point, _locked_swing, power, ft.species)
	shake.emit(0.25 + power * 0.5)
	if not ft.hit_done.is_connected(_on_hit_done):
		ft.hit_done.connect(_on_hit_done.bind(ft))
		ft.creaking.connect(_on_creak.bind(ft))
		ft.fell.connect(_on_fell.bind(ft))
		ft.landed.connect(_on_landed.bind(ft))


func _on_hit_done(_info: Dictionary, _ft: FellingTree) -> void:
	pass


func _on_creak(level: float, ft: FellingTree) -> void:
	if _creak_cool <= 0.0:
		_creak_cool = 2.5 - level
		_play("albero_scricchiolio", ft.global_position + Vector3.UP * 1.2, -4.0 + level * 4.0)
		message.emit("L'albero scricchiola…" if level < 0.6 else "Sta per cadere!")


func _on_fell(report: Dictionary, ft: FellingTree) -> void:
	_play("albero_scricchiolio", ft.global_position + Vector3.UP * 1.2, 2.0)
	_play("albero_caduta", ft.global_position + Vector3.UP * 4.0, 2.0)
	message.emit("Cade!")
	report_ready.emit(report)


func _on_landed(strength: float, ft: FellingTree) -> void:
	var top: Vector3 = ft.global_position + ft.get_node("Fusto").global_transform.basis.y * ft.tree_height * 0.6 if ft.has_node("Fusto") else ft.global_position
	_play("albero_tonfo", top, 4.0)
	shake.emit(0.6 + strength * 0.8)
	_leaves.global_position = top + Vector3.UP * 2.0
	_leaves.restart()


# --- Effetti --------------------------------------------------------------------------

func _make_marker() -> void:
	_marker = MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.13, 0.0035, 0.0035)
	_marker.mesh = bm
	_marker_mat = StandardMaterial3D.new()
	_marker_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_marker_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_marker_mat.albedo_color = Color(1.0, 0.97, 0.88, 0.75)
	_marker_mat.no_depth_test = false
	_marker.material_override = _marker_mat
	_marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_marker.top_level = true
	add_child(_marker)


func _place_marker(point: Vector3, swing: Vector3, tilt_deg: float, ok: bool) -> void:
	var e := Vector3.UP.cross(swing).normalized()
	var t := (swing * cos(deg_to_rad(tilt_deg)) - Vector3.UP * sin(deg_to_rad(tilt_deg))).normalized()
	var n := t.cross(e).normalized()
	if n.y < 0.0:
		n = -n
	_marker.global_transform = Transform3D(Basis(e, n, e.cross(n)), point - swing * 0.004)
	_marker.visible = true
	_marker_mat.albedo_color = Color(1.0, 0.97, 0.88, 0.75) if ok else Color(1.0, 0.35, 0.25, 0.7)


func _make_particles() -> void:
	_chips = CPUParticles3D.new()
	_chips.top_level = true
	_chips.emitting = false
	_chips.one_shot = true
	_chips.amount = 14
	_chips.lifetime = 1.4
	_chips.explosiveness = 0.95
	var cm := BoxMesh.new()
	cm.size = Vector3(0.028, 0.004, 0.016)
	_chip_mat = StandardMaterial3D.new()
	_chip_mat.albedo_color = Color(0.88, 0.76, 0.6)
	_chip_mat.roughness = 0.8
	cm.material = _chip_mat
	_chips.mesh = cm
	_chips.spread = 38.0
	_chips.initial_velocity_min = 1.4
	_chips.initial_velocity_max = 3.6
	_chips.gravity = Vector3(0, -9.8, 0)
	_chips.angular_velocity_min = -720.0
	_chips.angular_velocity_max = 720.0
	_chips.particle_flag_rotate_y = true
	_chips.scale_amount_min = 0.5
	_chips.scale_amount_max = 1.4
	add_child(_chips)
	_leaves = CPUParticles3D.new()
	_leaves.top_level = true
	_leaves.emitting = false
	_leaves.one_shot = true
	_leaves.amount = 90
	_leaves.lifetime = 5.0
	_leaves.explosiveness = 0.8
	_leaves.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	_leaves.emission_sphere_radius = 4.0
	var lm := QuadMesh.new()
	lm.size = Vector2(0.06, 0.05)
	var lmat := StandardMaterial3D.new()
	lmat.albedo_color = Color(0.82, 0.45, 0.14)
	lmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	lm.material = lmat
	_leaves.mesh = lm
	_leaves.direction = Vector3.UP
	_leaves.spread = 80.0
	_leaves.initial_velocity_min = 0.5
	_leaves.initial_velocity_max = 2.5
	_leaves.gravity = Vector3(0.3, -1.2, 0.2)
	_leaves.damping_min = 0.6
	_leaves.damping_max = 1.4
	_leaves.angular_velocity_min = -200.0
	_leaves.angular_velocity_max = 200.0
	_leaves.color = Color(1, 1, 1)
	add_child(_leaves)


func _burst_chips(point: Vector3, swing: Vector3, pw: float, sp: String) -> void:
	var cols: Array = FellingTree.WOOD_COLORS.get(sp, FellingTree.WOOD_COLORS["faggio"])
	_chip_mat.albedo_color = cols[0]
	_chips.global_position = point - swing * 0.02
	_chips.direction = (-swing + Vector3.UP * 0.5).normalized()
	_chips.amount = int(lerpf(5.0, 16.0, pw))
	_chips.restart()


func _load_sounds() -> void:
	if not DirAccess.dir_exists_absolute(SOUND_DIR):
		return
	for f in DirAccess.get_files_at(SOUND_DIR):
		var name := f.trim_suffix(".import")
		if not name.ends_with(".wav") and not name.ends_with(".ogg"):
			continue
		var key := name.get_basename()
		# ascia_colpo_03 -> ascia_colpo
		var parts := key.rsplit("_", true, 1)
		if parts.size() == 2 and parts[1].is_valid_int():
			key = parts[0]
		if not _sounds.has(key):
			_sounds[key] = []
		var st: AudioStream = load(SOUND_DIR + name)
		if st != null and not (_sounds[key] as Array).has(st):
			_sounds[key].append(st)
	_audio = AudioStreamPlayer3D.new()
	_audio.top_level = true
	_audio.max_polyphony = 4
	_audio.unit_size = 6.0
	add_child(_audio)


func _play(key: String, at: Vector3, db: float) -> void:
	if _audio == null or not _sounds.has(key):
		return
	var list: Array = _sounds[key]
	if list.is_empty():
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = list[randi() % list.size()]
	p.volume_db = db
	p.pitch_scale = randf_range(0.94, 1.06)
	p.unit_size = 8.0
	p.top_level = true
	add_child(p)
	p.global_position = at
	p.play()
	p.finished.connect(p.queue_free)


# --- Interfaccia: forza del colpo e inclinazione -------------------------------------------

func _make_ui() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	_ui = Control.new()
	_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.draw.connect(_draw_ui)
	layer.add_child(_ui)


func _draw_ui() -> void:
	var sz := _ui.size
	var c := sz * 0.5
	var font := ThemeDB.fallback_font
	# lato del colpo e inclinazione della lama: un trattino che gira (la lama vista
	# di taglio) con una freccetta dal lato da cui arriva il colpo
	var a := deg_to_rad(_tilt_shown) * (1.0 if _side_shown >= 0.0 else -1.0)
	var d := Vector2(cos(a), sin(a)) * 14.0
	var lc := Color(1, 1, 1, 0.55 if not _rmb else 0.9)
	var o := c + Vector2(0, 30)
	_ui.draw_line(o - d, o + d, lc, 2.0, true)
	var sx := 24.0 * signf(_side_shown if _side_shown != 0.0 else 1.0)
	_ui.draw_line(o + Vector2(sx, 0), o + Vector2(sx * 0.55, 0), lc, 2.0, true)
	_ui.draw_line(o + Vector2(sx * 0.55, 0), o + Vector2(sx * 0.75, -5), lc, 2.0, true)
	_ui.draw_line(o + Vector2(sx * 0.55, 0), o + Vector2(sx * 0.75, 5), lc, 2.0, true)
	if _target_msg != "" and state == "riposo":
		_ui.draw_string(font, c + Vector2(22, -14), _target_msg, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1, 1, 1, 0.8))
	if state == "carica":
		# barra della forza: si riempie alzando l'ascia, verde nel punto dolce
		var w := 110.0
		var r := Rect2(c + Vector2(-w * 0.5, 46), Vector2(w, 6))
		_ui.draw_rect(r, Color(0, 0, 0, 0.35))
		_ui.draw_rect(Rect2(r.position + Vector2(w * 0.72, 0), Vector2(w * 0.23, 6)), Color(0.5, 0.8, 0.4, 0.35))
		var col := Color(0.55, 0.85, 0.45, 0.9) if power > 0.72 and power < 0.95 else Color(1, 0.95, 0.85, 0.85)
		_ui.draw_rect(Rect2(r.position, Vector2(w * power, 6)), col)
