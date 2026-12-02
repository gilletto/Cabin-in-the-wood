extends AnimatableBody3D
## Carvable piece of wood.
##
## The wood is a 3D grid of numbers (SDF): each cell says how far inside
## the wood (negative value) or outside (positive) it is, in voxels. Tools remove
## material by raising these values; after each change only the touched
## chunks are rebuilt, in parallel on threads (see surface_nets.gd).

signal offcut_created(offcut: RigidBody3D)
signal crumbs_removed(world_pos: Vector3, volume: float, color: Color)

const SurfaceNets := preload("res://scripts/wood/surface_nets.gd")
const Offcut := preload("res://scripts/wood/offcut.gd")
const GuideShapes := preload("res://scripts/wood/guide_shapes.gd")
const WOOD_SHADER := preload("res://shaders/wood_grain.gdshader")
const GUIDE_SHADER := preload("res://shaders/guide_ghost.gdshader")

enum { GUIDE_OFF, GUIDE_VISIBLE, GUIDE_PROTECT }

const BAND := 2.0 ## distance saved only near the surface (in voxels)
const PAD := 2 ## air cells around the piece
const CHUNK := 8 ## side of a compute chunk (cells)
const GROUP := 3 ## chunks per side in a draw group (fewer draw calls)
const COLLISION_STRIDE := 2 ## the shavings' collisions use every other cell
const MAX_UNDO := 100 ## rewind steps (saved compressed: a few MB in total)
const MIN_OFFCUT_VOXELS := 80
const BARK := 0.0045 ## bark thickness (m), as in the shader

@export var voxel_size := 0.0015 ## 1.5 mm
@export var log_radius := 0.065 ## radius of the log the piece was split from
@export var blank_length := 0.22
@export var split_offset := 0.008 ## the split passes just above the pith

var nx := 0
var ny := 0
var nz := 0
var sdf := PackedFloat32Array()
var grid_origin := Vector3.ZERO ## local position of cell (0, 0, 0)
var pith_yz := Vector2.ZERO ## where the pith passes (long axis X)
var material: ShaderMaterial

# Statistics for the performance counter (F3)
var last_edit_ms := 0.0
var avg_edit_ms := 0.0
var peak_edit_ms := 0.0
var last_rebuild_ms := 0.0
var last_collision_ms := 0.0
var triangle_count := 0
var edit_serial := 0

var _ncx := 0
var _ncy := 0
var _ncz := 0
var _ngx := 0
var _ngy := 0
var _ngz := 0
var _chunks: Array = []
var _group_tris := PackedInt32Array()
var _groups := {}
var _dirty := {}
var _pending_brush_ms := 0.0
var _undo: Array = []
var _undo_serial := 0
var _task_list: Array = []
var _task_results: Array = []
var _mutex := Mutex.new()
var _comp_task := -1
var _comp_undo_serial := 0
var _comp_result := {}
var _comp_again := false
var _mesh_root: Node3D
var _home := Transform3D()
var _goal_basis := Basis()
var _goal_pos := Vector3.ZERO
var _ref := PackedFloat32Array() ## surface at the start of the gesture (see begin_stroke)
var _collision_dirty := {}
var _collision_timer := 0.0
var _group_list: Array = []
var _group_results: Array = []
var _coll_list: Array = []
var _coll_results: Array = []
var debug_skip_collision := false ## only for the automatic test measurements

## Guide shape (a spoon): 0 off, 1 visible, 2 visible and protected.
var guide_mode: int = GUIDE_OFF
var guide_shape: int = 0 ## shape to carve (GuideShapes.NAMES)
var guide_ready := false
var _guide := PackedFloat32Array()
var _protect := false
var _guide_node: MeshInstance3D
var _guide_task := -1
var _guide_serial := 0
var _guide_result := {}
# area touched by the current gesture (cells), for the end-of-gesture cleanup
var _stroke_min := Vector3i(1 << 30, 1 << 30, 1 << 30)
var _stroke_max := Vector3i(-1, -1, -1)

const THIN_CORE := 0.75 ## sheets thinner than ~2 × this (in voxels) detach at the end of the gesture
const SAND_DEADZONE := 0.15 ## sandpaper: bumps below this height (voxels) stay
const SAND_CREST := 0.2 ## sandpaper: points higher than this above the mean are ridges
const SAND_EDGE := 0.1 ## sandpaper: bevels only where the curvature is that of a sharp edge
const REFERENCE_TABLE_Y := 0.93 ## bench plane, where the reference rests
const GUIDE_WIDE := 10.0 ## distance from the shape seen by the pencil marks (voxels, ~15 mm)
const REFERENCE_X := -0.24 ## the reference is on the left of the piece

## Judging tolerance (m), single for previews, texts and marks on the wood.
## Within TOL_ON above the shape you are "on the shape"; an error (red) is flagged
## only when you dig more than TOL_OVER inside the shape. It is a relaxed game:
## tenths of a millimetre that the eye cannot see do not count.
const TOL_ON := 0.0006
const TOL_OVER := 0.001

# gesture in progress: if no cell changes it does not take up a rewind
# step; if no cell goes from wood to air there is no need to look for
# detached pieces
var _stroke_open := false
var _stroke_changed := false
var _stroke_flipped := false

var reference_visible := false ## reference spoon on the bench (C key)
var _reference: MeshInstance3D


func _ready() -> void:
	# With physics synchronization Godot would defer every movement to the next
	# physics step: the piece would move in jerks.
	sync_to_physics = false
	material = ShaderMaterial.new()
	material.shader = WOOD_SHADER
	_mesh_root = Node3D.new()
	_mesh_root.name = "Meshes"
	add_child(_mesh_root)
	_home = global_transform
	_goal_basis = _home.basis
	_goal_pos = _home.origin
	new_blank()


# On exit I wait for the computations still running on the other threads.
func _exit_tree() -> void:
	if _guide_task != -1:
		WorkerThreadPool.wait_for_task_completion(_guide_task)
		_guide_task = -1
	if _comp_task != -1:
		WorkerThreadPool.wait_for_task_completion(_comp_task)
		_comp_task = -1


func _process(delta: float) -> void:
	_follow_pose(delta)
	peak_edit_ms *= pow(0.5, delta / 2.0)
	_flush_dirty(true)
	_poll_components()
	_poll_guide()
	# The collisions are only needed by the shavings: updating them a few times a second is enough.
	_collision_timer += delta
	if not _collision_dirty.is_empty() and _collision_timer >= 0.3 and not debug_skip_collision:
		_update_collision()


## Changes the guide shape state: off -> visible -> visible and protected.
func cycle_guide() -> int:
	guide_mode = (guide_mode + 1) % 3
	_apply_guide_mode()
	return guide_mode


func _apply_guide_mode() -> void:
	_protect = guide_mode == GUIDE_PROTECT and guide_ready
	if _guide_node != null:
		_guide_node.visible = guide_mode != GUIDE_OFF
	# "pencil" marks on the wood: outline of the shape and wood to remove
	material.set_shader_parameter("guide_marks", 1.0 if guide_mode != GUIDE_OFF and guide_ready else 0.0)


# The guide also goes to the wood shader as a 3D texture (one slice per z),
# so the surface knows how far it is from the final shape.
func _upload_guide_texture(wide: PackedFloat32Array, top: PackedFloat32Array, side: PackedFloat32Array,
		endv: PackedFloat32Array) -> void:
	material.set_shader_parameter("guide_end", ImageTexture.create_from_image(
			Image.create_from_data(ny, nz, false, Image.FORMAT_RF, endv.to_byte_array())))
	material.set_shader_parameter("guide_top", ImageTexture.create_from_image(
			Image.create_from_data(nx, nz, false, Image.FORMAT_RF, top.to_byte_array())))
	material.set_shader_parameter("guide_side", ImageTexture.create_from_image(
			Image.create_from_data(nx, ny, false, Image.FORMAT_RF, side.to_byte_array())))
	var bytes := wide.to_byte_array()
	var slice := nx * ny * 4
	var imgs: Array[Image] = []
	for z in nz:
		imgs.append(Image.create_from_data(nx, ny, false, Image.FORMAT_RF, bytes.slice(z * slice, (z + 1) * slice)))
	var tex := ImageTexture3D.new()
	tex.create(Image.FORMAT_RF, nx, ny, nz, false, imgs)
	material.set_shader_parameter("guide_tex", tex)
	material.set_shader_parameter("guide_origin", grid_origin)
	material.set_shader_parameter("guide_dims", Vector3(nx, ny, nz))
	material.set_shader_parameter("guide_voxel", voxel_size)
	material.set_shader_parameter("guide_over", TOL_OVER / voxel_size)


# The guide is computed in the background when a new piece arrives.
func _start_guide() -> void:
	if _guide_task != -1:
		WorkerThreadPool.wait_for_task_completion(_guide_task)
		_guide_task = -1
	guide_ready = false
	_guide = PackedFloat32Array()
	_guide_serial += 1
	_apply_guide_mode()
	_guide_task = WorkerThreadPool.add_task(
			_guide_task_fn.bind(nx, ny, nz, grid_origin, voxel_size, _guide_serial, sdf.duplicate(), guide_shape),
			false, "Wood: guide shape")


## Changes the shape to carve (M key): restarts from a new raw piece.
func cycle_shape() -> int:
	guide_shape = (guide_shape + 1) % GuideShapes.NAMES.size()
	new_blank()
	return guide_shape


func _guide_task_fn(sx: int, sy: int, sz: int, origin: Vector3, voxel: float, serial: int,
		blank: PackedFloat32Array, shape: int) -> void:
	# distance from the shape up to ~15 mm for the pencil marks (level curves),
	# clamped to ±BAND for the tools and the mesh, like the wood
	var wide := GuideShapes.build_grid(sx, sy, sz, origin, voxel, GUIDE_WIDE, shape)
	var grid := PackedFloat32Array()
	grid.resize(wide.size())
	for i in wide.size():
		grid[i] = clampf(wide[i], -BAND, BAND)
	var mesh := SurfaceNets.build_chunk(grid, sx, sy, sz, 0, 0, 0, maxi(sx, maxi(sy, sz)), voxel, origin)
	var ref := _reference_mesh(grid, blank, sx, sy, sz, origin, voxel)
	# "pencil-drawn" outlines: top view (x, z) and side profile (x, y).
	# The minimum along the column is the distance from the projected shape.
	var top := PackedFloat32Array()
	top.resize(sx * sz)
	top.fill(BAND)
	var side := PackedFloat32Array()
	side.resize(sx * sy)
	side.fill(BAND)
	var endv := PackedFloat32Array() # end view (y, z): for shapes worked standing
	endv.resize(sy * sz)
	endv.fill(BAND)
	for z in sz:
		for y in sy:
			var row := sx * (y + sy * z)
			for x in sx:
				var v := grid[row + x]
				if v < BAND:
					top[x + sx * z] = minf(top[x + sx * z], v)
					side[x + sx * y] = minf(side[x + sx * y], v)
					endv[y + sy * z] = minf(endv[y + sy * z], v)
	_mutex.lock()
	_guide_result = {"serial": serial, "grid": grid, "wide": wide, "mesh": mesh, "top": top, "side": side, "end": endv, "ref": ref}
	_mutex.unlock()


# Reference: the finished spoon, derived from the raw piece (wood ∩ shape),
# with the same grain it would have if really carved. Only the bounding box
# of the shape, to be quick. Runs on the guide thread.
func _reference_mesh(grid: PackedFloat32Array, blank: PackedFloat32Array, sx: int, sy: int, sz: int,
		origin: Vector3, voxel: float) -> Array:
	var lo := Vector3i(sx, sy, sz)
	var hi := Vector3i(-1, -1, -1)
	for z in sz:
		for y in sy:
			var row := sx * (y + sy * z)
			for x in sx:
				if grid[row + x] < 0.0 and blank[row + x] < 0.0:
					lo = lo.min(Vector3i(x, y, z))
					hi = hi.max(Vector3i(x, y, z))
	if hi.x < 0:
		return []
	lo = (lo - Vector3i.ONE * PAD).max(Vector3i.ZERO)
	hi = (hi + Vector3i.ONE * PAD).min(Vector3i(sx - 1, sy - 1, sz - 1))
	var d := hi - lo + Vector3i.ONE
	var sub := PackedFloat32Array()
	sub.resize(d.x * d.y * d.z)
	for z in d.z:
		for y in d.y:
			var src := sx * ((y + lo.y) + sy * (z + lo.z)) + lo.x
			var dst := d.x * (y + d.y * z)
			for x in d.x:
				sub[dst + x] = maxf(grid[src + x], blank[src + x])
	var sub_origin := origin + Vector3(lo) * voxel
	return SurfaceNets.build_chunk(sub, d.x, d.y, d.z, 0, 0, 0, maxi(d.x, maxi(d.y, d.z)), voxel, sub_origin)


## How much is missing to the final shape at point `local` (metres): positive = wood
## still to remove, negative = dug too much. NAN if the guide is off.
func guide_distance_at(local: Vector3) -> float:
	if guide_mode == GUIDE_OFF or not guide_ready:
		return NAN
	return GuideShapes.dist(guide_shape, local)


## Shows or hides the reference spoon on the bench (C key).
func toggle_reference() -> bool:
	reference_visible = not reference_visible
	if _reference != null:
		_reference.visible = reference_visible
	return reference_visible


func _apply_reference(data: Array) -> void:
	if _reference == null:
		_reference = MeshInstance3D.new()
		_reference.name = "Reference"
		_reference.material_override = material
		get_parent().add_child.call_deferred(_reference)
	if data.is_empty():
		_reference.mesh = null
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = data[0]
	arrays[Mesh.ARRAY_NORMAL] = data[1]
	arrays[Mesh.ARRAY_INDEX] = data[2]
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_reference.mesh = am
	# resting on the bench to the left of the piece, bowl up and towards you,
	# handle towards the wall; no pencil marks
	var bottom := am.get_aabb().position.y
	var b := Basis(Vector3.UP, -PI * 0.5) * _home.basis
	_reference.transform = Transform3D(b, Vector3(_home.origin.x + REFERENCE_X, REFERENCE_TABLE_Y - bottom, _home.origin.z))
	_reference.set_instance_shader_parameter("marks_on", 0.0)
	_reference.visible = reference_visible


func _poll_guide() -> void:
	if _guide_task == -1 or not WorkerThreadPool.is_task_completed(_guide_task):
		return
	WorkerThreadPool.wait_for_task_completion(_guide_task)
	_guide_task = -1
	_mutex.lock()
	var res := _guide_result
	_guide_result = {}
	_mutex.unlock()
	if res.is_empty() or res["serial"] != _guide_serial:
		return
	_guide = res["grid"]
	guide_ready = true
	_upload_guide_texture(res["wide"], res["top"], res["side"], res["end"])
	_apply_reference(res["ref"])
	var mesh_data: Array = res["mesh"]
	if _guide_node == null:
		_guide_node = MeshInstance3D.new()
		_guide_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mat := ShaderMaterial.new()
		mat.shader = GUIDE_SHADER
		_guide_node.material_override = mat
		_mesh_root.add_child(_guide_node)
	if not mesh_data.is_empty():
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = mesh_data[0]
		arrays[Mesh.ARRAY_NORMAL] = mesh_data[1]
		arrays[Mesh.ARRAY_INDEX] = mesh_data[2]
		var am := ArrayMesh.new()
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		_guide_node.mesh = am
	_apply_guide_mode()


## Ray against the wood, computed directly on the grid (always
## up to date, even halfway through a gesture). Returns position and normal in the
## world, or {} if the ray does not touch the piece.
func raycast(from: Vector3, dir: Vector3, max_dist := 3.0, on_stroke_start := false) -> Dictionary:
	var g := _ref if on_stroke_start and not _ref.is_empty() else sdf
	var inv := global_transform.affine_inverse()
	var o := inv * from
	var d := (inv.basis * dir).normalized()
	var ext := half_extents()
	var t0 := 0.0
	var t1 := max_dist
	for axis in 3:
		if absf(d[axis]) < 1e-9:
			if o[axis] < -ext[axis] or o[axis] > ext[axis]:
				return {}
		else:
			var ta := (-ext[axis] - o[axis]) / d[axis]
			var tb := (ext[axis] - o[axis]) / d[axis]
			t0 = maxf(t0, minf(ta, tb))
			t1 = minf(t1, maxf(ta, tb))
	if t0 > t1:
		return {}
	var prev_t := t0
	var t := t0
	while t <= t1:
		var v := _sample_in(g, o + d * t)
		if v < 0.0:
			# I refine the contact point between the last step outside and this one
			var a := prev_t
			var b := t
			for k in 6:
				var m := (a + b) * 0.5
				if _sample_in(g, o + d * m) < 0.0:
					b = m
				else:
					a = m
			var lp := o + d * b
			return {"position": to_global(lp), "normal": (global_transform.basis * sample_normal(lp)).normalized()}
		prev_t = t
		t += maxf(v * voxel_size * 0.8, voxel_size * 0.5)
	return {}


# --- Raw piece -------------------------------------------------------------

## Creates a new raw piece: a split half-log, with the bark below.
func new_blank() -> void:
	var r := log_radius
	var s := split_offset
	var height := r - s
	var width := 2.0 * sqrt(r * r - s * s)
	pith_yz = Vector2((r + s) * 0.5, 0.0)
	nx = ceili(blank_length / voxel_size) + PAD * 2 + 1
	ny = ceili(height / voxel_size) + PAD * 2 + 1
	nz = ceili(width / voxel_size) + PAD * 2 + 1
	grid_origin = -Vector3(nx - 1, ny - 1, nz - 1) * voxel_size * 0.5
	sdf = PackedFloat32Array()
	sdf.resize(nx * ny * nz)
	var half_len := blank_length * 0.5
	var top := pith_yz.x - s
	for z in nz:
		var pz := grid_origin.z + z * voxel_size
		for y in ny:
			var py := grid_origin.y + y * voxel_size
			var dy := py - pith_yz.x
			var dz := pz - pith_yz.y
			var d_cyl := sqrt(dy * dy + dz * dz) - r
			var d_top := py - top
			var row := nx * (y + ny * z)
			for x in nx:
				var d_end := absf(grid_origin.x + x * voxel_size) - half_len
				var d := maxf(maxf(d_cyl, d_top), d_end)
				sdf[row + x] = clampf(d / voxel_size, -BAND, BAND)
	material.set_shader_parameter("pith_yz", pith_yz)
	material.set_shader_parameter("log_radius", log_radius)
	material.set_shader_parameter("bark_thickness", BARK)
	_undo.clear()
	_stroke_open = false
	_undo_serial += 1
	edit_serial += 1
	_init_chunks()
	_rebuild_all()
	_start_guide()


func top_y() -> float:
	return pith_yz.x - split_offset


func half_extents() -> Vector3:
	return Vector3(nx - 1, ny - 1, nz - 1) * voxel_size * 0.5


# --- Piece movement ------------------------------------------------------

# Mouse and keys move a "goal" pose; the piece reaches it with a very
# slight damping, so the movement stays smooth even if the mouse events
# arrive irregularly.

## Rotates the piece following the mouse, relative to the view.
func rotate_by(cam_basis: Basis, rel: Vector2) -> void:
	var b := _goal_basis
	b = Basis(cam_basis.y.normalized(), rel.x * 0.008) * b
	b = Basis(cam_basis.x.normalized(), rel.y * 0.008) * b
	_goal_basis = b.orthonormalized()


## Turns the piece around the vertical.
func spin(angle: float) -> void:
	_goal_basis = (Basis(Vector3.UP, angle) * _goal_basis).orthonormalized()


## Moves the piece in the view plane, within an area above the bench.
func move_by(cam_basis: Basis, rel: Vector2) -> void:
	var p := _goal_pos + (cam_basis.x * rel.x - cam_basis.y * rel.y) * 0.0006
	var off := (p - _home.origin).clamp(Vector3(-0.45, -0.06, -0.25), Vector3(0.45, 0.25, 0.25))
	_goal_pos = _home.origin + off


func reset_pose() -> void:
	_goal_basis = _home.basis
	_goal_pos = _home.origin


## Pose the piece is reaching (same as the current one when still).
func goal_transform() -> Transform3D:
	return Transform3D(_goal_basis, _goal_pos)


## Changes when the piece's history goes back (rewind) or restarts from a new piece.
func history_serial() -> int:
	return _undo_serial


## Only the wanted orientation (the position stays the current one).
func set_goal_basis(b: Basis) -> void:
	_goal_basis = b.orthonormalized()


## Rotates in steps around a world axis (arrows: 15° at a time).
func rotate_step(axis: Vector3, angle: float) -> void:
	_goal_basis = (Basis(axis.normalized(), angle) * _goal_basis).orthonormalized()


## Wanted pose (orientation + offset from the starting position).
## Used by the automatic test instead of mouse dragging.
func set_goal_pose(b: Basis, offset := Vector3.ZERO) -> void:
	_goal_basis = b.orthonormalized()
	_goal_pos = _home.origin + offset


## true while detached parts are being searched in the background after a saw cut.
func is_checking() -> bool:
	return _comp_task != -1 or _comp_again


## Comparison between the piece and the guide shape: how much of the shape's volume is
## still wood (intact) and how much wood is still outside the shape (to remove).
## Precise measure of the surface: on every grid edge where the wood
## goes from inside to outside the exact surface point is found
## (interpolated) and the true distance from the mathematical shape is measured.
## err > 0: wood still to remove; err < 0: dug beyond the shape.
## (guide_report measures on the grid nodes: even a perfect carving
## ends up at ~half a cell from the shape; this one does not.)
func surface_report() -> Dictionary:
	var errs := PackedFloat32Array()
	var worst_e := 0.0
	var worst_p := Vector3.ZERO
	var over_pts := PackedVector3Array()
	var sxy := nx * ny
	for z in nz:
		for y in ny:
			var row := nx * (y + ny * z)
			for x in nx:
				var i := row + x
				var a := sdf[i]
				for k in 3:
					var j := i + (1 if k == 0 else (nx if k == 1 else sxy))
					if (k == 0 and x == nx - 1) or (k == 1 and y == ny - 1) or (k == 2 and z == nz - 1):
						continue
					var b := sdf[j]
					if (a < 0.0) == (b < 0.0):
						continue
					var t := a / (a - b)
					var g := Vector3(x, y, z)
					g[k] += t
					var sp := grid_origin + g * voxel_size
					var e := GuideShapes.dist(guide_shape, sp) * 1000.0
					errs.append(e)
					if e < worst_e:
						worst_e = e
						worst_p = sp
					if e < -0.25:
						over_pts.append(sp)
	var n := errs.size()
	if n == 0:
		return {}
	var abs_sum := 0.0
	var in025 := 0
	var in05 := 0
	var over := 0
	var thick := 0
	var tol := 0
	var worst := 0.0
	for e in errs:
		abs_sum += absf(e)
		if e >= -TOL_OVER * 1000.0 and e <= TOL_ON * 1000.0:
			tol += 1
		if absf(e) <= 0.25:
			in025 += 1
		if absf(e) <= 0.5:
			in05 += 1
		if e < -0.25:
			over += 1
		if e > 0.5:
			thick += 1
		worst = minf(worst, e)
	return {
		"mean_error_mm": abs_sum / n,
		"within_025_pct": 100.0 * in025 / n,
		"within_05_pct": 100.0 * in05 / n,
		"within_tolerance_pct": 100.0 * tol / n, # "on the shape" for the game (TOL_ON / TOL_OVER)
		"beyond_shape_pct": 100.0 * over / n, # dug more than 0.25 mm inside the shape
		"to_remove_pct": 100.0 * thick / n, # more than 0.5 mm of wood above the shape
		"beyond_max_mm": -worst,
		"beyond_max_where": worst_p,
		"beyond_points": over_pts,
	}


func guide_report() -> Dictionary:
	if not guide_ready:
		return {}
	var total := 0
	var kept := 0
	var excess := 0
	for i in sdf.size():
		var wood := sdf[i] < 0.0
		if _guide[i] < 0.0:
			total += 1
			if wood:
				kept += 1
		elif wood:
			excess += 1
	var v3 := voxel_size * voxel_size * voxel_size * 1e6
	# wood surface: how far it is from the shape and how "straight" it is relative
	# to the shape (angle between the normals: steps and ridges raise it)
	var sxy := nx * ny
	var surf := 0
	var near := 0
	var dist_sum := 0.0
	var ang_sum := 0.0
	var ang_n := 0
	for z in range(1, nz - 1):
		for y in range(1, ny - 1):
			var row := nx * (y + ny * z)
			for x in range(1, nx - 1):
				var i := row + x
				if sdf[i] >= 0.0:
					continue
				if sdf[i - 1] < 0.0 and sdf[i + 1] < 0.0 and sdf[i - nx] < 0.0 and sdf[i + nx] < 0.0 \
						and sdf[i - sxy] < 0.0 and sdf[i + sxy] < 0.0:
					continue
				var gv := _guide[i]
				surf += 1
				dist_sum += absf(gv)
				if absf(gv) <= 0.5:
					near += 1
				if absf(gv) < 1.5:
					var gw := Vector3(sdf[i + 1] - sdf[i - 1], sdf[i + nx] - sdf[i - nx], sdf[i + sxy] - sdf[i - sxy])
					var gg := Vector3(_guide[i + 1] - _guide[i - 1], _guide[i + nx] - _guide[i - nx], _guide[i + sxy] - _guide[i - sxy])
					if gw.length_squared() > 0.01 and gg.length_squared() > 0.01:
						ang_sum += rad_to_deg(gw.angle_to(gg))
						ang_n += 1
	return {
		"guide_volume_cm3": total * v3,
		"intact_pct": 100.0 * kept / maxi(total, 1),
		"excess_cm3": excess * v3,
		"deviation_mm": dist_sum / maxi(surf, 1) * voxel_size * 1000.0, # (distances beyond 3 mm count as 3 mm)
		"within_075mm_pct": 100.0 * near / maxi(surf, 1),
		"normals_deg": ang_sum / maxi(ang_n, 1),
	}


func _follow_pose(delta: float) -> void:
	var cur := global_transform
	var goal_q := _goal_basis.get_rotation_quaternion()
	var cur_q := cur.basis.get_rotation_quaternion()
	if cur.origin.distance_to(_goal_pos) < 1e-6 and cur_q.angle_to(goal_q) < 1e-5:
		return
	var k := 1.0 - exp(-delta * 25.0)
	var q := cur_q.slerp(goal_q, k)
	var o := cur.origin.lerp(_goal_pos, k)
	# almost arrived: stops exactly on the goal
	if o.distance_to(_goal_pos) < 2e-5 and q.angle_to(goal_q) < 2e-4:
		q = goal_q
		o = _goal_pos
	global_transform = Transform3D(Basis(q), o)


# --- Tools: remove material (local coordinates, metres) -------------------

## Oriented ellipsoid (axe, chisel, knife). The axes are the columns
## of `axes`, `radii` the semi-axes. Returns the removed volume in m³.
func carve_ellipsoid(center: Vector3, axes: Basis, radii: Vector3) -> float:
	var t0 := Time.get_ticks_usec()
	var ext := maxf(radii.x, maxf(radii.y, radii.z)) + BAND * voxel_size
	var box := _grid_box(center - Vector3.ONE * ext, center + Vector3.ONE * ext)
	if box.is_empty():
		return 0.0
	var gmin: Vector3i = box[0]
	var gmax: Vector3i = box[1]
	var a1 := axes.x.normalized()
	var a2 := axes.y.normalized()
	var a3 := axes.z.normalized()
	var i2 := Vector3(1.0 / (radii.x * radii.x), 1.0 / (radii.y * radii.y), 1.0 / (radii.z * radii.z))
	var i4 := i2 * i2
	var rmin := minf(radii.x, minf(radii.y, radii.z))
	var inv_v := 1.0 / voxel_size
	var flips := 0
	var changed := false
	var prot := _protect
	var g := _guide
	for z in range(gmin.z, gmax.z + 1):
		for y in range(gmin.y, gmax.y + 1):
			var row := nx * (y + ny * z)
			var base := grid_origin + Vector3(0.0, y, z) * voxel_size - center
			for x in range(gmin.x, gmax.x + 1):
				var q := base + Vector3(x * voxel_size, 0.0, 0.0)
				var qx := q.dot(a1)
				var qy := q.dot(a2)
				var qz := q.dot(a3)
				# approximate distance from the ellipsoid (Inigo Quilez's formula)
				var k0 := sqrt(qx * qx * i2.x + qy * qy * i2.y + qz * qz * i2.z)
				var k1 := sqrt(qx * qx * i4.x + qy * qy * i4.y + qz * qz * i4.z)
				var d := k0 * (k0 - 1.0) / k1 if k1 > 1e-12 else -rmin
				var i := row + x
				var ov := sdf[i]
				var nv := minf(-d * inv_v, BAND)
				if prot:
					nv = minf(nv, g[i]) # the protected shape is not touched
				if nv > ov:
					if ov < 0.0 and nv >= 0.0:
						flips += 1
					sdf[i] = nv
					changed = true
	_after_edit(gmin, gmax, t0, changed, flips > 0)
	return flips * voxel_size * voxel_size * voxel_size


## Segment a-b with radius (gouge: digs a U-shaped channel).
func carve_capsule(a: Vector3, b: Vector3, radius: float) -> float:
	var t0 := Time.get_ticks_usec()
	var m := radius + BAND * voxel_size
	var lo := Vector3(minf(a.x, b.x), minf(a.y, b.y), minf(a.z, b.z)) - Vector3.ONE * m
	var hi := Vector3(maxf(a.x, b.x), maxf(a.y, b.y), maxf(a.z, b.z)) + Vector3.ONE * m
	var box := _grid_box(lo, hi)
	if box.is_empty():
		return 0.0
	var gmin: Vector3i = box[0]
	var gmax: Vector3i = box[1]
	var ba := b - a
	var bb := maxf(ba.dot(ba), 1e-12)
	var inv_v := 1.0 / voxel_size
	var flips := 0
	var changed := false
	var prot := _protect
	var g := _guide
	for z in range(gmin.z, gmax.z + 1):
		for y in range(gmin.y, gmax.y + 1):
			var row := nx * (y + ny * z)
			var base := grid_origin + Vector3(0.0, y, z) * voxel_size - a
			for x in range(gmin.x, gmax.x + 1):
				var pa := base + Vector3(x * voxel_size, 0.0, 0.0)
				var h := clampf(pa.dot(ba) / bb, 0.0, 1.0)
				var d := (pa - ba * h).length() - radius
				var i := row + x
				var ov := sdf[i]
				var nv := minf(-d * inv_v, BAND)
				if prot:
					nv = minf(nv, g[i]) # the protected shape is not touched
				if nv > ov:
					if ov < 0.0 and nv >= 0.0:
						flips += 1
					sdf[i] = nv
					changed = true
	_after_edit(gmin, gmax, t0, changed, flips > 0)
	return flips * voxel_size * voxel_size * voxel_size


## Thin slab (saw): oriented box with semi-axes (half_kerf, half_depth,
## half_len) along (n_r, n_f, n_u), centred at c.
func carve_slab(c: Vector3, n_r: Vector3, n_f: Vector3, n_u: Vector3,
		half_kerf: float, half_depth: float, half_len: float) -> float:
	var t0 := Time.get_ticks_usec()
	var band_m := BAND * voxel_size
	var e := n_r.abs() * half_kerf + n_f.abs() * half_depth + n_u.abs() * half_len + Vector3.ONE * band_m
	var box := _grid_box(c - e, c + e)
	if box.is_empty():
		return 0.0
	var gmin: Vector3i = box[0]
	var gmax: Vector3i = box[1]
	# Along the axis closest to the cut normal the interval of cells inside the
	# slab is computed directly: so only those are visited,
	# even when the cut is oblique.
	var ax := 0
	if absf(n_r.y) > absf(n_r[ax]):
		ax = 1
	if absf(n_r.z) > absf(n_r[ax]):
		ax = 2
	var a1 := (ax + 1) % 3
	var a2 := (ax + 2) % 3
	var axis_vec := Vector3.ZERO
	axis_vec[ax] = voxel_size
	var step := n_r[ax] * voxel_size
	var lim := half_kerf + band_m
	var inv_v := 1.0 / voxel_size
	var flips := 0
	var prot := _protect
	var gd := _guide
	var touched := {}
	# box of the cells really cut: the blade is 70 cm long, its box would
	# cover almost the whole piece (cleanup and rewind slower)
	var lo := Vector3i(1 << 30, 1 << 30, 1 << 30)
	var hi := Vector3i(-1, -1, -1)
	var g := Vector3i.ZERO
	for j in range(gmin[a2], gmax[a2] + 1):
		for i in range(gmin[a1], gmax[a1] + 1):
			g[a1] = i
			g[a2] = j
			g[ax] = 0
			var p0 := grid_origin + Vector3(g) * voxel_size - c
			var k := p0.dot(n_r)
			var ta := (-lim - k) / step
			var tb := (lim - k) / step
			var t_lo := maxi(ceili(minf(ta, tb)), gmin[ax])
			var t_hi := mini(floori(maxf(ta, tb)), gmax[ax])
			for t in range(t_lo, t_hi + 1):
				var q := p0 + axis_vec * t
				var dx := absf(q.dot(n_r)) - half_kerf
				var dy := absf(q.dot(n_f)) - half_depth
				var dz := absf(q.dot(n_u)) - half_len
				var ox := maxf(dx, 0.0)
				var oy := maxf(dy, 0.0)
				var oz := maxf(dz, 0.0)
				var d := sqrt(ox * ox + oy * oy + oz * oz) + minf(maxf(dx, maxf(dy, dz)), 0.0)
				g[ax] = t
				var idx := g.x + nx * (g.y + ny * g.z)
				var ov := sdf[idx]
				var nv := minf(-d * inv_v, BAND)
				if prot:
					nv = minf(nv, gd[idx])
				if nv > ov:
					if ov < 0.0 and nv >= 0.0:
						flips += 1
					sdf[idx] = nv
					_mark_voxel(g, touched)
					lo = lo.min(g)
					hi = hi.max(g)
	_pending_brush_ms += (Time.get_ticks_usec() - t0) / 1000.0
	if not touched.is_empty():
		for ci in touched:
			_dirty[ci] = true
		_note_change(lo, hi, flips > 0)
	return flips * voxel_size * voxel_size * voxel_size


## Sandpaper: smooths and flattens, like the "soften" tool of a terrain
## editor, but NEVER adds wood.
## 1) From the area under the paper it derives a smooth surface (a quadric in the
##    tangent plane): it follows the curve of the handle or the bowl, but not the steps,
##    ridges and facets left by the tools.
## 2) It lowers what protrudes above that surface (at most `level` voxels per
##    pass), down to SAND_DEADZONE above it: the ridges disappear, the
##    hollows stay where they are and nothing is dug below the smooth surface.
## 3) It rounds sharp edges (only by removing).
## `abrasion` (usually 0) wears away a uniform veil of wood.
## Scraper: lowers the surface by `depth` (m) under a footprint of radius
## `radius`, uniformly (follows the curve, concave or convex). It touches only the
## face turned like the one under the centre, not the opposite side of a thin
## part. It never adds wood. With preview=true it does not touch the wood and
## returns how far it would go beyond the guide shape (m); otherwise the removed volume.
func scrape(center: Vector3, radius: float, depth: float, preview := false) -> float:
	var t0 := Time.get_ticks_usec()
	if preview and not guide_ready:
		return 0.0
	var a := (center - grid_origin) / voxel_size
	var rv := radius / voxel_size
	var dv := depth / voxel_size
	var gmin := Vector3i(maxi(floori(a.x - rv), 1), maxi(floori(a.y - rv), 1), maxi(floori(a.z - rv), 1))
	var gmax := Vector3i(mini(ceili(a.x + rv), nx - 2), mini(ceili(a.y + rv), ny - 2), mini(ceili(a.z + rv), nz - 2))
	if gmin.x > gmax.x or gmin.y > gmax.y or gmin.z > gmax.z:
		return 0.0
	var sxy := nx * ny
	var n0 := sample_normal(center)
	var rv2 := rv * rv
	var prot := _protect
	var g := _guide
	var over := 0.0
	var flips := 0
	var changed := false
	for z in range(gmin.z, gmax.z + 1):
		var dz := z - a.z
		for y in range(gmin.y, gmax.y + 1):
			var dy := y - a.y
			var row := nx * (y + ny * z)
			for x in range(gmin.x, gmax.x + 1):
				var dx := x - a.x
				var r2 := dx * dx + dy * dy + dz * dz
				if r2 > rv2:
					continue
				var i := row + x
				var v := sdf[i]
				if absf(v) >= BAND:
					continue
				var gr := Vector3(sdf[i + 1] - sdf[i - 1], sdf[i + nx] - sdf[i - nx], sdf[i + sxy] - sdf[i - sxy])
				if gr.dot(n0) < 0.3 * gr.length():
					continue
				# soft edge: flat in the centre, fades over the last 2 mm
				var fall := clampf((1.0 - sqrt(r2) / rv) * rv / 1.3, 0.0, 1.0)
				var nv := minf(v + dv * fall, BAND)
				if prot:
					nv = minf(nv, maxf(v, g[i]))
				if preview:
					# where the new surface would end up inside the shape (near the
					# surface, where the difference of the two distances is reliable)
					if not g.is_empty() and g[i] < BAND and nv > v and absf(nv) < 1.0:
						over = maxf(over, nv - g[i])
					continue
				if nv <= v:
					continue
				if v < 0.0 and nv >= 0.0:
					flips += 1
				sdf[i] = nv
				changed = true
	if preview:
		return over * voxel_size
	_after_edit(gmin, gmax, t0, changed, flips > 0)
	return flips * voxel_size * voxel_size * voxel_size


## Sandpaper "dry run": how far it would go inside the guide shape (m) rubbing
## here, without touching the wood. 0 if it does not touch it (or if there is no guide).
func sand_preview(center: Vector3, radius: float, strength: float, abrasion: float = 0.0, level: float = 0.0,
		deadzone: float = SAND_DEADZONE) -> float:
	if not guide_ready:
		return 0.0
	return sand(center, radius, strength, abrasion, level, deadzone, true)


## Distance from the guide shape (m) read from the grid (clamped to ±3 mm): fast.
func guide_sample(local: Vector3) -> float:
	if not guide_ready:
		return INF
	return _sample_in(_guide, local) * voxel_size


func sand(center: Vector3, radius: float, strength: float, abrasion: float = 0.0, level: float = 0.0,
		deadzone: float = SAND_DEADZONE, preview := false) -> float:
	var t0 := Time.get_ticks_usec()
	var a := (center - grid_origin) / voxel_size
	var rv := radius / voxel_size
	var gmin := Vector3i(maxi(floori(a.x - rv), 1), maxi(floori(a.y - rv), 1), maxi(floori(a.z - rv), 1))
	var gmax := Vector3i(mini(ceili(a.x + rv), nx - 2), mini(ceili(a.y + rv), ny - 2), mini(ceili(a.z + rv), nz - 2))
	if gmin.x > gmax.x or gmin.y > gmax.y or gmin.z > gmax.z:
		return 0.0
	var sxy := nx * ny
	var tmp := PackedFloat32Array()
	tmp.resize((gmax.x - gmin.x + 1) * (gmax.y - gmin.y + 1) * (gmax.z - gmin.z + 1))
	var rv2 := rv * rv
	var fit := _sand_fit(a, rv, gmin, gmax) if level > 0.0 else []
	var n := Vector3.ZERO
	var t1 := Vector3.ZERO
	var t2 := Vector3.ZERO
	var c := PackedFloat64Array()
	if not fit.is_empty():
		n = fit[0]
		t1 = fit[1]
		t2 = fit[2]
		c = fit[3]
	var j := 0
	var prot := _protect
	var g := _guide
	for z in range(gmin.z, gmax.z + 1):
		var dz := z - a.z
		for y in range(gmin.y, gmax.y + 1):
			var dy := y - a.y
			var row := nx * (y + ny * z)
			for x in range(gmin.x, gmax.x + 1):
				var dx := x - a.x
				var i := row + x
				var v := sdf[i]
				var r2 := dx * dx + dy * dy + dz * dz
				if r2 <= rv2 and absf(v) < BAND:
					var fall := 1.0 - r2 / rv2
					var nv := v
					# sharp edges (radius below ~2.5 mm): they get rounded by removing;
					# the gentle curves of the handle and the bowl stay as they were
					var avg := (sdf[i - 1] + sdf[i + 1] + sdf[i - nx] + sdf[i + nx] + sdf[i - sxy] + sdf[i + sxy]) / 6.0
					if avg - v > SAND_EDGE:
						nv = lerpf(v, avg, strength * fall)
					if not c.is_empty():
						# only cells of the face turned like the paper (not the flanks)
						var gr := Vector3(sdf[i + 1] - sdf[i - 1], sdf[i + nx] - sdf[i - nx], sdf[i + sxy] - sdf[i - sxy])
						var gl := gr.length()
						if gl > 0.2 and gr.dot(n) > 0.5 * gl:
							var d := Vector3(dx, dy, dz)
							var u := d.dot(t1)
							var w := d.dot(t2)
							var hs := c[0] + c[1] * u + c[2] * w + c[3] * u * u + c[4] * u * w + c[5] * w * w
							# distance from the smooth surface: where the cell "protrudes"
							# (is deeper in the wood than it should be) it is removed
							var target := d.dot(n) - hs
							var diff := target - v
							if diff > deadzone:
								nv = maxf(nv, v + minf(diff - deadzone, level) * fall)
					if abrasion > 0.0 and absf(v) < 1.2:
						nv += abrasion * strength * fall
					if prot:
						nv = minf(nv, maxf(v, g[i])) # the protected shape is not touched
					# sandpaper never adds wood
					v = clampf(nv, v, BAND)
				tmp[j] = v
				j += 1
	if preview:
		# where the new surface would end up inside the shape (only the cells that
		# the paper changes, near the surface)
		var over := 0.0
		j = 0
		for z in range(gmin.z, gmax.z + 1):
			for y in range(gmin.y, gmax.y + 1):
				var row := nx * (y + ny * z)
				for x in range(gmin.x, gmax.x + 1):
					var i := row + x
					var nv := tmp[j]
					if g[i] < BAND and nv > sdf[i] and absf(nv) < 1.0:
						over = maxf(over, nv - g[i])
					j += 1
		return over * voxel_size
	var flips := 0
	var changed := false
	j = 0
	for z in range(gmin.z, gmax.z + 1):
		for y in range(gmin.y, gmax.y + 1):
			var row := nx * (y + ny * z)
			for x in range(gmin.x, gmax.x + 1):
				var i := row + x
				var nv := tmp[j]
				j += 1
				if nv == sdf[i]:
					continue
				if sdf[i] < 0.0 and nv >= 0.0:
					flips += 1
				sdf[i] = nv
				changed = true
	_after_edit(gmin, gmax, t0, changed, flips > 0)
	return flips * voxel_size * voxel_size * voxel_size


# Smooth surface under the paper: mean normal of the area, then height of the
# surface (z) as a function of the position in the tangent plane (u, w) with
# z = c0 + c1 u + c2 w + c3 u² + c4 uw + c5 w² by least squares.
# Returns [normal, t1, t2, coefficients] in voxels, or [].
func _sand_fit(a: Vector3, rv: float, gmin: Vector3i, gmax: Vector3i) -> Array:
	var sxy := nx * ny
	var rv2 := rv * rv
	var nsum := Vector3.ZERO
	var pts: Array[Vector3] = [] # (dx, dy, dz) of the cells near the surface
	var vals := PackedFloat32Array()
	var grads: Array[Vector3] = []
	# one cell out of two is enough for a smooth surface (8 times less work)
	for z in range(gmin.z, gmax.z + 1, 2):
		for y in range(gmin.y, gmax.y + 1, 2):
			var row := nx * (y + ny * z)
			for x in range(gmin.x, gmax.x + 1, 2):
				var d := Vector3(x, y, z) - a
				var r2 := d.length_squared()
				if r2 > rv2:
					continue
				var i := row + x
				var v := sdf[i]
				if absf(v) >= 1.0:
					continue
				var gr := Vector3(sdf[i + 1] - sdf[i - 1], sdf[i + nx] - sdf[i - nx], sdf[i + sxy] - sdf[i - sxy])
				if gr.length_squared() < 0.04:
					continue
				gr = gr.normalized()
				nsum += gr * (1.0 - r2 / rv2)
				pts.append(d)
				vals.append(v)
				grads.append(gr)
	if nsum.length() < 1e-3 or pts.size() < 8:
		return []
	var n := nsum.normalized()
	var t1 := n.cross(Vector3.UP if absf(n.y) < 0.9 else Vector3.RIGHT).normalized()
	var t2 := n.cross(t1)
	# Two passes: the first finds the mean surface; the second ignores the points
	# that protrude (the ridges), so the surface rests on the valleys, like
	# a paper pad that touches the ridges first and goes down until it flattens them.
	var coef := PackedFloat64Array()
	for fit_pass in 2:
		var ata := PackedFloat64Array()
		ata.resize(36)
		var atb := PackedFloat64Array()
		atb.resize(6)
		var count := 0
		for k in pts.size():
			if grads[k].dot(n) < 0.5:
				continue # flanks and opposite side: not part of this face
			var d := pts[k]
			var u := d.dot(t1)
			var w := d.dot(t2)
			var h := d.dot(n) - vals[k] # height of the nearest surface point
			if fit_pass == 1:
				var hs := coef[0] + coef[1] * u + coef[2] * w + coef[3] * u * u + coef[4] * u * w + coef[5] * w * w
				if h - hs > SAND_CREST:
					continue
			var row := PackedFloat64Array([1.0, u, w, u * u, u * w, w * w])
			var wt := 1.0 - d.length_squared() / rv2 + 0.1
			for r in 6:
				var wr := wt * row[r]
				atb[r] += wr * h
				for s in range(r, 6): # only half: the matrix is symmetric
					ata[r * 6 + s] += wr * row[s]
			count += 1
		if count < 8:
			return [] if fit_pass == 0 else [n, t1, t2, coef]
		for r in 6:
			for s in range(0, r):
				ata[r * 6 + s] = ata[s * 6 + r]
		# a bit of regularization on the curvatures: with few points it stays almost a plane
		for r in range(3, 6):
			ata[r * 6 + r] += 0.005 * count
		var c2 := _solve6(ata, atb)
		if c2.is_empty():
			return [] if fit_pass == 0 else [n, t1, t2, coef]
		coef = c2
	return [n, t1, t2, coef]


# Linear system 6x6 (Gaussian elimination with pivoting).
func _solve6(m: PackedFloat64Array, b: PackedFloat64Array) -> PackedFloat64Array:
	for col in 6:
		var piv := col
		for r in range(col + 1, 6):
			if absf(m[r * 6 + col]) > absf(m[piv * 6 + col]):
				piv = r
		if absf(m[piv * 6 + col]) < 1e-9:
			return PackedFloat64Array()
		if piv != col:
			for s in 6:
				var tmp := m[col * 6 + s]
				m[col * 6 + s] = m[piv * 6 + s]
				m[piv * 6 + s] = tmp
			var tb := b[col]
			b[col] = b[piv]
			b[piv] = tb
		for r in range(col + 1, 6):
			var f := m[r * 6 + col] / m[col * 6 + col]
			for s in range(col, 6):
				m[r * 6 + s] -= f * m[col * 6 + s]
			b[r] -= f * b[col]
	var x := PackedFloat64Array()
	x.resize(6)
	for r in range(5, -1, -1):
		var acc := b[r]
		for s in range(r + 1, 6):
			acc -= m[r * 6 + s] * x[s]
		x[r] = acc / m[r * 6 + r]
	return x


# --- Reading the grid -----------------------------------------------------

## Grid value at a local point (trilinear interpolation, in voxels).
func sample(p: Vector3) -> float:
	return _sample_in(sdf, p)


func _sample_in(grid: PackedFloat32Array, p: Vector3) -> float:
	var g := (p - grid_origin) / voxel_size
	var x0 := floori(g.x)
	var y0 := floori(g.y)
	var z0 := floori(g.z)
	if x0 < 0 or y0 < 0 or z0 < 0 or x0 >= nx - 1 or y0 >= ny - 1 or z0 >= nz - 1:
		return BAND
	var fx := g.x - x0
	var fy := g.y - y0
	var fz := g.z - z0
	var i := x0 + nx * (y0 + ny * z0)
	var sy := nx
	var sz := nx * ny
	var c00 := lerpf(grid[i], grid[i + 1], fx)
	var c10 := lerpf(grid[i + sy], grid[i + sy + 1], fx)
	var c01 := lerpf(grid[i + sz], grid[i + sz + 1], fx)
	var c11 := lerpf(grid[i + sz + sy], grid[i + sz + sy + 1], fx)
	return lerpf(lerpf(c00, c10, fy), lerpf(c01, c11, fy), fz)


## Smooth surface normal at a local point.
func sample_normal(p: Vector3) -> Vector3:
	var h := voxel_size
	var n := Vector3(
			sample(p + Vector3(h, 0.0, 0.0)) - sample(p - Vector3(h, 0.0, 0.0)),
			sample(p + Vector3(0.0, h, 0.0)) - sample(p - Vector3(0.0, h, 0.0)),
			sample(p + Vector3(0.0, 0.0, h)) - sample(p - Vector3(0.0, 0.0, h)))
	if n.length_squared() < 1e-10:
		return Vector3.UP
	return n.normalized()


## Approximate wood colour at a local point (for the shavings),
## with the same logic as the shader: rings, sapwood, bark.
func wood_color_at(p: Vector3) -> Color:
	var r := Vector2(p.y, p.z).distance_to(pith_yz)
	var inner := log_radius - BARK
	if r > inner - 0.0005:
		return Color(0.32, 0.24, 0.17).lerp(Color(0.16, 0.12, 0.09), randf() * 0.6)
	var ring := fposmod(r * 210.0, 1.0)
	var late := smoothstep(0.6, 0.9, ring) * (1.0 - smoothstep(0.95, 1.0, ring))
	var c := Color(0.88, 0.74, 0.55).lerp(Color(0.68, 0.48, 0.3), late)
	var sap := smoothstep(inner - 0.014, inner - 0.005, r)
	c = c.lerp(Color(0.93, 0.83, 0.66), sap * 0.55)
	var k := randf_range(0.93, 1.07)
	return Color(c.r * k, c.g * k, c.b * k)


# --- Undo -------------------------------------------------------------------

## To be called at the start of every gesture: saves the state for the rewind.
## The grid is almost all equal (air or solid wood): compressed it weighs a few tens of KB.
## With `keep_ref` it also keeps a copy of the surface as it was at the start
## of the gesture (the gouge follows it, so it does not sink into the groove it is digging).
## Each step also remembers the box of the cells changed after it
## ("lo"/"hi"): when rewinding only those chunks are rebuilt.
func begin_stroke(keep_ref := false) -> void:
	_ref = sdf.duplicate() if keep_ref else PackedFloat32Array()
	var raw := sdf.to_byte_array()
	_undo.append({"data": raw.compress(FileAccess.COMPRESSION_ZSTD), "size": raw.size(), "offcuts": [],
			"lo": Vector3i(1 << 30, 1 << 30, 1 << 30), "hi": Vector3i(-1, -1, -1)})
	if _undo.size() > MAX_UNDO:
		_undo.pop_front()
	_stroke_open = true
	_stroke_changed = false
	_stroke_flipped = false


## End of a gesture: wood sheets too thin to hold up (less than
## ~2 mm) detach, then in the background the parts left isolated are searched for:
## the large ones fall as offcuts, the small ones become shavings.
## A gesture that changed nothing (a click in the void, a grey pass)
## does not take up a rewind step: Z always goes back to a real change.
func end_stroke() -> void:
	if _stroke_open and not _stroke_changed and not _undo.is_empty():
		var e: Dictionary = _undo.back()
		# in the meantime a piece of the previous gesture may have detached (background
		# check): offcuts and box pass to the previous step, which
		# puts them back when rewinding
		var untouched := (e["offcuts"] as Array).is_empty() and (e["hi"] as Vector3i).x < 0
		if _undo.size() >= 2 or untouched:
			_undo.pop_back()
			if not _undo.is_empty():
				var prev: Dictionary = _undo.back()
				(prev["offcuts"] as Array).append_array(e["offcuts"])
				prev["lo"] = (prev["lo"] as Vector3i).min(e["lo"])
				prev["hi"] = (prev["hi"] as Vector3i).max(e["hi"])
	_stroke_open = false
	if _stroke_max.x < 0:
		_stroke_flipped = false
		return
	var gmin := (_stroke_min - Vector3i.ONE * 2).max(Vector3i.ONE)
	var gmax := (_stroke_max + Vector3i.ONE * 2).min(Vector3i(nx - 2, ny - 2, nz - 2))
	_stroke_min = Vector3i(1 << 30, 1 << 30, 1 << 30)
	_stroke_max = Vector3i(-1, -1, -1)
	var t0 := Time.get_ticks_usec()
	var removed := _clean_thin(gmin, gmax)
	if removed > 0:
		_after_edit(gmin, gmax, t0, true, true)
		_stroke_min = Vector3i(1 << 30, 1 << 30, 1 << 30)
		_stroke_max = Vector3i(-1, -1, -1)
	# wood can detach only if some cell has become air
	if _stroke_flipped:
		request_component_check()
	_stroke_flipped = false


func _grow_stroke_box(gmin: Vector3i, gmax: Vector3i) -> void:
	_stroke_min = _stroke_min.min(gmin)
	_stroke_max = _stroke_max.max(gmax)


# Morphological opening on the gesture area: only the wood that has a
# "core" (a cell more than THIN_CORE voxels from the surface) within reach of
# one cell remains. Thin sheets and threads are removed. Returns the removed cells.
func _clean_thin(gmin: Vector3i, gmax: Vector3i) -> int:
	var sxy := nx * ny
	var prot := _protect
	var g := _guide
	var removed := 0
	for z in range(gmin.z, gmax.z + 1):
		for y in range(gmin.y, gmax.y + 1):
			var row := nx * (y + ny * z)
			for x in range(gmin.x, gmax.x + 1):
				var i := row + x
				var v := sdf[i]
				# deep wood, or air: nothing to check
				if v >= 0.0 or v <= -THIN_CORE:
					continue
				if prot and g[i] < 0.0:
					continue
				var solid := false
				for dz in [-sxy, 0, sxy]:
					for dy in [-nx, 0, nx]:
						var j: int = i + dz + dy
						if sdf[j - 1] <= -THIN_CORE or sdf[j] <= -THIN_CORE or sdf[j + 1] <= -THIN_CORE:
							solid = true
							break
					if solid:
						break
				if not solid:
					sdf[i] = 0.25
					removed += 1
	return removed


func undo_count() -> int:
	return _undo.size()


func undo() -> bool:
	if _undo.is_empty():
		return false
	var entry: Dictionary = _undo.pop_back()
	_stroke_min = Vector3i(1 << 30, 1 << 30, 1 << 30)
	_stroke_max = Vector3i(-1, -1, -1)
	_stroke_open = false
	var data: PackedByteArray = entry["data"]
	sdf = data.decompress(entry["size"], FileAccess.COMPRESSION_ZSTD).to_float32_array()
	for o in entry["offcuts"]:
		if is_instance_valid(o):
			o.queue_free()
	_undo_serial += 1
	edit_serial += 1
	# the wood changed only where this step worked (also the pieces
	# detached afterwards): those chunks are rebuilt, not the whole piece.
	# The shavings' collisions follow at the usual pace.
	var lo: Vector3i = entry["lo"]
	var hi: Vector3i = entry["hi"]
	if hi.x >= 0:
		_mark_dirty_region(lo, hi)
		_flush_dirty(false)
	return true


# --- Mesh rebuild --------------------------------------------------------

func _init_chunks() -> void:
	for entry in _groups.values():
		entry[0].queue_free()
		entry[1].queue_free()
	_groups.clear()
	_ncx = ceili(float(nx - 1) / CHUNK)
	_ncy = ceili(float(ny - 1) / CHUNK)
	_ncz = ceili(float(nz - 1) / CHUNK)
	_ngx = ceili(float(_ncx) / GROUP)
	_ngy = ceili(float(_ncy) / GROUP)
	_ngz = ceili(float(_ncz) / GROUP)
	_chunks.clear()
	_chunks.resize(_ncx * _ncy * _ncz)
	_group_tris = PackedInt32Array()
	_group_tris.resize(_ngx * _ngy * _ngz)
	_dirty.clear()
	_collision_dirty.clear()
	triangle_count = 0


func _rebuild_all() -> void:
	for i in _chunks.size():
		_dirty[i] = true
	_flush_dirty(false)
	_update_collision()


# Collisions for the shavings: coarser surface (every other cell, ~1/4 of the
# triangles), computed on the threads only for the changed groups. The cursor and the
# tools do not use them: they work on the fine grid, so the carving
# precision does not change.
func _update_collision() -> void:
	_collision_timer = 0.0
	if _collision_dirty.is_empty():
		return
	var t0 := Time.get_ticks_usec()
	_coll_list = _collision_dirty.keys()
	_collision_dirty.clear()
	_coll_results.clear()
	_coll_results.resize(_coll_list.size())
	_run_tasks(_collision_task, _coll_list.size(), "Wood: collisions")
	for j in _coll_list.size():
		var entry = _groups.get(_coll_list[j])
		if entry == null:
			continue
		var res: Array = _coll_results[j]
		if res.is_empty():
			entry[1].shape = null
			continue
		var shape := ConcavePolygonShape3D.new()
		shape.backface_collision = true
		shape.set_faces(res[0])
		entry[1].shape = shape
	last_collision_ms = (Time.get_ticks_usec() - t0) / 1000.0


@warning_ignore("integer_division")
func _collision_task(j: int) -> void:
	var gi: int = _coll_list[j]
	var gx := gi % _ngx
	var gy := (gi / _ngx) % _ngy
	var gz := gi / (_ngx * _ngy)
	var cs := GROUP * CHUNK / COLLISION_STRIDE
	var res := SurfaceNets.build_chunk(sdf, nx, ny, nz, gx * cs, gy * cs, gz * cs, cs,
			voxel_size, grid_origin, COLLISION_STRIDE, true)
	_mutex.lock()
	_coll_results[j] = res
	_mutex.unlock()


func _run_tasks(task: Callable, count: int, label: String) -> void:
	if count <= 2:
		for i in count:
			task.call(i)
	else:
		var gid := WorkerThreadPool.add_group_task(task, count, -1, true, label)
		WorkerThreadPool.wait_for_group_task_completion(gid)


func _after_edit(gmin: Vector3i, gmax: Vector3i, t0: int, changed: bool, flipped: bool) -> void:
	_pending_brush_ms += (Time.get_ticks_usec() - t0) / 1000.0
	if not changed:
		return # nothing to rebuild, clean or rewind
	_mark_dirty_region(gmin, gmax)
	_note_change(gmin, gmax, flipped)


# Cells changed in the box gmin-gmax: they enter the end-of-gesture cleanup and
# the rewind step's box.
func _note_change(gmin: Vector3i, gmax: Vector3i, flipped: bool) -> void:
	_grow_stroke_box(gmin, gmax)
	_grow_undo_box(gmin, gmax)
	_stroke_changed = true
	if flipped:
		_stroke_flipped = true
	edit_serial += 1


func _grow_undo_box(gmin: Vector3i, gmax: Vector3i) -> void:
	if _undo.is_empty():
		return
	var e: Dictionary = _undo.back()
	e["lo"] = (e["lo"] as Vector3i).min(gmin)
	e["hi"] = (e["hi"] as Vector3i).max(gmax)


func _grid_box(lmin: Vector3, lmax: Vector3) -> Array:
	var a := (lmin - grid_origin) / voxel_size
	var b := (lmax - grid_origin) / voxel_size
	var gmin := Vector3i(maxi(floori(a.x), 0), maxi(floori(a.y), 0), maxi(floori(a.z), 0))
	var gmax := Vector3i(mini(ceili(b.x), nx - 1), mini(ceili(b.y), ny - 1), mini(ceili(b.z), nz - 1))
	if gmin.x > gmax.x or gmin.y > gmax.y or gmin.z > gmax.z:
		return []
	return [gmin, gmax]


# A cell v is a corner of compute cells v-1 and v; chunk k
# computes the cells from k*CHUNK-1 to k*CHUNK+CHUNK-1.
func _mark_dirty_region(gmin: Vector3i, gmax: Vector3i) -> void:
	var k0 := Vector3i(
			maxi(ceili(float(gmin.x - CHUNK) / CHUNK), 0),
			maxi(ceili(float(gmin.y - CHUNK) / CHUNK), 0),
			maxi(ceili(float(gmin.z - CHUNK) / CHUNK), 0))
	var k1 := Vector3i(
			mini(floori(float(gmax.x + 1) / CHUNK), _ncx - 1),
			mini(floori(float(gmax.y + 1) / CHUNK), _ncy - 1),
			mini(floori(float(gmax.z + 1) / CHUNK), _ncz - 1))
	for kz in range(k0.z, k1.z + 1):
		for ky in range(k0.y, k1.y + 1):
			for kx in range(k0.x, k1.x + 1):
				_dirty[kx + _ncx * (ky + _ncy * kz)] = true


func _mark_voxel(g: Vector3i, out: Dictionary) -> void:
	var kx0 := maxi(ceili(float(g.x - CHUNK) / CHUNK), 0)
	var ky0 := maxi(ceili(float(g.y - CHUNK) / CHUNK), 0)
	var kz0 := maxi(ceili(float(g.z - CHUNK) / CHUNK), 0)
	var kx1 := mini(floori(float(g.x + 1) / CHUNK), _ncx - 1)
	var ky1 := mini(floori(float(g.y + 1) / CHUNK), _ncy - 1)
	var kz1 := mini(floori(float(g.z + 1) / CHUNK), _ncz - 1)
	for kz in range(kz0, kz1 + 1):
		for ky in range(ky0, ky1 + 1):
			for kx in range(kx0, kx1 + 1):
				out[kx + _ncx * (ky + _ncy * kz)] = true


func _flush_dirty(track: bool) -> void:
	if _dirty.is_empty():
		return
	var t0 := Time.get_ticks_usec()
	_task_list = _dirty.keys()
	_dirty.clear()
	_task_results.clear()
	_task_results.resize(_task_list.size())
	_run_tasks(_mesh_task, _task_list.size(), "Wood: chunks")
	var groups := {}
	for i in _task_list.size():
		var ci: int = _task_list[i]
		_chunks[ci] = _task_results[i]
		groups[_group_of(ci)] = true
	# changed groups are recomposed in parallel, then the meshes are created here
	_group_list = groups.keys()
	_group_results.clear()
	_group_results.resize(_group_list.size())
	_run_tasks(_group_task, _group_list.size(), "Wood: groups")
	for j in _group_list.size():
		_apply_group(_group_list[j], _group_results[j])
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	if track:
		ms += _pending_brush_ms
		last_edit_ms = ms
		avg_edit_ms = ms if avg_edit_ms == 0.0 else lerpf(avg_edit_ms, ms, 0.15)
		peak_edit_ms = maxf(peak_edit_ms, ms)
	else:
		last_rebuild_ms = ms
	_pending_brush_ms = 0.0


@warning_ignore("integer_division")
func _mesh_task(i: int) -> void:
	var ci: int = _task_list[i]
	var kx := ci % _ncx
	var ky := (ci / _ncx) % _ncy
	var kz := ci / (_ncx * _ncy)
	var res := SurfaceNets.build_chunk(sdf, nx, ny, nz, kx * CHUNK, ky * CHUNK, kz * CHUNK, CHUNK, voxel_size, grid_origin)
	_mutex.lock()
	_task_results[i] = res
	_mutex.unlock()


@warning_ignore("integer_division")
func _group_of(ci: int) -> int:
	var kx := ci % _ncx
	var ky := (ci / _ncx) % _ncy
	var kz := ci / (_ncx * _ncy)
	return kx / GROUP + _ngx * (ky / GROUP + _ngy * (kz / GROUP))


# A group (3x3x3 chunks) = one mesh and one collision shape:
# computed in small chunks but drawn in larger pieces.
# Merges the chunks' indexed meshes by shifting the indices. Runs on a thread.
@warning_ignore("integer_division")
func _group_task(j: int) -> void:
	var gi: int = _group_list[j]
	var gx := gi % _ngx
	var gy := (gi / _ngx) % _ngy
	var gz := gi / (_ngx * _ngy)
	var verts := PackedVector3Array()
	var nrms := PackedVector3Array()
	var idx := PackedInt32Array()
	for dz in GROUP:
		var kz := gz * GROUP + dz
		if kz >= _ncz:
			continue
		for dy in GROUP:
			var ky := gy * GROUP + dy
			if ky >= _ncy:
				continue
			for dx in GROUP:
				var kx := gx * GROUP + dx
				if kx >= _ncx:
					continue
				var c = _chunks[kx + _ncx * (ky + _ncy * kz)]
				if c is Array and not c.is_empty():
					var base := verts.size()
					verts.append_array(c[0])
					nrms.append_array(c[1])
					var start := idx.size()
					idx.append_array(c[2])
					if base > 0:
						for k in range(start, idx.size()):
							idx[k] += base
	var res: Array = [] if idx.is_empty() else [verts, nrms, idx]
	_mutex.lock()
	_group_results[j] = res
	_mutex.unlock()


@warning_ignore("integer_division")
func _apply_group(gi: int, res: Array) -> void:
	var tris := 0 if res.is_empty() else (res[2] as PackedInt32Array).size() / 3
	triangle_count += tris - _group_tris[gi]
	_group_tris[gi] = tris
	var entry = _groups.get(gi)
	if res.is_empty():
		if entry != null:
			entry[0].queue_free()
			entry[1].queue_free()
			_groups.erase(gi)
		return
	if entry == null:
		var mi := MeshInstance3D.new()
		mi.material_override = material
		_mesh_root.add_child(mi)
		var cs := CollisionShape3D.new()
		add_child(cs)
		entry = [mi, cs]
		_groups[gi] = entry
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = res[0]
	arrays[Mesh.ARRAY_NORMAL] = res[1]
	arrays[Mesh.ARRAY_INDEX] = res[2]
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	entry[0].mesh = mesh
	_collision_dirty[gi] = true


# --- Detached pieces (after a saw cut) ----------------------------------

## Checks in the background whether the piece has split into several parts.
func request_component_check() -> void:
	if _comp_task != -1:
		_comp_again = true
		return
	_comp_undo_serial = _undo_serial
	_mutex.lock()
	_comp_result = {}
	_mutex.unlock()
	# the guide decides which part to keep only if the player is using it
	var gsnap := _guide.duplicate() if guide_ready and guide_mode != GUIDE_OFF else PackedFloat32Array()
	_comp_task = WorkerThreadPool.add_task(_components_task.bind(sdf.duplicate(), gsnap, nx, ny, nz), false, "Wood: detached pieces")


func _poll_components() -> void:
	if _comp_task == -1 or not WorkerThreadPool.is_task_completed(_comp_task):
		return
	WorkerThreadPool.wait_for_task_completion(_comp_task)
	_comp_task = -1
	_mutex.lock()
	var res := _comp_result
	_mutex.unlock()
	# if an "undo" happened in the meantime, the result is no longer valid
	if _comp_undo_serial == _undo_serial and not res.is_empty():
		_apply_components(res)
	if _comp_again:
		_comp_again = false
		request_component_check()


# Labels the wood parts connected to each other (6-neighbour flood fill).
# Runs on a separate thread, on a copy of the grid.
@warning_ignore("integer_division")
func _components_task(snap: PackedFloat32Array, gsnap: PackedFloat32Array, sx: int, sy: int, sz: int) -> void:
	var n := sx * sy * sz
	var sxy := sx * sy
	var has_guide := gsnap.size() == n
	var labels := PackedInt32Array()
	labels.resize(n)
	var stack := PackedInt32Array()
	stack.resize(n)
	var sizes := PackedInt32Array([0])
	var insides := PackedInt32Array([0])
	var boxes: Array = [[]]
	var comp := 0
	for start in n:
		if labels[start] != 0 or snap[start] >= 0.0:
			continue
		comp += 1
		labels[start] = comp
		stack[0] = start
		var top := 1
		var size := 0
		var inside := 0
		var x0 := sx
		var y0 := sy
		var z0 := sz
		var x1 := -1
		var y1 := -1
		var z1 := -1
		while top > 0:
			top -= 1
			var v := stack[top]
			size += 1
			if has_guide and gsnap[v] < 0.0:
				inside += 1
			var z := v / sxy
			var rem := v - z * sxy
			var y := rem / sx
			var x := rem - y * sx
			x0 = mini(x0, x)
			y0 = mini(y0, y)
			z0 = mini(z0, z)
			x1 = maxi(x1, x)
			y1 = maxi(y1, y)
			z1 = maxi(z1, z)
			if x > 0:
				var j := v - 1
				if labels[j] == 0 and snap[j] < 0.0:
					labels[j] = comp
					stack[top] = j
					top += 1
			if x < sx - 1:
				var j := v + 1
				if labels[j] == 0 and snap[j] < 0.0:
					labels[j] = comp
					stack[top] = j
					top += 1
			if y > 0:
				var j := v - sx
				if labels[j] == 0 and snap[j] < 0.0:
					labels[j] = comp
					stack[top] = j
					top += 1
			if y < sy - 1:
				var j := v + sx
				if labels[j] == 0 and snap[j] < 0.0:
					labels[j] = comp
					stack[top] = j
					top += 1
			if z > 0:
				var j := v - sxy
				if labels[j] == 0 and snap[j] < 0.0:
					labels[j] = comp
					stack[top] = j
					top += 1
			if z < sz - 1:
				var j := v + sxy
				if labels[j] == 0 and snap[j] < 0.0:
					labels[j] = comp
					stack[top] = j
					top += 1
		sizes.append(size)
		insides.append(inside)
		boxes.append([x0, y0, z0, x1, y1, z1])
	_mutex.lock()
	_comp_result = {"labels": labels, "sizes": sizes, "inside": insides, "boxes": boxes}
	_mutex.unlock()


func _apply_components(res: Dictionary) -> void:
	var sizes: PackedInt32Array = res["sizes"]
	if sizes.size() <= 2:
		return
	var labels: PackedInt32Array = res["labels"]
	var boxes: Array = res["boxes"]
	var inside: PackedInt32Array = res["inside"]
	# the part containing the guide shape (if any) stays "in hand", otherwise
	# the largest; the others fall
	var use_guide := false
	for c in range(1, inside.size()):
		if inside[c] > 0:
			use_guide = true
	var main := 1
	for c in range(2, sizes.size()):
		if use_guide:
			if inside[c] > inside[main] or (inside[c] == inside[main] and sizes[c] > sizes[main]):
				main = c
		elif sizes[c] > sizes[main]:
			main = c
	var spawns: Array = []
	for c in range(1, sizes.size()):
		if c != main:
			var data := _detach(c, labels, boxes[c], sizes[c] >= MIN_OFFCUT_VOXELS)
			if not data.is_empty():
				spawns.append(data)
	edit_serial += 1
	# first I update the piece's mesh and collisions, then I create the offcuts: so they
	# are not born stuck in the old shape and fall right away
	_flush_dirty(false)
	_update_collision()
	for data in spawns:
		_spawn_offcut(data)


func _spawn_offcut(data: Dictionary) -> void:
	var off := Offcut.new()
	get_parent().add_child(off)
	var center: Vector3 = data["center"]
	off.global_transform = global_transform * Transform3D(Basis(), center)
	off.setup(data["sdf"], data["dims"], voxel_size, data["origin"] - center, material, center)
	off.sleeping = false
	off.linear_velocity = Vector3(randf_range(-0.03, 0.03), -0.05, randf_range(-0.03, 0.03))
	if not _undo.is_empty():
		_undo.back()["offcuts"].append(off)
	offcut_created.emit(off)


func _detach(c: int, labels: PackedInt32Array, b: Array, as_offcut: bool) -> Dictionary:
	var x0: int = maxi(b[0] - PAD, 0)
	var y0: int = maxi(b[1] - PAD, 0)
	var z0: int = maxi(b[2] - PAD, 0)
	var x1: int = mini(b[3] + PAD, nx - 1)
	var y1: int = mini(b[4] + PAD, ny - 1)
	var z1: int = mini(b[5] + PAD, nz - 1)
	var ox := x1 - x0 + 1
	var oy := y1 - y0 + 1
	var oz := z1 - z0 + 1
	var sub := PackedFloat32Array()
	if as_offcut:
		sub.resize(ox * oy * oz)
		sub.fill(BAND)
	var count := 0
	var centroid := Vector3.ZERO
	for z in range(z0, z1 + 1):
		for y in range(y0, y1 + 1):
			var row := nx * (y + ny * z)
			var srow := ox * ((y - y0) + oy * (z - z0)) - x0
			for x in range(x0, x1 + 1):
				var i := row + x
				var l := labels[i]
				var v := sdf[i]
				if l == c:
					if v < 0.0:
						count += 1
						centroid += Vector3(x, y, z)
						sdf[i] = BAND
					if as_offcut:
						sub[srow + x] = v
				elif l == 0 and as_offcut:
					sub[srow + x] = v
	_mark_dirty_region(Vector3i(x0, y0, z0), Vector3i(x1, y1, z1))
	# the detached piece goes back to its place by rewinding the last step
	_grow_undo_box(Vector3i(x0, y0, z0), Vector3i(x1, y1, z1))
	if count == 0:
		return {}
	centroid = grid_origin + centroid / count * voxel_size
	var color := wood_color_at(centroid)
	var vol := count * voxel_size * voxel_size * voxel_size
	if not as_offcut or count < MIN_OFFCUT_VOXELS:
		# crumbs too small to be an offcut: they become shavings
		crumbs_removed.emit(to_global(centroid), vol, color)
		return {}
	var sub_origin := grid_origin + Vector3(x0, y0, z0) * voxel_size
	return {
		"sdf": sub,
		"dims": Vector3i(ox, oy, oz),
		"origin": sub_origin,
		"center": sub_origin + Vector3(ox - 1, oy - 1, oz - 1) * voxel_size * 0.5,
	}
