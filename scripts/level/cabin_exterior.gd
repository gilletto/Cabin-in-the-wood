extends RefCounted
## The outside of the cabin, seen from the forest: round logs that protrude at the
## corners (saddle notch, rows offset by half a log between long and
## short walls), log gables under the two-slope roof with shingles, ridge
## beam and purlins coming out of the gables, dry-stone plinth,
## stone chimney on the west side (outside the fireplace), step in front of the door.
## The inside is built by cabin_builder.gd: here only what is outside the outer
## face of the walls (local z < 0 in each wall's system).
## Meshes on visual layer 2 like the rest of the cabin; collisions on layer 1.

const CB := preload("res://scripts/level/cabin_builder.gd")
const LOG_WALL := preload("res://shaders/level/log_wall.gdshader")
const LOG_END := preload("res://shaders/level/log_end.gdshader")
const SHINGLES := preload("res://shaders/level/roof_shingles.gdshader")
const MASONRY := preload("res://shaders/level/stone_masonry.gdshader")

const T := 0.24 ## wall thickness: outer face at local z = -T
const LOG_OUT := 0.1 ## how far the logs protrude beyond the outer face
const CORNER_EXT := 0.34 ## protrusion of the logs beyond the outer corner
const PITCH := deg_to_rad(38.0)
const EAVE_OV := 0.5 ## eave overhang (beyond the logs)
const GABLE_OV_E := 0.5 ## roof overhang on the east gable
const GABLE_OV_W := 0.18 ## little on the west: there is the chimney
const ROOF_THICK := 0.12
const PLINTH_TOP := -0.02
const PLINTH_BOTTOM := -0.9
const PLINTH_OUT := 0.17 ## how far the plinth sticks out from the outer face
## Chimney (world coordinates): wide base against the west wall, then the flue.
const CHIMNEY_X0 := -5.25
const CHIMNEY_Z := Vector2(2.18, 3.82)
const CHIMNEY_SHOULDER := 3.9
const FLUE_X := Vector2(-5.1, -4.5)
const FLUE_Z := Vector2(2.6, 3.4)


## Eave line: height of the roof underside at the outer face of the logs.
static func eave_y() -> float:
	return CB.H


static func z_mid() -> float:
	return (CB.Z0 + CB.Z1) * 0.5


## Height of the roof underside at a given world z.
static func roof_under_y(z: float) -> float:
	var z_e := CB.Z0 - T - LOG_OUT
	return eave_y() + (absf(z_mid() - z_e) - absf(z - z_mid())) * tan(PITCH)


static func ridge_y() -> float:
	return roof_under_y(z_mid())


static func build(parent: Node3D) -> Dictionary:
	var root := Node3D.new()
	root.name = "CabinExterior"
	parent.add_child(root)
	var log_mat := ShaderMaterial.new()
	log_mat.shader = LOG_WALL
	var end_mat := ShaderMaterial.new()
	end_mat.shader = LOG_END
	var walls := CB._walls()
	var s := CB.row_height()
	var seed_value := 500
	for key: String in walls:
		var w: Array = walls[key]
		var p0: Vector3 = w[0]
		var d: Vector3 = w[1]
		var n: Vector3 = w[2]
		var length: float = w[3]
		var frame := Node3D.new()
		frame.name = "Outer" + key
		frame.transform = Transform3D(Basis(d, Vector3.UP, n), p0)
		root.add_child(frame)
		var holes: Array[Vector4] = []
		for o: Array in CB.OPENINGS:
			if o[0] == key:
				var lo := s * int(o[3])
				var hi := s * int(o[4])
				# on the short walls the rows are offset by half a log: the opening
				# outside widens by half a row (covered by the sill and lintel)
				if key in ["E", "W"] and o[5] != "fireplace":
					lo -= s * 0.5
					hi += s * 0.5
				holes.append(Vector4(o[1], o[2], lo, hi))
		seed_value += 7
		var gable := key in ["E", "W"]
		var meshes := _outer_wall(length, holes, seed_value, gable)
		CB._mi(frame, meshes[0], Transform3D(), log_mat)
		CB._mi(frame, meshes[1], Transform3D(), end_mat)
		for o: Array in CB.OPENINGS:
			if o[0] == key and o[5] != "fireplace":
				var hole := Vector4(o[1], o[2], s * int(o[3]), s * int(o[4]))
				_outer_trim(frame, hole, o[5] == "door", gable)
	_occluders(root)
	_beams(root, log_mat, end_mat)
	_roof(root)
	_plinth(root)
	_chimney(root)
	_door_step(root)
	return {"root": root}


# --- Log walls seen from outside ---------------------------------------------

## Mesh of the outer logs of a wall in the wall's system (x along the
## wall from the inner corner, z toward the inside): [wood, log ends].
## On the short walls (gable) the rows are offset by half a row and continue
## into the gable, getting shorter and shorter under the slopes.
static func _outer_wall(length: float, holes: Array[Vector4], seed_value: int, gable: bool) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var a := _arrays()
	var caps := _arrays()
	var s := CB.row_height()
	var r := s * 0.5 - 0.012
	var u_mid := length * 0.5
	var i := 0
	while true:
		var yc := s * (i + 0.5) if not gable else s * i
		if not gable and i >= CB.ROWS:
			break
		var log_rand := rng.randf()
		var ph := Vector2(rng.randf() * TAU, rng.randf() * TAU)
		var u_off := rng.randf_range(0.0, 20.0)
		var u0 := -T - CORNER_EXT - rng.randf_range(0.0, 0.05)
		var u1 := length + T + CORNER_EXT + rng.randf_range(0.0, 0.05)
		var in_gable := gable and yc + r > CB.H + 0.02
		if in_gable:
			# gable: the log ends under the slope (world z = u, up to the
			# orientation: the gable is symmetric around u_mid)
			var top := yc + r
			var half := (ridge_y() - top) / tan(PITCH)
			if half < 0.25:
				break
			u0 = u_mid - half
			u1 = u_mid + half
		var segs: Array[Vector2] = [Vector2(u0, u1)]
		if not in_gable:
			segs = _cut(segs, holes, yc - s * 0.5, yc + s * 0.5)
		for sg in segs:
			_log(a, sg.x, sg.y, yc, r, log_rand, ph, u_off, -1.0)
			# beyond the corners the log is free: also the inward half
			if sg.x < -T:
				_log(a, sg.x, minf(-T + 0.02, sg.y), yc, r, log_rand, ph, u_off, 1.0)
				_cap(caps, sg.x, yc, r, -1.0, log_rand)
			if sg.y > length + T:
				_log(a, maxf(length + T - 0.02, sg.x), sg.y, yc, r, log_rand, ph, u_off, 1.0)
				_cap(caps, sg.y, yc, r, 1.0, log_rand)
			if in_gable:
				# ends cut vertically under the slopes (inside the overhang, barely seen)
				_cap(caps, sg.x, yc, r, -1.0, log_rand)
				_cap(caps, sg.y, yc, r, 1.0, log_rand)
		i += 1
		if i > 60:
			break
	# mortar between the rows, only where there are logs on both sides
	var i_max := i
	for k in i_max:
		var yb := (s * (k + 0.5) if not gable else s * k) + r * 0.9
		var yt := yb + s - 2.0 * r * 0.9
		var ua := 0.0 - T
		var ub := length + T
		if gable and yt > CB.H:
			var half := (ridge_y() - (yt + s)) / tan(PITCH)
			if half < 0.3:
				break
			ua = u_mid - half
			ub = u_mid + half
		var segs: Array[Vector2] = [Vector2(ua, ub)]
		segs = _cut(segs, holes, yb, yt)
		for sg in segs:
			CB._quad(a, Vector3(sg.x, yb, -T - 0.028), Vector3(sg.y, yb, -T - 0.028),
				Vector3(sg.y, yt, -T - 0.028), Vector3(sg.x, yt, -T - 0.028), Vector3.FORWARD, Vector2(1.0, 1.0))
	return [_commit(a), _commit(caps)]


## Stretches of [u0, u1] free of openings in the band [ya, yb].
static func _cut(segs: Array[Vector2], holes: Array[Vector4], ya: float, yb: float) -> Array[Vector2]:
	for h in holes:
		if h.z >= yb - 0.001 or h.w <= ya + 0.001:
			continue
		var next: Array[Vector2] = []
		for sg in segs:
			if h.y <= sg.x or h.x >= sg.y:
				next.append(sg)
				continue
			if h.x > sg.x + 0.001:
				next.append(Vector2(sg.x, h.x))
			if h.y < sg.y - 0.001:
				next.append(Vector2(h.y, sg.y))
		segs = next
	return segs


## Half log along x, centered on the outer face (z = -T). side = -1: the half
## that sticks out; side = +1: the inward half (only beyond the corners).
## Same UV/UV2/TANGENT convention as cabin_builder._log_segment, so the
## log shader (log_wall) dresses them the same.
static func _log(a: Dictionary, u0: float, u1: float, yc: float, r: float, log_rand: float,
		ph: Vector2, u_off: float, side: float) -> void:
	const NA := 10
	if u1 - u0 < 0.02:
		return
	var nu := maxi(1, ceili((u1 - u0) / 0.35))
	var base := (a["pos"] as PackedVector3Array).size()
	for j in nu + 1:
		var u := lerpf(u0, u1, float(j) / nu)
		var depth := LOG_OUT * (1.0 + 0.1 * sin(u * 1.3 + ph.x) + 0.06 * sin(u * 3.7 + ph.y))
		var wob := 0.004 * sin(u * 0.9 + ph.y)
		for k in NA + 1:
			var ang := lerpf(-PI * 0.5, PI * 0.5, float(k) / NA)
			var p := Vector3(u, yc + wob * cos(ang) + r * sin(ang), -T + side * depth * cos(ang))
			var nrm := Vector3(0.0, sin(ang) / r, side * cos(ang) / depth).normalized()
			a["pos"].append(p)
			a["nrm"].append(nrm)
			a["uv"].append(Vector2(u + u_off, float(k) / NA))
			a["uv2"].append(Vector2(log_rand, 0.0))
			a["tan"].append_array([1.0, 0.0, 0.0, 1.0])
	for j in nu:
		for k in NA:
			var i00 := base + j * (NA + 1) + k
			var i10 := i00 + NA + 1
			CB._tri(a, i00, i10, i10 + 1)
			CB._tri(a, i00, i10 + 1, i00 + 1)


## End of a log (elliptical disc) at u, facing dir (+1 / -1 along x).
## UV = position in the disc (-1..1), UV2.x = the log's random number.
static func _cap(a: Dictionary, u: float, yc: float, r: float, dir: float, log_rand: float) -> void:
	const NS := 16
	var base := (a["pos"] as PackedVector3Array).size()
	var nrm := Vector3(dir, 0.0, 0.0)
	a["pos"].append(Vector3(u, yc, -T))
	a["nrm"].append(nrm)
	a["uv"].append(Vector2.ZERO)
	a["uv2"].append(Vector2(log_rand, 0.0))
	a["tan"].append_array([0.0, 0.0, 1.0, 1.0])
	for k in NS:
		var ang := TAU * k / NS
		var c := Vector2(cos(ang), sin(ang))
		a["pos"].append(Vector3(u, yc + c.y * r, -T + c.x * LOG_OUT))
		a["nrm"].append(nrm)
		a["uv"].append(c)
		a["uv2"].append(Vector2(log_rand, 0.0))
		a["tan"].append_array([0.0, 0.0, 1.0, 1.0])
	for k in NS:
		CB._tri(a, base, base + 1 + k, base + 1 + (k + 1) % NS)


# --- Occluders: the walls hide the forest from whoever is inside (and vice versa) -----------

## Solid boxes for each wall, leaving door and windows open (the fireplace
## mouth counts as solid: hearth and chimney cover it). They are needed with
## occlusion culling turned on in the project settings.
static func _occluders(root: Node3D) -> void:
	var walls := CB._walls()
	var s := CB.row_height()
	for key: String in walls:
		var w: Array = walls[key]
		var frame := Node3D.new()
		frame.name = "Occluder" + key
		frame.transform = Transform3D(Basis(w[1], Vector3.UP, w[2]), w[0])
		root.add_child(frame)
		var length: float = w[3]
		var holes: Array[Vector4] = []
		for o: Array in CB.OPENINGS:
			if o[0] == key and o[5] != "fireplace":
				holes.append(Vector4(o[1], o[2], s * int(o[3]), s * int(o[4])))
		holes.sort_custom(func(a: Vector4, b: Vector4) -> bool: return a.x < b.x)
		var rects: Array[Rect2] = []
		var u := -T
		for h in holes:
			rects.append(Rect2(u, 0.0, h.x - u, CB.H))
			rects.append(Rect2(h.x, 0.0, h.y - h.x, h.z))
			rects.append(Rect2(h.x, h.w, h.y - h.x, CB.H - h.w))
			u = h.y
		rects.append(Rect2(u, 0.0, length + T - u, CB.H))
		for r in rects:
			if r.size.x < 0.05 or r.size.y < 0.05:
				continue
			var oi := OccluderInstance3D.new()
			var box := BoxOccluder3D.new()
			box.size = Vector3(r.size.x, r.size.y, 0.16)
			oi.occluder = box
			oi.position = Vector3(r.position.x + r.size.x * 0.5, r.position.y + r.size.y * 0.5, -T * 0.5)
			frame.add_child(oi)


# --- Door and window frames, outside --------------------------------------------

static func _outer_trim(frame: Node3D, hole: Vector4, is_door: bool, gable: bool) -> void:
	var trim := CB._planks(1.0, Color(0.33, 0.24, 0.16), Color(0.2, 0.14, 0.09), 131.0 + hole.x, 0.5)
	var s := CB.row_height()
	var z := -T - 0.05
	var cx := (hole.x + hole.y) * 0.5
	var hw := hole.y - hole.x
	var hh := hole.w - hole.z
	# on the short walls the offset band (half a row) above and below must be covered
	var extra := s * 0.5 + 0.03 if gable else 0.0
	var side_w := 0.12
	CB._board(frame, Vector3(hole.x - side_w * 0.5 + 0.02, hole.z + hh * 0.5, z), hh + 2.0 * extra + 0.12, side_w, 0.09,
		Vector3.UP, Vector3.FORWARD, trim)
	CB._board(frame, Vector3(hole.y + side_w * 0.5 - 0.02, hole.z + hh * 0.5, z), hh + 2.0 * extra + 0.12, side_w, 0.09,
		Vector3.UP, Vector3.FORWARD, trim)
	var head_h := 0.13 + extra
	CB._board(frame, Vector3(cx, hole.w + head_h * 0.5 - 0.02, z - 0.005), hw + 0.32, head_h, 0.1,
		Vector3.RIGHT, Vector3.FORWARD, trim)
	if not is_door:
		var sill_h := 0.07 + extra
		CB._board(frame, Vector3(cx, hole.z - sill_h * 0.5 + 0.02, z), hw + 0.22, sill_h, 0.09,
			Vector3.RIGHT, Vector3.FORWARD, trim)
		# sloped outer sill (the water runs off outside)
		var b := CB._board(frame, Vector3(cx, hole.z + 0.005, z - 0.06), hw + 0.3, 0.17, 0.035,
			Vector3.RIGHT, Vector3.UP, trim)
		b.rotate_object_local(Vector3.RIGHT, -0.12)
	# outer reveal: lines the thickness between the frame and the face of the logs
	var reveal := CB._planks(1.0, Color(0.3, 0.22, 0.15), Color(0.19, 0.13, 0.085), 151.0 + hole.x, 0.5)
	var dz := -T - 0.04
	CB._board(frame, Vector3(hole.x + 0.012, hole.z + hh * 0.5, dz + 0.02), hh, 0.12, 0.024, Vector3.UP, Vector3.RIGHT, reveal)
	CB._board(frame, Vector3(hole.y - 0.012, hole.z + hh * 0.5, dz + 0.02), hh, 0.12, 0.024, Vector3.UP, Vector3.LEFT, reveal)
	CB._board(frame, Vector3(cx, hole.w - 0.012, dz + 0.02), hw, 0.12, 0.024, Vector3.RIGHT, Vector3.DOWN, reveal)


# --- Beams coming out of the gables: ridge and purlins --------------------------------

static func _beams(root: Node3D, log_mat: ShaderMaterial, end_mat: ShaderMaterial) -> void:
	var a := _arrays()
	var caps := _arrays()
	var x0 := CB.X0 - T - GABLE_OV_W - 0.08
	var x1 := CB.X1 + T + GABLE_OV_E + 0.12
	var zm := z_mid()
	var half_span := zm - (CB.Z0 - T - LOG_OUT)
	# ridge and a purlin halfway down each slope, just under the decking
	var rows := [[zm, ridge_y() - 0.13, 0.13], [zm - half_span * 0.5, roof_under_y(zm - half_span * 0.5) - 0.11, 0.11],
		[zm + half_span * 0.5, roof_under_y(zm + half_span * 0.5) - 0.11, 0.11]]
	var k := 0
	for b: Array in rows:
		k += 1
		_round_log(a, caps, Vector3(x0, b[1], b[0]), x1 - x0, b[2], 0.37 * k)
	var frame := Node3D.new()
	frame.name = "RoofBeams"
	root.add_child(frame)
	CB._mi(frame, _commit(a), Transform3D(), log_mat)
	CB._mi(frame, _commit(caps), Transform3D(), end_mat)


## Whole round log along +x from `start`, with the two ends.
static func _round_log(a: Dictionary, caps: Dictionary, start: Vector3, length: float, r: float, log_rand: float) -> void:
	const NA := 14
	var nu := maxi(1, ceili(length / 0.4))
	var base := (a["pos"] as PackedVector3Array).size()
	for j in nu + 1:
		var u := length * float(j) / nu
		var rr := r * (1.0 + 0.04 * sin(u * 1.7 + log_rand * 9.0))
		for kk in NA + 1:
			var ang := TAU * float(kk) / NA
			var c := Vector2(cos(ang), sin(ang))
			a["pos"].append(start + Vector3(u, c.y * rr, c.x * rr))
			a["nrm"].append(Vector3(0.0, c.y, c.x))
			a["uv"].append(Vector2(u + log_rand * 7.0, float(kk) / NA * 2.0))
			a["uv2"].append(Vector2(log_rand, 0.0))
			a["tan"].append_array([1.0, 0.0, 0.0, 1.0])
	for j in nu:
		for kk in NA:
			var i00 := base + j * (NA + 1) + kk
			var i10 := i00 + NA + 1
			CB._tri(a, i00, i10, i10 + 1)
			CB._tri(a, i00, i10 + 1, i00 + 1)
	for e in 2:
		var x := start.x + (length if e == 1 else 0.0)
		var dir := 1.0 if e == 1 else -1.0
		var cb := (caps["pos"] as PackedVector3Array).size()
		caps["pos"].append(Vector3(x, start.y, start.z))
		caps["nrm"].append(Vector3(dir, 0.0, 0.0))
		caps["uv"].append(Vector2.ZERO)
		caps["uv2"].append(Vector2(log_rand, 0.0))
		caps["tan"].append_array([0.0, 0.0, 1.0, 1.0])
		for kk in 16:
			var ang := TAU * kk / 16.0
			var c := Vector2(cos(ang), sin(ang))
			caps["pos"].append(Vector3(x, start.y + c.y * r, start.z + c.x * r))
			caps["nrm"].append(Vector3(dir, 0.0, 0.0))
			caps["uv"].append(c)
			caps["uv2"].append(Vector2(log_rand, 0.0))
			caps["tan"].append_array([0.0, 0.0, 1.0, 1.0])
		for kk in 16:
			CB._tri(caps, cb, cb + 1 + kk, cb + 1 + (kk + 1) % 16)


# --- Tetto ---------------------------------------------------------------------------

## Two slopes: decking below (boards along the ridge), shingles above, a ridge
## board. The decking is a tilted box; the shingles a surface
## with UV in meters (x along the ridge, y from the ridge line toward the eave).
static func _roof(root: Node3D) -> void:
	var frame := Node3D.new()
	frame.name = "Roof"
	root.add_child(frame)
	var zm := z_mid()
	var z_e := CB.Z0 - T - LOG_OUT
	var half := (zm - z_e) + EAVE_OV # in plan, from the ridge to the eave edge
	var slope_len := half / cos(PITCH)
	var x0 := CB.X0 - T - GABLE_OV_W
	var x1 := CB.X1 + T + GABLE_OV_E
	var deck := CB._planks(0.16, Color(0.36, 0.27, 0.19), Color(0.22, 0.16, 0.11), 171.0)
	var shingle_mat := ShaderMaterial.new()
	shingle_mat.shader = SHINGLES
	var wood_photo := "res://assets/textures/trunks/rough_wood_diff_1k.jpg"
	if ResourceLoader.exists(wood_photo):
		shingle_mat.set_shader_parameter("photo_wood", load(wood_photo))
		shingle_mat.set_shader_parameter("photo_mix", 0.8)
	var top := _arrays()
	for side: float in [-1.0, 1.0]:
		# side = -1: north slope (toward lower z), +1: south slope (toward the door)
		var dir := Vector3(0.0, -sin(PITCH), side * cos(PITCH)) # from the ridge down along the slope
		var up := Vector3(0.0, cos(PITCH), side * sin(PITCH)) # normal of the slope
		var ridge := Vector3((x0 + x1) * 0.5, ridge_y(), zm)
		var centre := ridge + dir * slope_len * 0.5 + up * ROOF_THICK * 0.5
		# decking: grain along x (ridge), boards side by side along the slope, visible face up
		var bm := BoxMesh.new()
		bm.size = Vector3(x1 - x0, ROOF_THICK, slope_len + 0.02)
		var basis := Basis(Vector3.RIGHT, up, Vector3.RIGHT.cross(up))
		CB._mi(frame, bm, Transform3D(basis, centre), deck)
		# shingles just above the decking
		var o := ridge + up * (ROOF_THICK + 0.012)
		var p00 := o + Vector3(x0 - 0.02, 0.0, 0.0)
		var p10 := o + Vector3(x1 + 0.02, 0.0, 0.0)
		var ext := slope_len + 0.03
		var p01 := p00 + dir * ext
		var p11 := p10 + dir * ext
		var b0 := (top["pos"] as PackedVector3Array).size()
		for p: Vector3 in [p00, p10, p11, p01]:
			top["pos"].append(p)
			top["nrm"].append(up)
			# UV: meters along the ridge, meters from the ridge toward the eave
			top["uv"].append(Vector2(p.x, (p - o).dot(dir)))
			top["uv2"].append(Vector2(0.5 + 0.5 * side, 0.0)) # x: 0 north, 1 south
			top["tan"].append_array([1.0, 0.0, 0.0, 1.0])
		CB._tri(top, b0, b0 + 1, b0 + 2)
		CB._tri(top, b0, b0 + 2, b0 + 3)
	CB._mi(frame, _commit(top), Transform3D(), shingle_mat)
	# ridge board (two boards in a gable shape)
	var cap_mat := CB._planks(1.0, Color(0.3, 0.24, 0.18), Color(0.18, 0.14, 0.1), 181.0, 0.5)
	for side: float in [-1.0, 1.0]:
		var up := Vector3(0.0, cos(PITCH), side * sin(PITCH))
		var dir := Vector3(0.0, -sin(PITCH), side * cos(PITCH))
		var c := Vector3((x0 + x1) * 0.5, ridge_y(), zm) + up * (ROOF_THICK + 0.035) + dir * 0.07
		var bm := BoxMesh.new()
		bm.size = Vector3(x1 - x0 + 0.06, 0.03, 0.16)
		CB._mi(frame, bm, Transform3D(Basis(Vector3.RIGHT, up, Vector3.RIGHT.cross(up)), c), cap_mat)
	# wall plate along the long walls: closes the gap between logs and roof
	var plate := CB._planks(1.0, Color(0.3, 0.21, 0.14), Color(0.18, 0.12, 0.08), 191.0, 0.5)
	for z: float in [CB.Z0 - T - 0.05, CB.Z1 + T + 0.05]:
		var bm := BoxMesh.new()
		bm.size = Vector3(CB.X1 - CB.X0 + 2.0 * T + 0.4, 0.16, 0.2)
		CB._mi(frame, bm, Transform3D(Basis(), Vector3(0.0, CB.H + 0.04, z)), plate)


# --- Plinth, chimney, step -----------------------------------------------------

static func _masonry(tint: Color, soot := 0.0, moss := 0.6) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = MASONRY
	m.set_shader_parameter("tint", tint)
	m.set_shader_parameter("soot_top", soot)
	m.set_shader_parameter("moss_amount", moss)
	var dir := "res://assets/textures/stone/"
	for pair: Array in [["rock_surface_diff_1k.jpg", "photo_albedo"], ["rock_surface_nor_gl_1k.jpg", "photo_normal"]]:
		if ResourceLoader.exists(dir + pair[0]):
			m.set_shader_parameter(pair[1], load(dir + pair[0]))
	return m


static func _plinth(root: Node3D) -> void:
	var mat := _masonry(Color(0.93, 0.9, 0.86))
	var out := T + PLINTH_OUT
	var x0 := CB.X0 - out
	var x1 := CB.X1 + out
	var z0 := CB.Z0 - out
	var z1 := CB.Z1 + out
	var h := PLINTH_TOP - PLINTH_BOTTOM
	var yc := (PLINTH_TOP + PLINTH_BOTTOM) * 0.5
	var w := out + 0.1
	# four low walls (the inside is under the floor)
	for b: Array in [
			[Vector3((x0 + x1) * 0.5, yc, z0 + w * 0.5), Vector3(x1 - x0, h, w)],
			[Vector3((x0 + x1) * 0.5, yc, z1 - w * 0.5), Vector3(x1 - x0, h, w)],
			[Vector3(x0 + w * 0.5, yc, (z0 + z1) * 0.5), Vector3(w, h, z1 - z0 - 2.0 * w)],
			[Vector3(x1 - w * 0.5, yc, (z0 + z1) * 0.5), Vector3(w, h, z1 - z0 - 2.0 * w)]]:
		var bm := BoxMesh.new()
		bm.size = b[1]
		CB._mi(root, bm, Transform3D(Basis(), b[0]), mat)
		CB._box_body(root, b[1], Transform3D(Basis(), b[0]))


static func _chimney(root: Node3D) -> void:
	var mat := _masonry(Color(0.9, 0.88, 0.85), 1.0, 0.35)
	mat.set_shader_parameter("soot_from_y", ridge_y() - 0.2)
	var x_wall := CB.X0 - T + 0.02
	var base_size := Vector3(x_wall - CHIMNEY_X0, CHIMNEY_SHOULDER - PLINTH_BOTTOM, CHIMNEY_Z.y - CHIMNEY_Z.x)
	var base_c := Vector3((x_wall + CHIMNEY_X0) * 0.5, (CHIMNEY_SHOULDER + PLINTH_BOTTOM) * 0.5, (CHIMNEY_Z.x + CHIMNEY_Z.y) * 0.5)
	var bm := BoxMesh.new()
	bm.size = base_size
	CB._mi(root, bm, Transform3D(Basis(), base_c), mat)
	CB._box_body(root, base_size, Transform3D(Basis(), base_c))
	# sloped shoulder: a wedge from the wide base to the flue
	var top_y := ridge_y() + 0.75
	var flue := BoxMesh.new()
	flue.size = Vector3(FLUE_X.y - FLUE_X.x, top_y - CHIMNEY_SHOULDER + 0.3, FLUE_Z.y - FLUE_Z.x)
	CB._mi(root, flue, Transform3D(Basis(), Vector3((FLUE_X.x + FLUE_X.y) * 0.5, (top_y + CHIMNEY_SHOULDER - 0.3) * 0.5,
		(FLUE_Z.x + FLUE_Z.y) * 0.5)), mat)
	var sh := PrismMesh.new()
	sh.left_to_right = 0.5
	sh.size = Vector3(CHIMNEY_Z.y - CHIMNEY_Z.x, 0.55, base_size.x)
	# prism: the crest along local z; rotated so the crest runs along world x
	CB._mi(root, sh, Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(base_c.x, CHIMNEY_SHOULDER + 0.275, base_c.z)), mat)
	# cap: stone slab above the flue
	var cap := BoxMesh.new()
	cap.size = Vector3(FLUE_X.y - FLUE_X.x + 0.14, 0.07, FLUE_Z.y - FLUE_Z.x + 0.14)
	CB._mi(root, cap, Transform3D(Basis(), Vector3((FLUE_X.x + FLUE_X.y) * 0.5, top_y + 0.035, (FLUE_Z.x + FLUE_Z.y) * 0.5)),
		_masonry(Color(0.8, 0.78, 0.75), 1.0, 0.1))
	# black mouth of the flue
	var hole := BoxMesh.new()
	hole.size = Vector3(FLUE_X.y - FLUE_X.x - 0.24, 0.02, FLUE_Z.y - FLUE_Z.x - 0.24)
	CB._mi(root, hole, Transform3D(Basis(), Vector3((FLUE_X.x + FLUE_X.y) * 0.5, top_y + 0.072, (FLUE_Z.x + FLUE_Z.y) * 0.5)),
		CB._std(Color(0.02, 0.018, 0.016), 1.0))


## Ground height around the cabin (the forest generator respects it).
const GROUND_Y := -0.24
## Where the invisible threshold ramp touches the ground (world z).
const RAMP_END_Z := CB.Z1 + 1.55


## Stone slab in front of the door (door at x 2.05..2.95 on the south wall).
## The player (capsule) does not climb steps taller than ~5 cm: the collision is
## a gentle ramp from the threshold (y = 0) to the ground, the slab is only visible.
static func _door_step(root: Node3D) -> void:
	var mat := _masonry(Color(0.95, 0.93, 0.9), 0.0, 0.3)
	var size := Vector3(1.4, 0.3, 0.66)
	var c := Vector3(2.5, -0.08 - size.y * 0.5, CB.Z1 + T + PLINTH_OUT + size.z * 0.5 - 0.02)
	var bm := BoxMesh.new()
	bm.size = size
	CB._mi(root, bm, Transform3D(Basis(Vector3.UP, 0.03), c), mat)
	var a := Vector3(2.5, 0.0, CB.Z1 + 0.2)
	var b := Vector3(2.5, GROUND_Y - 0.02, RAMP_END_Z)
	var along := b - a
	var slope := atan2(-along.y, along.z)
	var ramp_size := Vector3(1.5, 0.4, along.length())
	var basis := Basis(Vector3.RIGHT, slope)
	var centre := (a + b) * 0.5 - basis.y * ramp_size.y * 0.5
	CB._box_body(root, ramp_size, Transform3D(basis, centre))


# --- Utilities -----------------------------------------------------------------------

static func _arrays() -> Dictionary:
	return {"pos": PackedVector3Array(), "nrm": PackedVector3Array(), "uv": PackedVector2Array(),
		"uv2": PackedVector2Array(), "tan": PackedFloat32Array(), "idx": PackedInt32Array()}


static func _commit(a: Dictionary) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	if (a["idx"] as PackedInt32Array).is_empty():
		return mesh
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = a["pos"]
	arr[Mesh.ARRAY_NORMAL] = a["nrm"]
	arr[Mesh.ARRAY_TANGENT] = a["tan"]
	arr[Mesh.ARRAY_TEX_UV] = a["uv"]
	arr[Mesh.ARRAY_TEX_UV2] = a["uv2"]
	arr[Mesh.ARRAY_INDEX] = a["idx"]
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return mesh
