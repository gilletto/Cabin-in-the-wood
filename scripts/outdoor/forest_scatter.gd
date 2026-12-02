extends RefCounted
## Dispone alberi, rocce, piante, legno morto e il torrente sul terreno del bosco.
## Regole "da bosco vero" invece di una griglia:
## - alberi adulti con view_distance minima per specie (le chiome non si compenetrano),
##   le specie a macchie: abeti in alto e a nord, betulle (pioniere) ai margini
##   della radura e lungo il torrente, querce sparse, faggi dappertutto il resto;
## - giovani alberi nelle radure tra le chiome e sui margini, non sotto i grandi;
## - rocce a gruppi (una grande e qualche piccola, mezze interrate) sui pendii e
##   sulle sponde; pietre del guado in fila irregolare;
## - felci dove è umido e in ombra, erba dove c'è luce (radura, bordi del sentiero),
##   cespugli ai margini, ceppi tagliati vicino alla casetta (il falegname!), qualche
##   tronco caduto e rami secchi nel bosco.
## Tutto deterministico (stesso seme = stesso bosco). Gli oggetti uguali vengono
## disegnati insieme (MultiMesh) a pezzi di 32 m, con distanze di visibilità.

const Layout := preload("res://scripts/outdoor/forest_layout.gd")
const FOLIAGE := preload("res://shaders/outdoor/foliage.gdshader")
const BARK := preload("res://shaders/outdoor/tree_bark.gdshader")
const PLANT := preload("res://shaders/outdoor/plant.gdshader")
const TREES_DIR := "res://assets/nature/trees/"
const MODELS_DIR := "res://assets/nature/models/"
const CHUNK := 16.0
## oltre questa view_distance gli alberi sono impostori (per qualità Bassa/Media/Alta)
const NEAR_TREES := [28.0, 38.0, 60.0]
const IMPOSTOR := preload("res://shaders/outdoor/tree_impostor.gdshader")
const Impostors := preload("res://scripts/outdoor/forest_impostors.gd")

## Specie: cartella dei ciocchi per la corteccia, foglia di EZ-Tree, tavolozza d'autumn.
const SPECIES := {
	"beech": {"bark": "res://assets/textures/logs/beech/Bark005", "leaf": "aspen_color.png", "uv": Vector2(1.0, 1.0),
		"a": Color(0.8, 0.43, 0.12), "b": Color(0.6, 0.28, 0.08), "c": Color(0.9, 0.66, 0.2), "green": 0.18,
		"back": Color(0.6, 0.36, 0.1), "spacing": 8.5, "bark_tint": Color(1.0, 1.0, 1.0), "desat": 0.2},
	"oak": {"bark": "res://assets/textures/logs/oak/jolcham_oak_bark_01", "leaf": "oak_color.png", "uv": Vector2(1.0, 1.0),
		"a": Color(0.62, 0.45, 0.16), "b": Color(0.46, 0.3, 0.11), "c": Color(0.72, 0.58, 0.22), "green": 0.3,
		"back": Color(0.45, 0.33, 0.1), "spacing": 10.0, "bark_tint": Color(1.0, 1.0, 1.0), "desat": 0.0},
	"birch": {"bark": "res://assets/textures/logs/birch/BirchBark01", "leaf": "aspen_color.png", "uv": Vector2(1.0, 1.0),
		"a": Color(0.95, 0.78, 0.22), "b": Color(0.86, 0.6, 0.1), "c": Color(0.98, 0.86, 0.4), "green": 0.12,
		"back": Color(0.75, 0.58, 0.12), "spacing": 6.0, "bark_tint": Color(1.0, 1.0, 1.0), "desat": 0.0},
	"spruce": {"bark": "res://assets/textures/logs/spruce/Bark014", "leaf": "pine_color.png", "uv": Vector2(1.0, 1.0),
		"a": Color(0.2, 0.26, 0.12), "b": Color(0.15, 0.2, 0.1), "c": Color(0.24, 0.3, 0.14), "green": 0.0,
		"back": Color(0.12, 0.16, 0.05), "spacing": 5.2, "bark_tint": Color(0.95, 0.92, 0.9), "desat": 0.0},
}

var layout: Layout
var terrain: Node3D ## Terrain3D
var root: Node3D
var rng := RandomNumberGenerator.new()
var quality := 1
## campi a 1 m (generatore): R sentiero, G torrente, B fondo, A quota
var _fields: Image
var _fn := 256
## Gruppi da disegnare: chiave -> {"mesh", "xforms", "custom", "vis", "shadow"}
var _groups := {}
var _bodies: Array = [] ## [Shape3D, Transform3D]
var _foliage_mats: Array[ShaderMaterial] = []
var _far_items: Array = [] ## [file, Transform3D] degli alberi, per gli impostori
var _tree_nodes := {} ## pezzo -> MultiMeshInstance3D degli alberi veri
var _impostor_mat: ShaderMaterial
var _trunks: Array = [] ## [forma, Transform3D, mesh_index dell'albero]
var _trunk_tree: Array[int] = [] ## mesh_index della forma nel corpo "Tronchi" -> albero
var _far_by_chunk := {}
var trunk_body: StaticBody3D
var _ranged: Array = [] ## [MultiMeshInstance3D, view_distance di base, è una pianta]
var _far_nodes: Array = [] ## gruppi di impostori
var _plant_mats: Array[ShaderMaterial] = []
var _mesh_cache := {}
var _tree_meta := {}
var trees: Array = [] ## [{pos, species, file, scale, r_trunk}]
var stats := {}


func build(parent: Node3D, t3d: Node3D, fields: Image, q: int) -> void:
	begin(parent, t3d, fields, q)
	for st: Array in steps(parent):
		(st[1] as Callable).call()
	finish_build()


## Costruzione a passi (per la schermata di caricamento): begin(), poi ogni passo
## di steps() (uno per fotogramma), poi finish_build().
var _t_build := 0


func steps(parent: Node3D) -> Array:
	return [["Si piantano gli alberi", _place_trees], ["Crescono i giovani alberi", _place_young],
		["Si sistemano le rocce", _place_rocks], ["Si posano le pietre del guado", _place_ford],
		["Felci, erba e cespugli", _place_plants], ["Ceppi e tronchi caduti", _place_deadwood],
		["Si radunano gli alberi", _build_groups], ["Tronchi e sassi solidi", _build_bodies.bind(parent)],
		["Scorre il torrente", _build_water.bind(parent)], ["I confini del bosco", _build_bounds.bind(parent)]]


func finish_build() -> void:
	stats["ms"] = Time.get_ticks_msec() - _t_build
	print("BOSCO: %s" % [stats])


func begin(parent: Node3D, t3d: Node3D, fields: Image, q: int) -> void:
	_t_build = Time.get_ticks_msec()
	root = Node3D.new()
	root.name = "Vegetazione"
	parent.add_child(root)
	terrain = t3d
	quality = q
	_fields = fields
	_fn = fields.get_width()
	layout = Layout.new()
	rng.seed = Layout.SEED + 99
	_load_tree_meta()


## Il caso di ogni tentativo dipende solo da (passo, tentativo), non da cosa è
## successo prima: spostare un pezzo a mano cambia il bosco solo lì attorno, non
## rimescola tutto il resto.
func _reseed(step: int, i: int) -> void:
	rng.seed = hash(Vector3i(Layout.SEED + step, i, step * 7919))


func near_trees() -> float:
	return NEAR_TREES[clampi(quality, 0, 2)]


## Rocce e piante: quanto lontano si vedono rispetto alla Media.
func _range_factor() -> float:
	return [0.7, 1.0, 1.6][clampi(quality, 0, 2)]


## Qualità cambiata con F4 a partita in corso: distanze e ombre (la quantità di
## piante resta quella scelta all'avvio).
func set_quality(q: int) -> void:
	quality = q
	for r: Array in _ranged:
		var mmi: MultiMeshInstance3D = r[0]
		if not is_instance_valid(mmi):
			continue
		mmi.visibility_range_end = float(r[1]) * _range_factor()
		if r[2]:
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if q >= 2 				else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for mmi: MultiMeshInstance3D in _far_nodes:
		if is_instance_valid(mmi):
			mmi.visibility_range_begin = near_trees()
	if _water_mat != null:
		_water_mat.shader = _water_shader()
		_water_mat.set_shader_parameter("reflect_min", _water_reflect_min())
		for mi in _water_pieces:
			if is_instance_valid(mi):
				mi.visibility_range_end = _water_range()


# --- Lettura del terreno -------------------------------------------------------------

func height_at(x: float, z: float) -> float:
	var h: float = terrain.data.get_height(Vector3(x, 0.0, z))
	if is_nan(h):
		return field(x, z, 3)
	return h


func normal_at(x: float, z: float) -> Vector3:
	var e := 0.5
	var hx := height_at(x + e, z) - height_at(x - e, z)
	var hz := height_at(x, z + e) - height_at(x, z - e)
	return Vector3(-hx / (2.0 * e), 1.0, -hz / (2.0 * e)).normalized()


## Campo a 1 m: 0 sentiero, 1 torrente, 2 fondo, 3 quota.
func field(x: float, z: float, ch: int) -> float:
	var fx := clampi(int(x + Layout.HALF), 0, _fn - 1)
	var fz := clampi(int(z + Layout.HALF), 0, _fn - 1)
	var c := _fields.get_pixel(fx, fz)
	return [c.r, c.g, c.b, c.a][ch]


func path_d(x: float, z: float) -> float:
	return field(x, z, 0)


func stream_d(x: float, z: float) -> float:
	return field(x, z, 1)


## Metri dal bordo del terreno (0 sul bordo, negativo fuori).
static func edge_d(x: float, z: float) -> float:
	return Layout.HALF - maxf(absf(x), absf(z))


# --- Pezzi messi a mano nell'editor (pezzo_bosco.gd, zona_libera.gd) --------------------
# Diventano come quelli sparsi da soli; lo spargimento chiede hand_free() prima di
# mettere qualunque cosa, così niente finisce dentro un pezzo messo a mano.

const HAND_CELL := 4.0
var _hand_grid := {} ## cella -> [Vector3(x, z, zone_radius)] (pezzi piccoli)
var _hand_big: Array[Vector3] = [] ## zone libere e pezzi grandi (pochi: si guardano tutti)


## Il cerchio (x, z, r) non tocca niente di quello messo a mano?
func hand_free(x: float, z: float, r := 0.0) -> bool:
	for e in _hand_big:
		var need := e.z + r
		if (e.x - x) * (e.x - x) + (e.y - z) * (e.y - z) < need * need:
			return false
	if _hand_grid.is_empty():
		return true
	var span := int(ceil((r + HAND_CELL) / HAND_CELL))
	var cx := int(floor(x / HAND_CELL))
	var cz := int(floor(z / HAND_CELL))
	for gz in range(cz - span, cz + span + 1):
		for gx in range(cx - span, cx + span + 1):
			for e: Vector3 in _hand_grid.get(Vector2i(gx, gz), []):
				var need := e.z + r
				if (e.x - x) * (e.x - x) + (e.y - z) * (e.y - z) < need * need:
					return false
	return true


func _hand_insert(x: float, z: float, r: float) -> void:
	if r > HAND_CELL:
		_hand_big.append(Vector3(x, z, r))
		return
	var k := Vector2i(int(floor(x / HAND_CELL)), int(floor(z / HAND_CELL)))
	if not _hand_grid.has(k):
		_hand_grid[k] = []
	_hand_grid[k].append(Vector3(x, z, r))


## I pezzi messi a mano (nodi con pezzo_bosco.gd o zona_libera.gd): da chiamare
## dopo begin() e prima dei passi di steps(). Gli alberi entrano nella lista degli
## alberi (vicini, foto lontane, ascia), sassi e piante nei gruppi disegnati.
func add_hand(nodes: Array) -> void:
	var n_trees := 0
	var n_other := 0
	var n_zones := 0
	for node: Node3D in nodes:
		_reseed(10, int(node.global_position.x * 100.0) * 73856093 ^ int(node.global_position.z * 100.0))
		if node.has_method("radius"): # zona libera
			_hand_big.append(Vector3(node.global_position.x, node.global_position.z, float(node.call("radius"))))
			n_zones += 1
			continue
		var xf := node.global_transform
		var kind := int(node.get("kind"))
		var k := float(node.get("model_scale"))
		var sink := float(node.get("sink"))
		if bool(node.get("snap_to_ground")):
			xf.origin.y = height_at(xf.origin.x, xf.origin.z) - sink - (0.05 if kind == 0 else 0.0)
		else:
			xf.origin.y -= sink
		if kind == 0:
			var file := str(node.get("model"))
			if _tree_mesh(file) == null:
				push_warning("Bosco: albero a mano senza model: %s (%s)" % [file, node.name])
				continue
			var meta: Dictionary = _tree_meta.get(file, {})
			# model_scale uniforme (la più grande), rotazione com'è
			var sc := xf.basis.get_scale()
			var s := maxf(sc.x, maxf(sc.y, sc.z)) * k
			var young := bool(meta.get("young", false)) or s < 0.45
			var sp := file.get_slice("/", 0)
			var r_trunk := float(meta.get("trunk_base_radius_m", 0.08 if young else 0.25)) * s
			var spacing := 3.2 if young else float((SPECIES.get(sp, {}) as Dictionary).get("spacing", 6.0))
			trees.append({"pos": Vector2(xf.origin.x, xf.origin.z), "species": sp, "file": file, "scale": s,
				"spacing": spacing * 0.85, "r_trunk": r_trunk, "young": young, "hand": true,
				"xf": Transform3D(xf.basis.orthonormalized().scaled(Vector3.ONE * s), xf.origin)})
			_hand_insert(xf.origin.x, xf.origin.z, r_trunk + 0.15)
			n_trees += 1
			continue
		var meshes := _model_meshes(str(node.get("model")))
		var idx := int(node.get("mesh_index"))
		if idx < 0 or idx >= meshes.size():
			push_warning("Bosco: pezzo a mano senza model: %s (%s)" % [node.get("model"), node.name])
			continue
		var mesh: Mesh = meshes[idx]
		var child := node.get_node_or_null("Modello") as Node3D
		var local := child.transform if child != null else Transform3D()
		var full := xf * Transform3D(Basis().scaled(Vector3.ONE * k), Vector3.ZERO) * local
		var size := mesh.get_aabb().size.length() * full.basis.get_scale().x
		var vis := float(node.get("view_distance"))
		if vis <= 0.0:
			vis = clampf(25.0 + 60.0 * size, 25.0, 150.0)
		if kind == 1: # solido: sasso, ceppo, tronco
			_add_instance(mesh, full, vis, size > 0.6)
			if size > 0.5:
				_add_body(mesh, full)
		else:
			_add_instance(mesh, full, vis, vis >= 45.0, float(node.get("autumn")))
		_hand_insert(xf.origin.x, xf.origin.z, float(node.call("footprint")))
		n_other += 1
	stats["a_mano"] = "%d alberi, %d altri, %d zone libere" % [n_trees, n_other, n_zones]


# --- Alberi ------------------------------------------------------------------------

func _load_tree_meta() -> void:
	var f := FileAccess.open(TREES_DIR + "trees.json", FileAccess.READ)
	if f == null:
		return
	var d: Variant = JSON.parse_string(f.get_as_text())
	if d is Dictionary:
		_tree_meta = (d as Dictionary).get("trees", {})


## Che specie a (x, z): pesi dal disegno del bosco + caso.
func _pick_species(x: float, z: float, h: float) -> String:
	var c := layout.clearing(x, z)
	var ds := stream_d(x, z)
	var sw := layout.spruce_weight(x, z, h)
	var edge := smoothstep(0.0, 0.25, c) * (1.0 - smoothstep(0.5, 0.9, c))
	var w := {
		"spruce": sw * 3.0,
		"birch": 0.25 + 2.2 * edge + 1.4 * (1.0 - smoothstep(3.0, 12.0, ds)) + 0.8 * smoothstep(0.3, 0.7, layout.n2(x, z, 30.0, 1)),
		"oak": 0.35 + 0.5 * smoothstep(0.2, 0.6, layout.n2(x + 200.0, z, 45.0)),
		"beech": 1.6 * (1.0 - sw),
	}
	var total := 0.0
	for k: String in w:
		total += w[k]
	var r := rng.randf() * total
	for k: String in w:
		r -= w[k]
		if r <= 0.0:
			return k
	return "beech"


## Si può mettere un albero qui? (fuori da radura, sentiero, alveo, casetta e
## lontano dai pezzi messi a mano)
func _tree_ok(x: float, z: float, margin: float) -> bool:
	if Layout.cabin_dist(x, z) < 7.0 + margin:
		return false
	if not hand_free(x, z, 1.2 + margin):
		return false
	if layout.clearing(x, z) > 0.3:
		return false
	if path_d(x, z) < 2.2 + margin:
		return false
	if stream_d(x, z) < 1.9 + margin:
		return false
	return true


func _place_trees() -> void:
	# lancio di freccette con view_distance minima variabile (Poisson a zone_radius variabile)
	var grid := {}
	var cell := 4.0
	var tries := 26000
	# gli alberi messi a mano ci sono già: le chiome degli altri gli stanno lontane
	for t: Dictionary in trees:
		var hp: Vector2 = t["pos"]
		_insert(grid, cell, hp.x, hp.y, float(t["spacing"]))
	for i in tries:
		_reseed(1, i)
		var x := rng.randf_range(-Layout.HALF + 1.0, Layout.HALF - 1.0)
		var z := rng.randf_range(-Layout.HALF + 1.0, Layout.HALF - 1.0)
		if not _tree_ok(x, z, 0.0):
			continue
		var h := field(x, z, 3)
		var sp := _pick_species(x, z, h)
		var spacing: float = SPECIES[sp]["spacing"] * rng.randf_range(0.85, 1.2)
		# un po' più fitto lontano dalla casetta (il bosco "vero")
		spacing *= lerpf(1.15, 0.95, smoothstep(20.0, 60.0, Layout.cabin_dist(x, z)))
		if not _free(grid, cell, x, z, spacing):
			continue
		var scale := rng.randf_range(0.82, 1.12)
		var variant := rng.randi_range(1, 3)
		var file := "%s/%s_%d.glb" % [sp, sp, variant]
		var meta: Dictionary = _tree_meta.get(file, {})
		var tr := {"pos": Vector2(x, z), "species": sp, "file": file, "scale": scale, "spacing": spacing,
			"r_trunk": float(meta.get("trunk_base_radius_m", 0.25)) * scale, "young": false}
		trees.append(tr)
		_insert(grid, cell, x, z, spacing)
	stats["alberi"] = trees.size()


func _place_young() -> void:
	var grid := {}
	var cell := 4.0
	for t: Dictionary in trees:
		var p: Vector2 = t["pos"]
		_insert(grid, cell, p.x, p.y, float(t["spacing"]) * 0.55)
	var n := 0
	for i in 9000:
		_reseed(2, i)
		var x := rng.randf_range(-Layout.HALF + 1.0, Layout.HALF - 1.0)
		var z := rng.randf_range(-Layout.HALF + 1.0, Layout.HALF - 1.0)
		var c := layout.clearing(x, z)
		# sui margini della radura e nella fascia del confine ne crescono di più
		var edge := (c > 0.05 and c < 0.45) or edge_d(x, z) < 22.0
		if not edge and rng.randf() > 0.35:
			continue
		if Layout.cabin_dist(x, z) < 6.0 or path_d(x, z) < 1.8 or stream_d(x, z) < 1.6 or c > 0.5:
			continue
		if not hand_free(x, z, 0.6):
			continue
		var sp := _pick_species(x, z, field(x, z, 3))
		if sp == "spruce":
			sp = "spruce"
		var spacing := 3.2 * rng.randf_range(0.9, 1.3)
		if not _free(grid, cell, x, z, spacing):
			continue
		_insert(grid, cell, x, z, spacing)
		var file := ""
		var scale := 1.0
		if sp == "spruce":
			file = "spruce/spruce_%d.glb" % rng.randi_range(1, 3)
			scale = rng.randf_range(0.16, 0.3) # abetini
		else:
			file = "%s/%s_young_%d.glb" % [sp, sp, rng.randi_range(1, 2)]
			scale = rng.randf_range(0.8, 1.2)
		var meta: Dictionary = _tree_meta.get(file, {})
		trees.append({"pos": Vector2(x, z), "species": sp, "file": file, "scale": scale, "spacing": spacing,
			"r_trunk": float(meta.get("trunk_base_radius_m", 0.08)) * scale, "young": true})
		n += 1
	stats["giovani"] = n


func _free(grid: Dictionary, cell: float, x: float, z: float, r: float) -> bool:
	var cx := int(floor(x / cell))
	var cz := int(floor(z / cell))
	var span := int(ceil(14.0 / cell))
	for gz in range(cz - span, cz + span + 1):
		for gx in range(cx - span, cx + span + 1):
			var k := Vector2i(gx, gz)
			if not grid.has(k):
				continue
			for e: Vector3 in grid[k]:
				var need := maxf(r, e.z)
				if Vector2(e.x, e.y).distance_squared_to(Vector2(x, z)) < need * need:
					return false
	return true


func _insert(grid: Dictionary, cell: float, x: float, z: float, r: float) -> void:
	var k := Vector2i(int(floor(x / cell)), int(floor(z / cell)))
	if not grid.has(k):
		grid[k] = []
	grid[k].append(Vector3(x, z, r))


## Distanza dal tronco adulto più vicino (per ombra e piante).
func _near_tree(x: float, z: float) -> float:
	var best := 1e9
	for t: Dictionary in trees:
		if t["young"]:
			continue
		var p: Vector2 = t["pos"]
		var d := absf(p.x - x) + absf(p.y - z)
		if d < best * 1.5:
			best = minf(best, p.distance_to(Vector2(x, z)))
	return best


# --- Rocce -------------------------------------------------------------------------

func _rock_meshes() -> Array:
	var out: Array = []
	for slug: String in ["rock_moss_set_01", "rock_moss_set_02"]:
		out.append_array(_model_meshes(slug))
	return out


func _place_rocks() -> void:
	var rocks := _rock_meshes()
	if rocks.is_empty():
		return
	var big := _model_meshes("rock_face_02") + _model_meshes("rock_face_01")
	var centres: Array[Vector2] = []
	var n := 0
	for i in 5000:
		_reseed(3, i)
		var x := rng.randf_range(-Layout.HALF + 3.0, Layout.HALF - 3.0)
		var z := rng.randf_range(-Layout.HALF + 3.0, Layout.HALF - 3.0)
		var nrm := normal_at(x, z)
		var slope := rad_to_deg(acos(nrm.y))
		var ds := stream_d(x, z)
		var p := 0.04 + 0.5 * smoothstep(12.0, 30.0, slope) + 0.5 * (1.0 - smoothstep(1.5, 6.0, ds)) * smoothstep(0.8, 1.6, ds)
		if rng.randf() > p:
			continue
		if Layout.cabin_dist(x, z) < 9.0 or path_d(x, z) < 1.6 or layout.clearing(x, z) > 0.5:
			continue
		var ok := true
		for c in centres:
			if c.distance_to(Vector2(x, z)) < 16.0:
				ok = false
				break
		if not ok:
			continue
		centres.append(Vector2(x, z))
		# un gruppo: una pietra principale e qualche sorella più piccola intorno
		var count := rng.randi_range(1, 6)
		var main_scale := rng.randf_range(0.45, 1.1)
		for j in count:
			var a := rng.randf() * TAU
			var dist := 0.0 if j == 0 else rng.randf_range(0.8, 3.2) * main_scale * 1.4
			var px := x + cos(a) * dist
			var pz := z + sin(a) * dist
			if path_d(px, pz) < 1.2 or stream_d(px, pz) < 0.9:
				continue
			var mesh: Mesh = rocks[rng.randi() % rocks.size()]
			var s := main_scale * (1.0 if j == 0 else rng.randf_range(0.25, 0.6))
			if j == 0 and not big.is_empty() and rng.randf() < 0.12 and smoothstep(15.0, 30.0, slope) > 0.5:
				mesh = big[rng.randi() % big.size()]
				s = rng.randf_range(0.35, 0.6)
			_add_rock(mesh, px, pz, s, 0.3)
			n += 1
	# sponde del torrente: sassi sparsi lungo l'acqua
	var st := layout.stream
	var i2 := 0
	while i2 < st.size():
		_reseed(4, i2)
		var p := st[i2]
		var tangent := (st[mini(i2 + 1, st.size() - 1)] - st[maxi(i2 - 1, 0)]).normalized()
		var side := Vector2(-tangent.y, tangent.x) * (1.0 if rng.randf() < 0.5 else -1.0)
		var off := side * rng.randf_range(0.9, 2.2)
		var mesh2: Mesh = rocks[rng.randi() % rocks.size()]
		if path_d(p.x + off.x, p.y + off.y) > 1.5:
			_add_rock(mesh2, p.x + off.x, p.y + off.y, rng.randf_range(0.12, 0.35), 0.35)
			n += 1
		i2 += rng.randi_range(5, 16)
	stats["rocce"] = n


func _add_rock(mesh: Mesh, x: float, z: float, s: float, sink: float) -> void:
	var aabb := mesh.get_aabb()
	if not hand_free(x, z, maxf(aabb.size.x, aabb.size.z) * s * 0.5):
		return
	var nrm := normal_at(x, z)
	var b := Basis(Vector3.UP, rng.randf() * TAU)
	# un po' adagiata sul pendio, un po' storta
	var tilt := Quaternion(Vector3.UP, nrm.lerp(Vector3.UP, 0.4).normalized())
	b = Basis(tilt) * b * Basis(Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized(), rng.randf_range(0.0, 0.25))
	b = b.scaled(Vector3.ONE * s)
	var y := height_at(x, z) - (aabb.position.y + aabb.size.y * sink) * s
	var xf := Transform3D(b, Vector3(x, y, z)) * Transform3D(Basis(), -Vector3(aabb.get_center().x, 0.0, aabb.get_center().z))
	# le pietre piccole si vedono solo da vicino, i massi da lontano
	var size := aabb.size.length() * s
	_add_instance(mesh, xf, clampf(25.0 + 60.0 * size, 25.0, 150.0), size > 0.6)
	if size > 0.9:
		_add_body(mesh, xf)


## Pietre del guado: una fila irregolare attraverso l'acqua, dove passa il sentiero.
func _place_ford() -> void:
	var rocks := _model_meshes("rock_moss_set_02")
	if rocks.is_empty():
		return
	var best := Vector2.ZERO
	var bd := 1e9
	var bi := 0
	for p in layout.path:
		for j in range(0, layout.stream.size(), 2):
			var d := p.distance_squared_to(layout.stream[j])
			if d < bd:
				bd = d
				best = layout.stream[j]
				bi = j
	var st := layout.stream
	var tangent := (st[mini(bi + 2, st.size() - 1)] - st[maxi(bi - 2, 0)]).normalized()
	var across := Vector2(-tangent.y, tangent.x)
	var bed := layout.stream_bed()[bi]
	_reseed(5, 0)
	for k in 7:
		var t := (k - 3) * 0.62
		var p := best + across * t + tangent * rng.randf_range(-0.15, 0.15)
		var mesh: Mesh = rocks[rng.randi() % rocks.size()]
		var aabb := mesh.get_aabb()
		var s := 0.7 / maxf(maxf(aabb.size.x, aabb.size.z), 0.01)
		var top := bed + 0.38 + rng.randf_range(-0.03, 0.03)
		var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * 0.8, s))
		var y := top - (aabb.position.y + aabb.size.y) * s * 0.8
		var xf := Transform3D(b, Vector3(p.x, y, p.y)) * Transform3D(Basis(), -Vector3(aabb.get_center().x, 0.0, aabb.get_center().z))
		_add_instance(mesh, xf, 90.0, true)
		_add_body(mesh, xf)
	stats["guado"] = best


# --- Piante, legno morto --------------------------------------------------------------

func _place_plants() -> void:
	# poche varianti per kind: ogni variante è un gruppo (una chiamata) in più per pezzo
	var ferns := _model_meshes("fern_02").slice(0, 3)
	var shrubs := _model_meshes("shrub_02").slice(0, 2) + _model_meshes("shrub_03").slice(0, 1)
	var grass := _model_meshes("grass_medium_02").slice(0, 3)
	var weeds := _model_meshes("weed_plant_02").slice(0, 2) + _model_meshes("nettle_plant").slice(0, 1)
	var moss := _model_meshes("moss_01").slice(0, 3)
	var branches := _model_meshes("dry_branches_medium_01").slice(0, 2)
	var counts := {"felci": 0, "cespugli": 0, "erba": 0, "erbacce": 0, "muschio": 0, "rami": 0}
	var budget: float = [0.45, 0.75, 1.0][quality]
	for i in int(110000 * budget):
		_reseed(6, i)
		var x := rng.randf_range(-Layout.HALF + 1.0, Layout.HALF - 1.0)
		var z := rng.randf_range(-Layout.HALF + 1.0, Layout.HALF - 1.0)
		var cd := Layout.cabin_dist(x, z)
		if cd < 0.8:
			continue
		var dp := path_d(x, z)
		var ds := stream_d(x, z)
		if dp < 0.7 or ds < 1.1:
			continue
		var c := layout.clearing(x, z)
		var moist := 1.0 - smoothstep(2.0, 14.0, ds)
		var patch := layout.n2(x, z, 9.0, 1)
		var light := clampf(c * 1.4 + (1.0 - smoothstep(0.8, 2.6, dp)) * 0.9 + 0.1, 0.0, 1.5)
		var r := rng.randf()
		var p_fern := 0.08 * (0.3 + moist) * smoothstep(-0.25, 0.35, patch) * (1.0 - c)
		var p_grass := p_fern + 0.16 * light * smoothstep(-0.4, 0.3, layout.n2(x, z, 4.0))
		var p_shrub := p_grass + 0.004 + 0.02 * (smoothstep(0.05, 0.3, c) * (1.0 - smoothstep(0.4, 0.7, c))) + 0.006 * moist
		var p_weed := p_shrub + 0.012 * (0.3 + moist + c)
		var p_moss := p_weed + 0.01 * (0.4 + moist) * (1.0 - c)
		var p_branch := p_moss + 0.003 * (1.0 - c)
		if not ferns.is_empty() and r < p_fern:
			_add_plant(ferns[rng.randi() % ferns.size()], x, z, rng.randf_range(0.7, 1.3), 48.0, 0.65)
			counts["felci"] += 1
		elif not grass.is_empty() and r < p_grass:
			_add_plant(grass[rng.randi() % grass.size()], x, z, rng.randf_range(0.8, 1.5), 30.0, 0.55, false)
			counts["erba"] += 1
		elif not shrubs.is_empty() and r < p_shrub:
			if cd > 4.0:
				_add_plant(shrubs[rng.randi() % shrubs.size()], x, z, rng.randf_range(0.7, 1.15), 80.0, 0.55)
				counts["cespugli"] += 1
		elif not weeds.is_empty() and r < p_weed:
			_add_plant(weeds[rng.randi() % weeds.size()], x, z, rng.randf_range(1.0, 2.2), 28.0, 0.6, false)
			counts["erbacce"] += 1
		elif not moss.is_empty() and r < p_moss:
			_add_plant(moss[rng.randi() % moss.size()], x, z, rng.randf_range(2.0, 4.0), 22.0, 0.2, false)
			counts["muschio"] += 1
		elif not branches.is_empty() and r < p_branch:
			_add_plant(branches[rng.randi() % branches.size()], x, z, rng.randf_range(0.7, 1.2), 45.0, 0.0, false)
			counts["rami"] += 1
	stats.merge(counts)


func _add_plant(mesh: Mesh, x: float, z: float, s: float, vis: float, autumn: float, shadow := true) -> void:
	if not hand_free(x, z, 0.25):
		return
	var aabb := mesh.get_aabb()
	var nrm := normal_at(x, z)
	var b := Basis(Quaternion(Vector3.UP, nrm.lerp(Vector3.UP, 0.5).normalized())) * Basis(Vector3.UP, rng.randf() * TAU)
	b = b.scaled(Vector3.ONE * s)
	var y := height_at(x, z) - 0.02
	var xf := Transform3D(b, Vector3(x, y, z)) * Transform3D(Basis(), -Vector3(aabb.get_center().x, aabb.position.y, aabb.get_center().z))
	# ombre delle piante basse solo in Alta (le chiamate in più costano sulla scheda integrata)
	_add_instance(mesh, xf, vis, shadow, autumn)


func _place_deadwood() -> void:
	var stump := _model_meshes("tree_stump_01")
	var log := _model_meshes("dead_tree_trunk_02")
	var n := 0
	# ceppi di alberi tagliati attorno alla casetta (qui lavora un falegname)
	if not stump.is_empty():
		for i in 400:
			_reseed(7, i)
			if n >= 9:
				break
			var a := rng.randf() * TAU
			var d := rng.randf_range(9.0, 24.0)
			var x := 0.0 + cos(a) * d
			var z := 2.7 + sin(a) * d
			if path_d(x, z) < 1.8 or stream_d(x, z) < 2.0 or Layout.cabin_dist(x, z) < 6.0:
				continue
			_add_rock(stump[0], x, z, rng.randf_range(0.6, 0.85), 0.12)
			n += 1
	# un paio di tronchi caduti nel bosco
	if not log.is_empty():
		var placed := 0
		for i in 400:
			_reseed(8, i)
			if placed >= 3:
				break
			var x := rng.randf_range(-100.0, 100.0)
			var z := rng.randf_range(-100.0, 100.0)
			if not _tree_ok(x, z, 1.5) or normal_at(x, z).y < 0.94:
				continue
			_add_rock(log[0], x, z, rng.randf_range(0.9, 1.2), 0.18)
			placed += 1
		n += placed
	stats["legno_morto"] = n


# --- Modelli e materiali ------------------------------------------------------------

## Le mesh di un model Poly Haven (una per pezzo del set), con i materiali
## convertiti per il bosco (trasparenza a ritaglio, vento, tinta d'autumn).
func _model_meshes(slug: String) -> Array:
	if _mesh_cache.has(slug):
		return _mesh_cache[slug]
	var out: Array = []
	var path := MODELS_DIR + slug + "/" + slug + ".gltf"
	if not ResourceLoader.exists(path):
		_mesh_cache[slug] = out
		return out
	var ps := load(path) as PackedScene
	var inst := ps.instantiate()
	for mi: MeshInstance3D in inst.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		var m := mi.mesh.duplicate() as ArrayMesh
		var height := m.get_aabb().size.y
		for s in m.get_surface_count():
			var mat := m.surface_get_material(s) as BaseMaterial3D
			if mat != null and mat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
				m.surface_set_material(s, _plant_material(mat, height))
		out.append(m)
	inst.free()
	_mesh_cache[slug] = out
	return out


func _plant_material(src: BaseMaterial3D, height: float) -> ShaderMaterial:
	var sm := ShaderMaterial.new()
	sm.shader = PLANT
	sm.set_shader_parameter("albedo_tex", src.albedo_texture)
	sm.set_shader_parameter("albedo_color", src.albedo_color)
	sm.set_shader_parameter("normal_tex", src.normal_texture)
	sm.set_shader_parameter("has_normal", 1.0 if src.normal_texture != null else 0.0)
	sm.set_shader_parameter("alpha_cut", clampf(src.alpha_scissor_threshold, 0.25, 0.6))
	sm.set_shader_parameter("plant_height", maxf(height, 0.1))
	_plant_mats.append(sm)
	return sm


func _tree_mesh(file: String) -> ArrayMesh:
	if _mesh_cache.has(file):
		return _mesh_cache[file]
	var path := TREES_DIR + file
	if not ResourceLoader.exists(path):
		_mesh_cache[file] = null
		return null
	var ps := load(path) as PackedScene
	var inst := ps.instantiate()
	var mi := inst.find_children("*", "MeshInstance3D", true, false)
	var mesh: ArrayMesh = null
	if not mi.is_empty():
		mesh = (mi[0] as MeshInstance3D).mesh.duplicate() as ArrayMesh
	inst.free()
	if mesh != null:
		var sp := file.get_slice("/", 0)
		var meta: Dictionary = _tree_meta.get(file, {})
		var height := float(meta.get("height_m", 15.0))
		var cbase := float(meta.get("crown_base_height_m", height * 0.4))
		var cxz: Array = meta.get("crown_center_xz", [0.0, 0.0])
		var centre := Vector3(float(cxz[0]), (cbase + height) * 0.5, float(cxz[1]))
		for s in mesh.get_surface_count():
			var mname := ""
			var old := mesh.surface_get_material(s)
			if old != null:
				mname = old.resource_name
			if s == 0 or mname.begins_with("cortec"):
				mesh.surface_set_material(s, _bark_material(sp, height))
			else:
				mesh.surface_set_material(s, _leaf_material(sp, height, centre))
	_mesh_cache[file] = mesh
	return mesh


func _bark_material(sp: String, height: float) -> ShaderMaterial:
	var key := "bark_" + sp + str(snappedf(height, 1.0))
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	var info: Dictionary = SPECIES[sp]
	var sm := ShaderMaterial.new()
	sm.shader = BARK
	var base: String = info["bark"]
	var dir := base.get_base_dir()
	for f in DirAccess.get_files_at(dir):
		var low := f.to_lower()
		if low.ends_with(".import"):
			continue
		var p := dir + "/" + f
		if "diff" in low or "color" in low:
			sm.set_shader_parameter("bark_albedo", load(p))
		elif "nor_gl" in low or "normalgl" in low:
			sm.set_shader_parameter("bark_normal", load(p))
		elif "arm" in low:
			sm.set_shader_parameter("bark_arm", load(p))
	sm.set_shader_parameter("uv_scale", info["uv"])
	sm.set_shader_parameter("tint", info["bark_tint"])
	sm.set_shader_parameter("desaturate", info["desat"])
	sm.set_shader_parameter("tree_height", height)
	sm.set_shader_parameter("moss_amount", 0.15 if sp == "birch" else 0.55)
	_mesh_cache[key] = sm
	return sm


func _leaf_material(sp: String, height: float, centre: Vector3) -> ShaderMaterial:
	var info: Dictionary = SPECIES[sp]
	var sm := ShaderMaterial.new()
	sm.shader = FOLIAGE
	sm.set_shader_parameter("leaf_tex", load(TREES_DIR + "_texture_eztree/" + str(info["leaf"])))
	sm.set_shader_parameter("col_a", info["a"])
	sm.set_shader_parameter("col_b", info["b"])
	sm.set_shader_parameter("col_c", info["c"])
	sm.set_shader_parameter("green_amount", info["green"])
	sm.set_shader_parameter("backlight_color", info["back"])
	sm.set_shader_parameter("recolor", 0.0 if sp == "spruce" else 1.0)
	sm.set_shader_parameter("tree_height", height)
	sm.set_shader_parameter("crown_center", centre)
	sm.set_shader_parameter("bend", 0.18 if sp == "spruce" else 0.35)
	_foliage_mats.append(sm)
	return sm


# --- Gruppi (MultiMesh a pezzi) ------------------------------------------------------

func _add_instance(mesh: Mesh, xf: Transform3D, vis: float, shadow: bool, autumn := -1.0, tree := false) -> Array:
	var ck := Vector2i(int(floor((xf.origin.x + Layout.HALF) / CHUNK)), int(floor((xf.origin.z + Layout.HALF) / CHUNK)))
	var key := [mesh.get_instance_id(), ck, shadow, vis, tree]
	if not _groups.has(key):
		_groups[key] = {"mesh": mesh, "xforms": [], "custom": [], "vis": vis, "shadow": shadow, "chunk": ck, "tree": tree,
			"plant": autumn >= 0.0}
	var g: Dictionary = _groups[key]
	g["xforms"].append(xf)
	(g["custom"] as Array).append(Color(rng.randf(), rng.randf(), autumn, 0.0))
	return [key, (g["xforms"] as Array).size() - 1]


func _build_groups() -> void:
	# alberi: dopo tutto il resto, così i gruppi delle piante esistono già
	for ti in trees.size():
		var tp: Vector2 = trees[ti]["pos"]
		_reseed(9, int(tp.x * 100.0) * 73856093 ^ int(tp.y * 100.0))
		var t: Dictionary = trees[ti]
		var mesh := _tree_mesh(t["file"])
		if mesh == null:
			continue
		var p: Vector2 = t["pos"]
		var s: float = t["scale"]
		var xf: Transform3D
		if t.has("xf"): # messo a mano: com'è nell'editor
			xf = t["xf"]
		else:
			var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * s)
			xf = Transform3D(b, Vector3(p.x, height_at(p.x, p.y) - 0.05, p.y))
			t["xf"] = xf
		var y := xf.origin.y
		# vicino: l'albero vero (fino a NEAR_TREES, poi l'impostore; vedi bake_far)
		t["near"] = _add_instance(mesh, xf, near_trees(), true, -1.0, true)
		_far_items.append([t["file"], xf, ti])
		var cyl := CylinderShape3D.new()
		cyl.radius = maxf(float(t["r_trunk"]) * 0.9, 0.05)
		cyl.height = 4.0
		_trunks.append([cyl, Transform3D(Basis(), Vector3(p.x, y + 2.0, p.y)), ti])
	var mmi_count := 0
	for key: Array in _groups:
		var g: Dictionary = _groups[key]
		var mmi := _make_mmi(g["mesh"], g["xforms"], g["custom"], g["shadow"])
		mmi.visibility_range_end = g["vis"] * _range_factor()
		mmi.visibility_range_end_margin = 3.0
		root.add_child(mmi)
		g["mmi"] = mmi
		if not g["tree"]:
			_ranged.append([mmi, float(g["vis"]), bool(g["plant"]) and bool(g["shadow"])])
			if g["plant"] and quality < 2:
				mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if g["tree"]:
			var ck: Vector2i = g["chunk"]
			if not _tree_nodes.has(ck):
				_tree_nodes[ck] = []
			_tree_nodes[ck].append(mmi)
		mmi_count += 1
	stats["gruppi"] = mmi_count


func _make_mmi(mesh: Mesh, xfs: Array, custom: Array, shadow: bool) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = xfs.size()
	for i in xfs.size():
		mm.set_instance_transform(i, xfs[i])
		mm.set_instance_custom_data(i, custom[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
	return mmi


## Gli alberi lontani: fa le foto (impostori) e mette un quadrato per albero, un
## gruppo per pezzo di bosco. Gli alberi veri di quel pezzo diventano "figli di
## visibilità" del gruppo lontano: Godot mostra gli uni o l'altro, mai insieme.
func bake_far(host: Node, progress := Callable()) -> void:
	var files: Array = []
	for it: Array in _far_items:
		if not files.has(it[0]):
			files.append(it[0])
	var imp := Impostors.new()
	await imp.bake(host, files, _tree_mesh, func(f: String) -> Dictionary: return _tree_meta.get(f, {}), progress)
	var mat := ShaderMaterial.new()
	mat.shader = IMPOSTOR
	mat.set_shader_parameter("atlas", imp.atlas)
	mat.set_shader_parameter("grid", imp.grid)
	_impostor_mat = mat
	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	quad.center_offset = Vector3(0.0, 0.5, 0.0)
	quad.material = mat
	var per_chunk := {}
	for it: Array in _far_items:
		var cell: Dictionary = imp.cells.get(it[0], {})
		if cell.is_empty():
			continue
		var xf: Transform3D = it[1]
		var side: float = cell["size"]
		var ck := Vector2i(int(floor((xf.origin.x + Layout.HALF) / CHUNK)), int(floor((xf.origin.z + Layout.HALF) / CHUNK)))
		if not per_chunk.has(ck):
			per_chunk[ck] = [[], []]
		per_chunk[ck][0].append(Transform3D(xf.basis.scaled(Vector3.ONE * side), xf.origin))
		per_chunk[ck][1].append(Color(rng.randf(), 0.0, float(cell["index"]), 0.0))
		trees[it[2]]["far"] = [ck, (per_chunk[ck][0] as Array).size() - 1]
		trees[it[2]]["far_xf"] = Transform3D(xf.basis.scaled(Vector3.ONE * side), xf.origin)
	for ck: Vector2i in per_chunk:
		var mmi := _make_mmi(quad, per_chunk[ck][0], per_chunk[ck][1], false)
		mmi.name = "Lontani_%d_%d" % [ck.x, ck.y]
		mmi.visibility_range_begin = near_trees()
		mmi.visibility_range_begin_margin = 3.0
		root.add_child(mmi)
		_far_nodes.append(mmi)
		_far_by_chunk[ck] = mmi
		for near: MultiMeshInstance3D in _tree_nodes.get(ck, []):
			near.visibility_range_end = 0.0
			near.visibility_parent = near.get_path_to(mmi)
	stats["impostori"] = files.size()
	print("BOSCO: impostori %d modelli, %d pezzi" % [files.size(), per_chunk.size()])
	_imp_cells = imp.cells
	_imp_quad = quad


# --- Oltre il terreno: il bosco "dipinto" ------------------------------------------------
# Fuori dal terreno (che finisce a ±HALF) non si va: c'è solo un anello di suolo
# e un bosco fittissimo di sole foto (impostori), che sfuma nella foschia. Da
# dentro sembra che il bosco continui.

var _imp_cells := {}
var _imp_quad: QuadMesh
const BACKDROP_OUT := 310.0 ## fin dove arrivano gli alberi dipinti (dal centro)
const BACKDROP_STEP := [3.8, 3.3, 2.9] ## view_distance fra gli alberi dipinti, vicino al bordo
## (più fuori si diradano: lì li copre la foschia)


## Quota del suolo dipinto: continua il bordo del terreno e sale piano verso fuori.
func _backdrop_height(x: float, z: float) -> float:
	var lim := Layout.HALF - 0.6
	var h := height_at(clampf(x, -lim, lim), clampf(z, -lim, lim))
	var out := maxf(-edge_d(x, z), 0.0)
	return h + out * 0.02 + layout.n2(x, z, 40.0) * minf(out * 0.04, 2.0) - 0.15


func build_backdrop(parent: Node3D) -> void:
	_build_backdrop_ground(parent)
	if _imp_cells.is_empty():
		return
	var files: Array = []
	var spruce: Array = []
	for f: String in _imp_cells:
		if f.contains("young"):
			continue
		files.append(f)
		if f.begins_with("spruce"):
			spruce.append(f)
	if files.is_empty():
		return
	_reseed(11, 0)
	var q := clampi(quality, 0, 2)
	var step: float = BACKDROP_STEP[q]
	var outer := BACKDROP_OUT
	var per := {}
	var n := 0
	var x := -outer
	while x <= outer:
		var z := -outer
		while z <= outer:
			var px := x + rng.randf_range(-0.45, 0.45) * step
			var pz := z + rng.randf_range(-0.45, 0.45) * step
			z += step
			var out := -edge_d(px, pz)
			if out < 0.5: # dentro il terreno no (lì ci sono gli alberi veri)
				continue
			# fitti al bordo, più radi lontano (la densità cala col quadrato del passo)
			var k := 1.0 + out / 70.0
			if rng.randf() > 1.0 / (k * k):
				continue
			var f: String = spruce[rng.randi() % spruce.size()] if (not spruce.is_empty() and rng.randf() < 0.55) \
				else files[rng.randi() % files.size()]
			var cell: Dictionary = _imp_cells[f]
			var side: float = cell["size"] * rng.randf_range(0.85, 1.2) * (1.0 + out / 300.0)
			var xf := Transform3D(Basis.from_scale(Vector3.ONE * side), Vector3(px, _backdrop_height(px, pz) - 0.1, pz))
			var key := Vector2i(int(floor(px / 64.0)), int(floor(pz / 64.0)))
			if not per.has(key):
				per[key] = [[], []]
			per[key][0].append(xf)
			per[key][1].append(Color(rng.randf(), 0.0, float(cell["index"]), 0.0))
			n += 1
		x += step
	var holder := Node3D.new()
	holder.name = "BoscoDipinto"
	parent.add_child(holder)
	for key: Vector2i in per:
		var mmi := _make_mmi(_imp_quad, per[key][0], per[key][1], false)
		mmi.name = "Dipinti_%d_%d" % [key.x, key.y]
		holder.add_child(mmi)
	stats["dipinti"] = n


func _build_backdrop_ground(parent: Node3D) -> void:
	var outer := BACKDROP_OUT + 12.0
	var step := 6.0
	var cells := int(outer * 2.0 / step)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var inner := Layout.HALF - 4.0
	for iz in cells:
		for ix in cells:
			var x0 := -outer + ix * step
			var z0 := -outer + iz * step
			# celle tutte dentro il terreno: niente (il terreno vero copre)
			if maxf(absf(x0), absf(x0 + step)) < inner and maxf(absf(z0), absf(z0 + step)) < inner:
				continue
			var c := [Vector3(x0, 0, z0), Vector3(x0 + step, 0, z0), Vector3(x0 + step, 0, z0 + step), Vector3(x0, 0, z0 + step)]
			for k in 4:
				var v: Vector3 = c[k]
				# sotto il terreno vero resta più basso (non deve sbucare)
				v.y = _backdrop_height(v.x, v.z) if edge_d(v.x, v.z) < 0.0 else height_at(v.x, v.z) - 0.8
				c[k] = v
			for k: int in [0, 1, 2, 0, 2, 3]:
				st.set_uv(Vector2((c[k] as Vector3).x, (c[k] as Vector3).z) * 0.25)
				st.add_vertex(c[k])
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = "SuoloDipinto"
	mi.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	var tex := load("res://assets/nature/terrain/_packed/leaves_albedo_height.png") as Texture2D
	mat.albedo_texture = tex
	mat.albedo_color = Color(0.62, 0.5, 0.42)
	mat.roughness = 1.0
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


func _add_body(mesh: Mesh, xf: Transform3D) -> void:
	var key := "shape_%d" % mesh.get_instance_id()
	var shape: Shape3D = _mesh_cache.get(key)
	if shape == null:
		shape = mesh.create_convex_shape(true, true)
		_mesh_cache[key] = shape
	_bodies.append([shape, xf])


func _build_bodies(parent: Node3D) -> void:
	var body := StaticBody3D.new()
	body.name = "Ostacoli"
	body.collision_layer = 1
	body.collision_mask = 0
	parent.add_child(body)
	for b: Array in _bodies:
		var cs := CollisionShape3D.new()
		cs.shape = b[0]
		cs.transform = b[1]
		body.add_child(cs)
	# i tronchi degli alberi in un corpo a parte: dall'mesh_index della forma colpita
	# si risale all'albero (per l'ascia)
	trunk_body = StaticBody3D.new()
	trunk_body.name = "Tronchi"
	trunk_body.collision_layer = 1
	trunk_body.collision_mask = 0
	parent.add_child(trunk_body)
	for tr: Array in _trunks:
		var cs := CollisionShape3D.new()
		cs.shape = tr[0]
		cs.transform = tr[1]
		trunk_body.add_child(cs)
		trees[tr[2]]["shape"] = cs
		_trunk_tree.append(tr[2])
	stats["collisioni"] = _bodies.size() + _trunks.size()


# --- Alberi da abbattere --------------------------------------------------------------

## Indice dell'albero dal risultato di un zone_radius (collider + shape), -1 se non è un tronco.
func tree_from_hit(collider: Object, shape_idx: int) -> int:
	if collider != trunk_body or shape_idx < 0 or shape_idx >= _trunk_tree.size():
		return -1
	return _trunk_tree[shape_idx]


## Toglie dal disegno l'albero i (vicino e lontano): lo sostituisce l'albero da abbattere.
func hide_tree(i: int) -> void:
	var t: Dictionary = trees[i]
	var gone := Transform3D(Basis().scaled(Vector3.ONE * 0.0001), Vector3(0.0, -500.0, 0.0))
	var near: Array = t.get("near", [])
	if not near.is_empty() and _groups.has(near[0]):
		var mmi: MultiMeshInstance3D = _groups[near[0]].get("mmi")
		if mmi != null:
			mmi.multimesh.set_instance_transform(near[1], gone)
	var far: Array = t.get("far", [])
	if not far.is_empty() and _far_by_chunk.has(far[0]):
		(_far_by_chunk[far[0]] as MultiMeshInstance3D).multimesh.set_instance_transform(far[1], gone)


## I dati per istanza (caso, fase del vento) dell'albero i nel suo gruppo.
func instance_custom(i: int) -> Color:
	var near: Array = trees[i].get("near", [])
	if not near.is_empty() and _groups.has(near[0]):
		var mmi: MultiMeshInstance3D = _groups[near[0]].get("mmi")
		if mmi != null:
			return mmi.multimesh.get_instance_custom_data(near[1])
	return Color(0, 0, 0, 0)


## Scuote l'albero i (preso da un albero che cade): INSTANCE_CUSTOM.w = forza.
func set_tree_shake(i: int, amount: float) -> void:
	var near: Array = trees[i].get("near", [])
	if near.is_empty() or not _groups.has(near[0]):
		return
	var mmi: MultiMeshInstance3D = _groups[near[0]].get("mmi")
	if mmi == null:
		return
	var c := mmi.multimesh.get_instance_custom_data(near[1])
	c.a = amount
	mmi.multimesh.set_instance_custom_data(near[1], c)


## Rimette l'albero i nel disegno del bosco (se lo si era staccato senza colpirlo).
func show_tree(i: int) -> void:
	var t: Dictionary = trees[i]
	var near: Array = t.get("near", [])
	if not near.is_empty() and _groups.has(near[0]):
		var mmi: MultiMeshInstance3D = _groups[near[0]].get("mmi")
		if mmi != null:
			mmi.multimesh.set_instance_transform(near[1], t["xf"])
	var far: Array = t.get("far", [])
	if not far.is_empty() and _far_by_chunk.has(far[0]) and t.has("far_xf"):
		(_far_by_chunk[far[0]] as MultiMeshInstance3D).multimesh.set_instance_transform(far[1], t["far_xf"])


func set_trunk_collision(i: int, on: bool) -> void:
	var cs: CollisionShape3D = trees[i].get("shape")
	if cs != null:
		cs.set_deferred("disabled", not on)


## La mesh dell'albero (con i materiali del bosco) e i suoi dati (altezza, raggi...).
func tree_mesh(file: String) -> ArrayMesh:
	return _tree_mesh(file)


func tree_meta(file: String) -> Dictionary:
	return _tree_meta.get(file, {})


## Muri invisibili poco dentro le creste del bordo.
func _build_bounds(parent: Node3D) -> void:
	var body := StaticBody3D.new()
	body.name = "Confini"
	body.collision_layer = 1
	body.collision_mask = 0
	parent.add_child(body)
	var lim := Layout.HALF - 10.0
	for side in 4:
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(Layout.HALF * 2.0, 80.0, 2.0)
		cs.shape = box
		var b := Basis(Vector3.UP, side * PI * 0.5)
		cs.transform = Transform3D(b, b * Vector3(0.0, 20.0, -lim - 1.0))
		body.add_child(cs)


# --- Torrente -----------------------------------------------------------------------

const WATER_ACROSS := 11 ## vertici di traverso
const WATER_CHUNK := 40 ## punti dell'alveo per pezzo (un pezzo = una view_distance di vista)
const WATER_ABOVE_BED := 0.22
const WATER_DEPTH_SCALE := 0.6 ## COLOR.r = profondità / questo


## Il torrente: un nastro sull'alveo, a pezzi da ~40 m (ognuno si spegne da
## lontano). Nei colori dei vertici: profondità vera (acqua meno terreno sotto),
## schiuma (guado, filo della riva, tratti ripidi) e velocità (dalla pendenza del
## fondo, più svelta dove l'alveo stringe). Lo shader cambia con la qualità.
func _build_water(parent: Node3D) -> void:
	var st := layout.stream
	var n := st.size()
	var bed := layout.stream_bed()
	var ford := stats.get("guado", Vector2(1e9, 1e9)) as Vector2
	var holder := Node3D.new()
	holder.name = "Torrente"
	parent.add_child(holder)
	_water_mat = ShaderMaterial.new()
	_water_mat.shader = _water_shader()
	_water_mat.set_shader_parameter("reflect_min", _water_reflect_min())
	_set_water_textures(_water_mat)
	# velocità: pendenza del fondo su ±3 m, lisciata
	var speed := PackedFloat32Array()
	speed.resize(n)
	for i in n:
		var a := maxi(i - 3, 0)
		var b := mini(i + 3, n - 1)
		var run := maxf(layout.stream_len[b] - layout.stream_len[a], 0.5) if layout.stream_len.size() == n \
			else float(b - a)
		speed[i] = (bed[a] - bed[b]) / run
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var nrms := PackedVector3Array()
	var tans := PackedFloat32Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	var acc := 0.0
	var start := 0 # primo punto del pezzo in costruzione
	for i in n:
		var p := st[i]
		if i > 0:
			acc += p.distance_to(st[i - 1])
		var tangent := (st[mini(i + 1, n - 1)] - st[maxi(i - 1, 0)]).normalized()
		var side := Vector2(-tangent.y, tangent.x)
		var fk := exp(-pow(p.distance_to(ford) / 5.0, 2.0))
		var w := (0.78 + 0.32 * layout.n2(p.x, p.y, 13.0)) * (1.0 + 0.9 * fk)
		var half := w + 0.45
		var y := bed[i] + WATER_ABOVE_BED
		# più stretto e più ripido = più svelto; al guado si allarga e rallenta
		var sp := clampf(speed[i] / 0.06, 0.0, 1.0) * 0.75 + clampf(1.0 - w, 0.0, 0.35)
		sp = clampf(sp * (1.0 - 0.5 * fk), 0.0, 1.0)
		for s in WATER_ACROSS:
			var u := (float(s) / (WATER_ACROSS - 1) * 2.0 - 1.0) * half
			var q := p + side * u
			var depth := maxf(y - height_at(q.x, q.y), 0.0)
			# schiuma: sul filo della riva, attorno alle pietre del guado, dove corre
			var shore := 1.0 - smoothstep(0.02, 0.1, depth)
			var at_rocks := exp(-pow(q.distance_to(ford) / 2.2, 2.0)) # le pietre del guado
			var foam := maxf(maxf(at_rocks * 0.7, shore * 0.3 * float(depth > 0.0)), (sp - 0.5) * 0.7)
			verts.append(Vector3(q.x, y, q.y))
			uvs.append(Vector2(u, acc))
			nrms.append(Vector3.UP)
			tans.append_array([side.x, 0.0, side.y, 1.0])
			cols.append(Color(minf(depth / WATER_DEPTH_SCALE, 1.0), clampf(foam, 0.0, 1.0), sp, 1.0))
		if i > start:
			var r0 := (i - 1 - start) * WATER_ACROSS
			var r1 := r0 + WATER_ACROSS
			for s in WATER_ACROSS - 1:
				idx.append_array([r0 + s, r1 + s, r0 + s + 1, r0 + s + 1, r1 + s, r1 + s + 1])
		var last := i == n - 1
		if last or i - start >= WATER_CHUNK:
			_add_water_piece(holder, verts, uvs, nrms, tans, cols, idx)
			if last:
				break
			# il pezzo dopo riparte da questa fila (nessuna fessura)
			var keep := verts.size() - WATER_ACROSS
			verts = verts.slice(keep)
			uvs = uvs.slice(keep)
			nrms = nrms.slice(keep)
			tans = tans.slice(keep * 4)
			cols = cols.slice(keep)
			idx = PackedInt32Array()
			start = i
	_add_stream_sound(holder, st, bed)


var _water_mat: ShaderMaterial
var _water_pieces: Array[MeshInstance3D] = []
const WATER_LOW := preload("res://shaders/outdoor/stream_water_low.gdshader")
const WATER_MID := preload("res://shaders/outdoor/stream_water_mid.gdshader")
const WATER_HIGH := preload("res://shaders/outdoor/stream_water_high.gdshader")


## Il bosco riflesso nell'acqua secondo l'ora (0 pomeriggio, 1 tramonto, 2 sera).
func set_time(i: int) -> void:
	if _water_mat != null:
		var c: Color = [Color(0.3, 0.19, 0.08), Color(0.32, 0.15, 0.05), Color(0.012, 0.014, 0.024)][clampi(i, 0, 2)]
		_water_mat.set_shader_parameter("canopy_col", Vector3(c.r, c.g, c.b))


func _water_shader() -> Shader:
	return [WATER_LOW, WATER_MID, WATER_HIGH][clampi(quality, 0, 2)]


## In Bassa (niente fondo rifratto) l'acqua riflette più del vero, se no sparisce.
func _water_reflect_min() -> float:
	return 0.12 if quality <= 0 else 0.035


func _add_water_piece(holder: Node3D, verts: PackedVector3Array, uvs: PackedVector2Array,
		nrms: PackedVector3Array, tans: PackedFloat32Array, cols: PackedColorArray, idx: PackedInt32Array) -> void:
	if idx.is_empty():
		return
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = nrms
	arr[Mesh.ARRAY_TANGENT] = tans
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var mi := MeshInstance3D.new()
	mi.name = "Acqua%d" % _water_pieces.size()
	mi.mesh = mesh
	mi.material_override = _water_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = _water_range()
	mi.visibility_range_end_margin = 10.0
	holder.add_child(mi)
	_water_pieces.append(mi)


func _water_range() -> float:
	return [110.0, 150.0, 220.0][clampi(quality, 0, 2)]


## Increspature, schiuma e caustiche: rumore generato (ripetibile senza cuciture).
func _set_water_textures(mat: ShaderMaterial) -> void:
	mat.set_shader_parameter("ripple_a", _noise_tex(256, 0.018, 11, true, FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 3, 10.0))
	mat.set_shader_parameter("ripple_b", _noise_tex(256, 0.045, 23, true, FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 2, 6.0))
	mat.set_shader_parameter("foam_tex", _noise_tex(256, 0.03, 37, false, FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 4, 0.0))
	var c := _noise_tex(256, 0.025, 51, false, FastNoiseLite.TYPE_CELLULAR, 1, 0.0)
	(c.noise as FastNoiseLite).cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB
	c.invert = true
	mat.set_shader_parameter("caustic_tex", c)


func _noise_tex(size: int, freq: float, sd: int, normal: bool, type: FastNoiseLite.NoiseType,
		octaves: int, bump: float) -> NoiseTexture2D:
	var nz := FastNoiseLite.new()
	nz.noise_type = type
	nz.seed = Layout.SEED + sd
	nz.frequency = freq
	nz.fractal_octaves = octaves
	nz.fractal_type = FastNoiseLite.FRACTAL_FBM if octaves > 1 else FastNoiseLite.FRACTAL_NONE
	var t := NoiseTexture2D.new()
	t.width = size
	t.height = size
	t.seamless = true
	t.noise = nz
	if normal:
		t.as_normal_map = true
		t.bump_strength = bump
	return t


## Il rumore del torrente: un solo suono che scivola lungo l'acqua verso il punto
## più vicino a chi ascolta (forest.gd lo sposta).
var stream_sound: AudioStreamPlayer3D
var _stream_pts: PackedVector3Array


func _add_stream_sound(holder: Node3D, st: PackedVector2Array, bed: PackedFloat32Array) -> void:
	var snd := load("res://assets/audio/forest/stream_01.wav") as AudioStream
	if snd == null:
		return
	_stream_pts = PackedVector3Array()
	for i in range(0, st.size(), 2):
		_stream_pts.append(Vector3(st[i].x, bed[i] + WATER_ABOVE_BED, st[i].y))
	# il file ha già la dissolvenza incrociata per l'anello: qui si accende il loop
	if snd is AudioStreamWAV and (snd as AudioStreamWAV).loop_mode == AudioStreamWAV.LOOP_DISABLED:
		var wav := (snd as AudioStreamWAV).duplicate() as AudioStreamWAV
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = int(wav.get_length() * wav.mix_rate)
		snd = wav
	stream_sound = AudioStreamPlayer3D.new()
	stream_sound.name = "Suono"
	stream_sound.stream = snd
	stream_sound.unit_size = 6.0
	stream_sound.max_distance = 60.0
	stream_sound.volume_db = -2.0
	stream_sound.autoplay = true
	holder.add_child(stream_sound)


## Punto dell'acqua più vicino a `at` (sul segmento fra due campioni).
func nearest_stream_point(at: Vector3) -> Vector3:
	var best := Vector3.ZERO
	var bd := INF
	for i in _stream_pts.size() - 1:
		var a := _stream_pts[i]
		var b := _stream_pts[i + 1]
		var ab := b - a
		var t := clampf((at - a).dot(ab) / maxf(ab.length_squared(), 1e-4), 0.0, 1.0)
		var q := a + ab * t
		var d := q.distance_squared_to(at)
		if d < bd:
			bd = d
			best = q
	return best


# --- Stile e qualità ---------------------------------------------------------------

func set_look(look: int) -> void:
	var warm := look != 1
	for m in _foliage_mats:
		m.set_shader_parameter("look_tint", Color(1.04, 1.0, 0.92) if warm else Color(0.98, 1.0, 1.02))
	for m in _plant_mats:
		m.set_shader_parameter("look_tint", Color(1.04, 1.0, 0.92) if warm else Color(1.0, 1.0, 1.0))
	if _water_mat != null:
		_water_mat.set_shader_parameter("look_tint", Color(1.03, 1.0, 0.94) if warm else Color(1.0, 1.0, 1.0))
	if _impostor_mat != null:
		_impostor_mat.set_shader_parameter("look_tint", Color(1.04, 1.0, 0.92) if warm else Color(0.98, 1.0, 1.02))
