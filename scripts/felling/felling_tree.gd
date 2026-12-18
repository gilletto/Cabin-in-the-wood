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
const WOOD_SHADER_HIGH := preload("res://shaders/felling/felling_wood_high.gdshader")
static var high_quality := false ## set by forest.gd from the quality (F4)
const BARK_CLIP := preload("res://shaders/outdoor/tree_bark_clip.gdshader")
const FOLIAGE_PIECE := preload("res://shaders/outdoor/foliage_piece.gdshader")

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
## Darker and warmer than they look on paper: freshly cut wood in daylight is not white
## (compared with a photo of a real felled stump, 2026-12-04).
const WOOD_COLORS := {
	"beech": [Color(0.76, 0.6, 0.46), Color(0.72, 0.55, 0.41), Color(0.58, 0.42, 0.3)],
	"oak": [Color(0.72, 0.58, 0.4), Color(0.6, 0.44, 0.27), Color(0.46, 0.32, 0.19)],
	"birch": [Color(0.82, 0.72, 0.56), Color(0.78, 0.66, 0.5), Color(0.66, 0.54, 0.38)],
	"spruce": [Color(0.8, 0.68, 0.5), Color(0.76, 0.62, 0.45), Color(0.62, 0.47, 0.3)],
}
## Inner bark (phloem) per species: a thin warm ring under the bark.
const INNER_BARK := {"beech": Color(0.45, 0.36, 0.22), "oak": Color(0.42, 0.28, 0.16),
	"birch": Color(0.5, 0.38, 0.24), "spruce": Color(0.48, 0.3, 0.18)}
## Hardness: how deep the blade goes for the same hit (1 = beech).
const BITE := {"beech": 1.0, "oak": 0.85, "birch": 1.12, "spruce": 1.2}

signal hit_done(info: Dictionary)
signal creaking(level: float)
signal fell(report: Dictionary)
signal landed(strength: float)
## The trunk starts moving (the hinge has torn): t_land = seconds until it hits the ground
## (simulated ahead with the same dynamics), for the sound of the fall to line up.
signal fall_started(t_land: float)
## A branch the tree was coming down on broke under its weight (world point, radius in metres).
signal branch_broke(world_point: Vector3, radius: float)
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
## The band grid before any stroke (shared, read only): the intact trunk, for the split.
var _sdf0 := PackedFloat32Array()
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
## At `fell`: about how long the trunk will take from the vertical to the ground (s), before
## the split is ready and fall_started gives the exact time (the sounds plan on it).
var fall_estimate := 4.0
var _fell_msec := 0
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
	_load_skeleton(str(tree.get("file", "")))
	_measure_trunk()
	_wood_mat = _make_wood_material(c["bark"])
	var custom: Color = tree.get("custom", Color(0, 0, 0, 0))
	_custom = custom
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
	# the band comes from the cache (band_cache.gd), prepared by the forest in the background:
	# ready now, or as soon as it is built (polled in _process)
	model_file = str(tree.get("file", ""))
	_band_key = BandCache.key(model_file, _scale)
	_bark_src = c["bark"]
	BandCache.acquire(_band_key)
	_using_cache = true
	_try_band()


const BandCache := preload("res://scripts/felling/band_cache.gd")
var _band_key := ""
var model_file := "" ## "beech/beech_1.glb"
var _bark_src: ShaderMaterial = null
var _using_cache := false


## Takes the cached band if it is ready (then the tree is ready for the axe).
func _try_band() -> bool:
	if state != "preparing" or not BandCache.is_ready(_band_key):
		return false
	var t0 := Time.get_ticks_usec()
	_use_band(BandCache.band(_band_key), _bark_src)
	main_us_max = maxi(main_us_max, Time.get_ticks_usec() - t0)
	_grid_ready()
	return true


## The cache entry is no longer needed by this tree (hit: it has its own grid now; or freed).
func _release_band() -> void:
	if _using_cache:
		_using_cache = false
		BandCache.release(_band_key)


func _exit_tree() -> void:
	_release_band()
	if _parts != null:
		_parts.wait()


## The world's north (-Z) in the tree frame of the standing tree.
func _north_in_tree() -> Vector3:
	return (transform.basis.inverse() * Vector3(0.0, 0.0, -1.0)).normalized()


static var _cache := {}


## Drops the per-model caches (the forest is leaving: textures must go before the renderer does).
static func clear_caches() -> void:
	_cache.clear()
	TreeParts.clear()


## For each tree file: the model with the trunk tube cut in the band
## (Y0..Y1, in real metres: valid for all scales), the foot alone, the original bark material.
## Its bark and leaves use the piece variants (tree_piece.gdshaderinc): when the felled trunk is
## cut, each piece draws this model keeping only its own part.
static func _model_cache(file: String, mesh: ArrayMesh) -> Dictionary:
	if _cache.has(file):
		return _cache[file]
	var arr := mesh.surface_get_arrays(0)
	var model := mesh.duplicate() as ArrayMesh
	var foot: ArrayMesh = null
	var bark: ShaderMaterial = null
	var lut := _piece_lut(file)
	for si in model.get_surface_count():
		var mat := model.surface_get_material(si) as ShaderMaterial
		if mat != null and mat.shader != null and mat.shader.resource_path.ends_with("foliage.gdshader"):
			var leaves := ShaderMaterial.new()
			leaves.shader = FOLIAGE_PIECE
			_copy_params(mat, leaves)
			leaves.set_shader_parameter("piece_lut", lut)
			model.surface_set_material(si, leaves)
			continue
		if mat == null or mat.shader == null or not mat.shader.resource_path.ends_with("tree_bark.gdshader"):
			continue
		bark = mat
		var clip := ShaderMaterial.new()
		clip.shader = BARK_CLIP
		_copy_params(mat, clip)
		clip.set_shader_parameter("piece_lut", lut)
		clip.set_shader_parameter("clip_below", Y1 - VOXEL * 1.5) # overlap the band (no gap where they meet)
		model.surface_set_material(si, clip)
		foot = ArrayMesh.new()
		foot.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr if si == 0 else model.surface_get_arrays(si))
		var fm := clip.duplicate() as ShaderMaterial
		fm.set_shader_parameter("clip_below", -100.0)
		fm.set_shader_parameter("clip_above", Y0 + VOXEL * 1.5)
		foot.surface_set_material(0, fm)
	var c := {"model": model, "foot": foot, "bark": bark}
	_cache[file] = c
	return c


static func _copy_params(from: ShaderMaterial, to: ShaderMaterial) -> void:
	for pinfo: Dictionary in RenderingServer.get_shader_parameter_list(from.shader.get_rid()):
		var v: Variant = from.get_shader_parameter(pinfo["name"])
		if v != null:
			to.set_shader_parameter(pinfo["name"], v)


## For the pieces of a felled tree (tree_piece.gdshaderinc): where on the main chain each branch
## grows. Row 0: by owner limb id; rows 1+: by twig cluster id (256 per row). Values: s on the main
## chain (model units) of the branch's root, following parents down to the trunk.
static func _piece_lut(file: String) -> ImageTexture:
	var sk: RefCounted = TreeSkeleton.for_model(file)
	var chains: Array = sk.header.get("chains", []) if sk != null else []
	var max_cl := 0
	for ch: Dictionary in chains:
		max_cl = maxi(max_cl, int(ch["cluster"]))
	var rows := 2 + max_cl / 256
	var data := PackedFloat32Array()
	data.resize(256 * rows)
	var by_id := {}
	for ch: Dictionary in chains:
		by_id[int(ch["id"])] = ch
	for ch: Dictionary in chains:
		var c: Dictionary = ch
		var root := 0.0
		for guard in 64:
			var par := int(c["parent"])
			if par < 0:
				break
			if par == 0:
				root = float(c["parent_s"])
				break
			c = by_id.get(par, {})
			if c.is_empty():
				break
		var lid := int(ch["limb"])
		if lid > 0 and lid < 255:
			data[lid] = root
		var cl := int(ch["cluster"])
		if cl > 0 and lid >= 255:
			data[256 + cl] = root
	var img := Image.create_from_data(256, rows, false, Image.FORMAT_RF, data.to_byte_array())
	return ImageTexture.create_from_image(img)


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




# --- Trunk shape: the skeleton's round tube (tree_skeleton.gd) -------------------------------
# The trunk is the tube made by tools/eztree/skeleton.mjs; its .skel sidecar gives the rings,
# so the SDF band coincides with the drawn tube and shares its bark coordinates. Heights y and
# points here are in the tree frame (real metres); the skeleton works in model units (/ _scale).

const TreeSkeleton := preload("res://scripts/felling/tree_skeleton.gd")
var _skel: RefCounted = null


func _load_skeleton(file: String) -> void:
	_skel = TreeSkeleton.for_model(file)


## Radius, lean and pith from the skeleton (real metres): the felling logic's measurements.
func _measure_trunk() -> void:
	if _skel == null:
		return
	var s0: float = _skel.s_at_height(Y0 / _scale)
	var s1: float = _skel.s_at_height(Y1 / _scale)
	var c0: Vector3 = (_skel.frame(s0)[0] as Vector3) * _scale
	var c1: Vector3 = (_skel.frame(s1)[0] as Vector3) * _scale
	radius_base = _mean_radius(s0) * _scale
	radius_top = _mean_radius(s1) * _scale
	lean = Vector2(c1.x - c0.x, c1.z - c0.z) / (c1.y - c0.y)
	center0 = Vector2(c0.x, c0.z) - lean * c0.y


func _mean_radius(s: float) -> float:
	var r := 0.0
	for k in 32:
		r += _skel.poly_radius(s, TAU * k / 32.0)
	return r / 32.0


## Centre of the trunk at height y (tree frame).
func _prof_center(y: float) -> Vector2:
	if _skel == null:
		return center0 + lean * y
	var c: Vector3 = (_skel.frame(_skel.s_at_height(y / _scale))[0] as Vector3) * _scale
	return Vector2(c.x, c.z)


## Radius of the trunk at height y and angle th (tree frame, around _prof_center).
func _prof_radius(y: float, th: float) -> float:
	if _skel == null:
		return _radius_at(y)
	var s: float = _skel.s_at_height(y / _scale)
	var n: Vector3 = _skel.frame(s)[2]
	return _skel.poly_radius(s, th - atan2(n.z, n.x)) * _scale


## Point of the trunk axis (pith) at height y of the tree frame, in the world.
func axis_world(y: float) -> Vector3:
	var c := _prof_center(y)
	return global_transform * Vector3(c.x, y, c.y)


func radius_at(y: float) -> float:
	return _radius_at(y)


func _radius_at(y: float) -> float:
	return lerpf(radius_base, radius_top, clampf((y - Y0) / (Y1 - Y0), -0.6, 1.6))


## Signed distance from the intact trunk (negative inside): the skeleton's tube.
func _trunk_sdf(p: Vector3) -> float:
	if _skel == null:
		var c0 := center0 + lean * p.y
		return Vector2(p.x - c0.x, p.z - c0.y).length() - _radius_at(p.y)
	return _skel.sdf(p / _scale, p.y / _scale) * _scale


## Bark coordinates of Surface-Nets vertices (worker thread): sdf_window.gd bark_attrs (the band is
## a window whose frame is the tree frame).
func _bark_attrs(res: Array, g: PackedFloat32Array = PackedFloat32Array()) -> Array:
	return _view(g).bark_attrs(res, g)


const SdfWindow := preload("res://scripts/felling/sdf_window.gd")


## The band grid g seen as an SDF window (sdf_window.gd), for its shared carving and meshing.
func _view(g: PackedFloat32Array) -> RefCounted:
	var w: RefCounted = SdfWindow.view(g, Vector3i(_nx, _ny, _nz), _origin, VOXEL, _skel, _scale)
	w.torn = _torn_h
	return w


func _make_wood_material(bark_src: ShaderMaterial) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = WOOD_SHADER_HIGH if high_quality else WOOD_SHADER
	var cols: Array = WOOD_COLORS.get(species, WOOD_COLORS["beech"])
	m.set_shader_parameter("sap_color", cols[0])
	m.set_shader_parameter("heart_color", cols[1])
	m.set_shader_parameter("late_color", cols[2])
	m.set_shader_parameter("inner_bark_color", INNER_BARK.get(species, INNER_BARK["beech"]))
	m.set_shader_parameter("lean", lean)
	m.set_shader_parameter("center0", center0)
	m.set_shader_parameter("radius_base", radius_base)
	m.set_shader_parameter("radius_top", radius_top)
	m.set_shader_parameter("band_y0", Y0)
	m.set_shader_parameter("band_y1", Y1)
	if _skel != null:
		# the tube's surface radius R(s, θ) = r_nom · flare (tree_skeleton.gd radius())
		m.set_shader_parameter("use_attrs", 1.0)
		m.set_shader_parameter("flare_a", Vector4(_skel.amp, _skel.lobes, _skel.phase, _skel.decay))
		m.set_shader_parameter("flare_b", Vector4(_skel.k2, _skel.ph2, _skel.ell_end, _skel.under))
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
		# the same bark look as the forest tree (bark_map.gdshaderinc)
		for pair: Array in [["moss_amount", "moss_amount"], ["moss_color", "moss_color"], ["normal_strength", "normal_strength"],
				["bark_tile", "bark_tile"], ["single_below", "single_below"]]:
			var v: Variant = bark_src.get_shader_parameter(pair[0])
			if v != null:
				m.set_shader_parameter(pair[1], v)
	return m


# --- SDF grid (in a thread) -------------------------------------------------------

## Every chunk origin of the grid.
func _all_chunks() -> Array[Vector3i]:
	var all: Array[Vector3i] = []
	for cz in range(0, _nz - 1, CHUNK):
		for cy in range(0, _ny - 1, CHUNK):
			for cx in range(0, _nx - 1, CHUNK):
				all.append(Vector3i(cx, cy, cz))
	return all


## The SDF grid of the intact trunk: the skeleton's tube (thread).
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
	if _skel == null:
		var k0 := 0
		for z in _nz:
			for y in _ny:
				for x in _nx:
					g[k0] = _trunk_sdf(_origin + Vector3(x, y, z) * VOXEL)
					k0 += 1
		_sdf = g
		_sdf0 = g
		return
	# per row: the tube frame at that height and the tube's radius by angle (ANG samples of the
	# exact ring polygons); per voxel: the angle around the row's pith and a table lookup.
	# The trunk is nearly straight here: the row's s holds for the whole row (as the old
	# horizontal profile did); the table is ~0.1 mm from the exact chords.
	const ANG := 128
	var inv := 1.0 / _scale
	var rows: Array = []
	for y in _ny:
		var sy: float = _skel.s_at_height((_origin.y + y * VOXEL) * inv)
		var tab := PackedFloat32Array()
		tab.resize(ANG + 1)
		for a in ANG + 1:
			tab[a] = _skel.poly_radius(sy, TAU * a / ANG - PI) * _scale
		rows.append([_skel.frame(sy), tab])
	var k_ang := ANG / TAU
	for z in _nz:
		var pz := _origin.z + z * VOXEL
		for y in _ny:
			var row: Array = rows[y]
			var fr: Array = row[0]
			var tab: PackedFloat32Array = row[1]
			var c: Vector3 = (fr[0] as Vector3) * _scale
			var n: Vector3 = fr[2]
			var b: Vector3 = fr[3]
			var py := _origin.y + y * VOXEL
			var k := (z * _ny + y) * _nx
			for x in _nx:
				var d := Vector3(_origin.x + x * VOXEL, py, pz) - c
				var qx := d.dot(n)
				var qz := d.dot(b)
				var fa := (atan2(qz, qx) + PI) * k_ang
				var ia := mini(int(fa), ANG - 1)
				g[k + x] = sqrt(qx * qx + qz * qz) - lerpf(tab[ia], tab[ia + 1], fa - ia)
	_sdf = g
	_sdf0 = g


# --- Band worker (band_cache.gd) ------------------------------------------------------
# Profile, grid size and band meshes depend only on the model file and the scale, not on
# where the tree stands: band_cache.gd keeps one band per (file, scale) pair and uses a bare
# FellingTree (never added to the scene) as the worker that builds it in a thread. Trees share
# the grid and the meshes; every hit works on a copy of the grid (packed arrays are shared,
# never copied on write: see _job) and
# replaces the meshes it touches with the tree's own (meshes are never written in place), so
# trees never affect each other and the cache can drop an entry at any time.

## Tree scales are rounded to this step (forest_scatter.gd), so few pairs exist.
const SCALE_STEP := 0.05


static func band_key(file: String, scale: float) -> String:
	return BandCache.key(file, scale)


var _bake_task := -1
var _bake_meshes := {}


## Main thread: starts building the band of (file, scale) in a worker thread.
## This object is only a worker: it is never added to the scene.
func bake_start(file: String, mesh: ArrayMesh, scale: float) -> void:
	_scale = scale
	_model_cache(file, mesh)
	_load_skeleton(file)
	_measure_trunk()
	_bake_task = WorkerThreadPool.add_task(_bake_work)


func _bake_work() -> void:
	_make_grid()
	_bake_meshes = _mesh_chunks(_sdf, _all_chunks())


func bake_done() -> bool:
	return _bake_task >= 0 and WorkerThreadPool.is_task_completed(_bake_task)


func bake_wait() -> void:
	if _bake_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_bake_task)


## Main thread, after bake_done(): the band, with the chunk meshes still as raw arrays
## ("raw": [[chunk, arrays], ...]) for the cache to turn into meshes a few per frame.
func bake_result() -> Dictionary:
	WorkerThreadPool.wait_for_task_completion(_bake_task)
	var raw: Array = []
	for c: Vector3i in _bake_meshes:
		var res: Array = _bake_meshes[c]
		if not res.is_empty():
			raw.append([c, res])
	_bake_meshes = {}
	return {"radius_base": radius_base, "radius_top": radius_top, "lean": lean, "center0": center0,
		"nx": _nx, "ny": _ny, "nz": _nz, "origin": _origin, "sdf": _sdf, "raw": raw}


## Activation with a prepared band: measurements, material and the shared meshes.
func _use_band(b: Dictionary, bark: ShaderMaterial) -> void:
	radius_base = b["radius_base"]
	radius_top = b["radius_top"]
	lean = b["lean"]
	center0 = b["center0"]
	_nx = b["nx"]
	_ny = b["ny"]
	_nz = b["nz"]
	_origin = b["origin"]
	# shared, read only: every hit works on its own copy (_job)
	_sdf = b["sdf"]
	_sdf0 = _sdf
	_wood_mat = _make_wood_material(bark)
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


static func array_mesh(res: Array) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = res[0]
	arrays[Mesh.ARRAY_NORMAL] = res[1]
	arrays[Mesh.ARRAY_INDEX] = res[2]
	if res.size() >= 7:
		# bark coordinates of the tube (_bark_attrs)
		arrays[Mesh.ARRAY_TEX_UV] = res[3]
		arrays[Mesh.ARRAY_TEX_UV2] = res[4]
		arrays[Mesh.ARRAY_TANGENT] = res[5]
		arrays[Mesh.ARRAY_COLOR] = res[6]
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return am


func _mesh_chunks(g: PackedFloat32Array, list: Array[Vector3i]) -> Dictionary:
	return _view(g).mesh_chunks(g, list)


func _apply_meshes(meshes: Dictionary) -> void:
	var t0 := Time.get_ticks_usec()
	for c: Vector3i in meshes:
		var res: Array = meshes[c]
		var mi: MeshInstance3D = _chunks.get(c)
		if res.is_empty():
			if mi != null:
				mi.mesh = null
			continue
		var am := array_mesh(res)
		if mi == null:
			mi = MeshInstance3D.new()
			mi.material_override = _wood_mat
			_band.add_child(mi)
			_chunks[c] = mi
		mi.mesh = am
	main_us_max = maxi(main_us_max, Time.get_ticks_usec() - t0)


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
		# from now on the tree has its own grid (each hit copies it in _job): the cache may drop it
		_release_band()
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
	# a copy: packed arrays are shared by reference (no copy on write). The cached grid shared
	# by the other trees of this model stays intact, and the main thread keeps reading the old
	# grid (_sample) until _job_done swaps it in. ~1 MB, a millisecond.
	var g := _sdf.duplicate()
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
	_apply_meshes(meshes)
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
	# no two strokes are the same: the blade lands a few degrees off each time, so overlapping
	# bites leave facets and small steps (as on a real stump), not one perfect plane
	var hseed := hash(Vector3i(roundi(p0.x * 1000.0), roundi(p0.y * 1000.0), roundi(p0.z * 1000.0)))
	var j1 := (float(hseed & 1023) / 1023.0 - 0.5) * 0.14 # radians, ±4°
	var j2 := (float((hseed >> 10) & 1023) / 1023.0 - 0.5) * 0.10
	t = t.rotated(e, j1).normalized()
	e = e.rotated(t, j2).normalized()
	var n := t.cross(e).normalized() # blade normal
	if n.y < 0.0:
		n = -n
	var side := 1.0 if float(w["tilt"]) < 15.0 else -1.0 # which side the chip flies off
	var nseed := float(hseed % 997)
	var bite: float = BITE.get(species, 1.0)
	var sweet := 1.15 if power > 0.72 and power < 0.95 else 1.0
	var j3 := float((hseed >> 20) & 1023) / 1023.0 - 0.5
	var depth := lerpf(0.022, 0.07, pow(clampf(power, 0.0, 1.0), 0.8)) * bite * sweet * (1.0 + j3 * 0.24)
	w["depth"] = depth
	var BETA := 0.6 + (float(hseed % 509) / 509.0 - 0.5) * 0.3 # ~26-43°: chip cheek
	var half_w := 0.065 # half of the blade edge
	const EDGE_R := 0.15 # the blade's edge is curved: each bite is a scallop, ridges between bites
	p0 += e * (float(hseed % 211) / 211.0 - 0.5) * 0.016
	# the explicit blade frame (FELL mode: today's vectors); the chip flies off on the +n side
	return _view(g).carve(g, {"p": p0, "t": t, "e": e, "n": n * side, "depth": depth, "beta": BETA,
		"half_w": half_w, "edge_r": EDGE_R, "nseed": nseed})


## Trilinear sample of a grid like _sdf (thread-safe; outside: far = +1).
func _sample_grid(g: PackedFloat32Array, p: Vector3) -> float:
	var f := (p - _origin) / VOXEL
	if f.x < 0.0 or f.y < 0.0 or f.z < 0.0 or f.x >= _nx - 1 or f.y >= _ny - 1 or f.z >= _nz - 1:
		return 1.0
	var ix := int(f.x)
	var iy := int(f.y)
	var iz := int(f.z)
	var tx := f.x - ix
	var ty := f.y - iy
	var tz := f.z - iz
	var sy := _nx
	var sz := _nx * _ny
	var i := ix + iy * sy + iz * sz
	var c00 := lerpf(g[i], g[i + 1], tx)
	var c10 := lerpf(g[i + sy], g[i + sy + 1], tx)
	var c01 := lerpf(g[i + sz], g[i + sz + 1], tx)
	var c11 := lerpf(g[i + sy + sz], g[i + sy + sz + 1], tx)
	return lerpf(lerpf(c00, c10, ty), lerpf(c01, c11, ty), tz)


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
	WorkerThreadPool.add_task(_split_job.bind(_sdf, split_y, pts, hinge3, dir))
	fall_estimate = _estimate_fall_time(tree_height - split_y)
	_fell_msec = Time.get_ticks_msec()
	fell.emit(report)


## The fall of _predict_landing_time on a flat ground, without branches: the same lever
## and inertia, so it is close to the real one (the branches only slow it a little).
func _estimate_fall_time(length: float) -> float:
	var lever := length * 0.38
	var inertia := lever * lever + length * length / 12.0
	var th := 0.015
	var om := 0.02
	var t := 0.0
	while th < 1.5 and t < 20.0:
		var acc := 9.81 * 1.3 * lever * sin(th) / inertia
		om += (acc - 0.6 * exp(-th * 6.0) * om) * TRAJ_DT
		th += om * TRAJ_DT
		t += TRAJ_DT
	return t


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
func _split_job(g: PackedFloat32Array, split_y: float, _held_pts: Array, hinge3: Vector3, fall2: Vector2 = Vector2.RIGHT) -> void:
	var stem := g.duplicate()
	var stump := g.duplicate()
	var rng := RandomNumberGenerator.new()
	rng.seed = tree_index * 7919 + hits
	var y_from := int((CUT_MIN - 0.15 - _origin.y) / VOXEL)
	var y_to := int((CUT_MAX + 0.15 - _origin.y) / VOXEL)
	var ncol := _nx * _nz
	var col_lo := PackedInt32Array()
	var col_hi := PackedInt32Array()
	col_lo.resize(ncol)
	col_hi.resize(ncol)
	var inside := PackedByteArray()
	inside.resize(ncol)
	var hinge2 := Vector2(hinge3.x, hinge3.z)
	var notch_floors: Array[float] = []
	var back_floors: Array[float] = []
	var amin := 1e9
	var amax := -1e9
	var g0 := _sdf0
	var has_g0 := g0.size() == g.size()
	# pass 1: for each vertical fibre, the cut gap (lo..hi) if any, and which side it is on
	for z in _nz:
		for x in _nx:
			var lo := -1
			var hi := -1
			var wood := false
			for y in range(maxi(y_from, 0), mini(y_to, _ny)):
				var k := x + y * _nx + z * _nx * _ny
				# the intact trunk: the band grid before any stroke (the same tube, far cheaper than
				# asking the skeleton for each voxel); the skeleton only if it is not there
				var in_trunk := g0[k] < -0.004 if has_g0 else _trunk_sdf(_origin + Vector3(x, y, z) * VOXEL) < -0.004
				if in_trunk:
					wood = true
					if g[k] > 0.0:
						if lo < 0:
							lo = y
						hi = y
			var c := x + z * _nx
			col_lo[c] = lo
			col_hi[c] = hi
			inside[c] = 1 if wood else 0
			if not wood:
				continue
			var a := (Vector2(_origin.x + x * VOXEL, _origin.z + z * VOXEL) - hinge2).dot(fall2)
			if lo >= 0:
				# the floor of the cut on this fibre: notch side (where it falls) or back cut
				if a > 0.0:
					notch_floors.append(_origin.y + lo * VOXEL)
				else:
					back_floors.append(_origin.y + lo * VOXEL)
			else:
				amin = minf(amin, a)
				amax = maxf(amax, a)
	var y_notch := _median(notch_floors, split_y)
	var y_back := _median(back_floors, split_y)
	var step_a := amin + 0.4 * (amax - amin)
	var pith := _prof_center(split_y)
	# the torn fibres: their tear height, for the shading (_bark_attrs reads it while meshing)
	_torn_h = PackedFloat32Array()
	_torn_h.resize(ncol)
	_torn_h.fill(-1e9)
	for z in _nz:
		for x in _nx:
			var c := x + z * _nx
			var lo := col_lo[c]
			if lo >= 0 or inside[c] == 0:
				# a fibre that was cut through (or outside the trunk): split along the cut gap
				for y in _ny:
					var k := x + y * _nx + z * _nx * _ny
					var to_stem: bool
					if lo < 0:
						to_stem = y > int((split_y - _origin.y) / VOXEL)
					else:
						to_stem = y > col_hi[c] or (y > lo and (_origin.y + y * VOXEL) > split_y)
					if to_stem:
						stump[k] = maxf(stump[k], VOXEL * 0.5)
					else:
						stem[k] = maxf(stem[k], VOXEL * 0.5)
				continue
			# an intact fibre of the hinge: it tears. Two levels (the back cut, the notch floor)
			# with a torn wall between them, and slabs along the growth rings sticking out
			var px := _origin.x + x * VOXEL
			var pz := _origin.z + z * VOXEL
			var a := (Vector2(px, pz) - hinge2).dot(fall2)
			var back_side := a < step_a
			var h := y_back if back_side else y_notch
			var d2 := Vector2(px, pz) - pith
			var r := d2.length()
			var tang := atan2(d2.y, d2.x) * r
			var key := hash(Vector3i(floori(r / 0.012), floori(tang / 0.05), tree_index))
			var rnd := float(key & 1023) / 1023.0
			if rnd < 0.3 and _trunk_sdf(Vector3(px, split_y, pz)) < -0.024:
				var length := 0.03 + 0.09 * float((key >> 10) & 1023) / 1023.0
				var dd := absf(fposmod(tang / 0.05, 1.0) - 0.5) * 2.0
				var taper := pow(maxf(0.0, 1.0 - dd), 1.5)
				# the back side keeps its slabs on the stump (up), the notch side on the trunk (down)
				h += length * taper * (1.0 if back_side else -1.0)
			h += rng.randf_range(-0.004, 0.004)
			_torn_h[c] = h
			for y in _ny:
				var k := x + y * _nx + z * _nx * _ny
				var py := _origin.y + y * VOXEL
				stump[k] = maxf(stump[k], clampf(py - h, -2.0 * VOXEL, 2.0 * VOXEL))
				stem[k] = maxf(stem[k], clampf(h - py, -2.0 * VOXEL, 2.0 * VOXEL))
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
	var needles := _needle_spots(rng)
	_torn_h = PackedFloat32Array()
	var chips := _chip_spots(stump, rng)
	_split_done.call_deferred(m_stem, m_stump, hinge3, loose, chips, needles, stem)


var _torn_h := PackedFloat32Array() ## split job only: tear height per fibre (-1e9 = not torn)


static func _median(v: Array[float], fallback: float) -> float:
	if v.is_empty():
		return fallback
	var c := v.duplicate()
	c.sort()
	return c[c.size() / 2]


# --- Chips left on the stump and around it ---------------------------------------------------
# A real felled stump is covered in chips and shavings from the bites, more on the ground around
# it. One MultiMesh per stump (one draw call, no shadows); how many by quality (forest.gd).

static var debris_count := 25 ## chips on the stump top; about twice as many on the ground
static var litter_cap := 120 ## chips left on the ground by the strokes, per tree
static var needle_count := 30 ## thin torn fibres sticking out of the hinge (0 on Low)
var _litter: MultiMeshInstance3D = null
var _litter_next := 0


## Each stroke leaves a few chips on the ground, thrown back toward the one chopping (the
## flying ones are particles: these stay). When the cap is reached the oldest are reused.
func add_litter(point: Vector3, swing: Vector3, power: float) -> void:
	if litter_cap <= 0:
		return
	if _litter == null:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		var mat := StandardMaterial3D.new()
		mat.vertex_color_use_as_albedo = true
		mat.vertex_color_is_srgb = true
		mat.roughness = 0.85
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		var mesh := _chip_shape().duplicate() as ArrayMesh
		mesh.surface_set_material(0, mat)
		mm.mesh = mesh
		mm.instance_count = litter_cap
		mm.visible_instance_count = 0
		_litter = MultiMeshInstance3D.new()
		_litter.name = "Litter"
		_litter.multimesh = mm
		_litter.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_litter.visibility_range_end = 30.0
		add_child(_litter)
	var mm := _litter.multimesh
	var cols: Array = WOOD_COLORS.get(species, WOOD_COLORS["beech"])
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(hits, tree_index, _litter_next))
	var back := Vector3(-swing.x, 0.0, -swing.z).normalized()
	var inv := global_transform.affine_inverse()
	# the first bites go through the bark: more bark-coloured chips
	var in_bark := _litter_next < 12
	for i in 3 + int(power * 3.0):
		var dir := back.rotated(Vector3.UP, rng.randf_range(-1.1, 1.1))
		var wp := point + dir * rng.randf_range(0.4, 2.5)
		wp.y = _ground(wp) + 0.004
		var k := _litter_next % litter_cap
		mm.set_instance_transform(k, _chip_xf(inv * wp, Vector3.UP, rng))
		var c := _chip_color(cols, rng)
		if in_bark and rng.randf() < 0.55:
			c = Color(0.25, 0.2, 0.16).lerp(Color(0.38, 0.32, 0.26), rng.randf())
		mm.set_instance_color(k, c)
		_litter_next += 1
	mm.visible_instance_count = mini(_litter_next, litter_cap)


## Worker: spots on the stump's top surface, [position, normal] in the tree frame: from above,
## straight down to the first wood of the grid.
func _chip_spots(g: PackedFloat32Array, rng: RandomNumberGenerator) -> Array:
	var out: Array = []
	var r := radius_base * 0.95
	var c := _prof_center(Y0 + 0.5)
	var tries := debris_count * 3
	for i in tries:
		if out.size() >= debris_count:
			break
		var a := rng.randf() * TAU
		var d := sqrt(rng.randf()) * r
		var x := c.x + cos(a) * d
		var z := c.y + sin(a) * d
		var y := _origin.y + (_ny - 2) * VOXEL
		var hit := false
		while y > _origin.y + VOXEL:
			if _sample_grid(g, Vector3(x, y, z)) < 0.0:
				hit = true
				break
			y -= VOXEL * 0.5
		if not hit:
			continue
		var p := Vector3(x, y + VOXEL * 0.5, z)
		var h := VOXEL * 0.7
		var nrm := Vector3(_sample_grid(g, p + Vector3(h, 0, 0)) - _sample_grid(g, p - Vector3(h, 0, 0)),
			_sample_grid(g, p + Vector3(0, h, 0)) - _sample_grid(g, p - Vector3(0, h, 0)),
			_sample_grid(g, p + Vector3(0, 0, h)) - _sample_grid(g, p - Vector3(0, 0, h)))
		if nrm.length() < 1e-5 or nrm.normalized().y < 0.35:
			continue # too steep: a chip would not stay there
		out.append([p, nrm.normalized()])
	return out


## Worker (split): thin torn fibres on the hinge, [position, up, on the stump?] in the tree frame.
## The 12 mm grid cannot hold fibres a few mm thick: these needles give that scale.
func _needle_spots(rng: RandomNumberGenerator) -> Array:
	var out: Array = []
	if needle_count <= 0 or _torn_h.is_empty():
		return out
	var cols: Array[int] = []
	for c in _torn_h.size():
		if _torn_h[c] > -1e8:
			cols.append(c)
	if cols.is_empty():
		return out
	for i in needle_count:
		var c: int = cols[rng.randi() % cols.size()]
		var x := c % _nx
		var z := c / _nx
		var p := Vector3(_origin.x + (x + rng.randf_range(-0.5, 0.5)) * VOXEL, _torn_h[c], _origin.z + (z + rng.randf_range(-0.5, 0.5)) * VOXEL)
		var up := Vector3(rng.randf_range(-0.35, 0.35), 1.0, rng.randf_range(-0.35, 0.35)).normalized()
		out.append([p, up, rng.randf() < 0.5])
	return out


## The needles: two MultiMeshes, on the stump (pointing up) and on the trunk's butt (down).
func _add_needles(spots: Array, hinge3: Vector3) -> void:
	if spots.is_empty():
		return
	var cols: Array = WOOD_COLORS.get(species, WOOD_COLORS["beech"])
	var tint: Color = (cols[0] as Color).lightened(0.08)
	for on_stump: bool in [true, false]:
		var list: Array = spots.filter(func(sp: Array) -> bool: return sp[2] == on_stump)
		if list.is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		var mat := StandardMaterial3D.new()
		mat.albedo_color = tint
		mat.roughness = 0.9
		var mesh := _needle_shape().duplicate() as ArrayMesh
		mesh.surface_set_material(0, mat)
		mm.mesh = mesh
		mm.instance_count = list.size()
		var rng := RandomNumberGenerator.new()
		rng.seed = tree_index * 13 + (1 if on_stump else 2)
		for k in list.size():
			var p: Vector3 = list[k][0]
			var up: Vector3 = list[k][1] if on_stump else -(list[k][1] as Vector3)
			var ref := Vector3.FORWARD if absf(up.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT
			var x := up.cross(ref).normalized()
			var len := rng.randf_range(0.6, 1.6)
			# 40 % of the length buried in the wood
			var origin := p - up * 0.04 * len * 0.4 - (Vector3.ZERO if on_stump else hinge3)
			mm.set_instance_transform(k, Transform3D(Basis(x, up, x.cross(up)).scaled_local(Vector3(1.0, len, 1.0)), origin))
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Fibres"
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_end = 15.0
		(_stump if on_stump else _stem).add_child(mmi)


## A torn fibre: a thin tapered spike, 4 cm (scaled per instance).
static var _needle_mesh: ArrayMesh = null


static func _needle_shape() -> ArrayMesh:
	if _needle_mesh != null:
		return _needle_mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var base: Array[Vector3] = [Vector3(0.0015, 0.0, 0.0), Vector3(-0.001, 0.0, 0.0012), Vector3(-0.001, 0.0, -0.0013)]
	var tip := Vector3(0.0002, 0.04, 0.0)
	for i in 3:
		st.add_vertex(base[i])
		st.add_vertex(tip)
		st.add_vertex(base[(i + 1) % 3])
	st.generate_normals()
	_needle_mesh = st.commit()
	return _needle_mesh


## The shape of a chip: a flat irregular flake, longer along the grain, a little bent
## (built once, shared by every stump).
static var _chip_mesh: ArrayMesh = null


static func _chip_shape() -> ArrayMesh:
	if _chip_mesh != null:
		return _chip_mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 7
	var outline: Array[Vector3] = []
	for i in n:
		var a := TAU * i / n
		var rr := 1.0 + 0.25 * sin(a * 3.0 + 1.0)
		var x := cos(a) * 0.018 * rr
		var z := sin(a) * 0.009 * rr
		outline.append(Vector3(x, 0.004 * x * x / 0.0003, z)) # bent along its length
	var top := Vector3(0.0, 0.0025, 0.0)
	var bottom := Vector3(0.0, -0.0005, 0.0)
	for i in n:
		var a := outline[i]
		var b := outline[(i + 1) % n]
		st.set_normal(Vector3.UP)
		st.add_vertex(top)
		st.add_vertex(b)
		st.add_vertex(a)
		st.set_normal(Vector3.DOWN)
		st.add_vertex(bottom)
		st.add_vertex(a)
		st.add_vertex(b)
	st.generate_normals()
	_chip_mesh = st.commit()
	return _chip_mesh


## Main thread: the chips as one MultiMesh under the stump, on its top and on the ground.
func _add_debris(spots: Array) -> void:
	var ground_n := debris_count * 2
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 0.85
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var mesh := _chip_shape().duplicate() as ArrayMesh
	mesh.surface_set_material(0, mat)
	mm.mesh = mesh
	mm.instance_count = spots.size() + ground_n
	var cols: Array = WOOD_COLORS.get(species, WOOD_COLORS["beech"])
	var rng := RandomNumberGenerator.new()
	rng.seed = tree_index * 31 + 7
	var inv := global_transform.affine_inverse()
	var k := 0
	for sp: Array in spots:
		mm.set_instance_transform(k, _chip_xf(sp[0], sp[1], rng, 0.6))
		mm.set_instance_color(k, _chip_color(cols, rng))
		k += 1
	for i in ground_n:
		# around the base, out to ~1.2 m
		var a := rng.randf() * TAU
		var d := radius_base + 0.05 + pow(rng.randf(), 1.6) * 1.1
		var lp := Vector3(cos(a) * d, 0.0, sin(a) * d)
		var wp := global_transform * lp
		wp.y = _ground(wp) + 0.004
		mm.set_instance_transform(k, _chip_xf(inv * wp, Vector3.UP, rng))
		mm.set_instance_color(k, _chip_color(cols, rng).darkened(rng.randf_range(0.0, 0.2)))
		k += 1
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Chips"
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if high_quality else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = 30.0
	_stump.add_child(mmi)


func _chip_xf(p: Vector3, nrm: Vector3, rng: RandomNumberGenerator, size := 1.0) -> Transform3D:
	var up := nrm.normalized()
	var ref := Vector3.FORWARD if absf(up.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT
	var x := up.cross(ref).normalized().rotated(up, rng.randf() * TAU)
	var b := Basis(x, up, x.cross(up)).rotated(x, rng.randf_range(-0.26, 0.26))
	var sc := rng.randf_range(0.6, 1.8) * size
	return Transform3D(b.scaled_local(Vector3(sc, 1.0, sc * rng.randf_range(0.6, 1.3))), p + up * 0.002)


## Fresh wood, a few with bark (the first bites go through it).
func _chip_color(cols: Array, rng: RandomNumberGenerator) -> Color:
	if rng.randf() < 0.15:
		return Color(0.25, 0.2, 0.16).lerp(Color(0.38, 0.32, 0.26), rng.randf())
	var c: Color = (cols[0] as Color).lerp(cols[2], rng.randf() * 0.6)
	return c.darkened(rng.randf_range(0.05, 0.3))


## Keeps only the wood connected to the bottom (stump) or the top (trunk) of the grid
## (sdf_window.gd keep_connected); returns a few points of the removed pieces (for the chips).
func _keep_connected(g: PackedFloat32Array, from_top: bool) -> PackedVector3Array:
	return _view(g).keep_connected(g, from_top)


func _split_done(m_stem: Dictionary, m_stump: Dictionary, hinge3: Vector3, loose: PackedVector3Array, chips: Array = [], needles: Array = [], stem_grid := PackedFloat32Array()) -> void:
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
	_add_debris(chips)
	# the trunk rotates around the hinge
	_stem = Node3D.new()
	_stem.name = "Trunk"
	_stem.position = hinge3
	_hinge3 = hinge3
	_stem_grid = stem_grid
	add_child(_stem)
	_add_meshes(_stem, m_stem, -hinge3)
	remove_child(_model)
	_stem.add_child(_model)
	_model.position = -hinge3
	_add_needles(needles, hinge3)
	# collision of the stump
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = radius_base
	cyl.height = maxf(hinge3.y, 0.3)
	cs.shape = cyl
	var pith := _prof_center(cyl.height * 0.5)
	cs.position = Vector3(pith.x, cyl.height * 0.5, pith.y)
	body.add_child(cs)
	_stump.add_child(body)
	# dynamics: centre of mass at ~38% of the height above the hinge
	var length := tree_height - hinge3.y
	_lever = length * 0.38
	_inertia = _lever * _lever + length * length / 12.0
	_theta = 0.015
	_omega = 0.02
	_plan_fall(hinge3)
	_bounced = false
	set_process(true)
	var t_land := _predict_landing_time()
	print("FELL: %s, split %d ms, fall %.2f s (estimated %.2f)" % [species, Time.get_ticks_msec() - _fell_msec,
		t_land, fall_estimate])
	fall_started.emit(t_land)


func _add_meshes(parent: Node3D, meshes: Dictionary, offset: Vector3) -> void:
	for c: Vector3i in meshes:
		var res: Array = meshes[c]
		if res.is_empty():
			continue
		var mi := MeshInstance3D.new()
		mi.mesh = array_mesh(res)
		mi.position = offset
		mi.material_override = _wood_mat
		parent.add_child(mi)


# --- The fall on the branches ---------------------------------------------------------------
# Before the trunk moves, the fall is planned on the skeleton (.skel): rotating the tree around
# the hinge in small steps, the angle at which each thick branch (limb) touches the ground, and
# the angle at which the trunk itself does. A limb that touches first must carry the falling
# tree: it breaks if the bending stress at its base passes the strength of green wood. The
# stress grows with the tree's weight and the lever (how far from its base it touches), and falls
# with the cube of its radius: a big tree breaks thin branches, a thick oak limb can hold a
# trunk up. Broken limbs (with their twigs and leaves) disappear from the crown, become pieces
# on the ground and crack; the first limb that holds, or the trunk, is where the tree comes to rest.

## Green wood density (kg/m3): heavier than seasoned (LogFactory.SPECIES), full of water.
const GREEN_DENSITY := {"beech": 980.0, "oak": 1010.0, "birch": 880.0, "spruce": 720.0}
const WOOD_STRENGTH := 4.0e7 ## Pa, bending strength of green wood (a cozy round number)
const IMPACT_FACTOR := 4.0 ## the falling tree hits: a few times its weight
const LOAD_SHARE := 0.3 ## the part of the weight one branch takes

var mass_kg := 1000.0 ## the felled trunk (main chain), for the effects
var _breaks: Array = [] ## [theta, chain index, world contact point, radius] in order, still to happen
var _hidden := PackedInt32Array() ## owner limb ids hidden (broken)
var _custom := Color() ## the instance data of the model (wind phase, shake)
var _shake := 0.0


func _plan_fall(hinge: Vector3) -> void:
	_breaks.clear()
	_theta_land = 1.6
	mass_kg = _trunk_mass(hinge.y)
	if _skel == null:
		return
	var chains: Array = _skel.header.get("chains", [])
	var secs: PackedFloat32Array = _skel.sections
	var to_world := global_transform
	# trunk: the main chain's rings above the hinge
	var trunk_pts: Array[Vector3] = []
	for i in _skel.rs.size():
		var sv: float = _skel.rs[i]
		var c: Vector3 = _skel.rc[i] * _scale
		if c.y > hinge.y + 1.0:
			trunk_pts.append(c - hinge)
	var limbs: Array = [] # [chain, points (relative to hinge), base radius]
	for ci in chains.size():
		var ch: Dictionary = chains[ci]
		var lid := int(ch["limb"])
		if lid <= 0 or lid >= 255:
			continue
		var pts: Array[Vector3] = []
		var off := int(ch["sec_off"])
		for k in int(ch["sec_count"]):
			var o := (off + k) * TreeSkeleton.SECTION_FLOATS
			if secs[o] < float(ch["s_emerge"]):
				continue
			pts.append(Vector3(secs[o + 1], secs[o + 2], secs[o + 3]) * _scale - hinge)
		if not pts.is_empty():
			limbs.append([ci, pts, float(ch["root_r"]) * _scale])
	# rotate in steps: who touches first
	var contact := {} # limb index in `limbs` -> [theta, point relative to hinge]
	var th := 0.03
	var trunk_land := 1.6
	while th < 1.62:
		var bas := Basis(_fall_axis, th)
		for li in limbs.size():
			if contact.has(li):
				continue
			for p: Vector3 in limbs[li][1]:
				var q := hinge + bas * p
				var wl := to_world * q
				if wl.y < _ground(wl) + 0.05:
					contact[li] = [th, p]
					break
		for p in trunk_pts:
			var wl := to_world * (hinge + bas * p)
			if wl.y < _ground(wl) + radius_top * 0.6:
				trunk_land = th
				break
		if trunk_land < 1.6:
			break
		th += 0.01
	# in order of contact: each one breaks or holds
	var order: Array = contact.keys()
	order.sort_custom(func(a: int, b: int) -> bool: return contact[a][0] < contact[b][0])
	_theta_land = trunk_land
	for li: int in order:
		var tc: float = contact[li][0]
		if tc >= _theta_land:
			break
		var lb: Array = limbs[li]
		var r: float = lb[2]
		var base: Vector3 = lb[1][0]
		var arm := maxf((contact[li][1] as Vector3).distance_to(base), 0.3)
		var stress := IMPACT_FACTOR * LOAD_SHARE * mass_kg * 9.81 * arm / (PI * r * r * r / 4.0)
		var wpt := to_world * (hinge + Basis(_fall_axis, tc) * (contact[li][1] as Vector3))
		if stress > WOOD_STRENGTH:
			_breaks.append([tc, int(lb[0]), wpt, r])
		else:
			_theta_land = tc # it holds: the trunk rests on it
			break


## Mass of the trunk above the cut (main chain volume x green density).
func _trunk_mass(cut_y: float) -> float:
	var rho: float = GREEN_DENSITY.get(species, 950.0)
	if _skel == null:
		return PI * radius_base * radius_base * tree_height * 0.4 * rho
	var v := 0.0
	for i in range(1, _skel.rs.size()):
		var y: float = (_skel.rc[i] as Vector3).y * _scale
		if y < cut_y:
			continue
		var ds: float = (_skel.rs[i] - _skel.rs[i - 1]) * _scale
		var r: float = (_skel.rr[i] + _skel.rr[i - 1]) * 0.5 * _scale
		v += PI * r * r * ds
	return v * rho


## The fall until the first impact, integrated ahead in small fixed steps (the crown weighs at
## the top: g x 1.3; the hinge brakes a little at the start; each breaking branch takes some
## speed). _process then plays this trajectory back by the real clock, so the impact comes
## exactly when announced (fall_started) whatever the frame rate or a hitch. Returns the seconds to the impact.
const TRAJ_DT := 1.0 / 240.0
var _traj := PackedFloat32Array() ## theta every TRAJ_DT
var _traj_omega_end := 0.0
var _fall_t := 0.0
var _fall_t0 := 0


func _predict_landing_time() -> float:
	var th := _theta
	var om := _omega
	var t := 0.0
	var bi := 0
	_traj = PackedFloat32Array([th])
	while th < _theta_land and t < 20.0:
		var acc := 9.81 * 1.3 * _lever * sin(th) / _inertia
		om += (acc - 0.6 * exp(-th * 6.0) * om) * TRAJ_DT
		th = minf(th + om * TRAJ_DT, _theta_land)
		while bi < _breaks.size() and th >= float(_breaks[bi][0]):
			om *= _break_loss(float(_breaks[bi][3]))
			bi += 1
		t += TRAJ_DT
		_traj.append(th)
	_traj_omega_end = om
	_fall_t = 0.0
	_fall_t0 = Time.get_ticks_usec()
	return t


## A breaking branch takes a little of the fall's speed (more if thick).
func _break_loss(r: float) -> float:
	return 1.0 - clampf(r / 0.12, 0.03, 0.2)


## A limb breaks: it and the thick limbs growing on it disappear (twigs and leaves with them),
## pieces of it fall to the ground, and it cracks.
func _break_limb(chain_index: int, wpt: Vector3, r: float) -> void:
	var chains: Array = _skel.header["chains"]
	var todo: Array[int] = [chain_index]
	while not todo.is_empty():
		var ci: int = todo.pop_back()
		var ch: Dictionary = chains[ci]
		var lid := int(ch["limb"])
		if lid > 0 and lid < 255 and not _hidden.has(lid):
			_hidden.append(lid)
		for cj in chains.size():
			if int((chains[cj] as Dictionary)["parent"]) == ci and int((chains[cj] as Dictionary)["limb"]) < 255:
				todo.append(cj)
	var bits := Vector4.ZERO
	for lid in _hidden:
		var comp := lid / 24
		if comp < 4:
			bits[comp] += float(1 << (lid - comp * 24))
	_model.set_instance_shader_parameter("hidden_limbs", bits)
	branch_broke.emit(wpt, r)
	_spawn_limb_pieces(chain_index, r)


## The pieces of a broken limb: sticks along it (at most 3), sized from the skeleton.
func _spawn_limb_pieces(chain_index: int, r: float) -> void:
	var ch: Dictionary = (_skel.header["chains"] as Array)[chain_index]
	var secs: PackedFloat32Array = _skel.sections
	var off := int(ch["sec_off"])
	var n := int(ch["sec_count"])
	var to_stem := _stem.global_transform
	var hinge := _stem.position
	var pts: Array[Vector3] = []
	for k in n:
		var o := (off + k) * TreeSkeleton.SECTION_FLOATS
		pts.append(to_stem * (Vector3(secs[o + 1], secs[o + 2], secs[o + 3]) * _scale - hinge))
	var made := 0
	var k0 := 0
	while k0 < pts.size() - 1 and made < 3:
		var k1 := k0 + 1
		while k1 < pts.size() - 1 and pts[k0].distance_to(pts[k1]) < 1.2:
			k1 += 1
		var o0 := (off + k0) * TreeSkeleton.SECTION_FLOATS
		var rr: float = clampf(secs[o0 + 8] * _scale, 0.015, 0.14)
		_spawn_stick(pts[k0], pts[k1], rr)
		made += 1
		k0 = k1


## One branch piece on the ground: a rigid stick between two points.
func _spawn_stick(a: Vector3, b: Vector3, r: float) -> void:
	_ensure_bark_mat()
	var length := maxf(a.distance_to(b), 0.2)
	var rb := RigidBody3D.new()
	rb.collision_layer = 4
	rb.collision_mask = 1
	rb.mass = clampf(PI * r * r * length * 900.0, 0.5, 60.0)
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r * 0.8
	cm.bottom_radius = r
	cm.height = length
	cm.radial_segments = 7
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
	get_parent().add_child(rb)
	var mid := (a + b) * 0.5
	var y := (b - a).normalized()
	var x := y.cross(Vector3.UP if absf(y.y) < 0.9 else Vector3.RIGHT).normalized()
	rb.global_transform = Transform3D(Basis(x, y, x.cross(y)), mid + Vector3.UP * 0.1)
	rb.linear_velocity = Vector3(randf_range(-0.5, 0.5), randf_range(0.5, 1.5), randf_range(-0.5, 0.5))
	rb.angular_velocity = Vector3(randf_range(-2, 2), randf_range(-2, 2), randf_range(-2, 2))


func _ground(p: Vector3) -> float:
	if terrain != null and "data" in terrain:
		var h: float = terrain.get("data").call("get_height", p)
		if not is_nan(h):
			return h
	return global_position.y


func _process(delta: float) -> void:
	if state == "preparing" and _using_cache:
		_try_band()
	if _stem == null:
		return
	if state == "falling":
		if _impacts == 0 and _traj.size() > 1:
			# before the first impact: the planned trajectory, played back by time
			# by the real clock, as the sound: a hitch (loading, a screenshot) does not shift them
			_fall_t = (Time.get_ticks_usec() - _fall_t0) / 1000000.0
			var f := _fall_t / TRAJ_DT
			var i0 := mini(int(f), _traj.size() - 2)
			_theta = lerpf(_traj[i0], _traj[i0 + 1], clampf(f - i0, 0.0, 1.0))
			_omega = (_traj[i0 + 1] - _traj[i0]) / TRAJ_DT
			if f >= _traj.size() - 1:
				_theta = _theta_land
				_omega = _traj_omega_end
		else:
			# the bounces after the impact: plain dynamics
			var acc := 9.81 * 1.3 * _lever * sin(_theta) / _inertia
			_omega += (acc - 0.6 * exp(-_theta * 6.0) * _omega) * delta
			_theta += _omega * delta
		# the branches it comes down on, in order: they snap
		while not _breaks.is_empty() and _theta >= float(_breaks[0][0]):
			var ev: Array = _breaks.pop_front()
			_break_limb(int(ev[1]), ev[2], float(ev[3])) # (its loss of speed is in the trajectory)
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
		# the trunk's pose now belongs to the slide off the stump (_slide_off_stump)
		if _shake <= 0.0 and landed_settled:
			set_process(false)
	# the crown quivers after the crash and settles (shake_offset in the tree shaders)
	if _shake > 0.0:
		_shake = maxf(_shake - delta * 0.5, 0.0)
		var mm := (_model as MultiMeshInstance3D).multimesh
		mm.set_instance_custom_data(0, Color(_custom.r, _custom.g, _custom.b, _shake * _shake))


## The first impact with the ground: strength, impact point, broken branches, trees hit squarely.
func _on_first_impact(omega: float) -> void:
	var hinge := _stem.position
	var b := Basis(_fall_axis, _theta)
	var cy := (crown_base + tree_height) * 0.5 - hinge.y
	impact_point = global_transform * (hinge + b * Vector3(0.0, cy, 0.0))
	_roll_goal = randf_range(-0.12, 0.12)
	var strength := clampf(omega / 1.2, 0.5, 1.4)
	_shake = clampf(0.55 + mass_kg / 4000.0, 0.55, 0.95)
	landed.emit(strength)
	var base := global_transform * hinge
	var top := global_transform * (hinge + b * Vector3(0.0, tree_height - hinge.y, 0.0))
	var dir := top - base
	swept.emit(base, dir.normalized(), dir.length(), crown_radius)
	_spawn_branches(impact_point, int(clampf(crown_radius * 1.2, 4.0, 10.0)), strength)


## Branches broken by the impact: sticks with physics, that fly off the crown and
## stay on the ground (one day: firewood to collect).
func _ensure_bark_mat() -> void:
	if _bark_mat == null:
		_bark_mat = StandardMaterial3D.new()
		_bark_mat.albedo_texture = _wood_mat.get_shader_parameter("bark_albedo")
		_bark_mat.normal_enabled = _wood_mat.get_shader_parameter("bark_normal") != null
		_bark_mat.normal_texture = _wood_mat.get_shader_parameter("bark_normal")
		_bark_mat.uv1_scale = Vector3(0.3, 2.0, 1.0)
		_bark_mat.roughness = 0.9


func _spawn_branches(at: Vector3, n: int, strength: float) -> void:
	_ensure_bark_mat()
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


## The hinge has let go: the butt slides off the stump and drops to the ground (the trunk turns
## around where its crown touches the ground). Half a second, then the collision.
func _slide_off_stump() -> void:
	var stem_xf := _stem.global_transform
	var butt := stem_xf * Vector3.ZERO
	var c := impact_point
	var slide := Vector3(_fall_dir.x, 0.0, _fall_dir.z).normalized() * (radius_base * 2.2 + 0.2)
	var target := butt + slide
	target.y = _ground(target) + radius_base * 0.8
	var from_dir := (butt - c)
	var to_dir := (target - c)
	if from_dir.length() < 0.5 or to_dir.length() < 0.5:
		_on_settled()
		return
	var q := Quaternion(from_dir.normalized(), to_dir.normalized())
	var parent_inv := global_transform.affine_inverse()
	var tw := create_tween()
	tw.tween_method(func(t: float) -> void:
		var r := Basis(Quaternion.IDENTITY.slerp(q, t))
		var w := Transform3D(r, c - r * c) * stem_xf
		_stem.transform = parent_inv * w, 0.0, 1.0, 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(_on_settled)


var landed_settled := false ## the trunk lies still on the ground (after sliding off the stump)


func _on_settled() -> void:
	landed_settled = true
	_make_first_piece()


## The trunk on the ground: simple collision (capsule along the trunk).
func _settle() -> void:
	_slide_off_stump()
	_stem.add_child(_trunk_body())


# --- The trunk on the ground ------------------------------------------------------------------
# After the fall the trunk is a solid you walk against and the axe aims at: its collision follows
# the skeleton (cylinders along the real trunk), and lying_raycast() finds its surface. Its grid
# near the butt (_stem_grid, the wood of the felling band above the tear) is kept for the cuts.

const PIECE_LAYER := 64 ## felled wood: seen by the axe
var _hinge3 := Vector3.ZERO ## where the trunk was torn, tree frame (the stem's origin)
var _stem_grid := PackedFloat32Array()


## Collision of the lying trunk: up to 8 cylinders along the main chain, from the tear up to
## where it gets thinner than 4 cm. Child of the stem (stem frame: tree frame minus the hinge).
func _trunk_body() -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "TrunkBody"
	body.collision_layer = 1 | PIECE_LAYER
	body.collision_mask = 0
	body.set_meta("felling_tree", self)
	var pts: Array[Vector3] = []
	var rads: Array[float] = []
	if _skel != null:
		var seg := 0.0
		for i in _skel.rs.size():
			var c: Vector3 = (_skel.rc[i] as Vector3) * _scale
			var r: float = _skel.rr[i] * _scale
			if c.y < _hinge3.y + 0.02:
				continue
			if r < 0.04:
				break
			if pts.is_empty() or c.distance_to(pts.back()) >= 2.5 or (pts.size() >= 1 and seg > 2.5):
				pts.append(c)
				rads.append(r)
				seg = 0.0
	if pts.size() < 2:
		pts = [Vector3(0.0, _hinge3.y, 0.0), Vector3(0.0, tree_height * 0.8, 0.0)]
		rads = [radius_top, radius_top]
	pts[0] = Vector3(pts[0].x, maxf(pts[0].y, _hinge3.y), pts[0].z)
	for k in mini(pts.size() - 1, 8):
		var a: Vector3 = pts[k] - _hinge3
		var b: Vector3 = pts[k + 1] - _hinge3
		var y := (b - a).normalized()
		var x := y.cross(Vector3.FORWARD if absf(y.z) < 0.9 else Vector3.RIGHT).normalized()
		var cs := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = maxf((rads[k] + rads[k + 1]) * 0.5, 0.04)
		cyl.height = a.distance_to(b)
		cs.shape = cyl
		cs.transform = Transform3D(Basis(x, y, x.cross(y)), (a + b) * 0.5)
		body.add_child(cs)
	return body


## The surface of the lying wood along a ray (world): the nearest point on any piece, or null.
func lying_raycast(from: Vector3, dir: Vector3, max_dist: float) -> Variant:
	var best: Variant = null
	for p in pieces():
		var hit: Variant = p.call("raycast", from, dir, max_dist)
		if hit != null and (best == null or from.distance_to(hit) < from.distance_to(best)):
			best = hit
	return best


# --- The pieces (tree_piece.gd) -----------------------------------------------------------------
# Once the trunk lies still it becomes the first TreePiece: the same model, band and fibres, now
# owned by a body the axe can cut across (bucking). Every cut makes one more piece.

const TreePieceScript := preload("res://scripts/felling/tree_piece.gd")


## The trunk node (_stem, which fell) becomes piece 0: its children move into the piece's tree
## space, its temporary collision goes.
func _make_first_piece() -> void:
	if _stem == null or _skel == null or _stem.has_meta("tree_piece"):
		return
	var piece: RigidBody3D = TreePieceScript.new()
	var xf := _stem.global_transform
	var old := _stem
	old.name = "TrunkFalling"
	piece.name = "Trunk"
	add_child(piece)
	piece.global_transform = xf
	piece.call("init_piece", self, _hinge3, _skel.s_at_height(_hinge3.y / _scale), _skel.length, true, true)
	var space: Node3D = piece.get("space")
	for c in old.get_children():
		if c.name == "TrunkBody":
			continue
		var n3 := c as Node3D
		var lt := n3.transform
		old.remove_child(c)
		space.add_child(c)
		n3.transform = Transform3D(lt.basis, lt.origin + _hinge3)
	piece.call("adopt_model", _model)
	# the band kept on the butt: a window of the piece (not cut again: the cut ends are the pieces')
	if not _stem_grid.is_empty():
		var w0: RefCounted = SdfWindow.view(_stem_grid, Vector3i(_nx, _ny, _nz), _origin, VOXEL, _skel, _scale)
		w0.band = true
		w0.sealed = true
		w0.s_k = _skel.s_at_height((Y0 + Y1) * 0.5 / _scale)
		w0.half_len = (Y1 - Y0) * 0.5
		(piece.get("windows") as Array).append(w0)
	piece.call("rebuild_body")
	piece.call("_update_uniforms")
	_stem = piece
	old.queue_free()
	parts() # its parts are indexed in the background, ready for limbing


## The pieces of the felled trunk (tree_piece.gd).
func pieces() -> Array:
	var out: Array = []
	for c in get_children():
		if c.has_meta("tree_piece") and not c.has_meta("limb_piece"):
			out.append(c)
	return out


## The branches cut off it, and their pieces (limb_piece.gd).
func limb_pieces() -> Array:
	var out: Array = []
	for c in get_children():
		if c.has_meta("limb_piece"):
			out.append(c)
	return out


## Twigs struck off it, still on the ground (twig_item.gd).
func twig_items() -> Array:
	var out: Array = []
	for c in get_children():
		if c.is_in_group("twig"):
			out.append(c)
	return out


# --- Limbing (docs/design/destructible_trees.md, M4 as built) ----------------------------------
# A thick limb on the trunk is cut off near where it leaves it (tree_piece.gd): while the strokes
# open its notch, the limb with everything growing on it leaves the shared model (its bits in
# hidden_limbs) and is drawn by its own mesh (tree_parts.gd); when it parts it becomes a LimbPiece
# and a stub stays on the trunk. Twig clusters struck off the trunk (`swept_twigs`, hidden_cl0/1) become
# twig items on the ground.

const TreeParts := preload("res://scripts/felling/tree_parts.gd")
const LimbPieceScript := preload("res://scripts/felling/limb_piece.gd")
const TwigItemScript := preload("res://scripts/felling/twig_item.gd")

var limb_cuts := {} ## limb id -> the cut in progress on the trunk (tree_piece.gd)
var limbed := {} ## limb id -> true: cut off the trunk
var model_hidden := PackedInt32Array() ## limb ids the shared model no longer draws (cut or being cut)
var swept_twigs := {} ## twig cluster id -> true: struck off the trunk
var _parts: RefCounted = null
var _limb_wood: ShaderMaterial = null


## The model's parts (tree_parts.gd), indexed in the background from the first call.
func parts() -> RefCounted:
	if _parts == null and _model != null:
		_parts = TreeParts.for_model(model_file, _model.multimesh.mesh)
	return _parts


## The wood material of the cut ends of limbs: grain per vertex, no trunk flare.
func limb_wood_material() -> ShaderMaterial:
	if _limb_wood == null:
		_limb_wood = _wood_mat.duplicate() as ShaderMaterial
		_limb_wood.set_shader_parameter("use_attrs", 1.0)
		_limb_wood.set_shader_parameter("grain_custom", 1.0)
		_limb_wood.set_shader_parameter("flare_a", Vector4(0.0, 5.0, 0.0, 0.45))
		_limb_wood.set_shader_parameter("flare_b", Vector4(0.0, 0.0, 1.0, 0.6))
		_limb_wood.set_shader_parameter("wood_to_tree", Projection.IDENTITY)
	return _limb_wood


## A mesh of parts of this tree drawn as the tree is (a one-instance MultiMesh with the tree's
## instance data, no wind, the moss on its side). In tree space (the node itself unscaled).
func make_part_visual(mesh: Mesh) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = 1
	mm.set_instance_transform(0, Transform3D(Basis().scaled(Vector3.ONE * _scale), Vector3.ZERO))
	mm.set_instance_custom_data(0, _custom)
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Parts"
	mmi.multimesh = mm
	mmi.set_instance_shader_parameter("wind_amount", 0.0)
	var n := _north_in_tree()
	mmi.set_instance_shader_parameter("moss_north", Vector4(n.x, n.y, n.z, 1.0))
	return mmi


## Bits of the limbs the model no longer draws (broken in the fall, cut off, being cut off).
func hidden_limb_bits() -> Vector4:
	var bits := Vector4.ZERO
	var all := PackedInt32Array(_hidden)
	all.append_array(model_hidden)
	var seen := {}
	for lid in all:
		if seen.has(lid) or lid <= 0 or lid >= 96:
			continue
		seen[lid] = true
		var comp := lid / 24
		bits[comp] += float(1 << (lid - comp * 24))
	return bits


## Bits of the twig clusters struck off: [hidden_cl0, hidden_cl1].
func swept_bits() -> Array:
	var b := [Vector4.ZERO, Vector4.ZERO]
	for cid: int in swept_twigs:
		if cid <= 0 or cid >= 192:
			continue
		var comp := cid / 24
		var v: Vector4 = b[comp / 4]
		v[comp % 4] += float(1 << (cid - comp * 24))
		b[comp / 4] = v
	return b


## True if the limb is no longer on the trunk (broken in the fall or cut off).
func limb_gone(lid: int) -> bool:
	return _hidden.has(lid) or limbed.has(lid)


## Every piece of the trunk draws the model with the current hidden limbs and twigs.
func refresh_pieces() -> void:
	for p in pieces():
		p.call("_update_uniforms")


## A twig cluster struck off: a twig item where it grew (xf: the tree frame in the world), falling.
func spawn_twig(cid: int, xf: Transform3D) -> Node3D:
	var tw: Node3D = TwigItemScript.new()
	tw.name = "Twig%d" % cid
	add_child(tw)
	tw.global_transform = xf
	tw.call("init_twig", self, cid)
	tw.call("settle")
	return tw


## The bark material of the sticks (bundles of brushwood made from this tree's twigs).
func stick_material() -> Material:
	_ensure_bark_mat()
	return _bark_mat
