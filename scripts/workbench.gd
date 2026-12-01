extends Node3D
## Scena del banco da lavoro: collega visuale, pezzo di legno, attrezzi,
## trucioli e interfaccia, e smista i comandi di mouse e tastiera.

const BenchCamera := preload("res://scripts/bench_camera.gd")
const WoodPiece := preload("res://scripts/wood/wood_piece.gd")
const ToolController := preload("res://scripts/tools/tool_controller.gd")
const ChipSystem := preload("res://scripts/fx/chip_system.gd")
const Hud := preload("res://scripts/ui/hud.gd")
const Sfx := preload("res://scripts/fx/sfx.gd")
const GuideShapes := preload("res://scripts/wood/guide_shapes.gd")
const LookPresets := preload("res://scripts/level/look_presets.gd")

const QUALITY_NAMES := ["Bassa", "Media", "Alta"]
## Viste da editor 3D: [nome, faccia del pezzo verso di te, lato del pezzo in alto sullo schermo].
## L'ultima (3/4) è la posa di partenza.
const VIEWS := [
	["Sopra", Vector3(0, 1, 0), Vector3(0, 0, -1)],
	["Sotto", Vector3(0, -1, 0), Vector3(0, 0, 1)],
	["Davanti", Vector3(0, 0, 1), Vector3(0, 1, 0)],
	["Dietro", Vector3(0, 0, -1), Vector3(0, 1, 0)],
	["Sinistra", Vector3(-1, 0, 0), Vector3(0, 1, 0)],
	["Destra", Vector3(1, 0, 0), Vector3(0, 1, 0)],
	["3/4", Vector3.ZERO, Vector3.ZERO],
]
const STEP_ANGLE := PI / 12.0 ## 15° per le frecce
const GUIDE_NAMES := ["spenta", "visibile", "visibile e protetta"]

@onready var camera: BenchCamera = $Camera
@onready var piece: WoodPiece = $WoodPiece
@onready var tools: ToolController = $Tools
@onready var chips: ChipSystem = $Chips
@onready var hud: Hud = $HUD
@onready var sfx: Sfx = $Sfx

var quality := 1
var _rewind_hold := 0.0
var _rewind_timer := 0.0
var _rotating := false
var _alt_rotating := false ## rotazione con Alt + tasto sinistro (trackpad)
var _panning := false
var _perf_timer := 0.0
## Stili grafici (F6). Il banco li gestisce solo quando è la scena principale:
## dentro la casetta se ne occupa cabin.gd (che aggiorna anche look_name).
var looks: LookPresets = null
var look_name: String = LookPresets.NAMES[0]
var _standalone := false
var _toast: Label
var _toast_tween: Tween


func _ready() -> void:
	_standalone = get_parent() == get_tree().root
	camera.setup(piece.global_position)
	tools.setup(piece, camera, chips, sfx)
	hud.build(ToolController.INFO)
	hud.tool_selected.connect(tools.select_tool)
	hud.build_views(VIEWS.map(func(v: Array) -> String: return v[0]))
	hud.view_selected.connect(snap_view)
	hud.roll_selected.connect(func(dir: float) -> void: roll_step(dir * PI * 0.5))
	hud.timer_toggled.connect(_timer_toggle)
	hud.timer_reset.connect(_timer_reset)
	tools.tool_changed.connect(_on_tool_changed)
	piece.offcut_created.connect(_on_offcut)
	piece.crumbs_removed.connect(_on_crumbs)
	_on_tool_changed(tools.current)
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	set_quality(quality)
	_add_help_line()
	if _standalone:
		looks = LookPresets.new()
		looks.quality = quality
		looks.setup(self)
		var start := LookPresets.start_index_from_args()
		if start != 0:
			looks.apply(start)
		look_name = looks.current_name()
		_update_status()
	if "--autotest" in OS.get_cmdline_user_args():
		_autotest.call_deferred()
	elif "--spoon" in OS.get_cmdline_user_args():
		_spoon_test.call_deferred()
	elif "--views" in OS.get_cmdline_user_args():
		_views_test.call_deferred()
	elif "--campione" in OS.get_cmdline_user_args():
		_reference_test.call_deferred()
	elif "--segni" in OS.get_cmdline_user_args():
		_marks_test.call_deferred()
	elif "--carta" in OS.get_cmdline_user_args():
		_sand_test.call_deferred()
	elif "--sega" in OS.get_cmdline_user_args():
		_saw_test.call_deferred()
	elif "--coltello" in OS.get_cmdline_user_args():
		_knife_ortho_test.call_deferred()
	elif "--analisi" in OS.get_cmdline_user_args():
		_analysis_test.call_deferred()
	elif "--looks" in OS.get_cmdline_user_args() and _standalone:
		_looks_test.call_deferred()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		match mb.button_index:
			MOUSE_BUTTON_LEFT:
				# trackpad: Alt + trascina = ruota (Alt + Maiusc = sposta), come in Blender
				if mb.pressed and mb.alt_pressed and not tools.is_busy():
					_rotating = true
					_alt_rotating = true
				elif not mb.pressed and _alt_rotating:
					_rotating = false
					_alt_rotating = false
				elif mb.pressed:
					tools.press(mb.position)
				else:
					tools.release(mb.position)
			MOUSE_BUTTON_RIGHT:
				# anche mentre si sega: il piano del taglio gira con il pezzo
				_rotating = mb.pressed and _can_turn()
			MOUSE_BUTTON_MIDDLE:
				_panning = mb.pressed
			MOUSE_BUTTON_WHEEL_UP:
				if mb.pressed:
					camera.zoom(1.0)
			MOUSE_BUTTON_WHEEL_DOWN:
				if mb.pressed:
					camera.zoom(-1.0)
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		# segando, Alt (trackpad) o il tasto destro girano il pezzo invece di segare
		var saw_turn := tools.is_sawing() and (_rotating or mm.alt_pressed)
		if _rotating or saw_turn:
			if mm.shift_pressed:
				piece.move_by(camera.global_transform.basis, mm.relative)
			else:
				# rotazione libera: si torna in prospettiva, come negli editor 3D
				camera.set_ortho(false)
				piece.rotate_by(camera.global_transform.basis, mm.relative)
		elif _panning:
			camera.pan(mm.relative)
		tools.pointer_moved(mm.position, Vector2.ZERO if saw_turn else mm.relative)
	# trackpad: pizzico = zoom; due dita = zoom (con Maiusc sposta lo sguardo)
	elif event is InputEventMagnifyGesture:
		camera.zoom(((event as InputEventMagnifyGesture).factor - 1.0) * 8.0)
	elif event is InputEventPanGesture:
		var pg := event as InputEventPanGesture
		if pg.shift_pressed:
			camera.pan(-pg.delta * 6.0)
		else:
			camera.zoom(-pg.delta.y * 0.5)
	elif event is InputEventKey and (event as InputEventKey).keycode == KEY_SHIFT:
		# Maiusc tenuto: passata sottile per coltelli e sgorbia
		tools.fine = event.is_pressed()
	elif event is InputEventKey and event.is_pressed() and not event.is_echo():
		var k := event as InputEventKey
		if k.keycode >= KEY_1 and k.keycode <= KEY_8:
			tools.select_tool(k.keycode - KEY_1)
		elif k.keycode == KEY_Z:
			# Z (o Ctrl+Z): un passo indietro; tenendo premuto Z continua a riavvolgere.
			# Non durante un gesto: a metà di un taglio di sega il legno tornerebbe
			# indietro ma la lama resterebbe in fondo, lasciando il solco mezzo vuoto.
			if not tools.is_busy():
				_rewind_step()
			_rewind_hold = 0.0
		elif k.keycode == KEY_T:
			tools.toggle_grit()
			_update_status()
		# tastierino numerico come in Blender: 7 sopra, 1 davanti, 3 destra,
		# con Ctrl la faccia opposta; 5 = vista 3/4
		elif k.keycode == KEY_KP_7:
			snap_view(1 if k.ctrl_pressed else 0)
		elif k.keycode == KEY_KP_1:
			snap_view(3 if k.ctrl_pressed else 2)
		elif k.keycode == KEY_KP_3:
			snap_view(4 if k.ctrl_pressed else 5)
		elif k.keycode == KEY_KP_5:
			snap_view(6)
		# frecce: scatti di 15° (Ctrl = 90°); Maiusc + ←/→ gira nel piano dello
		# schermo, così il pezzo si mette in piedi o sdraiato senza perdere la vista
		elif k.keycode == KEY_LEFT or k.keycode == KEY_RIGHT:
			var s := -1.0 if k.keycode == KEY_LEFT else 1.0
			if k.shift_pressed:
				roll_step(s * (PI * 0.5 if k.ctrl_pressed else STEP_ANGLE))
			elif _can_turn():
				piece.rotate_step(camera.global_transform.basis.y, s * (PI * 0.5 if k.ctrl_pressed else STEP_ANGLE))
		elif k.keycode == KEY_UP or k.keycode == KEY_DOWN:
			if _can_turn():
				var s := -1.0 if k.keycode == KEY_UP else 1.0
				piece.rotate_step(camera.global_transform.basis.x, s * (PI * 0.5 if k.ctrl_pressed else STEP_ANGLE))
		elif k.keycode == KEY_C:
			piece.toggle_reference()
		elif k.keycode == KEY_V:
			tools.toggle_saw_dir()
			_update_status()
		elif k.keycode == KEY_G:
			piece.cycle_guide()
			_update_status()
		elif k.keycode == KEY_P:
			camera.set_ortho(not camera.ortho)
			_update_status()
		elif k.keycode == KEY_R:
			piece.reset_pose()
			camera.reset_view()
			camera.set_ortho(false)
		elif k.keycode == KEY_N:
			piece.new_blank()
		elif k.keycode == KEY_K:
			if k.ctrl_pressed:
				_timer_reset()
			else:
				_timer_toggle()
		elif k.keycode == KEY_M:
			# un'altra forma da intagliare, su un pezzo grezzo nuovo
			piece.cycle_shape()
			_update_status()
		elif k.keycode == KEY_DELETE or k.keycode == KEY_BACKSPACE:
			chips.clear_all()
			get_tree().call_group("offcuts", "queue_free")
		elif k.keycode == KEY_F3:
			hud.toggle_perf()
		elif k.keycode == KEY_F4:
			set_quality((quality + 1) % QUALITY_NAMES.size())
		elif k.keycode == KEY_F6 and looks != null:
			# dentro la casetta looks è null: F6 lo gestisce cabin.gd
			looks.next()
			look_name = looks.current_name()
			show_toast("Stile grafico: " + look_name)
			_update_status()
		elif k.keycode == KEY_H:
			hud.toggle_help()


## Cronometro (K): per misurare quanto ci si mette a intagliare una forma.
var timer_running := false
var timer_seconds := 0.0


func _timer_toggle() -> void:
	timer_running = not timer_running
	hud.set_timer(timer_seconds, timer_running)


func _timer_reset() -> void:
	timer_running = false
	timer_seconds = 0.0
	hud.set_timer(timer_seconds, timer_running)


func _process(delta: float) -> void:
	if timer_running:
		timer_seconds += delta
		hud.set_timer(timer_seconds, true)
	var dir := Vector2.ZERO
	if Input.is_key_pressed(KEY_A):
		dir.x -= 1.0
	if Input.is_key_pressed(KEY_D):
		dir.x += 1.0
	if Input.is_key_pressed(KEY_W):
		dir.y += 1.0
	if Input.is_key_pressed(KEY_S):
		dir.y -= 1.0
	if dir != Vector2.ZERO:
		camera.pan_keys(dir, delta)
	var spin := 0.0
	if Input.is_key_pressed(KEY_Q):
		spin -= 1.0
	if Input.is_key_pressed(KEY_E):
		spin += 1.0
	if spin != 0.0 and _can_turn():
		piece.spin(spin * delta * 1.6)
	# riavvolgimento continuo: dopo mezzo secondo con Z premuto, sempre più veloce
	if Input.is_key_pressed(KEY_Z) and not tools.is_busy():
		_rewind_hold += delta
		_rewind_timer -= delta
		if _rewind_hold > 0.45 and _rewind_timer <= 0.0:
			_rewind_step()
			_rewind_timer = maxf(0.05, 0.22 - _rewind_hold * 0.05)
	else:
		_rewind_hold = 0.0
		_rewind_timer = 0.0
	_update_cursor_info()
	_perf_timer += delta
	if _perf_timer > 0.25:
		_perf_timer = 0.0
		hud.set_perf(_perf_text())
		_update_status()


## Qualità grafica. Media e Bassa disegnano il 3D a risoluzione ridotta e lo
## riscalano con AMD FSR 1.0 (nitido e leggero); l'interfaccia resta a piena
## risoluzione. Bassa spegne anche occlusione ambientale e bagliore.
func set_quality(q: int) -> void:
	quality = clampi(q, 0, QUALITY_NAMES.size() - 1)
	var vp := get_viewport()
	var env := ($WorldEnvironment as WorldEnvironment).environment
	match quality:
		0:
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR
			vp.scaling_3d_scale = 0.67
			env.ssao_enabled = false
			env.glow_enabled = false
			RenderingServer.directional_shadow_atlas_set_size(1024, true)
			chips.max_bodies = 80
		1:
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR
			vp.scaling_3d_scale = 0.8
			env.ssao_enabled = true
			env.glow_enabled = true
			RenderingServer.directional_shadow_atlas_set_size(2048, true)
			chips.max_bodies = 160
		2:
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
			vp.scaling_3d_scale = 1.0
			env.ssao_enabled = true
			env.glow_enabled = true
			RenderingServer.directional_shadow_atlas_set_size(4096, true)
			chips.max_bodies = 160
	# in Bassa gli stili con le foto leggono solo il colore (niente normal map)
	if looks != null:
		looks.set_quality(quality)
	_update_status()


# Con la sagoma accesa, accanto al cursore: quanto legno manca alla forma finale
# in quel punto (per sapere quanto scavare la coppa, quanto togliere col coltello).
func _update_cursor_info() -> void:
	var hp := tools.hover_point()
	var d := NAN
	if hp.is_finite() and not _rotating:
		d = piece.guide_distance_at(piece.to_local(hp))
	if is_nan(d):
		hud.set_cursor_info("", Vector2.ZERO)
		return
	var mm := d * 1000.0
	var pos := camera.unproject_position(hp)
	# coltelli e sgorbia: cosa lascerà questa passata (come l'anteprima colorata)
	var left := tools.pass_left * 1000.0
	var sanding := tools.current == ToolController.SAND or tools.current == ToolController.SCRAPER
	# una sola tolleranza per tutto il gioco (vedi WoodPiece.TOL_ON / TOL_OVER):
	# entro 0,6 mm sopra o 1 mm sotto la forma sei "sulla forma"
	var on := WoodPiece.TOL_ON * 1000.0
	var over := WoodPiece.TOL_OVER * 1000.0
	if sanding and not is_nan(left) and left < -over:
		hud.set_cursor_info("qui consumi la forma", pos, Color(1.0, 0.45, 0.4))
	elif mm > on and not is_nan(left) and left < on and not sanding:
		if left < -over:
			hud.set_cursor_info("mancano %.1f mm\nquesta passata va oltre di %.1f mm" % [mm, -left], pos, Color(1.0, 0.45, 0.4))
		else:
			hud.set_cursor_info("mancano %.1f mm\nultima passata" % mm, pos, Color(1.0, 0.7, 0.35))
	elif mm > 15.0:
		hud.set_cursor_info("mancano più di 15 mm", pos, Color(0.95, 0.75, 0.65))
	elif mm > on:
		hud.set_cursor_info("mancano %.1f mm" % mm, pos, Color(0.75, 0.85, 1.0) if mm > 3.0 else Color(1.0, 0.9, 0.55))
	elif mm >= -over:
		hud.set_cursor_info("sulla forma", pos, Color(0.6, 1.0, 0.6))
	else:
		hud.set_cursor_info("troppo: %.1f mm" % -mm, pos, Color(1.0, 0.45, 0.4))


## Allinea il pezzo a una vista: la faccia scelta guarda dritta verso di te
## (perpendicolare alla visuale), con il lato indicato in alto sullo schermo.
## Si può girare il pezzo: a mani libere, oppure mentre si sega (per guardare il
## taglio da un'altra parte: il piano della sega è attaccato al pezzo e gira con lui).
func _can_turn() -> bool:
	return not tools.is_busy() or tools.is_sawing()


func snap_view(i: int) -> void:
	if not _can_turn():
		return
	var v: Array = VIEWS[i]
	var face: Vector3 = v[1]
	# le viste delle facce sono ortogonali (si mira dritto); la 3/4 è in prospettiva
	camera.set_ortho(face != Vector3.ZERO)
	_update_status()
	if face == Vector3.ZERO:
		piece.set_goal_basis(Basis()) # 3/4: la posa di partenza sul banco
		return
	var up: Vector3 = v[2]
	var local := Basis(up.cross(face), up, face) # destra, su, verso di te (nel pezzo)
	var cb := camera.global_transform.basis
	var world := Basis(cb.x, cb.y, cb.z) # destra, su, verso di te (sullo schermo)
	piece.set_goal_basis(world * local.transposed())


## Gira il pezzo nel piano dello schermo (attorno alla linea di vista):
## positivo = senso orario. La faccia rivolta verso di te resta la stessa.
func roll_step(angle: float) -> void:
	if not _can_turn():
		return
	piece.rotate_step(camera.global_transform.basis.z, -angle)


func _rewind_step() -> void:
	if piece.undo():
		sfx.play("tap", -14.0, 0.02)
	_update_status()


func _update_status() -> void:
	var guide: String = GUIDE_NAMES[piece.guide_mode]
	if piece.guide_mode != 0 and not piece.guide_ready:
		guide += " (in preparazione...)"
	var legend := ""
	if piece.guide_mode != 0:
		legend = "\nSegni: matita = contorno, linee blu = ogni 1,5 mm alla forma, rosso = troppo"
	hud.set_status("Forma (M): %s    Riavvolgi (tieni Z): %d passi    Carta vetrata (T): grana %s    Visuale (P): %s\nSagoma guida (G): %s    Sega (V): %s    Qualità grafica (F4): %s    Stile (F6): %s" % [
		GuideShapes.NAMES[piece.guide_shape], piece.undo_count(), ToolController.GRIT_NAMES[tools.grit],
		"ortogonale" if camera.ortho else "prospettiva", guide,
		"orizzontale" if tools.saw_horizontal else "verticale", QUALITY_NAMES[quality], look_name] + legend)


# Il contatore dice quanto tempo serve per ricalcolare il legno dopo ogni gesto.
# Il budget è circa 4-5 ms su 16,6 ms di un frame a 60 fps.
func _perf_text() -> String:
	var avg := piece.avg_edit_ms
	var verdict := "ok per GDScript" if avg < 5.0 else "sopra il budget: candidato al C++"
	return "Lavorazione del legno: ultimo %.1f ms   media %.1f ms   picco %.1f ms   (%s)\nCollisioni %.1f ms   scheda video %.1f ms   FPS %d   triangoli %d   trucioli %d   voxel %.1f mm" % [
		piece.last_edit_ms, avg, piece.peak_edit_ms, verdict, piece.last_collision_ms, _gpu_ms(),
		Engine.get_frames_per_second(), piece.triangle_count, chips.count(), piece.voxel_size * 1000.0]


func _gpu_ms() -> float:
	return RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid())


func _on_tool_changed(i: int) -> void:
	hud.set_selected(i)


func _on_offcut(_offcut: RigidBody3D) -> void:
	sfx.play("chop", -6.0)


func _on_crumbs(pos: Vector3, volume: float, color: Color) -> void:
	chips.spawn_wedges(pos, Vector3.UP, clampi(int(volume * 1e9 / 20.0) + 1, 1, 4), 0.002, 0.004, color, 0.2)


# Le texture CC0 di assets/textures/ non si applicano più da sole: le usano gli
# stili grafici (F6, scripts/level/look_presets.gd), che le mettono come dettaglio
# sopra gli shader procedurali solo negli stili realistici.

## F6 nell'aiuto (H): la riga si aggiunge qui, sotto quella della qualità.
func _add_help_line() -> void:
	var help := hud.get("_help") as Label
	if help != null and not "F6" in help.text:
		help.text = help.text.replace("F4: qualità grafica", "F4: qualità grafica\nF6: stile grafico (confronto)")


## Messaggio breve in alto al centro (il banco da solo non ha i "toast" della casetta).
func show_toast(text: String, seconds := 1.6) -> void:
	if _toast == null:
		_toast = Label.new()
		_toast.anchor_left = 0.0
		_toast.anchor_right = 1.0
		_toast.offset_top = 64.0
		_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_toast.add_theme_font_size_override("font_size", 22)
		_toast.add_theme_color_override("font_color", Hud.CREAM)
		_toast.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.8))
		_toast.add_theme_constant_override("outline_size", 6)
		hud.add_child(_toast)
	if _toast_tween != null and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast.text = text
	_toast.modulate.a = 1.0
	_toast_tween = create_tween()
	_toast_tween.tween_interval(seconds)
	_toast_tween.tween_property(_toast, "modulate:a", 0.0, 0.4)


# --- Confronto degli stili grafici ---------------------------------------------------
# godot --path . -- --looks --shots=<cartella>   (banco da solo: foto c e d)
# Nella casetta (res://scenes/cabin.tscn) le foto le guida cabin.gd, che usa
# looks_pose() e looks_carve() qui sotto.

## Posa del pezzo per le foto: la faccia sopra e il fianco curvo con la corteccia
## (il pezzo è un mezzo tronco spaccato, corteccia sotto) in vista insieme.
func looks_pose() -> void:
	camera.set_ortho(false)
	camera.reset_view()
	camera.zoom(2.0)
	piece.set_goal_pose(Basis(Vector3.UP, deg_to_rad(-28.0)) * Basis(Vector3.RIGHT, deg_to_rad(-24.0)))
	_looks_hide_tools()


## Qualche passata sempre uguale: colpi d'ascia e coltello lungo il bordo vicino
## (tagliano la corteccia) e sgorbia sulla faccia sopra (mostra la venatura dentro).
## Una volta sola, prima di passare da uno stile all'altro: le foto si confrontano.
func looks_carve() -> void:
	piece.reset_pose()
	camera.reset_view()
	camera.set_ortho(false)
	await _frames(40)
	var top := piece.top_y()
	tools.select_tool(ToolController.AXE)
	for k in 3:
		await _click(Vector3(-0.07 + k * 0.025, top, 0.05), 24)
		await _frames(5)
	tools.select_tool(ToolController.KNIFE)
	for s in 5:
		var z := 0.06 - s * 0.003
		await _drag(Vector3(-0.1, top, z), Vector3(-0.01, top, z), 30)
	tools.select_tool(ToolController.GOUGE)
	for rep_i in 2:
		for s in 5:
			var z := -0.012 + s * 0.006
			await _drag(Vector3(0.02, top, z), Vector3(0.075, top, z), 26)
	await _frames(40)
	_looks_hide_tools()


## Niente anteprime degli attrezzi nelle foto: carta vetrata e cursore fuori dal pezzo.
func _looks_hide_tools() -> void:
	tools.select_tool(ToolController.SAND)
	tools.pointer_moved(Vector2(4.0, 4.0), Vector2.ZERO)


func _looks_test() -> void:
	var shots := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots = a.trim_prefix("--shots=")
	var start := looks.current
	print("STILI: inizio (banco da solo)")
	hud.visible = false
	await _frames(60)
	looks_pose()
	await _frames(45)
	for i in LookPresets.NAMES.size():
		await _looks_shot(shots, i, "c_banco")
	await looks_carve()
	looks_pose()
	await _frames(45)
	for i in LookPresets.NAMES.size():
		await _looks_shot(shots, i, "d_intaglio")
	looks.apply(0)
	print("STILI: %s; valori diversi dall'inizio con lo stile 0: %d (deve essere 0)" % [looks.summary(), looks.count_differences()])
	looks.apply(start)
	print("STILI: fine")
	get_tree().quit()


func _looks_shot(shots: String, i: int, shot_name: String) -> void:
	looks.apply(i)
	look_name = looks.current_name()
	await _frames(60) # circa un secondo: luci, texture e shader si assestano
	print("STILI foto %s, stile %d (%s)" % [shot_name, i, look_name])
	await _shot(shots, "look%d_%s" % [i, shot_name])


# --- Test automatico -------------------------------------------------------------
# godot --path . -- --autotest --shots=<cartella> [--perf]
# Usa tutti gli attrezzi come farebbe il mouse, salva degli screenshot e stampa i tempi.

func _autotest() -> void:
	var shots := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots = a.trim_prefix("--shots=")
	seed(7)
	await _frames(90)
	await _shot(shots, "01_inizio")
	var top := piece.top_y()
	if "--perf" in OS.get_cmdline_user_args():
		await _perf_test(top)
		get_tree().quit()
		return
	_report("a riposo")
	tools.select_tool(ToolController.CHISEL)
	for i in 16:
		await _click(Vector3(randf_range(-0.08, -0.01), top, randf_range(-0.04, 0.04)), 0)
		await _frames(3)
	tools.select_tool(ToolController.AXE)
	for i in 3:
		await _click(Vector3(-0.1, top, randf_range(-0.03, 0.03)), 30)
		await _frames(5)
	await _frames(60)
	_report("dopo ascia e scalpello")
	await _shot(shots, "02_ascia_scalpello")
	tools.select_tool(ToolController.KNIFE)
	# anteprima: muovo il cursore sul pezzo senza cliccare, poi a metà di una passata
	var prev := _screen(Vector3(-0.09, top, 0.03))
	for i in 8:
		var p := _screen(Vector3(-0.09 + i * 0.004, top, 0.03))
		tools.pointer_moved(p, p - prev)
		prev = p
		await _frames(1)
	await _frames(5)
	await _shot(shots, "03a_anteprima_coltello")
	tools.press(prev)
	for i in 12:
		var p := _screen(Vector3(-0.062 + i * 0.003, top, 0.03))
		tools.pointer_moved(p, p - prev)
		prev = p
		await _frames(1)
	print("Coltello a metà passata: ", tools.debug_state())
	await _shot(shots, "03b_coltello_in_taglio")
	tools.release(prev)
	for s in 5:
		var z := 0.06 - s * 0.003
		await _drag(Vector3(-0.1, top, z), Vector3(-0.01, top, z), 30)
	tools.select_tool(ToolController.GOUGE)
	for s in 7:
		var z := -0.018 + s * 0.006
		await _drag(Vector3(0.03, top, z), Vector3(0.075, top, z), 26)
	await _frames(40)
	_report("dopo coltello e sgorbia")
	await _shot(shots, "03_coltello_sgorbia")
	# sagoma guida protetta: si sgrossa attorno al cucchiaio senza intaccarlo
	while not piece.guide_ready:
		await _frames(5)
	piece.cycle_guide()
	piece.cycle_guide()
	_update_status()
	tools.select_tool(ToolController.AXE)
	for i in 16:
		var side := 1.0 if i % 2 == 0 else -1.0
		await _click(Vector3(randf_range(-0.1, 0.0), top, side * randf_range(0.03, 0.05)), 24)
		await _frames(3)
	tools.select_tool(ToolController.KNIFE)
	for s in 8:
		var z := 0.014 + s * 0.004
		await _drag(Vector3(-0.105, top, z), Vector3(0.0, top, z), 30)
		await _drag(Vector3(-0.105, top, -z), Vector3(0.0, top, -z), 30)
	await _frames(40)
	_report("sagoma protetta")
	await _shot(shots, "04_sagoma")
	tools.select_tool(ToolController.SAW)
	var saw_at := _screen(Vector3(0.1, top, 0.0))
	tools.pointer_moved(saw_at, Vector2.ZERO)
	tools.press(saw_at)
	for k in 220:
		tools.pointer_moved(saw_at, Vector2(0.0, 36.0 if k % 2 == 0 else -36.0))
		await _frames(1)
	tools.release(saw_at)
	await _frames(150)
	_report("dopo la sega")
	await _shot(shots, "05_sega")
	# fluidità della rotazione: stessa spinta a ogni frame, misuro quanto ruota il pezzo
	var last_q := piece.global_transform.basis.get_rotation_quaternion()
	var steps := PackedFloat32Array()
	for i in 70:
		piece.rotate_by(camera.global_transform.basis, Vector2(6.0, 0.0))
		await _frames(1)
		var q := piece.global_transform.basis.get_rotation_quaternion()
		if i >= 10:
			steps.append(rad_to_deg(last_q.angle_to(q)))
		last_q = q
	var lo := 999.0
	var hi := 0.0
	var sum := 0.0
	for s in steps:
		lo = minf(lo, s)
		hi = maxf(hi, s)
		sum += s
	print("ROTAZIONE gradi per frame: min %.2f, media %.2f, max %.2f" % [lo, sum / steps.size(), hi])
	piece.reset_pose()
	await _frames(40)
	camera.zoom(3.0)
	piece.rotate_by(camera.global_transform.basis, Vector2(0.0, -150.0))
	await _frames(40)
	await _shot(shots, "06_ruotato")
	piece.rotate_by(camera.global_transform.basis, Vector2(260.0, 120.0))
	await _frames(40)
	await _shot(shots, "07_ruotato_sotto")
	print("AUTOTEST ms: ultimo %.2f, medio %.2f, ricostruzione completa %.1f, triangoli %d, trucioli %d, ritagli %d" % [
		piece.last_edit_ms, piece.avg_edit_ms, piece.last_rebuild_ms,
		piece.triangle_count, chips.count(), get_tree().get_nodes_in_group("offcuts").size()])
	get_tree().quit()


# Prova rapida delle viste: allinea il pezzo a ogni vista, controlla che la
# faccia scelta guardi dritta verso la visuale e salva una foto per vista.
func _views_test() -> void:
	var shots := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots = a.trim_prefix("--shots=")
	await _frames(60)
	var toward := camera.global_transform.basis.z
	for i in VIEWS.size():
		snap_view(i)
		await _frames(45)
		var v: Array = VIEWS[i]
		var face: Vector3 = v[1]
		if face != Vector3.ZERO:
			var world_face := (piece.global_transform.basis * face).normalized()
			print("VISTA %s: scostamento dalla visuale %.2f°" % [v[0], rad_to_deg(world_face.angle_to(toward))])
		await _shot(shots, "vista_%d_%s" % [i, String(v[0]).replace("/", "-")])
	piece.rotate_step(camera.global_transform.basis.y, STEP_ANGLE)
	await _frames(45)
	await _shot(shots, "vista_frecce_15")
	# vista ortogonale: il piano della sega deve apparire come una linea verticale
	# (stessa x sullo schermo in profondità e in altezza), ovunque sullo schermo
	snap_view(0)
	tools.select_tool(ToolController.SAW)
	await _frames(45)
	var cb := camera.global_transform.basis
	var r := Vector3(cb.x.x, 0.0, cb.x.z).normalized()
	var w := r.cross(Vector3.UP).normalized()
	for side: float in [-0.08, 0.0, 0.08]:
		var p := piece.global_position + r * side
		var xs: Array[float] = []
		for o: Vector3 in [Vector3.ZERO, Vector3.UP * 0.05, -Vector3.UP * 0.05, w * 0.1, -w * 0.1]:
			xs.append(camera.unproject_position(p + o).x)
		print("SEGA ortogonale=%s, taglio a %+.2f m: deriva sullo schermo %.2f px" % [camera.ortho, side, xs.max() - xs.min()])
	var sp := camera.unproject_position(piece.global_position + r * 0.06 + Vector3.UP * 0.02)
	tools.pointer_moved(sp, Vector2.ZERO)
	await _frames(10)
	await _shot(shots, "vista_sega_ortogonale")
	camera.set_ortho(false)
	await _frames(10)
	for side: float in [-0.08, 0.08]:
		var p := piece.global_position + r * side
		var xs: Array[float] = []
		for o: Vector3 in [Vector3.ZERO, Vector3.UP * 0.05, -Vector3.UP * 0.05, w * 0.1, -w * 0.1]:
			xs.append(camera.unproject_position(p + o).x)
		print("SEGA ortogonale=%s, taglio a %+.2f m: deriva sullo schermo %.2f px" % [camera.ortho, side, xs.max() - xs.min()])
	await _shot(shots, "vista_sega_prospettiva")
	# pezzo in piedi: vista Sopra + 90° nel piano dello schermo
	snap_view(0)
	roll_step(PI * 0.5)
	await _frames(45)
	var gb := piece.global_transform.basis
	print("IN PIEDI: faccia sopra verso la visuale %.2f°, asse lungo sullo schermo verticale %.2f°" % [
		rad_to_deg((gb * Vector3.UP).angle_to(camera.global_transform.basis.z)),
		rad_to_deg(acos(clampf(absf((gb * Vector3.RIGHT).normalized().dot(camera.global_transform.basis.y)), 0.0, 1.0)))])
	await _shot(shots, "vista_in_piedi")
	# sega orizzontale sul pezzo in piedi: taglio di traverso, entra dal lato del cursore
	tools.toggle_saw_dir()
	_update_status()
	var start := camera.unproject_position(piece.global_position + camera.global_transform.basis.x * 0.02 + camera.global_transform.basis.y * 0.05)
	tools.pointer_moved(start, Vector2.ZERO)
	await _frames(10)
	await _shot(shots, "vista_sega_orizzontale")
	tools.press(start)
	var undo0 := piece.undo_count()
	for i in 600:
		var rel := Vector2(40.0 if i % 2 == 0 else -40.0, 0.0)
		tools.pointer_moved(start + Vector2(rel.x * 0.5, 0.0), rel)
		if tools.saw_through():
			break
		if i % 4 == 0:
			await _frames(1)
	print("SEGA ORIZZONTALE: attraversato=%s, gesti %d -> %d" % [tools.saw_through(), undo0, piece.undo_count()])
	tools.release(start)
	await _frames(90)
	await _shot(shots, "vista_sega_orizzontale_fatto")
	get_tree().quit()


# Analisi dei limiti: per ogni forma il pezzo "intagliato perfettamente"
# (legno = grezzo ∩ forma), poi con 0,5 mm di legno in più ovunque e con 0,25 mm
# scavati in più. Mostra quanto errore viene dalla rappresentazione (griglia da
# 1,5 mm) e come reagiscono le misure.
func _analysis_test() -> void:
	await _frames(20)
	for s in GuideShapes.NAMES.size():
		piece.guide_shape = s
		piece.new_blank()
		piece.cycle_guide()
		while not piece.guide_ready:
			await _frames(5)
		var blank := piece.sdf.duplicate()
		var g: PackedFloat32Array = piece._guide
		for case: Array in [["perfetto", 0.0], ["+0,5 mm di legno", 0.5], ["-0,25 mm (scavato)", -0.25]]:
			var off: float = case[1] / (piece.voxel_size * 1000.0)
			for i in blank.size():
				piece.sdf[i] = clampf(maxf(blank[i], g[i] - off), -WoodPiece.BAND, WoodPiece.BAND)
			var r := piece.guide_report()
			var sr := piece.surface_report()
			print("ANALISI %s, %s | griglia: intatta %.1f%%, eccesso %.1f cm3, scarto %.2f mm, entro 0,75 %.0f%%, normali %.1f° | superficie vera: errore medio %.3f mm, entro 0,25 %.0f%%, entro 0,5 %.0f%%, oltre forma %.1f%%, da togliere %.1f%%, oltre max %.2f mm" % [
				GuideShapes.NAMES[s], case[0], r["intatto_pct"], r["eccesso_cm3"], r["scarto_mm"], r["entro_075mm_pct"], r["normali_gradi"],
				sr["errore_medio_mm"], sr["entro_025_pct"], sr["entro_05_pct"], sr["oltre_forma_pct"], sr["da_togliere_pct"], sr["oltre_max_mm"]])
		piece.cycle_guide()
		piece.cycle_guide()
	get_tree().quit()


# Prova del coltello in ortogonale (vista Sopra): una passata sul contorno in alto
# (deve spostarlo di ~2 mm in modo uniforme, per tutto lo spessore) e una in
# mezzo alla faccia (deve abbassarla di ~2 mm, piatta).
func _knife_ortho_test() -> void:
	var shots := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots = a.trim_prefix("--shots=")
	await _frames(30)
	snap_view(0)
	await _frames(45)
	tools.select_tool(ToolController.KNIFE)
	var vh := get_viewport().get_visible_rect().size.y
	var mm_per_px := camera.size / vh * 1000.0
	var c := camera.unproject_position(piece.global_position)
	var hit := func(sp: Vector2) -> bool:
		return not piece.raycast(camera.project_ray_origin(sp), camera.project_ray_normal(sp)).is_empty()
	# bordo in alto sullo schermo, misurato in alcune colonne
	var edge_y := func(x: float) -> float:
		var y := c.y
		while hit.call(Vector2(x, y - 0.25)):
			y -= 0.25
		return y
	var cols: Array[float] = []
	for k in 7:
		cols.append(c.x - 90.0 + 30.0 * k)
	var before: Array[float] = []
	for x in cols:
		before.append(edge_y.call(x))
	# una passata da sinistra a destra, partendo 2 px dentro il bordo
	var sp := Vector2(c.x - 140.0, float(edge_y.call(c.x - 140.0)) + 2.0)
	tools.pointer_moved(sp, Vector2.ZERO)
	await _frames(8)
	await _shot(shots, "coltello_1_bordo_anteprima")
	tools.press(sp)
	for i in 50:
		var np := sp + Vector2(6.0 * (i + 1), 0.0)
		tools.pointer_moved(np, np - sp - Vector2(6.0 * i, 0.0))
		if i % 5 == 0:
			await _frames(1)
	tools.release(sp + Vector2(300.0, 0.0))
	await _frames(30)
	var moved: Array[String] = []
	for k in cols.size():
		moved.append("%.1f" % ((float(edge_y.call(cols[k])) - before[k]) * mm_per_px))
	# per tutto lo spessore: raggi di lato (vista Davanti) non devono trovare legno sopra il nuovo bordo
	print("COLTELLO bordo: contorno spostato di %s mm (atteso ~2,2, uguale ovunque)" % ", ".join(moved))
	await _shot(shots, "coltello_2_bordo_fatto")
	# passata in mezzo alla faccia
	var fp := c + Vector2(-60.0, 25.0)
	var depth_at := func(sp2: Vector2) -> float:
		var res := piece.raycast(camera.project_ray_origin(sp2), camera.project_ray_normal(sp2))
		return INF if res.is_empty() else camera.project_ray_origin(sp2).distance_to(res["position"])
	var d0: float = depth_at.call(fp + Vector2(60.0, 0.0))
	tools.pointer_moved(fp, Vector2.ZERO)
	await _frames(8)
	await _shot(shots, "coltello_3_faccia_anteprima")
	tools.press(fp)
	for i in 25:
		tools.pointer_moved(fp + Vector2(6.0 * (i + 1), 0.0), Vector2(6.0, 0.0))
	tools.release(fp + Vector2(150.0, 0.0))
	await _frames(30)
	var d1: float = depth_at.call(fp + Vector2(60.0, 0.0))
	var d_side: float = depth_at.call(fp + Vector2(60.0, 20.0 / mm_per_px))
	print("COLTELLO faccia: abbassata di %.2f mm (atteso ~2,2); 2 cm più in là %.2f mm (atteso 0)" % [
		(d1 - d0) * 1000.0, (d_side - d0) * 1000.0])
	await _shot(shots, "coltello_4_faccia_fatto")
	snap_view(2)
	await _frames(45)
	await _shot(shots, "coltello_5_davanti")
	get_tree().quit()


# Prova della sega: clic subito dopo il cambio di vista (il pezzo sta ancora
# girando), taglio interrotto, cursore spostato di lato e ripreso.
# Misura: inclinazione del taglio rispetto allo schermo e se il secondo clic
# riprende lo stesso solco.
func _saw_test() -> void:
	var shots := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots = a.trim_prefix("--shots=")
	await _frames(30)
	tools.select_tool(ToolController.SAW)
	piece.cycle_guide() # sagoma visibile, come nel gioco
	for view: int in [0, 2, 5]:
		piece.new_blank()
		piece.set_goal_basis(Basis())
		camera.set_ortho(false)
		await _frames(40)
		snap_view(view)
		await _frames(2) # il pezzo sta ancora girando
		var sp := camera.unproject_position(piece.global_position + camera.global_transform.basis.x * 0.03)
		tools.pointer_moved(sp, Vector2.ZERO)
		await _frames(1)
		tools.press(sp)
		for i in 14: # un taglio a metà
			tools.pointer_moved(sp, Vector2(0.0, 30.0 if i % 2 == 0 else -30.0))
		var k0: Dictionary = tools._saw.duplicate()
		tools.release(sp)
		await _frames(40) # il pezzo arriva in posa
		# foto ravvicinata del taglio a metà, senza sega né striscia davanti
		tools.select_tool(ToolController.SAND)
		camera.zoom(5.0)
		await _frames(40)
		await _shot(shots, "sega_%s_meta" % VIEWS[view][0])
		camera.zoom(-5.0)
		tools.select_tool(ToolController.SAW)
		await _frames(40)
		var cb := camera.global_transform.basis
		var r_world := (piece.global_transform.basis * (k0["r"] as Vector3)).normalized()
		var tilt := rad_to_deg(acos(clampf(absf(r_world.dot(cb.x)), 0.0, 1.0)))
		# secondo clic 2 mm di lato: deve riprendere lo stesso solco e la stessa profondità
		var p_side := piece.to_global(k0["p0"]) + r_world * 0.002 + cb.y * 0.01
		var sp2 := camera.unproject_position(p_side)
		tools.pointer_moved(sp2, Vector2.ZERO)
		await _frames(1)
		tools.press(sp2)
		var k1: Dictionary = tools._saw.duplicate()
		var same := not k1.is_empty() and (k1["p0"] as Vector3).is_equal_approx(k0["p0"])
		var through := false
		for i in 900:
			tools.pointer_moved(sp2, Vector2(0.0, 30.0 if i % 2 == 0 else -30.0))
			if tools.saw_through():
				through = true
				break
			if i % 6 == 0:
				await _frames(1)
		tools.release(sp2)
		await _frames(60)
		print("SEGA vista %s: inclinazione %.2f° | ripresa stesso solco=%s (profondità %.1f -> %.1f mm) | attraversato=%s" % [
			VIEWS[view][0], tilt, same, float(k0["depth"]) * 1000.0,
			(float(k1["depth"]) if not k1.is_empty() else 0.0) * 1000.0, through])
		await _shot(shots, "sega_%s" % VIEWS[view][0])
	# girare il pezzo mentre si sega, poi riprendere il solco da un'altra angolazione
	piece.new_blank()
	camera.set_ortho(false)
	snap_view(0)
	await _frames(45)
	var cbs := camera.global_transform.basis
	var s0 := camera.unproject_position(piece.global_position + cbs.x * 0.02)
	tools.pointer_moved(s0, Vector2.ZERO)
	await _frames(2)
	tools.press(s0)
	for i in 8:
		tools.pointer_moved(s0, Vector2(0.0, 30.0 if i % 2 == 0 else -30.0))
	var ka: Dictionary = tools._saw.duplicate()
	var turned := _can_turn()
	piece.rotate_step(cbs.y, 0.6) # come trascinare col tasto destro (o con Alt) durante il taglio
	await _frames(40)
	await _shot(shots, "sega_girata_durante")
	for i in 8:
		tools.pointer_moved(s0, Vector2(30.0 if i % 2 == 0 else -30.0, 0.0))
	var kb: Dictionary = tools._saw.duplicate()
	tools.release(s0)
	await _frames(20)
	# clic dentro il solco già fatto, visto dalla nuova angolazione
	var inside := piece.to_global((kb["p0"] as Vector3) + (kb["f"] as Vector3) * (float(kb["depth"]) - 0.006))
	var s1 := camera.unproject_position(inside)
	tools.pointer_moved(s1, Vector2.ZERO)
	await _frames(2)
	tools.press(s1)
	var kc: Dictionary = tools._saw.duplicate()
	tools.release(s1)
	print("SEGA girando: rotazione ammessa=%s | piano invariato=%s | profondità %.1f -> %.1f mm | ripresa da un'altra angolazione=%s" % [
		turned, (ka["r"] as Vector3).is_equal_approx(kb["r"]), float(ka["depth"]) * 1000.0, float(kb["depth"]) * 1000.0,
		not kc.is_empty() and (kc["p0"] as Vector3).is_equal_approx(kb["p0"])])
	get_tree().quit()


# Prova della carta vetrata: solchi da sgorbia sulla faccia sopra, poi carta
# grossa e fine come un giocatore (circa 20 + 10 secondi di strofinate).
# Misura: creste rimaste, legno tolto e celle "riempite" (devono essere zero).
func _sand_test() -> void:
	var shots := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots = a.trim_prefix("--shots=")
	await _frames(20)
	var top := piece.top_y()
	# solchi paralleli larghi 9 mm, profondi 2 mm, ogni 7 mm: creste nette
	for k in 9:
		var x := -0.03 + k * 0.007
		piece.carve_capsule(Vector3(x, top + 0.0045 - 0.002, -0.035), Vector3(x, top + 0.0045 - 0.002, 0.035), 0.0045)
	piece.end_stroke()
	await _frames(30)
	var before := piece.sdf.duplicate()
	print("CARTA prima: solchi %s | zona liscia %s" % [_sand_profile(top, -0.026, 0.024), _sand_profile(top, 0.045, 0.07)])
	camera.setup(piece.to_global(Vector3(0.0, top, 0.0)))
	camera.zoom(2.0)
	await _frames(30)
	await _shot(shots, "carta_1_solchi")
	var inv := piece.global_transform.affine_inverse()
	for pass_i: int in 2:
		var gr: Array = ToolController.GRITS[pass_i]
		var cost_us := 0
		var calls := 0
		var steps := 600 if pass_i == 0 else 300 # 30 strofinate al secondo
		for s in steps:
			# zig-zag sopra la zona dei solchi, come la mano che strofina
			var t := float(s) / steps
			var x := -0.03 + 0.1 * (0.5 + 0.5 * sin(t * TAU * 6.0))
			var z := -0.025 + 0.05 * t
			var hit := piece.raycast(piece.to_global(Vector3(x, top + 0.05, z)), -piece.global_transform.basis.y)
			if hit.is_empty():
				continue
			var t0 := Time.get_ticks_usec()
			piece.sand(inv * (hit["position"] as Vector3), gr[0], gr[1], gr[2], gr[3], gr[4])
			cost_us += Time.get_ticks_usec() - t0
			calls += 1
			if s % 20 == 0:
				await _frames(1)
		print("CARTA dopo grana %s: solchi %s | zona liscia %s | %.1f ms per passata" % [ToolController.GRIT_NAMES[pass_i],
				_sand_profile(top, -0.026, 0.024), _sand_profile(top, 0.045, 0.07), cost_us / 1000.0 / maxi(calls, 1)])
	var added := 0
	var removed := 0
	for i in before.size():
		if piece.sdf[i] < before[i] - 1e-6:
			added += 1
		if before[i] < 0.0 and piece.sdf[i] >= 0.0:
			removed += 1
	print("CARTA: celle riempite %d (devono essere 0), legno tolto %.2f cm3" % [
		added, removed * pow(piece.voxel_size, 3) * 1e6])
	await _frames(30)
	await _shot(shots, "carta_2_levigato")
	get_tree().quit()


# Altezza della superficie lungo una riga che attraversa i solchi: min, max e
# differenza (creste rimaste), in mm rispetto alla faccia sopra originale.
func _sand_profile(top: float, x0: float, x1: float) -> String:
	var lo := INF
	var hi := -INF
	for k in 80:
		var x := x0 + (x1 - x0) * k / 79.0
		var hit := piece.raycast(piece.to_global(Vector3(x, top + 0.05, 0.0)), -piece.global_transform.basis.y)
		if hit.is_empty():
			continue
		var y: float = (piece.to_local(hit["position"]).y - top) * 1000.0
		lo = minf(lo, y)
		hi = maxf(hi, y)
	return "da %.2f a %.2f mm (dislivello %.2f mm)" % [lo, hi, hi - lo]


# Foto dei segni a matita: faccia sopra abbassata a 3 mm dal bordo della coppa,
# una conca scavata a metà, curve di livello, numero accanto al cursore, coltello.
func _marks_test() -> void:
	var shots := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots = a.trim_prefix("--shots=")
	while not piece.guide_ready:
		await _frames(5)
	piece.cycle_guide()
	_update_status()
	piece.carve_slab(Vector3(0.0, 0.03, 0.0), Vector3.UP, Vector3.RIGHT, Vector3.BACK, 0.01, 0.12, 0.08)
	piece.carve_ellipsoid(Vector3(0.052, 0.027, 0.0), Basis(), Vector3(0.03, 0.016, 0.019))
	await _frames(30)
	await _shot(shots, "segni_1_banco")
	var bowl := piece.to_global(Vector3(0.052, 0.012, 0.0))
	camera.setup(bowl)
	camera.zoom(3.0)
	tools.select_tool(ToolController.GOUGE)
	await _frames(30)
	for spot: Vector3 in [Vector3(0.052, 0.02, 0.0), Vector3(0.07, 0.02, 0.008)]:
		var sp := camera.unproject_position(piece.to_global(spot))
		tools.pointer_moved(sp, Vector2.ZERO)
		await _frames(10)
		await _shot(shots, "segni_2_coppa_%d" % int(spot.x * 1000.0))
	tools.select_tool(ToolController.KNIFE)
	var sp2 := camera.unproject_position(piece.to_global(Vector3(-0.02, 0.02, 0.006)))
	camera.setup(piece.to_global(Vector3(-0.02, 0.02, 0.0)))
	camera.zoom(3.0)
	await _frames(30)
	sp2 = camera.unproject_position(piece.to_global(Vector3(-0.02, 0.02, 0.006)))
	for i in 8:
		tools.pointer_moved(sp2 + Vector2(i * 3.0, 0.0), Vector2(3.0, 0.0))
		await _frames(2)
	await _frames(10)
	await _shot(shots, "segni_3_coltello")
	get_tree().quit()


# Foto del cucchiaio campione (la sagoma ricavata dal legno), da più lati.
func _reference_test() -> void:
	var shots := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots = a.trim_prefix("--shots=")
		if a.begins_with("--forma="):
			piece.guide_shape = maxi(GuideShapes.NAMES.find(a.trim_prefix("--forma=")), 0)
			piece.new_blank()
	while not piece.guide_ready:
		await _frames(5)
	piece.toggle_reference()
	tools.visible = false
	await _frames(30)
	await _shot(shots, "campione_1_banco")
	var ref: MeshInstance3D = piece._reference
	var rest := ref.transform
	var center := ref.global_transform * ref.mesh.get_aabb().get_center()
	camera.setup(center)
	camera.zoom(2.5)
	await _frames(40)
	await _shot(shots, "campione_2_vicino")
	# ruoto il campione sul posto perché la faccia voluta guardi la telecamera
	# (inclinata di 38°): dall'alto, di profilo, dal dorso
	for v: Array in [["3_sopra", Basis(Vector3.RIGHT, deg_to_rad(52.0))],
			["4_profilo", Basis(Vector3.RIGHT, deg_to_rad(-38.0))],
			["5_dorso", Basis(Vector3.RIGHT, deg_to_rad(52.0 + 180.0))]]:
		# per le foto: lunghezza da sinistra a destra, come il pezzo sul banco
		var b: Basis = v[1]
		var pivot := ref.mesh.get_aabb().get_center()
		ref.transform = Transform3D(b, center - b * pivot)
		await _frames(20)
		await _shot(shots, "campione_" + v[0])
	ref.transform = rest
	get_tree().quit()


# Prova di gioco completa: un giocatore automatico intaglia il cucchiaio.
func _spoon_test() -> void:
	var shots := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots = a.trim_prefix("--shots=")
	seed(11)
	var bot: Node = load("res://scripts/tests/spoon_bot.gd").new()
	add_child(bot)
	await bot.run(self, shots)
	get_tree().quit()


# Stesse passate di coltello con le tre qualità grafiche: tempo medio per frame e GPU.
func _perf_test(top: float) -> void:
	for q: int in [2, 1, 0]:
		set_quality(q)
		await _frames(30)
		var idle_gpu := 0.0
		for i in 30:
			await _frames(1)
			idle_gpu += _gpu_ms()
		tools.select_tool(ToolController.KNIFE)
		var t0 := Time.get_ticks_msec()
		var gpu := 0.0
		var frames := 0
		for s in 3:
			var z := 0.045 - s * 0.012 - q * 0.002
			var prev := _screen(Vector3(-0.09, top, z))
			tools.pointer_moved(prev, Vector2.ZERO)
			tools.press(prev)
			for i in range(1, 31):
				var p := _screen(Vector3(-0.09 + 0.08 * i / 30.0, top, z))
				tools.pointer_moved(p, p - prev)
				prev = p
				await _frames(1)
				gpu += _gpu_ms()
				frames += 1
			tools.release(prev)
		print("PERF qualità %s: a riposo GPU %.1f ms | mentre si intaglia: %.1f ms per frame, GPU %.1f ms" % [
			QUALITY_NAMES[q], idle_gpu / 30.0, float(Time.get_ticks_msec() - t0) / frames, gpu / frames])


func _report(phase: String) -> void:
	print("[%6.1f s] %s: FPS %d, GPU %.1f ms, process %.1f ms, fisica %.1f ms, draw call %d, legno %.1f ms, collisioni %.1f ms, trucioli %d" % [
		Time.get_ticks_msec() / 1000.0, phase, Engine.get_frames_per_second(), _gpu_ms(),
		Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		piece.avg_edit_ms, piece.last_collision_ms, chips.count()])


func _screen(local_point: Vector3) -> Vector2:
	return camera.unproject_position(piece.to_global(local_point))


# Clic (o pressione lunga di `hold` frame) su un punto del pezzo.
func _click(local_point: Vector3, hold: int) -> void:
	var sp := _screen(local_point)
	tools.pointer_moved(sp, Vector2.ZERO)
	tools.press(sp)
	if hold > 0:
		await _frames(hold)
	tools.release(sp)


func _drag(a_local: Vector3, b_local: Vector3, steps: int) -> void:
	var prev := _screen(a_local)
	tools.pointer_moved(prev, Vector2.ZERO)
	tools.press(prev)
	for i in range(1, steps + 1):
		var p := _screen(a_local.lerp(b_local, float(i) / steps))
		tools.pointer_moved(p, p - prev)
		prev = p
		await _frames(1)
	tools.release(prev)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _shot(dir: String, shot_name: String) -> void:
	if dir == "":
		return
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(dir)
	var path := dir.path_join(shot_name + ".png")
	img.save_png(path)
	print("screenshot: ", path)
