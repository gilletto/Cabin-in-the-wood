extends Node3D
## Un albero del bosco che si sta abbattendo con l'ascia.
##
## La parte bassa del tronco (fascia da Y0 a Y1) diventa una griglia SDF di legno
## (come il pezzo sul banco): ogni colpo d'ascia toglie un cuneo esatto (facce
## piatte come quelle vere, non a gradini), poi i blocchetti toccati vengono
## ricostruiti con Surface Nets in un thread. Sopra la fascia resta il modello
## dell'albero (EZ-Tree), con la corteccia tagliata sotto Y1.
##
## Dopo ogni colpo si guarda quanto legno tiene ancora in piedi l'albero: una
## griglia di "fibre" verticali dentro il tronco; una fibra è tagliata se in un
## punto della fascia il legno non c'è più. Quando resta poco legno (la cerniera),
## l'albero cade:
##  - verso la tacca (il baricentro del legno tolto), ma guidato dalla forma della
##    cerniera: una cerniera lunga e stretta lo fa cadere perpendicolare a sé;
##  - prima ruota sulla cerniera (con la gravità), poi si posa sul terreno, con
##    un piccolo rimbalzo;
##  - il ceppo resta, con le facce dei colpi e le fibre strappate della cerniera.
## Alla fine una "pagella" gentile: tacca, cerniera, direzione, colpi, tempo.
##
## Sistema dell'albero (locale): origine alla base del tronco, +Y in su, la stessa
## rotazione dell'istanza nel bosco ma senza scala (metri veri).

const SN := preload("res://scripts/wood/surface_nets.gd")
const WOOD_SHADER := preload("res://shaders/felling/felling_wood.gdshader")
const BARK_CLIP := preload("res://shaders/outdoor/tree_bark_clip.gdshader")

const VOXEL := 0.012
## fondo della fascia: sotto resta il piede vero del modello (con le radici di
## EZ-Tree), che dopo la caduta rimane col ceppo
const Y0 := 0.45
const Y1 := 1.5 ## cima della fascia: sopra c'è il modello
const CUT_MIN := 0.55 ## dove si può colpire (altezza sul terreno)
const CUT_MAX := 1.35
const CHUNK := 16
const FALL_HELD := 0.13 ## sotto questa frazione di fibre intere l'albero va giù
const CREAK_HELD := 0.3 ## sotto questa scricchiola

## Colori del legno fresco per specie (alburno, durame, legno tardivo).
const WOOD_COLORS := {
	"faggio": [Color(0.9, 0.78, 0.64), Color(0.86, 0.7, 0.56), Color(0.72, 0.56, 0.42)],
	"quercia": [Color(0.86, 0.74, 0.54), Color(0.7, 0.53, 0.33), Color(0.56, 0.4, 0.24)],
	"betulla": [Color(0.94, 0.88, 0.74), Color(0.9, 0.83, 0.68), Color(0.8, 0.7, 0.54)],
	"abete": [Color(0.94, 0.86, 0.66), Color(0.9, 0.8, 0.6), Color(0.76, 0.6, 0.4)],
}
## Durezza: quanto entra la lama a parità di colpo (1 = faggio).
const BITE := {"faggio": 1.0, "quercia": 0.85, "betulla": 1.12, "abete": 1.2}

signal hit_done(info: Dictionary)
signal creaking(level: float)
signal fell(report: Dictionary)
signal landed(strength: float)
## Un pezzo di legno rimasto senza appoggio è saltato via (per i trucioli).
signal chips_at(world_point: Vector3)
## Il fusto ha toccato terra: dove (mondo), che direzione, quanto è lungo e largo
## (per scuotere gli alberi presi in pieno).
signal swept(base: Vector3, dir: Vector3, length: float, width: float)
## Il legno SDF si vede: il bosco può togliere la sua istanza (scambio invisibile).
signal shown
## Il legno SDF è pronto (preparato in sottofondo), ma non ancora mostrato.
signal prepared

var species := "faggio"
var tree_index := -1
var tree_height := 18.0
var crown_base := 6.0
var crown_radius := 6.0
var radius_base := 0.25 ## raggio a y = Y0
var radius_top := 0.2 ## raggio a y = Y1
var lean := Vector2.ZERO ## spostamento del midollo per metro d'altezza
var center0 := Vector2.ZERO ## dove sta il midollo a y = 0 (sistema dell'albero)
var terrain: Node3D = null

var state := "preparazione" ## preparazione, in_piedi, scricchiola, cade, a_terra
var hits := 0
var held_frac := 1.0
var report := {}

var _scale := 1.0
var _model: Node3D
var _wood_mat: ShaderMaterial
var _nx := 0
var _ny := 0
var _nz := 0
var _origin := Vector3.ZERO ## angolo della griglia nel sistema dell'albero
var _sdf := PackedFloat32Array()
var _chunks := {} ## Vector3i -> MeshInstance3D
var _band: Node3D
var _busy := false
var _queue: Array = [] ## colpi in attesa (arrivati mentre il thread lavorava)
var _t_first := 0.0
var _removed_cols := {} ## per l'analisi
# caduta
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
var impact_point := Vector3.ZERO ## dove la chioma ha toccato terra (mondo)
var _bark_mat: StandardMaterial3D
var _rest_t := 0.0


## tree: il dizionario dell'albero del bosco (pos, species, file, scale, xf);
## mesh: la mesh con i materiali del bosco; meta: i dati di alberi.json.
## Per i test: il lavoro più lungo fatto sul thread principale in un fotogramma (µs).
static var main_us_max := 0
static var setup_us_max := 0


func setup(tree: Dictionary, mesh: ArrayMesh, meta: Dictionary, terrain_node: Node3D) -> void:
	var t0 := Time.get_ticks_usec()
	_setup(tree, mesh, meta, terrain_node)
	setup_us_max = maxi(setup_us_max, Time.get_ticks_usec() - t0)


func _setup(tree: Dictionary, mesh: ArrayMesh, meta: Dictionary, terrain_node: Node3D) -> void:
	species = str(tree.get("species", "faggio"))
	tree_index = int(tree.get("index", -1))
	terrain = terrain_node
	var xf: Transform3D = tree["xf"]
	_scale = xf.basis.get_scale().x
	transform = Transform3D(xf.basis.orthonormalized(), xf.origin)
	tree_height = float(meta.get("height_m", 18.0)) * _scale
	crown_base = float(meta.get("crown_base_height_m", tree_height * 0.4)) * _scale
	crown_radius = float(meta.get("crown_radius_m", 5.0)) * _scale
	# mesh del modello, del piede e vertici per la misura: una volta per file
	# (le copie e le letture dalla scheda video costano), poi condivise
	var c: Dictionary = _model_cache(str(tree.get("file", "")), mesh)
	_mesh_verts = c["verts"]
	_mesh_idx = c["idx"]
	_wood_mat = _make_wood_material(c["bark"])
	var custom: Color = tree.get("custom", Color(0, 0, 0, 0))
	# lo stesso albero del bosco, disegnato allo stesso modo: MultiMesh di una sola
	# istanza con gli stessi dati (fase del vento, caso) dell'istanza originale
	_model = _one_instance(c["model"], custom, "Modello")
	if c["foot"] != null:
		# il piede (sotto la fascia): la corteccia del modello con le sue radici; resta col ceppo
		_one_instance(c["foot"], custom, "Piede")
	_band = Node3D.new()
	_band.name = "Fascia"
	add_child(_band)
	# finché il legno non è pronto non si vede niente di questo nodo: resta l'albero del bosco
	visible = false
	WorkerThreadPool.add_task(_build_grid)


static var _cache := {}


## Per ogni file di albero: il modello con la corteccia tagliata nella fascia
## (Y0..Y1, in metri veri: vale per tutte le scale), il solo piede, i vertici e
## gli indici del tronco per la misura, il materiale di corteccia d'origine.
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
## Blocchetti pronti da trasformare in mesh, pochi per fotogramma (niente scatti).
var _mesh_queue: Array = []
const MESHES_PER_FRAME := 6


## Forma del tronco presa dal modello: lo si taglia con PROF_K piani orizzontali
## fra Y0 e Y1 e per ogni sezione si registra, angolo per angolo (PROF_B settori),
## la distanza del contorno dal centro: il poligono vero del modello (EZ-Tree ha
## una decina di lati), non un cerchio. Fra due sezioni si interpola. Così la fascia
## SDF combacia col modello anche agli spigoli; lo shader riceve lo stesso profilo
## (texture) per capire dove sta la corteccia esterna.
## I pezzi di ramo che toccano un piano (abeti) si scartano perché troppo lontani.
const PROF_K := 12
const PROF_B := 96
var _prof_r := PackedFloat32Array() ## PROF_K * PROF_B raggi (metri)
var _prof_c := PackedVector2Array() ## PROF_K centri (metri)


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
		# una sezione non riuscita: si copia la vicina (o un cilindro, se mancano tutte)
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


## Una sezione del modello a quota yl (unità del modello): [centro, raggi per settore].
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
	# centro senza i punti lontani (rami), poi i punti ordinati per angolo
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
		# raggio = dove il raggio dal centro taglia il lato pa-pb del poligono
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


## Centro e raggio del profilo a quota y (sistema dell'albero) e angolo th.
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


## Punto dell'asse del tronco (midollo) alla quota y del sistema dell'albero, nel mondo.
func axis_world(y: float) -> Vector3:
	var c := center0 + lean * y
	return global_transform * Vector3(c.x, y, c.y)


func radius_at(y: float) -> float:
	return _radius_at(y)


func _radius_at(y: float) -> float:
	return lerpf(radius_base, radius_top, clampf((y - Y0) / (Y1 - Y0), -0.6, 1.6))


## Distanza firmata dal tronco intatto (negativa dentro): il profilo del modello.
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
	var cols: Array = WOOD_COLORS.get(species, WOOD_COLORS["faggio"])
	m.set_shader_parameter("sap_color", cols[0])
	m.set_shader_parameter("heart_color", cols[1])
	m.set_shader_parameter("late_color", cols[2])
	m.set_shader_parameter("lean", lean)
	m.set_shader_parameter("center0", center0)
	m.set_shader_parameter("radius_base", radius_base)
	m.set_shader_parameter("radius_top", radius_top)
	m.set_shader_parameter("band_y0", Y0)
	m.set_shader_parameter("band_y1", Y1)
	m.set_shader_parameter("ring_density", 70.0 if species == "quercia" else 95.0)
	m.set_shader_parameter("bark_thickness", 0.006 if species == "faggio" or species == "betulla" else 0.014)
	m.set_shader_parameter("model_scale", _scale)
	if bark_src != null:
		for p: String in ["bark_albedo", "bark_normal", "bark_arm"]:
			m.set_shader_parameter(p, bark_src.get_shader_parameter(p))
		m.set_shader_parameter("bark_tint", bark_src.get_shader_parameter("tint"))
		m.set_shader_parameter("bark_desat", bark_src.get_shader_parameter("desaturate"))
		for pair: Array in [["moss_amount", "moss_amount"], ["moss_color", "moss_color"], ["normal_strength", "normal_strength"]]:
			var v: Variant = bark_src.get_shader_parameter(pair[0])
			if v != null:
				m.set_shader_parameter(pair[1], v)
	return m


# --- Griglia SDF (in un thread) -------------------------------------------------------

func _build_grid() -> void:
	_measure_trunk(_mesh_verts, _mesh_idx)
	_mesh_verts = PackedVector3Array()
	_mesh_idx = PackedInt32Array()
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
	var all: Array[Vector3i] = []
	for cz in range(0, _nz - 1, CHUNK):
		for cy in range(0, _ny - 1, CHUNK):
			for cx in range(0, _nx - 1, CHUNK):
				all.append(Vector3i(cx, cy, cz))
	var meshes := _mesh_chunks(g, all)
	_apply_meshes.call_deferred(meshes, true)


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
		_mesh_queue.append(["fine"])
		return
	for c: Vector3i in meshes:
		var res: Array = meshes[c]
		var mi: MeshInstance3D = _chunks.get(c)
		if res.is_empty():
			if mi != null:
				mi.mesh = null
			continue
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = res[0]
		arrays[Mesh.ARRAY_NORMAL] = res[1]
		arrays[Mesh.ARRAY_INDEX] = res[2]
		var am := ArrayMesh.new()
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		if mi == null:
			mi = MeshInstance3D.new()
			mi.material_override = _wood_mat
			_band.add_child(mi)
			_chunks[c] = mi
		mi.mesh = am


## Trasforma in mesh qualche blocchetto della coda; finita la coda l'albero è pronto.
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
	# misure del tronco arrivate dal thread: anche lo shader le usa
	for pname: String in ["lean", "center0", "radius_base", "radius_top"]:
		_wood_mat.set_shader_parameter(pname, get(pname))
	if not _prof_r.is_empty():
		var ri := Image.create_from_data(PROF_B, PROF_K, false, Image.FORMAT_RF, _prof_r.to_byte_array())
		var cdata := PackedFloat32Array()
		for c in _prof_c:
			cdata.append(c.x)
			cdata.append(c.y)
		var ci := Image.create_from_data(PROF_K, 1, false, Image.FORMAT_RGF, cdata.to_byte_array())
		_wood_mat.set_shader_parameter("prof_radius", ImageTexture.create_from_image(ri))
		_wood_mat.set_shader_parameter("prof_center", ImageTexture.create_from_image(ci))
		_wood_mat.set_shader_parameter("use_profile", 1.0)
	state = "in_piedi"
	prepared.emit()
	if _want_reveal:
		reveal()


## Mostra l'albero da abbattere al posto di quello del bosco (appena è pronto).
func reveal() -> void:
	_want_reveal = true
	if state == "preparazione" or revealed:
		return
	revealed = true
	visible = true
	shown.emit()


## Torna "nascosto" (se non è mai stato colpito): rimane l'albero del bosco.
func conceal() -> void:
	_want_reveal = false
	if not revealed or hits > 0 or state != "in_piedi":
		return
	revealed = false
	visible = false


var revealed := false
var _want_reveal := false


func is_ready() -> bool:
	return state != "preparazione"


# --- Mira: dove entra la lama ---------------------------------------------------------

## Punto della superficie del legno colpito da un raggio (coordinate del mondo),
## o null. Marcia nella griglia (o nel tronco intatto se non è pronta).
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


## Distanza firmata in un punto (sistema dell'albero): trilineare nella griglia,
## il tronco intatto fuori dalla griglia.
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


## Dove entra davvero la lama: la lama segue il suo piano di colpo, quindi dal
## punto mirato si torna indietro lungo la traiettoria (orizzontale, o inclinata
## verso il basso) e si cerca il primo legno lungo di essa. Così i colpi dati in
## un taglio già aperto vanno in fondo al taglio, invece di mordere il labbro di
## sopra (che è quello che vede il raggio della vista).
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
	# si cerca il fondo del taglio un filo dal lato del truciolo (dentro
	# l'apertura), poi il colpo parte alla quota mirata a quella profondità
	var probe := (inv.basis * n).normalized() * side * 0.012
	var d := 0.0
	while d < 1.2:
		var dist := _sample(start + probe + tl * d)
		if dist < 0.002:
			return global_transform * (start + tl * d)
		d += clampf(dist * 0.8, 0.003, 0.02)
	return null


## Quota del punto nel sistema dell'albero (per dire "troppo in alto/basso").
func local_height(world_point: Vector3) -> float:
	return (global_transform.affine_inverse() * world_point).y


# --- Il colpo ---------------------------------------------------------------------------

## Un colpo d'ascia. point: dove la lama tocca il legno (mondo); swing: direzione
## del colpo (orizzontale, verso il tronco, mondo); tilt: inclinazione della lama in
## gradi (0 = colpo dritto, >0 = dall'alto verso il basso); power 0..1.
## Restituisce false se il colpo non si può dare (albero non pronto o già caduto).
func chop(point: Vector3, swing: Vector3, tilt_deg: float, power: float) -> bool:
	if state == "preparazione" or state == "cade" or state == "a_terra":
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


## In un thread: toglie il cuneo, ricostruisce i blocchetti toccati, analizza le fibre.
func _job(w: Dictionary) -> void:
	var g := _sdf # copia alla prima scrittura: il thread principale legge ancora la vecchia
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
	_sdf = g
	_apply_meshes(meshes, false)
	held_frac = float(an["frac"])
	hit_done.emit(an)
	if state == "in_piedi" or state == "scricchiola":
		if held_frac <= FALL_HELD:
			_start_fall(an)
		elif held_frac <= CREAK_HELD:
			state = "scricchiola"
			creaking.emit(clampf((CREAK_HELD - held_frac) / (CREAK_HELD - FALL_HELD), 0.0, 1.0))
	_next_job()


## Toglie il truciolo (un prisma triangolare) dalla griglia g. Restituisce il
## riquadro di voxel toccati.
##  - la lama entra lungo t (orizzontale e verso il tronco, inclinata di tilt
##    verso il basso) fino a una profondità D che dipende dalla forza;
##  - il filo della lama è orizzontale (e) e largo 2W;
##  - il legno che salta via sta dal lato aperto: sopra la lama nei colpi dritti
##    (la base della tacca), sotto nei colpi inclinati (il tetto della tacca);
##  - la "guancia" del truciolo forma un angolo BETA con la lama.
func _apply_wedge(g: PackedFloat32Array, w: Dictionary) -> AABB:
	var p0: Vector3 = w["p"]
	var s: Vector3 = w["s"]
	s.y = 0.0
	s = s.normalized()
	var tilt := deg_to_rad(float(w["tilt"]))
	var power := float(w["power"])
	var e := Vector3.UP.cross(s).normalized()
	var t := (s * cos(tilt) - Vector3.UP * sin(tilt)).normalized()
	var n := t.cross(e).normalized() # normale della lama
	if n.y < 0.0:
		n = -n
	var side := 1.0 if float(w["tilt"]) < 15.0 else -1.0 # da che parte salta il truciolo
	var bite: float = BITE.get(species, 1.0)
	var sweet := 1.15 if power > 0.72 and power < 0.95 else 1.0
	var depth := lerpf(0.022, 0.07, pow(clampf(power, 0.0, 1.0), 0.8)) * bite * sweet
	w["depth"] = depth
	const BETA := 0.6 # ~34°: guancia del truciolo
	var half_w := 0.065 # metà del filo della lama
	var cb := cos(BETA)
	var sb := sin(BETA)
	# il punto di partenza un poco fuori dal legno, così la lama "entra" davvero
	var start := p0 - t * 0.01
	var dmax := depth + 0.01
	var mouth := dmax * tan(BETA) + 0.01
	# riquadro (in voxel) che contiene il prisma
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
				var u := q.dot(t) # profondità lungo la lama
				var v := q.dot(n) * side # dal lato del truciolo
				var we := absf(q.dot(e)) - half_w
				# filo della lama un po' arrotondato agli estremi
				var chip := maxf(maxf(-v, u - dmax), maxf(v * cb + (u - dmax) * sb, we))
				var k := row + x
				var nd := maxf(g[k], -chip)
				if nd != g[k]:
					g[k] = nd
					touched = true
	if not touched:
		return AABB()
	return AABB(Vector3(x0, y0, z0), Vector3(x1 - x0, y1 - y0, z1 - z0))


## Le fibre verticali: quante tengono ancora (nessun buco nella fascia dei tagli).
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


# --- La caduta ----------------------------------------------------------------------------

func _start_fall(an: Dictionary) -> void:
	state = "cade"
	var rd: Vector2 = an["removed_dir"]
	var dir := Vector2(rd.x, rd.y)
	if dir.length() < 0.001:
		dir = lean if lean.length() > 0.001 else Vector2(1.0, 0.0)
	dir = dir.normalized()
	var face := dir
	# la cerniera guida: se è lunga e stretta, si cade perpendicolari a lei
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
		# spessore medio: area delle fibre intere / lunghezza della cerniera
		# (le poche fibre rimaste sui fianchi non la fanno sembrare spessa)
		var cell := VOXEL * 2.0
		hinge_thick = minf(pts.size() * cell * cell / maxf(hinge_len, 0.01), pmax - pmin + cell)
	elif lean.length() > 0.001:
		# niente cerniera: cade da dove pende, un po' verso la tacca
		dir = (dir * 0.4 + lean.normalized() * 0.6).normalized()
	var diam := float(an["radius"]) * 2.0
	report = {
		"colpi": hits,
		"tempo": Time.get_ticks_msec() / 1000.0 - _t_first,
		"cerniera_spessore": hinge_thick / maxf(diam, 0.01),
		"cerniera_lunghezza": hinge_len / maxf(diam, 0.01),
		"direzione_errore": rad_to_deg(acos(clampf(face.dot(dir), -1.0, 1.0))),
		"diametro": diam,
		"specie": species,
	}
	report.merge(_notch_report(face, float(an["radius"])))
	# la tacca arriva fin dove comincia la cerniera: il bordo anteriore delle fibre intere
	if pts.size() >= 3:
		var front := -1e9
		for p: Vector2 in pts:
			front = maxf(front, p.dot(face))
		report["tacca_profondita"] = clampf((float(an["radius"]) - front) / maxf(diam, 0.01), 0.0, 1.0)
	var dir3 := Vector3(dir.x, 0.0, dir.y)
	_fall_dir = (global_transform.basis * dir3).normalized()
	_fall_axis = Vector3.UP.cross(dir3).normalized()
	var split_y := float(an["cut_y"])
	var hinge3 := Vector3(hinge_c.x, split_y, hinge_c.y) + Vector3(center0.x + lean.x * split_y, 0.0, center0.y + lean.y * split_y)
	WorkerThreadPool.add_task(_split_job.bind(split_y, pts, hinge3))
	fell.emit(report)


## Profondità e apertura della tacca, misurate sulla griglia lungo la direzione
## della tacca (face): fin dove arriva il vuoto, e quanto è alta la bocca.
func _notch_report(face: Vector2, radius: float) -> Dictionary:
	var deepest := radius
	var mouth_lo := 1e9
	var mouth_hi := -1e9
	var steps := int(radius * 2.0 / VOXEL)
	for i in steps:
		var along := radius - i * VOXEL # dal bordo verso il centro e oltre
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
			break # la prima fibra intera: lì comincia la cerniera
	var depth := radius - deepest
	var mouth := maxf(mouth_hi - mouth_lo, 0.0)
	var angle := rad_to_deg(atan2(mouth, maxf(depth, 0.01)))
	return {"tacca_profondita": depth / maxf(radius * 2.0, 0.01), "tacca_apertura": angle}


## In un thread: divide la griglia in ceppo e fusto. Per ogni fibra verticale:
## il legno sopra il taglio va al fusto, quello sotto al ceppo; nelle fibre della
## cerniera lo strappo è a quota split_y, frastagliato (schegge).
func _split_job(split_y: float, held_pts: Array, hinge3: Vector3) -> void:
	var stem := _sdf.duplicate()
	var stump := _sdf.duplicate()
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
				if _sdf[x + y * _nx + z * _nx * _ny] > 0.0 and _trunk_sdf(p) < -0.004:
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
	# solo il legno collegato: il ceppo dal fondo, il fusto dalla cima; le schegge
	# rimaste senza appoggio diventano trucioli che cadono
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


## Tiene solo il legno collegato al fondo (ceppo) o alla cima (fusto) della griglia,
## seguendo i voxel pieni vicini (6 direzioni). Il resto si toglie; restituisce
## qualche punto dei pezzi tolti (per i trucioli).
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
	_stump.name = "Ceppo"
	add_child(_stump)
	_add_meshes(_stump, m_stump, Vector3.ZERO)
	# il fusto ruota attorno alla cerniera
	_stem = Node3D.new()
	_stem.name = "Fusto"
	_stem.position = hinge3
	add_child(_stem)
	_add_meshes(_stem, m_stem, -hinge3)
	remove_child(_model)
	_stem.add_child(_model)
	_model.position = -hinge3
	# collisione del ceppo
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
	# dinamica: baricentro a ~38% dell'altezza sopra la cerniera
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


## L'angolo a cui il fusto tocca terra: si prova a ruotarlo a passi e si guarda
## quando un punto del tronco o il fondo della chioma va sotto il terreno.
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
	if state == "cade":
		var g := 9.81 * 1.3 # la chioma pesa in alto: cade più deciso del bastone ideale
		var acc := g * _lever * sin(_theta) / _inertia
		# la cerniera frena un po' all'inizio (si piega, non si spezza subito)
		var hinge_brake := 0.6 * exp(-_theta * 6.0)
		_omega += (acc - hinge_brake * _omega) * delta
		_theta += _omega * delta
		if _theta >= _theta_land:
			_theta = _theta_land
			_impacts += 1
			if _impacts == 1:
				_on_first_impact(_omega)
				_omega = -_omega * 0.26 # rimbalza sui rami
			elif _impacts == 2 and absf(_omega) > 0.05:
				_omega = -_omega * 0.12
			else:
				_omega = 0.0
				state = "a_terra"
				_settle()
		# la chioma che si schiaccia fa ruotare un po' il fusto attorno al suo asse
		_roll = lerpf(_roll, _roll_goal, 1.0 - exp(-delta * 5.0))
		_stem.basis = Basis(_fall_axis, _theta) * Basis(Vector3.UP, _roll)
	elif state == "a_terra":
		_roll = lerpf(_roll, _roll_goal, 1.0 - exp(-delta * 5.0))
		_stem.basis = Basis(_fall_axis, _theta) * Basis(Vector3.UP, _roll)
		if absf(_roll - _roll_goal) < 0.001:
			set_process(false)


## Il primo colpo a terra: forza, punto d'impatto, rami spezzati, alberi presi in pieno.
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


## Rami spezzati dall'urto: bastoni con la fisica, che saltano via dalla chioma e
## restano a terra (un giorno: legna da raccogliere).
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


## Il fusto a terra: collisione semplice (capsula lungo il tronco).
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
