extends RefCounted
## Placeholder tool models, made of simple shapes (to be replaced
## with real models). Convention: the tip or the edge is at the origin.
##   chisel, gouge: handle towards +Y
##   axe: edge along Z, head towards +Y, handle along +X
##   knife: tip at the origin, blade along +X, edge at the bottom
##   saw: teeth along X, blade towards +Y, thickness along Z
##   sandpaper: base at the origin, little block towards +Y


# Scale of each tool: at true size, so close to the view,
# they would cover the point where you work.
const SCALES := [0.6, 0.8, 0.85, 0.8, 0.45, 0.7, 0.75, 0.8]


static func make(tool_id: int) -> Node3D:
	var root := Node3D.new()
	root.name = "Tool%d" % tool_id
	var pivot := Node3D.new()
	pivot.scale = Vector3.ONE * SCALES[tool_id]
	root.add_child(pivot)
	match tool_id:
		0:
			_axe(pivot)
		1:
			_chisel(pivot, false)
		2:
			_knife(pivot)
		3:
			_chisel(pivot, true)
		4:
			_saw(pivot)
		5:
			_sanding_block(pivot)
		6:
			_drawknife(pivot)
		7:
			_scraper(pivot)
	return root


# Scraper: rectangular steel blade, edge along X at the origin, towards +Y.
static func _scraper(root: Node3D) -> void:
	var steel := _mat(Color(0.7, 0.71, 0.74), 0.9, 0.25)
	_part(root, _box(Vector3(0.06, 0.04, 0.0008)), steel, Vector3(0.0, 0.02, 0.0))
	# the thumbs bending it a little, as when in use
	var skin := _mat(Color(0.86, 0.66, 0.52), 0.0, 0.7)
	for side in [-1.0, 1.0]:
		_part(root, _cyl(0.007, 0.008, 0.022), skin, Vector3(side * 0.016, 0.03, 0.006), Vector3(90.0, 0.0, 0.0))


# Two-handled knife: edge along X at the origin, blade towards +Y,
# two handles at the ends that rise and come towards the one pulling.
static func _drawknife(root: Node3D) -> void:
	var steel := _mat(Color(0.66, 0.67, 0.7), 0.9, 0.3)
	var wood := _mat(Color(0.55, 0.33, 0.17), 0.0, 0.55)
	_part(root, _box(Vector3(0.14, 0.024, 0.003)), steel, Vector3(0.0, 0.012, 0.0))
	for side in [-1.0, 1.0]:
		_part(root, _box(Vector3(0.012, 0.03, 0.004)), steel, Vector3(side * 0.076, 0.03, 0.0), Vector3(0.0, 0.0, side * -20.0))
		_part(root, _cyl(0.011, 0.011, 0.09), wood, Vector3(side * 0.09, 0.08, 0.0), Vector3(0.0, 0.0, side * -20.0))


static func _mat(color: Color, metallic: float, roughness: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.metallic = metallic
	m.roughness = roughness
	return m


static func _part(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, rot_deg := Vector3.ZERO) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	parent.add_child(mi)


static func _box(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b


static func _cyl(r_top: float, r_bottom: float, h: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = r_top
	c.bottom_radius = r_bottom
	c.height = h
	c.radial_segments = 16
	c.rings = 1
	return c


static func _chisel(root: Node3D, gouge: bool) -> void:
	var steel := _mat(Color(0.66, 0.67, 0.7), 0.9, 0.3)
	if gouge:
		_part(root, _cyl(0.0058, 0.0066, 0.075), steel, Vector3(0.0, 0.0375, 0.0))
	else:
		_part(root, _box(Vector3(0.016, 0.075, 0.0035)), steel, Vector3(0.0, 0.0375, 0.0))
	_part(root, _cyl(0.0095, 0.0095, 0.012), _mat(Color(0.35, 0.3, 0.22), 0.8, 0.4), Vector3(0.0, 0.081, 0.0))
	_part(root, _cyl(0.0125, 0.0105, 0.11), _mat(Color(0.56, 0.33, 0.17), 0.0, 0.55), Vector3(0.0, 0.142, 0.0))


static func _axe(root: Node3D) -> void:
	var steel := _mat(Color(0.6, 0.61, 0.64), 0.85, 0.35)
	_part(root, _box(Vector3(0.022, 0.07, 0.075)), steel, Vector3(0.0, 0.047, 0.0))
	var edge := PrismMesh.new()
	edge.size = Vector3(0.022, 0.012, 0.08)
	_part(root, edge, steel, Vector3(0.0, 0.006, 0.0), Vector3(0.0, 0.0, 180.0))
	_part(root, _cyl(0.013, 0.013, 0.34), _mat(Color(0.62, 0.42, 0.24), 0.0, 0.6), Vector3(0.16, 0.068, 0.0), Vector3(0.0, 0.0, 90.0))


# Carving knife (sloyd type): short pointed blade, straight back and edge that
# rises curved towards the tip, ferrule and oval handle. X = from the tip to the handle,
# Y = from the edge (y = 0) to the back, Z = thickness.
static func _knife(root: Node3D) -> void:
	var steel := _mat(Color(0.74, 0.75, 0.78), 0.9, 0.22)
	var profile := PackedVector2Array([
		Vector2(0.0, 0.0105), Vector2(0.006, 0.0035), Vector2(0.015, 0.0008), Vector2(0.026, 0.0),
		Vector2(0.058, 0.0), Vector2(0.06, 0.0125), Vector2(0.012, 0.013)])
	var blade := MeshInstance3D.new()
	blade.mesh = _prism(profile, 0.0018)
	steel.cull_mode = BaseMaterial3D.CULL_DISABLED
	blade.material_override = steel
	root.add_child(blade)
	# the polished edge along the lower border
	_part(root, _box(Vector3(0.034, 0.0012, 0.0006)), _mat(Color(0.92, 0.93, 0.95), 1.0, 0.1), Vector3(0.042, 0.0006, 0.0))
	# brass ferrule and oval wooden handle
	_part(root, _cyl(0.0085, 0.0085, 0.006), _mat(Color(0.72, 0.56, 0.3), 0.8, 0.35), Vector3(0.063, 0.0065, 0.0), Vector3(0.0, 0.0, 90.0))
	var handle := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = 0.0105
	cap.height = 0.1
	handle.mesh = cap
	handle.material_override = _mat(Color(0.52, 0.32, 0.17), 0.0, 0.55)
	handle.rotation_degrees = Vector3(0.0, 0.0, 90.0)
	handle.scale = Vector3(1.0, 1.0, 0.72) # oval, like a real handle
	handle.position = Vector3(0.115, 0.0065, 0.0)
	root.add_child(handle)


# Flat slab from the (convex) outline given in the XY plane, `thickness` thick in Z.
static func _prism(pts: PackedVector2Array, thickness: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h := thickness * 0.5
	var n := pts.size()
	for k in range(1, n - 1):
		# front and back faces (fan from the first point)
		for tri: Array in [[0, k, k + 1, h], [0, k + 1, k, -h]]:
			st.set_normal(Vector3(0.0, 0.0, signf(tri[3])))
			for idx: int in [tri[0], tri[1], tri[2]]:
				st.add_vertex(Vector3(pts[idx].x, pts[idx].y, tri[3]))
	for k in n:
		var a := pts[k]
		var b := pts[(k + 1) % n]
		var side := Vector3(b.y - a.y, a.x - b.x, 0.0).normalized()
		if side.dot(Vector3(a.x + b.x, a.y + b.y, 0.0) * 0.5 - Vector3(0.03, 0.007, 0.0)) < 0.0:
			side = -side
		st.set_normal(side)
		var q := [Vector3(a.x, a.y, h), Vector3(b.x, b.y, h), Vector3(b.x, b.y, -h), Vector3(a.x, a.y, -h)]
		for idx: int in [0, 2, 1, 0, 3, 2]:
			st.add_vertex(q[idx])
	return st.commit()


static func _saw(root: Node3D) -> void:
	var steel := _mat(Color(0.7, 0.71, 0.74), 0.9, 0.3)
	_part(root, _box(Vector3(0.3, 0.075, 0.0012)), steel, Vector3(0.0, 0.0395, 0.0))
	_part(root, _box(Vector3(0.3, 0.004, 0.0018)), _mat(Color(0.4, 0.4, 0.42), 0.9, 0.4), Vector3(0.0, 0.002, 0.0))
	_part(root, _box(Vector3(0.1, 0.09, 0.026)), _mat(Color(0.55, 0.3, 0.15), 0.0, 0.5), Vector3(0.19, 0.05, 0.0))


static func _sanding_block(root: Node3D) -> void:
	_part(root, _box(Vector3(0.075, 0.026, 0.048)), _mat(Color(0.7, 0.55, 0.36), 0.0, 0.8), Vector3(0.0, 0.015, 0.0))
	_part(root, _box(Vector3(0.077, 0.002, 0.05)), _mat(Color(0.8, 0.64, 0.42), 0.0, 1.0), Vector3(0.0, 0.001, 0.0))
