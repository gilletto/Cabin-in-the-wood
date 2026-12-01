extends RefCounted
## Costruisce via codice la casetta di tronchi attorno al banco: pareti di
## tronchi squadrati con la malta, pavimento e soffitto di assi, travi, porta,
## finestre sul crepuscolo, lanterna appesa, mensole e un tappeto davanti al camino.
## Niente modelli 3D: solo primitive e shader procedurali.
## Le collisioni stanno sul layer 1 (mondo statico).
## Tutte le mesh della casetta stanno sul layer visivo 2: il Sole del banco
## (acceso solo in modalità banco) non le usa per le ombre, così il soffitto non
## oscura il tavolo (vedi cabin.gd).

const PLANKS := preload("res://shaders/planks.gdshader")
const LOG_WALL := preload("res://shaders/level/log_wall.gdshader")
const RUG := preload("res://shaders/level/rug.gdshader")

const X0 := -4.0
const X1 := 4.0
const Z0 := -0.6 ## parete nord = parete dietro al banco
const Z1 := 6.0
const H := 2.6 ## altezza del soffitto
const ROWS := 10 ## file di tronchi per parete
const LOG_DEPTH := 0.09 ## quanto sporgono i tronchi verso l'interno
const SHELL_LAYER := 2
const BEAMS_Z := [0.75, 2.1, 3.9, 5.25]
const LANTERN_POS := Vector3(0.9, 2.03, 3.9)

## Aperture: [parete, u0, u1, fila_bassa, fila_alta (esclusa), tipo]
## (u = metri lungo la parete dal suo spigolo di partenza, vedi _walls()).
const OPENINGS := [
	["S", 1.05, 1.95, 0, 8, "porta"], # porta a x 2.05..2.95
	["N", 6.25, 7.05, 4, 8, "finestra"], # finestra a nord, lontana dal banco
	["E", 2.9, 3.75, 4, 8, "finestra"], # finestra a est
	["S", 5.6, 6.35, 4, 8, "finestra"], # finestrella a sud, verso il camino
	# dietro il petto del camino (z 2.25..3.75) niente tronchi: sporgerebbero di
	# LOG_DEPTH dentro il fondo del focolare; il petto copre il vuoto
	["W", 2.28, 3.72, 0, ROWS, "camino"],
]


static func row_height() -> float:
	return H / float(ROWS)


## Le quattro pareti: spigolo di partenza a terra, direzione lungo la parete,
## normale verso l'interno, lunghezza. Base (d, su, n) destrorsa.
static func _walls() -> Dictionary:
	return {
		"N": [Vector3(X0, 0, Z0), Vector3.RIGHT, Vector3.BACK, X1 - X0],
		"S": [Vector3(X1, 0, Z1), Vector3.LEFT, Vector3.FORWARD, X1 - X0],
		"E": [Vector3(X1, 0, Z0), Vector3.BACK, Vector3.LEFT, Z1 - Z0],
		"W": [Vector3(X0, 0, Z1), Vector3.FORWARD, Vector3.RIGHT, Z1 - Z0],
	}


## Crea tutto sotto `parent`. Restituisce i riferimenti utili a cabin.gd
## (luci da regolare con la qualità).
static func build(parent: Node3D) -> Dictionary:
	var root := Node3D.new()
	root.name = "CabinShell"
	parent.add_child(root)
	var out := {"root": root, "window_lights": [], "shadow_lights": []}
	var s := row_height()

	# pavimento di assi (il piano di collisione infinito è quello del banco)
	var floor_mat := _planks(0.16, Color(0.33, 0.25, 0.19), Color(0.2, 0.145, 0.1), 7.0)
	var fm := PlaneMesh.new()
	fm.size = Vector2(X1 - X0, Z1 - Z0)
	_mi(root, fm, Transform3D(Basis(), Vector3(0.0, 0.0, (Z0 + Z1) * 0.5)), floor_mat)

	# soffitto di assi, visto da sotto
	var ceil_mat := _planks(0.13, Color(0.36, 0.27, 0.19), Color(0.22, 0.16, 0.11), 21.0)
	var cm := PlaneMesh.new()
	cm.size = Vector2(X1 - X0, Z1 - Z0)
	_mi(root, cm, Transform3D(Basis(Vector3.RIGHT, PI), Vector3(0.0, H, (Z0 + Z1) * 0.5)), ceil_mat)
	_box_body(root, Vector3(X1 - X0 + 1.0, 0.3, Z1 - Z0 + 1.0), Transform3D(Basis(), Vector3(0.0, H + 0.15, (Z0 + Z1) * 0.5)))

	# travi del soffitto
	var beam_mat := _planks(1.0, Color(0.3, 0.2, 0.13), Color(0.17, 0.11, 0.07), 33.0, 0.5)
	var bm := BoxMesh.new()
	bm.size = Vector3(X1 - X0, 0.2, 0.15)
	for z: float in BEAMS_Z:
		_mi(root, bm, Transform3D(Basis(), Vector3(0.0, H - 0.1, z)), beam_mat)

	# pareti di tronchi con aperture
	var log_mat := ShaderMaterial.new()
	log_mat.shader = LOG_WALL
	var walls := _walls()
	var wall_seed := 0
	for key: String in walls:
		var w: Array = walls[key]
		var p0: Vector3 = w[0]
		var d: Vector3 = w[1]
		var n: Vector3 = w[2]
		var length: float = w[3]
		var frame := Node3D.new()
		frame.name = "Wall" + key
		frame.transform = Transform3D(Basis(d, Vector3.UP, n), p0)
		root.add_child(frame)
		var holes: Array[Vector4] = []
		for o: Array in OPENINGS:
			if o[0] == key:
				holes.append(Vector4(o[1], o[2], s * int(o[3]), s * int(o[4])))
		wall_seed += 1
		_mi(frame, _wall_mesh(length, holes, wall_seed * 101), Transform3D(), log_mat)
		# collisione: un blocco unico (le finestre non si attraversano comunque),
		# tranne attorno alla porta, che si apre e si attraversa
		var door_hole := Vector4.ZERO
		for o: Array in OPENINGS:
			if o[0] == key and o[5] == "porta":
				door_hole = Vector4(o[1], o[2], s * int(o[3]), s * int(o[4]))
		if door_hole == Vector4.ZERO:
			_box_body(frame, Vector3(length + 0.8, H + 0.4, 0.4), Transform3D(Basis(), Vector3(length * 0.5, H * 0.5, -0.15)))
		else:
			var left := door_hole.x + 0.4
			var right := length + 0.4 - door_hole.y
			_box_body(frame, Vector3(left, H + 0.4, 0.4), Transform3D(Basis(), Vector3(door_hole.x - left * 0.5, H * 0.5, -0.15)))
			_box_body(frame, Vector3(right, H + 0.4, 0.4), Transform3D(Basis(), Vector3(door_hole.y + right * 0.5, H * 0.5, -0.15)))
			var above := H + 0.2 - door_hole.w
			_box_body(frame, Vector3(door_hole.y - door_hole.x, above, 0.4),
				Transform3D(Basis(), Vector3((door_hole.x + door_hole.y) * 0.5, door_hole.w + above * 0.5, -0.15)))
		for o: Array in OPENINGS:
			if o[0] == key:
				var hole := Vector4(o[1], o[2], s * int(o[3]), s * int(o[4]))
				if o[5] == "porta":
					out["door"] = _door(frame, hole)
				elif o[5] == "finestra":
					out["window_lights"].append(_window(frame, hole))

	_lantern(root, out)
	_bench_sconce(root)
	_shelves(root)
	_side_table(root)
	var rug := MeshInstance3D.new()
	var rm := PlaneMesh.new()
	rm.size = Vector2(1.6, 1.2)
	var rug_mat := ShaderMaterial.new()
	rug_mat.shader = RUG
	rug.mesh = rm
	rug.material_override = rug_mat
	rug.transform = Transform3D(Basis(), Vector3(-2.15, 0.004, 2.8))
	rug.layers = SHELL_LAYER
	rug.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(rug)
	return out


# --- Pareti di tronchi -------------------------------------------------------------

## Tratti liberi di [0, length] in una fascia di altezza [ya, yb], tolte le aperture.
static func _segments(length: float, holes: Array[Vector4], ya: float, yb: float) -> Array[Vector2]:
	var segs: Array[Vector2] = [Vector2(0.0, length)]
	for h in holes:
		if h.z >= yb - 0.001 or h.w <= ya + 0.001:
			continue
		var next: Array[Vector2] = []
		for sg in segs:
			if h.y <= sg.x or h.x >= sg.y:
				next.append(sg)
				continue
			if h.x > sg.x + 0.001:
				next.append(Vector2(sg.x, h.x))
			if h.y < sg.y - 0.001:
				next.append(Vector2(h.y, sg.y))
		segs = next
	return segs


## Mesh di una parete nel suo sistema locale (x lungo la parete, y su, z verso
## l'interno, piano della parete a z = 0): mezzi tronchi ellittici + malta.
static func _wall_mesh(length: float, holes: Array[Vector4], seed_value: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var a := {"pos": PackedVector3Array(), "nrm": PackedVector3Array(), "uv": PackedVector2Array(),
		"uv2": PackedVector2Array(), "tan": PackedFloat32Array(), "idx": PackedInt32Array()}
	var s := row_height()
	var r := s * 0.5 - 0.012
	for i in ROWS:
		var yc := s * (i + 0.5)
		var log_rand := rng.randf()
		var ph := Vector2(rng.randf() * TAU, rng.randf() * TAU)
		var u_off := rng.randf_range(0.0, 20.0)
		for sg in _segments(length, holes, s * i, s * (i + 1)):
			_log_segment(a, sg.x, sg.y, yc, r, log_rand, ph, u_off)
	# malta tra le file (e sopra/sotto, contro pavimento e soffitto)
	for i in ROWS + 1:
		var ya := s * (i - 0.5) + r * 0.9 if i > 0 else -0.01
		var yb := s * (i + 0.5) - r * 0.9 if i < ROWS else H + 0.01
		for sg in _segments(length, holes, ya, yb):
			_quad(a, Vector3(sg.x, ya, 0.028), Vector3(sg.y, ya, 0.028), Vector3(sg.y, yb, 0.028), Vector3(sg.x, yb, 0.028),
				Vector3.BACK, Vector2(1.0, 1.0))
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = a["pos"]
	arr[Mesh.ARRAY_NORMAL] = a["nrm"]
	arr[Mesh.ARRAY_TANGENT] = a["tan"]
	arr[Mesh.ARRAY_TEX_UV] = a["uv"]
	arr[Mesh.ARRAY_TEX_UV2] = a["uv2"]
	arr[Mesh.ARRAY_INDEX] = a["idx"]
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return mesh


## Un mezzo tronco: profilo ellittico (altezza r, sporgenza variabile lungo il
## tronco: i tronchi veri non sono cilindri perfetti).
static func _log_segment(a: Dictionary, u0: float, u1: float, yc: float, r: float, log_rand: float,
		ph: Vector2, u_off: float) -> void:
	const NA := 10
	var nu := maxi(1, ceili((u1 - u0) / 0.35))
	var base := (a["pos"] as PackedVector3Array).size()
	for j in nu + 1:
		var u := lerpf(u0, u1, float(j) / nu)
		var depth := LOG_DEPTH * (1.0 + 0.1 * sin(u * 1.3 + ph.x) + 0.06 * sin(u * 3.7 + ph.y))
		var wob := 0.004 * sin(u * 0.9 + ph.y)
		for k in NA + 1:
			var ang := lerpf(-PI * 0.5, PI * 0.5, float(k) / NA)
			var p := Vector3(u, yc + wob * cos(ang) + r * sin(ang), depth * cos(ang))
			var nrm := Vector3(0.0, sin(ang) / r, cos(ang) / depth).normalized()
			a["pos"].append(p)
			a["nrm"].append(nrm)
			a["uv"].append(Vector2(u + u_off, float(k) / NA))
			a["uv2"].append(Vector2(log_rand, 0.0))
			a["tan"].append_array([1.0, 0.0, 0.0, 1.0])
	for j in nu:
		for k in NA:
			var i00 := base + j * (NA + 1) + k
			var i10 := i00 + NA + 1
			_tri(a, i00, i10, i10 + 1)
			_tri(a, i00, i10 + 1, i00 + 1)


static func _quad(a: Dictionary, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, n: Vector3, info: Vector2) -> void:
	var base := (a["pos"] as PackedVector3Array).size()
	for p in [p0, p1, p2, p3]:
		a["pos"].append(p)
		a["nrm"].append(n)
		a["uv"].append(Vector2(p.x, p.y))
		a["uv2"].append(info)
		a["tan"].append_array([1.0, 0.0, 0.0, 1.0])
	_tri(a, base, base + 1, base + 2)
	_tri(a, base, base + 2, base + 3)


## Triangolo con la faccia anteriore verso le normali dei vertici
## (Godot: faccia anteriore = ordine orario visto da davanti).
static func _tri(a: Dictionary, i0: int, i1: int, i2: int) -> void:
	var pos: PackedVector3Array = a["pos"]
	var nrm: PackedVector3Array = a["nrm"]
	var face := (pos[i1] - pos[i0]).cross(pos[i2] - pos[i0])
	if face.dot(nrm[i0] + nrm[i1] + nrm[i2]) > 0.0:
		a["idx"].append_array([i0, i2, i1])
	else:
		a["idx"].append_array([i0, i1, i2])


# --- Porta e finestre ----------------------------------------------------------------

## Asse di legno: lunga `len` lungo la fibra (fibre_axis), larga `width`, spessa
## `thick` lungo face_axis (la faccia in vista). Coordinate del genitore.
static func _board(parent: Node3D, center: Vector3, length: float, width: float, thick: float,
		fibre_axis: Vector3, face_axis: Vector3, mat: Material, shadows := true) -> MeshInstance3D:
	var bm := BoxMesh.new()
	bm.size = Vector3(length, thick, width)
	var x := fibre_axis.normalized()
	var y := face_axis.normalized()
	var b := Basis(x, y, x.cross(y))
	return _mi(parent, bm, Transform3D(b, center), mat, shadows)


static func _casing(frame: Node3D, hole: Vector4, mat: Material, with_bottom: bool) -> void:
	var cx := (hole.x + hole.y) * 0.5
	var hw := hole.y - hole.x
	var hh := hole.w - hole.z
	var z := 0.045
	_board(frame, Vector3(hole.x - 0.05, hole.z + hh * 0.5 + 0.04, z), hh + 0.18, 0.1, 0.1, Vector3.UP, Vector3.BACK, mat)
	_board(frame, Vector3(hole.y + 0.05, hole.z + hh * 0.5 + 0.04, z), hh + 0.18, 0.1, 0.1, Vector3.UP, Vector3.BACK, mat)
	_board(frame, Vector3(cx, hole.w + 0.06, z + 0.006), hw + 0.28, 0.12, 0.11, Vector3.RIGHT, Vector3.BACK, mat)
	# imbotti: rivestono lo spessore della parete dentro l'apertura
	var depth := 0.26
	var zr := -depth * 0.5 + 0.02
	_board(frame, Vector3(hole.x + 0.012, hole.z + hh * 0.5, zr), hh, depth, 0.024, Vector3.UP, Vector3.RIGHT, mat)
	_board(frame, Vector3(hole.y - 0.012, hole.z + hh * 0.5, zr), hh, depth, 0.024, Vector3.UP, Vector3.LEFT, mat)
	_board(frame, Vector3(cx, hole.w - 0.012, zr), hw, depth, 0.024, Vector3.RIGHT, Vector3.DOWN, mat)
	if with_bottom:
		# davanzale sporgente e grembiule sotto
		_board(frame, Vector3(cx, hole.z - 0.005, 0.05), hw + 0.3, 0.2, 0.04, Vector3.RIGHT, Vector3.UP, mat)
		_board(frame, Vector3(cx, hole.z - 0.075, 0.04), hw + 0.16, 0.1, 0.09, Vector3.RIGHT, Vector3.BACK, mat)
		_board(frame, Vector3(cx, hole.z + 0.012, zr - 0.02), hw, depth, 0.024, Vector3.RIGHT, Vector3.UP, mat)


static func _window(frame: Node3D, hole: Vector4) -> OmniLight3D:
	var trim := _planks(1.0, Color(0.36, 0.25, 0.16), Color(0.22, 0.15, 0.09), 51.0 + hole.x, 0.5)
	_casing(frame, hole, trim, true)
	var cx := (hole.x + hole.y) * 0.5
	var cy := (hole.z + hole.w) * 0.5
	var hw := hole.y - hole.x
	var hh := hole.w - hole.z
	var zs := -0.13
	# telaio dell'anta e croce a quattro vetri
	var sash := _planks(1.0, Color(0.3, 0.21, 0.13), Color(0.19, 0.13, 0.08), 77.0 + hole.x, 0.5)
	var t := 0.05
	_board(frame, Vector3(hole.x + 0.024 + t * 0.5, cy, zs), hh - 0.05, 0.05, t, Vector3.UP, Vector3.RIGHT, sash)
	_board(frame, Vector3(hole.y - 0.024 - t * 0.5, cy, zs), hh - 0.05, 0.05, t, Vector3.UP, Vector3.RIGHT, sash)
	_board(frame, Vector3(cx, hole.w - 0.024 - t * 0.5, zs), hw - 0.05, 0.05, t, Vector3.RIGHT, Vector3.UP, sash)
	_board(frame, Vector3(cx, hole.z + 0.024 + t * 0.5, zs), hw - 0.05, 0.05, t, Vector3.RIGHT, Vector3.UP, sash)
	_board(frame, Vector3(cx, cy, zs), hh - 0.1, 0.035, 0.028, Vector3.UP, Vector3.RIGHT, sash)
	_board(frame, Vector3(cx, cy, zs), hw - 0.1, 0.035, 0.028, Vector3.RIGHT, Vector3.UP, sash)
	# vetro: appena visibile, con un filo di riflesso delle luci
	var glass := StandardMaterial3D.new()
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.albedo_color = Color(0.55, 0.62, 0.68, 0.1)
	glass.roughness = 0.06
	glass.metallic_specular = 0.7
	var gm := QuadMesh.new()
	gm.size = Vector2(hw - 0.06, hh - 0.06)
	var g := _mi(frame, gm, Transform3D(Basis(), Vector3(cx, cy, zs - 0.005)), glass, false)
	g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# luce fredda del crepuscolo che entra
	var l := OmniLight3D.new()
	l.light_color = Color(0.42, 0.52, 0.85)
	l.light_energy = 0.32
	l.omni_range = 2.6
	l.omni_attenuation = 1.4
	l.shadow_enabled = false
	l.light_specular = 0.2
	l.position = Vector3(cx, cy + 0.1, 0.35)
	frame.add_child(l)
	return l


## La porta: l'anta e la sua ferramenta stanno sotto un perno sul lato dei
## cardini (hole.y, dove arrivano le bandelle) e si apre verso l'interno
## ruotando il perno (vedi cabin.gd). Restituisce il perno.
static func _door(frame: Node3D, hole: Vector4) -> Node3D:
	var trim := _planks(1.0, Color(0.34, 0.24, 0.15), Color(0.2, 0.14, 0.09), 61.0, 0.5)
	_casing(frame, hole, trim, false)
	var hw := hole.y - hole.x
	var hh := hole.w - hole.z
	var pivot := Node3D.new()
	pivot.name = "DoorPivot"
	pivot.position = Vector3(hole.y - 0.008, 0.0, -0.07)
	pivot.set_meta("width", hw)
	pivot.set_meta("height", hh)
	frame.add_child(pivot)
	# da qui in poi le coordinate sono relative al perno
	var leaf := Node3D.new()
	leaf.name = "Leaf"
	leaf.position = -pivot.position
	pivot.add_child(leaf)
	frame = leaf
	var cx := (hole.x + hole.y) * 0.5
	# anta di assi verticali
	var door_mat := _planks(0.15, Color(0.38, 0.26, 0.16), Color(0.24, 0.16, 0.1), 63.0)
	_board(frame, Vector3(cx, hh * 0.5, -0.07), hh - 0.012, hw - 0.012, 0.05, Vector3.UP, Vector3.BACK, door_mat)
	# traverse e saetta (il "Z" delle porte di baita)
	var ledge := _planks(1.0, Color(0.33, 0.22, 0.14), Color(0.2, 0.13, 0.08), 67.0, 0.5)
	var y_lo := 0.32
	var y_hi := hh - 0.38
	_board(frame, Vector3(cx, y_lo, -0.033), hw - 0.1, 0.13, 0.025, Vector3.RIGHT, Vector3.BACK, ledge)
	_board(frame, Vector3(cx, y_hi, -0.033), hw - 0.1, 0.13, 0.025, Vector3.RIGHT, Vector3.BACK, ledge)
	var a := Vector3(hole.x + 0.1, y_lo + 0.07, -0.033)
	var b := Vector3(hole.y - 0.1, y_hi - 0.07, -0.033)
	_board(frame, (a + b) * 0.5, a.distance_to(b), 0.11, 0.024, b - a, Vector3.BACK, ledge)
	# ferramenta: bandelle, anello e chiavistello
	var iron := _iron()
	for y: float in [y_lo, y_hi]:
		var bm := BoxMesh.new()
		bm.size = Vector3(0.42, 0.04, 0.006)
		_mi(frame, bm, Transform3D(Basis(), Vector3(hole.y - 0.23, y, -0.018)), iron)
	var plate := BoxMesh.new()
	plate.size = Vector3(0.07, 0.11, 0.008)
	_mi(frame, plate, Transform3D(Basis(), Vector3(hole.x + 0.12, 1.02, -0.04)), iron)
	var ring := TorusMesh.new()
	ring.inner_radius = 0.034
	ring.outer_radius = 0.042
	ring.rings = 16
	ring.ring_segments = 8
	_mi(frame, ring, Transform3D(Basis(Vector3.RIGHT, PI * 0.5).rotated(Vector3.RIGHT, 0.25), Vector3(hole.x + 0.12, 0.965, -0.028)), iron)
	var bar := BoxMesh.new()
	bar.size = Vector3(0.22, 0.018, 0.012)
	_mi(frame, bar, Transform3D(Basis(), Vector3(hole.x + 0.16, 1.1, -0.03)), iron)
	# maniglia anche fuori
	var pull := TorusMesh.new()
	pull.inner_radius = 0.03
	pull.outer_radius = 0.038
	pull.rings = 16
	pull.ring_segments = 8
	_mi(frame, pull, Transform3D(Basis(Vector3.RIGHT, PI * 0.5).rotated(Vector3.RIGHT, -0.25), Vector3(hole.x + 0.12, 0.965, -0.112)), iron)
	var plate_out := BoxMesh.new()
	plate_out.size = Vector3(0.07, 0.11, 0.008)
	_mi(frame, plate_out, Transform3D(Basis(), Vector3(hole.x + 0.12, 1.02, -0.1)), iron)
	# collisione dell'anta (si muove col perno) e area per aprirla e chiuderla
	var body := AnimatableBody3D.new()
	body.name = "DoorBody"
	body.sync_to_physics = false
	body.collision_layer = 1
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(hw - 0.02, hh - 0.02, 0.06)
	cs.shape = box
	cs.position = Vector3(cx, hh * 0.5, -0.07)
	body.add_child(cs)
	frame.add_child(body)
	var area := Area3D.new()
	area.name = "DoorArea"
	area.collision_layer = 32
	area.collision_mask = 0
	area.monitoring = false
	area.monitorable = true
	area.add_to_group("interact_door")
	area.set_meta("prompt", "E — Apri la porta")
	var acs := CollisionShape3D.new()
	var abox := BoxShape3D.new()
	abox.size = Vector3(hw, hh, 0.3)
	acs.shape = abox
	acs.position = Vector3(cx, hh * 0.5, -0.07)
	area.add_child(acs)
	frame.add_child(area)
	return frame.get_parent() as Node3D


# --- Luci e arredi -------------------------------------------------------------------

static func _lantern(root: Node3D, out: Dictionary) -> void:
	var lan := Node3D.new()
	lan.name = "Lantern"
	lan.position = LANTERN_POS
	root.add_child(lan)
	var iron := _iron()
	var beam_bottom := H - 0.2 - LANTERN_POS.y
	var chain := CylinderMesh.new()
	chain.top_radius = 0.005
	chain.bottom_radius = 0.005
	chain.height = beam_bottom - 0.16
	chain.radial_segments = 6
	_mi(lan, chain, Transform3D(Basis(), Vector3(0.0, 0.16 + chain.height * 0.5, 0.0)), iron, false)
	var hook := TorusMesh.new()
	hook.inner_radius = 0.012
	hook.outer_radius = 0.018
	_mi(lan, hook, Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0.0, 0.155, 0.0)), iron, false)
	var cap := CylinderMesh.new()
	cap.top_radius = 0.018
	cap.bottom_radius = 0.085
	cap.height = 0.07
	cap.radial_segments = 16
	# niente ombre dalle parti della lanterna: con la luce dentro farebbero
	# macchie nere enormi su pavimento e soffitto (la fiamma vera è larga e le sfuma)
	_mi(lan, cap, Transform3D(Basis(), Vector3(0.0, 0.11, 0.0)), iron, false)
	var base := CylinderMesh.new()
	base.top_radius = 0.078
	base.bottom_radius = 0.068
	base.height = 0.03
	base.radial_segments = 16
	_mi(lan, base, Transform3D(Basis(), Vector3(0.0, -0.095, 0.0)), iron, false)
	var bar := BoxMesh.new()
	bar.size = Vector3(0.008, 0.17, 0.008)
	for i in 4:
		var ang := TAU * (i + 0.5) / 4.0
		_mi(lan, bar, Transform3D(Basis(), Vector3(cos(ang) * 0.068, 0.0, sin(ang) * 0.068)), iron, false)
	var glass := StandardMaterial3D.new()
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.albedo_color = Color(1.0, 0.85, 0.65, 0.12)
	glass.emission_enabled = true
	glass.emission = Color(1.0, 0.62, 0.3)
	glass.emission_energy_multiplier = 0.35
	glass.roughness = 0.1
	var gm := CylinderMesh.new()
	gm.top_radius = 0.062
	gm.bottom_radius = 0.062
	gm.height = 0.17
	gm.radial_segments = 20
	var g := _mi(lan, gm, Transform3D(), glass, false)
	g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var flame := _mi(lan, _flame_mesh(0.011, 0.045), Transform3D(Basis(), Vector3(0.0, -0.025, 0.0)), _flame_mat(9.0), false)
	flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var l := OmniLight3D.new()
	l.name = "LanternLight"
	l.light_color = Color(1.0, 0.7, 0.42)
	l.light_energy = 1.6
	l.omni_range = 7.0
	l.omni_attenuation = 1.15
	l.shadow_enabled = true
	l.shadow_bias = 0.06
	l.shadow_normal_bias = 1.5
	l.position = Vector3(0.0, -0.01, 0.0)
	lan.add_child(l)
	out["lantern"] = l
	out["lantern_node"] = lan
	out["lantern_flame"] = flame
	out["shadow_lights"].append(l)


## Lumino a muro sopra il banco: dà corpo alla luce "Lamp" del banco
## (OmniLight3D in (0.55, 1.5, -0.3) nella scena del banco).
static func _bench_sconce(root: Node3D) -> void:
	var iron := _iron()
	var p := Vector3(0.55, 1.5, -0.3)
	var arm := BoxMesh.new()
	arm.size = Vector3(0.018, 0.018, 0.27)
	_mi(root, arm, Transform3D(Basis(), Vector3(p.x, p.y - 0.13, -0.43)), iron, false)
	var plate := BoxMesh.new()
	plate.size = Vector3(0.08, 0.14, 0.01)
	_mi(root, plate, Transform3D(Basis(), Vector3(p.x, p.y - 0.11, Z0 + LOG_DEPTH + 0.005)), iron, false)
	var cup := CylinderMesh.new()
	cup.top_radius = 0.045
	cup.bottom_radius = 0.03
	cup.height = 0.04
	_mi(root, cup, Transform3D(Basis(), Vector3(p.x, p.y - 0.1, p.z)), _std(Color(0.5, 0.36, 0.18), 0.4, 0.8), false)
	var glass := StandardMaterial3D.new()
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.albedo_color = Color(1.0, 0.9, 0.75, 0.1)
	glass.roughness = 0.05
	glass.emission_enabled = true
	glass.emission = Color(1.0, 0.6, 0.3)
	glass.emission_energy_multiplier = 0.25
	var ch := CylinderMesh.new()
	ch.top_radius = 0.022
	ch.bottom_radius = 0.034
	ch.height = 0.14
	var c := _mi(root, ch, Transform3D(Basis(), Vector3(p.x, p.y - 0.01, p.z)), glass, false)
	c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var f := _mi(root, _flame_mesh(0.008, 0.032), Transform3D(Basis(), Vector3(p.x, p.y - 0.045, p.z)), _flame_mat(8.0), false)
	f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


static func _shelves(root: Node3D) -> void:
	var board := _planks(1.0, Color(0.37, 0.26, 0.17), Color(0.22, 0.15, 0.09), 91.0, 0.5)
	var iron := _iron()
	# mensola sulla parete est, accanto alla finestra
	var east := Node3D.new()
	east.name = "ShelfEast"
	east.transform = Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(X1 - LOG_DEPTH - 0.11, 1.52, 1.45))
	root.add_child(east)
	_shelf(east, 1.1, board, iron)
	_jar(east, Vector3(-0.42, 0.0, 0.0), 0.045, 0.14, Color(0.75, 0.42, 0.08)) # miele
	_jar(east, Vector3(-0.3, 0.0, 0.02), 0.04, 0.12, Color(0.45, 0.06, 0.07)) # marmellata
	_jar(east, Vector3(-0.19, 0.0, -0.01), 0.05, 0.16, Color(0.55, 0.45, 0.28)) # legumi
	_books(east, Vector3(0.05, 0.0, 0.0), 5, 91)
	_bowl(east, Vector3(0.38, 0.0, 0.0))
	# mensola sulla parete nord, lontana dal banco
	var north := Node3D.new()
	north.name = "ShelfNorth"
	north.transform = Transform3D(Basis(), Vector3(-2.55, 1.58, Z0 + LOG_DEPTH + 0.11))
	root.add_child(north)
	_shelf(north, 1.0, board, iron)
	_books(north, Vector3(-0.32, 0.0, 0.0), 4, 17)
	_jar(north, Vector3(-0.02, 0.0, 0.0), 0.055, 0.1, Color(0.3, 0.32, 0.3)) # barattolo di latta
	var spoon_mat := _std(Color(0.62, 0.46, 0.3), 0.6)
	for i in 3:
		# cucchiai intagliati, appoggiati in un vasetto
		var sp := CapsuleMesh.new()
		sp.radius = 0.008
		sp.height = 0.2
		_mi(north, sp, Transform3D(Basis(Vector3.BACK, (i - 1) * 0.22), Vector3(0.22 + (i - 1) * 0.012, 0.13, 0.0)), spoon_mat, false)
	_jar(north, Vector3(0.22, 0.0, 0.0), 0.035, 0.09, Color(0.5, 0.3, 0.2))
	_bowl(north, Vector3(0.38, 0.0, 0.0))


static func _shelf(parent: Node3D, width: float, board: Material, iron: Material) -> void:
	var bm := BoxMesh.new()
	bm.size = Vector3(width, 0.03, 0.22)
	_mi(parent, bm, Transform3D(Basis(), Vector3(0.0, -0.015, 0.0)), board)
	for sx: float in [-width * 0.36, width * 0.36]:
		var br := BoxMesh.new()
		br.size = Vector3(0.02, 0.16, 0.02)
		_mi(parent, br, Transform3D(Basis(), Vector3(sx, -0.1, -0.09)), iron)
		var arm := BoxMesh.new()
		arm.size = Vector3(0.02, 0.02, 0.2)
		_mi(parent, arm, Transform3D(Basis(Vector3.RIGHT, 0.6), Vector3(sx, -0.08, -0.03)), iron)


static func _jar(parent: Node3D, pos: Vector3, radius: float, height: float, fill: Color) -> void:
	var body := CylinderMesh.new()
	body.top_radius = radius
	body.bottom_radius = radius
	body.height = height
	body.radial_segments = 16
	var m := _std(fill, 0.25)
	m.metallic_specular = 0.7
	_mi(parent, body, Transform3D(Basis(), pos + Vector3(0.0, height * 0.5, 0.0)), m)
	var lid := CylinderMesh.new()
	lid.top_radius = radius * 0.85
	lid.bottom_radius = radius * 0.9
	lid.height = 0.018
	lid.radial_segments = 16
	_mi(parent, lid, Transform3D(Basis(), pos + Vector3(0.0, height + 0.009, 0.0)), _std(Color(0.42, 0.3, 0.2), 0.6), false)


static func _books(parent: Node3D, pos: Vector3, count: int, seed_value: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var x := pos.x
	var colors := [Color(0.35, 0.1, 0.08), Color(0.12, 0.2, 0.15), Color(0.4, 0.3, 0.16), Color(0.15, 0.15, 0.25), Color(0.45, 0.38, 0.3)]
	for i in count:
		var w := rng.randf_range(0.025, 0.045)
		var h := rng.randf_range(0.15, 0.22)
		var d := rng.randf_range(0.12, 0.16)
		var bm := BoxMesh.new()
		bm.size = Vector3(w, h, d)
		var tilt := 0.0
		if i == count - 1:
			tilt = 0.25 # l'ultimo appoggiato di sbieco
		_mi(parent, bm, Transform3D(Basis(Vector3.BACK, tilt), Vector3(x + w * 0.5 + tilt * h * 0.5, pos.y + h * 0.5 * cos(tilt), pos.z)),
			_std(colors[rng.randi() % colors.size()] * rng.randf_range(0.8, 1.1), 0.75))
		x += w + 0.004


static func _bowl(parent: Node3D, pos: Vector3) -> void:
	var sm := SphereMesh.new()
	sm.radius = 0.07
	sm.height = 0.07
	sm.is_hemisphere = true
	sm.radial_segments = 20
	_mi(parent, sm, Transform3D(Basis(Vector3.RIGHT, PI), pos + Vector3(0.0, 0.07, 0.0)), _std(Color(0.55, 0.38, 0.22), 0.45))


## Tavolino tondo accanto alla sedia del camino, con tazza e candela.
static func _side_table(root: Node3D) -> void:
	var t := Node3D.new()
	t.name = "SideTable"
	t.position = Vector3(-2.45, 0.0, 1.95)
	root.add_child(t)
	var wood := _planks(1.0, Color(0.36, 0.25, 0.16), Color(0.21, 0.14, 0.09), 111.0, 0.5)
	var top := CylinderMesh.new()
	top.top_radius = 0.24
	top.bottom_radius = 0.24
	top.height = 0.035
	top.radial_segments = 28
	_mi(t, top, Transform3D(Basis(), Vector3(0.0, 0.56, 0.0)), wood)
	for i in 3:
		var ang := TAU * i / 3.0
		var leg := CylinderMesh.new()
		leg.top_radius = 0.018
		leg.bottom_radius = 0.014
		leg.height = 0.56
		var foot := Vector3(cos(ang) * 0.2, 0.0, sin(ang) * 0.2)
		var head := Vector3(cos(ang) * 0.12, 0.545, sin(ang) * 0.12)
		var b := Basis(Quaternion(Vector3.UP, (head - foot).normalized()))
		_mi(t, leg, Transform3D(b, (head + foot) * 0.5), wood)
	var cup := CylinderMesh.new()
	cup.top_radius = 0.042
	cup.bottom_radius = 0.035
	cup.height = 0.09
	_mi(t, cup, Transform3D(Basis(), Vector3(0.08, 0.623, 0.06)), _std(Color(0.55, 0.22, 0.12), 0.35))
	var candle := CylinderMesh.new()
	candle.top_radius = 0.016
	candle.bottom_radius = 0.017
	candle.height = 0.08
	_mi(t, candle, Transform3D(Basis(), Vector3(-0.08, 0.618, -0.05)), _std(Color(0.9, 0.85, 0.72), 0.5))
	var holder := CylinderMesh.new()
	holder.top_radius = 0.04
	holder.bottom_radius = 0.045
	holder.height = 0.012
	_mi(t, holder, Transform3D(Basis(), Vector3(-0.08, 0.584, -0.05)), _iron())
	var f := _mi(t, _flame_mesh(0.006, 0.024), Transform3D(Basis(), Vector3(-0.08, 0.672, -0.05)), _flame_mat(7.0), false)
	f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 0.24
	cyl.height = 0.6
	cs.shape = cyl
	cs.position = Vector3(0.0, 0.3, 0.0)
	body.add_child(cs)
	t.add_child(body)


# --- Utilità --------------------------------------------------------------------------

static func _mi(parent: Node3D, mesh: Mesh, xform: Transform3D, mat: Material, shadows := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.transform = xform
	mi.layers = SHELL_LAYER
	if not shadows:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


static func _box_body(parent: Node3D, size: Vector3, xform: Transform3D) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.transform = xform
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	body.add_child(cs)
	parent.add_child(body)
	return body


static func _planks(width: float, light: Color, dark: Color, seed_value: float, offset := 0.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = PLANKS
	m.set_shader_parameter("plank_width", width)
	m.set_shader_parameter("plank_offset", offset)
	m.set_shader_parameter("light_color", light)
	m.set_shader_parameter("dark_color", dark)
	m.set_shader_parameter("seed", seed_value)
	return m


static func _std(c: Color, rough: float, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	return m


static func _iron() -> StandardMaterial3D:
	var m := _std(Color(0.07, 0.065, 0.06), 0.55, 0.65)
	return m


## Fiammella: una goccia (sfera allungata) che emette in HDR, così il bagliore la prende.
static func _flame_mesh(radius: float, height: float) -> SphereMesh:
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = height
	sm.radial_segments = 10
	sm.rings = 6
	return sm


static func _flame_mat(energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.0, 0.0, 0.0)
	m.roughness = 1.0
	m.metallic_specular = 0.0
	m.emission_enabled = true
	m.emission = Color(1.0, 0.62, 0.25)
	m.emission_energy_multiplier = energy
	return m
