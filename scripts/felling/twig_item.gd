extends Node3D
## Twigs struck off a felled tree with the axe (limbing, M4): one twig cluster of the model (a thin
## branch with its twigs and leaves) lying on the ground. E picks it up; WoodRules.BUNDLE_N of them
## make a bundle of brushwood (cabin.gd, brush_bundle.gd).
## Its frame is the tree frame where it was struck off; it drops onto the ground from there.

const TreeParts := preload("res://scripts/felling/tree_parts.gd")

var tree: Node3D = null
var cluster := 0
var visual: MultiMeshInstance3D = null
var _pts: Array = [] ## points of it (own frame) for coming to rest
var _rads: Array = []


## Main thread, after add_child and placing the node on the tree frame.
func init_twig(ft: Node3D, cid: int) -> void:
	tree = ft
	cluster = cid
	add_to_group("twig")
	var parts: RefCounted = ft.call("parts")
	var arr: Dictionary = parts.build_cluster(cid)
	var mesh: ArrayMesh = parts.make_mesh(arr, null)
	visual = ft.call("make_part_visual", mesh)
	add_child(visual)
	var sc := float(ft.get("_scale"))
	var bark: Array = arr.get("bark", [])
	var lo := Vector3(1e9, 1e9, 1e9)
	var hi := -lo
	if not bark.is_empty():
		var pos: PackedVector3Array = bark[Mesh.ARRAY_VERTEX]
		var step := maxi(1, pos.size() / 40)
		for i in range(0, pos.size(), step):
			var p := pos[i] * sc
			_pts.append(p)
			_rads.append(0.01)
			lo = lo.min(p)
			hi = hi.max(p)
	if _pts.is_empty():
		lo = Vector3.ZERO
		hi = Vector3.ONE * 0.3
	var area := Area3D.new()
	area.collision_layer = 32
	area.collision_mask = 0
	area.monitoring = false
	area.add_to_group("interact_twig")
	area.set_meta("twig_owner", self)
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = (hi - lo).max(Vector3.ONE * 0.3)
	cs.shape = box
	cs.position = (lo + hi) * 0.5
	area.add_child(cs)
	add_child(area)


## Falls onto the ground (a short drop and a tip onto its side).
func settle() -> void:
	var x0 := global_transform
	var x1 := TreeParts.rest_pose(x0, _pts, _rads, func(p: Vector3) -> float: return float(tree.call("_ground", p)))
	var tw := create_tween()
	tw.tween_method(func(t: float) -> void:
		global_transform = x0.interpolate_with(x1, t), 0.0, 1.0, 0.4).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)


## Picked up: gone. Returns how many twigs it counts as.
func pick_up() -> int:
	queue_free()
	return 1
