@tool
extends Node3D
## Editor-only guide for the hand-placed part of the forest (scenes/forest.tscn).
## Draws, always visible from anywhere in the editor:
## - the border band (where the trees of HandPlaced/Border live) as a translucent
##   orange volume on each side, with a label naming the node to edit;
## - a red line where the invisible walls stop the player;
## - the outline of the terrain (beyond it there is only the painted forest).
## Nothing of this exists in the game: the node removes itself at runtime.
## Pieces themselves are only drawn within 120 m of the editor camera (there
## are hundreds of them): fly towards a band to see its trees.

## Half the terrain size (m) — forest_layout.gd HALF.
@export var half_size := 128.0:
	set(v):
		half_size = v
		_rebuild()
## Width of the hand-placed border band (m) — tools/forest/generate_border.gd BAND.
@export var band_width := 24.0:
	set(v):
		band_width = v
		_rebuild()
## Distance of the invisible walls from the terrain edge (m) — forest_scatter.gd.
@export var wall_inset := 10.0:
	set(v):
		wall_inset = v
		_rebuild()
## Height of the drawn volumes (m).
@export var height := 30.0:
	set(v):
		height = v
		_rebuild()
@export var show_guide := true:
	set(v):
		show_guide = v
		_rebuild()

var _parts: Array[Node] = []


func _ready() -> void:
	if not Engine.is_editor_hint():
		queue_free()
		return
	_rebuild()


func _rebuild() -> void:
	if not Engine.is_editor_hint() or not is_inside_tree():
		return
	for p in _parts:
		if is_instance_valid(p):
			p.queue_free()
	_parts.clear()
	if not show_guide:
		return
	var band := _material(Color(1.0, 0.55, 0.1, 0.16))
	var wall := _material(Color(1.0, 0.1, 0.1, 0.55))
	var edge := _material(Color(1.0, 1.0, 1.0, 0.5))
	var h := half_size
	var b := band_width
	# one slab per side (north and south span the full width, east and west fill between)
	var sides := {
		"North": [Vector3(0.0, 0.0, -h + b * 0.5), Vector3(h * 2.0, height, b)],
		"South": [Vector3(0.0, 0.0, h - b * 0.5), Vector3(h * 2.0, height, b)],
		"West": [Vector3(-h + b * 0.5, 0.0, 0.0), Vector3(b, height, h * 2.0 - b * 2.0)],
		"East": [Vector3(h - b * 0.5, 0.0, 0.0), Vector3(b, height, h * 2.0 - b * 2.0)],
	}
	for side: String in sides:
		var pos: Vector3 = sides[side][0]
		var size: Vector3 = sides[side][1]
		_box(pos + Vector3(0.0, height * 0.5 - 2.0, 0.0), size, band)
		var label := Label3D.new()
		label.text = "Hand-placed border: %s\nedit HandPlaced/Border/%s" % [side, side]
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.no_depth_test = true
		label.fixed_size = true
		label.pixel_size = 0.0015
		label.font_size = 48
		label.outline_size = 12
		label.modulate = Color(1.0, 0.8, 0.5)
		label.position = pos + Vector3(0.0, height + 4.0, 0.0)
		_add(label)
	# walls (thin red ribbons) and the terrain edge (thin white ribbons)
	var w := h - wall_inset
	for k in 4:
		var horizontal := k < 2
		var s := -1.0 if k % 2 == 0 else 1.0
		var wpos := Vector3(0.0, 2.0, s * w) if horizontal else Vector3(s * w, 2.0, 0.0)
		var wsize := Vector3(w * 2.0, 6.0, 0.15) if horizontal else Vector3(0.15, 6.0, w * 2.0)
		_box(wpos, wsize, wall)
		var epos := Vector3(0.0, 0.5, s * h) if horizontal else Vector3(s * h, 0.5, 0.0)
		var esize := Vector3(h * 2.0, 1.0, 0.1) if horizontal else Vector3(0.1, 1.0, h * 2.0)
		_box(epos, esize, edge)


func _box(pos: Vector3, size: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_add(mi)


func _add(n: Node) -> void:
	add_child(n) # no owner: never saved into the scene
	_parts.append(n)


func _material(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.no_depth_test = false
	return m
