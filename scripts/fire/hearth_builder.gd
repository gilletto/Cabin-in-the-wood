extends RefCounted
## Builds the masonry fireplace from primitives: raised hearth slab,
## chimney breast with mouth and flared sides, blackened fire bricks,
## dark flue, wooden beam above the mouth, cast-iron grate and andirons.
## All coordinates are in the fireplace's LOCAL system: origin on the inner
## face of the wall at floor level, x across the mouth, +z toward
## the room, y up. The meshes are built directly in these
## coordinates (MeshInstance at identity), so the stone shader draws the
## masonry continuous from one face to the other.
## Static collisions on layer 1 (world).

const STONE_SHADER := preload("res://shaders/fire/stone.gdshader")
const PLANKS_SHADER := preload("res://shaders/planks.gdshader")

const FLOOR_Y := 0.18          # hearth floor = slab top
const SLAB_HALF_X := 0.78
const SLAB_Z := 1.06           # the slab juts out ~0.5 m past the breast
const BREAST_HALF_X := 0.75
const FRONT_Z := 0.56          # face of the chimney breast
const OPEN_HALF := 0.45        # mouth 0.9 m wide
const BACK_HALF := 0.31        # narrower back: flared sides
const BACK_Z := 0.06           # face of the back (depth 0.5 m)
const OPEN_TOP := 0.93         # mouth 0.75 m tall
const LINTEL_BACK_Z := 0.42    # thickness of the lintel
const FLUE_TOP := 1.65         # beyond: dark (the flue "continues")
const CEIL_Y := 2.6
const BEAM_Y0 := 1.05
const BEAM_H := 0.15
const BEAM_D := 0.2

# grate: the logs sit ~7 cm above the floor, air flows underneath
const GRATE_TOP := FLOOR_Y + 0.075
const GRATE_Z0 := 0.10
const GRATE_Z1 := 0.47
const GRATE_HALF_X := 0.27
const GRATE_BARS := 7
const BAR := 0.014
const ANDIRON_X := 0.335

const FIREBOX_CENTER := Vector3(0.0, FLOOR_Y, 0.30)
const EMBER_SIZE := Vector2(0.64, 0.40)
const SIM_BOX := Vector3(0.84, 1.0, 0.46)


## Half the inner width of the firebox at depth z.
static func half_width_at(z: float) -> float:
	var t := clampf((z - BACK_Z) / (FRONT_Z - BACK_Z), 0.0, 1.0)
	return lerpf(BACK_HALF, OPEN_HALF, t)


## True if the local point is inside the firebox.
static func in_firebox(p: Vector3, margin := 0.0) -> bool:
	if p.z < BACK_Z - margin or p.z > FRONT_Z + margin:
		return false
	if p.y < FLOOR_Y - 0.05 or p.y > OPEN_TOP + margin:
		return false
	return absf(p.x) <= half_width_at(p.z) + margin


static func build(root: Node3D, quality := 1) -> Dictionary:
	var hearth := Node3D.new()
	hearth.name = "Hearth"
	root.add_child(hearth)
	var mats := _materials(quality)

	# --- outer stone: chimney breast ---
	var outer := _new_st()
	var fz := FRONT_Z
	_quad_n(outer, Vector3(-BREAST_HALF_X, FLOOR_Y, fz), Vector3(-OPEN_HALF, FLOOR_Y, fz),
			Vector3(-OPEN_HALF, CEIL_Y, fz), Vector3(-BREAST_HALF_X, CEIL_Y, fz), Vector3.BACK)
	_quad_n(outer, Vector3(OPEN_HALF, FLOOR_Y, fz), Vector3(BREAST_HALF_X, FLOOR_Y, fz),
			Vector3(BREAST_HALF_X, CEIL_Y, fz), Vector3(OPEN_HALF, CEIL_Y, fz), Vector3.BACK)
	_quad_n(outer, Vector3(-OPEN_HALF, OPEN_TOP, fz), Vector3(OPEN_HALF, OPEN_TOP, fz),
			Vector3(OPEN_HALF, CEIL_Y, fz), Vector3(-OPEN_HALF, CEIL_Y, fz), Vector3.BACK)
	for s in [-1.0, 1.0]:
		var x: float = s * BREAST_HALF_X
		_quad_n(outer, Vector3(x, FLOOR_Y, 0.0), Vector3(x, FLOOR_Y, fz),
				Vector3(x, CEIL_Y, fz), Vector3(x, CEIL_Y, 0.0), Vector3(s, 0, 0))
	# stone brackets under the beam
	for s in [-1.0, 1.0]:
		_box_faces(outer, Vector3(s * 0.66, BEAM_Y0 - 0.06, fz + 0.065), Vector3(0.11, 0.12, 0.13))
	_add_mesh(hearth, "Breast", outer, mats.outer)

	# --- hearth slab (top) and its edges ---
	var slab_top := _new_st()
	_quad_n(slab_top, Vector3(-SLAB_HALF_X, FLOOR_Y, fz), Vector3(SLAB_HALF_X, FLOOR_Y, fz),
			Vector3(SLAB_HALF_X, FLOOR_Y, SLAB_Z), Vector3(-SLAB_HALF_X, FLOOR_Y, SLAB_Z), Vector3.UP)
	for s in [-1.0, 1.0]:
		var x0: float = s * BREAST_HALF_X
		var x1: float = s * SLAB_HALF_X
		_quad_n(slab_top, Vector3(minf(x0, x1), FLOOR_Y, 0.0), Vector3(maxf(x0, x1), FLOOR_Y, 0.0),
				Vector3(maxf(x0, x1), FLOOR_Y, fz), Vector3(minf(x0, x1), FLOOR_Y, fz), Vector3.UP)
	# they only receive shadows (the fire light is always above): they don't cast any,
	# so no false arcs from the double paraboloid on the floor (Low quality)
	_add_mesh(hearth, "SlabTop", slab_top, mats.slab).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var slab_side := _new_st()
	_quad_n(slab_side, Vector3(-SLAB_HALF_X, 0.0, SLAB_Z), Vector3(SLAB_HALF_X, 0.0, SLAB_Z),
			Vector3(SLAB_HALF_X, FLOOR_Y, SLAB_Z), Vector3(-SLAB_HALF_X, FLOOR_Y, SLAB_Z), Vector3.BACK)
	for s in [-1.0, 1.0]:
		var x: float = s * SLAB_HALF_X
		_quad_n(slab_side, Vector3(x, 0.0, 0.0), Vector3(x, 0.0, SLAB_Z),
				Vector3(x, FLOOR_Y, SLAB_Z), Vector3(x, FLOOR_Y, 0.0), Vector3(s, 0, 0))
	_add_mesh(hearth, "SlabEdge", slab_side, mats.slab_edge)

	# --- interior: blackened fire brick ---
	var inner := _new_st()
	var hw_l := half_width_at(LINTEL_BACK_Z)
	_quad_n(inner, Vector3(-BACK_HALF, FLOOR_Y, BACK_Z), Vector3(BACK_HALF, FLOOR_Y, BACK_Z),
			Vector3(BACK_HALF, FLUE_TOP, BACK_Z), Vector3(-BACK_HALF, FLUE_TOP, BACK_Z), Vector3.BACK)
	for s in [-1.0, 1.0]:
		var nrm := Vector3(-s * (FRONT_Z - BACK_Z), 0.0, OPEN_HALF - BACK_HALF).normalized()
		# flared side of the firebox
		_quad_n(inner, Vector3(s * BACK_HALF, FLOOR_Y, BACK_Z), Vector3(s * OPEN_HALF, FLOOR_Y, FRONT_Z),
				Vector3(s * OPEN_HALF, OPEN_TOP, FRONT_Z), Vector3(s * BACK_HALF, OPEN_TOP, BACK_Z), nrm)
		# continuation into the throat, behind the lintel
		_quad_n(inner, Vector3(s * BACK_HALF, OPEN_TOP, BACK_Z), Vector3(s * hw_l, OPEN_TOP, LINTEL_BACK_Z),
				Vector3(s * hw_l, FLUE_TOP, LINTEL_BACK_Z), Vector3(s * BACK_HALF, FLUE_TOP, BACK_Z), nrm)
	# under the lintel
	_quad_n(inner, Vector3(-hw_l, OPEN_TOP, LINTEL_BACK_Z), Vector3(hw_l, OPEN_TOP, LINTEL_BACK_Z),
			Vector3(OPEN_HALF, OPEN_TOP, FRONT_Z), Vector3(-OPEN_HALF, OPEN_TOP, FRONT_Z), Vector3.DOWN)
	# back of the lintel (front wall of the throat) and throat ceiling
	_quad_n(inner, Vector3(-hw_l, OPEN_TOP, LINTEL_BACK_Z), Vector3(hw_l, OPEN_TOP, LINTEL_BACK_Z),
			Vector3(hw_l, FLUE_TOP, LINTEL_BACK_Z), Vector3(-hw_l, FLUE_TOP, LINTEL_BACK_Z), Vector3.FORWARD)
	_quad_n(inner, Vector3(-BACK_HALF, FLUE_TOP, BACK_Z), Vector3(BACK_HALF, FLUE_TOP, BACK_Z),
			Vector3(hw_l, FLUE_TOP, LINTEL_BACK_Z), Vector3(-hw_l, FLUE_TOP, LINTEL_BACK_Z), Vector3.DOWN)
	_add_mesh(hearth, "Firebox", inner, mats.inner)

	var fb_floor := _new_st()
	var fy := FLOOR_Y + 0.0015
	_quad_n(fb_floor, Vector3(-BACK_HALF, fy, BACK_Z), Vector3(BACK_HALF, fy, BACK_Z),
			Vector3(OPEN_HALF, fy, FRONT_Z), Vector3(-OPEN_HALF, fy, FRONT_Z), Vector3.UP)
	_add_mesh(hearth, "FireboxFloor", fb_floor, mats.floor).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# --- wooden beam (mantel) ---
	var beam := MeshInstance3D.new()
	beam.name = "MantelBeam"
	var bm := BoxMesh.new()
	bm.size = Vector3(1.66, BEAM_H, BEAM_D)
	beam.mesh = bm
	beam.material_override = mats.beam
	beam.position = Vector3(0.0, BEAM_Y0 + BEAM_H * 0.5, fz + BEAM_D * 0.5)
	hearth.add_child(beam)

	# --- grate and andirons ---
	var iron := _new_st()
	var bar_len := GRATE_Z1 - GRATE_Z0
	var bar_zc := (GRATE_Z0 + GRATE_Z1) * 0.5
	var bars: Array[Vector3] = []
	for i in GRATE_BARS:
		var x := -GRATE_HALF_X + i * (2.0 * GRATE_HALF_X / (GRATE_BARS - 1))
		bars.append(Vector3(x, GRATE_TOP - BAR * 0.5, bar_zc))
		_box_faces(iron, bars[i], Vector3(BAR, BAR, bar_len))
		# small front teeth that hold the rim
		_box_faces(iron, Vector3(x, GRATE_TOP + 0.02, GRATE_Z1 - 0.006), Vector3(0.011, 0.04, 0.011))
	var rail_w := 2.0 * GRATE_HALF_X + 0.03
	for z in [GRATE_Z0 + 0.02, GRATE_Z1 - 0.02]:
		_box_faces(iron, Vector3(0.0, GRATE_TOP - BAR - 0.006, z), Vector3(rail_w, 0.012, 0.016))
	# raised front rim: keeps the logs in
	_box_faces(iron, Vector3(0.0, GRATE_TOP + 0.045, GRATE_Z1 - 0.006), Vector3(rail_w, 0.012, 0.014))
	# legs
	for sx in [-1.0, 1.0]:
		for z in [GRATE_Z0 + 0.02, GRATE_Z1 - 0.02]:
			var lh := GRATE_TOP - BAR - FLOOR_Y
			_box_faces(iron, Vector3(sx * (GRATE_HALF_X + 0.008), FLOOR_Y + lh * 0.5, z), Vector3(0.016, lh, 0.016))
	# andirons: front post with knob, bar running toward the back, foot
	for sx in [-1.0, 1.0]:
		var ax: float = sx * ANDIRON_X
		_cylinder(iron, Vector3(ax, FLOOR_Y, 0.505), 0.015, 0.27, 10)
		_box_faces(iron, Vector3(ax, FLOOR_Y + 0.009, 0.505), Vector3(0.03, 0.018, 0.12))
		_box_faces(iron, Vector3(ax, GRATE_TOP + 0.004, 0.345), Vector3(0.018, 0.018, 0.31))
		_box_faces(iron, Vector3(ax, FLOOR_Y + 0.04, 0.2), Vector3(0.016, 0.08, 0.016))
	var iron_mi := _add_mesh(hearth, "Grate", iron, mats.iron)
	iron_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	for sx in [-1.0, 1.0]:
		var knob := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.026
		sm.height = 0.05
		sm.radial_segments = 16
		sm.rings = 8
		knob.mesh = sm
		knob.material_override = mats.iron
		knob.position = Vector3(sx * ANDIRON_X, FLOOR_Y + 0.285, 0.505)
		hearth.add_child(knob)

	# --- collisions (layer 1) ---
	var body := StaticBody3D.new()
	body.name = "HearthBody"
	body.collision_layer = 1
	body.collision_mask = 0
	var pm := PhysicsMaterial.new()
	pm.friction = 0.8
	pm.bounce = 0.02
	body.physics_material_override = pm
	hearth.add_child(body)
	_col_box(body, Vector3(0, FLOOR_Y * 0.5, SLAB_Z * 0.5), Vector3(SLAB_HALF_X * 2.0, FLOOR_Y, SLAB_Z))
	# back
	_col_box(body, Vector3(0, (FLOOR_Y + CEIL_Y) * 0.5, (BACK_Z - 0.25) * 0.5),
			Vector3(OPEN_HALF * 2.0, CEIL_Y - FLOOR_Y, BACK_Z + 0.25))
	# outer pillars + flared sides (boxes rotated behind the face)
	var dz := FRONT_Z - BACK_Z
	var dx := OPEN_HALF - BACK_HALF
	var wl := sqrt(dz * dz + dx * dx)
	for s in [-1.0, 1.0]:
		_col_box(body, Vector3(s * (OPEN_HALF + BREAST_HALF_X) * 0.5, (FLOOR_Y + CEIL_Y) * 0.5, FRONT_Z * 0.5),
				Vector3(BREAST_HALF_X - OPEN_HALF, CEIL_Y - FLOOR_Y, FRONT_Z))
		# normal pointing out of the firebox (away from the fire)
		var out := Vector3(s * dz / wl, 0.0, -dx / wl)
		var th := 0.3
		var mid := Vector3(s * (OPEN_HALF + BACK_HALF) * 0.5, (FLOOR_Y + FLUE_TOP) * 0.5, (FRONT_Z + BACK_Z) * 0.5)
		var basis := Basis(out, Vector3.UP, out.cross(Vector3.UP))
		var xf := Transform3D(basis, mid + out * th * 0.5)
		_col_box_xf(body, xf, Vector3(th, FLUE_TOP - FLOOR_Y, wl))
	# lintel + plug above the throat
	_col_box(body, Vector3(0, (OPEN_TOP + CEIL_Y) * 0.5, (LINTEL_BACK_Z + FRONT_Z) * 0.5),
			Vector3(OPEN_HALF * 2.0, CEIL_Y - OPEN_TOP, FRONT_Z - LINTEL_BACK_Z))
	_col_box(body, Vector3(0, (FLUE_TOP + CEIL_Y) * 0.5, FRONT_Z * 0.5),
			Vector3(BREAST_HALF_X * 2.0, CEIL_Y - FLUE_TOP, FRONT_Z))
	# beam
	_col_box(body, beam.position, bm.size)
	# grate: thin bars, so the logs really rest on the bars
	for b in bars:
		_col_box(body, b, Vector3(BAR, BAR, bar_len))
	_col_box(body, Vector3(0.0, GRATE_TOP + 0.045, GRATE_Z1 - 0.006), Vector3(rail_w, 0.012, 0.014))
	for sx in [-1.0, 1.0]:
		var ax: float = sx * ANDIRON_X
		_col_box(body, Vector3(ax, FLOOR_Y + 0.15, 0.505), Vector3(0.03, 0.30, 0.03))
		_col_box(body, Vector3(ax, GRATE_TOP + 0.004, 0.345), Vector3(0.018, 0.018, 0.31))

	return {"node": hearth, "body": body, "materials": mats}


static func _materials(quality: int) -> Dictionary:
	var outer := ShaderMaterial.new()
	outer.shader = STONE_SHADER
	outer.set_shader_parameter("style", 0)
	outer.set_shader_parameter("stone_size", 0.15)
	outer.set_shader_parameter("mortar_width", 0.0085)
	outer.set_shader_parameter("mortar_color", Color(0.46, 0.43, 0.38))
	outer.set_shader_parameter("stone_a", Color(0.53, 0.5, 0.46))
	outer.set_shader_parameter("stone_b", Color(0.35, 0.33, 0.31))
	outer.set_shader_parameter("stone_c", Color(0.57, 0.47, 0.35))
	outer.set_shader_parameter("soot_outer", 1.0)
	outer.set_shader_parameter("seed", 3.0)
	_common(outer)

	var slab := ShaderMaterial.new()
	slab.shader = STONE_SHADER
	slab.set_shader_parameter("style", 2)
	slab.set_shader_parameter("stone_size", 0.34)
	slab.set_shader_parameter("mortar_width", 0.006)
	slab.set_shader_parameter("stone_relief", 0.004)
	slab.set_shader_parameter("stone_a", Color(0.44, 0.42, 0.39))
	slab.set_shader_parameter("stone_b", Color(0.33, 0.32, 0.30))
	slab.set_shader_parameter("stone_c", Color(0.42, 0.37, 0.31))
	slab.set_shader_parameter("mortar_color", Color(0.35, 0.33, 0.30))
	slab.set_shader_parameter("seed", 11.0)
	_common(slab)

	var slab_edge := ShaderMaterial.new()
	slab_edge.shader = STONE_SHADER
	slab_edge.set_shader_parameter("style", 0)
	slab_edge.set_shader_parameter("stone_size", 0.12)
	slab_edge.set_shader_parameter("stone_a", Color(0.42, 0.40, 0.37))
	slab_edge.set_shader_parameter("stone_b", Color(0.32, 0.30, 0.28))
	slab_edge.set_shader_parameter("seed", 7.0)
	_common(slab_edge)

	var inner := ShaderMaterial.new()
	inner.shader = STONE_SHADER
	inner.set_shader_parameter("style", 1)
	inner.set_shader_parameter("mortar_width", 0.008)
	inner.set_shader_parameter("stone_relief", 0.004)
	inner.set_shader_parameter("stone_a", Color(0.4, 0.28, 0.21))
	inner.set_shader_parameter("stone_b", Color(0.31, 0.21, 0.16))
	inner.set_shader_parameter("stone_c", Color(0.46, 0.37, 0.29))
	inner.set_shader_parameter("mortar_color", Color(0.45, 0.42, 0.38))
	inner.set_shader_parameter("soot_inner", 1.0)
	inner.set_shader_parameter("flue_dark_y", OPEN_TOP + 0.45)
	inner.set_shader_parameter("seed", 5.0)
	_common(inner)

	var fl := ShaderMaterial.new()
	fl.shader = STONE_SHADER
	fl.set_shader_parameter("style", 1)
	fl.set_shader_parameter("mortar_width", 0.006)
	fl.set_shader_parameter("stone_relief", 0.003)
	fl.set_shader_parameter("stone_a", Color(0.5, 0.36, 0.27))
	fl.set_shader_parameter("stone_b", Color(0.4, 0.28, 0.2))
	fl.set_shader_parameter("soot_inner", 0.75)
	fl.set_shader_parameter("ash_floor", 1.0)
	fl.set_shader_parameter("seed", 9.0)
	_common(fl)

	var iron := StandardMaterial3D.new()
	iron.albedo_color = Color(0.055, 0.05, 0.047)
	iron.metallic = 0.6
	iron.roughness = 0.62
	var nt := NoiseTexture2D.new()
	var noise := FastNoiseLite.new()
	noise.frequency = 0.05
	nt.noise = noise
	nt.width = 128
	nt.height = 128
	iron.roughness_texture = nt
	iron.uv1_triplanar = true
	iron.uv1_scale = Vector3(6, 6, 6)

	var beam := ShaderMaterial.new()
	beam.shader = PLANKS_SHADER
	beam.set_shader_parameter("plank_width", 1.0)
	beam.set_shader_parameter("plank_offset", 0.5)
	beam.set_shader_parameter("light_color", Color(0.36, 0.25, 0.16))
	beam.set_shader_parameter("dark_color", Color(0.2, 0.13, 0.08))
	beam.set_shader_parameter("ring_density", 45.0)
	beam.set_shader_parameter("seed", 3.0)
	beam.set_shader_parameter("roughness_base", 0.7)

	var mats := {"outer": outer, "slab": slab, "slab_edge": slab_edge, "inner": inner, "floor": fl,
			"iron": iron, "beam": beam}
	set_quality(mats, quality)
	return mats


static func _common(m: ShaderMaterial) -> void:
	m.set_shader_parameter("floor_y", FLOOR_Y)
	m.set_shader_parameter("open_top", OPEN_TOP)
	m.set_shader_parameter("open_half", OPEN_HALF)
	m.set_shader_parameter("back_z", BACK_Z)


## Quality: at "Low" the masonry stays, but without relief (less computation).
static func set_quality(mats: Dictionary, q: int) -> void:
	for k in ["outer", "slab", "slab_edge", "inner", "floor"]:
		var m := mats.get(k) as ShaderMaterial
		if m:
			m.set_shader_parameter("bump_strength", 0.0 if q == 0 else 1.0)


static func _new_st() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st


static func _add_mesh(parent: Node3D, node_name: String, st: SurfaceTool, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = st.commit()
	mi.material_override = mat
	parent.add_child(mi)
	return mi


## Flat quadrilateral a-b-c-d with the wanted normal: the vertex order
## is fixed so that the face is "front" on the normal's side
## (Godot: clockwise seen from outside).
static func _quad_n(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3) -> void:
	var cr := (b - a).cross(c - a)
	if cr.dot(n) > 0.0:
		var t := b
		b = d
		d = t
	st.set_normal(n)
	for v in [a, b, c, a, c, d]:
		st.set_normal(n)
		st.add_vertex(v)


static func _box_faces(st: SurfaceTool, c: Vector3, s: Vector3) -> void:
	var h := s * 0.5
	var x0 := c.x - h.x
	var x1 := c.x + h.x
	var y0 := c.y - h.y
	var y1 := c.y + h.y
	var z0 := c.z - h.z
	var z1 := c.z + h.z
	_quad_n(st, Vector3(x0, y0, z1), Vector3(x1, y0, z1), Vector3(x1, y1, z1), Vector3(x0, y1, z1), Vector3.BACK)
	_quad_n(st, Vector3(x0, y0, z0), Vector3(x1, y0, z0), Vector3(x1, y1, z0), Vector3(x0, y1, z0), Vector3.FORWARD)
	_quad_n(st, Vector3(x1, y0, z0), Vector3(x1, y0, z1), Vector3(x1, y1, z1), Vector3(x1, y1, z0), Vector3.RIGHT)
	_quad_n(st, Vector3(x0, y0, z0), Vector3(x0, y0, z1), Vector3(x0, y1, z1), Vector3(x0, y1, z0), Vector3.LEFT)
	_quad_n(st, Vector3(x0, y1, z0), Vector3(x1, y1, z0), Vector3(x1, y1, z1), Vector3(x0, y1, z1), Vector3.UP)
	_quad_n(st, Vector3(x0, y0, z0), Vector3(x1, y0, z0), Vector3(x1, y0, z1), Vector3(x0, y0, z1), Vector3.DOWN)


## Vertical cylinder (base at "base", radius r, height h), smooth normals.
static func _cylinder(st: SurfaceTool, base: Vector3, r: float, h: float, seg: int) -> void:
	for i in seg:
		var a0 := TAU * i / seg
		var a1 := TAU * (i + 1) / seg
		var n0 := Vector3(cos(a0), 0, sin(a0))
		var n1 := Vector3(cos(a1), 0, sin(a1))
		var p0 := base + n0 * r
		var p1 := base + n1 * r
		var up := Vector3(0, h, 0)
		# clockwise seen from outside
		for pr in [[p0, n0], [p0 + up, n0], [p1 + up, n1], [p0, n0], [p1 + up, n1], [p1, n1]]:
			st.set_normal(pr[1])
			st.add_vertex(pr[0])


static func _col_box(body: StaticBody3D, center: Vector3, size: Vector3) -> void:
	_col_box_xf(body, Transform3D(Basis.IDENTITY, center), size)


static func _col_box_xf(body: StaticBody3D, xf: Transform3D, size: Vector3) -> void:
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	cs.transform = xf
	body.add_child(cs)
