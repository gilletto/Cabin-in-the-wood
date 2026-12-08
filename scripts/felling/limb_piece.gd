extends RigidBody3D
## A branch cut off a felled tree, or a piece of one (limbing, docs/design/destructible_trees.md,
## "M4 as built"). It holds stretches of thick chains of the skeleton (the branch and the branches
## growing on it), the twig clusters growing on them and the leaves on them, and draws them as its
## own mesh (tree_parts.gd build(): round bark tubes from the skeleton, the model's twigs and leaves).
##
## With the axe, like the trunk:
##  - a stroke where twigs grow strikes them off (each falls to the ground: a twig item);
##  - otherwise it cuts across the branch there: a few strokes open a notch, then the far part
##    (with everything growing on it) parts and becomes a new piece. Near where a side branch
##    leaves this one, that cuts the side branch off.
## A piece thinner than WoodRules.TWIG_D is picked up as twigs (E), like a twig item.
## Frames: the body's frame is the tree frame at the moment it was cut off (real metres); `space`
## (identity) holds the visual in that frame.

const TreeParts := preload("res://scripts/felling/tree_parts.gd")
const WoodRules := preload("res://scripts/felling/wood_rules.gd")
const PIECE_LAYER := 64
const MAX_SHAPES := 10
const HALF_W := 0.065
const CAPSULE_LEN := 1.4 ## collision capsules along the branches: at most this long (m)

signal hit_done(progress: float)
## The branch parted at this point (world): the pieces on both sides.
signal split_done(world_point: Vector3, pieces: Array)
signal chips_at(world_point: Vector3)
## Twigs struck off near this point (world).
signal twigs_off(world_point: Vector3, count: int)

var tree: Node3D = null ## the FellingTree it comes from
var skel: RefCounted = null
var scale_m := 1.0
var species := "beech"
var chains := {} ## chain index -> Vector2(s_a, s_b): the stretch held (model units)
var clusters := PackedInt32Array() ## twig clusters still on it
var leaf_chains := PackedInt32Array() ## thick chains whose own leaves it carries
var cut := {} ## the cut in progress: {ci, s, prog, need, p, h}
var space: Node3D = null
var visual: MultiMeshInstance3D = null
var segs: Array = [] ## TreeParts.segments(): the wood, tree frame (m)
var mass_kg := 0.0
var length_m := 0.0
var d_max := 0.0
var settled := true
var hits := 0
var twig_like := false
var _area: Area3D = null
var _aim_key := Vector4(1e9, 0, 0, 0)
var _aim_cache := {}
var _version := 0

static var made := 0
static var main_us_max := 0


## Main thread, after add_child and placing the body on the tree frame.
func init_limb(ft: Node3D, ch: Dictionary, cl: PackedInt32Array, leaf_ch: PackedInt32Array) -> void:
	tree = ft
	skel = ft.get("_skel")
	scale_m = float(ft.get("_scale"))
	species = str(ft.get("species"))
	chains = ch
	clusters = cl
	leaf_chains = leaf_ch
	freeze = true
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	collision_mask = 1
	set_meta("tree_piece", self)
	set_meta("limb_piece", true)
	if space == null:
		space = Node3D.new()
		space.name = "Tree"
		add_child(space)
	made += 1
	rebuild()


## Shape, size, collision and the visual, after any change.
func rebuild() -> void:
	segs = TreeParts.segments(skel, scale_m, chains)
	_rebuild_body()
	rebuild_visual()
	_version += 1


func _rebuild_body() -> void:
	for c in get_children():
		if c is CollisionShape3D:
			remove_child(c)
			c.free()
	var rho: float = WoodRules.GREEN_DENSITY.get(species, 950.0)
	var mass := 0.0
	d_max = 0.0
	var lo := Vector3(1e9, 1e9, 1e9)
	var hi := -lo
	# capsules: consecutive segments of a chain merged up to CAPSULE_LEN; the biggest kept
	var caps: Array = [] # [a, b, r, volume]
	var cur: Array = []
	for sg: Array in segs:
		var a: Vector3 = sg[0]
		var b: Vector3 = sg[1]
		var ra := float(sg[2])
		var rb := float(sg[3])
		var l := a.distance_to(b)
		var rm := (ra + rb) * 0.5
		mass += PI * rm * rm * l * rho
		d_max = maxf(d_max, maxf(ra, rb) * 2.0)
		lo = lo.min(a).min(b)
		hi = hi.max(a).max(b)
		if not cur.is_empty() and int(cur[4]) == int(sg[4]) and (cur[0] as Vector3).distance_to(b) <= CAPSULE_LEN \
				and (cur[1] as Vector3).distance_to(a) < 1e-4:
			cur[1] = b
			cur[2] = maxf(float(cur[2]), maxf(ra, rb))
			cur[3] = float(cur[3]) + PI * rm * rm * l
		else:
			if not cur.is_empty():
				caps.append(cur)
			cur = [a, b, maxf(ra, rb), PI * rm * rm * l, int(sg[4])]
	if not cur.is_empty():
		caps.append(cur)
	caps.sort_custom(func(x: Array, y: Array) -> bool: return float(x[3]) > float(y[3]))
	for i in mini(caps.size(), MAX_SHAPES):
		var cp: Array = caps[i]
		var a: Vector3 = cp[0]
		var b: Vector3 = cp[1]
		var r := maxf(float(cp[2]), 0.02)
		var y := (b - a).normalized() if a.distance_to(b) > 1e-4 else Vector3.UP
		var x := y.cross(Vector3.FORWARD if absf(y.z) < 0.9 else Vector3.RIGHT).normalized()
		var cs := CollisionShape3D.new()
		var sh := CapsuleShape3D.new()
		sh.radius = r
		sh.height = maxf(a.distance_to(b) + 2.0 * r, 2.0 * r + 0.01)
		cs.shape = sh
		cs.transform = Transform3D(Basis(x, y, x.cross(y)), (a + b) * 0.5)
		add_child(cs)
	mass_kg = maxf(mass, 0.2)
	length_m = (hi - lo).length() if segs.size() > 0 else 0.0
	# thick branches block the player; thin ones only stop the axe
	collision_layer = PIECE_LAYER | (1 if d_max >= WoodRules.BLOCK_D else 0)
	twig_like = d_max < WoodRules.TWIG_D
	_update_area(lo, hi)


## Thin pieces are picked up as twigs: an interaction area around them.
func _update_area(lo: Vector3, hi: Vector3) -> void:
	if not twig_like:
		if _area != null:
			_area.queue_free()
			_area = null
		return
	if _area == null:
		_area = Area3D.new()
		_area.collision_layer = 32
		_area.collision_mask = 0
		_area.monitoring = false
		_area.add_to_group("interact_twig")
		_area.set_meta("twig_owner", self)
		var cs := CollisionShape3D.new()
		cs.shape = BoxShape3D.new()
		_area.add_child(cs)
		add_child(_area)
	var box := (_area.get_child(0) as CollisionShape3D)
	(box.shape as BoxShape3D).size = (hi - lo).max(Vector3.ONE * 0.25)
	box.position = (lo + hi) * 0.5


## Picked up (as twigs): gone. Returns how many twigs it counts as.
func pick_up() -> int:
	queue_free()
	return 1


func rebuild_visual() -> void:
	var t0 := Time.get_ticks_usec()
	var parts: RefCounted = tree.call("parts")
	var notches: Array = []
	if not cut.is_empty():
		notches.append({"ci": cut["ci"], "s": cut["s"], "p": cut["p"], "h": cut["h"]})
	var lids := PackedInt32Array()
	var all_ch: Array = skel.header["chains"]
	for ci in leaf_chains:
		lids.append(int((all_ch[ci] as Dictionary)["limb"]))
	var arr: Dictionary = parts.build(skel, scale_m, chains, clusters, lids, notches)
	var mesh: ArrayMesh = parts.make_mesh(arr, tree.call("limb_wood_material"))
	if visual == null:
		visual = tree.call("make_part_visual", mesh)
		space.add_child(visual)
	else:
		visual.multimesh.mesh = mesh
	main_us_max = maxi(main_us_max, Time.get_ticks_usec() - t0)


# --- Aiming ---------------------------------------------------------------------------------------

## Where a ray (world) meets the wood, or null.
func raycast(from: Vector3, dir: Vector3, max_dist: float) -> Variant:
	var to_tree := space.global_transform
	var inv := to_tree.affine_inverse()
	var hit: Variant = TreeParts.trace(segs, inv * from, (inv.basis * dir).normalized(), max_dist)
	return to_tree * (hit as Vector3) if hit != null else null


## The chain and s (model units) of a tree-frame point on the wood: [ci, s, radius (m)].
func _locate(pt: Vector3) -> Array:
	var r: Array = TreeParts.seg_sdf(segs, pt)
	if int(r[1]) < 0:
		return [-1, 0.0, 0.0]
	var sg: Array = segs[int(r[1])]
	var t := float(r[2])
	return [int(sg[4]), lerpf(float(sg[5]), float(sg[6]), t), lerpf(float(sg[2]), float(sg[3]), t)]


## Clusters growing on chain ci within the sweep of s (model units).
func _twigs_near(ci: int, s: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	var reach := WoodRules.LIMB_SWEEP / scale_m
	for cl: Dictionary in skel.header.get("clusters", []):
		var cid := int(cl["id"])
		if int(cl["on_chain"]) == ci and clusters.has(cid) and absf(float(cl["attach_s"]) - s) <= reach:
			out.append(cid)
	return out


## As tree_piece.gd buck_aim(): what a stroke aimed at world_point would do, or why not.
func buck_aim(world_point: Vector3, eye: Vector3, tilt_deg := 0.0) -> Dictionary:
	var key := Vector4(world_point.x, world_point.y, world_point.z, float(_version) * 1000.0 + tilt_deg)
	if not _aim_cache.is_empty() and Vector3(key.x, key.y, key.z).distance_to(Vector3(_aim_key.x, _aim_key.y, _aim_key.z)) < 0.004 \
			and key.w == _aim_key.w:
		return _aim_cache
	_aim_key = key
	_aim_cache = _buck_aim(world_point, eye)
	return _aim_cache


func _buck_aim(world_point: Vector3, eye: Vector3) -> Dictionary:
	var out := {"ok": false, "msg": "", "point": world_point, "t": Vector3.DOWN, "e": Vector3.RIGHT,
		"n": Vector3.UP, "half_w": HALF_W, "sign": 1.0}
	if not settled:
		return out
	var to_tree := space.global_transform
	var inv := to_tree.affine_inverse()
	var pt := inv * world_point
	var eye_t := inv * eye
	var loc := _locate(pt)
	var ci := int(loc[0])
	if ci < 0:
		return out
	var s := float(loc[1])
	var all_ch: Array = skel.header["chains"]
	var ch: Dictionary = all_ch[ci]
	var job := {"mode": "cut", "ci": ci, "s": s}
	if not cut.is_empty():
		# strokes go to the cut in progress
		if int(cut["ci"]) != ci or absf(float(cut["s"]) - s) * scale_m > 0.3:
			out["msg"] = "Finish the cut you started"
			return out
		job["s"] = float(cut["s"])
	else:
		var tw := _twigs_near(ci, s)
		if not tw.is_empty():
			job = {"mode": "sweep", "clusters": tw, "ci": ci, "s": s}
		else:
			var why := _cut_refused(ci, s)
			if why != "":
				out["msg"] = why
				return out
			job["s"] = _snap_cut(ci, s)
	# the blade comes down across the branch from the player's side
	var sc := float(job["s"])
	var tt := TreeParts.tangent_at(skel, ch, sc)
	var up_t := (inv.basis * Vector3.UP).normalized()
	var down := (pt - eye_t).normalized() - up_t * 0.6
	down = down - tt * down.dot(tt)
	if down.length() < 0.05:
		down = -up_t - tt * (-up_t).dot(tt)
	down = down.normalized()
	var e := down.cross(tt).normalized()
	var n := down.cross(e).normalized()
	var sec: Array = TreeParts.section_at(skel, ch, sc)
	var r := float(sec[2]) * scale_m
	var p_cut: Vector3 = (sec[0] as Vector3) * scale_m - down * r
	var point := pt if job["mode"] == "sweep" else p_cut
	job["h"] = -down
	out["point"] = to_tree * point
	out["t"] = (to_tree.basis * down).normalized()
	out["e"] = (to_tree.basis * e).normalized()
	out["n"] = (to_tree.basis * n).normalized()
	out["half_w"] = clampf(r * 1.6, 0.03, HALF_W)
	out["tree"] = job
	if job["mode"] == "sweep":
		out["msg"] = "Strike off the twigs"
	out["ok"] = true
	return out


## Where a cut across chain ci near s goes: not into a side branch's root, not before the branch
## leaves its parent.
func _snap_cut(ci: int, s: float) -> float:
	var ch: Dictionary = skel.header["chains"][ci]
	var rg: Vector2 = chains[ci]
	var lo := rg.x
	if _parent_in_piece(ci):
		lo = maxf(lo, float(ch["s_emerge"]) + 0.02 / scale_m)
	return clampf(s, lo, rg.y)


func _parent_in_piece(ci: int) -> bool:
	var ch: Dictionary = skel.header["chains"][ci]
	return chains.has(int(ch["parent"]))


## Why chain ci cannot be cut across at s ("" = it can).
func _cut_refused(ci: int, s: float) -> String:
	var ch: Dictionary = skel.header["chains"][ci]
	var rg: Vector2 = chains[ci]
	var sc := _snap_cut(ci, s)
	var r := float(TreeParts.section_at(skel, ch, sc)[2]) * scale_m
	if r * 2.0 < WoodRules.LIMB_CUT_MIN_D:
		return "Too thin for the axe here"
	var far := (rg.y - sc) * scale_m
	var near := (sc - rg.x) * scale_m
	if far < WoodRules.LIMB_PIECE_MIN or (not _parent_in_piece(ci) and near < WoodRules.LIMB_PIECE_MIN):
		return "Too close to the end"
	# a side branch's root in the cut: that branch comes off first
	for cj: int in chains:
		var cc: Dictionary = skel.header["chains"][cj]
		if int(cc["parent"]) == ci and absf(float(cc["parent_s"]) - sc) * scale_m < float(cc["root_r"]) * scale_m + r + 0.03:
			return "Cut off the branch first"
	return ""


# --- The strokes --------------------------------------------------------------------------------

## A stroke with an aim from buck_aim() and a power 0..1. False if it cannot be made.
func chop(aim: Dictionary, power: float) -> bool:
	if not aim.get("ok", false) or not settled:
		return false
	var job: Dictionary = aim["tree"]
	var t0 := Time.get_ticks_usec()
	hits += 1
	if job["mode"] == "sweep":
		_sweep(job["clusters"], aim["point"])
		main_us_max = maxi(main_us_max, Time.get_ticks_usec() - t0)
		return true
	var ci := int(job["ci"])
	if cut.is_empty():
		var ch: Dictionary = skel.header["chains"][ci]
		var r := float(TreeParts.section_at(skel, ch, float(job["s"]))[2]) * scale_m
		cut = {"ci": ci, "s": float(job["s"]), "prog": 0.0, "need": strokes_needed(r * 2.0, species), "p": 0.0,
			"h": job["h"]}
	cut["prog"] = float(cut["prog"]) + stroke_worth(power)
	cut["p"] = clampf(float(cut["prog"]) / float(cut["need"]), 0.0, 1.0)
	_version += 1
	if float(cut["p"]) >= 1.0:
		_part()
	else:
		rebuild_visual()
		hit_done.emit(float(cut["p"]))
	main_us_max = maxi(main_us_max, Time.get_ticks_usec() - t0)
	return true


## Good strokes needed to cut through a branch of diameter d (m).
static func strokes_needed(d: float, sp: String) -> float:
	var bite: float = {"beech": 1.0, "oak": 0.85, "birch": 1.12, "spruce": 1.2}.get(sp, 1.0)
	return maxf(2.0, ceilf(d / WoodRules.LIMB_HIT_D) / bite)


## What a stroke of this power is worth (a good one: 1).
static func stroke_worth(power: float) -> float:
	var sweet := 1.15 if power > 0.72 and power < 0.95 else 1.0
	return clampf(power / 0.75, 0.3, 1.2) * sweet


## The twigs near the stroke fall off: twig items on the ground.
func _sweep(cids: PackedInt32Array, world_point: Vector3) -> void:
	var n := 0
	for cid in cids:
		var i := clusters.find(cid)
		if i < 0:
			continue
		clusters.remove_at(i)
		tree.call("spawn_twig", cid, space.global_transform)
		n += 1
	_version += 1
	rebuild_visual()
	twigs_off.emit(world_point, n)


## The cut went through: the far part (with what grows on it) becomes a new piece.
func _part() -> void:
	var ci := int(cut["ci"])
	var s := float(cut["s"])
	var ch: Dictionary = skel.header["chains"][ci]
	var r := float(TreeParts.section_at(skel, ch, s)[2])
	var g := TreeParts.notch_gap(r, 1.0)
	var side := far_side(skel, chains, clusters, leaf_chains, ci, s)
	var far_ch: Dictionary = side[0]
	var far_cl: PackedInt32Array = side[1]
	var far_lv: PackedInt32Array = side[2]
	var rg: Vector2 = chains[ci]
	far_ch[ci] = Vector2(minf(s + g, rg.y), rg.y)
	for cj: int in far_ch:
		if cj != ci:
			chains.erase(cj)
	chains[ci] = Vector2(rg.x, maxf(s - g, rg.x))
	for cid in far_cl:
		clusters.remove_at(clusters.find(cid))
	for c2 in far_lv:
		leaf_chains.remove_at(leaf_chains.find(c2))
	var world_cut := space.global_transform * ((TreeParts.section_at(skel, ch, s)[0] as Vector3) * scale_m)
	cut = {}
	var other: RigidBody3D = (get_script() as GDScript).new()
	other.name = "Branch%d" % made
	tree.add_child(other)
	other.global_transform = global_transform
	other.call("init_limb", tree, far_ch, far_cl, far_lv)
	rebuild()
	split_done.emit(world_cut, [self, other])
	settle()
	other.call("settle")


## What lies beyond s on chain ci, of the chains / clusters / leaf chains given: [chains (full
## stretches; ci itself not included), clusters, leaf chains].
static func far_side(sk: RefCounted, chs: Dictionary, cls: PackedInt32Array, leaf_ch: PackedInt32Array, ci: int,
		s: float) -> Array:
	var all_ch: Array = sk.header["chains"]
	var far := {}
	for cj: int in chs:
		if cj == ci:
			continue
		# walk up to ci: beyond s if the branch leading there grows from ci past s
		var c := cj
		var guard := 0
		while guard < 64:
			guard += 1
			var par := int((all_ch[c] as Dictionary)["parent"])
			if par == ci:
				if float((all_ch[c] as Dictionary)["parent_s"]) > s:
					far[cj] = chs[cj]
				break
			if par < 0 or not chs.has(par):
				break
			c = par
	var fcl := PackedInt32Array()
	for cl: Dictionary in sk.header.get("clusters", []):
		var cid := int(cl["id"])
		if not cls.has(cid):
			continue
		var on := int(cl["on_chain"])
		if (on == ci and float(cl["attach_s"]) > s) or far.has(on):
			fcl.append(cid)
	var flv := PackedInt32Array()
	for c2 in leaf_ch:
		if c2 == ci or far.has(c2):
			flv.append(c2)
	return [far, fcl, flv]


# --- Coming to rest -------------------------------------------------------------------------------

## Drops to the ground and tips over onto its branches (a short fall, frozen throughout).
func settle() -> void:
	var pts: Array = []
	var rads: Array = []
	for sg: Array in segs:
		pts.append(sg[0])
		rads.append(sg[2])
		pts.append(sg[1])
		rads.append(sg[3])
	var x0 := global_transform
	var x1 := TreeParts.rest_pose(x0, pts, rads, func(p: Vector3) -> float: return float(tree.call("_ground", p)))
	if x0.origin.distance_to(x1.origin) < 0.01 and x0.basis.is_equal_approx(x1.basis):
		return
	settled = false
	var tw := create_tween()
	tw.tween_method(func(t: float) -> void:
		global_transform = x0.interpolate_with(x1, t), 0.0, 1.0, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(func() -> void: settled = true)


# --- Information --------------------------------------------------------------------------------

func info() -> Dictionary:
	var c: Dictionary = WoodRules.classify(length_m, d_max, mass_kg)
	c.merge({"length": length_m, "d_max": d_max, "mass": mass_kg, "chains": chains.size(),
		"twigs": clusters.size(), "twig_like": twig_like})
	return c
