extends Node3D
## A bundle of brushwood: WoodRules.BUNDLE_N twigs picked up in the forest, tied with two bands
## (cabin.gd makes one when the player has gathered enough). Kindling for later; carrying it comes
## with the carry milestone (M5).

var twigs := 10


## A bundle lying on the ground at `at`, along `along` (horizontal), with this bark material.
static func make(at: Vector3, along: Vector3, bark: Material, n: int) -> Node3D:
	var b: Node3D = (load("res://scripts/felling/brush_bundle.gd") as GDScript).new()
	b.name = "BrushBundle"
	b.twigs = n
	b.call("_build", bark)
	var x := Vector3(along.x, 0.0, along.z).normalized() if Vector3(along.x, 0.0, along.z).length() > 0.01 else Vector3.RIGHT
	b.transform = Transform3D(Basis(x, Vector3.UP, x.cross(Vector3.UP)), at + Vector3.UP * 0.1)
	return b


func _build(bark: Material) -> void:
	add_to_group("brush_bundle")
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Time.get_ticks_usec())
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var stick := CylinderMesh.new()
	stick.radial_segments = 6
	stick.rings = 1
	var count := 16
	for i in count:
		var r := rng.randf_range(0.008, 0.02)
		stick.top_radius = r * 0.6
		stick.bottom_radius = r
		stick.height = rng.randf_range(0.9, 1.35)
		# packed in a round bundle along X, each a little askew and shifted
		var ang := TAU * i / count + rng.randf_range(-0.3, 0.3)
		var rad := 0.09 * sqrt(rng.randf())
		var off := Vector3(rng.randf_range(-0.12, 0.12), 0.1 + sin(ang) * rad, cos(ang) * rad)
		var bs := Basis(Vector3.BACK, PI * 0.5) * Basis(Vector3.UP, rng.randf() * TAU)
		bs = Basis(Vector3.UP, rng.randf_range(-0.06, 0.06)) * Basis(Vector3.BACK, rng.randf_range(-0.05, 0.05)) * bs
		st.append_from(stick, 0, Transform3D(bs, off))
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = bark
	add_child(mi)
	# two bands of twisted bark
	var band_mat := StandardMaterial3D.new()
	band_mat.albedo_color = Color(0.22, 0.16, 0.1)
	band_mat.roughness = 0.95
	for bx: float in [-0.25, 0.25]:
		var tor := TorusMesh.new()
		tor.inner_radius = 0.1
		tor.outer_radius = 0.118
		tor.rings = 12
		tor.ring_segments = 5
		var t := MeshInstance3D.new()
		t.mesh = tor
		t.material_override = band_mat
		t.transform = Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3(bx, 0.1, 0.0))
		add_child(t)
	var area := Area3D.new()
	area.collision_layer = 32
	area.collision_mask = 0
	area.monitoring = false
	area.add_to_group("interact_bundle")
	area.set_meta("bundle", self)
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.3, 0.35, 0.35)
	cs.shape = box
	cs.position = Vector3(0.0, 0.1, 0.0)
	area.add_child(cs)
	add_child(area)
