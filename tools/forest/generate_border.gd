extends SceneTree
## Pianta il bordo del bosco come pezzi veri dentro scenes/forest.tscn, sotto
## AMano/Border/{Nord, Sud, Est, Ovest}: una fascia di ~22 m di alberi fitti
## (abeti soprattutto, abetini e giovani in mezzo) che si possono poi spostare,
## togliere o aggiungere a mano nell'editor. Sentiero e torrente restano aperti
## fino al confine; sul sentiero, prima del confine, un tronco caduto di traverso.
## Non tocca nient'altro della scena. Se il bordo c'è già non fa niente, a meno di
## --rifai (che lo ricrea da capo: le modifiche a mano del bordo si perdono).
## Uso: godot --path . --script tools/forest/generate_border.gd [-- --rifai]

const Layout := preload("res://scripts/outdoor/forest_layout.gd")
const SCENE := "res://scenes/forest.tscn"
const PIECES := "res://scenes/forest/pieces/"
const FIELDS := "res://scenes/forest/fields.res"
const BAND := 24.0 ## larghezza della fascia (m dal bordo del terreno)
const SEED := 77

var rng := RandomNumberGenerator.new()
var fields: Image
var _ps := {}


func _init() -> void:
	rng.seed = Layout.SEED + SEED
	fields = load(FIELDS) as Image
	var src := ResourceLoader.load(SCENE, "", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	if src == null or fields == null:
		push_error("manca la scena del bosco o campi.res")
		quit(1)
		return
	var root := src.instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE) as Node3D
	var hand := root.get_node_or_null("HandPlaced") as Node3D
	if hand == null:
		hand = Node3D.new()
		hand.name = "HandPlaced"
		root.add_child(hand)
		hand.owner = root
	var old := hand.get_node_or_null("Border")
	if old != null:
		if not ("--rebuild" in OS.get_cmdline_user_args()):
			print("BORDO: c'è già (AMano/Bordo). Per ricrearlo: -- --rifai")
			root.free()
			quit()
			return
		hand.remove_child(old)
		old.free()
	var border := _node(hand, "Border", root)
	var sides := {}
	for nm in ["North", "South", "East", "West"]:
		sides[nm] = _node(border, nm, root)
	var n := _plant(sides, root)
	n += _block_path(sides, root)
	var ps := PackedScene.new()
	var err := ps.pack(root)
	if err == OK:
		err = ResourceSaver.save(ps, SCENE)
	print("BORDO: %d pezzi piantati (%s)" % [n, error_string(err)])
	root.free()
	quit(0 if err == OK else 1)


func _node(parent: Node, nm: String, owner: Node) -> Node3D:
	var n := Node3D.new()
	n.name = nm
	parent.add_child(n)
	n.owner = owner
	return n


func _field(x: float, z: float, ch: int) -> float:
	var w := fields.get_width()
	var c := fields.get_pixel(clampi(int(x + Layout.HALF), 0, w - 1), clampi(int(z + Layout.HALF), 0, w - 1))
	return [c.r, c.g, c.b, c.a][ch]


static func edge_d(x: float, z: float) -> float:
	return Layout.HALF - maxf(absf(x), absf(z))


func _side(x: float, z: float) -> String:
	if absf(x) > absf(z):
		return "East" if x > 0.0 else "West"
	return "South" if z > 0.0 else "North"


func _add(sides: Dictionary, owner: Node, piece: String, x: float, z: float, yaw: float, s: float) -> int:
	if not _ps.has(piece):
		_ps[piece] = load(PIECES + piece + ".tscn")
	var ps: PackedScene = _ps[piece]
	if ps == null:
		return 0
	var inst := ps.instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE) as Node3D
	var parent: Node3D = sides[_side(x, z)]
	parent.add_child(inst, true)
	inst.owner = owner
	inst.transform = Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * s), Vector3(x, _field(x, z, 3), z))
	return 1


## Fascia fitta: dardi con distanza minima che cresce verso l'interno (al confine
## il bosco è un muro, verso dentro si apre e si fonde con quello sparso da solo).
func _plant(sides: Dictionary, owner: Node) -> int:
	var pts: Array[Vector3] = []
	var grid := {}
	var n := 0
	for i in 60000:
		var x := rng.randf_range(-Layout.HALF + 0.8, Layout.HALF - 0.8)
		var z := rng.randf_range(-Layout.HALF + 0.8, Layout.HALF - 0.8)
		var e := edge_d(x, z)
		if e > BAND:
			# solo la fascia: salta subito il resto (molto più veloce)
			continue
		if _field(x, z, 0) < 2.6 or _field(x, z, 1) < 2.3:
			continue # sentiero e torrente restano aperti
		var t := smoothstep(3.0, BAND, e)
		# verso l'interno sempre più rado (gli ultimi metri si fondono col bosco)
		if rng.randf() < smoothstep(0.55, 1.0, t) * 0.75:
			continue
		var abete_w := 0.45 + 0.25 * float(z < 0.0) # a nord più abeti
		var r := rng.randf()
		var sp := "spruce" if r < abete_w else ("beech" if r < abete_w + 0.25 else ("oak" if r < abete_w + 0.37 else "birch"))
		var young := rng.randf() < 0.3
		var spacing := lerpf(2.6, 4.4, t) * (0.85 if sp == "spruce" else 1.0) * (0.7 if young else 1.0)
		if not _free(grid, x, z, spacing):
			continue
		_insert(grid, x, z, spacing)
		var piece := ""
		var s := rng.randf_range(0.85, 1.15)
		if young:
			piece = "trees/spruce_sapling_%d" % rng.randi_range(1, 3) if sp == "spruce" \
				else "trees/%s_young_%d" % [sp, rng.randi_range(1, 2)]
		else:
			piece = "trees/%s_%d" % [sp, rng.randi_range(1, 3)]
		n += _add(sides, owner, piece, x, z, rng.randf() * TAU, s)
		# sottobosco fitto qua e là
		if rng.randf() < 0.18:
			var a := rng.randf() * TAU
			var px := x + cos(a) * 1.4
			var pz := z + sin(a) * 1.4
			if _field(px, pz, 0) > 2.0 and _field(px, pz, 1) > 2.0:
				n += _add(sides, owner, "plants/shrub_02_%d" % rng.randi_range(0, 3), px, pz, rng.randf() * TAU,
					rng.randf_range(0.9, 1.3))
	return n


## Sul sentiero, dove esce dal bosco: un tronco caduto di traverso (e un paio di
## sassi), così chi segue il sentiero capisce che di lì non si va.
func _block_path(sides: Dictionary, owner: Node) -> int:
	var L := Layout.new()
	var n := 0
	var path := L.path
	for i in range(1, path.size()):
		var e0 := edge_d(path[i - 1].x, path[i - 1].y)
		var e1 := edge_d(path[i].x, path[i].y)
		if e0 >= 12.5 and e1 < 12.5:
			var p := path[i]
			var dir := (path[i] - path[i - 1]).normalized()
			var yaw := atan2(dir.x, dir.y) # il tronco (lungo x) messo di traverso al sentiero
			n += _add(sides, owner, "wood/dead_tree_trunk_02", p.x, p.y, -yaw, 1.15)
			var across := Vector2(-dir.y, dir.x)
			for k in [-1.0, 1.0]:
				var q: Vector2 = p + across * (2.4 * k) + dir * 0.8
				n += _add(sides, owner, "rocks/rock_moss_set_02_%d" % rng.randi_range(0, 6), q.x, q.y, rng.randf() * TAU, 1.6)
	return n


func _free(grid: Dictionary, x: float, z: float, r: float) -> bool:
	var cx := int(floor(x / 4.0))
	var cz := int(floor(z / 4.0))
	for gz in range(cz - 2, cz + 3):
		for gx in range(cx - 2, cx + 3):
			for e: Vector3 in grid.get(Vector2i(gx, gz), []):
				var need := maxf(r, e.z)
				if Vector2(e.x, e.y).distance_squared_to(Vector2(x, z)) < need * need:
					return false
	return true


func _insert(grid: Dictionary, x: float, z: float, r: float) -> void:
	var k := Vector2i(int(floor(x / 4.0)), int(floor(z / 4.0)))
	if not grid.has(k):
		grid[k] = []
	grid[k].append(Vector3(x, z, r))
