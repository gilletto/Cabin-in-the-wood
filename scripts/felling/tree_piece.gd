extends RigidBody3D
## A piece of a felled tree lying on the ground (docs/design/destructible_trees.md, sections 6-7).
##
## After the fall the whole trunk is one piece (felling_tree.gd _make_first_piece). The axe cuts it
## across anywhere (bucking): each cut is a V, chopped from above with alternating faces, in an
## SDF window of wood aligned with the trunk at that point (sdf_window.gd). When few fibres still
## hold, the trunk parts: this piece keeps the stretch towards the butt, a new piece takes the rest,
## and each keeps its half of the window as its cut end. Any piece can be cut again.
##
## What a piece draws:
##  - the tree model (the same one-instance MultiMesh as the standing tree), keeping only its
##    stretch of the trunk tube and the branches growing from it (tree_piece.gdshaderinc: instance
##    uniforms set by _update_uniforms);
##  - the meshes of its windows, in the tree frame (wood and bark, with the tube's bark coordinates).
## Its collision: up to 8 cylinders along its stretch of the trunk (layer 1: you walk against it;
## 64: the axe sees it). It is frozen: after a cut, a piece without branches settles on the ground
## (both ends on the terrain), one with branches drops its cut end to the ground.
##
## Limbing (M4): a thick limb is cut off near where it leaves the trunk (a few strokes open a notch,
## then it parts: limb_piece.gd; a stub stays); twigs growing on the trunk are struck off whole
## (twig_item.gd). A cut across the trunk next to a limb waits until the limb is off.
##
## Frames: the body's frame is the felled trunk's (the tree frame moved by the tear point `hinge`);
## its child `space` is the tree frame itself (real metres), where the model and windows live.

const SdfWindow := preload("res://scripts/felling/sdf_window.gd")
const WoodRules := preload("res://scripts/felling/wood_rules.gd")
const TreeParts := preload("res://scripts/felling/tree_parts.gd")
const LimbPieceScript := preload("res://scripts/felling/limb_piece.gd")
const PIECE_LAYER := 64
const MAX_WINDOWS := 3 ## cut ends plus the cut in progress (shader slots)
const MAX_SHAPES := 8
const HALF_W := 0.065 ## half the axe's edge (as when felling)
const IN_MARGIN := 0.07 ## a stroke must land this far inside the cut's window (m)

signal hit_done(held: float)
## The trunk parted at this point (world): the pieces on both sides.
signal split_done(world_point: Vector3, pieces: Array)
signal chips_at(world_point: Vector3)
## A thick limb came off the trunk here (world): its radius (m) and the new piece (limb_piece.gd).
signal limb_off(world_point: Vector3, radius: float, piece: Node)
## Twigs struck off the trunk near this point (world).
signal twigs_off(world_point: Vector3, count: int)

var tree: Node3D = null ## the FellingTree this wood comes from
var skel: RefCounted = null
var scale_m := 1.0
var species := "beech"
var hinge := Vector3.ZERO ## tree frame: where the trunk tore off the stump (this body's origin)
var s_lo := 0.0 ## the piece's stretch of the main chain (model units)
var s_hi := 0.0
var open_lo := false ## reaches the butt (the felling band, W0)
var open_hi := false ## reaches the tip of the tree
var windows: Array = [] ## SdfWindow: the band (butt), the cut ends, the cut in progress
var model: MultiMeshInstance3D = null
var space: Node3D = null
var mass_kg := 0.0
var length_m := 0.0
var d_max := 0.0
var d_min := 0.0
var has_branches := false ## thick limbs still on it: they hold it up, it does not lie flat
var twigs := 0 ## twig clusters still on it
var hits := 0
var settled := true
var _limb_segs: Array = [] ## the bases of the thick limbs still on this stretch (TreeParts.segments, tree frame)
var _limb_body: StaticBody3D = null ## their collision: only the axe sees it

var _busy := false
var _queue: Array = []
## the worker task running (its Callable holds the window: it must be waited for, or the window
## outlives the script engine at exit and the game crashes on quit)
var _task := -1
var _aim_key := Vector4(1e9, 0, 0, 0)
var _version := 0 ## changes with every change of the wood (aim cache)
var _last_sign := 1.0 ## the blade's last lean along the trunk (kept when the aim is ambiguous)
var _pending_win: RefCounted = null ## a cut whose first stroke is still in the worker
var _splits := 0 ## times this piece parted: an aim from before a split is stale
var _parting := false ## the worker is splitting this piece (strokes now would be lost)
var _aim_cache := {}

## for tests: the longest worker job and split (ms), the longest main-thread step (µs)
static var job_ms_max := 0.0
static var split_ms_max := 0.0
static var main_us_max := 0
static var main_us := {"aim": 0, "hit": 0, "split": 0, "limb_off": 0, "settle": 0} ## the same, by kind of step
static var pieces_made := 0


## Main thread. ft: the FellingTree; the stretch [s0, s1] of the main chain (model units).
func init_piece(ft: Node3D, hinge3: Vector3, s0: float, s1: float, open0: bool, open1: bool) -> void:
	tree = ft
	skel = ft.get("_skel")
	scale_m = float(ft.get("_scale"))
	species = str(ft.get("species"))
	hinge = hinge3
	s_lo = s0
	s_hi = s1
	open_lo = open0
	open_hi = open1
	collision_layer = 1 | PIECE_LAYER
	collision_mask = 1
	freeze = true
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	set_meta("tree_piece", self)
	if space == null:
		space = Node3D.new()
		space.name = "Tree"
		space.position = -hinge
		add_child(space)
	pieces_made += 1


## A model for this piece: the felled tree's MultiMesh, with the same instance data.
func make_model(src: MultiMeshInstance3D) -> void:
	model = MultiMeshInstance3D.new()
	model.name = "Model"
	# shared (one instance, the same wind phase and crown shake); duplicating it would read its
	# buffer back from the video card (a ~30 ms stall)
	model.multimesh = src.multimesh
	model.cast_shadow = src.cast_shadow
	for p: String in ["hidden_limbs", "moss_north", "wind_amount"]:
		var v: Variant = src.get_instance_shader_parameter(p)
		if v != null:
			model.set_instance_shader_parameter(p, v)
	space.add_child(model)


## Takes an existing model node (the first piece: the felled tree's own).
func adopt_model(m: MultiMeshInstance3D) -> void:
	model = m


# --- Shape, mass, branches -------------------------------------------------------------------

## The stretch where there is trunk to stand on: from the tear (or the cut) up to where it gets
## thinner than 4 cm.
func _solid_range() -> Vector2:
	var a := s_lo
	if open_lo:
		a = maxf(a, skel.s_at_height(hinge.y / scale_m))
	var b := s_hi
	for i in skel.rs.size():
		if skel.rs[i] > a and skel.rr[i] * scale_m < 0.04:
			b = minf(b, skel.rs[i])
			break
	return Vector2(a, maxf(b, a + 0.01))


## Collision cylinders along the stretch, mass and centre of mass, size, branches.
func rebuild_body() -> void:
	for c in get_children():
		if c is CollisionShape3D:
			remove_child(c)
			c.free()
	var rg := _solid_range()
	var pts: Array[Vector3] = []
	var rads: Array[float] = []
	var ss: Array[float] = [rg.x]
	for i in skel.rs.size():
		if skel.rs[i] > rg.x and skel.rs[i] < rg.y:
			ss.append(skel.rs[i])
	ss.append(rg.y)
	var rho: float = WoodRules.GREEN_DENSITY.get(species, 950.0)
	var mass := 0.0
	var com := Vector3.ZERO
	d_max = 0.0
	d_min = 1e9
	for k in ss.size():
		var fr: Array = skel.frame(ss[k])
		var c: Vector3 = (fr[0] as Vector3) * scale_m
		var r: float = float(fr[4]) * scale_m * 1.02
		pts.append(c)
		rads.append(r)
		d_max = maxf(d_max, r * 2.0)
		d_min = minf(d_min, r * 2.0)
		if k > 0:
			var seg := c.distance_to(pts[k - 1])
			var rm := (r + rads[k - 1]) * 0.5
			var m := PI * rm * rm * seg * rho
			mass += m
			com += (c + pts[k - 1]) * 0.5 * m
	mass_kg = maxf(mass, 0.5)
	com = com / maxf(mass, 1e-6) if mass > 0.0 else pts[0]
	length_m = (rg.y - rg.x) * scale_m
	# merge into at most MAX_SHAPES cylinders of similar length
	var total := 0.0
	for k in range(1, pts.size()):
		total += pts[k].distance_to(pts[k - 1])
	var seg_len := maxf(total / MAX_SHAPES, minf(2.5, total))
	var a := 0
	var made := 0
	while a < pts.size() - 1 and made < MAX_SHAPES:
		var b := a + 1
		var acc := pts[a].distance_to(pts[b])
		while b < pts.size() - 1 and acc + pts[b].distance_to(pts[b + 1]) <= seg_len + 0.01:
			acc += pts[b].distance_to(pts[b + 1])
			b += 1
		if made == MAX_SHAPES - 1:
			b = pts.size() - 1
		var pa: Vector3 = pts[a] - hinge
		var pb: Vector3 = pts[b] - hinge
		var y := (pb - pa).normalized()
		var x := y.cross(Vector3.FORWARD if absf(y.z) < 0.9 else Vector3.RIGHT).normalized()
		var rr := 0.0
		for k in range(a, b + 1):
			rr = maxf(rr, rads[k])
		var cs := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = maxf(rr, 0.03)
		cyl.height = maxf(pa.distance_to(pb), 0.02)
		cs.shape = cyl
		cs.transform = Transform3D(Basis(x, y, x.cross(y)), (pa + pb) * 0.5)
		add_child(cs)
		made += 1
		a = b
	mass = mass_kg
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = com - hinge
	var nb := _count_branches()
	has_branches = nb.x > 0
	twigs = nb.y
	_rebuild_limb_bases()


## The thick limbs growing on this stretch that are still on the trunk (or being cut off): chain
## indices.
func _live_limbs() -> PackedInt32Array:
	var out := PackedInt32Array()
	var all_ch: Array = skel.header.get("chains", [])
	for ci in all_ch.size():
		var ch: Dictionary = all_ch[ci]
		var lid := int(ch["limb"])
		if int(ch["parent"]) != 0 or lid <= 0 or lid >= 255 or tree.call("limb_gone", lid):
			continue
		var ps := float(ch["parent_s"])
		if (not open_lo and ps < s_lo) or (not open_hi and ps >= s_hi):
			continue
		out.append(ci)
	return out


## How far out from the trunk a limb is cut off (model units, along the limb from s_emerge).
func _limb_zone(ch: Dictionary) -> float:
	var rp: float = skel.r_nom(float(ch["parent_s"])) * scale_m
	return maxf(WoodRules.LIMB_ZONE_MIN, WoodRules.LIMB_ZONE_K * rp) / scale_m


## The limbs' bases (where the axe cuts them off): segments for aiming, capsules for the ray.
func _rebuild_limb_bases() -> void:
	_limb_segs.clear()
	var all_ch: Array = skel.header.get("chains", [])
	var stretches := {}
	for ci in _live_limbs():
		var ch: Dictionary = all_ch[ci]
		var end := minf(float(ch["length"]), float(ch["s_emerge"]) + _limb_zone(ch) + 0.3 / scale_m)
		stretches[ci] = Vector2(0.0, end)
	_limb_segs = TreeParts.segments(skel, scale_m, stretches)
	if _limb_body == null:
		_limb_body = StaticBody3D.new()
		_limb_body.name = "LimbBases"
		_limb_body.collision_layer = PIECE_LAYER
		_limb_body.collision_mask = 0
		_limb_body.set_meta("tree_piece", self)
		space.add_child(_limb_body)
	for c in _limb_body.get_children():
		_limb_body.remove_child(c)
		c.free()
	for ci: int in stretches:
		var ch: Dictionary = all_ch[ci]
		var a: Vector3 = (TreeParts.section_at(skel, ch, float(ch["s_emerge"]))[0] as Vector3) * scale_m
		var b: Vector3 = (TreeParts.section_at(skel, ch, (stretches[ci] as Vector2).y)[0] as Vector3) * scale_m
		var r := float(ch["root_r"]) * scale_m * 1.1
		var y := (b - a).normalized() if a.distance_to(b) > 1e-3 else Vector3.UP
		var x := y.cross(Vector3.FORWARD if absf(y.z) < 0.9 else Vector3.RIGHT).normalized()
		var cs := CollisionShape3D.new()
		var cap := CapsuleShape3D.new()
		cap.radius = r
		cap.height = a.distance_to(b) + 2.0 * r
		cs.shape = cap
		cs.transform = Transform3D(Basis(x, y, x.cross(y)), (a + b) * 0.5)
		_limb_body.add_child(cs)


## Branches still on this piece: (thick limbs, twig clusters) growing from its stretch of the
## trunk (not broken in the fall, not chopped off in a cut's mouth).
func _count_branches() -> Vector2i:
	var n := Vector2i.ZERO
	var swept: Dictionary = tree.get("swept_twigs")
	for ch: Dictionary in skel.header.get("chains", []):
		if int(ch["parent"]) != 0:
			continue
		var ps := float(ch["parent_s"])
		if (not open_lo and ps < s_lo) or (not open_hi and ps >= s_hi):
			continue
		var lid := int(ch["limb"])
		if lid > 0 and lid < 255 and tree.call("limb_gone", lid):
			continue
		if lid >= 255 and swept.has(int(ch["cluster"])):
			continue
		var chopped := false
		for w in windows:
			if not w.band and absf(ps - _cut_s(w)) < _mouth_s(w):
				chopped = true
		if not chopped:
			if lid > 0 and lid < 255:
				n.x += 1
			else:
				n.y += 1
	return n


## Half the mouth of a cut, in s (model units): twigs rooted there were chopped off with it.
func _mouth_s(w: RefCounted) -> float:
	return float(w.radius) / scale_m


# --- What the piece draws ------------------------------------------------------------------------

func _update_uniforms() -> void:
	if model == null:
		return
	var inv := 1.0 / scale_m
	model.set_instance_shader_parameter("piece_s", Vector4(-1e6 if open_lo else s_lo, 1e6 if open_hi else s_hi, 0.0, 0.0))
	var ws := Vector4.ZERO
	var wh := Vector4.ZERO
	var slot := 0
	for w in windows:
		if w.band or slot >= MAX_WINDOWS:
			continue
		var xf: Transform3D = w.xf
		var c := xf.origin * inv
		var ax := xf.basis.y.normalized()
		ws[slot] = _cut_s(w)
		wh[slot] = _mouth_s(w)
		model.set_instance_shader_parameter("win_a%d" % slot, Vector4(c.x, c.y, c.z, (float(w.half_len) - 1.5 * float(w.voxel)) * inv))
		model.set_instance_shader_parameter("win_b%d" % slot, Vector4(ax.x, ax.y, ax.z, float(w.radius) * 0.97 * inv))
		slot += 1
	for k in range(slot, MAX_WINDOWS):
		model.set_instance_shader_parameter("win_a%d" % k, Vector4.ZERO)
	model.set_instance_shader_parameter("win_s", ws)
	model.set_instance_shader_parameter("win_h", wh)
	# limbs and twigs that left the model (cut off, being cut off, struck off)
	model.set_instance_shader_parameter("hidden_limbs", tree.call("hidden_limb_bits"))
	var cb: Array = tree.call("swept_bits")
	model.set_instance_shader_parameter("hidden_cl0", cb[0])
	model.set_instance_shader_parameter("hidden_cl1", cb[1])
	# a stub of a limb in a cut's mouth went with the chips
	for c in space.get_children():
		if c.has_meta("stub_s"):
			var gone := false
			for w in windows:
				if not w.band and absf(float(c.get_meta("stub_s")) - _cut_s(w)) < _mouth_s(w):
					gone = true
			(c as Node3D).visible = not gone


## The meshes of a window (arrays from the worker) into its node; empty arrays remove a chunk.
func _apply_window_meshes(w: RefCounted, meshes: Dictionary) -> void:
	if w.node == null:
		var nd := Node3D.new()
		nd.name = "Cut"
		space.add_child(nd)
		w.node = nd
	if w.mat == null:
		var m := (tree.get("_wood_mat") as ShaderMaterial).duplicate() as ShaderMaterial
		m.set_shader_parameter("grain_axis", (w.xf as Transform3D).basis.y.normalized())
		w.mat = m
	var mat: Material = w.mat
	var nodes: Dictionary = w.chunk_nodes
	for c: Vector3i in meshes:
		var res: Array = meshes[c]
		var mi: MeshInstance3D = nodes.get(c)
		if res.is_empty():
			if mi != null:
				mi.mesh = null
			continue
		if mi == null:
			mi = MeshInstance3D.new()
			mi.material_override = mat
			(w.node as Node3D).add_child(mi)
			nodes[c] = mi
		mi.mesh = SdfWindow.array_mesh(res)


## Moves a window (with its meshes) from another piece into this one.
func _adopt_window(w: RefCounted) -> void:
	windows.append(w)
	if w.node != null:
		(w.node as Node3D).reparent(space, false)


# --- Aiming ---------------------------------------------------------------------------------------

## Signed distance of the piece's wood at a tree-frame point (metres; < 0 inside).
func _sdf_tree(p: Vector3) -> float:
	for w in windows:
		var l: Vector3 = (w.xf as Transform3D).affine_inverse() * p
		if w.contains_local(l, float(w.voxel)):
			return w.sample(w.grid, l)
	var q: Vector3 = skel.project(p / scale_m, p.y / scale_m)
	var d: float = (Vector2(q.y, q.z).length() - skel.poly_radius(q.x, atan2(q.z, q.y))) * scale_m
	if open_lo:
		d = maxf(d, hinge.y - p.y)
	else:
		d = maxf(d, (s_lo - q.x) * scale_m)
	if not open_hi:
		d = maxf(d, (q.x - s_hi) * scale_m)
	return d


## Where a ray (world) meets the piece's wood (the trunk, or the base of a limb on it), or null.
func raycast(from: Vector3, dir: Vector3, max_dist: float) -> Variant:
	var to_tree := space.global_transform
	var inv := to_tree.affine_inverse()
	var o := inv * from
	var d := (inv.basis * dir).normalized()
	var t := 0.0
	var best: Variant = null
	while t < max_dist:
		var p := o + d * t
		var dist := _sdf_tree(p)
		if dist < 0.003:
			best = p
			break
		t += maxf(dist * 0.9, 0.004)
	var lp: Variant = TreeParts.trace(_limb_segs, o, d, max_dist) if not _limb_segs.is_empty() else null
	if lp != null and (best == null or o.distance_to(lp) < o.distance_to(best)):
		best = lp
	return to_tree * (best as Vector3) if best != null else null


## The limb a tree-frame point on the wood belongs to (its surface is nearer than the trunk's):
## {ci, s} or {}.
func _limb_hit(pt: Vector3) -> Dictionary:
	if _limb_segs.is_empty():
		return {}
	var r: Array = TreeParts.seg_sdf(_limb_segs, pt)
	if int(r[1]) < 0 or float(r[0]) > 0.012 or float(r[0]) > _sdf_tree(pt):
		return {}
	var sg: Array = _limb_segs[int(r[1])]
	return {"ci": int(sg[4]), "s": lerpf(float(sg[5]), float(sg[6]), float(r[2]))}


## Where a window's cut is on the main chain: where the wood parted once sealed, its centre before.
func _cut_s(w: RefCounted) -> float:
	return float(w.s_cut) if w.sealed and not w.band else float(w.s_k)


## The cut in progress (a window not sealed yet), or null.
func _active_window() -> RefCounted:
	for w in windows:
		if not w.band and not w.sealed:
			return w
	return null


## A stroke aimed at a world point, seen from the eye, with the blade leaning tilt_deg along the
## trunk: where the blade would enter and how, or why not. Free, as when felling: the blade comes
## down where you aim (into an open cut: to its bottom), leaning towards the cut in progress (or the
## way you look); the V is yours to make. {ok, msg, point (world), t (blade travel), e (edge), n
## (chip side), half_w, sign, and the same in the tree frame for chop()}.
func buck_aim(world_point: Vector3, eye: Vector3, tilt_deg := 0.0) -> Dictionary:
	var key := Vector4(world_point.x, world_point.y, world_point.z, float(_version) * 1000.0 + tilt_deg)
	if _aim_cache.size() > 0 and Vector3(key.x, key.y, key.z).distance_to(Vector3(_aim_key.x, _aim_key.y, _aim_key.z)) < 0.004 \
			and key.w == _aim_key.w:
		return _aim_cache
	var t0 := Time.get_ticks_usec()
	var out := _buck_aim(world_point, eye, tilt_deg)
	_note_us("aim", t0)
	_aim_key = key
	_aim_cache = out
	return out


func _buck_aim(world_point: Vector3, eye: Vector3, tilt_deg: float) -> Dictionary:
	var out := {"ok": false, "msg": "", "point": world_point, "t": Vector3.DOWN, "e": Vector3.RIGHT,
		"n": Vector3.UP, "half_w": HALF_W, "sign": 1.0}
	if not settled:
		return out
	var to_tree := space.global_transform
	var inv := to_tree.affine_inverse()
	var pt := inv * world_point
	var eye_t := inv * eye
	var lh := _limb_hit(pt)
	if not lh.is_empty():
		return _limb_aim(out, lh, pt, eye_t, to_tree)
	var s: float = skel.project(pt / scale_m, pt.y / scale_m).x
	var fr: Array = skel.frame(s)
	var tt: Vector3 = fr[1]
	var up_t := (inv.basis * Vector3.UP).normalized()
	# the swing comes down onto the log from the player's side
	var down := (pt - eye_t).normalized() - up_t * 0.6
	down = down - tt * down.dot(tt)
	if down.length() < 0.05:
		down = -up_t
	down = down.normalized()
	# the blade leans along the trunk back towards the player (standing at the cut, the left face's
	# strokes lean right and the right face's left: a V); with a cut in progress, towards its middle
	var along := (eye_t - pt).dot(tt)
	var sgn := _last_sign
	if absf(along) > 0.05:
		sgn = 1.0 if along > 0.0 else -1.0
	if _limb_at(s):
		out["msg"] = "Cut off the branch first"
		return out
	var tw := _twigs_near(s)
	if not tw.is_empty() and _pending_win == null and _active_window() == null:
		# twigs growing here: the stroke strikes them off (before any cut across)
		var e0 := down.cross(tt).normalized()
		out["point"] = world_point
		out["t"] = (to_tree.basis * down).normalized()
		out["e"] = (to_tree.basis * e0).normalized()
		out["n"] = (to_tree.basis * down.cross(e0).normalized()).normalized()
		out["tree"] = {"mode": "sweep", "clusters": tw, "gen": _splits}
		out["msg"] = "Strike off the twigs"
		out["ok"] = true
		return out
	var w := _pending_win if _pending_win != null else _active_window()
	var probe_hl := 0.0
	var s_k := s
	if w != null:
		var off := (s - float(w.s_k)) * scale_m
		if absf(off) > float(w.half_len) - IN_MARGIN:
			out["msg"] = "Finish the cut you started"
			out["off"] = off
			return out
		if absf(off) > 0.02:
			sgn = -signf(off)
		s_k = w.s_k
	else:
		# a new cut: its window is centred where a V started here would be (where the blade leans to)
		if tilt_deg >= 10.0:
			s_k = s + sgn * float(fr[4])
		var probe: RefCounted = SdfWindow.new()
		probe.setup_buck(skel, scale_m, s_k, down)
		probe_hl = probe.half_len
		var why := _cut_refused(probe)
		if why != "":
			out["msg"] = why
			return out
	var a := deg_to_rad(tilt_deg)
	var t := (down * cos(a) + tt * sgn * sin(a)).normalized()
	var e := down.cross(tt).normalized()
	e = (e - t * e.dot(t)).normalized()
	var n := t.cross(e).normalized()
	if n.dot(tt * sgn) < 0.0:
		n = -n # the chip flies off on the side the blade leans to (into the cut)
	# where the blade really enters: back along its path from the aimed point, then the first wood
	# slightly on the chip side (a stroke into an open cut goes to its bottom, not its lip)
	var start := pt - t * 0.5
	var probe_off := n * 0.012
	var entry := pt
	var d := 0.0
	while d < 1.2:
		var dist := _sdf_tree(start + probe_off + t * d)
		if dist < 0.002:
			entry = start + t * d
			break
		d += clampf(dist * 0.8, 0.003, 0.02)
	# the stroke must enter the wood inside its window (a leaning blade travels along the trunk)
	var lim_hl: float = float(w.half_len) if w != null else float(probe_hl)
	var s_e: float = skel.project(entry / scale_m, s).x
	if absf(s_e - s_k) * scale_m > lim_hl - IN_MARGIN * 0.5:
		out["msg"] = "Finish the cut you started" if w != null else "Too close to the end"
		out["point"] = to_tree * entry
		return out
	out["point"] = to_tree * entry
	out["t"] = (to_tree.basis * t).normalized()
	out["e"] = (to_tree.basis * e).normalized()
	out["n"] = (to_tree.basis * n).normalized()
	out["sign"] = sgn
	_last_sign = sgn
	out["tree"] = {"p": entry, "t": t, "e": e, "n": n, "s_k": s_k, "down": down, "gen": _splits}
	out["ok"] = true
	return out


## Why a new cut cannot start here ("" = it can).
func _cut_refused(win: RefCounted) -> String:
	var r := float(win.radius)
	if r * 2.0 < WoodRules.BUCK_MIN_D:
		return "Too thin for the axe here"
	var hl := float(win.half_len) / scale_m
	var a := float(win.s_k) - hl
	var b := float(win.s_k) + hl
	var lo: float = s_lo if not open_lo else skel.s_at_height(hinge.y / scale_m)
	var hi: float = s_hi if not open_hi else skel.length
	if a < lo or b > hi:
		return "Too close to the end"
	for w in windows:
		var whl := float(w.half_len) / scale_m
		if a < float(w.s_k) + whl and b > float(w.s_k) - whl:
			return "Too close to the end" if w.band or w.sealed else "Too close to another cut"
	if windows.size() >= MAX_WINDOWS + 1:
		return "Too close to the end"
	# a thick branch in the cut's mouth would vanish with it: it must come off first (limbing)
	for ch: Dictionary in skel.header.get("chains", []):
		var lid := int(ch["limb"])
		if int(ch["parent"]) != 0 or lid <= 0 or lid >= 255 or tree.call("limb_gone", lid):
			continue
		var gap := absf(float(ch["parent_s"]) - float(win.s_k)) * scale_m
		if gap < float(win.radius) + float(ch["root_r"]) * scale_m + WoodRules.LIMB_GUARD:
			return "Cut off the branch first"
	return ""


## True if a stroke at s (model units) would land on the base of a thick branch still on the trunk
## (it must come off first).
func _limb_at(s: float) -> bool:
	for ch: Dictionary in skel.header.get("chains", []):
		var lid := int(ch["limb"])
		if int(ch["parent"]) != 0 or lid <= 0 or lid >= 255 or tree.call("limb_gone", lid):
			continue
		var gap := absf(float(ch["parent_s"]) - s) * scale_m
		if gap < float(ch["root_r"]) * scale_m + HALF_W + WoodRules.LIMB_GUARD:
			return true
	return false


# --- The hit ------------------------------------------------------------------------------------

## An axe hit with the aim from buck_aim() and a power 0..1. False if it cannot be made.
func chop(aim: Dictionary, power: float) -> bool:
	if not aim.get("ok", false) or not settled or _parting:
		return false
	if int((aim["tree"] as Dictionary).get("gen", -1)) != _splits:
		return false # aimed before the trunk parted
	var mode := str((aim["tree"] as Dictionary).get("mode", "buck"))
	if mode == "limb":
		return _limb_chop(aim["tree"], power)
	if mode == "sweep":
		_sweep(aim["tree"]["clusters"], aim["point"])
		return true
	hits += 1
	var job: Dictionary = (aim["tree"] as Dictionary).duplicate()
	job["power"] = power
	job["hit"] = hits
	_queue.append(job)
	if not _busy:
		_next_job()
	return true


func _next_job() -> void:
	if _queue.is_empty():
		_busy = false
		return
	_busy = true
	var job: Dictionary = _queue.pop_front()
	var win := _active_window()
	var is_new := false
	if win != null and absf(float(job["s_k"]) - float(win.s_k)) * scale_m > float(win.half_len) - IN_MARGIN:
		_next_job() # aimed elsewhere before this cut existed: not into it
		return
	if win == null:
		win = SdfWindow.new()
		win.setup_buck(skel, scale_m, float(job["s_k"]), job["down"])
		if _cut_refused(win) != "":
			_next_job()
			return
		is_new = true
		_pending_win = win
	_task = WorkerThreadPool.add_task(_job.bind(win, job, is_new))


static func _note_us(kind: String, t0: int) -> void:
	var us := Time.get_ticks_usec() - t0
	main_us_max = maxi(main_us_max, us)
	main_us[kind] = maxi(int(main_us[kind]), us)


func _finish_task() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


func _exit_tree() -> void:
	_finish_task()


## Worker: the bite (and the V's core popping out), the meshes it touched, the fibres; when few
## hold, the split in two.
func _job(win: RefCounted, job: Dictionary, is_new: bool) -> void:
	var t0 := Time.get_ticks_usec()
	var g: PackedFloat32Array
	if is_new:
		win.fill()
		g = win.grid
	else:
		g = (win.grid as PackedFloat32Array).duplicate()
	var seed_i := int(job["hit"]) * 7919 + int(float(win.s_k) * 1000.0)
	# the stroke as when felling (felling_tree.gd _apply_wedge): no two land the same, a few degrees
	# off, a little aside; the edge 13 cm, curved
	var p: Vector3 = job["p"]
	var t: Vector3 = job["t"]
	var e: Vector3 = job["e"]
	var hseed := hash(Vector3i(roundi(p.x * 1000.0), roundi(p.y * 1000.0), roundi(p.z * 1000.0)))
	var j1 := (float(hseed & 1023) / 1023.0 - 0.5) * 0.14 # ±4°
	var j2 := (float((hseed >> 10) & 1023) / 1023.0 - 0.5) * 0.10
	t = t.rotated(e, j1).normalized()
	e = e.rotated(t, j2).normalized()
	var n := t.cross(e).normalized()
	if n.dot(job["n"]) < 0.0:
		n = -n
	var power := float(job["power"])
	var bite: float = {"beech": 1.0, "oak": 0.85, "birch": 1.12, "spruce": 1.2}.get(species, 1.0)
	var sweet := 1.15 if power > 0.72 and power < 0.95 else 1.0
	var j3 := float((hseed >> 20) & 1023) / 1023.0 - 0.5
	var depth := lerpf(0.022, 0.07, pow(clampf(power, 0.0, 1.0), 0.8)) * bite * sweet * (1.0 + j3 * 0.24) * WoodRules.BUCK_BITE
	p += e * (float(hseed % 211) / 211.0 - 0.5) * 0.016
	var box: AABB = win.carve(g, {"p": p, "t": t, "e": e, "n": n, "depth": depth,
		"beta": 0.6 + (float(hseed % 509) / 509.0 - 0.5) * 0.3, "half_w": HALF_W, "edge_r": 0.15,
		"nseed": float(hseed % 997)})
	# wood the strokes have cut free (the wedge between two cuts that met) falls off
	var isl: Array = win.remove_islands(g)
	var ibox: AABB = isl[0]
	var loose: PackedVector3Array = isl[1]
	if ibox.size != Vector3.ZERO or (ibox.position != Vector3.ZERO):
		box = ibox if box.size == Vector3.ZERO else box.merge(ibox)
	var held: float = win.analyze_axial(g)
	if held <= WoodRules.SNAP_HELD:
		var halves: Array = win.split_halves(g, seed_i)
		var wa := _clone(win, halves[0], halves[2])
		var wb := _clone(win, halves[1], halves[2])
		wa.crop_y()
		wb.crop_y()
		var ma: Dictionary = wa.mesh_chunks(wa.grid, wa.all_chunks())
		var mb: Dictionary = wb.mesh_chunks(wb.grid, wb.all_chunks())
		wa.torn = PackedFloat32Array()
		wb.torn = PackedFloat32Array()
		var ms := (Time.get_ticks_usec() - t0) / 1000.0
		var lo2: PackedVector3Array = halves[3]
		loose.append_array(lo2)
		wa.s_cut = float(win.s_k) + float(halves[4]) / float(win.scale)
		wb.s_cut = wa.s_cut
		_parting = true
		_split_done.call_deferred(win, wa, wb, ma, mb, loose, is_new, ms)
		return
	var dirty: Array[Vector3i] = win.all_chunks() if is_new else win.chunks_in(box)
	var meshes: Dictionary = win.mesh_chunks(g, dirty)
	var ms2 := (Time.get_ticks_usec() - t0) / 1000.0
	_job_done.call_deferred(win, g, meshes, is_new, held, ms2, loose)


## A sealed copy of a window's frame with another grid (a half after the split).
func _clone(w: RefCounted, g: PackedFloat32Array, tor: PackedFloat32Array) -> RefCounted:
	var c := SdfWindow.new()
	for p: String in ["xf", "nx", "ny", "nz", "voxel", "origin", "skel", "scale", "s_k", "radius",
			"half_len", "half_xz", "hits", "s_cut"]:
		c.set(p, w.get(p))
	c.grid = g
	c.torn = tor
	c.sealed = true
	return c


func _job_done(win: RefCounted, g: PackedFloat32Array, meshes: Dictionary, is_new: bool, held: float, ms: float,
		loose: PackedVector3Array) -> void:
	_finish_task()
	var t0 := Time.get_ticks_usec()
	job_ms_max = maxf(job_ms_max, ms)
	win.grid = g
	win.held_frac = held
	win.hits = int(win.hits) + 1
	_version += 1
	if is_new:
		windows.append(win)
		_pending_win = null
	_apply_window_meshes(win, meshes)
	if is_new:
		# in the same frame as its meshes: the tube gives way to the window
		_update_uniforms()
	_note_us("hit", t0)
	for lp in loose:
		chips_at.emit(space.global_transform * lp)
	hit_done.emit(held)
	_next_job()


## Main thread: the trunk parted. This piece keeps the stretch towards the butt with half A of the
## window; a new piece takes the rest with half B.
func _split_done(win: RefCounted, wa: RefCounted, wb: RefCounted, ma: Dictionary, mb: Dictionary,
		loose: PackedVector3Array, is_new: bool, ms: float) -> void:
	_finish_task()
	var t0 := Time.get_ticks_usec()
	split_ms_max = maxf(split_ms_max, ms)
	_version += 1
	_queue.clear() # hits still waiting were aimed at wood that is no longer there
	_pending_win = null
	_splits += 1
	_parting = false
	if not is_new:
		windows.erase(win)
	if win.node != null:
		(win.node as Node3D).queue_free()
	var kerf := float(wa.s_cut) # where the wood actually parted
	var other: RigidBody3D = (get_script() as GDScript).new()
	other.name = "Piece%d" % pieces_made
	tree.add_child(other)
	other.global_transform = global_transform
	other.call("init_piece", tree, hinge, kerf, s_hi, false, open_hi)
	other.call("make_model", model)
	for w in windows.duplicate():
		if not w.band and float(w.s_k) > kerf:
			windows.erase(w)
			other.call("_adopt_window", w)
	# limb stubs and limbs being cut off go with the stretch they grow on
	for c in space.get_children():
		if c.has_meta("on_s") and float(c.get_meta("on_s")) > kerf:
			(c as Node3D).reparent(other.get("space"), false)
	s_hi = kerf
	open_hi = false
	windows.append(wa)
	_apply_window_meshes(wa, ma)
	(other.get("windows") as Array).append(wb)
	other.call("_apply_window_meshes", wb, mb)
	_update_uniforms()
	other.call("_update_uniforms")
	rebuild_body()
	other.call("rebuild_body")
	_note_us("split", t0)
	var cut_world := space.global_transform * (win.xf as Transform3D).origin
	for lp in loose:
		chips_at.emit(space.global_transform * lp)
	split_done.emit(cut_world, [self, other])
	_busy = false
	# both settle where they now rest
	settle()
	other.call("settle")


# --- Limbing ----------------------------------------------------------------------------------

## A stroke aimed at the base of a thick limb: across it, near where it leaves the trunk.
func _limb_aim(out: Dictionary, lh: Dictionary, pt: Vector3, eye_t: Vector3, to_tree: Transform3D) -> Dictionary:
	var ci := int(lh["ci"])
	var ch: Dictionary = skel.header["chains"][ci]
	var lid := int(ch["limb"])
	var s := float(lh["s"])
	var se := float(ch["s_emerge"])
	var zone := _limb_zone(ch)
	var lc: Dictionary = (tree.get("limb_cuts") as Dictionary).get(lid, {})
	var s_cut := 0.0
	if not lc.is_empty():
		s_cut = float(lc["s"])
	elif s > se + zone:
		out["msg"] = "Cut it off closer to the trunk"
		return out
	else:
		s_cut = clampf(s, se + 0.02 / scale_m, se + zone)
	var tt := TreeParts.tangent_at(skel, ch, s_cut)
	var inv_basis := to_tree.basis.inverse()
	var up_t := (inv_basis * Vector3.UP).normalized()
	var down := (pt - eye_t).normalized() - up_t * 0.6
	down = down - tt * down.dot(tt)
	if down.length() < 0.05:
		down = -up_t - tt * (-up_t).dot(tt)
	down = down.normalized()
	var e := down.cross(tt).normalized()
	var n := down.cross(e).normalized()
	var sec: Array = TreeParts.section_at(skel, ch, s_cut)
	var r := float(sec[2]) * scale_m
	var point: Vector3 = (sec[0] as Vector3) * scale_m - down * r
	out["point"] = to_tree * point
	out["t"] = (to_tree.basis * down).normalized()
	out["e"] = (to_tree.basis * e).normalized()
	out["n"] = (to_tree.basis * n).normalized()
	out["half_w"] = clampf(r * 1.6, 0.03, HALF_W)
	out["tree"] = {"mode": "limb", "ci": ci, "lid": lid, "s": s_cut, "h": -down, "gen": _splits}
	out["msg"] = "Cut off the branch"
	out["ok"] = true
	return out


## Twig clusters growing on the trunk within a stroke's reach of s, still there.
func _twigs_near(s: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	var reach := WoodRules.LIMB_SWEEP / scale_m
	var swept: Dictionary = tree.get("swept_twigs")
	for cl: Dictionary in skel.header.get("clusters", []):
		var cid := int(cl["id"])
		if int(cl["on_chain"]) != 0 or swept.has(cid) or cid >= 192:
			continue
		var ps := float(cl["attach_s"])
		if absf(ps - s) > reach or (not open_lo and ps < s_lo) or (not open_hi and ps >= s_hi):
			continue
		var chopped := false
		for w in windows:
			if not w.band and absf(ps - _cut_s(w)) < _mouth_s(w):
				chopped = true
		if not chopped:
			out.append(cid)
	return out


## Everything growing on thick chain ci (ci included), except what broke off in the fall:
## [thick chains -> full stretch, twig clusters, thick chains (their own leaves), limb ids].
func _subtree(ci: int) -> Array:
	var all_ch: Array = skel.header["chains"]
	var hidden: PackedInt32Array = tree.get("_hidden")
	var inset := {ci: true}
	for cj in range(ci + 1, all_ch.size()):
		var c: Dictionary = all_ch[cj]
		if inset.has(int(c["parent"])):
			var lid := int(c["limb"])
			if lid > 0 and lid < 255 and hidden.has(lid):
				continue
			inset[cj] = true
	var thick := {}
	var lids := PackedInt32Array()
	var leaf_ch := PackedInt32Array()
	for cj: int in inset:
		var c: Dictionary = all_ch[cj]
		var lid := int(c["limb"])
		if lid > 0 and lid < 255:
			thick[cj] = Vector2(0.0, float(c["length"]))
			lids.append(lid)
			leaf_ch.append(cj)
	var cls := PackedInt32Array()
	for cl: Dictionary in skel.header.get("clusters", []):
		if thick.has(int(cl["on_chain"])):
			cls.append(int(cl["id"]))
	return [thick, cls, leaf_ch, lids]


## A stroke on a limb's base: the notch gets deeper; enough strokes and the limb comes off.
func _limb_chop(job: Dictionary, power: float) -> bool:
	var t0 := Time.get_ticks_usec()
	var lid := int(job["lid"])
	var ci := int(job["ci"])
	var cuts: Dictionary = tree.get("limb_cuts")
	var lc: Dictionary = cuts.get(lid, {})
	if lc.is_empty():
		var ch: Dictionary = skel.header["chains"][ci]
		var s := float(job["s"])
		var r := float(TreeParts.section_at(skel, ch, s)[2]) * scale_m
		lc = {"ci": ci, "s": s, "prog": 0.0, "need": LimbPieceScript.strokes_needed(r * 2.0, species), "p": 0.0,
			"h": job["h"], "sub": _subtree(ci), "node": null, "parent_s": float(ch["parent_s"])}
		cuts[lid] = lc
		# from now on the limb (and all on it) is drawn by its own mesh, notch and all
		var mh: PackedInt32Array = tree.get("model_hidden")
		for l2 in (lc["sub"] as Array)[3]:
			if not mh.has(l2):
				mh.append(l2)
		tree.set("model_hidden", mh)
	hits += 1
	lc["prog"] = float(lc["prog"]) + LimbPieceScript.stroke_worth(power)
	lc["p"] = clampf(float(lc["prog"]) / float(lc["need"]), 0.0, 1.0)
	_version += 1
	if float(lc["p"]) >= 1.0:
		var t2 := Time.get_ticks_usec()
		_detach_limb(lid)
		_note_us("limb_off", t2)
	else:
		_limb_visual(lc)
		if float(lc["prog"]) <= LimbPieceScript.stroke_worth(power) + 1e-4:
			tree.call("refresh_pieces") # the first stroke: the model lets go of the limb
		hit_done.emit(float(lc["p"]))
	_note_us("hit", t0)
	return true


## The limb being cut off, with its notch, drawn by its own mesh (in this piece's tree space).
func _limb_visual(lc: Dictionary) -> void:
	var sub: Array = lc["sub"]
	var parts: RefCounted = tree.call("parts")
	var lids := PackedInt32Array()
	for cj in (sub[2] as PackedInt32Array):
		lids.append(int((skel.header["chains"][cj] as Dictionary)["limb"]))
	var arr: Dictionary = parts.build(skel, scale_m, sub[0], sub[1], lids,
		[{"ci": lc["ci"], "s": lc["s"], "p": lc["p"], "h": lc["h"]}])
	var mesh: ArrayMesh = parts.make_mesh(arr, tree.call("limb_wood_material"))
	var node: MultiMeshInstance3D = lc["node"]
	if node == null or not is_instance_valid(node):
		node = tree.call("make_part_visual", mesh)
		node.name = "Limb"
		node.set_meta("on_s", float(lc["parent_s"]))
		space.add_child(node)
		lc["node"] = node
	else:
		node.multimesh.mesh = mesh


## The limb parted: the stub stays on the trunk, the limb (with all on it) becomes a LimbPiece and
## falls; twigs that grew between the trunk and the cut fall off on their own.
func _detach_limb(lid: int) -> void:
	var cuts: Dictionary = tree.get("limb_cuts")
	var lc: Dictionary = cuts[lid]
	cuts.erase(lid)
	(tree.get("limbed") as Dictionary)[lid] = true
	var ci := int(lc["ci"])
	var s := float(lc["s"])
	var ch: Dictionary = skel.header["chains"][ci]
	var sec: Array = TreeParts.section_at(skel, ch, s)
	var g := TreeParts.notch_gap(float(sec[2]), 1.0)
	var sub: Array = lc["sub"]
	var far_ch: Dictionary = (sub[0] as Dictionary).duplicate()
	far_ch[ci] = Vector2(minf(s + g, float(ch["length"])), float(ch["length"]))
	var far_cl := PackedInt32Array()
	var by_id := {}
	for cl: Dictionary in skel.header.get("clusters", []):
		by_id[int(cl["id"])] = cl
	for cid in (sub[1] as PackedInt32Array):
		var cl: Dictionary = by_id[cid]
		if int(cl["on_chain"]) == ci and float(cl["attach_s"]) < s:
			tree.call("spawn_twig", cid, space.global_transform)
		else:
			far_cl.append(cid)
	var lp: RigidBody3D = LimbPieceScript.new()
	lp.name = "Limb%d" % lid
	tree.add_child(lp)
	lp.global_transform = space.global_transform
	lp.call("init_limb", tree, far_ch, far_cl, sub[2])
	# the stub: the limb's root up to the near face of the cut
	var parts: RefCounted = tree.call("parts")
	var arr: Dictionary = parts.build(skel, scale_m, {ci: Vector2(0.0, maxf(s - g, 0.001))}, PackedInt32Array(),
		PackedInt32Array())
	var mesh: ArrayMesh = parts.make_mesh(arr, tree.call("limb_wood_material"))
	var node: MultiMeshInstance3D = lc["node"]
	if node == null or not is_instance_valid(node):
		node = tree.call("make_part_visual", mesh)
		node.set_meta("on_s", float(lc["parent_s"]))
		space.add_child(node)
	else:
		node.multimesh.mesh = mesh
	node.name = "Stub"
	node.set_meta("stub_s", float(lc["parent_s"]))
	_version += 1
	rebuild_body()
	tree.call("refresh_pieces")
	var world_cut := space.global_transform * ((sec[0] as Vector3) * scale_m)
	limb_off.emit(world_cut, float(sec[2]) * scale_m, lp)
	_settle_later(lp)


## The trunk and the limb that came off it come to rest, one per frame (each looks at the ground
## under many points).
func _settle_later(lp: Node) -> void:
	await get_tree().process_frame
	var t1 := Time.get_ticks_usec()
	settle()
	_note_us("settle", t1)
	await get_tree().process_frame
	if lp != null and is_instance_valid(lp):
		t1 = Time.get_ticks_usec()
		lp.call("settle")
		_note_us("settle", t1)


## A stroke where twigs grow on the trunk: they fall off (twig items).
func _sweep(cids: PackedInt32Array, world_point: Vector3) -> void:
	var swept: Dictionary = tree.get("swept_twigs")
	var n := 0
	for cid in cids:
		if swept.has(cid):
			continue
		swept[cid] = true
		tree.call("spawn_twig", cid, space.global_transform)
		n += 1
	_version += 1
	tree.call("refresh_pieces")
	var nb := _count_branches()
	twigs = nb.y
	twigs_off.emit(world_point, n)
	if n > 0:
		_settle_later(null) # the twigs it rested on may be gone


## Points (tree frame, m) and radii of the limbs still on this stretch and of all growing on them:
## where the piece may rest on its branches.
func _support_points() -> Array:
	var pts: Array = []
	var rads: Array = []
	var thick := {}
	for ci in _live_limbs():
		var sub: Array = _subtree(ci)
		thick.merge(sub[0] as Dictionary)
	# the twigs growing on the trunk (a spruce's branches) hold it up too, until struck off
	var swept: Dictionary = tree.get("swept_twigs")
	var all_ch: Array = skel.header.get("chains", [])
	for cl: Dictionary in skel.header.get("clusters", []):
		if int(cl["on_chain"]) != 0 or swept.has(int(cl["id"])):
			continue
		var ps := float(cl["attach_s"])
		if (not open_lo and ps < s_lo) or (not open_hi and ps >= s_hi):
			continue
		var ci := int(cl["chain"])
		thick[ci] = Vector2(0.0, float((all_ch[ci] as Dictionary)["length"]))
	for sg: Array in TreeParts.segments(skel, scale_m, thick):
		pts.append(sg[1])
		rads.append(sg[3])
	return [pts, rads]


# --- Settling on the ground --------------------------------------------------------------------

## Comes to rest on the ground as a rigid whole: the trunk along its stretch and what still grows
## on it (limbs, twigs). It drops until its lowest point touches, then tips the way its weight pulls
## until a second point touches (TreeParts.rest_pose). A short tween; frozen throughout.
func settle() -> void:
	var pts: Array = []
	var rads: Array = []
	var rg := _solid_range()
	var n := clampi(int((rg.y - rg.x) * scale_m / 0.5), 2, 40)
	for k in n + 1:
		var fr: Array = skel.frame(lerpf(rg.x, rg.y, k / float(n)))
		pts.append((fr[0] as Vector3) * scale_m - hinge)
		rads.append(float(fr[4]) * scale_m * 0.95)
	var n_trunk := pts.size()
	var sp: Array = _support_points()
	var ns := (sp[0] as Array).size()
	var step := maxi(1, ceili(ns / 120.0)) # each point looks at the ground a dozen times
	for i in range(0, ns, step):
		pts.append(((sp[0] as Array)[i] as Vector3) - hinge)
		rads.append((sp[1] as Array)[i])
	var w0 := global_transform
	var w1 := TreeParts.rest_pose(w0, pts, rads, _ground, n_trunk)
	if w0.origin.distance_to(w1.origin) < 0.01 and w0.basis.is_equal_approx(w1.basis):
		return
	settled = false
	var tw := create_tween()
	tw.tween_method(func(t: float) -> void:
		global_transform = w0.interpolate_with(w1, t), 0.0, 1.0, 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(func() -> void: settled = true)


func _ground(p: Vector3) -> float:
	return float(tree.call("_ground", p))


# --- Information --------------------------------------------------------------------------------

## For tests and the overlay: size, mass and what the piece is good for.
func info() -> Dictionary:
	var c: Dictionary = WoodRules.classify(length_m, d_max, mass_kg)
	c.merge({"s_lo": s_lo, "s_hi": s_hi, "length": length_m, "d_max": d_max, "d_min": d_min,
		"mass": mass_kg, "branches": has_branches, "twigs": twigs, "windows": windows.size()})
	return c


## Memory of the windows' grids (bytes).
func window_bytes() -> int:
	var n := 0
	for w in windows:
		n += int(w.bytes())
	return n
