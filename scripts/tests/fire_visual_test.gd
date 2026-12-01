extends Node3D
## Banco di prova visivo per la legna che brucia, le braci e gli effetti.
## Ciocchi di prova generati qui (stesso sistema locale del contratto: asse
## lungo +X, midollo in pith_yz) con texture di stato fatte a mano per ogni
## stadio: fresco, abbrustolito, in fiamma, brace, brace con cenere, spento,
## umido, umido che sfrigola. Più un focolare completo con FireFX.
## Uso: godot --path . res://scenes/tests/fire_visual_test.tscn -- --shots=<dir>
##      [--only=specie,stadi,focolare,braci] [--factory] [--sim] [--hold]
## Audio (anche --headless): -- --audio=<dir>  salva ogni suono sintetizzato e
## un minuto di fuoco mixato (accensione, fiamma piena, crollo, braci) in WAV.

const FireFX := preload("res://scripts/fire/fire_fx.gd")
const FireAudio := preload("res://scripts/fire/fire_audio.gd")
const BURNING := preload("res://shaders/fire/burning_wood.gdshader")
const EMBER := preload("res://shaders/fire/ember.gdshader")
const FACTORY_PATH := "res://scripts/fire/log_factory.gd"
const SIM_PATH := "res://scripts/fire/fire_sim.gd"

const SPECIES := ["faggio", "quercia", "betulla", "abete"]
const BARK := {"faggio": 0.003, "quercia": 0.011, "betulla": 0.004, "abete": 0.007}
const STAGES := ["fresco", "scottato", "fiamma", "brace", "cenere", "spento", "umido", "sfrigola"]
const NA := 8

var cam: Camera3D
var env: Environment
var groups := {}
var shots_dir := ""
var only: PackedStringArray = []
var use_factory := false
var use_sim := false
var hold := false
var rng := RandomNumberGenerator.new()
var fx: Node3D
var fake: FakeCombustion
var _sim: Node3D
var _sim_logs: Array = []
var audio_dir := ""


## Combustione finta: stessi metodi del contratto, valori fissi + qualche scoppio.
class FakeCombustion extends Node:
	signal event(kind: String, pos: Vector3, strength: float)
	var hrr := 14.0
	var glow := 0.75
	var centroid := Vector3.ZERO
	var obs: Array = []
	var pops := true
	var _acc := 0.0

	func hrr_kw() -> float:
		return hrr

	func ember_glow() -> float:
		return glow

	func flame_centroid() -> Vector3:
		return centroid

	func obstacles() -> Array:
		return obs

	func is_lit() -> bool:
		return hrr > 0.1

	func _process(delta: float) -> void:
		if not pops:
			return
		_acc += delta
		if _acc > 0.45:
			_acc = 0.0
			var p := centroid + Vector3(randf_range(-0.15, 0.15), randf_range(-0.05, 0.03), randf_range(-0.06, 0.06))
			var k := randf()
			if k < 0.65:
				event.emit("pop", p, randf_range(0.3, 1.0))
			elif k < 0.72:
				event.emit("hiss", p, 0.5)
			else:
				event.emit("collapse", p, 0.8)


func _ready() -> void:
	rng.seed = 7
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots_dir = a.substr(8)
		elif a.begins_with("--only="):
			only = a.substr(7).split(",")
		elif a == "--factory":
			use_factory = true
		elif a == "--sim":
			use_sim = true
		elif a == "--hold":
			hold = true
		elif a.begins_with("--audio="):
			audio_dir = a.substr(8)
	if audio_dir != "":
		_audio_test()
		return
	if shots_dir != "":
		DirAccess.make_dir_recursive_absolute(shots_dir)
	_build_env()
	_build_species()
	_build_stages()
	_build_hearth()
	_build_embers()
	_run()


# ------------------------------------------------------------------ scena

func _build_env() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.012, 0.01, 0.009)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.47, 0.4)
	env.ambient_light_energy = 0.18
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.0
	env.glow_enabled = true
	env.glow_intensity = 0.5
	env.glow_bloom = 0.0
	env.glow_hdr_threshold = 1.0
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.ssao_enabled = true
	env.ssao_radius = 0.25
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	cam = Camera3D.new()
	cam.fov = 50.0
	cam.near = 0.01
	add_child(cam)
	cam.make_current()


func _group(nm: String, origin: Vector3) -> Node3D:
	var g := Node3D.new()
	g.name = nm
	g.position = origin
	add_child(g)
	groups[nm] = g
	return g


func _floor(parent: Node3D, size: Vector2, color: Color, rough := 0.9) -> void:
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = size
	mi.mesh = pm
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	mi.material_override = m
	parent.add_child(mi)


func _lamp(parent: Node3D, pos: Vector3, energy: float, color := Color(1.0, 0.82, 0.62), rng_m := 4.0, shadow := true) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.position = pos
	l.light_energy = energy
	l.light_color = color
	l.omni_range = rng_m
	l.shadow_enabled = shadow
	parent.add_child(l)
	return l


# Specie: per ognuna un tondo, un mezzo, un quarto e un legnetto, freschi.
func _build_species() -> void:
	var g := _group("specie", Vector3(-10.0, 0.0, 0.0))
	_floor(g, Vector2(3, 3), Color(0.2, 0.17, 0.14))
	_lamp(g, Vector3(-0.3, 1.1, 0.9), 2.2)
	_lamp(g, Vector3(0.8, 0.8, -0.6), 0.6, Color(0.7, 0.75, 0.9), 3.0, false)
	var kinds := ["tondo", "mezzo", "quarto", "legnetto"]
	for si in SPECIES.size():
		for ki in kinds.size():
			var sp: String = SPECIES[si]
			var kind: String = kinds[ki]
			var r := 0.055 if kind != "legnetto" else 0.07
			if sp == "quercia":
				r += 0.01
			var lg := 0.3 if kind != "legnetto" else 0.26
			var mi := _make_log(kind, sp, lg, r, _state_img("fresco", 8), float(si * 4 + ki) + 0.3, 0.0)
			g.add_child(mi)
			mi.position = Vector3(-0.6 + ki * 0.4, _rest_h(mi), -0.45 + si * 0.3)
			mi.rotation.y = rng.randf_range(-0.12, 0.12)


# Stadi della combustione: tre file (faggio tondo, quercia mezzo, abete quarto).
func _build_stages() -> void:
	var g := _group("stadi", Vector3(0.0, 0.0, 0.0))
	_floor(g, Vector2(4, 3), Color(0.07, 0.065, 0.06))
	_lamp(g, Vector3(0.0, 1.0, 1.0), 0.9, Color(1.0, 0.7, 0.45), 4.0)
	var rows := [["tondo", "faggio"], ["mezzo", "quercia"], ["quarto", "abete"], ["tondo", "betulla"]]
	for ri in rows.size():
		for si in STAGES.size():
			var st: String = STAGES[si]
			var kind: String = rows[ri][0]
			var sp: String = rows[ri][1]
			var erode := 0.0
			if st in ["brace", "cenere"]:
				erode = 0.12
			elif st == "spento":
				erode = 0.2
			var mi := _make_log(kind, sp, 0.22, 0.05, _state_img(st, 6), float(ri * 10 + si), erode)
			g.add_child(mi)
			mi.position = Vector3(-1.05 + si * 0.3, _rest_h(mi), -0.45 + ri * 0.28)
			mi.rotation.y = 0.12


# Focolare: tre ciocchi incrociati su una griglia, letto di braci, FireFX.
func _build_hearth() -> void:
	var g := _group("focolare", Vector3(10.0, 0.0, 0.0))
	_floor(g, Vector2(4, 4), Color(0.1, 0.09, 0.08))
	# muro di fondo e fianchi anneriti dalla fuliggine
	var wall_m := StandardMaterial3D.new()
	wall_m.albedo_color = Color(0.11, 0.095, 0.085)
	wall_m.roughness = 0.95
	for w in [[Vector3(0, 0.6, -0.35), Vector3(1.2, 1.2, 0.05)], [Vector3(-0.5, 0.6, -0.05), Vector3(0.05, 1.2, 0.6)],
			[Vector3(0.5, 0.6, -0.05), Vector3(0.05, 1.2, 0.6)], [Vector3(0, 0.03, 0.0), Vector3(1.0, 0.06, 0.8)]]:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = w[1]
		mi.mesh = bm
		mi.position = w[0]
		mi.material_override = wall_m
		g.add_child(mi)
	# alari e barre della griglia in ferro
	var iron := StandardMaterial3D.new()
	iron.albedo_color = Color(0.05, 0.05, 0.05)
	iron.roughness = 0.6
	iron.metallic = 0.7
	for x in [-0.22, 0.22]:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.025, 0.08, 0.42)
		mi.mesh = bm
		mi.position = Vector3(x, 0.1, -0.02)
		mi.material_override = iron
		g.add_child(mi)
	for z in [-0.15, -0.06, 0.03, 0.12]:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.5, 0.012, 0.012)
		mi.mesh = bm
		mi.position = Vector3(0, 0.135, z)
		mi.material_override = iron
		g.add_child(mi)
	# letto di braci sotto la griglia
	var bed := _ember_multimesh(90, Vector2(0.42, 0.3), 0.85, 0.25)
	bed.position = Vector3(0, 0.06, -0.02)
	g.add_child(bed)
	# ciocchi: due paralleli sulla griglia, uno di traverso sopra
	var logs := [
		["mezzo", "faggio", 0.32, 0.055, Vector3(-0.02, 0.0, -0.1), 6.0, 0.0],
		["tondo", "quercia", 0.30, 0.05, Vector3(0.02, 0.0, 0.07), -4.0, 0.0],
		["quarto", "abete", 0.30, 0.06, Vector3(0.0, 0.0, -0.01), 70.0, 1.0],
	]
	var obs := []
	for i in logs.size():
		var L: Array = logs[i]
		var mi := _make_log(L[0], L[1], L[2], L[3], _state_img("fuoco%d" % i, 8), 40.0 + i, 0.08)
		g.add_child(mi)
		var y := 0.141 + _rest_h(mi)
		if i == 2:
			y += 0.085
		mi.position = Vector3(L[4].x, y, L[4].z)
		mi.rotation.y = deg_to_rad(L[5])
		mi.rotation.x = deg_to_rad(4.0 * L[6])
		var a := mi.global_transform * Vector3(-L[2] * 0.5, 0, 0)
		var b := mi.global_transform * Vector3(L[2] * 0.5, 0, 0)
		obs.append({"a": a, "b": b, "radius": L[3] * 0.8})
		_sim_logs.append(mi)
	fake = FakeCombustion.new()
	fake.centroid = g.global_transform * Vector3(0.0, 0.27, 0.0)
	fake.obs = obs
	add_child(fake)
	fx = FireFX.new()
	fx.name = "FireFX"
	g.add_child(fx)
	fx.position = Vector3(0, 0, -0.2)
	fx.setup(fake, null, null)
	fx.set_quality(2)
	if use_sim and ResourceLoader.exists(SIM_PATH):
		_add_sim(g)


func _add_sim(g: Node3D) -> void:
	var FireSim: Script = load(SIM_PATH)
	_sim = FireSim.new()
	_sim.name = "FireSim"
	g.add_child(_sim)
	_sim.position = Vector3(0, 0.06, -0.05)
	if _sim.has_method("set_quality"):
		_sim.call("set_quality", 2)
	if _sim.has_method("set_obstacles"):
		_sim.call("set_obstacles", fake.obs)


func _feed_sim() -> void:
	if _sim == null or not _sim.has_method("set_emitters"):
		return
	var em := []
	for mi in _sim_logs:
		var L: float = mi.get_meta("length")
		for k in 6:
			var u := -L * 0.4 + L * 0.8 * k / 5.0
			var p: Vector3 = mi.global_transform * Vector3(u, mi.get_meta("radius") * 0.9, 0)
			em.append({"pos": p, "radius": 0.035, "fuel": 0.8, "heat": 0.9, "smoke": 0.2})
	_sim.call("set_emitters", em)


func _build_embers() -> void:
	var g := _group("braci", Vector3(20.0, 0.0, 0.0))
	_floor(g, Vector2(2, 2), Color(0.08, 0.075, 0.07))
	var hot := _ember_multimesh(70, Vector2(0.3, 0.22), 0.9, 0.15)
	hot.position = Vector3(-0.18, 0.0, 0.0)
	g.add_child(hot)
	var ashy := _ember_multimesh(70, Vector2(0.3, 0.22), 0.45, 0.7)
	ashy.position = Vector3(0.18, 0.0, 0.0)
	g.add_child(ashy)
	_lamp(g, Vector3(0.0, 0.8, 0.6), 0.25, Color(1.0, 0.6, 0.35), 3.0)


# ------------------------------------------------------------------ ciocchi

# Sezione del ciocco nel piano (y, z), con il midollo in (0, 0).
# Ritorna i punti e, per ogni lato, se è corteccia (arco) o spacco (piatto).
func _section(kind: String, r: float, x_noise: float, sd: float) -> Array:
	var pts := PackedVector2Array()
	var arc: Array[bool] = []
	var a0 := 0.0
	var a1 := TAU
	var segs := 40
	match kind:
		"mezzo":
			a0 = -PI * 0.5
			a1 = PI * 0.5
			segs = 22
		"quarto":
			a0 = -PI * 0.25
			a1 = PI * 0.25
			segs = 12
		"legnetto":
			a0 = -0.2
			a1 = 0.2
			segs = 6
	var closed := kind == "tondo"
	var n := segs if closed else segs + 1
	for i in n:
		var a := a0 + (a1 - a0) * float(i) / float(segs)
		var rr := r * (1.0 + 0.035 * sin(3.0 * a + sd) + 0.025 * sin(5.0 * a + sd * 2.0 + x_noise * 6.0)
				+ 0.02 * sin(2.0 * a + sd * 0.7))
		pts.append(Vector2(cos(a), sin(a)) * rr)
		arc.append(true)
	if not closed:
		arc[arc.size() - 1] = false
		if kind == "legnetto":
			# faccia interna verso il midollo (piatta, a 2/3 del raggio)
			var ri := r * 0.62
			pts.append(Vector2(cos(a1), sin(a1)) * ri)
			arc.append(false)
			pts.append(Vector2(cos(a0), sin(a0)) * ri)
			arc.append(false)
		else:
			pts.append(Vector2.ZERO)
			arc.append(false)
	return [pts, arc]


func _make_log(kind: String, species: String, length: float, r: float, state: Image, sd: float, erode: float) -> MeshInstance3D:
	var nx := 12
	var rings: Array = []
	var arcs: Array = []
	for i in nx + 1:
		var x := -length * 0.5 + length * float(i) / float(nx)
		var sec := _section(kind, r, x / length, sd)
		rings.append(sec[0])
		arcs = sec[1]
	# centro della sezione: diventa l'origine (centro di massa) del ciocco
	var c := Vector2.ZERO
	var ring0: PackedVector2Array = rings[nx / 2]
	for q in ring0:
		c += q
	c /= ring0.size()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var npt: int = (rings[0] as PackedVector2Array).size()
	for k in npt:
		var k2 := (k + 1) % npt
		var is_arc: bool = arcs[k]
		st.set_smooth_group(1 if is_arc else 0xFFFFFFFF)
		for i in nx:
			var ra: PackedVector2Array = rings[i]
			var rb: PackedVector2Array = rings[i + 1]
			var xa := -length * 0.5 + length * float(i) / float(nx)
			var xb := -length * 0.5 + length * float(i + 1) / float(nx)
			var v00 := _erode(Vector3(xa, ra[k].x, ra[k].y), c, length, r, erode, sd)
			var v01 := _erode(Vector3(xa, ra[k2].x, ra[k2].y), c, length, r, erode, sd)
			var v10 := _erode(Vector3(xb, rb[k].x, rb[k].y), c, length, r, erode, sd)
			var v11 := _erode(Vector3(xb, rb[k2].x, rb[k2].y), c, length, r, erode, sd)
			_tri(st, v00, v10, v11)
			_tri(st, v00, v11, v01)
	# teste (erose: ombreggiatura morbida, sono già arrotondate)
	st.set_smooth_group(2 if erode > 0.0 else 0xFFFFFFFF)
	for e in 2:
		var ring: PackedVector2Array = rings[0 if e == 0 else nx]
		var x := -length * 0.5 if e == 0 else length * 0.5
		var tris := Geometry2D.triangulate_polygon(ring)
		for t in range(0, tris.size(), 3):
			var p0 := _erode(Vector3(x, ring[tris[t]].x, ring[tris[t]].y), c, length, r, erode, sd)
			var p1 := _erode(Vector3(x, ring[tris[t + 1]].x, ring[tris[t + 1]].y), c, length, r, erode, sd)
			var p2 := _erode(Vector3(x, ring[tris[t + 2]].x, ring[tris[t + 2]].y), c, length, r, erode, sd)
			if e == 0:
				_tri(st, p0, p1, p2)
			else:
				_tri(st, p0, p2, p1)
	st.generate_normals()
	var mesh := st.commit()
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var m := ShaderMaterial.new()
	m.shader = BURNING
	var look := FireFX.wood_look(species)
	for key in look:
		m.set_shader_parameter(key, look[key])
	m.set_shader_parameter("state_tex", ImageTexture.create_from_image(state))
	m.set_shader_parameter("log_x0", -length * 0.5)
	m.set_shader_parameter("log_length", length)
	m.set_shader_parameter("pith_yz", -c)
	m.set_shader_parameter("log_radius", r)
	m.set_shader_parameter("bark_thickness", BARK[species] * (r / 0.06))
	m.set_shader_parameter("seed", sd)
	mi.material_override = m
	mi.set_meta("length", length)
	mi.set_meta("radius", r)
	mi.set_meta("min_y", _min_y(mesh))
	return mi


# Vertici in coordinate col midollo in (0,0) → coordinate centrate su c,
# con l'erosione del carbone (più forte su spigoli e teste, irregolare).
func _erode(v: Vector3, c: Vector2, length: float, r: float, erode: float, sd: float) -> Vector3:
	var q := Vector3(v.x, v.y - c.x, v.z - c.y)
	if erode <= 0.0:
		return q
	var nz := 0.5 + 0.5 * sin(v.x * 41.0 + sd) * cos(atan2(v.z, v.y) * 3.0 + sd * 1.3)
	var dyz := Vector2(q.y, q.z)
	var k := erode * (0.55 + 0.45 * nz)
	# vicino alle teste si consuma di più: le estremità si arrotondano
	var to_end := length * 0.5 - absf(v.x)
	k += erode * 0.8 * exp(-to_end / 0.025)
	dyz *= 1.0 - clampf(k, 0.0, 0.7)
	var x := v.x * (1.0 - erode * 0.12)
	return Vector3(x, dyz.x, dyz.y)


func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	# a, b, c in senso orario visto da fuori = faccia frontale in Godot
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)


func _min_y(mesh: ArrayMesh) -> float:
	return mesh.get_aabb().position.y


func _rest_h(mi: MeshInstance3D) -> float:
	return -float(mi.get_meta("min_y")) + 0.001


# ------------------------------------------------------------------ stato

func _state_img(stage: String, ns: int) -> Image:
	var img := Image.create_empty(NA, ns, false, Image.FORMAT_RGBA8)
	for j in ns:
		for i in NA:
			var ang := (float(i) + 0.5) / NA * TAU - PI
			# direzione della toppa: ang = atan2(z, y) → (y, z) = (cos, sin)
			var up := cos(ang)                       # +1 sopra, -1 sotto
			var bottom := maxf(0.0, -up)
			var top := maxf(0.0, up)
			var s := (float(j) + 0.5) / ns
			var endk := 1.0 - 4.0 * s * (1.0 - s)    # 1 alle teste
			var nz := rng.randf()
			var col := Color(0, 0, 0, 0)
			match stage:
				"scottato":
					col = Color(0.08 + 0.28 * bottom + 0.1 * nz + 0.1 * endk, 0, 0, 0.05)
				"fiamma":
					col = Color(0.45 + 0.3 * bottom + 0.15 * nz, 0.12 + 0.3 * bottom * nz, 0.0, 0.0)
				"brace":
					col = Color(1.0, 0.55 + 0.35 * bottom + 0.15 * nz - 0.2 * top, 0.06 * top, 0.0)
				"cenere":
					col = Color(1.0, 0.35 + 0.3 * bottom + 0.1 * nz, 0.5 + 0.35 * top + 0.1 * nz, 0.0)
				"spento":
					col = Color(1.0, 0.0, 0.35 + 0.5 * top * nz, 0.0)
				"umido":
					col = Color(0.0, 0.0, 0.0, 0.85 + 0.1 * nz)
				"sfrigola":
					col = Color(0.06 + 0.12 * bottom + 0.05 * nz, 0.0, 0.0, 0.55 + 0.1 * nz)
				"fuoco0", "fuoco1":
					# ciocchi sotto: pancia sulle braci incandescente, fianchi in carbone
					col = Color(0.95, clampf(0.45 + 0.5 * bottom + 0.2 * nz - 0.25 * top, 0.0, 1.0),
							0.12 * top + 0.15 * endk * nz, 0.0)
				"fuoco2":
					# sopra: più giovane, carbone che si apre, bagliore solo sotto
					col = Color(0.55 + 0.35 * bottom + 0.1 * nz, clampf(0.35 * bottom + 0.1 * nz, 0.0, 1.0), 0.0, 0.0)
			img.set_pixel(i, j, Color(clampf(col.r, 0, 1), clampf(col.g, 0, 1), clampf(col.b, 0, 1), clampf(col.a, 0, 1)))
	return img


# ------------------------------------------------------------------ braci

func _coal_mesh(sd: int) -> ArrayMesh:
	var sm := SphereMesh.new()
	sm.radius = 0.5
	sm.height = 1.0
	sm.radial_segments = 16
	sm.rings = 10
	var arr := sm.get_mesh_arrays()
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var r2 := RandomNumberGenerator.new()
	r2.seed = sd
	var off := Vector3(r2.randf() * 10.0, r2.randf() * 10.0, r2.randf() * 10.0)
	for i in verts.size():
		var v := verts[i]
		var d := v.normalized()
		# pezzo di carbone: tondeggiante ma irregolare, appiattito, un paio di facce di frattura
		var k := 0.8 + 0.18 * sin(d.x * 3.0 + off.x) * sin(d.y * 2.5 + off.y) * sin(d.z * 3.5 + off.z)
		k += 0.06 * sin(d.x * 7.0 + off.z) * sin(d.z * 6.0 + off.x)
		var q := Vector3(v.x * 1.35, v.y * 0.7, v.z) * k
		if q.x > 0.42:
			q.x = 0.42 + (q.x - 0.42) * 0.2
		verts[i] = q
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(0)
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	for t in range(0, idx.size(), 3):
		st.add_vertex(verts[idx[t]])
		st.add_vertex(verts[idx[t + 1]])
		st.add_vertex(verts[idx[t + 2]])
	st.generate_normals()
	return st.commit()


func _ember_multimesh(count: int, area: Vector2, heat: float, ash: float) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = _coal_mesh(rng.randi())
	mm.instance_count = count
	for i in count:
		var p := Vector3(rng.randf_range(-area.x, area.x) * 0.5, 0.0, rng.randf_range(-area.y, area.y) * 0.5)
		var edge := maxf(absf(p.x) / (area.x * 0.5), absf(p.z) / (area.y * 0.5))
		var sz := rng.randf_range(0.018, 0.045)
		var b := Basis.from_euler(Vector3(rng.randf_range(-0.4, 0.4), rng.randf() * TAU, rng.randf_range(-0.4, 0.4)))
		p.y = sz * 0.3 + rng.randf() * 0.012
		mm.set_instance_transform(i, Transform3D(b.scaled(Vector3.ONE * sz), p))
		var h := clampf(heat * (1.0 - 0.55 * edge * edge) + rng.randf_range(-0.12, 0.12), 0.0, 1.0)
		var a := clampf(ash + 0.35 * edge + rng.randf_range(-0.15, 0.15), 0.0, 1.0)
		mm.set_instance_custom_data(i, Color(h, a, rng.randf(), 0.0))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	var m := ShaderMaterial.new()
	m.shader = EMBER
	mmi.material_override = m
	return mmi


# ------------------------------------------------------------------ riprese

func _show(nm: String) -> void:
	for k in groups:
		(groups[k] as Node3D).visible = k == nm


func _look(from: Vector3, at: Vector3, fov := 50.0) -> void:
	cam.global_position = from
	cam.look_at(at, Vector3.UP)
	cam.fov = fov


func _shot(nm: String, frames := 8) -> void:
	for i in frames:
		_feed_sim()
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	if shots_dir == "":
		return
	var img := get_viewport().get_texture().get_image()
	var path := shots_dir.path_join(nm + ".png")
	img.save_png(path)
	print("shot ", path)


# Tempo GPU medio della vista corrente (ms), per stimare il costo dei materiali.
func _gpu_ms(label: String) -> void:
	var vp := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	for i in 20:
		await get_tree().process_frame
	var tot := 0.0
	for i in 60:
		await get_tree().process_frame
		tot += RenderingServer.viewport_get_measured_render_time_gpu(vp)
	print("GPU %s: %.2f ms/frame" % [label, tot / 60.0])


func _wants(nm: String) -> bool:
	return only.is_empty() or only.has(nm)


func _run() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	var t0 := Time.get_ticks_msec()
	if _wants("specie"):
		_show("specie")
		var o: Vector3 = groups["specie"].global_position
		_look(o + Vector3(0.0, 1.05, 0.95), o + Vector3(0.0, 0.0, -0.05))
		await _shot("specie_insieme", 12)
		for si in SPECIES.size():
			var z := -0.45 + si * 0.3
			_look(o + Vector3(-0.32, 0.2, z + 0.42), o + Vector3(-0.32, 0.04, z), 40.0)
			await _shot("specie_%s" % SPECIES[si])
	if _wants("stadi"):
		_show("stadi")
		var o: Vector3 = groups["stadi"].global_position
		_look(o + Vector3(0.0, 1.0, 1.05), o + Vector3(0.0, 0.0, -0.05))
		await _shot("stadi_insieme", 12)
		for si in STAGES.size():
			var x := -1.05 + si * 0.3
			_look(o + Vector3(x + 0.03, 0.2, -0.05), o + Vector3(x, 0.03, -0.38), 38.0)
			await _shot("stadio_%d_%s" % [si, STAGES[si]])
		# testa di un ciocco umido che sfrigola, da vicino
		var x7 := -1.05 + 7 * 0.3
		_look(o + Vector3(x7 + 0.32, 0.1, -0.33), o + Vector3(x7 + 0.11, 0.045, -0.44), 30.0)
		await _shot("stadio_sfrigola_testa")
		var x3 := -1.05 + 3 * 0.3
		_look(o + Vector3(x3 + 0.03, 0.16, -0.24), o + Vector3(x3, 0.04, -0.44), 35.0)
		await _shot("stadio_brace_vicino")
		# crepe da vicinissimo: brace, brace con cenere, carbone spento
		for si: int in [3, 4, 5]:
			var xs := -1.05 + si * 0.3
			_look(o + Vector3(xs + 0.02, 0.1, -0.33), o + Vector3(xs, 0.04, -0.44), 30.0)
			await _shot("crepe_vicino_%d_%s" % [si, STAGES[si]])
	if _wants("focolare"):
		_show("focolare")
		var o: Vector3 = groups["focolare"].global_position
		env.ambient_light_energy = 0.05
		_look(o + Vector3(0.25, 1.1, 1.55), o + Vector3(0.0, 0.25, -0.05), 50.0)
		await _shot("focolare_sedia", 40)
		await _gpu_ms("sedia, qualità 2")
		_look(o + Vector3(0.1, 0.55, 0.62), o + Vector3(0.0, 0.2, -0.03), 48.0)
		await _gpu_ms("vicino, qualità 2")
		fx.set_quality(0)
		await _gpu_ms("vicino, qualità 0")
		fx.set_quality(2)
		if OS.get_cmdline_user_args().has("--perf"):
			for mi in _sim_logs:
				mi.visible = false
			await _gpu_ms("vicino, senza ciocchi")
			for mi in _sim_logs:
				mi.visible = true
			for c in groups["focolare"].get_children():
				if c is MultiMeshInstance3D:
					c.visible = false
			await _gpu_ms("vicino, senza braci")
			for c in groups["focolare"].get_children():
				if c is MultiMeshInstance3D:
					c.visible = true
			fx.visible = false
			await _gpu_ms("vicino, senza FireFX")
			fx.visible = true
			fx.get_node("HeatShimmer").visible = false
			await _gpu_ms("vicino, q2 senza tremolio")
			fx.light_motion = false
			await _gpu_ms("vicino, q2 senza tremolio, ombra ferma")
			fx.light.omni_shadow_mode = OmniLight3D.SHADOW_DUAL_PARABOLOID
			await _gpu_ms("vicino, ... + paraboloide")
			fx.light.shadow_enabled = false
			await _gpu_ms("vicino, ... senza ombra")
			fx.set_quality(2)
			fx.light_motion = true
			env.ssao_enabled = false
			env.glow_enabled = false
			await _gpu_ms("vicino, senza SSAO/glow")
			env.ssao_enabled = true
			env.glow_enabled = true
		_look(o + Vector3(0.1, 0.55, 0.62), o + Vector3(0.0, 0.2, -0.03), 48.0)
		await _shot("focolare_vicino", 20)
		await _shot("focolare_vicino_b", 25)
		# fuoco che si spegne: solo braci
		fake.hrr = 0.4
		fake.pops = false
		await _shot("focolare_braci", 90)
		fake.hrr = 14.0
		env.ambient_light_energy = 0.18
	if _wants("braci"):
		_show("braci")
		var o: Vector3 = groups["braci"].global_position
		_look(o + Vector3(0.0, 0.42, 0.45), o + Vector3(0.0, 0.0, 0.0), 45.0)
		await _shot("braci", 10)
	print("visual test done in %d ms" % (Time.get_ticks_msec() - t0))
	if not hold:
		get_tree().quit()


# ------------------------------------------------------------------ audio

func _audio_test() -> void:
	DirAccess.make_dir_recursive_absolute(audio_dir)
	var au := FireAudio.new()
	add_child(au)
	var t0 := Time.get_ticks_msec()
	while not au.is_ready():
		await get_tree().process_frame
		if Time.get_ticks_msec() - t0 > 20000:
			push_error("sintesi audio troppo lenta")
			get_tree().quit(1)
			return
	print("sintesi audio: %d ms" % (Time.get_ticks_msec() - t0))
	var bank := au.bank()
	for nm in bank:
		var v: Variant = bank[nm]
		var arr: Array = v if v is Array else [v]
		for i in arr.size():
			var w: AudioStreamWAV = arr[i]
			var pcm := _pcm(w)
			var peak := 0.0
			var rms := 0.0
			for x in pcm:
				peak = maxf(peak, absf(x))
				rms += x * x
			rms = sqrt(rms / maxf(pcm.size(), 1))
			if i == 0:
				print("  %-8s x%d  %.2f s  picco %.2f  rms %.3f" % [nm, arr.size(), pcm.size() / float(w.mix_rate), peak, rms])
			w.save_to_wav(audio_dir.path_join("%s_%d.wav" % [nm, i]))
	_mix_preview(bank, audio_dir.path_join("fuoco_mix.wav"))
	get_tree().quit()


func _pcm(w: AudioStreamWAV) -> PackedFloat32Array:
	var d := w.data
	var out := PackedFloat32Array()
	out.resize(d.size() / 2)
	for i in out.size():
		out[i] = d.decode_s16(i * 2) / 32768.0
	return out


# Un minuto di fuoco con la stessa logica di fire_audio.gd, mixato offline.
func _mix_preview(bank: Dictionary, path: String) -> void:
	var rate := 44100
	var dur := 60.0
	var n := int(dur * rate)
	var mix := PackedFloat32Array()
	mix.resize(n)
	var roar := _pcm(bank["roar"])
	var flut := _pcm(bank["flutter"])
	var hiss := _pcm(bank["hiss"])
	var r := RandomNumberGenerator.new()
	r.seed = 3
	var hiss_env := 0.0
	var step := 441
	for blk in range(0, n, step):
		var t := float(blk) / rate
		# potenza: accensione (0-8 s), crescita, fiamma piena, crollo a 38 s, braci
		var hrr := 0.0
		if t > 1.0:
			hrr = clampf((t - 1.0) / 14.0, 0.0, 1.0) * 18.0
		if t > 38.0:
			hrr = 18.0 * exp(-(t - 38.0) / 6.0)
		var k := clampf(sqrt(hrr / 18.0), 0.0, 1.4)
		var g_roar := db_to_linear(linear_to_db(0.06 + 0.94 * k) - 3.0) if hrr > 0.05 else 0.0
		var g_fl := db_to_linear(linear_to_db(0.03 + 0.97 * pow(minf(k, 1.2), 1.4)) - 9.0) if hrr > 0.2 else 0.0
		hiss_env *= exp(-0.01 / 1.1)
		if t > 20.0 and t < 26.0 and r.randf() < 0.03:
			hiss_env = minf(hiss_env + 0.5, 1.0)
		var g_h := db_to_linear(linear_to_db(maxf(hiss_env, 1e-4)) - 8.0)
		for j in step:
			var i := blk + j
			if i >= n:
				break
			var bi := (i / 2) % roar.size()
			mix[i] += roar[bi] * g_roar * 0.5 + flut[(i / 2) % flut.size()] * g_fl * 0.5 + hiss[i % hiss.size()] * g_h * 0.5
		var rate_c := (0.15 + 3.2 * k) * 1.3 if hrr > 0.1 else 0.0
		if r.randf() < rate_c * 0.01:
			_mix_one(mix, bank["crackle"], blk, db_to_linear(-14.0 + 8.0 * k + r.randf_range(-5.0, 2.0)) * 0.5, r)
		if hrr > 4.0 and r.randf() < 0.004 * k:
			_mix_one(mix, bank["snap"], blk, db_to_linear(-9.0 + 8.0 * r.randf()) * 0.5, r)
		if t > 0.8 and t < 0.82:
			_mix_one(mix, [bank["whoomp"]], blk, db_to_linear(-6.0) * 0.5, r)
		if absf(t - 38.0) < 0.005:
			_mix_one(mix, bank["thud"], blk, 0.5, r)
			_mix_one(mix, bank["crunch"], blk + 600, 0.4, r)
		var glow := clampf((t - 25.0) / 15.0, 0.0, 1.0)
		if r.randf() < 0.9 * glow * clampf(1.0 - k, 0.0, 1.0) * 0.01:
			_mix_one(mix, bank["tick"], blk, db_to_linear(-20.0) * 0.5, r)
	var peak := 0.0
	for x in mix:
		peak = maxf(peak, absf(x))
	var data := PackedByteArray()
	data.resize(n * 2)
	var g := 0.9 / maxf(peak, 1e-4)
	for i in n:
		data.encode_s16(i * 2, int(clampf(mix[i] * g, -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = data
	w.save_to_wav(path)
	print("mix: ", path, " (picco prima della normalizzazione %.2f)" % peak)


func _mix_one(mix: PackedFloat32Array, arr: Array, at: int, gain: float, r: RandomNumberGenerator) -> void:
	var w: AudioStreamWAV = arr[r.randi() % arr.size()]
	var pcm := _pcm(w)
	var ratio := float(w.mix_rate) / 44100.0
	var m := int(pcm.size() / ratio)
	for i in m:
		var j := at + i
		if j >= mix.size():
			break
		mix[j] += pcm[mini(int(i * ratio), pcm.size() - 1)] * gain
