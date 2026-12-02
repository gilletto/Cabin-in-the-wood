extends Node3D
## Tools: selection, movement over the piece and action on the wood.
##
## As in Trash Goblin the tool follows the cursor and rests on the
## surface of the piece; then each tool has its own gesture:
##   Axe ............ hold to charge, release to strike
##   Chisel ......... click = mallet blow
##   Knife .......... drag: removes thin slices with a flat bottom (facets)
##   Gouge .......... drag: digs a U-shaped channel
##   Saw ............ click where to cut, then move the mouse up and down
##   Sandpaper ...... hold and rub
##
## Knife and gouge keep their height for the whole pass: the edge slides
## on a plane fixed at the start of the gesture, crosses an empty groove without
## falling into it and resumes cutting on the next ridge. With the mouse still it does
## not dig deeper. While cutting, a single curl grows on the blade.

signal tool_changed(index: int)

const ToolModels := preload("res://scripts/tools/tool_models.gd")
const WoodPiece := preload("res://scripts/wood/wood_piece.gd")
const ChipSystem := preload("res://scripts/fx/chip_system.gd")
const Sfx := preload("res://scripts/fx/sfx.gd")
const BenchCamera := preload("res://scripts/bench_camera.gd")

enum { AXE, CHISEL, KNIFE, GOUGE, SAW, SAND, DRAWKNIFE, SCRAPER }

const INFO := [
	{"name": "Axe", "hint": "Hold to charge the blow, release to strike"},
	{"name": "Chisel", "hint": "Click to give a mallet blow"},
	{"name": "Knife", "hint": "Drag in a straight line. In orthographic on the edge it cuts up to the cursor (max 5 mm): the line shows the new outline. Shift: thin pass"},
	{"name": "Gouge", "hint": "Drag: digs the hollow following the surface. Shift: thin pass. Red = you would go past the shape"},
	{"name": "Saw", "hint": "Click on the line and move the mouse. Right button or Alt: turn the piece while sawing. Click on the kerf: resume. V: vertical/horizontal"},
	{"name": "Sandpaper", "hint": "Rub to smooth. T changes grit: coarse (flattens) / fine (smooths)"},
	{"name": "Drawknife", "hint": "Two-handled knife: pull in a straight line, removes wide, long slices. Shift: thin pass"},
	{"name": "Scraper", "hint": "Rub: removes a 0.4 mm veil following the curve, to finish. Shift: 0.15 mm. Red = here you wear down the shape"},
]

## Sandpaper: [radius m, bevel strength, wood consumed per pass (voxels),
## maximum flattening per pass (voxels), minimum protrusion that gets touched (voxels)].
## Coarse flattens ridges and steps following the piece's curve; fine
## finishes the remaining ripples. Neither adds wood.
const GRITS := [[0.011, 0.35, 0.0, 0.3, 0.15], [0.009, 0.5, 0.0, 0.1, 0.05]]
const GRIT_NAMES := ["coarse (flattens)", "fine (smooths)"]

const SAW_RATE := 0.00009 ## metres of cut per pixel of movement
const CUT_STEP := 0.0018 ## how often knife and gouge remove wood (m)
const CURL_MAX := 0.07 ## beyond this length the curl detaches by itself

var piece: WoodPiece
var camera: BenchCamera
var chips: ChipSystem
var sfx: Sfx
var current: int = CHISEL

var _models: Array[Node3D] = []
var _pointer := Vector2.ZERO
var _hit := false
var _hit_pos := Vector3.ZERO
var _hit_normal := Vector3.UP
var _hover_frame := -1
var _hover_pointer := Vector2(-1.0, -1.0)
var _pressing := false
var _stroke_active := false
var _charge := 0.0
var _kick := 0.0
var _scrub_phase := 0.0
var _sound_accum := 0.0

# knife/gouge pass (fixed plane, in piece coordinates)
var _plane_p := Vector3.ZERO
var _plane_n := Vector3.UP
var _last_pos := Vector3.ZERO
var _blade := Vector3.ZERO
var _stroke_dir := Vector3.ZERO

# curl growing on the blade
var _curl_node: MeshInstance3D
var _curl_len := 0.0
var _curl_built := 0.0
var _curl_air := 0.0
var _curl_color := Color(0.86, 0.72, 0.54)

# cut preview: blade footprint + arrow in the cut direction
var _preview: MeshInstance3D
var _preview_mat: StandardMaterial3D
var _preview_meshes := {}
var _hover_dir := Vector3.ZERO # direction expected before clicking (world)
var _prev_hover := Vector3.ZERO
var _prev_hover_ok := false
var _cutting_now := false
# the knife cuts in a straight line: direction locked after the first millimetres
var _line_origin := Vector3.ZERO # piece coordinates
var _line_dir := Vector3.ZERO
var _line_t := 0.0
# mean plane of the surface under the cursor (ignores small dents and grooves)
var _hover_fit_n := Vector3.ZERO
var _fit_pointer := Vector2(-999.0, -999.0)
# knives in orthographic view: near the outline the blade rests on the
# profile you see and trims it through the whole thickness ("edge"); in the middle
# of the face it rests flat on the face turned towards you
var _edge_mode := false
var _hover_edge := {}
var _edge_pointer := Vector2(-999.0, -999.0)
var _edge_frame := -1
const EDGE_DEPTH := 0.0022 ## standard pass on the profile (clicking outside the wood)
const EDGE_MAX := 0.005 ## on the profile the knife cuts up to the cursor, at most this much
var _edge_depth := EDGE_DEPTH
var _edge_depth_hover := EDGE_DEPTH
## Shift held: thin pass (knives and gouge), for the last
## millimetres. The scene updates it; it locks at the start of the pass.
var fine := false
var _fine := false
const ABOVE := 0.008 ## the knife slice also removes what is above the blade, up to here
## Scraper: lowers the surface by a uniform thin layer under the blade (finishing)
const SCRAPE_RADIUS := 0.006
const SCRAPE_DEPTH := 0.0004
const SCRAPE_DEPTH_FINE := 0.00015
var _scrape_last := Vector3.ZERO

# gouge: follows the surface with a smoothed normal; enters gently then sinks
var _gouge_n := Vector3.UP
var _stroke_len := 0.0
var grit := 0 ## sandpaper: 0 coarse, 1 fine

var _saw := {}
var _saw_guide: MeshInstance3D # saw cut line
var _saw_guide_mat: StandardMaterial3D
const SAW_GUIDE_ALPHA := 0.28 ## faint line before the click
const SAW_GUIDE_ALPHA_CUT := 0.16 ## while sawing: only the part still to be cut
var saw_horizontal := false ## saw: horizontal cut on the screen (V key)
var _kerf := {} ## last saw cut, to resume it in the same kerf
const KERF_SNAP := 0.003 ## within how many metres of the kerf a click resumes the cut
var _sand_timer := 0.0
var _sand_moved := false
var _sand_sound := 0.0

const PREVIEW_READY := Color(0.6, 0.9, 1.0) ## light blue: ready to cut
const PREVIEW_CUTTING := Color(1.0, 0.82, 0.35) ## yellow: removing wood
const PREVIEW_AIR := Color(0.75, 0.75, 0.75, 0.6) ## grey: the blade passes through empty space
const PREVIEW_LAST := Color(1.0, 0.6, 0.2) ## orange: last pass, then the shape is reached
const PREVIEW_OVER := Color(1.0, 0.25, 0.2) ## red: this pass goes beyond the shape

## With the guide on: how much wood would remain above the shape after this
## pass (m, negative = the pass goes beyond the shape). NAN if unknown.
var pass_left := NAN


func setup(p_piece: WoodPiece, p_camera: BenchCamera, p_chips: ChipSystem, p_sfx: Sfx) -> void:
	piece = p_piece
	camera = p_camera
	chips = p_chips
	sfx = p_sfx
	for i in INFO.size():
		var m := ToolModels.make(i)
		m.visible = false
		add_child(m)
		_models.append(m)
	_curl_node = MeshInstance3D.new()
	_curl_node.material_override = chips.chip_material
	_curl_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_curl_node.visible = false
	add_child(_curl_node)
	_preview_mat = StandardMaterial3D.new()
	_preview_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_preview_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_preview_mat.vertex_color_use_as_albedo = true
	_preview_mat.no_depth_test = true # always visible, even under the blade
	_preview_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_preview_mat.render_priority = 10
	_preview_meshes[KNIFE] = _make_preview(0.009, false)
	_preview_meshes[GOUGE] = _make_preview(0.0092, true)
	_preview_meshes[DRAWKNIFE] = _make_preview(0.036, false)
	_preview_meshes[SCRAPER] = _make_disk(SCRAPE_RADIUS)
	_preview_meshes["edge"] = _make_edge_preview()
	_preview = MeshInstance3D.new()
	_preview.material_override = _preview_mat
	_preview.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_preview.visible = false
	add_child(_preview)
	# saw: thin slab as wide as the real cut, on the plane where the blade will go down
	var guide_mat := StandardMaterial3D.new()
	guide_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	guide_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	guide_mat.no_depth_test = true
	guide_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	guide_mat.render_priority = 10
	guide_mat.albedo_color = Color(PREVIEW_READY, SAW_GUIDE_ALPHA)
	_saw_guide_mat = guide_mat
	var box := BoxMesh.new()
	box.size = Vector3(0.0012, 1.0, 1.0)
	_saw_guide = MeshInstance3D.new()
	_saw_guide.mesh = box
	_saw_guide.material_override = guide_mat
	_saw_guide.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_saw_guide.visible = false
	add_child(_saw_guide)
	select_tool(CHISEL)


func select_tool(i: int) -> void:
	if _pressing:
		release(_pointer)
	current = clampi(i, 0, INFO.size() - 1)
	for k in _models.size():
		_models[k].visible = k == current
	_charge = 0.0
	tool_changed.emit(current)


func is_busy() -> bool:
	return _pressing


func toggle_grit() -> void:
	grit = (grit + 1) % GRITS.size()


func _is_blade() -> bool:
	return current == KNIFE or current == GOUGE or current == DRAWKNIFE


# Knife and drawknife cut in a straight line at a fixed height.
func _is_straight() -> bool:
	return current == KNIFE or current == DRAWKNIFE


# Normal of the cut in progress: fixed plane for the knives, surface for the gouge.
func _cut_normal() -> Vector3:
	return _gouge_n if current == GOUGE else _plane_normal()


## Point of the wood under the cursor (world), or INF if the cursor is off the piece.
func hover_point() -> Vector3:
	return _hit_pos if _hit else Vector3(INF, INF, INF)


## For the automatic test: current axe charge (0-1).
func axe_charge() -> float:
	return _charge


## For the automatic test: front of the saw cut and its direction (piece coordinates).
func saw_front_local() -> Vector3:
	if _saw.is_empty():
		return Vector3(INF, INF, INF)
	return _saw["p0"] + _saw["f"] * float(_saw["depth"])


func saw_dir_local() -> Vector3:
	return Vector3.ZERO if _saw.is_empty() else _saw["f"]


## For the automatic test: true when the saw has gone all the way through the piece.
func saw_through() -> bool:
	return not _saw.is_empty() and bool(_saw["checked"])


## Only for the automatic test: state of the gesture in progress.
func debug_state() -> String:
	var n := _cut_normal() if _stroke_active else _hit_normal
	return "active=%s hit=%s normal=%s line=%s stroke=%s expected=%s cut=%s model_x=%s" % [
		_stroke_active, _hit, n.snapped(Vector3.ONE * 0.01), _line_dir.snapped(Vector3.ONE * 0.01),
		_stroke_dir.snapped(Vector3.ONE * 0.01), _hover_dir.snapped(Vector3.ONE * 0.01),
		_current_cut_dir(n).snapped(Vector3.ONE * 0.01),
		_models[current].global_transform.basis.x.snapped(Vector3.ONE * 0.01)]


# --- Input (called by the scene, or by the automatic test) -----------------

func pointer_moved(pos: Vector2, relative: Vector2) -> void:
	_pointer = pos
	if not _pressing:
		if _is_blade():
			_track_hover_dir()
		return
	match current:
		KNIFE, GOUGE, DRAWKNIFE:
			_drag_cut()
		SAW:
			_drag_saw(relative)
		SAND:
			_sand_moved = true
			_scrub_phase += relative.length() * 0.08
		SCRAPER:
			_update_hover()
			_scrape_step()
			_scrub_phase += relative.length() * 0.08


func press(pos: Vector2) -> void:
	_pointer = pos
	_pressing = true
	_update_hover()
	match current:
		AXE:
			_charge = 0.0
		CHISEL:
			if _hit:
				_strike(0.0)
		KNIFE, GOUGE, DRAWKNIFE:
			# in orthographic you can also start just outside the outline
			if _hit or _ortho_straight():
				_begin_cut()
		SAND:
			if _hit:
				piece.begin_stroke()
				_stroke_active = true
		SCRAPER:
			if _hit:
				piece.begin_stroke()
				_stroke_active = true
				_fine = fine
				_scrape_last = _hit_pos
		SAW:
			if _hit:
				_start_saw()


func release(pos: Vector2) -> void:
	_pointer = pos
	if not _pressing:
		return
	_pressing = false
	_update_hover()
	if current == AXE and _hit:
		_strike(_charge)
	_charge = 0.0
	if current == SAW:
		_end_saw()
	if current == GOUGE and _stroke_active and _cutting_now and _stroke_dir != Vector3.ZERO:
		_gouge_exit()
	if _is_blade():
		_detach_curl()
	_stroke_active = false
	_edge_mode = false
	_stroke_dir = Vector3.ZERO
	chips.dust_at(Vector3.ZERO, false)
	# thin sheets and isolated pieces detach at the end of the gesture
	piece.end_stroke()


func _process(delta: float) -> void:
	if camera == null:
		return
	if _saw.is_empty():
		_update_hover()
	if _pressing and current == AXE:
		_charge = minf(_charge + delta / 0.7, 1.0)
	_kick = move_toward(_kick, 0.0, delta * 6.0)
	if _pressing and current == SAND:
		_sand_step(delta)
	# sandpaper and scraper: with the guide on they say whether here you would
	# go inside the shape beyond the tolerance
	if current == SAND and Engine.get_process_frames() % 4 == 0:
		var over := sand_left_at(_pointer)
		pass_left = over if not is_nan(over) and over < -WoodPiece.TOL_OVER else NAN
	if current == SCRAPER and Engine.get_process_frames() % 3 == 0:
		var over2 := scrape_left_at(_pointer)
		pass_left = over2 if not is_nan(over2) and over2 < -WoodPiece.TOL_OVER else NAN
	_place_model(delta)
	_place_curl()
	_place_preview()
	_place_saw_guide()


# --- Where the cursor points -----------------------------------------------------

# The ray goes straight against the wood grid (not against the
# collisions), so it is precise even halfway through a gesture.
func _update_hover() -> void:
	var frame := Engine.get_process_frames()
	if frame == _hover_frame and _hover_pointer == _pointer:
		return
	_hover_frame = frame
	_hover_pointer = _pointer
	var res := piece.raycast(camera.project_ray_origin(_pointer), camera.project_ray_normal(_pointer))
	_hit = not res.is_empty()
	if _hit:
		_hit_pos = res["position"]
		_hit_normal = res["normal"]


# --- Axe and chisel: blows -------------------------------------------------

func _strike(charge: float) -> void:
	var axe := current == AXE
	var cb := camera.global_transform.basis
	var dir := _strike_dir()
	# edge axis: for the axe it is along the head, for the chisel it is the blade width
	var across := _perp(cb.x, -dir).cross(-dir).normalized() if axe else _perp(cb.z, -dir)
	var third := dir.cross(across).normalized()
	var k := lerpf(0.45, 1.25, charge) if axe else 1.0
	# semi-axes: along the edge, in depth, in thickness
	var radii := Vector3(0.011, 0.0065, 0.008) * k if axe else Vector3(0.0048, 0.0034, 0.0026)
	var center := _hit_pos + dir * radii.y * 0.45
	var inv := piece.global_transform.affine_inverse()
	piece.begin_stroke()
	var vol := piece.carve_ellipsoid(inv * center, Basis(inv.basis * across, inv.basis * dir, inv.basis * third), radii)
	_kick = 1.0
	camera.shake(0.003 + 0.01 * charge if axe else 0.0025)
	if vol <= 0.0:
		sfx.play("tap", -10.0)
		return
	var color := piece.wood_color_at(inv * _hit_pos)
	var mm3 := vol * 1e9
	var n := clampi(int(mm3 / (60.0 if axe else 14.0)) + 1, 1, 10 if axe else 5)
	var size := 0.006 * k if axe else 0.0032
	chips.spawn_wedges(_hit_pos + _hit_normal * 0.004, _hit_normal, n, size * 0.6, size * 1.3, color, 0.9 if axe else 0.55)
	sfx.play("chop" if axe else "knock", -2.0 if axe else -4.0)


# Direction of the blow: into the surface, with the handle tilted to the
# right and a bit towards you, so the tool does not cover the working point.
func _strike_dir() -> Vector3:
	var cb := camera.global_transform.basis
	var handle := _hit_normal * 0.6 + cb.x * 0.35 + cb.z * 0.35 if current == AXE else _hit_normal * 0.75 + cb.x * 0.45 + cb.z * 0.15
	return -handle.normalized()


# --- Knife and gouge: pass at fixed height ----------------------------------

func _begin_cut() -> void:
	var inv := piece.global_transform.affine_inverse()
	var fit: Array
	_edge_mode = false
	_fine = fine
	if _ortho_straight():
		# orthographic: on the outline the blade rests on the profile (normal in
		# the screen plane), otherwise flat on the face turned towards you
		var e := _ortho_edge(_pointer)
		if not e.is_empty():
			_edge_mode = true
			fit = [e["n"], e["p"]]
			_edge_depth = _edge_depth_at(e["p"], e["n"])
		elif _hit:
			fit = [camera.global_transform.basis.z, _hit_pos]
		else:
			return
	elif _hit:
		# the pass plane is the mean one of the surface around the cursor,
		# not that of the single point (which may lie on the wall of a hole)
		fit = _fit_surface(_hit_pos, _hit_normal)
	else:
		return
	piece.begin_stroke(current == GOUGE)
	_stroke_active = true
	_plane_p = inv * (fit[1] as Vector3)
	_plane_n = (inv.basis * (fit[0] as Vector3)).normalized()
	var start := _blade_on_plane()
	if not start.is_finite():
		start = fit[1]
	_last_pos = start
	_blade = start
	_stroke_dir = Vector3.ZERO
	_line_origin = inv * start
	_gouge_n = fit[0]
	_stroke_len = 0.0
	if current == GOUGE:
		_last_pos = _hit_pos
		_blade = _hit_pos
	_line_dir = Vector3.ZERO
	_line_t = 0.0
	_cutting_now = true
	_reset_curl()


# Gouge: how much the surface around the blade (as it was at the start of the pass)
# lies above (+) or below (-) the point under the cursor, along the normal.
func _gouge_level(target: Vector3, n: Vector3) -> float:
	var cs := camera.unproject_position(target)
	var r := maxf(cs.distance_to(camera.unproject_position(target + camera.global_transform.basis.x * 0.005)), 4.0)
	var sum := 0.0
	var cnt := 1 # the point under the cursor counts zero
	for k in 8:
		var a := TAU * k / 8.0
		var sp := cs + Vector2(cos(a), sin(a)) * r
		var res := piece.raycast(camera.project_ray_origin(sp), camera.project_ray_normal(sp), 3.0, true)
		if res.is_empty():
			continue
		var off: Vector3 = (res["position"] as Vector3) - target
		var h := off.dot(n)
		# beyond the bowl rim or on another face: does not count
		if absf(h) > 0.004 or off.length() > 0.012:
			continue
		sum += h
		cnt += 1
	if cnt < 5:
		return 0.0
	return clampf(sum / cnt, -0.002, 0.002)


# End of the gouge pass: the blade exits rising for a few millimetres,
# like when levering to detach the shaving, instead of leaving a step.
func _gouge_exit() -> void:
	var n := _gouge_n
	var inv := piece.global_transform.affine_inverse()
	var r := 0.0052
	var depth := _below(false) * clampf(_stroke_len / 0.005, 0.35, 1.0)
	var a := _last_pos + n * (r - depth)
	# short: the exit must stay close to where the mouse is released, not 7 mm further
	var b := _last_pos + _stroke_dir * 0.0035 + n * (r + 0.0003)
	piece.carve_capsule(inv * a, inv * b, r)


func _plane_normal() -> Vector3:
	return (piece.global_transform.basis * _plane_n).normalized()


# Where the cursor ray meets the pass plane.
func _blade_on_plane() -> Vector3:
	var p := piece.to_global(_plane_p)
	var n := _plane_normal()
	if _edge_mode:
		# the plane contains the view: the blade is where the cursor "touches" the profile
		var q := _ray_at_piece_depth(_pointer)
		return q - n * (q - p).dot(n)
	var o := camera.project_ray_origin(_pointer)
	var d := camera.project_ray_normal(_pointer)
	var den := d.dot(n)
	if absf(den) < 0.08:
		return Vector3(INF, INF, INF)
	var t := (p - o).dot(n) / den
	if t <= 0.0:
		return Vector3(INF, INF, INF)
	return o + d * t


func _drag_cut() -> void:
	if not _stroke_active:
		# the pass can also start by entering the piece while dragging
		_update_hover()
		if _hit or _ortho_straight():
			_begin_cut()
		return
	var target: Vector3
	if current == GOUGE:
		# the gouge follows the surface as it was at the start of the pass (not the
		# groove it is digging, otherwise it would sink at every step) and always digs
		# in the direction decided at the start (like holding the gouge at the
		# same angle): passing over a wall it does not eat it sideways
		var res := piece.raycast(camera.project_ray_origin(_pointer), camera.project_ray_normal(_pointer), 3.0, true)
		if res.is_empty():
			return
		target = res["position"]
		# and takes the mean height around the blade, not that of the point under the
		# cursor: on the ridges left by the previous passes it sinks a bit more,
		# in the valleys a bit less, so the bottom of the bowl gets smooth
		target += _gouge_n * _gouge_level(target, _gouge_n)
	else:
		target = _blade_on_plane()
		if not target.is_finite():
			return
		target = _knife_line(target)
		if not target.is_finite():
			return
	var dist := target.distance_to(_last_pos)
	if dist < CUT_STEP or dist > 0.12:
		return
	# long stretches (fast mouse) are split into 1 cm steps
	var steps := ceili(dist / 0.01)
	var start := _last_pos
	for k in steps:
		_cut_segment(start.lerp(target, float(k) / steps), start.lerp(target, float(k + 1) / steps))
	_last_pos = target
	_blade = target


func _cut_segment(a: Vector3, b: Vector3) -> void:
	var seg := b - a
	var dist := seg.length()
	if dist < 1e-6:
		return
	var n := _cut_normal()
	var dir := seg / dist
	_stroke_dir = dir
	var inv := piece.global_transform.affine_inverse()
	var vol := 0.0
	if current == GOUGE:
		# U-shaped channel under the surface: enters gently in the first 5 mm and then
		# sinks by 3.2 mm, so each pass is a smooth "spoonful"
		_stroke_len += dist
		var depth := _below(false) * clampf(_stroke_len / 0.005, 0.35, 1.0)
		var r := 0.0052
		var off := n * (r - depth)
		vol = piece.carve_capsule(inv * (a + off), inv * (b + off), r)
	else:
		# flat-bottomed slice: removes everything above the edge for the
		# blade width. Knife: 9 mm, 1.8 mm below the plane;
		# drawknife: 32 mm, 2.5 mm below the plane. Leaves clean facets.
		var half_w := 0.018 if current == DRAWKNIFE else 0.0045
		var below := _below(_edge_mode)
		if _edge_mode:
			# on the profile in orthographic: the slice crosses the whole thickness, so
			# the outline you see is the one you cut
			half_w = 0.4
		var above := ABOVE
		var half_n := (above + below) * 0.5
		var across := n.cross(dir).normalized()
		var c := (a + b) * 0.5 + n * (above - half_n)
		vol = piece.carve_slab(inv * c, (inv.basis * across).normalized(), (inv.basis * n).normalized(),
				(inv.basis * dir).normalized(), half_w, half_n, dist * 0.5 + 0.001)
	_cutting_now = vol > 0.0
	if vol > 0.0:
		_curl_len += dist
		_curl_air = 0.0
		_curl_color = piece.wood_color_at(inv * b)
		_sound_accum += dist
		if _sound_accum > 0.012:
			_sound_accum = 0.0
			sfx.play("bench_gouge" if current == GOUGE else "bench_drawknife" if current == DRAWKNIFE else "bench_knife", -6.0)
		if _curl_len >= CURL_MAX:
			_detach_curl()
	else:
		# the edge crosses empty space: no sound, and the curl detaches
		_curl_air += dist
		if _curl_air > 0.004 and _curl_len > 0.0:
			_detach_curl()


# The knife cuts in a straight line: after 3 mm the direction locks and the blade
# can only advance along the line (no wobbling, straight facets).
# To change direction you release and start again, as in real carving.
func _knife_line(target: Vector3) -> Vector3:
	var lt := piece.global_transform.affine_inverse() * target
	var off := lt - _line_origin
	off -= _plane_n * off.dot(_plane_n)
	if _line_dir == Vector3.ZERO:
		if off.length() < 0.003:
			return Vector3(INF, INF, INF)
		_line_dir = off.normalized()
	var t := off.dot(_line_dir)
	if t <= _line_t:
		return Vector3(INF, INF, INF) # backwards or still: the blade does not go back
	_line_t = t
	return piece.to_global(_line_origin + _line_dir * t)


# --- Knives in orthographic view -------------------------------------------------

# In orthographic, knife and drawknife work "as you see them": the direction no
# longer depends on small irregularities of the surface but on the view.
func _ortho_straight() -> bool:
	return camera.ortho and _is_straight()


func _screen_hit(sp: Vector2) -> bool:
	return not piece.raycast(camera.project_ray_origin(sp), camera.project_ray_normal(sp)).is_empty()


# Point of the cursor ray at the depth of the piece centre: in
# orthographic the depth is not visible, the cut on the profile crosses all of it.
func _ray_at_piece_depth(sp: Vector2) -> Vector3:
	var o := camera.project_ray_origin(sp)
	var d := camera.project_ray_normal(sp)
	return o + d * (piece.global_position - o).dot(d)


# Outline of the piece near the cursor (on the screen, within ~6 mm): normal towards
# the void (in the screen plane) and point on the edge. Empty if the cursor is in
# the middle of a face (or far from the piece).
func _ortho_edge(sp: Vector2) -> Dictionary:
	var vh := get_viewport().get_visible_rect().size.y if get_viewport() != null else 900.0
	var px_per_m := vh / maxf(camera.size, 1e-4)
	var r := maxf(0.006 * px_per_m, 6.0)
	var acc := Vector2.ZERO
	var hits := 0
	for k in 16:
		var a := TAU * k / 16.0
		var dir := Vector2(cos(a), sin(a))
		if _screen_hit(sp + dir * r):
			acc -= dir
			hits += 1
		else:
			acc += dir
	if hits == 0 or hits == 16 or acc.length() < 1.0:
		return {}
	var n2 := acc.normalized()
	# one point in the wood and one in the void along the normal, then it narrows onto the edge
	var a_in := 0.0
	var b_out := 0.0
	if _screen_hit(sp):
		b_out = INF
		for s in range(1, 9):
			if not _screen_hit(sp + n2 * r * 0.25 * s):
				b_out = r * 0.25 * s
				break
		if b_out == INF:
			return {}
		a_in = b_out - r * 0.25
	else:
		a_in = -INF
		for s in range(1, 9):
			if _screen_hit(sp - n2 * r * 0.25 * s):
				a_in = -r * 0.25 * s
				break
		if a_in == -INF:
			return {}
		b_out = a_in + r * 0.25
	for i in 8:
		var m := (a_in + b_out) * 0.5
		if _screen_hit(sp + n2 * m):
			a_in = m
		else:
			b_out = m
	var cb := camera.global_transform.basis
	var n := (cb.x * n2.x - cb.y * n2.y).normalized()
	return {"n": n, "p": _ray_at_piece_depth(sp + n2 * a_in)}


# The edge under the cursor before clicking (recomputed when the cursor or the piece move).
func _update_hover_edge() -> void:
	if not _ortho_straight():
		_hover_edge = {}
		return
	var frame := Engine.get_process_frames()
	if _pointer.distance_to(_edge_pointer) < 2.0 and frame - _edge_frame < 6:
		return
	_edge_pointer = _pointer
	_edge_frame = frame
	_hover_edge = _ortho_edge(_pointer)


# --- Cut preview ---------------------------------------------------------

# Mean plane of the surface "as you see it": some rays in a circle around
# the cursor (about 6 mm) and the plane that best fits the hit points.
# Returns [normal, point on the plane under the cursor].
func _fit_surface(center: Vector3, fallback_n: Vector3) -> Array:
	var cb := camera.global_transform.basis
	var cs := camera.unproject_position(center)
	var r := maxf(cs.distance_to(camera.unproject_position(center + cb.x * 0.006)), 5.0)
	var pts: Array[Vector3] = []
	for k in 6:
		var a := TAU * k / 6.0
		var sp := cs + Vector2(cos(a), sin(a)) * r
		var res := piece.raycast(camera.project_ray_origin(sp), camera.project_ray_normal(sp))
		# near an edge the ray jumps over the surface and hits the wood
		# behind (or another far face): those points would skew the plane
		if not res.is_empty() and (res["position"] as Vector3).distance_to(center) < 0.015 \
				and (res["normal"] as Vector3).dot(fallback_n) > 0.0:
			pts.append(res["position"])
	if pts.size() < 4:
		return [fallback_n, center]
	var mean := center
	for p in pts:
		mean += p
	mean /= pts.size() + 1
	var n := Vector3.ZERO
	for k in pts.size():
		n += (pts[k] - mean).cross(pts[(k + 1) % pts.size()] - mean)
	if n.length_squared() < 1e-14:
		return [fallback_n, center]
	n = n.normalized()
	if n.dot(cb.z) < 0.0:
		n = -n # towards the viewer
	# a plane almost edge-on to the view cannot be worked (the blade
	# would go "behind"): better the normal of the point under the cursor
	if n.dot(cb.z) < 0.2 or n.dot(fallback_n) < 0.3:
		return [fallback_n, center]
	# the point on the mean plane right under the cursor
	var o := camera.project_ray_origin(cs)
	var d := camera.project_ray_normal(cs)
	var den := d.dot(n)
	var p0 := center
	if absf(den) > 0.05:
		p0 = o + d * ((mean - o).dot(n) / den)
	return [n, p0]


# Direction expected before clicking: follows the mouse movement over the piece.
func _track_hover_dir() -> void:
	_update_hover()
	if not _hit:
		_prev_hover_ok = false
		return
	if _pointer.distance_to(_fit_pointer) > 4.0:
		_fit_pointer = _pointer
		_hover_fit_n = _fit_surface(_hit_pos, _hit_normal)[0]
	var n := _hover_fit_n if _hover_fit_n != Vector3.ZERO else _hit_normal
	if _ortho_straight():
		n = camera.global_transform.basis.z # the gesture counts as you see it on the screen
	if not _prev_hover_ok:
		_prev_hover = _hit_pos
		_prev_hover_ok = true
		return
	var d := _hit_pos - _prev_hover
	d -= n * d.dot(n)
	if d.length() < 0.0008:
		return
	var nd := d.normalized()
	var mixed := _hover_dir * 0.5 + nd * 0.5
	_hover_dir = nd if mixed.length() < 0.1 else mixed.normalized()
	_prev_hover = _hit_pos


func _place_preview() -> void:
	if current == SCRAPER:
		# scraper footprint on the surface: light blue, yellow while it removes,
		# red if you would wear down the shape there
		if not _hit:
			_preview.visible = false
			return
		var col := PREVIEW_CUTTING if _stroke_active and _cutting_now else PREVIEW_READY
		if not is_nan(pass_left) and pass_left < 0.0:
			col = PREVIEW_OVER
		_preview_mat.albedo_color = col
		_preview.mesh = _preview_meshes[SCRAPER]
		var x := _perp(camera.global_transform.basis.x, _hit_normal)
		_preview.global_transform = Transform3D(Basis(x, _hit_normal, x.cross(_hit_normal).normalized()), _hit_pos)
		_preview.visible = true
		return
	if not (_is_blade()):
		_preview.visible = false
		if current != SAND:
			pass_left = NAN
		return
	var pos: Vector3
	var n: Vector3
	var col := PREVIEW_READY
	var edge := false
	if not _stroke_active:
		_update_hover_edge()
	if _stroke_active:
		pos = _blade
		n = _cut_normal()
		edge = _edge_mode
		col = PREVIEW_CUTTING if _cutting_now else PREVIEW_AIR
	elif not _hover_edge.is_empty():
		pos = _hover_edge["p"]
		n = _hover_edge["n"]
		edge = true
		_edge_depth_hover = _edge_depth_at(pos, n)
	elif _hit and _ortho_straight():
		pos = _hit_pos
		n = camera.global_transform.basis.z
	elif _hit:
		pos = _hit_pos
		# the mean plane updates even when the piece rotates under the still cursor
		if Engine.get_process_frames() % 6 == 0:
			_hover_fit_n = _fit_surface(_hit_pos, _hit_normal)[0]
		n = _hover_fit_n if _hover_fit_n != Vector3.ZERO else _hit_normal
	else:
		_preview.visible = false
		pass_left = NAN
		return
	var dir := _current_cut_dir(n)
	# on the profile the computation crosses the whole thickness: every 3 frames is enough
	if not edge or Engine.get_process_frames() % 3 == 0 or is_nan(pass_left):
		pass_left = _predict_left(pos, n, edge)
	if not is_nan(pass_left) and (not _stroke_active or _cutting_now):
		# red only beyond the tolerance; orange = after this pass you are on the shape
		if pass_left < -WoodPiece.TOL_OVER:
			col = PREVIEW_OVER
		elif pass_left < WoodPiece.TOL_ON and not _stroke_active:
			col = PREVIEW_LAST
	_preview_mat.albedo_color = col
	if edge:
		# on the profile: new outline line, band that will be removed and arrow,
		# drawn in the screen plane (X = towards the void, Z = direction)
		var v := camera.global_transform.basis.z
		var depth := _below(true)
		_preview.mesh = _preview_meshes["edge"]
		_preview.global_transform = Transform3D(Basis(n * (depth / EDGE_DEPTH), v, dir), pos - n * depth + v * 0.05)
		_preview.visible = true
		return
	_preview.mesh = _preview_meshes[current]
	# X = blade width, Y = normal, Z = cut direction
	_preview.global_transform = Transform3D(Basis(n.cross(dir).normalized(), n, dir), pos)
	_preview.visible = true


## Sandpaper: how far it would go inside the shape rubbing here (m, negative
## = wears down the shape). NAN if the guide is off or the cursor is off the piece.
func sand_left_at(sp: Vector2) -> float:
	if piece.guide_mode == WoodPiece.GUIDE_OFF or not piece.guide_ready:
		return NAN
	var res := piece.raycast(camera.project_ray_origin(sp), camera.project_ray_normal(sp))
	if res.is_empty():
		return NAN
	var g: Array = GRITS[grit]
	var over := piece.sand_preview(piece.to_local(res["position"]), g[0], g[1], g[2], g[3], g[4])
	return -over


## Like the preview, but for any screen point during a pass:
## how much would remain above the shape if the blade got there (m). It is what
## an attentive player sees by looking where the blade is going.
func pass_left_at(sp: Vector2) -> float:
	if not _stroke_active or not _is_blade():
		return NAN
	var keep := _pointer
	_pointer = sp
	var target := Vector3(INF, INF, INF)
	if current == GOUGE:
		var res := piece.raycast(camera.project_ray_origin(sp), camera.project_ray_normal(sp), 3.0, true)
		if not res.is_empty():
			target = res["position"]
			target += _gouge_n * _gouge_level(target, _gouge_n)
	else:
		target = _blade_on_plane()
		# the knife slides on its straight line (locked after 3 mm), not
		# under the cursor: the prediction looks at where the blade will really go
		if target.is_finite() and _is_straight() and _line_dir != Vector3.ZERO:
			var lt := piece.to_local(target) - _line_origin
			target = piece.to_global(_line_origin + _line_dir * maxf(lt.dot(_line_dir), _line_t))
	_pointer = keep
	if not target.is_finite():
		return NAN
	return _predict_left(target, _cut_normal(), _edge_mode)


# How far the blade goes below the surface (or below the profile).
func _below(edge: bool) -> float:
	var f := _fine if _stroke_active else fine
	match current:
		GOUGE:
			return 0.001 if f else 0.0032
		DRAWKNIFE:
			if f:
				return 0.0008
			if edge:
				return _edge_depth if _stroke_active else _edge_depth_hover
			return 0.003
	if f:
		return 0.0006
	if edge:
		return _edge_depth if _stroke_active else _edge_depth_hover
	return 0.0022


# On the profile in orthographic the knife cuts up to the cursor: the new
# outline passes where you click (from 0.4 to 5 mm below the edge; 6 mm the
# drawknife). Clicking outside the wood, or right on the edge, the standard pass.
func _edge_depth_at(edge_p: Vector3, edge_n: Vector3) -> float:
	var std := EDGE_DEPTH * (1.4 if current == DRAWKNIFE else 1.0)
	var q := _ray_at_piece_depth(_pointer)
	var d_in := (edge_p - q).dot(edge_n)
	if d_in < 0.0004:
		return std
	return minf(d_in, EDGE_MAX * (1.2 if current == DRAWKNIFE else 1.0))


# How much would remain above the shape at the deepest point of the pass.
# On the profile in orthographic the cut crosses the whole thickness: the
# closest point of the shape along the view counts.
func _predict_left(pos: Vector3, n: Vector3, edge: bool) -> float:
	if piece.guide_mode == WoodPiece.GUIDE_OFF or not piece.guide_ready:
		return NAN
	var below := _below(edge)
	var bottom := pos - n * below
	# the deepest point counts with the true distance from the shape (what remains)...
	var left := piece.guide_distance_at(piece.to_local(bottom))
	# ...but the blade also removes the wood above it and at the sides: if the
	# shape is there (a protruding ear, the rim of a bowl) the pass cuts it
	var dir := _current_cut_dir(n)
	var across := n.cross(dir).normalized()
	var hw := 0.0
	var heights: Array[float] = [0.0, 0.002, 0.004, 0.006, ABOVE]
	match current:
		GOUGE:
			hw = 0.004
			heights = [0.0, 0.002, 0.004]
		DRAWKNIFE:
			hw = 0.018
		KNIFE:
			hw = 0.0045
	if edge:
		# on the profile the slice crosses the whole thickness: the shape is looked at
		# along the view, at the bottom and above the blade, below the blade and 1 mm
		# further ahead (the slice protrudes beyond the blade)
		var v := camera.global_transform.basis.z
		var lv := (piece.global_transform.basis.inverse() * v).normalized()
		var he := piece.half_extents()
		var span := absf(lv.x) * he.x + absf(lv.y) * he.y + absf(lv.z) * he.z
		for ahead: float in [0.0, 0.001]:
			for h in heights:
				var c := bottom + n * h + dir * ahead
				c += v * v.dot(piece.global_position - c)
				var t := -span
				while t <= span:
					var g := piece.guide_sample(piece.to_local(c + v * t))
					left = minf(left, g if h == 0.0 and ahead == 0.0 else g + 0.0002)
					t += 0.0015
		return left
	for ahead: float in [0.0, 0.001]:
		for h in heights:
			for w: float in [-1.0, -0.5, 0.0, 0.5, 1.0]:
				if h == 0.0 and w == 0.0 and ahead == 0.0:
					continue
				var q := bottom + n * h + across * hw * w + dir * ahead
				# the sides of the gouge are higher than the bottom (U-shaped channel)
				if current == GOUGE:
					q += n * (hw * w) * (hw * w) / 0.0104
				var g := piece.guide_sample(piece.to_local(q))
				if g < 0.0:
					left = minf(left, g)
	return left


# Saw cut line: before clicking the plane the blade will use
# (vertical, in front of you), during the cut the one locked at the click. In
# orthographic view it looks like a straight strip as wide as the cut.
func _place_saw_guide() -> void:
	if current != SAW or (_saw.is_empty() and not _hit):
		_saw_guide.visible = false
		return
	var r: Vector3
	var u: Vector3
	var p: Vector3
	var front := -INF # while sawing the line covers only the part still to be cut
	_saw_guide_mat.albedo_color = Color(PREVIEW_READY, SAW_GUIDE_ALPHA if _saw.is_empty() else SAW_GUIDE_ALPHA_CUT)
	if _saw.is_empty():
		var axes := _saw_axes(_hit_pos)
		r = axes[0]
		u = axes[1]
		p = _hit_pos
		# near the previous kerf the strip snaps to it: the click resumes that cut
		if _kerf_continues(_saw_plane_local(_hit_pos)):
			r = (piece.global_transform.basis * _kerf["r"]).normalized()
			u = (piece.global_transform.basis * _kerf["f"]).normalized()
			p = piece.to_global(_kerf["p0"])
			front = float(_kerf["depth"])
	else:
		r = (piece.global_transform.basis * _saw["r"]).normalized()
		u = (piece.global_transform.basis * _saw["f"]).normalized()
		p = piece.to_global(_saw["p0"])
		front = float(_saw["depth"])
	var w := r.cross(u).normalized()
	# the strip is a line only if the plane is seen edge-on: turning the piece it
	# would become a wide band covering the wood, so it fades and disappears
	var edge_on := clampf(1.0 - absf(r.dot(camera.global_transform.basis.z)) * 4.0, 0.0, 1.0)
	if edge_on <= 0.0:
		_saw_guide.visible = false
		return
	_saw_guide_mat.albedo_color.a *= edge_on
	# the strip covers only the piece's extent, not the whole bench
	var c := piece.global_position
	var ext := piece.half_extents()
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for sx: float in [-1.0, 1.0]:
		for sy: float in [-1.0, 1.0]:
			for sz: float in [-1.0, 1.0]:
				var q := piece.to_global(Vector3(sx * ext.x, sy * ext.y, sz * ext.z)) - c
				var k := Vector2(q.dot(u), q.dot(w))
				lo = lo.min(k)
				hi = hi.max(k)
	if front > -INF:
		lo.x = maxf(lo.x, (p - c).dot(u) + front)
		if lo.x >= hi.x:
			_saw_guide.visible = false
			return
	var mid := (lo + hi) * 0.5
	var span := hi - lo + Vector2(0.004, 0.01)
	var b := Basis(r, u * span.x, w * span.y)
	_saw_guide.global_transform = Transform3D(b, c + r * r.dot(p - c) + u * mid.x + w * mid.y)
	_saw_guide.visible = true


# Cut direction: during the pass the real one (for the knife the locked line),
# before clicking the one expected from the mouse movement; with no recent
# movement the cut goes away from you.
func _current_cut_dir(n: Vector3) -> Vector3:
	var d := Vector3.ZERO
	if _stroke_active:
		d = _stroke_dir
		if _is_straight() and _line_dir != Vector3.ZERO:
			d = (piece.global_transform.basis * _line_dir).normalized()
	if d == Vector3.ZERO:
		d = _hover_dir if _hover_dir != Vector3.ZERO else -camera.global_transform.basis.z
	if camera.ortho and _is_straight():
		# in orthographic the cut always runs along the screen (never "into" the view):
		# on the profile it follows the outline, on the face it follows the mouse
		var v := camera.global_transform.basis.z
		d -= v * d.dot(v)
		if d.length_squared() < 1e-8:
			d = n.cross(v) if absf(n.dot(v)) < 0.9 else -camera.global_transform.basis.y
	return _perp(d, n)


# Blade footprint (where it removes wood) and arrow (where the cut goes),
# drawn on the XZ plane: X = width, Z = cut direction.
func _make_preview(width: float, rounded: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw := width * 0.5
	var y := 0.0003
	var fill := Color(1.0, 1.0, 1.0, 0.35)
	var line := Color(1.0, 1.0, 1.0, 0.95)
	# blade footprint, at true scale, with a clearly visible border
	var b := 0.0008
	_tri(st, Vector3(-hw, y, -0.006), Vector3(hw, y, -0.006), Vector3(hw, y, 0.003), fill)
	_tri(st, Vector3(-hw, y, -0.006), Vector3(hw, y, 0.003), Vector3(-hw, y, 0.003), fill)
	for side in [-1.0, 1.0]:
		var x0: float = side * hw
		var x1: float = side * (hw + b)
		_tri(st, Vector3(x0, y, -0.006), Vector3(x1, y, -0.006), Vector3(x1, y, 0.003), line)
		_tri(st, Vector3(x0, y, -0.006), Vector3(x1, y, 0.003), Vector3(x0, y, 0.003), line)
	if rounded:
		# gouge: U-shaped edge
		var seg := 12
		for i in seg:
			var a0 := PI * float(i) / seg
			var a1 := PI * float(i + 1) / seg
			var o0 := Vector3(-cos(a0) * hw, y, 0.003 + sin(a0) * hw * 0.7)
			var o1 := Vector3(-cos(a1) * hw, y, 0.003 + sin(a1) * hw * 0.7)
			var i0 := Vector3(-cos(a0) * hw * 0.7, y, 0.003 + sin(a0) * hw * 0.45)
			var i1 := Vector3(-cos(a1) * hw * 0.7, y, 0.003 + sin(a1) * hw * 0.45)
			_tri(st, Vector3(0.0, y, 0.003), i0, i1, fill)
			_tri(st, i0, o0, o1, line)
			_tri(st, i0, o1, i1, line)
	else:
		# knife: straight edge
		_tri(st, Vector3(-hw, y, 0.003), Vector3(hw, y, 0.003), Vector3(hw, y, 0.0045), line)
		_tri(st, Vector3(-hw, y, 0.003), Vector3(hw, y, 0.0045), Vector3(-hw, y, 0.0045), line)
	# big arrow in front of the blade: where the cut will go
	_tri(st, Vector3(-0.0022, y, 0.009), Vector3(0.0022, y, 0.009), Vector3(0.0022, y, 0.03), line)
	_tri(st, Vector3(-0.0022, y, 0.009), Vector3(0.0022, y, 0.03), Vector3(-0.0022, y, 0.03), line)
	_tri(st, Vector3(-0.009, y, 0.03), Vector3(0.009, y, 0.03), Vector3(0.0, y, 0.045), line)
	return st.commit()


# Preview on the profile (knives in orthographic): X = towards the void, Z = direction.
# x = 0 is the new outline after the pass, the band up to EDGE_DEPTH is the wood removed.
func _make_edge_preview() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var fill := Color(1.0, 1.0, 1.0, 0.3)
	var line := Color(1.0, 1.0, 1.0, 0.95)
	var d := EDGE_DEPTH
	_quad_xz(st, 0.0, d, -0.008, 0.004, fill)
	_quad_xz(st, -0.0005, 0.0, -0.012, 0.03, line) # line of the new outline, also in front
	# arrow in the cut direction, just outside the wood
	var ax := d + 0.004
	_quad_xz(st, ax - 0.0011, ax + 0.0011, 0.008, 0.024, line)
	_tri(st, Vector3(ax - 0.0045, 0.0, 0.024), Vector3(ax + 0.0045, 0.0, 0.024), Vector3(ax, 0.0, 0.033), line)
	return st.commit()


func _quad_xz(st: SurfaceTool, x0: float, x1: float, z0: float, z1: float, col: Color) -> void:
	_tri(st, Vector3(x0, 0.0, z0), Vector3(x1, 0.0, z0), Vector3(x1, 0.0, z1), col)
	_tri(st, Vector3(x0, 0.0, z0), Vector3(x1, 0.0, z1), Vector3(x0, 0.0, z1), col)


func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, col: Color) -> void:
	st.set_color(col)
	st.add_vertex(a)
	st.set_color(col)
	st.add_vertex(b)
	st.set_color(col)
	st.add_vertex(c)


# --- Curl on the blade ----------------------------------------------------------

func _reset_curl() -> void:
	_curl_len = 0.0
	_curl_built = 0.0
	_curl_air = 0.0
	_curl_node.visible = false


func _curl_frame() -> Transform3D:
	var n := _cut_normal()
	var dir := _stroke_dir if _stroke_dir != Vector3.ZERO else _perp(-camera.global_transform.basis.z, n)
	# X = width, Y = normal, Z = backwards relative to the gesture
	return Transform3D(Basis(dir.cross(n).normalized(), n, -dir), _blade + n * 0.0002)


func _place_curl() -> void:
	if not _stroke_active or not (_is_blade()) or _curl_len < 0.002:
		_curl_node.visible = false
		return
	if _curl_len - _curl_built > 0.0015:
		var dims: Vector2 = ChipSystem.CURL_KINDS[_curl_kind()]
		_curl_node.mesh = ChipSystem.curl_mesh(_curl_len, dims.x, dims.y)
		_curl_node.set_instance_shader_parameter("chip_tint", ChipSystem.lin(_curl_color))
		_curl_built = _curl_len
	_curl_node.global_transform = _curl_frame()
	_curl_node.visible = true


func _detach_curl() -> void:
	if _curl_len >= 0.004:
		var xf := _curl_frame()
		var vel := xf.basis.y * 0.15 + xf.basis.z * 0.08 + Vector3(randf_range(-0.05, 0.05), 0.0, randf_range(-0.05, 0.05))
		chips.spawn_curl_at(_curl_len, _curl_kind(), xf, _curl_color, vel)
	_reset_curl()


func _curl_kind() -> String:
	if current == GOUGE:
		return "g"
	return "d" if current == DRAWKNIFE else "k"


# --- Saw -----------------------------------------------------------------------

## Saw: true = horizontal cut on the screen, false = vertical (V key).
func toggle_saw_dir() -> void:
	if _saw.is_empty():
		saw_horizontal = not saw_horizontal


# Axes of the saw cut in the world: [plane normal, direction in which the blade advances].
# Vertical: vertical line on the screen, the blade comes down from the top of the screen.
# Horizontal: horizontal line on the screen, the blade enters from the side of the piece
# closest to the cursor and goes towards the other.
# In both cases the blade advances along the line on the screen and the front of the
# cut is parallel to the view: the piece is cut through its whole thickness
# as it goes, and the kerf you see is straight to the bottom (before it went down towards
# the floor, i.e. slanted through the thickness, and the end of the kerf was crooked).
func _saw_axes(at: Vector3) -> Array:
	var cb := camera.global_transform.basis
	if saw_horizontal:
		var side := cb.x.dot(at - piece.global_position)
		return [cb.y.normalized(), -cb.x.normalized() if side >= 0.0 else cb.x.normalized()]
	var r := Vector3(cb.x.x, 0.0, cb.x.z).normalized()
	# in perspective (piece seen tilted on the bench) the blade goes down plumb, like
	# a real saw; in orthographic along the line on the screen
	return [r, _perp(-cb.y if camera.ortho else Vector3.DOWN, r)]


# Cut plane in the piece for the point `at` (world): [p0, normal, advance,
# strokes] in local coordinates. The directions refer to the pose the piece
# is reaching: if you click while the piece is finishing turning (after a
# view or an arrow) the cut still stays straight on the screen.
func _saw_plane_local(at: Vector3) -> Array:
	var axes := _saw_axes(at)
	var r: Vector3 = axes[0] # normal of the cut plane
	var f: Vector3 = axes[1] # where the cut advances
	var u := r.cross(f).normalized() # direction of the saw strokes
	var gt: Transform3D = piece.goal_transform()
	var gi: Basis = gt.basis.orthonormalized().transposed()
	return [piece.global_transform.affine_inverse() * at,
			(gi * r).normalized(), (gi * f).normalized(), (gi * u).normalized()]


# The last saw cut can be resumed if the piece has not been turned, the
# history has not gone back and you click near the kerf: the blade re-enters its
# cut instead of opening a new one next to it (like a real saw).
func _kerf_continues(plane: Array) -> bool:
	if _kerf.is_empty() or int(_kerf["serial"]) != piece.history_serial():
		return false
	# a cut that has already gone through the piece is finished: clicking on the
	# sawn face means starting another one
	if bool(_kerf["checked"]):
		return false
	var kr: Vector3 = _kerf["r"]
	var kf: Vector3 = _kerf["f"]
	var off := (plane[0] as Vector3) - (_kerf["p0"] as Vector3)
	if absf(off.dot(kr)) >= KERF_SNAP:
		return false
	# same view (parallel plane) or, after turning the piece, a click
	# inside the kerf already made: the blade re-enters the cut as it was
	var same_view := absf(kr.dot(plane[1])) > 0.9995 and kf.dot(plane[2]) > 0.99
	return same_view or off.dot(kf) <= float(_kerf["depth"]) + 0.004


## true while sawing: the piece can be turned to look at the cut (the plane
## stays attached to the piece), but not rewound.
func is_sawing() -> bool:
	return _pressing and current == SAW


func _start_saw() -> void:
	var plane := _saw_plane_local(_hit_pos)
	var p0: Vector3 = plane[0]
	var lf: Vector3 = plane[2]
	var depth := 0.0
	var cut := 0.0
	if _kerf_continues(plane):
		# same plane, same depth: resume from where it stopped
		plane = [_kerf["p0"], _kerf["r"], _kerf["f"], _kerf["u"]]
		p0 = plane[0]
		lf = plane[2]
		depth = _kerf["depth"]
		cut = _kerf["cut"]
	else:
		# the cut starts from the highest point of the piece, so it goes through all of it
		var ext := piece.half_extents()
		var start := INF
		for sx in [-1.0, 1.0]:
			for sy in [-1.0, 1.0]:
				for sz in [-1.0, 1.0]:
					start = minf(start, (Vector3(sx * ext.x, sy * ext.y, sz * ext.z) - p0).dot(lf))
		depth = minf(start, -0.002)
	piece.begin_stroke()
	_stroke_active = true
	_saw = {
		"p0": p0,
		"r": plane[1],
		"f": lf,
		"u": plane[3],
		"depth": depth,
		"travel": 0.0,
		"cut": cut,
		"idle": 0.0,
		"checked": false,
		"h": saw_horizontal,
	}
	sfx.play("tap", -8.0)


func _drag_saw(relative: Vector2) -> void:
	if _saw.is_empty():
		return
	# you saw by moving the mouse along the cut line
	# every movement counts: after turning the piece the line on the screen can be
	# oriented any way
	var along := relative.x if bool(_saw["h"]) else relative.y
	var amount := relative.length()
	if amount <= 0.0:
		return
	_saw["travel"] += along
	var d0: float = _saw["depth"]
	# while the blade is still in the air it goes down faster
	var cut: float = _saw["cut"]
	var d1 := d0 + amount * SAW_RATE * (6.0 if cut <= 0.0 else 1.0)
	var p0: Vector3 = _saw["p0"]
	var lf: Vector3 = _saw["f"]
	var vol := piece.carve_slab(p0 + lf * ((d0 + d1) * 0.5), _saw["r"], lf, _saw["u"],
			piece.voxel_size * 0.9, (d1 - d0) * 0.5 + 0.0002, 0.35)
	_saw["depth"] = d1
	_saw["cut"] = cut + vol
	chips.dust_at(piece.to_global(p0), vol > 0.0)
	_sound_accum += amount
	if _sound_accum > 70.0 and vol > 0.0:
		_sound_accum = 0.0
		sfx.play("saw", -5.0)
	if vol > 0.0:
		_saw["idle"] = 0.0
	elif cut > 0.0:
		# the blade no longer finds wood: the cut has gone through the piece
		_saw["idle"] += amount
		if _saw["idle"] > 90.0 and not _saw["checked"]:
			_saw["checked"] = true
			piece.request_component_check()


func _end_saw() -> void:
	# the check for detached parts is done by piece.end_stroke() on release
	if _saw.is_empty():
		return
	_kerf = _saw.duplicate()
	_kerf["serial"] = piece.history_serial()
	# the cursor returns onto the kerf: while sawing it drifts a bit to the side, so the
	# next click resumes the same cut
	var a := camera.unproject_position(piece.to_global(_saw["p0"]))
	var gb := piece.global_transform.basis
	var dir := Vector2.ZERO
	for v: Vector3 in [_saw["f"], _saw["u"]]:
		var d := camera.unproject_position(piece.to_global(_saw["p0"]) + (gb * v).normalized() * 0.05) - a
		if d.length() > dir.length():
			dir = d
	_saw = {}
	if dir.length() > 1.0 and get_viewport() != null:
		dir = dir.normalized()
		var to := a + dir * dir.dot(_pointer - a)
		if to.distance_to(_pointer) > 1.0 and to.distance_to(_pointer) < 120.0:
			_pointer = to
			get_viewport().warp_mouse(to)


# --- Scraper -------------------------------------------------------------------

# Every 2.5 mm of rubbing the scraper lowers the surface under it by
# a uniform thin layer: it follows the curves (concave and convex), used for the last tenths.
func _scrape_step() -> void:
	if not _stroke_active or not _hit:
		return
	if _hit_pos.distance_to(_scrape_last) < 0.0025:
		return
	_scrape_last = _hit_pos
	var depth := SCRAPE_DEPTH_FINE if _fine else SCRAPE_DEPTH
	var vol := piece.scrape(piece.to_local(_hit_pos), SCRAPE_RADIUS, depth)
	_cutting_now = vol > 0.0
	if vol > 0.0:
		chips.dust_at(_hit_pos + _hit_normal * 0.002, true)
		_sound_accum += 0.0015
		if _sound_accum > 0.006:
			_sound_accum = 0.0
			sfx.play("bench_scraper", -14.0)


## Scraper: how far it would go inside the shape passing here (m, negative =
## wears down the shape). NAN if the guide is off or the cursor is off the piece.
func scrape_left_at(sp: Vector2) -> float:
	if piece.guide_mode == WoodPiece.GUIDE_OFF or not piece.guide_ready:
		return NAN
	var res := piece.raycast(camera.project_ray_origin(sp), camera.project_ray_normal(sp))
	if res.is_empty():
		return NAN
	var f := _fine if _stroke_active else fine
	return -piece.scrape(piece.to_local(res["position"]), SCRAPE_RADIUS, SCRAPE_DEPTH_FINE if f else SCRAPE_DEPTH, true)


# Flat ring (scraper footprint) on the XZ plane.
func _make_disk(r: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var fill := Color(1.0, 1.0, 1.0, 0.25)
	var line := Color(1.0, 1.0, 1.0, 0.95)
	var seg := 24
	for i in seg:
		var a0 := TAU * i / seg
		var a1 := TAU * (i + 1) / seg
		var o0 := Vector3(cos(a0), 0.0, sin(a0))
		var o1 := Vector3(cos(a1), 0.0, sin(a1))
		_tri(st, Vector3(0.0, 0.0003, 0.0), o0 * r + Vector3.UP * 0.0003, o1 * r + Vector3.UP * 0.0003, fill)
		_tri(st, o0 * r, o0 * (r + 0.0007), o1 * (r + 0.0007), line)
		_tri(st, o0 * r, o1 * (r + 0.0007), o1 * r, line)
	return st.commit()


# --- Sandpaper --------------------------------------------------------------

func _sand_step(delta: float) -> void:
	_sand_timer += delta
	_sand_sound -= delta
	if _sand_timer < 1.0 / 30.0:
		return
	_sand_timer = 0.0
	if not (_hit and _sand_moved):
		chips.dust_at(Vector3.ZERO, false)
		return
	_sand_moved = false
	if not _stroke_active:
		piece.begin_stroke()
		_stroke_active = true
	var inv := piece.global_transform.affine_inverse()
	var g: Array = GRITS[grit]
	piece.sand(inv * _hit_pos, g[0], g[1], g[2], g[3], g[4])
	chips.dust_at(_hit_pos + _hit_normal * 0.002, true)
	if _sand_sound <= 0.0:
		_sand_sound = 0.2
		sfx.play("sand", -14.0)


# --- 3D model of the tool --------------------------------------------------

func _place_model(delta: float) -> void:
	var m := _models[current]
	var cb := camera.global_transform.basis
	var target := Transform3D()
	if current == SAW and not _saw.is_empty():
		var gb := piece.global_transform.basis
		var f: Vector3 = (gb * _saw["f"]).normalized()
		var r: Vector3 = (gb * _saw["r"]).normalized()
		var u: Vector3 = (gb * _saw["u"]).normalized()
		var p0 := piece.to_global(_saw["p0"])
		var depth := maxf(float(_saw["depth"]), 0.0)
		# handle towards you, teeth downward, blade in the cut plane
		target.basis = Basis(-u, -f, -r)
		target.origin = p0 + f * depth + u * sin(float(_saw["travel"]) * 0.025) * 0.04
	elif _stroke_active and (_is_blade()):
		target = _pose_on_surface(cb, _blade, _cut_normal())
	elif _ortho_straight() and not _hover_edge.is_empty():
		target = _pose_on_surface(cb, _hover_edge["p"], _hover_edge["n"])
	elif _hit:
		var hn := _hit_normal
		if _ortho_straight():
			hn = cb.z
		elif (_is_blade()) and _hover_fit_n != Vector3.ZERO:
			hn = _hover_fit_n
		target = _pose_on_surface(cb, _hit_pos, hn)
	else:
		# tool "in hand", under the cursor
		var from := camera.project_ray_origin(_pointer)
		var dir := camera.project_ray_normal(_pointer)
		target.origin = from + dir * 0.3
		target.basis = cb * Basis(Vector3.RIGHT, deg_to_rad(-50.0))
	var t := 1.0 - exp(-delta * 30.0)
	m.global_transform = m.global_transform.interpolate_with(target, t)


func _pose_on_surface(cb: Basis, pos: Vector3, n: Vector3) -> Transform3D:
	var t := Transform3D()
	match current:
		AXE, CHISEL:
			var d := _strike_dir()
			var y := -d
			# axe: handle to the right; chisel: blade seen flat
			var x := _perp(cb.x, y) if current == AXE else _perp(cb.z, y)
			t.basis = Basis(x, y, x.cross(y).normalized())
			var lift := 0.06 * _charge if current == AXE else 0.0
			t.origin = pos - d * (0.012 * _kick + lift + 0.0005)
		KNIFE:
			# as in real carving: edge across the cut, blade almost lying
			# on the surface (back a bit raised, behind the edge),
			# handle to the side towards the right. The cutting point is near the tip.
			var s := _current_cut_dir(n)
			var across := n.cross(s).normalized()
			# handle towards the right or towards you (never towards the back, where it looks upright)
			if across.dot(cb.x) + across.dot(cb.z) * 0.8 < 0.0:
				across = -across
			if camera.ortho and absf(n.dot(cb.z)) < 0.5:
				# on the profile the edge crosses the thickness (towards you): the handle
				# tilts back and out of the wood, so it is seen three-quarters
				across = (cb.z * 0.75 + n * 0.45 - s * 0.45).normalized()
			var x := (across + n * 0.22).normalized() # from the tip towards the handle
			var y := _perp(-s + n * 0.3, x) # from the edge towards the back
			t.basis = Basis(x, y, x.cross(y).normalized())
			t.origin = pos - x * 0.012
		GOUGE:
			var s := _current_cut_dir(n)
			var y := (n * 0.55 - s * 0.45 + cb.x * 0.3).normalized()
			var x := _perp(cb.z, y)
			t.basis = Basis(x, y, x.cross(y).normalized())
			t.origin = pos
		DRAWKNIFE:
			# blade across the gesture, handles coming towards the puller
			var s := _current_cut_dir(n)
			var x := _perp(n.cross(s), n)
			if x.dot(cb.x) < 0.0:
				x = -x
			var y := _perp(n * 0.8 - s * 0.6, x)
			t.basis = Basis(x, y, x.cross(y).normalized())
			t.origin = pos
		SAW:
			var axes := _saw_axes(pos)
			var r: Vector3 = axes[0]
			var f: Vector3 = axes[1]
			t.basis = Basis(-r.cross(f).normalized(), -f, -r)
			t.origin = pos
		SAND:
			var x := _perp(cb.x, n)
			t.basis = Basis(x, n, x.cross(n).normalized())
			t.origin = pos + n * 0.0006 + x * sin(_scrub_phase) * 0.004
		SCRAPER:
			# steel blade tilted forward, the edge resting on the surface
			var x := _perp(cb.x, n)
			var y := (n * 0.6 + cb.z * 0.5 - x.cross(n).normalized() * 0.2).normalized()
			y = _perp(y, x)
			t.basis = Basis(x, y, x.cross(y).normalized())
			t.origin = pos + n * 0.0003
	return t


# Component of v perpendicular to n (normalized), with a safe fallback.
func _perp(v: Vector3, n: Vector3) -> Vector3:
	var p := v - n * v.dot(n)
	if p.length_squared() < 1e-10:
		p = n.cross(Vector3.UP)
		if p.length_squared() < 1e-10:
			p = n.cross(Vector3.RIGHT)
	return p.normalized()
