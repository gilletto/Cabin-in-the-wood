extends Node3D
## Trucioli, schegge e segatura.
##
## Schegge e riccioli cadono con la fisica; quando si fermano sul tavolo (o a
## terra) diventano istanze di una MultiMesh: migliaia di trucioli fermi costano
## quasi niente. La segatura è fatta di particelle GPU che si posano sul tavolo.

const CHIP_SHADER := preload("res://shaders/chip.gdshader")
const MAX_BAKED := 6000
## Lunghezze dei riccioli "pronti": un ricciolo staccato usa la variante più vicina,
## così tutti quelli fermi sul tavolo stanno in poche MultiMesh.
const CURL_LENGTHS := [0.012, 0.022, 0.035, 0.05, 0.07]
const KNIFE_CURL := Vector2(0.009, 0.0045) ## larghezza, raggio del primo giro
const GOUGE_CURL := Vector2(0.008, 0.0038)
const DRAWKNIFE_CURL := Vector2(0.024, 0.0065)
const CURL_KINDS := {"k": KNIFE_CURL, "g": GOUGE_CURL, "d": DRAWKNIFE_CURL}

@export var table_top_y := 0.93

var dust: GPUParticles3D
var baked_count := 0
var max_bodies := 160 ## trucioli con la fisica attiva insieme (dipende dalla qualità grafica)
var chip_material: ShaderMaterial

var _mat: ShaderMaterial
var _wedge: PrismMesh
var _curl_variants := {}
var _bodies: Array[RigidBody3D] = []
var _baked := {}
var _phys: PhysicsMaterial


func _ready() -> void:
	_mat = ShaderMaterial.new()
	_mat.shader = CHIP_SHADER
	chip_material = _mat
	_wedge = PrismMesh.new()
	_wedge.size = Vector3.ONE
	for kind in CURL_KINDS:
		var dims: Vector2 = CURL_KINDS[kind]
		for k in CURL_LENGTHS.size():
			_curl_variants["%s%d" % [kind, k]] = curl_mesh(CURL_LENGTHS[k], dims.x, dims.y)
	_phys = PhysicsMaterial.new()
	_phys.friction = 0.9
	_phys.bounce = 0.05
	_setup_dust()


## Nastro di legno arrotolato: parte dal filo della lama (origine), sale lungo +Y
## e si arrotola all'indietro verso +Z, stringendosi a ogni giro. Larghezza lungo X.
static func curl_mesh(length: float, width: float, r0: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var seg := clampi(int(length / 0.0012), 3, 70)
	var ds := length / seg
	var theta := 0.0
	var p := Vector3.ZERO
	var pa := Vector3.ZERO
	var pb := Vector3.ZERO
	var pn := Vector3.ZERO
	for i in seg + 1:
		var drift := width * 0.12 * theta / TAU
		var n := Vector3(0.0, -sin(theta), cos(theta))
		var a := p + Vector3(-width * 0.5 + drift, 0.0, 0.0)
		var b := p + Vector3(width * 0.5 + drift, 0.0, 0.0)
		if i > 0:
			st.set_normal(pn)
			st.add_vertex(pa)
			st.set_normal(pn)
			st.add_vertex(pb)
			st.set_normal(n)
			st.add_vertex(b)
			st.set_normal(pn)
			st.add_vertex(pa)
			st.set_normal(n)
			st.add_vertex(b)
			st.set_normal(n)
			st.add_vertex(a)
		pa = a
		pb = b
		pn = n
		var r := r0 * maxf(1.0 - 0.07 * theta, 0.45)
		p += Vector3(0.0, cos(theta), sin(theta)) * ds
		theta += ds / r
	return st.commit()


## Stacca dalla lama un ricciolo lungo `length`, nella posa `xform`.
## `kind`: "k" coltello, "g" sgorbia, "d" coltello a due manici.
func spawn_curl_at(length: float, kind: String, xform: Transform3D, color: Color, vel: Vector3) -> void:
	var best := 0
	for k in CURL_LENGTHS.size():
		if absf(CURL_LENGTHS[k] - length) < absf(CURL_LENGTHS[best] - length):
			best = k
	var mesh: ArrayMesh = _curl_variants["%s%d" % [kind, best]]
	var aabb := mesh.get_aabb()
	_spawn(mesh, xform, Vector3.ONE, aabb.size, aabb.get_center(), color, vel, 1.6)


## Schegge (ascia, scalpello): piccoli cunei che schizzano via dalla superficie.
func spawn_wedges(pos: Vector3, normal: Vector3, count: int, size_min: float, size_max: float,
		color: Color, speed: float) -> void:
	for i in count:
		var s := randf_range(size_min, size_max)
		var sc := Vector3(s, s * randf_range(0.35, 0.6), s * randf_range(0.6, 1.1))
		var dir := (normal + Vector3(randf_range(-0.7, 0.7), randf_range(-0.2, 0.7), randf_range(-0.7, 0.7))).normalized()
		var c := color.lerp(Color(1.0, 1.0, 1.0), randf_range(0.0, 0.08))
		var rot := Basis.from_euler(Vector3(randf() * TAU, randf() * TAU, randf() * TAU))
		_spawn(_wedge, Transform3D(rot, pos + dir * s * 0.5), sc, sc, Vector3.ZERO, c, dir * speed * randf_range(0.6, 1.3), 0.2)


## Segatura: accende o spegne il getto di polvere nel punto indicato.
func dust_at(pos: Vector3, on: bool) -> void:
	if on:
		dust.global_position = pos
	if dust.emitting != on:
		dust.emitting = on


func count() -> int:
	return _bodies.size() + baked_count


# Solo per le misure del test automatico.
var debug_ignore_piece := false


func clear_all() -> void:
	for b in _bodies:
		if is_instance_valid(b):
			b.queue_free()
	_bodies.clear()
	for mmi in _baked.values():
		mmi.multimesh.visible_instance_count = 0
	baked_count = 0
	dust.restart()
	dust.emitting = false


func _spawn(mesh: Mesh, xform: Transform3D, scale3: Vector3, shape_size: Vector3, shape_offset: Vector3,
		color: Color, vel: Vector3, damp: float) -> void:
	while _bodies.size() >= max_bodies:
		var old: RigidBody3D = _bodies.pop_front()
		if is_instance_valid(old):
			if _on_surface(old):
				_bake(old)
			else:
				old.queue_free()
	var b := RigidBody3D.new()
	# i trucioli urtano tavolo, pavimento e pezzo, ma non tra loro
	b.collision_layer = 4
	b.collision_mask = 1 if debug_ignore_piece else 1 | 2
	# niente collisione continua (CCD): con centinaia di trucioli costava 45 ms per frame
	b.continuous_cd = false
	b.physics_material_override = _phys
	b.linear_damp = damp
	b.angular_damp = 0.8
	b.mass = maxf(scale3.x * scale3.y * scale3.z * 450.0, 0.0002)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.scale = scale3
	mi.material_override = _mat
	# ombre di oggetti così piccoli quasi non si vedono (ci pensa l'SSAO) e costano
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	b.add_child(mi)
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(maxf(shape_size.x, 0.001), maxf(shape_size.y, 0.001), maxf(shape_size.z, 0.001))
	cs.shape = box
	cs.position = shape_offset
	b.add_child(cs)
	b.set_meta("mesh", mesh)
	b.set_meta("scale", scale3)
	b.set_meta("color", color)
	b.set_meta("age", 0.0)
	add_child(b)
	b.global_transform = xform.orthonormalized()
	b.linear_velocity = vel
	b.angular_velocity = Vector3(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * 18.0
	mi.set_instance_shader_parameter("chip_tint", _lin(color))
	_bodies.append(b)


func _physics_process(delta: float) -> void:
	var i := 0
	while i < _bodies.size():
		var b := _bodies[i]
		if not is_instance_valid(b):
			_bodies.remove_at(i)
			continue
		var age: float = b.get_meta("age") + delta
		b.set_meta("age", age)
		if b.global_position.y < -1.0:
			b.queue_free()
			_bodies.remove_at(i)
			continue
		var resting := b.sleeping or (age > 1.5 and b.linear_velocity.length() < 0.03)
		if resting and _on_surface(b):
			_bake(b)
			_bodies.remove_at(i)
			continue
		i += 1


# Fermo sul tavolo o sul pavimento (non sul pezzo, che può ancora girare).
func _on_surface(b: RigidBody3D) -> bool:
	var y := b.global_position.y
	return y < table_top_y + 0.04 or y < 0.06


func _bake(b: RigidBody3D) -> void:
	var mesh: Mesh = b.get_meta("mesh")
	var mmi: MultiMeshInstance3D = _baked.get(mesh)
	if mmi == null:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = mesh
		mm.instance_count = MAX_BAKED
		mm.visible_instance_count = 0
		mmi = MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = _mat
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.custom_aabb = AABB(Vector3(-4.0, -0.5, -4.0), Vector3(8.0, 3.0, 8.0))
		add_child(mmi)
		_baked[mesh] = mmi
	var mmesh := mmi.multimesh
	var idx := mmesh.visible_instance_count
	if idx < MAX_BAKED:
		var sc: Vector3 = b.get_meta("scale")
		mmesh.set_instance_transform(idx, b.global_transform * Transform3D(Basis.from_scale(sc), Vector3.ZERO))
		var l := _lin(b.get_meta("color"))
		mmesh.set_instance_color(idx, Color(l.x, l.y, l.z))
		mmesh.visible_instance_count = idx + 1
		baked_count += 1
	b.queue_free()


## Colore in spazio lineare, come lo vuole lo shader dei trucioli.
static func lin(c: Color) -> Vector3:
	var l := c.srgb_to_linear()
	return Vector3(l.r, l.g, l.b)


func _lin(c: Color) -> Vector3:
	return lin(c)


func _setup_dust() -> void:
	dust = GPUParticles3D.new()
	dust.amount = 700
	dust.lifetime = 7.0
	dust.local_coords = false
	dust.emitting = false
	dust.collision_base_size = 0.002
	dust.visibility_aabb = AABB(Vector3(-3.0, -1.0, -3.0), Vector3(6.0, 4.0, 6.0))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.004
	pm.direction = Vector3(0.0, 1.0, 0.0)
	pm.spread = 80.0
	pm.initial_velocity_min = 0.03
	pm.initial_velocity_max = 0.22
	pm.gravity = Vector3(0.0, -3.0, 0.0)
	pm.damping_min = 0.4
	pm.damping_max = 1.2
	pm.scale_min = 0.5
	pm.scale_max = 1.5
	pm.collision_mode = ParticleProcessMaterial.COLLISION_RIGID
	pm.collision_friction = 1.0
	pm.collision_bounce = 0.0
	pm.color = Color(0.86, 0.73, 0.56)
	dust.process_material = pm
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.0012, 0.0005, 0.0012)
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 1.0
	mesh.material = m
	dust.draw_pass_1 = mesh
	add_child(dust)
	# la polvere si posa sul tavolo e sul pavimento
	var table_col := GPUParticlesCollisionBox3D.new()
	table_col.size = Vector3(1.6, 0.06, 0.75)
	table_col.position = Vector3(0.0, 0.9, 0.0)
	add_child(table_col)
	var floor_col := GPUParticlesCollisionBox3D.new()
	floor_col.size = Vector3(8.0, 0.1, 8.0)
	floor_col.position = Vector3(0.0, -0.05, 0.0)
	add_child(floor_col)
