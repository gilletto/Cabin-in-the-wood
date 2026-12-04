extends Node3D
## A forest tree that is being felled with the axe.
##
## The lower part of the trunk (band from Y0 to Y1) becomes an SDF wood grid
## (like the piece on the workbench): each axe hit removes an exact wedge (flat
## faces like real ones, not stepped), then the touched chunks are
## rebuilt with Surface Nets in a thread. Above the band the tree model
## (EZ-Tree) stays, with its bark cut below Y1.
##
## After each hit we look at how much wood still holds the tree up: a
## grid of vertical "fibres" inside the trunk; a fibre is cut if at some
## point of the band the wood is gone. When little wood is left (the hinge),
## the tree falls:
##  - towards the notch (the centroid of the removed wood), but guided by the shape of
##    the hinge: a long, narrow hinge makes it fall perpendicular to itself;
##  - first it rotates on the hinge (with gravity), then it settles on the ground, with
##    a small bounce;
##  - the stump stays, with the faces of the hits and the torn fibres of the hinge.
## At the end a gentle "report card": notch, hinge, direction, hits, time.
##
## Tree frame (local): origin at the base of the trunk, +Y up, the same
## rotation as the instance in the forest but without scale (real metres).

const SN := preload("res://scripts/wood/surface_nets.gd")
const WOOD_SHADER := preload("res://shaders/felling/felling_wood.gdshader")
const BARK_CLIP := preload("res://shaders/outdoor/tree_bark_clip.gdshader")

const VOXEL := 0.012
## bottom of the band: below it stays the real foot of the model (with the roots of
## EZ-Tree), which after the fall stays with the stump
const Y0 := 0.45
const Y1 := 1.5 ## top of the band: above it is the model
const CUT_MIN := 0.55 ## where you can hit (height above the ground)
const CUT_MAX := 1.35
const CHUNK := 16
const FALL_HELD := 0.13 ## below this fraction of whole fibres the tree goes down
const CREAK_HELD := 0.3 ## below this it creaks

## Fresh wood colours per species (sapwood, heartwood, latewood).
const WOOD_COLORS := {
	"beech": [Color(0.9, 0.78, 0.64), Color(0.86, 0.7, 0.56), Color(0.72, 0.56, 0.42)],
	"oak": [Color(0.86, 0.74, 0.54), Color(0.7, 0.53, 0.33), Color(0.56, 0.4, 0.24)],
	"birch": [Color(0.94, 0.88, 0.74), Color(0.9, 0.83, 0.68), Color(0.8, 0.7, 0.54)],
	"spruce": [Color(0.94, 0.86, 0.66), Color(0.9, 0.8, 0.6), Color(0.76, 0.6, 0.4)],
}
## Hardness: how deep the blade goes for the same hit (1 = beech).
const BITE := {"beech": 1.0, "oak": 0.85, "birch": 1.12, "spruce": 1.2}

signal hit_done(info: Dictionary)
signal creaking(level: float)
signal fell(report: Dictionary)
signal landed(strength: float)
## A piece of wood left without support jumped off (for the chips).
signal chips_at(world_point: Vector3)
## The trunk has touched the ground: where (world), which direction, how long and wide
## it is (to shake the trees it hits squarely).
signal swept(base: Vector3, dir: Vector3, length: float, width: float)
## The SDF wood is visible: the forest can remove its instance (invisible swap).
signal shown
## The SDF wood is ready (prepared in the background), but not shown yet.
signal prepared

var species := "beech"
var tree_index := -1
var tree_height := 18.0
var crown_base := 6.0
var crown_radius := 6.0
var radius_base := 0.25 ## radius at y = Y0
var radius_top := 0.2 ## radius at y = Y1
var lean := Vector2.ZERO ## pith offset per metre of height
var center0 := Vector2.ZERO ## where the pith is at y = 0 (tree frame)
var terrain: Node3D = null

var state := "preparing" ## preparing, standing, creaking, falling, fallen
var hits := 0
var held_frac := 1.0
var report := {}

var _scale := 1.0
var _model: Node3D
var _wood_mat: ShaderMaterial
var _nx := 0
var _ny := 0
var _nz := 0
var _origin := Vector3.ZERO ## corner of the grid in the tree frame
var _sdf := PackedFloat32Array()
var _chunks := {} ## Vector3i -> MeshInstance3D
var _band: Node3D
var _busy := false
var _queue: Array = [] ## hits waiting (arrived while the thread was working)
var _t_first := 0.0
var _removed_cols := {} ## for the analysis
# fall
var _stem: Node3D
var _stump: Node3D
var _fall_dir := Vector3.FORWARD
var _fall_axis := Vector3.RIGHT
var _theta := 0.0
var _omega := 0.0
var _theta_land := 1.5
var _lever := 6.0
var _inertia := 60.0
var _bounced := false
var _impacts := 0
var _roll := 0.0
var _roll_goal := 0.0
var impact_point := Vector3.ZERO ## where the crown touched the ground (world)
var _bark_mat: StandardMaterial3D
var _rest_t := 0.0


## tree: the forest tree dictionary (pos, species, file, scale, xf);
## mesh: the mesh with the forest materials; meta: the data from trees.json.
## For tests: the longest work done on the main thread in one frame (µs).
static var main_us_max := 0
static var setup_us_max := 0


func setup(tree: Dictionary, mesh: ArrayMesh, meta: Dictionary, terrain_node: Node3D) -> void:
	var t0 := Time.get_ticks_usec()
	_setup(tree, mesh, meta, terrain_node)
	setup_us_max = maxi(setup_us_max, Time.get_ticks_usec() - t0)


func _setup(tree: Dictionary, mesh: ArrayMesh, meta: Dictionary, terrain_node: Node3D) -> void:
	species = str(tree.get("species", "beech"))
	tree_index = int(tree.get("index", -1))
	terrain = terrain_node
	var xf: Transform3D = tree["xf"]
	_scale = xf.basis.get_scale().x
	transform = Transform3D(xf.basis.orthonormalized(), xf.origin)
	tree_height = float(meta.get("height_m", 18.0)) * _scale
	crown_base = float(meta.get("crown_base_height_m", tree_height * 0.4)) * _scale
	crown_radius = float(meta.get("crown_radius_m", 5.0)) * _scale
	# model mesh, foot and vertices for measuring: once per file
	# (copies and reads from the video card are costly), then shared
	var c: Dictionary = _model_cache(str(tree.get("file", "")), mesh)
	_mesh_verts = c["verts"]
	_mesh_idx = c["idx"]
	_wood_mat = _make_wood_material(c["bark"])
	var custom: Color = tree.get("custom", Color(0, 0, 0, 0))
	# the same forest tree, drawn in the same way: a one-instance MultiMesh
	# with the same data (wind phase, randomness) as the original instance
	_model = _one_instance(c["model"], custom, "Model")
	if c["foot"] != null:
		# the foot (below the band): the model's bark with its roots; it stays with the stump
		_one_instance(c["foot"], custom, "Foot")
	# the moss stays on its side of the bark (the world's north, seen from the standing
	# tree), also when the trunk falls and lies down: see moss_north in tree_bark.gdshaderinc
	var n := _north_in_tree()
	for mmi: GeometryInstance3D in [_model, get_node_or_null("Foot")]:
		if mmi != null:
			mmi.set_instance_shader_parameter("moss_north", Vector4(n.x, n.y, n.z, 1.0))
	_band = Node3D.new()
	_band.name = "Band"
	add_child(_band)
	# until the wood is ready nothing of this node is seen: the forest tree stays
	visible = false
	var key := band_key(str(tree.get("file", "")), _scale)
	if _bands.has(key):
		# band prepared at load time: meshes and grid shared, ready next frame
		_use_band(_bands[key], c["bark"])
		_grid_ready.call_deferred()
	else:
		WorkerThreadPool.add_task(_build_grid)


## The world's north (-Z) in the tree frame of the standing tree.
func _north_in_tree() -> Vector3:
	return (transform.basis.inverse() * Vector3(0.0, 0.0, -1.0)).normalized()


static var _cache := {}


## For each tree file: the model with the bark cut in the band
## (Y0..Y1, in real metres: valid for all scales), the foot alone, the vertices and
## indices of the trunk for measuring, the original bark material.
static func _model_cache(file: String, mesh: ArrayMesh) -> Dictionary:
	if _cache.has(file):
		return _cache[file]
	var arr := mesh.surface_get_arrays(0)
	var model := mesh.duplicate() as ArrayMesh
	var foot: ArrayMesh = null
	var bark: ShaderMaterial = null
	for si in model.get_surface_count():
		var mat := model.surface_get_material(si) as ShaderMaterial
		if mat == null or mat.shader == null or not mat.shader.resource_path.ends_with("tree_bark.gdshader"):
			continue
		bark = mat
		var clip := ShaderMaterial.new()
		clip.shader = BARK_CLIP
		for pinfo: Dictionary in RenderingServer.get_shader_parameter_list(mat.shader.get_rid()):
			var v: Variant = mat.get_shader_parameter(pinfo["name"])
			if v != null:
				clip.set_shader_parameter(pinfo["name"], v)
		clip.set_shader_parameter("clip_below", Y1 - 0.01)
		model.surface_set_material(si, clip)
		foot = ArrayMesh.new()
		foot.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr if si == 0 else model.surface_get_arrays(si))
		var fm := clip.duplicate() as ShaderMaterial
		fm.set_shader_parameter("clip_below", -100.0)
		fm.set_shader_parameter("clip_above", Y0 + 0.01)
		foot.surface_set_material(0, fm)
	var c := {"model": model, "foot": foot, "bark": bark,
		"verts": arr[Mesh.ARRAY_VERTEX], "idx": arr[Mesh.ARRAY_INDEX]}
	_cache[file] = c
	return c


func _one_instance(mesh: Mesh, custom: Color, node_name: String) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = 1
	mm.set_instance_transform(0, Transform3D(Basis().scaled(Vector3.ONE * _scale), Vector3.ZERO))
	mm.set_instance_custom_data(0, custom)
	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	add_child(mmi)
	return mmi


var _mesh_verts := PackedVector3Array()
var _mesh_idx := PackedInt32Array()
## Chunks ready to be turned into meshes, a few per frame (no stutter).
var _mesh_queue: Array = []
const MESHES_PER_FRAME := 6


## Trunk shape taken from the model: it is cut with PROF_K horizontal planes
## between Y0 and Y1 and for each section the distance of the outline from the
## centre is recorded, angle by angle (PROF_B sectors): the real polygon of the model
## (EZ-Tree has about ten sides), not a circle. Between two sections we interpolate.
## This way the SDF band matches the model even at the edges; the shader receives the
## same profile (texture) to know where the outer bark is.
## Branch pieces that touch a plane (spruces) are discarded because they are too far.
const PROF_K := 12
const PROF_B := 96
var _prof_r := PackedFloat32Array() ## PROF_K * PROF_B radii (metres)
var _prof_c := PackedVector2Array() ## PROF_K centres (metres)


func _measure_trunk(verts: PackedVector3Array, idx: PackedInt32Array) -> void:
	_prof_r = PackedFloat32Array()
	_prof_r.resize(PROF_K * PROF_B)
	_prof_c = PackedVector2Array()
	_prof_c.resize(PROF_K)
	var ok := 0
	for k in PROF_K:
		var y := Y0 + (Y1 - Y0) * k / float(PROF_K - 1)
		var sl: Variant = _slice_profile(verts, idx, y / _scale)
		if sl == null:
			continue
		ok += 1
		_prof_c[k] = (sl as Array)[0] * _scale
		var rr: PackedFloat32Array = (sl as Array)[1]
		for bi in PROF_B:
			_prof_r[k * PROF_B + bi] = rr[bi] * _scale
	if ok < PROF_K:
		# a section failed: copy the neighbouring one (or a cylinder, if all are missing)
		for k in PROF_K:
			if _prof_r[k * PROF_B] > 0.0:
				continue
			var src := -1
			for d in range(1, PROF_K):
				if k - d >= 0 and _prof_r[(k - d) * PROF_B] > 0.0:
					src = k - d
					break
				if k + d < PROF_K and _prof_r[(k + d) * PROF_B] > 0.0:
					src = k + d
					break
			for bi in PROF_B:
				_prof_r[k * PROF_B + bi] = _prof_r[src * PROF_B + bi] if src >= 0 else 0.22 * _scale
			_prof_c[k] = _prof_c[src] if src >= 0 else Vector2.ZERO
	var r0 := 0.0
	var r1 := 0.0
	for bi in PROF_B:
		r0 += _prof_r[bi]
		r1 += _prof_r[(PROF_K - 1) * PROF_B + bi]
	radius_base = r0 / PROF_B
	radius_top = r1 / PROF_B
	lean = (_prof_c[PROF_K - 1] - _prof_c[0]) / (Y1 - Y0)
	center0 = _prof_c[0] - lean * Y0


## A section of the model at height yl (model units): [centre, radii per sector].
func _slice_profile(verts: PackedVector3Array, idx: PackedInt32Array, yl: float) -> Variant:
	var pts: Array[Vector2] = []
	for k in range(0, idx.size(), 3):
		var p0 := verts[idx[k]]
		var p1 := verts[idx[k + 1]]
		var p2 := verts[idx[k + 2]]
		if minf(p0.y, minf(p1.y, p2.y)) > yl or maxf(p0.y, maxf(p1.y, p2.y)) < yl:
			continue
		if Vector2(p0.x, p0.z).length() > 0.9:
			continue
		for e: Array in [[p0, p1], [p1, p2], [p2, p0]]:
			var u: Vector3 = e[0]
			var v: Vector3 = e[1]
			if (u.y - yl) * (v.y - yl) <= 0.0 and absf(u.y - v.y) > 1e-6:
				var q := u.lerp(v, (yl - u.y) / (v.y - u.y))
				pts.append(Vector2(q.x, q.z))
	if pts.size() < 6:
		return null
	# centre without the far points (branches), then the points sorted by angle
	var c := Vector2.ZERO
	for q in pts:
		c += q
	c /= pts.size()
	var ds: Array[float] = []
	for q in pts:
		ds.append(q.distance_to(c))
	ds.sort()
	var lim := ds[ds.size() / 2] * 1.35
	var keep: Array = []
	var c2 := Vector2.ZERO
	for q in pts:
		if q.distance_to(c) <= lim:
			keep.append(q)
			c2 += q
	if keep.size() < 6:
		return null
	c2 /= keep.size()
	var ang: Array = []
	for q: Vector2 in keep:
		ang.append([atan2(q.y - c2.y, q.x - c2.x), q])
	ang.sort_custom(func(x: Array, y: Array) -> bool: return x[0] < y[0])
	var n := ang.size()
	var rr := PackedFloat32Array()
	rr.resize(PROF_B)
	var j := 0
	for bi in PROF_B:
		var th := -PI + TAU * (bi + 0.5) / PROF_B
		while j < n and float(ang[j][0]) < th:
			j += 1
		var pa: Vector2 = ang[(j - 1 + n) % n][1]
		var pb: Vector2 = ang[j % n][1]
		# radius = where the ray from the centre cuts the pa-pb side of the polygon
		var dir := Vector2(cos(th), sin(th))
		var e := pb - pa
		var den := dir.x * e.y - dir.y * e.x
		var r := 0.0
		if absf(den) > 1e-9:
			var w := pa - c2
			r = (w.x * e.y - w.y * e.x) / den
		if r <= 0.0 or r > lim * 1.5:
			r = ((pa - c2).length() + (pb - c2).length()) * 0.5
		rr[bi] = r
	return [c2, rr]


## Centre and radius of the profile at height y (tree frame) and angle th.
func _prof_center(y: float) -> Vector2:
	var f := clampf((y - Y0) / (Y1 - Y0), 0.0, 1.0) * (PROF_K - 1)
	var k0 := mini(int(f), PROF_K - 2)
	return _prof_c[k0].lerp(_prof_c[k0 + 1], f - k0)


func _prof_radius(y: float, th: float) -> float:
	var f := clampf((y - Y0) / (Y1 - Y0), 0.0, 1.0) * (PROF_K - 1)
	var k0 := mini(int(f), PROF_K - 2)
	var t := f - k0
	var fb := (th + PI) / TAU * PROF_B - 0.5
	var b0 := posmod(int(floor(fb)), PROF_B)
	var b1 := (b0 + 1) % PROF_B
	var tb: float = fb - floor(fb)
	var ra := lerpf(_prof_r[k0 * PROF_B + b0], _prof_r[k0 * PROF_B + b1], tb)
	var rb := lerpf(_prof_r[(k0 + 1) * PROF_B + b0], _prof_r[(k0 + 1) * PROF_B + b1], tb)
	return lerpf(ra, rb, t)


## Point of the trunk axis (pith) at height y of the tree frame, in the world.
func axis_world(y: float) -> Vector3:
	var c := center0 + lean * y
	return global_transform * Vector3(c.x, y, c.y)


func radius_at(y: float) -> float:
	return _radius_at(y)


func _radius_at(y: float) -> float:
	return lerpf(radius_base, radius_top, clampf((y - Y0) / (Y1 - Y0), -0.6, 1.6))


## Signed distance from the intact trunk (negative inside): the model's profile.
func _trunk_sdf(p: Vector3) -> float:
	if _prof_r.is_empty():
		var c0 := center0 + lean * p.y
		return Vector2(p.x - c0.x, p.z - c0.y).length() - _radius_at(p.y)
	var c := _prof_center(p.y)
	var d := Vector2(p.x - c.x, p.z - c.y)
	return d.length() - _prof_radius(p.y, atan2(d.y, d.x))


func _make_wood_material(bark_src: ShaderMaterial) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = WOOD_SHADER
	var cols: Array = WOOD_COLORS.get(species, WOOD_COLORS["beech"])
	m.set_shader_parameter("sap_color", cols[0])
	m.set_shader_parameter("heart_color", cols[1])
	m.set_shader_parameter("late_color", cols[2])
	m.set_shader_parameter("lean", lean)
	m.set_shader_parameter("center0", center0)
	m.set_shader_parameter("radius_base", radius_base)
	m.set_shader_parameter("radius_top", radius_top)
	m.set_shader_parameter("band_y0", Y0)
	m.set_shader_parameter("band_y1", Y1)
	m.set_shader_parameter("ring_density", 70.0 if species == "oak" else 95.0)
	m.set_shader_parameter("bark_thickness", 0.006 if species == "beech" or species == "birch" else 0.014)
	m.set_shader_parameter("model_scale", _scale)
	m.set_shader_parameter("north_tree", _north_in_tree())
	m.set_shader_parameter("use_north_tree", 1.0)
	if bark_src != null:
		for p: String in ["bark_albedo", "bark_normal", "bark_arm"]:
			m.set_shader_parameter(p, bark_src.get_shader_parameter(p))
		m.set_shader_parameter("bark_tint", bark_src.get_shader_parameter("tint"))
		m.set_shader_parameter("bark_desat", bark_src.get_shader_parameter("desaturate"))
		# with the trunk's centre line: the same bark projection as the forest tree
		for pair: Array in [["moss_amount", "moss_amount"], ["moss_color", "moss_color"], ["normal_strength", "normal_strength"],
				["trunk_axis", "trunk_axis"], ["trunk_axis_step", "trunk_axis_step"]]:
			var v: Variant = bark_src.get_shader_parameter(pair[0])
			if v != null:
				m.set_shader_parameter(pair[1], v)
	return m


# --- SDF grid (in a thread) -------------------------------------------------------

func _build_grid() -> void:
	_measure_trunk(_mesh_verts, _mesh_idx)
	_mesh_verts = PackedVector3Array()
	_mesh_idx = PackedInt32Array()
	_make_grid()
	var meshes := _mesh_chunks(_sdf, _all_chunks())
	_apply_meshes.call_deferred(meshes, true)


## Every chunk origin of the grid.
func _all_chunks() -> Array[Vector3i]:
	var all: Array[Vector3i] = []
	for cz in range(0, _nz - 1, CHUNK):
		for cy in range(0, _ny - 1, CHUNK):
			for cx in range(0, _nx - 1, CHUNK):
				all.append(Vector3i(cx, cy, cz))
	return all


## The SDF grid of the intact trunk from the measured profile (thread).
func _make_grid() -> void:
	var rmax := maxf(_radius_at(Y0), _radius_at(Y1)) + 0.04
	var off := center0 + lean * ((Y0 + Y1) * 0.5)
	var half := rmax + lean.length() * (Y1 - Y0) * 0.5 + 0.03
	_nx = int(ceil(half * 2.0 / VOXEL)) + 1
	_nz = _nx
	_ny = int(ceil((Y1 - Y0) / VOXEL)) + 1
	_origin = Vector3(off.x - half, Y0, off.y - half)
	var g := PackedFloat32Array()
	g.resize(_nx * _ny * _nz)
	var k := 0
	for z in _nz:
		var pz := _origin.z + z * VOXEL
		for y in _ny:
			var py := _origin.y + y * VOXEL
			var c := _prof_center(py)
			for x in _nx:
				var px := _origin.x + x * VOXEL
				var dx := px - c.x
				var dz := pz - c.y
				g[k] = sqrt(dx * dx + dz * dz) - _prof_radius(py, atan2(dz, dx))
				k += 1
	_sdf = g


# --- Bands shared by all the trees with the same model and scale ----------------------
# Profile, grid size and band meshes depend only on the model file and the scale, not
# on where the tree stands. At load time the forest prepares one band per (file, scale)
# pair it uses (bake_start / bake_done / bake_store, in worker threads): every tree is
# then ready for the axe at once, because activating it shares the prepared grid and
# meshes. The first hit copies the grid (packed arrays copy on write) and replaces the
# meshes it touches with the tree's own (meshes are never written in place), so trees
# never affect each other. Memory: the grids (~1 MB each, band_memory_mb()).

## Tree scales are rounded to this step (forest_scatter.gd), so few pairs exist.
const SCALE_STEP := 0.05
static var _bands := {} ## band_key -> prepared band (see bake_store)


static func band_key(file: String, scale: float) -> String:
	return "%s|%.2f" % [file, scale]


static func band_count() -> int:
	return _bands.size()


## Memory held by the prepared grids (MB).
static func band_memory_mb() -> float:
	var n := 0
	for b: Dictionary in _bands.values():
		n += (b["sdf"] as PackedFloat32Array).size() * 4
	return n / 1048576.0


var _bake_task := -1
var _bake_key := ""
var _bake_meshes := {}


## Load time, main thread: starts preparing the band of (file, scale) in a worker
## thread. This object is only a worker: it is never added to the scene.
func bake_start(file: String, mesh: ArrayMesh, scale: float) -> void:
	_scale = scale
	_bake_key = band_key(file, scale)
	var c: Dictionary = _model_cache(file, mesh)
	_mesh_verts = c["verts"]
	_mesh_idx = c["idx"]
	_bake_task = WorkerThreadPool.add_task(_bake_work)


func _bake_work() -> void:
	_measure_trunk(_mesh_verts, _mesh_idx)
	_mesh_verts = PackedVector3Array()
	_mesh_idx = PackedInt32Array()
	_make_grid()
	_bake_meshes = _mesh_chunks(_sdf, _all_chunks())


func bake_done() -> bool:
	return _bake_task >= 0 and WorkerThreadPool.is_task_completed(_bake_task)


## Main thread, after bake_done(): turns the result into shared meshes and textures.
func bake_store() -> void:
	WorkerThreadPool.wait_for_task_completion(_bake_task)
	var meshes := {}
	for c: Vector3i in _bake_meshes:
		var res: Array = _bake_meshes[c]
		if not res.is_empty():
			meshes[c] = _array_mesh(res)
	var tex := _profile_textures()
	_bands[_bake_key] = {"prof_r": _prof_r, "prof_c": _prof_c, "radius_base": radius_base,
		"radius_top": radius_top, "lean": lean, "center0": center0, "nx": _nx, "ny": _ny, "nz": _nz,
		"origin": _origin, "meshes": meshes, "tex_r": tex[0], "tex_c": tex[1], "sdf": _sdf}
	_bake_meshes = {}


## Activation with a prepared band: measurements, material and the shared meshes.
func _use_band(b: Dictionary, bark: ShaderMaterial) -> void:
	_prof_r = b["prof_r"]
	_prof_c = b["prof_c"]
	radius_base = b["radius_base"]
	radius_top = b["radius_top"]
	lean = b["lean"]
	center0 = b["center0"]
	_nx = b["nx"]
	_ny = b["ny"]
	_nz = b["nz"]
	_origin = b["origin"]
	# shared until the first hit writes into it (packed arrays copy on write)
	_sdf = b["sdf"]
	_mesh_verts = PackedVector3Array()
	_mesh_idx = PackedInt32Array()
	_wood_mat = _make_wood_material(bark)
	_wood_mat.set_shader_parameter("prof_radius", b["tex_r"])
	_wood_mat.set_shader_parameter("prof_center", b["tex_c"])
	_wood_mat.set_shader_parameter("use_profile", 1.0)
	var meshes: Dictionary = b["meshes"]
	for c: Vector3i in meshes:
		var mi := MeshInstance3D.new()
		mi.mesh = meshes[c]
		mi.material_override = _wood_mat
		_band.add_child(mi)
		_chunks[c] = mi


func _grid_ready() -> void:
	state = "standing"
	prepared.emit()
	if _want_reveal:
		reveal()


func _array_mesh(res: Array) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = res[0]
	arrays[Mesh.ARRAY_NORMAL] = res[1]
	arrays[Mesh.ARRAY_INDEX] = res[2]
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return am


## The trunk profile as textures for the wood shader: [radii, centres].
func _profile_textures() -> Array:
	var ri := Image.create_from_data(PROF_B, PROF_K, false, Image.FORMAT_RF, _prof_r.to_byte_array())
	var cdata := PackedFloat32Array()
	for c in _prof_c:
		cdata.append(c.x)
		cdata.append(c.y)
	var ci := Image.create_from_data(PROF_K, 1, false, Image.FORMAT_RGF, cdata.to_byte_array())
	return [ImageTexture.create_from_image(ri), ImageTexture.create_from_image(ci)]


func _mesh_chunks(g: PackedFloat32Array, list: Array[Vector3i]) -> Dictionary:
	var out := {}
	for c in list:
		var res := SN.build_chunk(g, _nx, _ny, _nz, c.x, c.y, c.z, CHUNK, VOXEL, _origin)
		out[c] = res
	return out


func _apply_meshes(meshes: Dictionary, first: bool) -> void:
	if first:
		for c: Vector3i in meshes:
			if not (meshes[c] as Array).is_empty():
				_mesh_queue.append([c, meshes[c]])
		_mesh_queue.append(["end"])
		return
	for c: Vector3i in meshes:
		var res: Array = meshes[c]
		var mi: MeshInstance3D = _chunks.get(c)
		if res.is_empty():
			if mi != null:
				mi.mesh = null
			continue
		var am := _array_mesh(res)
		if mi == null:
			mi = MeshInstance3D.new()
			mi.material_override = _wood_mat
			_band.add_child(mi)
			_chunks[c] = mi
		mi.mesh = am


## Turns a few chunks of the queue into meshes; when the queue is done the tree is ready.
func _drain_queue() -> void:
	var t0 := Time.get_ticks_usec()
	_drain_queue_inner()
	main_us_max = maxi(main_us_max, Time.get_ticks_usec() - t0)


func _drain_queue_inner() -> void:
	var n := 0
	while not _mesh_queue.is_empty() and n < MESHES_PER_FRAME:
		var item: Array = _mesh_queue.pop_front()
		if item.size() == 1:
			_on_prepared()
			return
		_apply_meshes({item[0]: item[1]}, false)
		n += 1


func _on_prepared() -> void:
	# trunk measurements arrived from the thread: the shader uses them too
	for pname: String in ["lean", "center0", "radius_base", "radius_top"]:
		_wood_mat.set_shader_parameter(pname, get(pname))
	if not _prof_r.is_empty():
		var tex := _profile_textures()
		_wood_mat.set_shader_parameter("prof_radius", tex[0])
		_wood_mat.set_shader_parameter("prof_center", tex[1])
		_wood_mat.set_shader_parameter("use_profile", 1.0)
	state = "standing"
	prepared.emit()
	if _want_reveal:
		reveal()


## Shows the tree to be felled in place of the forest one (as soon as it is ready).
func reveal() -> void:
	_want_reveal = true
	if state == "preparing" or revealed:
		return
	revealed = true
	visible = true
	shown.emit()


## Goes back to "hidden" (if it was never hit): the forest tree remains.
func conceal() -> void:
	_want_reveal = false
	if not revealed or hits > 0 or state != "standing":
		return
	revealed = false
	visible = false


var revealed := false
var _want_reveal := false


func is_ready() -> bool:
	return state != "preparing"


# --- Aiming: where the blade enters ---------------------------------------------------------

## Point on the wood surface hit by a ray (world coordinates),
## or null. Marches through the grid (or the intact trunk if not ready).
func raycast(from: Vector3, dir: Vector3, max_dist: float) -> Variant:
	var inv := global_transform.affine_inverse()
	var o := inv * from
	var d := (inv.basis * dir).normalized()
	var t := 0.0
	while t < max_dist:
		var p := o + d * t
		var dist := _sample(p)
		if dist < 0.002:
			return global_transform * p
		t += maxf(dist * 0.9, 0.004)
	return null


## Signed distance at a point (tree frame): trilinear in the grid,
## the intact trunk outside the grid.
func _sample(p: Vector3) -> float:
	if _sdf.is_empty():
		return _trunk_sdf(p) if p.y > Y0 else 1.0
	var f := (p - _origin) / VOXEL
	if f.x < 0.0 or f.y < 0.0 or f.z < 0.0 or f.x >= _nx - 1 or f.y >= _ny - 1 or f.z >= _nz - 1:
		if p.y >= Y1 and p.y < crown_base:
			return _trunk_sdf(p)
		return maxf(_trunk_sdf(p), 0.02)
	var ix := int(f.x)
	var iy := int(f.y)
	var iz := int(f.z)
	var tx := f.x - ix
	var ty := f.y - iy
	var tz := f.z - iz
	var sy := _nx
	var sz := _nx * _ny
	var i := ix + iy * sy + iz * sz
	var c00 := lerpf(_sdf[i], _sdf[i + 1], tx)
	var c10 := lerpf(_sdf[i + sy], _sdf[i + sy + 1], tx)
	var c01 := lerpf(_sdf[i + sz], _sdf[i + sz + 1], tx)
	var c11 := lerpf(_sdf[i + sy + sz], _sdf[i + sy + sz + 1], tx)
	return lerpf(lerpf(c00, c10, ty), lerpf(c01, c11, ty), tz)


## Where the blade really enters: the blade follows its strike plane, so from the
## aimed point we go back along the trajectory (horizontal, or tilted
## downwards) and look for the first wood along it. This way hits made in
## an already open cut go to the bottom of the cut, instead of biting the upper
## lip (which is what the view ray sees).
func blade_entry(aimed: Vector3, swing: Vector3, tilt_deg: float) -> Variant:
	var s := Vector3(swing.x, 0.0, swing.z).normalized()
	var t := (s * cos(deg_to_rad(tilt_deg)) - Vector3.UP * sin(deg_to_rad(tilt_deg))).normalized()
	var e := Vector3.UP.cross(s).normalized()
	var n := t.cross(e).normalized()
	if n.y < 0.0:
		n = -n
	var side := 1.0 if tilt_deg < 15.0 else -1.0
	var inv := global_transform.affine_inverse()
	var tl := (inv.basis * t).normalized()
	var start := inv * (aimed - t * 0.5)
	# we look for the bottom of the cut slightly on the chip side (inside
	# the opening), then the hit starts at the aimed height at that depth
	var probe := (inv.basis * n).normalized() * side * 0.012
	var d := 0.0
	while d < 1.2:
		var dist := _sample(start + probe + tl * d)
		if dist < 0.002:
			return global_transform * (start + tl * d)
		d += clampf(dist * 0.8, 0.003, 0.02)
	return null


## Height of the point in the tree frame (to say "too high/low").
func local_height(world_point: Vector3) -> float:
	return (global_transform.affine_inverse() * world_point).y


# --- The hit ---------------------------------------------------------------------------

## An axe hit. point: where the blade touches the wood (world); swing: direction
## of the hit (horizontal, towards the trunk, world); tilt: blade tilt in
## degrees (0 = straight hit, >0 = from above downwards); power 0..1.
## Returns false if the hit can't be made (tree not ready or already fallen).
func chop(point: Vector3, swing: Vector3, tilt_deg: float, power: float) -> bool:
	if state == "preparing" or state == "falling" or state == "fallen":
		return false
	if not revealed:
		reveal()
	if hits == 0:
		_t_first = Time.get_ticks_msec() / 1000.0
	hits += 1
	var inv := global_transform.affine_inverse()
	var w := {"p": inv * point, "s": (inv.basis * swing).normalized(), "tilt": tilt_deg, "power": power}
	_queue.append(w)
	if not _busy:
		_next_job()
	return true


func _next_job() -> void:
	if _queue.is_empty():
		_busy = false
		return
	_busy = true
	var w: Dictionary = _queue.pop_front()
	WorkerThreadPool.add_task(_job.bind(w))


## In a thread: removes the wedge, rebuilds the touched chunks, analyses the fibres.
func _job(w: Dictionary) -> void:
	var g := _sdf # copy on first write: the main thread still reads the old one
	var box := _apply_wedge(g, w)
	var dirty: Array[Vector3i] = []
	if box.size != Vector3.ZERO:
		var b0 := Vector3i(box.position)
		var e := Vector3i(box.position + box.size) + Vector3i(2, 2, 2)
		var c0 := Vector3i(maxi(b0.x - 2, 0) / CHUNK, maxi(b0.y - 2, 0) / CHUNK, maxi(b0.z - 2, 0) / CHUNK)
		var c1 := Vector3i(mini(e.x, _nx - 1) / CHUNK, mini(e.y, _ny - 1) / CHUNK, mini(e.z, _nz - 1) / CHUNK)
		for cz in range(c0.z, c1.z + 1):
			for cy in range(c0.y, c1.y + 1):
				for cx in range(c0.x, c1.x + 1):
					dirty.append(Vector3i(cx * CHUNK, cy * CHUNK, cz * CHUNK))
	var meshes := _mesh_chunks(g, dirty)
	var an := _analyze(g)
	an["removed"] = box.size != Vector3.ZERO
	an["depth"] = w.get("depth", 0.0)
	_job_done.call_deferred(g, meshes, an)


func _job_done(g: PackedFloat32Array, meshes: Dictionary, an: Dictionary) -> void:
	if state == "falling" or state == "fallen":
		# the band is being split (or is gone): this wedge no longer has wood to cut
		_busy = false
		return
	_sdf = g
	_apply_meshes(meshes, false)
	held_frac = float(an["frac"])
	hit_done.emit(an)
	if state == "standing" or state == "creaking":
		if held_frac <= FALL_HELD:
			_start_fall(an)
		elif held_frac <= CREAK_HELD:
			state = "creaking"
			creaking.emit(clampf((CREAK_HELD - held_frac) / (CREAK_HELD - FALL_HELD), 0.0, 1.0))
	_next_job()


## Removes the chip (a triangular prism) from the grid g. Returns the
## box of touched voxels.
##  - the blade enters along t (horizontal and towards the trunk, tilted by tilt
##    downwards) to a depth D that depends on the power;
##  - the blade edge is horizontal (e) and 2W wide;
##  - the wood that flies off is on the open side: above the blade in straight hits
##    (the base of the notch), below in tilted hits (the roof of the notch);
##  - the chip's "cheek" forms an angle BETA with the blade.
func _apply_wedge(g: PackedFloat32Array, w: Dictionary) -> AABB:
	var p0: Vector3 = w["p"]
	var s: Vector3 = w["s"]
	s.y = 0.0
	s = s.normalized()
	var tilt := deg_to_rad(float(w["tilt"]))
	var power := float(w["power"])
	var e := Vector3.UP.cross(s).normalized()
	var t := (s * cos(tilt) - Vector3.UP * sin(tilt)).normalized()
	var n := t.cross(e).normalized() # blade normal
	if n.y < 0.0:
		n = -n
	var side := 1.0 if float(w["tilt"]) < 15.0 else -1.0 # which side the chip flies off
	var bite: float = BITE.get(species, 1.0)
	var sweet := 1.15 if power > 0.72 and power < 0.95 else 1.0
	var depth := lerpf(0.022, 0.07, pow(clampf(power, 0.0, 1.0), 0.8)) * bite * sweet
	w["depth"] = depth
	const BETA := 0.6 # ~34°: chip cheek
	var half_w := 0.065 # half of the blade edge
	var cb := cos(BETA)
	var sb := sin(BETA)
	# the start point slightly outside the wood, so the blade really "enters"
	var start := p0 - t * 0.01
	var dmax := depth + 0.01
	var mouth := dmax * tan(BETA) + 0.01
	# box (in voxels) that contains the prism
	var corners: Array[Vector3] = []
	for a: float in [0.0, dmax]:
		for b: float in [-half_w, half_w]:
			for c: float in [0.0, mouth * side]:
				corners.append(start + t * a + e * b + n * c)
	var lo := corners[0]
	var hi := corners[0]
	for c in corners:
		lo = lo.min(c)
		hi = hi.max(c)
	var i0 := ((lo - _origin) / VOXEL).floor() - Vector3.ONE
	var i1 := ((hi - _origin) / VOXEL).ceil() + Vector3.ONE
	var x0 := clampi(int(i0.x), 0, _nx - 1)
	var y0 := clampi(int(i0.y), 0, _ny - 1)
	var z0 := clampi(int(i0.z), 0, _nz - 1)
	var x1 := clampi(int(i1.x), 0, _nx - 1)
	var y1 := clampi(int(i1.y), 0, _ny - 1)
	var z1 := clampi(int(i1.z), 0, _nz - 1)
	if x1 <= x0 or y1 <= y0 or z1 <= z0:
		return AABB()
	var touched := false
	for z in range(z0, z1 + 1):
		for y in range(y0, y1 + 1):
			var row := y * _nx + z * _nx * _ny
			for x in range(x0, x1 + 1):
				var q := _origin + Vector3(x, y, z) * VOXEL - start
				var u := q.dot(t) # depth along the blade
				var v := q.dot(n) * side # from the chip side
				var we := absf(q.dot(e)) - half_w
				# blade edge slightly rounded at the ends
				var chip := maxf(maxf(-v, u - dmax), maxf(v * cb + (u - dmax) * sb, we))
				var k := row + x
				var nd := maxf(g[k], -chip)
				if nd != g[k]:
					g[k] = nd
					touched = true
	if not touched:
		return AABB()
	return AABB(Vector3(x0, y0, z0), Vector3(x1 - x0, y1 - y0, z1 - z0))


## The vertical fibres: how many still hold (no hole in the cutting band).
func _analyze(g: PackedFloat32Array) -> Dictionary:
	var stride := 2
	var total := 0
	var held := 0
	var rem_c := Vector2.ZERO
	var rem_n := 0.0
	var held_pts: Array[Vector2] = []
	var y_sum := 0.0
	var y_cnt := 0.0
	var yc0 := clampi(int((CUT_MIN - 0.08 - _origin.y) / VOXEL), 0, _ny - 1)
	var yc1 := clampi(int((CUT_MAX + 0.08 - _origin.y) / VOXEL), 0, _ny - 1)
	var ymid := (CUT_MIN + CUT_MAX) * 0.5
	var cmid := center0 + lean * ymid
	var rmid := _radius_at(ymid) - 0.006
	for z in range(0, _nz, stride):
		for x in range(0, _nx, stride):
			var px := _origin.x + x * VOXEL
			var pz := _origin.z + z * VOXEL
			if Vector2(px - cmid.x, pz - cmid.y).length() > rmid:
				continue
			total += 1
			var cut := 0
			for y in range(yc0, yc1 + 1):
				if g[x + y * _nx + z * _nx * _ny] > 0.0:
					cut += 1
					y_sum += _origin.y + y * VOXEL
					y_cnt += 1.0
			var rel := Vector2(px - cmid.x, pz - cmid.y)
			if cut > 0:
				rem_c += rel * cut
				rem_n += cut
			else:
				held += 1
				held_pts.append(rel)
	var frac := float(held) / maxf(total, 1.0)
	return {"frac": frac, "held": held, "total": total, "removed_dir": rem_c / maxf(rem_n, 1.0),
		"held_pts": held_pts, "cut_y": y_sum / maxf(y_cnt, 1.0), "radius": rmid}


# --- The fall ----------------------------------------------------------------------------

func _start_fall(an: Dictionary) -> void:
	state = "falling"
	var rd: Vector2 = an["removed_dir"]
	var dir := Vector2(rd.x, rd.y)
	if dir.length() < 0.001:
		dir = lean if lean.length() > 0.001 else Vector2(1.0, 0.0)
	dir = dir.normalized()
	var face := dir
	# the hinge guides: if it is long and narrow, the tree falls perpendicular to it
	var pts: Array = an["held_pts"]
	var hinge_c := Vector2.ZERO
	for p: Vector2 in pts:
		hinge_c += p
	hinge_c /= maxf(pts.size(), 1.0)
	var cxx := 0.0
	var cxz := 0.0
	var czz := 0.0
	for p: Vector2 in pts:
		var q := p - hinge_c
		cxx += q.x * q.x
		cxz += q.x * q.y
		czz += q.y * q.y
	var tr := cxx + czz
	var det := cxx * czz - cxz * cxz
	var l1 := tr * 0.5 + sqrt(maxf(tr * tr * 0.25 - det, 0.0))
	var l2 := tr - l1
	var hinge_len := 0.0
	var hinge_thick := 0.0
	if pts.size() >= 3:
		var axis := Vector2(cxz, l1 - cxx)
		if axis.length() < 1e-6:
			axis = Vector2(1.0, 0.0) if cxx >= czz else Vector2(0.0, 1.0)
		axis = axis.normalized()
		var perp := Vector2(-axis.y, axis.x)
		if perp.dot(dir) < 0.0:
			perp = -perp
		if l1 > 2.5 * maxf(l2, 1e-6):
			dir = perp
		var amin := 1e9
		var amax := -1e9
		var pmin := 1e9
		var pmax := -1e9
		for p: Vector2 in pts:
			amin = minf(amin, p.dot(axis))
			amax = maxf(amax, p.dot(axis))
			pmin = minf(pmin, p.dot(perp))
			pmax = maxf(pmax, p.dot(perp))
		hinge_len = amax - amin + VOXEL * 2.0
		# average thickness: area of the whole fibres / length of the hinge
		# (the few fibres left on the sides don't make it look thick)
		var cell := VOXEL * 2.0
		hinge_thick = minf(pts.size() * cell * cell / maxf(hinge_len, 0.01), pmax - pmin + cell)
	elif lean.length() > 0.001:
		# no hinge: it falls where it leans, a bit towards the notch
		dir = (dir * 0.4 + lean.normalized() * 0.6).normalized()
	var diam := float(an["radius"]) * 2.0
	report = {
		"hits": hits,
		"time": Time.get_ticks_msec() / 1000.0 - _t_first,
		"hinge_thickness": hinge_thick / maxf(diam, 0.01),
		"hinge_length": hinge_len / maxf(diam, 0.01),
		"direction_error": rad_to_deg(acos(clampf(face.dot(dir), -1.0, 1.0))),
		"diameter": diam,
		"species": species,
	}
	report.merge(_notch_report(face, float(an["radius"])))
	# the notch reaches where the hinge begins: the front edge of the whole fibres
	if pts.size() >= 3:
		var front := -1e9
		for p: Vector2 in pts:
			front = maxf(front, p.dot(face))
		report["notch_depth"] = clampf((float(an["radius"]) - front) / maxf(diam, 0.01), 0.0, 1.0)
	var dir3 := Vector3(dir.x, 0.0, dir.y)
	_fall_dir = (global_transform.basis * dir3).normalized()
	_fall_axis = Vector3.UP.cross(dir3).normalized()
	var split_y := float(an["cut_y"])
	var hinge3 := Vector3(hinge_c.x, split_y, hinge_c.y) + Vector3(center0.x + lean.x * split_y, 0.0, center0.y + lean.y * split_y)
	# the hits still waiting are dropped: a wedge job running in a thread together with
	# the split would replace _sdf under its feet (the split read past the end of the
	# array and the tree stayed half-fallen). The split works on its own snapshot.
	_queue.clear()
	WorkerThreadPool.add_task(_split_job.bind(_sdf, split_y, pts, hinge3))
	fell.emit(report)


## Depth and opening of the notch, measured on the grid along the direction
## of the notch (face): how far the void reaches, and how tall the mouth is.
func _notch_report(face: Vector2, radius: float) -> Dictionary:
	var deepest := radius
	var mouth_lo := 1e9
	var mouth_hi := -1e9
	var steps := int(radius * 2.0 / VOXEL)
	for i in steps:
		var along := radius - i * VOXEL # from the edge towards the centre and beyond
		var ymid := (CUT_MIN + CUT_MAX) * 0.5
		var c := center0 + lean * ymid + face * along
		var ix := int((c.x - _origin.x) / VOXEL)
		var iz := int((c.y - _origin.z) / VOXEL)
		if ix < 0 or iz < 0 or ix >= _nx or iz >= _nz:
			continue
		var any := false
		for y in range(int((CUT_MIN - 0.1 - _origin.y) / VOXEL), int((CUT_MAX + 0.1 - _origin.y) / VOXEL)):
			if y < 0 or y >= _ny:
				continue
			if _sdf[ix + y * _nx + iz * _nx * _ny] > 0.0:
				any = true
				if i <= 2:
					mouth_lo = minf(mouth_lo, _origin.y + y * VOXEL)
					mouth_hi = maxf(mouth_hi, _origin.y + y * VOXEL)
		if any:
			deepest = along
		elif i > 2:
			break # the first whole fibre: that is where the hinge begins
	var depth := radius - deepest
	var mouth := maxf(mouth_hi - mouth_lo, 0.0)
	var angle := rad_to_deg(atan2(mouth, maxf(depth, 0.01)))
	return {"notch_depth": depth / maxf(radius * 2.0, 0.01), "notch_angle": angle}


## In a thread: splits the grid into stump and trunk. For each vertical fibre:
## the wood above the cut goes to the trunk, the one below to the stump; in the hinge
## fibres the tear is at height split_y, jagged (splinters).
func _split_job(g: PackedFloat32Array, split_y: float, held_pts: Array, hinge3: Vector3) -> void:
	var stem := g.duplicate()
	var stump := g.duplicate()
	var rng := RandomNumberGenerator.new()
	rng.seed = tree_index * 7919 + hits
	var ys := int((split_y - _origin.y) / VOXEL)
	for z in _nz:
		for x in _nx:
			var lo := -1
			var hi := -1
			for y in range(int((CUT_MIN - 0.15 - _origin.y) / VOXEL), int((CUT_MAX + 0.15 - _origin.y) / VOXEL)):
				if y < 0 or y >= _ny:
					continue
				var p := _origin + Vector3(x, y, z) * VOXEL
				if g[x + y * _nx + z * _nx * _ny] > 0.0 and _trunk_sdf(p) < -0.004:
					if lo < 0:
						lo = y
					hi = y
			var tear := ys + int(rng.randf_range(-1.6, 1.6) + rng.randf_range(-1.0, 1.0))
			for y in _ny:
				var k := x + y * _nx + z * _nx * _ny
				var to_stem: bool
				if lo < 0:
					to_stem = y > tear
				else:
					to_stem = y > hi or (y > lo and y > tear)
				if to_stem:
					stump[k] = maxf(stump[k], VOXEL * 0.5)
				else:
					stem[k] = maxf(stem[k], VOXEL * 0.5)
	# only the connected wood: the stump from the bottom, the trunk from the top; splinters
	# left without support become falling chips
	var loose := _keep_connected(stump, false)
	loose.append_array(_keep_connected(stem, true))
	var all: Array[Vector3i] = []
	for cz in range(0, _nz - 1, CHUNK):
		for cy in range(0, _ny - 1, CHUNK):
			for cx in range(0, _nx - 1, CHUNK):
				all.append(Vector3i(cx, cy, cz))
	var m_stem := _mesh_chunks(stem, all)
	var m_stump := _mesh_chunks(stump, all)
	_split_done.call_deferred(m_stem, m_stump, hinge3, loose)


## Keeps only the wood connected to the bottom (stump) or the top (trunk) of the grid,
## following the neighbouring full voxels (6 directions). The rest is removed; returns
## a few points of the removed pieces (for the chips).
func _keep_connected(g: PackedFloat32Array, from_top: bool) -> PackedVector3Array:
	var n := _nx * _ny * _nz
	var layer := _nx * _ny
	var seen := PackedByteArray()
	seen.resize(n)
	var q := PackedInt32Array()
	q.resize(n)
	var head := 0
	var tail := 0
	var ys := _ny - 1 if from_top else 0
	for z in _nz:
		for x in _nx:
			var k := x + ys * _nx + z * layer
			if g[k] < 0.0:
				seen[k] = 1
				q[tail] = k
				tail += 1
	while head < tail:
		var k := q[head]
		head += 1
		var x := k % _nx
		var y := (k / _nx) % _ny
		var z := k / layer
		for nb: int in [k - 1 if x > 0 else -1, k + 1 if x < _nx - 1 else -1,
				k - _nx if y > 0 else -1, k + _nx if y < _ny - 1 else -1,
				k - layer if z > 0 else -1, k + layer if z < _nz - 1 else -1]:
			if nb >= 0 and seen[nb] == 0 and g[nb] < 0.0:
				seen[nb] = 1
				q[tail] = nb
				tail += 1
	var loose := PackedVector3Array()
	var cnt := 0
	for k in n:
		if g[k] < 0.0 and seen[k] == 0:
			g[k] = VOXEL * 0.5
			cnt += 1
			if cnt % 60 == 1 and loose.size() < 12:
				loose.append(_origin + Vector3(k % _nx, (k / _nx) % _ny, k / layer) * VOXEL)
	return loose


func _split_done(m_stem: Dictionary, m_stump: Dictionary, hinge3: Vector3, loose: PackedVector3Array) -> void:
	for lp in loose:
		chips_at.emit(global_transform * lp)
	for c: Vector3i in _chunks:
		(_chunks[c] as Node).queue_free()
	_chunks.clear()
	_band.queue_free()
	_stump = Node3D.new()
	_stump.name = "Stump"
	add_child(_stump)
	_add_meshes(_stump, m_stump, Vector3.ZERO)
	# the trunk rotates around the hinge
	_stem = Node3D.new()
	_stem.name = "Trunk"
	_stem.position = hinge3
	add_child(_stem)
	_add_meshes(_stem, m_stem, -hinge3)
	remove_child(_model)
	_stem.add_child(_model)
	_model.position = -hinge3
	# collision of the stump
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = radius_base
	cyl.height = maxf(hinge3.y, 0.3)
	cs.shape = cyl
	cs.position = Vector3(0.0, cyl.height * 0.5, 0.0)
	body.add_child(cs)
	_stump.add_child(body)
	# dynamics: centre of mass at ~38% of the height above the hinge
	var length := tree_height - hinge3.y
	_lever = length * 0.38
	_inertia = _lever * _lever + length * length / 12.0
	_theta = 0.015
	_omega = 0.02
	_theta_land = _find_landing(hinge3)
	_bounced = false
	set_process(true)


func _add_meshes(parent: Node3D, meshes: Dictionary, offset: Vector3) -> void:
	for c: Vector3i in meshes:
		var res: Array = meshes[c]
		if res.is_empty():
			continue
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = res[0]
		arrays[Mesh.ARRAY_NORMAL] = res[1]
		arrays[Mesh.ARRAY_INDEX] = res[2]
		var am := ArrayMesh.new()
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var mi := MeshInstance3D.new()
		mi.mesh = am
		mi.position = offset
		mi.material_override = _wood_mat
		parent.add_child(mi)


## The angle at which the trunk touches the ground: we try rotating it in steps and see
## when a point of the trunk or the bottom of the crown goes below the terrain.
func _find_landing(hinge: Vector3) -> float:
	var pts: Array[Vector3] = []
	var length := tree_height - hinge.y
	for k in range(1, 12):
		pts.append(Vector3(0.0, length * k / 12.0, 0.0))
	var cy := (crown_base + tree_height) * 0.5 - hinge.y
	var cr := crown_radius * 0.5
	for a in 8:
		var ang := TAU * a / 8.0
		pts.append(Vector3(cos(ang) * cr, cy, sin(ang) * cr))
	var th := 0.05
	while th < 1.62:
		var b := Basis(_fall_axis, th)
		for p in pts:
			var wl := global_transform * (hinge + b * p)
			var gy := _ground(wl)
			if wl.y < gy + 0.12:
				return th
		th += 0.01
	return 1.6


func _ground(p: Vector3) -> float:
	if terrain != null and "data" in terrain:
		var h: float = terrain.get("data").call("get_height", p)
		if not is_nan(h):
			return h
	return global_position.y


func _process(delta: float) -> void:
	if not _mesh_queue.is_empty():
		_drain_queue()
	if _stem == null:
		return
	if state == "falling":
		var g := 9.81 * 1.3 # the crown weighs at the top: it falls more decisively than the ideal stick
		var acc := g * _lever * sin(_theta) / _inertia
		# the hinge brakes a little at the start (it bends, it doesn't snap right away)
		var hinge_brake := 0.6 * exp(-_theta * 6.0)
		_omega += (acc - hinge_brake * _omega) * delta
		_theta += _omega * delta
		# the wind lets go of the falling tree (on the ground it would lift and slide
		# the whole trunk: the wind is computed with the model's Y as "up")
		_model.set_instance_shader_parameter("wind_amount", clampf(1.0 - _theta / 0.35, 0.0, 1.0))
		if _theta >= _theta_land:
			_theta = _theta_land
			_impacts += 1
			if _impacts == 1:
				_on_first_impact(_omega)
				_omega = -_omega * 0.26 # bounces on the branches
			elif _impacts == 2 and absf(_omega) > 0.05:
				_omega = -_omega * 0.12
			else:
				_omega = 0.0
				state = "fallen"
				_settle()
		# the crown being crushed rotates the trunk slightly around its axis
		_roll = lerpf(_roll, _roll_goal, 1.0 - exp(-delta * 5.0))
		_stem.basis = Basis(_fall_axis, _theta) * Basis(Vector3.UP, _roll)
	elif state == "fallen":
		_roll = lerpf(_roll, _roll_goal, 1.0 - exp(-delta * 5.0))
		_stem.basis = Basis(_fall_axis, _theta) * Basis(Vector3.UP, _roll)
		if absf(_roll - _roll_goal) < 0.001:
			set_process(false)


## The first impact with the ground: strength, impact point, broken branches, trees hit squarely.
func _on_first_impact(omega: float) -> void:
	var hinge := _stem.position
	var b := Basis(_fall_axis, _theta)
	var cy := (crown_base + tree_height) * 0.5 - hinge.y
	impact_point = global_transform * (hinge + b * Vector3(0.0, cy, 0.0))
	_roll_goal = randf_range(-0.12, 0.12)
	var strength := clampf(omega / 1.2, 0.5, 1.4)
	landed.emit(strength)
	var base := global_transform * hinge
	var top := global_transform * (hinge + b * Vector3(0.0, tree_height - hinge.y, 0.0))
	var dir := top - base
	swept.emit(base, dir.normalized(), dir.length(), crown_radius)
	_spawn_branches(impact_point, int(clampf(crown_radius * 1.6, 5.0, 12.0)), strength)


## Branches broken by the impact: sticks with physics, that fly off the crown and
## stay on the ground (one day: firewood to collect).
func _spawn_branches(at: Vector3, n: int, strength: float) -> void:
	if _bark_mat == null:
		_bark_mat = StandardMaterial3D.new()
		_bark_mat.albedo_texture = _wood_mat.get_shader_parameter("bark_albedo")
		_bark_mat.normal_enabled = _wood_mat.get_shader_parameter("bark_normal") != null
		_bark_mat.normal_texture = _wood_mat.get_shader_parameter("bark_normal")
		_bark_mat.uv1_scale = Vector3(0.3, 2.0, 1.0)
		_bark_mat.roughness = 0.9
	var parent := get_parent()
	for i in n:
		var rb := RigidBody3D.new()
		rb.collision_layer = 4
		rb.collision_mask = 1
		var r := randf_range(0.02, 0.055)
		var length := randf_range(0.35, 1.3)
		rb.mass = clampf(r * r * length * 2000.0, 0.5, 8.0)
		var mi := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = r * 0.7
		cm.bottom_radius = r
		cm.height = length
		cm.radial_segments = 6
		cm.rings = 1
		mi.mesh = cm
		mi.material_override = _bark_mat
		rb.add_child(mi)
		var cs := CollisionShape3D.new()
		var cap := CapsuleShape3D.new()
		cap.radius = r
		cap.height = maxf(length, r * 2.0 + 0.01)
		cs.shape = cap
		rb.add_child(cs)
		parent.add_child(rb)
		var off := Vector3(randf_range(-1.0, 1.0), randf_range(0.2, 1.2), randf_range(-1.0, 1.0)) * crown_radius * 0.5
		rb.global_position = at + off
		rb.rotation = Vector3(randf() * TAU, randf() * TAU, randf() * TAU)
		rb.linear_velocity = (Vector3(randf_range(-1.0, 1.0), randf_range(0.6, 1.6), randf_range(-1.0, 1.0))).normalized() * randf_range(1.5, 4.5) * strength
		rb.angular_velocity = Vector3(randf_range(-8, 8), randf_range(-8, 8), randf_range(-8, 8))


## The trunk on the ground: simple collision (capsule along the trunk).
func _settle() -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = radius_top
	cap.height = maxf(tree_height * 0.8, 1.0)
	cs.shape = cap
	cs.position = Vector3(0.0, cap.height * 0.5, 0.0)
	body.add_child(cs)
	_stem.add_child(body)
