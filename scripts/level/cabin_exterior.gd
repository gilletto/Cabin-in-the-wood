extends RefCounted
## L'esterno della casetta, visto dal bosco: tronchi tondi che sporgono agli
## angoli (incastro a sella, file sfalsate di mezzo tronco tra pareti lunghe e
## corte), timpani di tronchi sotto il tetto a due falde con le scandole, trave
## di colmo e arcarecci che escono dai timpani, basamento di pietre a secco,
## comignolo di pietra sul lato ovest (fuori dal camino), scalino davanti alla porta.
## L'interno lo costruisce cabin_builder.gd: qui solo ciò che sta fuori dal filo
## esterno delle pareti (z locale < 0 nel sistema di ogni parete).
## Mesh sul layer visivo 2 come il resto della casetta; collisioni sul layer 1.

const CB := preload("res://scripts/level/cabin_builder.gd")
const LOG_WALL := preload("res://shaders/level/log_wall.gdshader")
const LOG_END := preload("res://shaders/level/log_end.gdshader")
const SHINGLES := preload("res://shaders/level/roof_shingles.gdshader")
const MASONRY := preload("res://shaders/level/stone_masonry.gdshader")

const T := 0.24 ## spessore della parete: filo esterno a z locale = -T
const LOG_OUT := 0.1 ## quanto sporgono i tronchi fuori dal filo esterno
const CORNER_EXT := 0.34 ## sporgenza dei tronchi oltre lo spigolo esterno
const PITCH := deg_to_rad(38.0)
const EAVE_OV := 0.5 ## sporto di gronda (oltre i tronchi)
const GABLE_OV_E := 0.5 ## sporto del tetto sul timpano est
const GABLE_OV_W := 0.18 ## a ovest poco: c'è il comignolo
const ROOF_THICK := 0.12
const PLINTH_TOP := -0.02
const PLINTH_BOTTOM := -0.9
const PLINTH_OUT := 0.17 ## quanto il basamento esce dal filo esterno
## Comignolo (coordinate del mondo): base larga contro la parete ovest, poi la canna.
const CHIMNEY_X0 := -5.25
const CHIMNEY_Z := Vector2(2.18, 3.82)
const CHIMNEY_SHOULDER := 3.9
const FLUE_X := Vector2(-5.1, -4.5)
const FLUE_Z := Vector2(2.6, 3.4)


## Linea di gronda: quota dell'intradosso del tetto sul filo esterno dei tronchi.
static func eave_y() -> float:
	return CB.H


static func z_mid() -> float:
	return (CB.Z0 + CB.Z1) * 0.5


## Quota dell'intradosso del tetto a una certa z del mondo.
static func roof_under_y(z: float) -> float:
	var z_e := CB.Z0 - T - LOG_OUT
	return eave_y() + (absf(z_mid() - z_e) - absf(z - z_mid())) * tan(PITCH)


static func ridge_y() -> float:
	return roof_under_y(z_mid())


static func build(parent: Node3D) -> Dictionary:
	var root := Node3D.new()
	root.name = "CabinExterior"
	parent.add_child(root)
	var log_mat := ShaderMaterial.new()
	log_mat.shader = LOG_WALL
	var end_mat := ShaderMaterial.new()
	end_mat.shader = LOG_END
	var walls := CB._walls()
	var s := CB.row_height()
	var seed_value := 500
	for key: String in walls:
		var w: Array = walls[key]
		var p0: Vector3 = w[0]
		var d: Vector3 = w[1]
		var n: Vector3 = w[2]
		var length: float = w[3]
		var frame := Node3D.new()
		frame.name = "Outer" + key
		frame.transform = Transform3D(Basis(d, Vector3.UP, n), p0)
		root.add_child(frame)
		var holes: Array[Vector4] = []
		for o: Array in CB.OPENINGS:
			if o[0] == key:
				var lo := s * int(o[3])
				var hi := s * int(o[4])
				# sulle pareti corte le file sono sfalsate di mezzo tronco: l'apertura
				# fuori si allarga di mezza fila (la coprono davanzale e architrave)
				if key in ["E", "W"] and o[5] != "camino":
					lo -= s * 0.5
					hi += s * 0.5
				holes.append(Vector4(o[1], o[2], lo, hi))
		seed_value += 7
		var gable := key in ["E", "W"]
		var meshes := _outer_wall(length, holes, seed_value, gable)
		CB._mi(frame, meshes[0], Transform3D(), log_mat)
		CB._mi(frame, meshes[1], Transform3D(), end_mat)
		for o: Array in CB.OPENINGS:
			if o[0] == key and o[5] != "camino":
				var hole := Vector4(o[1], o[2], s * int(o[3]), s * int(o[4]))
				_outer_trim(frame, hole, o[5] == "porta", gable)
	_occluders(root)
	_beams(root, log_mat, end_mat)
	_roof(root)
	_plinth(root)
	_chimney(root)
	_door_step(root)
	return {"root": root}


# --- Pareti di tronchi viste da fuori ---------------------------------------------

## Mesh dei tronchi esterni di una parete nel sistema della parete (x lungo la
## parete dallo spigolo interno, z verso l'interno): [legno, teste dei tronchi].
## Sulle pareti corte (gable) le file sono sfalsate di mezza fila e proseguono
## nel timpano, sempre più corte sotto le falde.
static func _outer_wall(length: float, holes: Array[Vector4], seed_value: int, gable: bool) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var a := _arrays()
	var caps := _arrays()
	var s := CB.row_height()
	var r := s * 0.5 - 0.012
	var u_mid := length * 0.5
	var i := 0
	while true:
		var yc := s * (i + 0.5) if not gable else s * i
		if not gable and i >= CB.ROWS:
			break
		var log_rand := rng.randf()
		var ph := Vector2(rng.randf() * TAU, rng.randf() * TAU)
		var u_off := rng.randf_range(0.0, 20.0)
		var u0 := -T - CORNER_EXT - rng.randf_range(0.0, 0.05)
		var u1 := length + T + CORNER_EXT + rng.randf_range(0.0, 0.05)
		var in_gable := gable and yc + r > CB.H + 0.02
		if in_gable:
			# timpano: il tronco finisce sotto la falda (z del mondo = u, a meno
			# dell'orientamento: il timpano è simmetrico attorno a u_mid)
			var top := yc + r
			var half := (ridge_y() - top) / tan(PITCH)
			if half < 0.25:
				break
			u0 = u_mid - half
			u1 = u_mid + half
		var segs: Array[Vector2] = [Vector2(u0, u1)]
		if not in_gable:
			segs = _cut(segs, holes, yc - s * 0.5, yc + s * 0.5)
		for sg in segs:
			_log(a, sg.x, sg.y, yc, r, log_rand, ph, u_off, -1.0)
			# oltre gli spigoli il tronco è libero: anche la metà verso l'interno
			if sg.x < -T:
				_log(a, sg.x, minf(-T + 0.02, sg.y), yc, r, log_rand, ph, u_off, 1.0)
				_cap(caps, sg.x, yc, r, -1.0, log_rand)
			if sg.y > length + T:
				_log(a, maxf(length + T - 0.02, sg.x), sg.y, yc, r, log_rand, ph, u_off, 1.0)
				_cap(caps, sg.y, yc, r, 1.0, log_rand)
			if in_gable:
				# teste tagliate in verticale sotto le falde (dentro lo sporto, poco viste)
				_cap(caps, sg.x, yc, r, -1.0, log_rand)
				_cap(caps, sg.y, yc, r, 1.0, log_rand)
		i += 1
		if i > 60:
			break
	# malta tra le file, solo dove ci sono tronchi su entrambi i lati
	var i_max := i
	for k in i_max:
		var yb := (s * (k + 0.5) if not gable else s * k) + r * 0.9
		var yt := yb + s - 2.0 * r * 0.9
		var ua := 0.0 - T
		var ub := length + T
		if gable and yt > CB.H:
			var half := (ridge_y() - (yt + s)) / tan(PITCH)
			if half < 0.3:
				break
			ua = u_mid - half
			ub = u_mid + half
		var segs: Array[Vector2] = [Vector2(ua, ub)]
		segs = _cut(segs, holes, yb, yt)
		for sg in segs:
			CB._quad(a, Vector3(sg.x, yb, -T - 0.028), Vector3(sg.y, yb, -T - 0.028),
				Vector3(sg.y, yt, -T - 0.028), Vector3(sg.x, yt, -T - 0.028), Vector3.FORWARD, Vector2(1.0, 1.0))
	return [_commit(a), _commit(caps)]


## Tratti di [u0, u1] liberi dalle aperture nella fascia [ya, yb].
static func _cut(segs: Array[Vector2], holes: Array[Vector4], ya: float, yb: float) -> Array[Vector2]:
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


## Mezzo tronco lungo x, centrato sul filo esterno (z = -T). side = -1: la metà
## che sporge fuori; side = +1: la metà verso l'interno (solo oltre gli spigoli).
## Stessa convenzione di UV/UV2/TANGENT di cabin_builder._log_segment, così lo
## shader dei tronchi (log_wall) li veste uguali.
static func _log(a: Dictionary, u0: float, u1: float, yc: float, r: float, log_rand: float,
		ph: Vector2, u_off: float, side: float) -> void:
	const NA := 10
	if u1 - u0 < 0.02:
		return
	var nu := maxi(1, ceili((u1 - u0) / 0.35))
	var base := (a["pos"] as PackedVector3Array).size()
	for j in nu + 1:
		var u := lerpf(u0, u1, float(j) / nu)
		var depth := LOG_OUT * (1.0 + 0.1 * sin(u * 1.3 + ph.x) + 0.06 * sin(u * 3.7 + ph.y))
		var wob := 0.004 * sin(u * 0.9 + ph.y)
		for k in NA + 1:
			var ang := lerpf(-PI * 0.5, PI * 0.5, float(k) / NA)
			var p := Vector3(u, yc + wob * cos(ang) + r * sin(ang), -T + side * depth * cos(ang))
			var nrm := Vector3(0.0, sin(ang) / r, side * cos(ang) / depth).normalized()
			a["pos"].append(p)
			a["nrm"].append(nrm)
			a["uv"].append(Vector2(u + u_off, float(k) / NA))
			a["uv2"].append(Vector2(log_rand, 0.0))
			a["tan"].append_array([1.0, 0.0, 0.0, 1.0])
	for j in nu:
		for k in NA:
			var i00 := base + j * (NA + 1) + k
			var i10 := i00 + NA + 1
			CB._tri(a, i00, i10, i10 + 1)
			CB._tri(a, i00, i10 + 1, i00 + 1)


## Testa di un tronco (disco ellittico) a u, rivolta verso dir (+1 / -1 lungo x).
## UV = posizione nel disco (-1..1), UV2.x = numero casuale del tronco.
static func _cap(a: Dictionary, u: float, yc: float, r: float, dir: float, log_rand: float) -> void:
	const NS := 16
	var base := (a["pos"] as PackedVector3Array).size()
	var nrm := Vector3(dir, 0.0, 0.0)
	a["pos"].append(Vector3(u, yc, -T))
	a["nrm"].append(nrm)
	a["uv"].append(Vector2.ZERO)
	a["uv2"].append(Vector2(log_rand, 0.0))
	a["tan"].append_array([0.0, 0.0, 1.0, 1.0])
	for k in NS:
		var ang := TAU * k / NS
		var c := Vector2(cos(ang), sin(ang))
		a["pos"].append(Vector3(u, yc + c.y * r, -T + c.x * LOG_OUT))
		a["nrm"].append(nrm)
		a["uv"].append(c)
		a["uv2"].append(Vector2(log_rand, 0.0))
		a["tan"].append_array([0.0, 0.0, 1.0, 1.0])
	for k in NS:
		CB._tri(a, base, base + 1 + k, base + 1 + (k + 1) % NS)


# --- Occlusori: le pareti nascondono il bosco a chi è dentro (e viceversa) -----------

## Parallelepipedi pieni per ogni parete, lasciando aperte porta e finestre (la bocca
## del camino conta come piena: la coprono focolare e comignolo). Servono con
## l'occlusion culling acceso nelle impostazioni del progetto.
static func _occluders(root: Node3D) -> void:
	var walls := CB._walls()
	var s := CB.row_height()
	for key: String in walls:
		var w: Array = walls[key]
		var frame := Node3D.new()
		frame.name = "Occlusore" + key
		frame.transform = Transform3D(Basis(w[1], Vector3.UP, w[2]), w[0])
		root.add_child(frame)
		var length: float = w[3]
		var holes: Array[Vector4] = []
		for o: Array in CB.OPENINGS:
			if o[0] == key and o[5] != "camino":
				holes.append(Vector4(o[1], o[2], s * int(o[3]), s * int(o[4])))
		holes.sort_custom(func(a: Vector4, b: Vector4) -> bool: return a.x < b.x)
		var rects: Array[Rect2] = []
		var u := -T
		for h in holes:
			rects.append(Rect2(u, 0.0, h.x - u, CB.H))
			rects.append(Rect2(h.x, 0.0, h.y - h.x, h.z))
			rects.append(Rect2(h.x, h.w, h.y - h.x, CB.H - h.w))
			u = h.y
		rects.append(Rect2(u, 0.0, length + T - u, CB.H))
		for r in rects:
			if r.size.x < 0.05 or r.size.y < 0.05:
				continue
			var oi := OccluderInstance3D.new()
			var box := BoxOccluder3D.new()
			box.size = Vector3(r.size.x, r.size.y, 0.16)
			oi.occluder = box
			oi.position = Vector3(r.position.x + r.size.x * 0.5, r.position.y + r.size.y * 0.5, -T * 0.5)
			frame.add_child(oi)


# --- Cornici di porta e finestre, fuori --------------------------------------------

static func _outer_trim(frame: Node3D, hole: Vector4, is_door: bool, gable: bool) -> void:
	var trim := CB._planks(1.0, Color(0.33, 0.24, 0.16), Color(0.2, 0.14, 0.09), 131.0 + hole.x, 0.5)
	var s := CB.row_height()
	var z := -T - 0.05
	var cx := (hole.x + hole.y) * 0.5
	var hw := hole.y - hole.x
	var hh := hole.w - hole.z
	# sulle pareti corte la fascia sfalsata (mezza fila) sopra e sotto va coperta
	var extra := s * 0.5 + 0.03 if gable else 0.0
	var side_w := 0.12
	CB._board(frame, Vector3(hole.x - side_w * 0.5 + 0.02, hole.z + hh * 0.5, z), hh + 2.0 * extra + 0.12, side_w, 0.09,
		Vector3.UP, Vector3.FORWARD, trim)
	CB._board(frame, Vector3(hole.y + side_w * 0.5 - 0.02, hole.z + hh * 0.5, z), hh + 2.0 * extra + 0.12, side_w, 0.09,
		Vector3.UP, Vector3.FORWARD, trim)
	var head_h := 0.13 + extra
	CB._board(frame, Vector3(cx, hole.w + head_h * 0.5 - 0.02, z - 0.005), hw + 0.32, head_h, 0.1,
		Vector3.RIGHT, Vector3.FORWARD, trim)
	if not is_door:
		var sill_h := 0.07 + extra
		CB._board(frame, Vector3(cx, hole.z - sill_h * 0.5 + 0.02, z), hw + 0.22, sill_h, 0.09,
			Vector3.RIGHT, Vector3.FORWARD, trim)
		# davanzale esterno inclinato (l'acqua scola fuori)
		var b := CB._board(frame, Vector3(cx, hole.z + 0.005, z - 0.06), hw + 0.3, 0.17, 0.035,
			Vector3.RIGHT, Vector3.UP, trim)
		b.rotate_object_local(Vector3.RIGHT, -0.12)
	# imbotte esterna: riveste lo spessore tra cornice e filo dei tronchi
	var reveal := CB._planks(1.0, Color(0.3, 0.22, 0.15), Color(0.19, 0.13, 0.085), 151.0 + hole.x, 0.5)
	var dz := -T - 0.04
	CB._board(frame, Vector3(hole.x + 0.012, hole.z + hh * 0.5, dz + 0.02), hh, 0.12, 0.024, Vector3.UP, Vector3.RIGHT, reveal)
	CB._board(frame, Vector3(hole.y - 0.012, hole.z + hh * 0.5, dz + 0.02), hh, 0.12, 0.024, Vector3.UP, Vector3.LEFT, reveal)
	CB._board(frame, Vector3(cx, hole.w - 0.012, dz + 0.02), hw, 0.12, 0.024, Vector3.RIGHT, Vector3.DOWN, reveal)


# --- Travi che escono dai timpani: colmo e arcarecci --------------------------------

static func _beams(root: Node3D, log_mat: ShaderMaterial, end_mat: ShaderMaterial) -> void:
	var a := _arrays()
	var caps := _arrays()
	var x0 := CB.X0 - T - GABLE_OV_W - 0.08
	var x1 := CB.X1 + T + GABLE_OV_E + 0.12
	var zm := z_mid()
	var half_span := zm - (CB.Z0 - T - LOG_OUT)
	# colmo e un arcareccio a metà di ogni falda, appena sotto il tavolato
	var rows := [[zm, ridge_y() - 0.13, 0.13], [zm - half_span * 0.5, roof_under_y(zm - half_span * 0.5) - 0.11, 0.11],
		[zm + half_span * 0.5, roof_under_y(zm + half_span * 0.5) - 0.11, 0.11]]
	var k := 0
	for b: Array in rows:
		k += 1
		_round_log(a, caps, Vector3(x0, b[1], b[0]), x1 - x0, b[2], 0.37 * k)
	var frame := Node3D.new()
	frame.name = "RoofBeams"
	root.add_child(frame)
	CB._mi(frame, _commit(a), Transform3D(), log_mat)
	CB._mi(frame, _commit(caps), Transform3D(), end_mat)


## Tronco tondo intero lungo +x da `start`, con le due teste.
static func _round_log(a: Dictionary, caps: Dictionary, start: Vector3, length: float, r: float, log_rand: float) -> void:
	const NA := 14
	var nu := maxi(1, ceili(length / 0.4))
	var base := (a["pos"] as PackedVector3Array).size()
	for j in nu + 1:
		var u := length * float(j) / nu
		var rr := r * (1.0 + 0.04 * sin(u * 1.7 + log_rand * 9.0))
		for kk in NA + 1:
			var ang := TAU * float(kk) / NA
			var c := Vector2(cos(ang), sin(ang))
			a["pos"].append(start + Vector3(u, c.y * rr, c.x * rr))
			a["nrm"].append(Vector3(0.0, c.y, c.x))
			a["uv"].append(Vector2(u + log_rand * 7.0, float(kk) / NA * 2.0))
			a["uv2"].append(Vector2(log_rand, 0.0))
			a["tan"].append_array([1.0, 0.0, 0.0, 1.0])
	for j in nu:
		for kk in NA:
			var i00 := base + j * (NA + 1) + kk
			var i10 := i00 + NA + 1
			CB._tri(a, i00, i10, i10 + 1)
			CB._tri(a, i00, i10 + 1, i00 + 1)
	for e in 2:
		var x := start.x + (length if e == 1 else 0.0)
		var dir := 1.0 if e == 1 else -1.0
		var cb := (caps["pos"] as PackedVector3Array).size()
		caps["pos"].append(Vector3(x, start.y, start.z))
		caps["nrm"].append(Vector3(dir, 0.0, 0.0))
		caps["uv"].append(Vector2.ZERO)
		caps["uv2"].append(Vector2(log_rand, 0.0))
		caps["tan"].append_array([0.0, 0.0, 1.0, 1.0])
		for kk in 16:
			var ang := TAU * kk / 16.0
			var c := Vector2(cos(ang), sin(ang))
			caps["pos"].append(Vector3(x, start.y + c.y * r, start.z + c.x * r))
			caps["nrm"].append(Vector3(dir, 0.0, 0.0))
			caps["uv"].append(c)
			caps["uv2"].append(Vector2(log_rand, 0.0))
			caps["tan"].append_array([0.0, 0.0, 1.0, 1.0])
		for kk in 16:
			CB._tri(caps, cb, cb + 1 + kk, cb + 1 + (kk + 1) % 16)


# --- Tetto ---------------------------------------------------------------------------

## Due falde: tavolato sotto (assi lungo il colmo), scandole sopra, una tavola di
## colmo. Il tavolato è un parallelepipedo inclinato; le scandole una superficie
## con UV in metri (x lungo il colmo, y dalla linea di colmo verso la gronda).
static func _roof(root: Node3D) -> void:
	var frame := Node3D.new()
	frame.name = "Roof"
	root.add_child(frame)
	var zm := z_mid()
	var z_e := CB.Z0 - T - LOG_OUT
	var half := (zm - z_e) + EAVE_OV # in pianta, dal colmo al bordo di gronda
	var slope_len := half / cos(PITCH)
	var x0 := CB.X0 - T - GABLE_OV_W
	var x1 := CB.X1 + T + GABLE_OV_E
	var deck := CB._planks(0.16, Color(0.36, 0.27, 0.19), Color(0.22, 0.16, 0.11), 171.0)
	var shingle_mat := ShaderMaterial.new()
	shingle_mat.shader = SHINGLES
	var wood_photo := "res://assets/textures/tronchi/rough_wood_diff_1k.jpg"
	if ResourceLoader.exists(wood_photo):
		shingle_mat.set_shader_parameter("photo_wood", load(wood_photo))
		shingle_mat.set_shader_parameter("photo_mix", 0.8)
	var top := _arrays()
	for side: float in [-1.0, 1.0]:
		# side = -1: falda nord (verso z minori), +1: falda sud (verso la porta)
		var dir := Vector3(0.0, -sin(PITCH), side * cos(PITCH)) # dal colmo giù lungo la falda
		var up := Vector3(0.0, cos(PITCH), side * sin(PITCH)) # normale della falda
		var ridge := Vector3((x0 + x1) * 0.5, ridge_y(), zm)
		var centre := ridge + dir * slope_len * 0.5 + up * ROOF_THICK * 0.5
		# tavolato: fibra lungo x (colmo), assi affiancate lungo la falda, faccia in vista verso l'alto
		var bm := BoxMesh.new()
		bm.size = Vector3(x1 - x0, ROOF_THICK, slope_len + 0.02)
		var basis := Basis(Vector3.RIGHT, up, Vector3.RIGHT.cross(up))
		CB._mi(frame, bm, Transform3D(basis, centre), deck)
		# scandole appena sopra il tavolato
		var o := ridge + up * (ROOF_THICK + 0.012)
		var p00 := o + Vector3(x0 - 0.02, 0.0, 0.0)
		var p10 := o + Vector3(x1 + 0.02, 0.0, 0.0)
		var ext := slope_len + 0.03
		var p01 := p00 + dir * ext
		var p11 := p10 + dir * ext
		var b0 := (top["pos"] as PackedVector3Array).size()
		for p: Vector3 in [p00, p10, p11, p01]:
			top["pos"].append(p)
			top["nrm"].append(up)
			# UV: metri lungo il colmo, metri dal colmo verso la gronda
			top["uv"].append(Vector2(p.x, (p - o).dot(dir)))
			top["uv2"].append(Vector2(0.5 + 0.5 * side, 0.0)) # x: 0 nord, 1 sud
			top["tan"].append_array([1.0, 0.0, 0.0, 1.0])
		CB._tri(top, b0, b0 + 1, b0 + 2)
		CB._tri(top, b0, b0 + 2, b0 + 3)
	CB._mi(frame, _commit(top), Transform3D(), shingle_mat)
	# tavola di colmo (due assi a capanna)
	var cap_mat := CB._planks(1.0, Color(0.3, 0.24, 0.18), Color(0.18, 0.14, 0.1), 181.0, 0.5)
	for side: float in [-1.0, 1.0]:
		var up := Vector3(0.0, cos(PITCH), side * sin(PITCH))
		var dir := Vector3(0.0, -sin(PITCH), side * cos(PITCH))
		var c := Vector3((x0 + x1) * 0.5, ridge_y(), zm) + up * (ROOF_THICK + 0.035) + dir * 0.07
		var bm := BoxMesh.new()
		bm.size = Vector3(x1 - x0 + 0.06, 0.03, 0.16)
		CB._mi(frame, bm, Transform3D(Basis(Vector3.RIGHT, up, Vector3.RIGHT.cross(up)), c), cap_mat)
	# trave di banchina sul filo delle pareti lunghe: chiude la fessura tra tronchi e tetto
	var plate := CB._planks(1.0, Color(0.3, 0.21, 0.14), Color(0.18, 0.12, 0.08), 191.0, 0.5)
	for z: float in [CB.Z0 - T - 0.05, CB.Z1 + T + 0.05]:
		var bm := BoxMesh.new()
		bm.size = Vector3(CB.X1 - CB.X0 + 2.0 * T + 0.4, 0.16, 0.2)
		CB._mi(frame, bm, Transform3D(Basis(), Vector3(0.0, CB.H + 0.04, z)), plate)


# --- Basamento, comignolo, scalino -----------------------------------------------------

static func _masonry(tint: Color, soot := 0.0, moss := 0.6) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = MASONRY
	m.set_shader_parameter("tint", tint)
	m.set_shader_parameter("soot_top", soot)
	m.set_shader_parameter("moss_amount", moss)
	var dir := "res://assets/textures/pietra/"
	for pair: Array in [["rock_surface_diff_1k.jpg", "photo_albedo"], ["rock_surface_nor_gl_1k.jpg", "photo_normal"]]:
		if ResourceLoader.exists(dir + pair[0]):
			m.set_shader_parameter(pair[1], load(dir + pair[0]))
	return m


static func _plinth(root: Node3D) -> void:
	var mat := _masonry(Color(0.93, 0.9, 0.86))
	var out := T + PLINTH_OUT
	var x0 := CB.X0 - out
	var x1 := CB.X1 + out
	var z0 := CB.Z0 - out
	var z1 := CB.Z1 + out
	var h := PLINTH_TOP - PLINTH_BOTTOM
	var yc := (PLINTH_TOP + PLINTH_BOTTOM) * 0.5
	var w := out + 0.1
	# quattro muretti (l'interno è sotto il pavimento)
	for b: Array in [
			[Vector3((x0 + x1) * 0.5, yc, z0 + w * 0.5), Vector3(x1 - x0, h, w)],
			[Vector3((x0 + x1) * 0.5, yc, z1 - w * 0.5), Vector3(x1 - x0, h, w)],
			[Vector3(x0 + w * 0.5, yc, (z0 + z1) * 0.5), Vector3(w, h, z1 - z0 - 2.0 * w)],
			[Vector3(x1 - w * 0.5, yc, (z0 + z1) * 0.5), Vector3(w, h, z1 - z0 - 2.0 * w)]]:
		var bm := BoxMesh.new()
		bm.size = b[1]
		CB._mi(root, bm, Transform3D(Basis(), b[0]), mat)
		CB._box_body(root, b[1], Transform3D(Basis(), b[0]))


static func _chimney(root: Node3D) -> void:
	var mat := _masonry(Color(0.9, 0.88, 0.85), 1.0, 0.35)
	mat.set_shader_parameter("soot_from_y", ridge_y() - 0.2)
	var x_wall := CB.X0 - T + 0.02
	var base_size := Vector3(x_wall - CHIMNEY_X0, CHIMNEY_SHOULDER - PLINTH_BOTTOM, CHIMNEY_Z.y - CHIMNEY_Z.x)
	var base_c := Vector3((x_wall + CHIMNEY_X0) * 0.5, (CHIMNEY_SHOULDER + PLINTH_BOTTOM) * 0.5, (CHIMNEY_Z.x + CHIMNEY_Z.y) * 0.5)
	var bm := BoxMesh.new()
	bm.size = base_size
	CB._mi(root, bm, Transform3D(Basis(), base_c), mat)
	CB._box_body(root, base_size, Transform3D(Basis(), base_c))
	# spalla inclinata: un cuneo dalla base larga alla canna
	var top_y := ridge_y() + 0.75
	var flue := BoxMesh.new()
	flue.size = Vector3(FLUE_X.y - FLUE_X.x, top_y - CHIMNEY_SHOULDER + 0.3, FLUE_Z.y - FLUE_Z.x)
	CB._mi(root, flue, Transform3D(Basis(), Vector3((FLUE_X.x + FLUE_X.y) * 0.5, (top_y + CHIMNEY_SHOULDER - 0.3) * 0.5,
		(FLUE_Z.x + FLUE_Z.y) * 0.5)), mat)
	var sh := PrismMesh.new()
	sh.left_to_right = 0.5
	sh.size = Vector3(CHIMNEY_Z.y - CHIMNEY_Z.x, 0.55, base_size.x)
	# prisma: la cresta lungo z locale; ruotato perché la cresta corra lungo x del mondo
	CB._mi(root, sh, Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(base_c.x, CHIMNEY_SHOULDER + 0.275, base_c.z)), mat)
	# cappello: lastra di pietra sopra la canna
	var cap := BoxMesh.new()
	cap.size = Vector3(FLUE_X.y - FLUE_X.x + 0.14, 0.07, FLUE_Z.y - FLUE_Z.x + 0.14)
	CB._mi(root, cap, Transform3D(Basis(), Vector3((FLUE_X.x + FLUE_X.y) * 0.5, top_y + 0.035, (FLUE_Z.x + FLUE_Z.y) * 0.5)),
		_masonry(Color(0.8, 0.78, 0.75), 1.0, 0.1))
	# bocca nera della canna
	var hole := BoxMesh.new()
	hole.size = Vector3(FLUE_X.y - FLUE_X.x - 0.24, 0.02, FLUE_Z.y - FLUE_Z.x - 0.24)
	CB._mi(root, hole, Transform3D(Basis(), Vector3((FLUE_X.x + FLUE_X.y) * 0.5, top_y + 0.072, (FLUE_Z.x + FLUE_Z.y) * 0.5)),
		CB._std(Color(0.02, 0.018, 0.016), 1.0))


## Quota del terreno attorno alla casetta (il generatore del bosco la rispetta).
const GROUND_Y := -0.24
## Dove la rampa invisibile della soglia tocca terra (z del mondo).
const RAMP_END_Z := CB.Z1 + 1.55


## Lastra di pietra davanti alla porta (porta a x 2.05..2.95 sulla parete sud).
## Il giocatore (capsula) non sale gradini più alti di ~5 cm: la collisione è
## una rampa dolce dalla soglia (y = 0) al terreno, la lastra si vede soltanto.
static func _door_step(root: Node3D) -> void:
	var mat := _masonry(Color(0.95, 0.93, 0.9), 0.0, 0.3)
	var size := Vector3(1.4, 0.3, 0.66)
	var c := Vector3(2.5, -0.08 - size.y * 0.5, CB.Z1 + T + PLINTH_OUT + size.z * 0.5 - 0.02)
	var bm := BoxMesh.new()
	bm.size = size
	CB._mi(root, bm, Transform3D(Basis(Vector3.UP, 0.03), c), mat)
	var a := Vector3(2.5, 0.0, CB.Z1 + 0.2)
	var b := Vector3(2.5, GROUND_Y - 0.02, RAMP_END_Z)
	var along := b - a
	var slope := atan2(-along.y, along.z)
	var ramp_size := Vector3(1.5, 0.4, along.length())
	var basis := Basis(Vector3.RIGHT, slope)
	var centre := (a + b) * 0.5 - basis.y * ramp_size.y * 0.5
	CB._box_body(root, ramp_size, Transform3D(basis, centre))


# --- Utilità -----------------------------------------------------------------------

static func _arrays() -> Dictionary:
	return {"pos": PackedVector3Array(), "nrm": PackedVector3Array(), "uv": PackedVector2Array(),
		"uv2": PackedVector2Array(), "tan": PackedFloat32Array(), "idx": PackedInt32Array()}


static func _commit(a: Dictionary) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	if (a["idx"] as PackedInt32Array).is_empty():
		return mesh
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = a["pos"]
	arr[Mesh.ARRAY_NORMAL] = a["nrm"]
	arr[Mesh.ARRAY_TANGENT] = a["tan"]
	arr[Mesh.ARRAY_TEX_UV] = a["uv"]
	arr[Mesh.ARRAY_TEX_UV2] = a["uv2"]
	arr[Mesh.ARRAY_INDEX] = a["idx"]
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return mesh
