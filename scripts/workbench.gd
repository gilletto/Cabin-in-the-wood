extends Node3D
## Workbench scene: connects the view, the piece of wood, the tools,
## the shavings and the interface, and dispatches mouse and keyboard commands.

const BenchCamera := preload("res://scripts/bench_camera.gd")
const WoodPiece := preload("res://scripts/wood/wood_piece.gd")
const ToolController := preload("res://scripts/tools/tool_controller.gd")
const ChipSystem := preload("res://scripts/fx/chip_system.gd")
const Hud := preload("res://scripts/ui/hud.gd")
const Sfx := preload("res://scripts/fx/sfx.gd")
const GuideShapes := preload("res://scripts/wood/guide_shapes.gd")
const LookPresets := preload("res://scripts/level/look_presets.gd")

const QUALITY_NAMES := ["Low", "Medium", "High"]
## 3D-editor-style views: [name, piece face towards you, piece side at the top of the screen].
## The last one (3/4) is the starting pose.
const VIEWS := [
	["Top", Vector3(0, 1, 0), Vector3(0, 0, -1)],
	["Bottom", Vector3(0, -1, 0), Vector3(0, 0, 1)],
	["Front", Vector3(0, 0, 1), Vector3(0, 1, 0)],
	["Back", Vector3(0, 0, -1), Vector3(0, 1, 0)],
	["Left", Vector3(-1, 0, 0), Vector3(0, 1, 0)],
	["Right", Vector3(1, 0, 0), Vector3(0, 1, 0)],
	["3/4", Vector3.ZERO, Vector3.ZERO],
]
const STEP_ANGLE := PI / 12.0 ## 15° for the arrow keys
const GUIDE_NAMES := ["off", "visible", "visible and protected"]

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
var _alt_rotating := false ## rotation with Alt + left button (trackpad)
var _panning := false
var _perf_timer := 0.0
## Graphic styles (F6). The bench handles them only when it is the main scene:
## inside the cabin cabin.gd takes care of it (and also updates look_name).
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
	elif "--reference" in OS.get_cmdline_user_args():
		_reference_test.call_deferred()
	elif "--marks" in OS.get_cmdline_user_args():
		_marks_test.call_deferred()
	elif "--sandpaper" in OS.get_cmdline_user_args():
		_sand_test.call_deferred()
	elif "--saw" in OS.get_cmdline_user_args():
		_saw_test.call_deferred()
	elif "--knife" in OS.get_cmdline_user_args():
		_knife_ortho_test.call_deferred()
	elif "--analysis" in OS.get_cmdline_user_args():
		_analysis_test.call_deferred()
	elif "--looks" in OS.get_cmdline_user_args() and _standalone:
		_looks_test.call_deferred()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		match mb.button_index:
			MOUSE_BUTTON_LEFT:
				# trackpad: Alt + drag = rotate (Alt + Shift = move), as in Blender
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
				# also while sawing: the cut plane turns with the piece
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
		# while sawing, Alt (trackpad) or the right button turn the piece instead of sawing
		var saw_turn := tools.is_sawing() and (_rotating or mm.alt_pressed)
		if _rotating or saw_turn:
			if mm.shift_pressed:
				piece.move_by(camera.global_transform.basis, mm.relative)
			else:
				# free rotation: back to perspective, as in 3D editors
				camera.set_ortho(false)
				piece.rotate_by(camera.global_transform.basis, mm.relative)
		elif _panning:
			camera.pan(mm.relative)
		tools.pointer_moved(mm.position, Vector2.ZERO if saw_turn else mm.relative)
	# trackpad: pinch = zoom; two fingers = zoom (with Shift it pans the view)
	elif event is InputEventMagnifyGesture:
		camera.zoom(((event as InputEventMagnifyGesture).factor - 1.0) * 8.0)
	elif event is InputEventPanGesture:
		var pg := event as InputEventPanGesture
		if pg.shift_pressed:
			camera.pan(-pg.delta * 6.0)
		else:
			camera.zoom(-pg.delta.y * 0.5)
	elif event is InputEventKey and (event as InputEventKey).keycode == KEY_SHIFT:
		# Shift held: thin pass for knives and gouge
		tools.fine = event.is_pressed()
	elif event is InputEventKey and event.is_pressed() and not event.is_echo():
		var k := event as InputEventKey
		if k.keycode >= KEY_1 and k.keycode <= KEY_8:
			tools.select_tool(k.keycode - KEY_1)
		elif k.keycode == KEY_Z:
			# Z (or Ctrl+Z): one step back; holding Z keeps rewinding.
			# Not during a gesture: halfway through a saw cut the wood would go
			# back but the blade would stay at the bottom, leaving the kerf half empty.
			if not tools.is_busy():
				_rewind_step()
			_rewind_hold = 0.0
		elif k.keycode == KEY_T:
			tools.toggle_grit()
			_update_status()
		# numeric keypad as in Blender: 7 top, 1 front, 3 right,
		# with Ctrl the opposite face; 5 = 3/4 view
		elif k.keycode == KEY_KP_7:
			snap_view(1 if k.ctrl_pressed else 0)
		elif k.keycode == KEY_KP_1:
			snap_view(3 if k.ctrl_pressed else 2)
		elif k.keycode == KEY_KP_3:
			snap_view(4 if k.ctrl_pressed else 5)
		elif k.keycode == KEY_KP_5:
			snap_view(6)
		# arrows: 15° steps (Ctrl = 90°); Shift + ←/→ rolls in the screen plane,
		# so the piece stands up or lies down without losing the view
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
			# another shape to carve, on a new raw piece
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
			# inside the cabin looks is null: cabin.gd handles F6
			looks.next()
			look_name = looks.current_name()
			show_toast(tr("Graphic style: %s") % look_name)
			_update_status()
		elif k.keycode == KEY_H:
			hud.toggle_help()


## Stopwatch (K): to measure how long it takes to carve a shape.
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
	# continuous rewind: after half a second with Z held, faster and faster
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


## Graphics quality. Medium and Low render the 3D at reduced resolution and
## upscale it with AMD FSR 1.0 (sharp and light); the interface stays at full
## resolution. Low also turns off ambient occlusion and glow.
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
	# in Low the photo-based styles read only the colour (no normal map)
	if looks != null:
		looks.set_quality(quality)
	_update_status()


# With the guide on, next to the cursor: how much wood is missing to the final shape
# at that point (to know how deep to hollow the bowl, how much to remove with the knife).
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
	# knives and gouge: what this pass will leave (like the coloured preview)
	var left := tools.pass_left * 1000.0
	var sanding := tools.current == ToolController.SAND or tools.current == ToolController.SCRAPER
	# a single tolerance for the whole game (see WoodPiece.TOL_ON / TOL_OVER):
	# within 0.6 mm above or 1 mm below the shape you are "on the shape"
	var on := WoodPiece.TOL_ON * 1000.0
	var over := WoodPiece.TOL_OVER * 1000.0
	if sanding and not is_nan(left) and left < -over:
		hud.set_cursor_info(tr("here you wear down the shape"), pos, Color(1.0, 0.45, 0.4))
	elif mm > on and not is_nan(left) and left < on and not sanding:
		if left < -over:
			hud.set_cursor_info(tr("%.1f mm missing") % mm + "\n" + tr("this pass overshoots by %.1f mm") % -left, pos, Color(1.0, 0.45, 0.4))
		else:
			hud.set_cursor_info(tr("%.1f mm missing") % mm + "\n" + tr("last pass"), pos, Color(1.0, 0.7, 0.35))
	elif mm > 15.0:
		hud.set_cursor_info(tr("more than 15 mm missing"), pos, Color(0.95, 0.75, 0.65))
	elif mm > on:
		hud.set_cursor_info(tr("%.1f mm missing") % mm, pos, Color(0.75, 0.85, 1.0) if mm > 3.0 else Color(1.0, 0.9, 0.55))
	elif mm >= -over:
		hud.set_cursor_info(tr("on the shape"), pos, Color(0.6, 1.0, 0.6))
	else:
		hud.set_cursor_info(tr("too much: %.1f mm") % -mm, pos, Color(1.0, 0.45, 0.4))


## Aligns the piece to a view: the chosen face looks straight at you
## (perpendicular to the view), with the given side at the top of the screen.
## The piece can be turned: with free hands, or while sawing (to look at the
## cut from another side: the saw plane is attached to the piece and turns with it).
func _can_turn() -> bool:
	return not tools.is_busy() or tools.is_sawing()


func snap_view(i: int) -> void:
	if not _can_turn():
		return
	var v: Array = VIEWS[i]
	var face: Vector3 = v[1]
	# the face views are orthographic (you aim straight); the 3/4 is in perspective
	camera.set_ortho(face != Vector3.ZERO)
	_update_status()
	if face == Vector3.ZERO:
		piece.set_goal_basis(Basis()) # 3/4: the starting pose on the bench
		return
	var up: Vector3 = v[2]
	var local := Basis(up.cross(face), up, face) # right, up, towards you (in the piece)
	var cb := camera.global_transform.basis
	var world := Basis(cb.x, cb.y, cb.z) # right, up, towards you (on the screen)
	piece.set_goal_basis(world * local.transposed())


## Rolls the piece in the screen plane (around the line of sight):
## positive = clockwise. The face towards you stays the same.
func roll_step(angle: float) -> void:
	if not _can_turn():
		return
	piece.rotate_step(camera.global_transform.basis.z, -angle)


func _rewind_step() -> void:
	if piece.undo():
		sfx.play("tap", -14.0, 0.02)
	_update_status()


func _update_status() -> void:
	var guide: String = tr(GUIDE_NAMES[piece.guide_mode])
	if piece.guide_mode != 0 and not piece.guide_ready:
		guide += " " + tr("(preparing...)")
	var legend := ""
	if piece.guide_mode != 0:
		legend = "\n" + tr("Marks: pencil = outline, blue lines = every 1.5 mm to the shape, red = too much")
	var line1 := tr("Shape (M): %s    Rewind (hold Z): %d steps    Sandpaper (T): grit %s    View (P): %s") % [
		tr(GuideShapes.NAMES[piece.guide_shape]), piece.undo_count(), tr(ToolController.GRIT_NAMES[tools.grit]),
		tr("orthographic") if camera.ortho else tr("perspective")]
	var line2 := tr("Guide (G): %s    Saw (V): %s    Graphics quality (F4): %s    Style (F6): %s") % [
		guide, tr("horizontal") if tools.saw_horizontal else tr("vertical"), tr(QUALITY_NAMES[quality]), look_name]
	hud.set_status(line1 + "\n" + line2 + legend)


# The counter says how long it takes to recompute the wood after each gesture.
# The budget is about 4-5 ms out of the 16.6 ms of a 60 fps frame.
func _perf_text() -> String:
	var avg := piece.avg_edit_ms
	var verdict := "ok for GDScript" if avg < 5.0 else "over budget: C++ candidate"
	return "Wood working: last %.1f ms   mean %.1f ms   peak %.1f ms   (%s)\nCollisions %.1f ms   GPU %.1f ms   FPS %d   triangles %d   shavings %d   voxel %.1f mm" % [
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


# The CC0 textures in assets/textures/ are no longer applied on their own: they are used by
# the graphic styles (F6, scripts/level/look_presets.gd), which add them as detail
# on top of the procedural shaders only in the realistic styles.

## F6 in the help (H): the line is added here, under the quality one.
func _add_help_line() -> void:
	var help := hud.get("_help") as Label
	if help != null and not "F6" in help.text:
		help.text = help.text.replace(tr("F4: graphics quality"), tr("F4: graphics quality") + "\n" + tr("F6: graphic style (comparison)"))


## Short message at the top centre (the bench alone has no cabin "toasts").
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


# --- Graphic styles comparison -----------------------------------------------------
# godot --path . -- --looks --shots=<folder>   (bench alone: shots c and d)
# In the cabin (res://scenes/cabin.tscn) cabin.gd drives the shots, using
# looks_pose() and looks_carve() below.

## Piece pose for the shots: the top face and the curved flank with the bark
## (the piece is a split half-log, bark below) in view together.
func looks_pose() -> void:
	camera.set_ortho(false)
	camera.reset_view()
	camera.zoom(2.0)
	piece.set_goal_pose(Basis(Vector3.UP, deg_to_rad(-28.0)) * Basis(Vector3.RIGHT, deg_to_rad(-24.0)))
	_looks_hide_tools()


## A few always-identical passes: axe and knife strokes along the near edge
## (they cut the bark) and gouge on the top face (shows the grain inside).
## Once only, before switching from one style to another: the shots get compared.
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


## No tool previews in the shots: sandpaper and cursor off the piece.
func _looks_hide_tools() -> void:
	tools.select_tool(ToolController.SAND)
	tools.pointer_moved(Vector2(4.0, 4.0), Vector2.ZERO)


func _looks_test() -> void:
	var shots := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots = a.trim_prefix("--shots=")
	var start := looks.current
	print("STYLES: start (bench alone)")
	hud.visible = false
	await _frames(60)
	looks_pose()
	await _frames(45)
	for i in LookPresets.NAMES.size():
		await _looks_shot(shots, i, "c_bench")
	await looks_carve()
	looks_pose()
	await _frames(45)
	for i in LookPresets.NAMES.size():
		await _looks_shot(shots, i, "d_carving")
	looks.apply(0)
	print("STYLES: %s; values different from the start with style 0: %d (must be 0)" % [looks.summary(), looks.count_differences()])
	looks.apply(start)
	print("STYLES: end")
	get_tree().quit()


func _looks_shot(shots: String, i: int, shot_name: String) -> void:
	looks.apply(i)
	look_name = looks.current_name()
	await _frames(60) # about one second: lights, textures and shaders settle
	print("STYLES shot %s, style %d (%s)" % [shot_name, i, look_name])
	await _shot(shots, "look%d_%s" % [i, shot_name])


# --- Automatic test -------------------------------------------------------------
# godot --path . -- --autotest --shots=<folder> [--perf]
# Uses all the tools as the mouse would, saves screenshots and prints the timings.

func _autotest() -> void:
	var shots := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots = a.trim_prefix("--shots=")
	seed(7)
	await _frames(90)
	await _shot(shots, "01_start")
	var top := piece.top_y()
	if "--perf" in OS.get_cmdline_user_args():
		await _perf_test(top)
		get_tree().quit()
		return
	_report("at rest")
	tools.select_tool(ToolController.CHISEL)
	for i in 16:
		await _click(Vector3(randf_range(-0.08, -0.01), top, randf_range(-0.04, 0.04)), 0)
		await _frames(3)
	tools.select_tool(ToolController.AXE)
	for i in 3:
		await _click(Vector3(-0.1, top, randf_range(-0.03, 0.03)), 30)
		await _frames(5)
	await _frames(60)
	_report("after axe and chisel")
	await _shot(shots, "02_axe_chisel")
	tools.select_tool(ToolController.KNIFE)
	# preview: I move the cursor over the piece without clicking, then halfway through a pass
	var prev := _screen(Vector3(-0.09, top, 0.03))
	for i in 8:
		var p := _screen(Vector3(-0.09 + i * 0.004, top, 0.03))
		tools.pointer_moved(p, p - prev)
		prev = p
		await _frames(1)
	await _frames(5)
	await _shot(shots, "03a_knife_preview")
	tools.press(prev)
	for i in 12:
		var p := _screen(Vector3(-0.062 + i * 0.003, top, 0.03))
		tools.pointer_moved(p, p - prev)
		prev = p
		await _frames(1)
	print("Knife halfway through a pass: ", tools.debug_state())
	await _shot(shots, "03b_knife_cutting")
	tools.release(prev)
	for s in 5:
		var z := 0.06 - s * 0.003
		await _drag(Vector3(-0.1, top, z), Vector3(-0.01, top, z), 30)
	tools.select_tool(ToolController.GOUGE)
	for s in 7:
		var z := -0.018 + s * 0.006
		await _drag(Vector3(0.03, top, z), Vector3(0.075, top, z), 26)
	await _frames(40)
	_report("after knife and gouge")
	await _shot(shots, "03_knife_gouge")
	# protected guide: roughing around the spoon without touching it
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
	_report("protected guide")
	await _shot(shots, "04_guide")
	tools.select_tool(ToolController.SAW)
	var saw_at := _screen(Vector3(0.1, top, 0.0))
	tools.pointer_moved(saw_at, Vector2.ZERO)
	tools.press(saw_at)
	for k in 220:
		tools.pointer_moved(saw_at, Vector2(0.0, 36.0 if k % 2 == 0 else -36.0))
		await _frames(1)
	tools.release(saw_at)
	await _frames(150)
	_report("after the saw")
	await _shot(shots, "05_saw")
	# rotation smoothness: same push every frame, I measure how much the piece rotates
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
	print("ROTATION degrees per frame: min %.2f, mean %.2f, max %.2f" % [lo, sum / steps.size(), hi])
	piece.reset_pose()
	await _frames(40)
	camera.zoom(3.0)
	piece.rotate_by(camera.global_transform.basis, Vector2(0.0, -150.0))
	await _frames(40)
	await _shot(shots, "06_rotated")
	piece.rotate_by(camera.global_transform.basis, Vector2(260.0, 120.0))
	await _frames(40)
	await _shot(shots, "07_rotated_below")
	print("AUTOTEST ms: last %.2f, mean %.2f, full rebuild %.1f, triangles %d, shavings %d, offcuts %d" % [
		piece.last_edit_ms, piece.avg_edit_ms, piece.last_rebuild_ms,
		piece.triangle_count, chips.count(), get_tree().get_nodes_in_group("offcuts").size()])
	get_tree().quit()


# Quick test of the views: aligns the piece to each view, checks that the
# chosen face looks straight at the view and saves a photo per view.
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
			print("VIEW %s: deviation from the line of sight %.2f°" % [v[0], rad_to_deg(world_face.angle_to(toward))])
		await _shot(shots, "view_%d_%s" % [i, String(v[0]).replace("/", "-")])
	piece.rotate_step(camera.global_transform.basis.y, STEP_ANGLE)
	await _frames(45)
	await _shot(shots, "view_arrows_15")
	# orthographic view: the saw plane must appear as a vertical line
	# (same x on the screen in depth and in height), everywhere on the screen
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
		print("SAW orthographic=%s, cut at %+.2f m: screen drift %.2f px" % [camera.ortho, side, xs.max() - xs.min()])
	var sp := camera.unproject_position(piece.global_position + r * 0.06 + Vector3.UP * 0.02)
	tools.pointer_moved(sp, Vector2.ZERO)
	await _frames(10)
	await _shot(shots, "view_saw_orthographic")
	camera.set_ortho(false)
	await _frames(10)
	for side: float in [-0.08, 0.08]:
		var p := piece.global_position + r * side
		var xs: Array[float] = []
		for o: Vector3 in [Vector3.ZERO, Vector3.UP * 0.05, -Vector3.UP * 0.05, w * 0.1, -w * 0.1]:
			xs.append(camera.unproject_position(p + o).x)
		print("SAW orthographic=%s, cut at %+.2f m: screen drift %.2f px" % [camera.ortho, side, xs.max() - xs.min()])
	await _shot(shots, "view_saw_perspective")
	# piece standing: Top view + 90° in the screen plane
	snap_view(0)
	roll_step(PI * 0.5)
	await _frames(45)
	var gb := piece.global_transform.basis
	print("STANDING: top face towards the view %.2f°, long axis vertical on the screen %.2f°" % [
		rad_to_deg((gb * Vector3.UP).angle_to(camera.global_transform.basis.z)),
		rad_to_deg(acos(clampf(absf((gb * Vector3.RIGHT).normalized().dot(camera.global_transform.basis.y)), 0.0, 1.0)))])
	await _shot(shots, "view_standing")
	# horizontal saw on the standing piece: crosswise cut, enters from the cursor side
	tools.toggle_saw_dir()
	_update_status()
	var start := camera.unproject_position(piece.global_position + camera.global_transform.basis.x * 0.02 + camera.global_transform.basis.y * 0.05)
	tools.pointer_moved(start, Vector2.ZERO)
	await _frames(10)
	await _shot(shots, "view_saw_horizontal")
	tools.press(start)
	var undo0 := piece.undo_count()
	for i in 600:
		var rel := Vector2(40.0 if i % 2 == 0 else -40.0, 0.0)
		tools.pointer_moved(start + Vector2(rel.x * 0.5, 0.0), rel)
		if tools.saw_through():
			break
		if i % 4 == 0:
			await _frames(1)
	print("HORIZONTAL SAW: through=%s, gestures %d -> %d" % [tools.saw_through(), undo0, piece.undo_count()])
	tools.release(start)
	await _frames(90)
	await _shot(shots, "view_saw_horizontal_done")
	get_tree().quit()


# Limits analysis: for each shape the "perfectly carved" piece
# (wood = raw ∩ shape), then with 0.5 mm of extra wood everywhere and with 0.25 mm
# of extra hollowing. Shows how much error comes from the representation (1.5 mm
# grid) and how the measurements react.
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
		for case: Array in [["perfect", 0.0], ["+0.5 mm of wood", 0.5], ["-0.25 mm (hollowed)", -0.25]]:
			var off: float = case[1] / (piece.voxel_size * 1000.0)
			for i in blank.size():
				piece.sdf[i] = clampf(maxf(blank[i], g[i] - off), -WoodPiece.BAND, WoodPiece.BAND)
			var r := piece.guide_report()
			var sr := piece.surface_report()
			print("ANALYSIS %s, %s | grid: intact %.1f%%, excess %.1f cm3, deviation %.2f mm, within 0.75 %.0f%%, normals %.1f° | true surface: mean error %.3f mm, within 0.25 %.0f%%, within 0.5 %.0f%%, beyond shape %.1f%%, to remove %.1f%%, beyond max %.2f mm" % [
				GuideShapes.NAMES[s], case[0], r["intact_pct"], r["excess_cm3"], r["deviation_mm"], r["within_075mm_pct"], r["normals_deg"],
				sr["mean_error_mm"], sr["within_025_pct"], sr["within_05_pct"], sr["beyond_shape_pct"], sr["to_remove_pct"], sr["beyond_max_mm"]])
		piece.cycle_guide()
		piece.cycle_guide()
	get_tree().quit()


# Knife test in orthographic (Top view): one pass on the top outline
# (must shift it by ~2 mm uniformly, through the whole thickness) and one in
# the middle of the face (must lower it by ~2 mm, flat).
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
	# top edge on the screen, measured in some columns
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
	# one pass from left to right, starting 2 px inside the edge
	var sp := Vector2(c.x - 140.0, float(edge_y.call(c.x - 140.0)) + 2.0)
	tools.pointer_moved(sp, Vector2.ZERO)
	await _frames(8)
	await _shot(shots, "knife_1_edge_preview")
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
	# through the whole thickness: side rays (Front view) must find no wood above the new edge
	print("KNIFE edge: outline moved by %s mm (expected ~2.2, same everywhere)" % ", ".join(moved))
	await _shot(shots, "knife_2_edge_done")
	# pass in the middle of the face
	var fp := c + Vector2(-60.0, 25.0)
	var depth_at := func(sp2: Vector2) -> float:
		var res := piece.raycast(camera.project_ray_origin(sp2), camera.project_ray_normal(sp2))
		return INF if res.is_empty() else camera.project_ray_origin(sp2).distance_to(res["position"])
	var d0: float = depth_at.call(fp + Vector2(60.0, 0.0))
	tools.pointer_moved(fp, Vector2.ZERO)
	await _frames(8)
	await _shot(shots, "knife_3_face_preview")
	tools.press(fp)
	for i in 25:
		tools.pointer_moved(fp + Vector2(6.0 * (i + 1), 0.0), Vector2(6.0, 0.0))
	tools.release(fp + Vector2(150.0, 0.0))
	await _frames(30)
	var d1: float = depth_at.call(fp + Vector2(60.0, 0.0))
	var d_side: float = depth_at.call(fp + Vector2(60.0, 20.0 / mm_per_px))
	print("KNIFE face: lowered by %.2f mm (expected ~2.2); 2 cm further on %.2f mm (expected 0)" % [
		(d1 - d0) * 1000.0, (d_side - d0) * 1000.0])
	await _shot(shots, "knife_4_face_done")
	snap_view(2)
	await _frames(45)
	await _shot(shots, "knife_5_front")
	get_tree().quit()


# Saw test: click right after the view change (the piece is still
# turning), interrupted cut, cursor moved aside and resumed.
# Measures: tilt of the cut relative to the screen and whether the second click
# resumes the same kerf.
func _saw_test() -> void:
	var shots := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots = a.trim_prefix("--shots=")
	await _frames(30)
	tools.select_tool(ToolController.SAW)
	piece.cycle_guide() # visible guide, as in the game
	for view: int in [0, 2, 5]:
		piece.new_blank()
		piece.set_goal_basis(Basis())
		camera.set_ortho(false)
		await _frames(40)
		snap_view(view)
		await _frames(2) # the piece is still turning
		var sp := camera.unproject_position(piece.global_position + camera.global_transform.basis.x * 0.03)
		tools.pointer_moved(sp, Vector2.ZERO)
		await _frames(1)
		tools.press(sp)
		for i in 14: # a half cut
			tools.pointer_moved(sp, Vector2(0.0, 30.0 if i % 2 == 0 else -30.0))
		var k0: Dictionary = tools._saw.duplicate()
		tools.release(sp)
		await _frames(40) # the piece reaches its pose
		# close-up photo of the half cut, without saw or strip in front
		tools.select_tool(ToolController.SAND)
		camera.zoom(5.0)
		await _frames(40)
		await _shot(shots, "saw_%s_half" % VIEWS[view][0])
		camera.zoom(-5.0)
		tools.select_tool(ToolController.SAW)
		await _frames(40)
		var cb := camera.global_transform.basis
		var r_world := (piece.global_transform.basis * (k0["r"] as Vector3)).normalized()
		var tilt := rad_to_deg(acos(clampf(absf(r_world.dot(cb.x)), 0.0, 1.0)))
		# second click 2 mm to the side: must resume the same kerf and the same depth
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
		print("SAW view %s: tilt %.2f° | resumed same kerf=%s (depth %.1f -> %.1f mm) | through=%s" % [
			VIEWS[view][0], tilt, same, float(k0["depth"]) * 1000.0,
			(float(k1["depth"]) if not k1.is_empty() else 0.0) * 1000.0, through])
		await _shot(shots, "saw_%s" % VIEWS[view][0])
	# turn the piece while sawing, then resume the kerf from another angle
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
	piece.rotate_step(cbs.y, 0.6) # like dragging with the right button (or Alt) during the cut
	await _frames(40)
	await _shot(shots, "saw_turned_during")
	for i in 8:
		tools.pointer_moved(s0, Vector2(30.0 if i % 2 == 0 else -30.0, 0.0))
	var kb: Dictionary = tools._saw.duplicate()
	tools.release(s0)
	await _frames(20)
	# click inside the kerf already made, seen from the new angle
	var inside := piece.to_global((kb["p0"] as Vector3) + (kb["f"] as Vector3) * (float(kb["depth"]) - 0.006))
	var s1 := camera.unproject_position(inside)
	tools.pointer_moved(s1, Vector2.ZERO)
	await _frames(2)
	tools.press(s1)
	var kc: Dictionary = tools._saw.duplicate()
	tools.release(s1)
	print("SAW turning: rotation allowed=%s | plane unchanged=%s | depth %.1f -> %.1f mm | resumed from another angle=%s" % [
		turned, (ka["r"] as Vector3).is_equal_approx(kb["r"]), float(ka["depth"]) * 1000.0, float(kb["depth"]) * 1000.0,
		not kc.is_empty() and (kc["p0"] as Vector3).is_equal_approx(kb["p0"])])
	get_tree().quit()


# Sandpaper test: gouge grooves on the top face, then coarse
# and fine paper like a player (about 20 + 10 seconds of rubbing).
# Measures: ridges left, wood removed and "filled" cells (must be zero).
func _sand_test() -> void:
	var shots := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots = a.trim_prefix("--shots=")
	await _frames(20)
	var top := piece.top_y()
	# parallel grooves 9 mm wide, 2 mm deep, every 7 mm: sharp ridges
	for k in 9:
		var x := -0.03 + k * 0.007
		piece.carve_capsule(Vector3(x, top + 0.0045 - 0.002, -0.035), Vector3(x, top + 0.0045 - 0.002, 0.035), 0.0045)
	piece.end_stroke()
	await _frames(30)
	var before := piece.sdf.duplicate()
	print("SANDPAPER before: grooves %s | smooth area %s" % [_sand_profile(top, -0.026, 0.024), _sand_profile(top, 0.045, 0.07)])
	camera.setup(piece.to_global(Vector3(0.0, top, 0.0)))
	camera.zoom(2.0)
	await _frames(30)
	await _shot(shots, "sandpaper_1_grooves")
	var inv := piece.global_transform.affine_inverse()
	for pass_i: int in 2:
		var gr: Array = ToolController.GRITS[pass_i]
		var cost_us := 0
		var calls := 0
		var steps := 600 if pass_i == 0 else 300 # 30 rubs per second
		for s in steps:
			# zig-zag over the groove area, like the hand rubbing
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
		print("SANDPAPER after grit %s: grooves %s | smooth area %s | %.1f ms per pass" % [ToolController.GRIT_NAMES[pass_i],
				_sand_profile(top, -0.026, 0.024), _sand_profile(top, 0.045, 0.07), cost_us / 1000.0 / maxi(calls, 1)])
	var added := 0
	var removed := 0
	for i in before.size():
		if piece.sdf[i] < before[i] - 1e-6:
			added += 1
		if before[i] < 0.0 and piece.sdf[i] >= 0.0:
			removed += 1
	print("SANDPAPER: filled cells %d (must be 0), wood removed %.2f cm3" % [
		added, removed * pow(piece.voxel_size, 3) * 1e6])
	await _frames(30)
	await _shot(shots, "sandpaper_2_sanded")
	get_tree().quit()


# Surface height along a line crossing the grooves: min, max and
# difference (ridges left), in mm relative to the original top face.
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
	return "from %.2f to %.2f mm (height difference %.2f mm)" % [lo, hi, hi - lo]


# Photo of the pencil marks: top face lowered to 3 mm from the bowl rim,
# a hollow dug halfway, contour lines, number next to the cursor, knife.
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
	await _shot(shots, "marks_1_bench")
	var bowl := piece.to_global(Vector3(0.052, 0.012, 0.0))
	camera.setup(bowl)
	camera.zoom(3.0)
	tools.select_tool(ToolController.GOUGE)
	await _frames(30)
	for spot: Vector3 in [Vector3(0.052, 0.02, 0.0), Vector3(0.07, 0.02, 0.008)]:
		var sp := camera.unproject_position(piece.to_global(spot))
		tools.pointer_moved(sp, Vector2.ZERO)
		await _frames(10)
		await _shot(shots, "marks_2_bowl_%d" % int(spot.x * 1000.0))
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
	await _shot(shots, "marks_3_knife")
	get_tree().quit()


# Photo of the reference spoon (the shape carved out of the wood), from several sides.
func _reference_test() -> void:
	var shots := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots = a.trim_prefix("--shots=")
		if a.begins_with("--shape="):
			piece.guide_shape = maxi(GuideShapes.NAMES.find(a.trim_prefix("--shape=")), 0)
			piece.new_blank()
	while not piece.guide_ready:
		await _frames(5)
	piece.toggle_reference()
	tools.visible = false
	await _frames(30)
	await _shot(shots, "reference_1_bench")
	var ref: MeshInstance3D = piece._reference
	var rest := ref.transform
	var center := ref.global_transform * ref.mesh.get_aabb().get_center()
	camera.setup(center)
	camera.zoom(2.5)
	await _frames(40)
	await _shot(shots, "reference_2_close")
	# I rotate the reference in place so the wanted face looks at the camera
	# (tilted by 38°): from above, in profile, from the back
	for v: Array in [["3_top", Basis(Vector3.RIGHT, deg_to_rad(52.0))],
			["4_profile", Basis(Vector3.RIGHT, deg_to_rad(-38.0))],
			["5_back", Basis(Vector3.RIGHT, deg_to_rad(52.0 + 180.0))]]:
		# for the photos: length from left to right, like the piece on the bench
		var b: Basis = v[1]
		var pivot := ref.mesh.get_aabb().get_center()
		ref.transform = Transform3D(b, center - b * pivot)
		await _frames(20)
		await _shot(shots, "reference_" + v[0])
	ref.transform = rest
	get_tree().quit()


# Full playtest: an automatic player carves the spoon.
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


# Same knife passes with the three graphics qualities: average time per frame and GPU.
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
		print("PERF quality %s: idle GPU %.1f ms | while carving: %.1f ms per frame, GPU %.1f ms" % [
			QUALITY_NAMES[q], idle_gpu / 30.0, float(Time.get_ticks_msec() - t0) / frames, gpu / frames])


func _report(phase: String) -> void:
	print("[%6.1f s] %s: FPS %d, GPU %.1f ms, process %.1f ms, physics %.1f ms, draw calls %d, wood %.1f ms, collisions %.1f ms, shavings %d" % [
		Time.get_ticks_msec() / 1000.0, phase, Engine.get_frames_per_second(), _gpu_ms(),
		Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		piece.avg_edit_ms, piece.last_collision_ms, chips.count()])


func _screen(local_point: Vector3) -> Vector2:
	return camera.unproject_position(piece.to_global(local_point))


# Click (or long press of `hold` frames) on a point of the piece.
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
