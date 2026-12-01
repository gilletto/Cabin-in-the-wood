extends Node3D
## L'ascia in mano (prima persona), alla maniera di I Cut Trees:
##  - si mira col mirino: sul tronco una linea sottile mostra dove entrerà la lama
##    e con che inclinazione (bianca = va bene, rossa = troppo lontano / troppo in
##    alto o in basso);
##  - tasto sinistro premuto + mouse tirato indietro (verso di sé) = alzare l'ascia:
##    più si alza, più forte è il colpo (c'è un punto dolce poco prima del massimo);
##  - lasciando il tasto si colpisce; la lama resta un attimo piantata nel legno;
##  - rotellina = inclinazione della lama (dritta, 30°, 45°, 60°), tasto destro =
##    passa al volo tra dritta e 45° (la tacca: colpi dritti sotto, inclinati sopra).
## Si aggancia alla telecamera del giocatore. Mentre si carica il colpo la visuale
## resta ferma (il mouse serve per alzare l'ascia).

const AXE_SCENE := "res://assets/nature/attrezzi/wooden_axe_02/wooden_axe_02.gltf"
const FellingTree := preload("res://scripts/felling/felling_tree.gd")
const TILTS := [0.0, 30.0, 45.0, 60.0]
const REACH := 2.0 ## metri dagli occhi al punto colpito
const PULL := 230.0 ## pixel di mouse per alzare l'ascia del tutto
const STRIKE_TIME := 0.12
const STUCK_TIME := 0.22
const BACK_TIME := 0.32
const SOUND_DIR := "res://assets/audio/bosco/"

signal message(text: String)
signal report_ready(report: Dictionary)
signal shake(strength: float)

var forest: Node = null ## forest.gd (alberi da abbattere)
var enabled := false
var tilt_index := 0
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
var _hit := false
var _pose_from := Transform3D()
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
	_axe.transform = _pose("riposo", 0.0)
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
		_axe.transform = _pose("riposo", 0.0)


func tilt() -> float:
	return TILTS[tilt_index]


func hint_text() -> String:
	return "Ascia: tieni premuto il tasto sinistro, tira indietro il mouse e lascia   " + \
		"Rotellina / tasto destro: inclinazione (%d°)" % int(tilt())


# --- Mira ---------------------------------------------------------------------------

func _physics_process(_delta: float) -> void:
	if not enabled or state == "carica" or state == "colpo" or _cam == null:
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
	if not ft.is_ready():
		_target_msg = "…"
		_marker.visible = false
		return
	var p: Variant = ft.raycast(from, fwd, REACH + 1.2)
	if p == null:
		_marker.visible = false
		return
	var point: Vector3 = p
	var entry: Variant = ft.blade_entry(point, _swing_dir(point), tilt())
	if entry != null:
		point = entry
	_target_point = point
	var dist := from.distance_to(point)
	var h := ft.local_height(point)
	if ft.state == "cade" or ft.state == "a_terra":
		_marker.visible = false
		return
	if dist > REACH:
		_target_msg = "Avvicinati"
	elif h > FellingTree.CUT_MAX:
		_target_msg = "Più in basso"
	elif h < FellingTree.CUT_MIN:
		_target_msg = "Più in alto"
	else:
		_target_ok = true
	_place_marker(point, _swing_dir(point), tilt(), _target_ok)


func _swing_dir(point: Vector3) -> Vector3:
	var d := point - _cam.global_position
	d.y = 0.0
	if d.length() < 0.01:
		d = -_cam.global_transform.basis.z
		d.y = 0.0
	return d.normalized()


# --- Ingresso -----------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if not enabled or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	var mb := event as InputEventMouseButton
	if mb != null:
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed and state == "riposo":
				_begin_charge()
			elif not mb.pressed and state == "carica":
				_release()
			get_viewport().set_input_as_handled()
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			tilt_index = mini(tilt_index + 1, TILTS.size() - 1)
			_tilt_changed()
			get_viewport().set_input_as_handled()
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			tilt_index = maxi(tilt_index - 1, 0)
			_tilt_changed()
			get_viewport().set_input_as_handled()
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_RIGHT:
			tilt_index = 2 if tilt_index == 0 else 0
			_tilt_changed()
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and state == "carica":
		# alzare l'ascia: mouse verso di sé (in giù sullo schermo)
		_pull = clampf(_pull + (event as InputEventMouseMotion).relative.y, 0.0, PULL * 1.15)
		power = clampf(_pull / PULL, 0.0, 1.0)
		get_viewport().set_input_as_handled()


func _tilt_changed() -> void:
	message.emit("Lama: %s" % ("dritta" if tilt() == 0.0 else "inclinata %d°" % int(tilt())))


func _begin_charge() -> void:
	state = "carica"
	_pull = 0.0
	power = 0.0
	_locked_tree = _target_tree if _target_ok else null
	_locked_point = _target_point
	_locked_swing = _swing_dir(_target_point) if _target_ok else -_cam.global_transform.basis.z
	_locked_tilt = tilt()


func _release() -> void:
	if power < 0.12:
		state = "ritorno"
		_t = 0.0
		_pose_from = _axe.transform
		return
	state = "colpo"
	_t = 0.0
	_hit = false
	_pose_from = _axe.transform


# --- Animazione ------------------------------------------------------------------------

func _process(delta: float) -> void:
	if not enabled:
		return
	_creak_cool = maxf(_creak_cool - delta, 0.0)
	match state:
		"riposo":
			var bob := sin(Time.get_ticks_msec() * 0.0021) * 0.004
			_axe.transform = _axe.transform.interpolate_with(_pose("riposo", 0.0).translated_local(Vector3(0, bob, 0)), 1.0 - exp(-delta * 12.0))
		"carica":
			_axe.transform = _axe.transform.interpolate_with(_pose("alzata", power), 1.0 - exp(-delta * 18.0))
		"colpo":
			_t += delta / STRIKE_TIME
			var k := _ease_in(minf(_t, 1.0))
			_axe.transform = _pose_from.interpolate_with(_pose("colpo", 0.0), k)
			if _t >= 1.0:
				_impact()
				state = "piantata" if _hit else "ritorno"
				_t = 0.0
				_pose_from = _axe.transform
		"piantata":
			_t += delta / STUCK_TIME
			var shake_k := (1.0 - _t) * 0.006
			_axe.transform = _pose("colpo", 0.0).translated_local(Vector3(sin(_t * 60.0) * shake_k, 0, 0))
			if _t >= 1.0:
				state = "ritorno"
				_t = 0.0
				_pose_from = _axe.transform
		"ritorno":
			_t += delta / BACK_TIME
			_axe.transform = _pose_from.interpolate_with(_pose("riposo", 0.0), _ease_out(minf(_t, 1.0)))
			if _t >= 1.0:
				state = "riposo"
	if _ui != null:
		_ui.queue_redraw()


static func _ease_in(x: float) -> float:
	return x * x * x


static func _ease_out(x: float) -> float:
	return 1.0 - pow(1.0 - x, 3.0)


## Pose dell'ascia nel sistema della telecamera. Il modello ha il manico lungo +Y
## (impugnatura in basso, testa in alto) e il filo della lama verso +Z.
func _pose(which: String, amount: float) -> Transform3D:
	var hands: Vector3
	var head: Vector3 # dove punta il manico (dalle mani alla testa)
	var edge: Vector3 # dove guarda il filo
	match which:
		"riposo":
			hands = Vector3(0.3, -0.44, -0.4)
			head = Vector3(-0.22, 0.82, -0.52)
			edge = Vector3(-0.35, 0.0, -1.0)
		"alzata":
			# da "pronta" (poco alzata) a "tutta indietro sopra la spalla"
			var k := clampf(amount, 0.0, 1.0)
			hands = Vector3(0.3, -0.44, -0.4).lerp(Vector3(0.34, -0.05, -0.12), k)
			head = Vector3(-0.22, 0.82, -0.52).lerp(Vector3(0.22, 0.75, 0.62), k)
			edge = Vector3(-0.35, 0.0, -1.0).lerp(Vector3(-0.5, 0.6, -0.3), k)
		_:
			# colpo: il manico va dalle mani (a destra) al punto mirato (davanti, al centro)
			hands = Vector3(0.24, -0.3, -0.42)
			head = Vector3(-0.42, 0.1, -1.0)
			edge = Vector3(-0.85, 0.0, -0.55)
			# lama inclinata: tutto ruota attorno alla direzione di vista
			var rot := Basis(Vector3.FORWARD, deg_to_rad(_locked_tilt) * 0.9)
			head = rot * head
			edge = rot * edge
			hands = rot * hands
	var y := head.normalized()
	var z := (edge - y * edge.dot(y)).normalized()
	var x := y.cross(z).normalized()
	var b := Basis(x, y, z)
	var grip := Vector3(0.0, -0.2, 0.0) # punto del manico tenuto in mano
	return Transform3D(b, hands - b * grip)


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
	# inclinazione della lama: un trattino che gira, sotto il mirino
	var a := deg_to_rad(tilt())
	var d := Vector2(cos(a), sin(a)) * 14.0
	var lc := Color(1, 1, 1, 0.55)
	_ui.draw_line(c + Vector2(28, 26) - d, c + Vector2(28, 26) + d, lc, 2.0, true)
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
