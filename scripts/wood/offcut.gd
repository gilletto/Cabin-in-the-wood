extends RigidBody3D
## Ritaglio staccato dal pezzo (per esempio dopo un taglio di sega): cade sul
## tavolo. Tiene la sua piccola griglia SDF, così in futuro si potrà riprendere
## e lavorare.

const SurfaceNets := preload("res://scripts/wood/surface_nets.gd")

var sdf := PackedFloat32Array()
var dims := Vector3i.ZERO
var voxel_size := 0.0015


@warning_ignore("integer_division")
func setup(p_sdf: PackedFloat32Array, p_dims: Vector3i, p_voxel: float, mesh_origin: Vector3,
		mat: Material, grain_offset: Vector3) -> void:
	sdf = p_sdf
	dims = p_dims
	voxel_size = p_voxel
	add_to_group("offcuts")
	collision_layer = 2
	collision_mask = 1 | 2 | 4
	continuous_cd = true
	var size := maxi(dims.x, maxi(dims.y, dims.z))
	var res := SurfaceNets.build_chunk(sdf, dims.x, dims.y, dims.z, 0, 0, 0, size, voxel_size, mesh_origin)
	if res.is_empty():
		queue_free()
		return
	var pos: PackedVector3Array = res[0]
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = pos
	arrays[Mesh.ARRAY_NORMAL] = res[1]
	arrays[Mesh.ARRAY_INDEX] = res[2]
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	add_child(mi)
	mi.set_instance_shader_parameter("grain_offset", grain_offset)
	# collisione: inviluppo convesso di un campione dei vertici
	var pts := PackedVector3Array()
	var stride := maxi(1, pos.size() / 240)
	for i in range(0, pos.size(), stride):
		pts.append(pos[i])
	var shape := ConvexPolygonShape3D.new()
	shape.points = pts
	var col := CollisionShape3D.new()
	col.shape = shape
	add_child(col)
	var solid := 0
	for v in sdf:
		if v < 0.0:
			solid += 1
	mass = maxf(solid * voxel_size * voxel_size * voxel_size * 550.0, 0.005)
	var pm := PhysicsMaterial.new()
	pm.friction = 0.8
	pm.bounce = 0.05
	physics_material_override = pm
	angular_velocity = Vector3(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), randf_range(-1.0, 1.0))
