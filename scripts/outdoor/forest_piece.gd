@tool
extends Node3D
## A piece of forest placed by hand in the editor (scenes in scenes/forest/pieces/):
## a tree, a rock, a stump, a plant. It is dragged into the forest scene
## (under "HandPlaced"), moved, rotated, scaled.
## In game the forest (forest.gd) "absorbs" it: it becomes identical to the ones scattered
## automatically (drawn together with the others, photographed from afar, fellable with the axe if
## it is an adult tree) and the automatic scattering leaves room around it.
## Here in the editor the real model is visible; the node itself disappears in game.

enum Kind { TREE, SOLID, PLANT }

## TREE: a tree (EZ-Tree). SOLID: rock, stump, trunk (you bump into it).
## PLANT: fern, bush, grass (you walk through it).
@export var kind := Kind.TREE
## Tree: "beech/beech_1.glb" (in assets/nature/trees/). Other: name of the
## Poly Haven model (in assets/nature/models/), with "mesh_index" for the sets.
@export var model := ""
@export var mesh_index := 0
## Scale of the model inside the piece (the saplings are small spruces).
@export var model_scale := 1.0
## In game it rests on the terrain by itself (recommended: the real terrain is only
## visible when the game runs).
@export var snap_to_ground := true
## How far it sinks into the terrain (metres), for half-buried rocks.
@export var sink := 0.0
## Space around it that the automatic forest leaves free (metres, 0 = automatic).
@export var clearance := 0.0
## Plants: how much they take on the autumn colours (0..1). View distance (metres, 0 = automatic).
@export_range(0.0, 1.0) var autumn := 0.5
@export var view_distance := 0.0

## In the editor the far pieces are not drawn (there are hundreds along the border).
const EDITOR_RANGE := 120.0


func _ready() -> void:
	if Engine.is_editor_hint():
		for mi in find_children("*", "GeometryInstance3D", true, false):
			(mi as GeometryInstance3D).visibility_range_end = EDITOR_RANGE


## The "solid" radius of the piece in the plane (for the scattering): the trunk for
## trees, the footprint for rocks and plants.
func footprint() -> float:
	if clearance > 0.0:
		return clearance
	var s := global_transform.basis.get_scale()
	var k := maxf(s.x, s.z) * model_scale
	var best := 0.0
	for mi in find_children("*", "MeshInstance3D", true, false):
		var m := (mi as MeshInstance3D).mesh
		if m == null:
			continue
		var a := m.get_aabb()
		best = maxf(best, maxf(a.size.x, a.size.z) * 0.5)
	return maxf(best * k, 0.2)
