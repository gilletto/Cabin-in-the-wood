@tool
extends Node3D
## Editor-only preview of a world (scenes/forest.tscn, node "WorldPreview").
## Choose a seed in the Inspector and press "Generate preview": the terrain, the
## stream, the path, the trees, rocks and plants of that world appear in the editor,
## exactly as the game will make them. Nothing of it is saved in the scene.
## - Seed 0 = the cabin forest: its real terrain and your hand-placed pieces stay,
##   the preview adds the automatically scattered forest around them (useful while
##   placing pieces by hand: you see where the automatic trees go).
## - Any other seed = a forest generated from it: the cabin forest's terrain and the
##   hand-placed pieces are hidden while the preview is shown (they come back with
##   "Clear preview", and are always saved visible).
## Generating takes from a few seconds to about half a minute: the editor waits.
## In the game this node does nothing.

const Layout := preload("res://scripts/outdoor/forest_layout.gd")
const TerrainBuilder := preload("res://scripts/outdoor/terrain_builder.gd")
const Scatter := preload("res://scripts/outdoor/forest_scatter.gd")
const BorderPlan := preload("res://scripts/outdoor/border_plan.gd")
const FIELDS := "res://scenes/forest/fields.res"
## How far the preview trees are drawn from the editor camera (no far "photos" here).
const TREE_RANGE := 160.0

## 0 = the cabin forest; any other number = a new forest. The start screen accepts
## words too: they become the number shown by "Use word".
@export var world_seed := 0
## Type a word here and press "Use word" to get its seed (as on the start screen).
@export var seed_word := ""
## Density of plants in the preview (0 Low, 1 Medium, 2 High).
@export_range(0, 2) var quality := 1

@export_tool_button("Generate preview", "Play") var _b_generate := generate_preview
@export_tool_button("Random seed", "RandomNumberGenerator") var _b_random := random_seed
@export_tool_button("Use word", "Edit") var _b_word := use_word
@export_tool_button("Clear preview", "Clear") var _b_clear := clear_preview

var _root: Node3D
var _scatter: Scatter
var _hidden: Array[Node3D] = []


func _ready() -> void:
	if not Engine.is_editor_hint():
		set_process(false)


func random_seed() -> void:
	world_seed = randi_range(1, 999999)
	notify_property_list_changed()


func use_word() -> void:
	var t := seed_word.strip_edges()
	if t.is_empty():
		return
	var v := t.to_int() if t.is_valid_int() else (hash(t.to_lower()) & 0x7fffffff)
	world_seed = v if v != 0 else 1
	notify_property_list_changed()


func generate_preview() -> void:
	if not Engine.is_editor_hint():
		return
	clear_preview()
	var forest := get_parent()
	var scene_terrain := forest.get_node_or_null("Terrain3D") as Node3D
	if scene_terrain == null:
		push_warning("WorldPreview: no Terrain3D next to this node")
		return
	var t0 := Time.get_ticks_msec()
	_root = Node3D.new()
	_root.name = "PreviewContent"
	add_child(_root) # no owner: never saved
	var L := Layout.new(world_seed)
	var terrain: Node3D = scene_terrain
	var fields: Image
	if world_seed == 0:
		fields = load(FIELDS) as Image
	else:
		var data := TerrainBuilder.build(L)
		fields = data["fields"]
		terrain = TerrainBuilder.make_terrain(_root, data, scene_terrain.get("material"), scene_terrain.get("assets"))
		_hide(scene_terrain)
		var hand := forest.get_node_or_null("HandPlaced") as Node3D
		if hand != null:
			_hide(hand)
	_scatter = Scatter.new()
	_scatter.editor_preview = true
	_scatter.draw_hand = world_seed != 0 # seed 0: the hand pieces are on screen already
	_scatter.begin(_root, terrain, fields, quality, L)
	if world_seed == 0:
		var hand := forest.get_node_or_null("HandPlaced")
		if hand != null:
			var nodes: Array = []
			for n in hand.find_children("*", "Node3D", true, false):
				if n.has_method("footprint") or n.has_method("radius"):
					nodes.append(n)
			_scatter.add_hand(nodes)
	else:
		_scatter.add_planned(BorderPlan.plan(L, fields, world_seed + 77))
	for st: Array in _scatter.steps(_root):
		(st[1] as Callable).call()
	_scatter.finish_build()
	_scatter.set_look(2)
	_scatter.set_time(1)
	# no far "photos" in the preview: the near trees are drawn further instead
	for mmi in _root.find_children("*", "MultiMeshInstance3D", true, false):
		var gi := mmi as GeometryInstance3D
		if gi.visibility_range_end > 0.0 and gi.visibility_range_end < TREE_RANGE:
			gi.visibility_range_end = TREE_RANGE
	print("WorldPreview: seed %d ready in %.1f s — %s" % [world_seed, (Time.get_ticks_msec() - t0) / 1000.0,
		_scatter.stats])


func clear_preview() -> void:
	if _root != null and is_instance_valid(_root):
		_root.queue_free()
	_root = null
	_scatter = null
	for n in _hidden:
		if is_instance_valid(n):
			n.visible = true
	_hidden.clear()


func _hide(n: Node3D) -> void:
	if n.visible:
		n.visible = false
		_hidden.append(n)


## Hidden nodes are saved visible: the preview never changes the scene on disk.
func _notification(what: int) -> void:
	if not Engine.is_editor_hint():
		return
	if what == NOTIFICATION_EDITOR_PRE_SAVE:
		for n in _hidden:
			if is_instance_valid(n):
				n.visible = true
	elif what == NOTIFICATION_EDITOR_POST_SAVE:
		for n in _hidden:
			if is_instance_valid(n):
				n.visible = false
	elif what == NOTIFICATION_PREDELETE:
		clear_preview()
