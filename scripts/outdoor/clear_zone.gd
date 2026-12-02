@tool
extends Node3D
## A zone where the automatic forest puts nothing (trees, rocks, plants):
## to leave room for what is arranged by hand. In the editor it shows as
## a transparent light-blue cylinder; in game it is not there.
## Added as a node under "HandPlaced" (scene scenes/forest/pieces/clear_zone.tscn).

@export var zone_radius := 5.0:
	set(v):
		zone_radius = maxf(v, 0.2)
		_update_gizmo()

var _gizmo: MeshInstance3D


func _ready() -> void:
	_update_gizmo()


func _update_gizmo() -> void:
	if not Engine.is_editor_hint() or not is_inside_tree():
		return
	if _gizmo == null:
		_gizmo = MeshInstance3D.new()
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.3, 0.75, 1.0, 0.22)
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_gizmo.material_override = mat
		add_child(_gizmo) # without owner: it does not end up in the saved scene
	var cyl := CylinderMesh.new()
	cyl.top_radius = zone_radius
	cyl.bottom_radius = zone_radius
	cyl.height = 6.0
	_gizmo.mesh = cyl
	_gizmo.position = Vector3(0.0, 2.0, 0.0)


## Radius in the plane (the node's scale counts).
func radius() -> float:
	var s := global_transform.basis.get_scale()
	return zone_radius * maxf(s.x, s.z)
