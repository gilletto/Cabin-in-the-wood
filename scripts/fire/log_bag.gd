extends Node3D
## Burlap sack of firewood, next to the hearth. The mesh is a deformed lathe
## (belly, slightly narrow neck, folded-over rim, creases), with the cloth
## shader. A few logs stick out of the mouth (decoration only).
## The supply is endless: whoever uses it asks the fireplace for a new log.
## Click target: an Area3D on layer 32 (group "interact_fireplace", so that in
## walking mode the sack also leads to the fireplace).

const CLOTH_SHADER := preload("res://shaders/fire/cloth.gdshader")

const HEIGHT := 0.44
const RADIUS := 0.19
const SEG := 40
const RINGS := 26

var body: StaticBody3D
var area: Area3D
var mesh_instance: MeshInstance3D
var material: ShaderMaterial
var _hover := 0.0
var _hover_target := 0.0
var _deco: Array[Node3D] = []
var _wobble := 0.0


func _ready() -> void:
	material = ShaderMaterial.new()
	material.shader = CLOTH_SHADER
	mesh_instance = MeshInstance3D.new()
	mesh_instance.name = "Sack"
	mesh_instance.mesh = _build_mesh()
	mesh_instance.material_override = material
	add_child(mesh_instance)

	body = StaticBody3D.new()
	body.name = "SackBody"
	body.collision_layer = 1
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = RADIUS
	cyl.height = HEIGHT
	cs.shape = cyl
	cs.position = Vector3(0, HEIGHT * 0.5, 0)
	body.add_child(cs)
	add_child(body)

	area = Area3D.new()
	area.name = "SackArea"
	area.collision_layer = 32
	area.collision_mask = 0
	area.monitoring = false
	area.monitorable = true
	area.add_to_group("interact_fireplace")
	area.set_meta("prompt", tr("E — Fireplace"))
	area.set_meta("fire_bag", true)
	var acs := CollisionShape3D.new()
	var acyl := CylinderShape3D.new()
	acyl.radius = RADIUS + 0.05
	acyl.height = HEIGHT + 0.2
	acs.shape = acyl
	acs.position = Vector3(0, (HEIGHT + 0.2) * 0.5, 0)
	area.add_child(acs)
	add_child(area)


## Fills the mouth with a few decorative logs. maker(params, index) must
## return a Node3D (visual only) with its long axis along local X.
func fill(maker: Callable, count := 5) -> void:
	for d in _deco:
		d.queue_free()
	_deco.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	for i in count:
		var node: Node3D = maker.call(i)
		if node == null:
			continue
		add_child(node)
		# decoration only: out of the firewood registry
		if node.is_in_group("firewood"):
			node.remove_from_group("firewood")
		# standing, leaning a bit outward, in a crown inside the mouth
		var a := TAU * float(i) / count + rng.randf_range(-0.3, 0.3)
		var rr := RADIUS * rng.randf_range(0.25, 0.55)
		var lean := rng.randf_range(0.12, 0.32)
		var half_len := _half_length(node)
		var axis := Vector3(cos(a) * sin(lean), cos(lean), sin(a) * sin(lean)).normalized()
		var b := _basis_x_along(axis, rng.randf() * TAU)
		# the upper end sticks out a few cm above the rim
		var top_y := HEIGHT + rng.randf_range(0.04, 0.12)
		var centre := Vector3(cos(a) * rr, top_y - axis.y * half_len, sin(a) * rr)
		node.transform = Transform3D(b, centre)
		_deco.append(node)


## Centre of the mouth (world).
func mouth_position() -> Vector3:
	return to_global(Vector3(0, HEIGHT, 0))


func is_near(world_pos: Vector3, radius := 0.45) -> bool:
	var lp := to_local(world_pos)
	return Vector2(lp.x, lp.z).length() < radius and lp.y < HEIGHT + 0.5


func set_hover(on: bool) -> void:
	_hover_target = 1.0 if on else 0.0


## Small jolt of the cloth when a log is taken or put back.
func rustle() -> void:
	_wobble = 1.0


func _process(delta: float) -> void:
	_hover = move_toward(_hover, _hover_target, delta * 6.0)
	material.set_shader_parameter("hover", _hover)
	if _wobble > 0.0:
		_wobble = maxf(0.0, _wobble - delta * 2.5)
		var w := sin(_wobble * 18.0) * _wobble * 0.025
		mesh_instance.scale = Vector3(1.0 + w, 1.0 - w * 1.5, 1.0 + w)
		for d in _deco:
			d.rotation.z += w * 0.02


static func _half_length(node: Node3D) -> float:
	var aabb := AABB()
	var first := true
	for c in node.find_children("*", "VisualInstance3D", true, false):
		var vi := c as VisualInstance3D
		var a := vi.get_aabb()
		var xf := node.global_transform.affine_inverse() * vi.global_transform if node.is_inside_tree() \
				else _rel_xform(node, vi)
		a = xf * a
		aabb = a if first else aabb.merge(a)
		first = false
	if first:
		return 0.15
	return maxf(aabb.size.x * 0.5, 0.05)


static func _rel_xform(root: Node3D, n: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var cur: Node = n
	while cur != null and cur != root:
		if cur is Node3D:
			xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf


## Basis with the X axis along "axis" and a rotation around it.
static func _basis_x_along(axis: Vector3, roll: float) -> Basis:
	var x := axis.normalized()
	var helper := Vector3.FORWARD if absf(x.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT
	var y := helper.cross(x).normalized()
	var z := x.cross(y).normalized()
	return Basis(x, y, z) * Basis(Vector3.RIGHT, roll)


# --- sack mesh ---------------------------------------------------------------

## Profile (radius, height) for t in 0..1 along the surface: from the centre of
## the bottom, up the belly, to the rim, then the fold that drops outside.
func _profile(t: float) -> Vector2:
	if t < 0.12:
		# bottom: slightly hollowed disc, resting on the ground
		var k := t / 0.12
		return Vector2(RADIUS * 0.82 * k, 0.004 + 0.006 * sin(k * PI))
	if t < 0.84:
		var k := (t - 0.12) / 0.72
		var y := HEIGHT * k
		# low belly (the wood is heavy), narrower neck at the top
		var r := RADIUS * (0.82 + 0.26 * sin(minf(k * 1.9, 1.0) * PI * 0.5) - 0.12 * smoothstep(0.55, 1.0, k))
		if k < 0.08:
			r = lerpf(RADIUS * 0.82, r, k / 0.08)
		return Vector2(r, y)
	# fold: the rim rolls outward and drops a few cm
	var k := (t - 0.84) / 0.16
	var r_top := RADIUS * (0.82 + 0.26 - 0.12)
	var ang := k * PI * 1.05
	return Vector2(r_top + 0.018 * sin(ang) + 0.006 * k, HEIGHT + 0.012 * sin(ang) - 0.05 * k * k)


func _surface(theta: float, t: float) -> Vector3:
	var pr := _profile(t)
	var k := clampf(t / 0.84, 0.0, 1.0)
	# vertical creases stronger toward the neck and the base, irregular
	var folds := 0.035 * sin(theta * 6.0 + 1.3 * sin(theta * 2.0) + k * 2.5) * smoothstep(0.35, 1.0, k)
	folds += 0.02 * sin(theta * 11.0 + 4.0 * k) * smoothstep(0.55, 1.0, k)
	folds += 0.025 * sin(theta * 3.0 + 0.7) * (1.0 - smoothstep(0.0, 0.3, k)) * (1.0 if t >= 0.12 else 0.0)
	var bulge := 0.03 * sin(theta * 2.0 + 0.4) * sin(k * PI)
	var r := pr.x * (1.0 + folds + bulge)
	if t >= 0.84:
		r += 0.008 * sin(theta * 9.0)
	# the sack hangs a bit to one side
	var lean := Vector3(0.025, 0, -0.012) * k * k
	return Vector3(cos(theta) * r, pr.y, sin(theta) * r) + lean


func _fold_ao(theta: float, t: float) -> float:
	var k := clampf(t / 0.84, 0.0, 1.0)
	var f := -sin(theta * 6.0 + 1.3 * sin(theta * 2.0) + k * 2.5) * smoothstep(0.35, 1.0, k)
	f += -0.6 * sin(theta * 11.0 + 4.0 * k) * smoothstep(0.55, 1.0, k)
	var ao := clampf(f * 0.5, 0.0, 1.0) * 0.8
	if t >= 0.84:
		ao = maxf(ao, 0.5 * (1.0 - (t - 0.84) / 0.16)) # under the fold
	ao = maxf(ao, 0.6 * (1.0 - smoothstep(0.0, 0.03, _profile(t).y)) * (1.0 if t >= 0.12 else 0.0)) # ground contact
	return ao


func _build_mesh() -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	var circ := TAU * RADIUS
	var arc := 0.0
	var prev := _profile(0.0)
	var e := 0.002
	for j in RINGS + 1:
		var t := float(j) / RINGS
		var pr := _profile(t)
		arc += pr.distance_to(prev)
		prev = pr
		for i in SEG + 1:
			var th := TAU * float(i) / SEG
			var p := _surface(th, t)
			var dth := _surface(th + e, t) - _surface(th - e, t)
			var t0 := maxf(t - e, 0.0)
			var t1 := minf(t + e, 1.0)
			var dt := _surface(th, t1) - _surface(th, t0)
			var n := dth.cross(dt).normalized()
			if n.length_squared() < 0.5:
				n = Vector3.DOWN
			verts.append(p)
			norms.append(n)
			uvs.append(Vector2(float(i) / SEG * circ, arc))
			uv2s.append(Vector2(0.0, p.y))
			cols.append(Color(_fold_ao(th, t), 0, 0))
	var w := SEG + 1
	for j in RINGS:
		for i in SEG:
			var a := j * w + i
			var b := a + 1
			var c := a + w
			var d := c + 1
			# clockwise seen from outside (the normal points outward)
			var pa := verts[a]
			var cr := (verts[b] - pa).cross(verts[d] - pa)
			if cr.dot(norms[a] + norms[d]) > 0.0:
				idx.append_array([a, d, b, a, c, d])
			else:
				idx.append_array([a, b, d, a, d, c])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
