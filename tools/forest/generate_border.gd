extends SceneTree
## Plants the border of the cabin forest (world seed 0) as real pieces inside
## scenes/forest.tscn, under HandPlaced/Border/{North, South, East, West}, so it can
## be moved, removed or added to by hand in the editor. Where the pieces go is decided
## by scripts/outdoor/border_plan.gd (the same rules make the border of worlds from
## other seeds, at runtime, without nodes).
## Touches nothing else in the scene. If the border is already there it does nothing, unless
## --rebuild is given (which recreates it from scratch: hand changes to the border are lost).
## Usage: godot --path . --script tools/forest/generate_border.gd [-- --rebuild]

const Layout := preload("res://scripts/outdoor/forest_layout.gd")
const BorderPlan := preload("res://scripts/outdoor/border_plan.gd")
const SCENE := "res://scenes/forest.tscn"
const PIECES := "res://scenes/forest/pieces/"
const FIELDS := "res://scenes/forest/fields.res"
const SEED := 77

var fields: Image
var _ps := {}


func _init() -> void:
	fields = load(FIELDS) as Image
	var src := ResourceLoader.load(SCENE, "", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	if src == null or fields == null:
		push_error("the forest scene or fields.res is missing")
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
			print("BORDER: already there (HandPlaced/Border). To recreate it: -- --rebuild")
			root.free()
			quit()
			return
		hand.remove_child(old)
		old.free()
	var border := _node(hand, "Border", root)
	var sides := {}
	for nm in ["North", "South", "East", "West"]:
		sides[nm] = _node(border, nm, root)
	var n := 0
	for e: Dictionary in BorderPlan.plan(Layout.new(0), fields, Layout.SEED + SEED):
		n += _add(sides, root, e)
	var ps := PackedScene.new()
	var err := ps.pack(root)
	if err == OK:
		err = ResourceSaver.save(ps, SCENE)
	print("BORDER: %d pieces planted (%s)" % [n, error_string(err)])
	root.free()
	quit(0 if err == OK else 1)


func _node(parent: Node, nm: String, owner: Node) -> Node3D:
	var n := Node3D.new()
	n.name = nm
	parent.add_child(n)
	n.owner = owner
	return n


func _side(x: float, z: float) -> String:
	if absf(x) > absf(z):
		return "East" if x > 0.0 else "West"
	return "South" if z > 0.0 else "North"


func _add(sides: Dictionary, owner: Node, e: Dictionary) -> int:
	var piece: String = e["piece"]
	if not _ps.has(piece):
		_ps[piece] = load(PIECES + piece + ".tscn")
	var ps: PackedScene = _ps[piece]
	if ps == null:
		return 0
	var x: float = e["x"]
	var z: float = e["z"]
	var inst := ps.instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE) as Node3D
	var parent: Node3D = sides[_side(x, z)]
	parent.add_child(inst, true)
	inst.owner = owner
	var w := fields.get_width()
	var h := fields.get_pixel(clampi(int(x + Layout.HALF), 0, w - 1), clampi(int(z + Layout.HALF), 0, w - 1)).a
	inst.transform = Transform3D(Basis(Vector3.UP, float(e["yaw"])).scaled(Vector3.ONE * float(e["scale"])), Vector3(x, h, z))
	return 1
