extends RefCounted
## The parts of a tree model that leave the shared model when a felled tree is limbed
## (docs/design/destructible_trees.md, "M4 as built"):
##  - the twig clusters (a thin branch with its twigs and leaves: COLOR cluster id) and the leaves
##    growing straight on a thick limb (COLOR owner limb, cluster 0) are cut out of the model's
##    surfaces as they are (extract());
##  - the thick limbs' own bark is rebuilt as round tubes from the skeleton's sections, between any
##    two points along the limb, with wood faces where it was cut (build(): caps, and the notch of a
##    cut in progress).
## Everything is in model units, in the tree frame (as the model), with the model's bark attributes
## (UV, UV2, TANGENT, COLOR): the bark looks exactly as on the tree. Wood faces carry the grain
## direction per vertex (CUSTOM0, felling_wood.gdshaderinc grain_custom).
## One per model file: the arrays are read on the main thread, the index is built in a worker;
## read-only afterwards.

const TreeSkeleton := preload("res://scripts/felling/tree_skeleton.gd")
const SECTION_FLOATS := 9
const KIND_TWIG := 1.0 / 255.0
const SIDES_THICK := 12 ## sides of a rebuilt limb tube from 4 cm of radius (real)...
const SIDES_THIN := 8 ## ...and below
const WOOD_FLAGS := Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT

var bark: Array = [] ## the model's bark surface arrays
var leaves: Array = []
var bark_mat: Material = null
var leaf_mat: Material = null
var bark_tris := {} ## key -> PackedInt32Array (3 vertex indices per triangle); key: cluster id, or -limb
var leaf_tris := {}
var _task := -1

static var _cache := {}
## for tests: the longest build() and make_mesh() (µs)
static var build_us_max := 0
static var mesh_us_max := 0


## The parts of a model (its felled-tree copy, felling_tree.gd _model_cache): built once.
static func for_model(file: String, mesh: Mesh) -> RefCounted:
	var p: RefCounted = _cache.get(file)
	if p != null:
		return p
	p = new()
	p._fetch(mesh)
	_cache[file] = p
	p._task = WorkerThreadPool.add_task(p._index)
	return p


## Waits for the index (a worker task holding this object must always be waited for).
func wait() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


## Waits for every model's index (at exit).
static func wait_all() -> void:
	for p: RefCounted in _cache.values():
		p.wait()


func _fetch(mesh: Mesh) -> void:
	for si in mesh.get_surface_count():
		var mat := mesh.surface_get_material(si) as ShaderMaterial
		if mat == null or mat.shader == null:
			continue
		var path := mat.shader.resource_path
		if path.ends_with("tree_bark_clip.gdshader"):
			bark = mesh.surface_get_arrays(si)
			bark_mat = mat
		elif path.ends_with("foliage_piece.gdshader"):
			leaves = mesh.surface_get_arrays(si)
			leaf_mat = mat


func _index() -> void:
	bark_tris = _group(bark)
	leaf_tris = _group(leaves)


## Triangles by part: cluster id, or -limb for a thick limb's own bark and leaves (0: the trunk).
static func _group(arr: Array) -> Dictionary:
	var out := {}
	if arr.is_empty() or arr[Mesh.ARRAY_COLOR] == null:
		return out
	var col: PackedColorArray = arr[Mesh.ARRAY_COLOR]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var keys := PackedInt32Array()
	keys.resize(col.size())
	for v in col.size():
		var c := col[v]
		var cl := int(c.g * 255.0 + 0.5) + 256 * int(c.b * 255.0 + 0.5)
		if cl > 0:
			keys[v] = cl
		else:
			var o := int(c.r * 255.0 + 0.5)
			keys[v] = -o if o > 0 and o < 255 else 0
	var lists := {}
	var t := 0
	while t + 2 < idx.size():
		var k := keys[idx[t]]
		if k != 0:
			var l: Array = lists.get(k, [])
			if l.is_empty():
				lists[k] = l
			l.append(idx[t])
			l.append(idx[t + 1])
			l.append(idx[t + 2])
		t += 3
	for k: int in lists:
		out[k] = PackedInt32Array(lists[k])
	return out


# --- Geometry buffers --------------------------------------------------------------------------

## A growing surface: the model's attributes (and CUSTOM0 for wood).
class Buf:
	var pos := PackedVector3Array()
	var nor := PackedVector3Array()
	var tan := PackedFloat32Array()
	var col := PackedColorArray()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var cus := PackedFloat32Array()
	var idx := PackedInt32Array()
	var wood := false

	func vert(p: Vector3, n: Vector3, t: Vector3, c: Color, a: Vector2, b: Vector2, g := Vector3.ZERO) -> int:
		pos.append(p)
		nor.append(n)
		tan.append_array([t.x, t.y, t.z, -1.0])
		col.append(c)
		uv.append(a)
		uv2.append(b)
		if wood:
			cus.append_array([g.x, g.y, g.z, 0.0])
		return pos.size() - 1

	## Triangles of src (surface arrays) listed in sel (vertex indices, 3 per triangle).
	func add_tris(src: Array, sel: PackedInt32Array) -> void:
		if sel.is_empty():
			return
		var sp: PackedVector3Array = src[Mesh.ARRAY_VERTEX]
		var sn: Variant = src[Mesh.ARRAY_NORMAL]
		var st: Variant = src[Mesh.ARRAY_TANGENT]
		var sc: Variant = src[Mesh.ARRAY_COLOR]
		var su: Variant = src[Mesh.ARRAY_TEX_UV]
		var su2: Variant = src[Mesh.ARRAY_TEX_UV2]
		var remap := PackedInt32Array()
		remap.resize(sp.size())
		remap.fill(-1)
		var order := PackedInt32Array()
		var n0 := pos.size()
		var li := PackedInt32Array()
		li.resize(sel.size())
		for i in sel.size():
			var v := sel[i]
			var j := remap[v]
			if j < 0:
				j = n0 + order.size()
				remap[v] = j
				order.append(v)
			li[i] = j
		idx.append_array(li)
		var m := order.size()
		pos.resize(n0 + m)
		nor.resize(n0 + m)
		col.resize(n0 + m)
		uv.resize(n0 + m)
		uv2.resize(n0 + m)
		tan.resize((n0 + m) * 4)
		var has_n: bool = sn != null and (sn as PackedVector3Array).size() == sp.size()
		var has_t: bool = st != null and (st as PackedFloat32Array).size() == sp.size() * 4
		var has_c: bool = sc != null and (sc as PackedColorArray).size() == sp.size()
		var has_u: bool = su != null and (su as PackedVector2Array).size() == sp.size()
		var has_u2: bool = su2 != null and (su2 as PackedVector2Array).size() == sp.size()
		var an: PackedVector3Array = sn if has_n else PackedVector3Array()
		var at: PackedFloat32Array = st if has_t else PackedFloat32Array()
		var ac: PackedColorArray = sc if has_c else PackedColorArray()
		var au: PackedVector2Array = su if has_u else PackedVector2Array()
		var au2: PackedVector2Array = su2 if has_u2 else PackedVector2Array()
		for k in m:
			var v := order[k]
			var o := n0 + k
			pos[o] = sp[v]
			nor[o] = an[v] if has_n else Vector3.UP
			col[o] = ac[v] if has_c else Color(0, 0, 0, 0)
			uv[o] = au[v] if has_u else Vector2.ZERO
			uv2[o] = au2[v] if has_u2 else Vector2.ZERO
			if has_t:
				tan[o * 4] = at[v * 4]
				tan[o * 4 + 1] = at[v * 4 + 1]
				tan[o * 4 + 2] = at[v * 4 + 2]
				tan[o * 4 + 3] = at[v * 4 + 3]
			else:
				tan[o * 4] = 1.0
				tan[o * 4 + 3] = 1.0
		if wood:
			cus.resize((n0 + m) * 4)

	func arrays() -> Array:
		if idx.is_empty():
			return []
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = pos
		a[Mesh.ARRAY_NORMAL] = nor
		a[Mesh.ARRAY_TANGENT] = tan
		a[Mesh.ARRAY_COLOR] = col
		a[Mesh.ARRAY_TEX_UV] = uv
		a[Mesh.ARRAY_TEX_UV2] = uv2
		if wood:
			a[Mesh.ARRAY_CUSTOM0] = cus
		a[Mesh.ARRAY_INDEX] = idx
		return a


# --- Sections of a limb ------------------------------------------------------------------------

## The ring of chain ch at s (chain arc length, model units): [centre, orientation, radius]. The
## ring lies in the orientation's local XZ plane, the branch runs along its local Y (EZ-Tree).
static func section_at(skel: RefCounted, ch: Dictionary, s: float) -> Array:
	var secs: PackedFloat32Array = skel.sections
	var off := int(ch["sec_off"])
	var n := int(ch["sec_count"])
	var k := 0
	while k < n - 2 and secs[(off + k + 1) * SECTION_FLOATS] <= s:
		k += 1
	var o0 := (off + k) * SECTION_FLOATS
	var c0 := Vector3(secs[o0 + 1], secs[o0 + 2], secs[o0 + 3])
	var q0 := Quaternion(secs[o0 + 4], secs[o0 + 5], secs[o0 + 6], secs[o0 + 7]).normalized()
	if n < 2:
		return [c0, q0, secs[o0 + 8]]
	var o1 := o0 + SECTION_FLOATS
	var f := clampf((s - secs[o0]) / maxf(secs[o1] - secs[o0], 1e-6), 0.0, 1.0)
	var c1 := Vector3(secs[o1 + 1], secs[o1 + 2], secs[o1 + 3])
	var q1 := Quaternion(secs[o1 + 4], secs[o1 + 5], secs[o1 + 6], secs[o1 + 7]).normalized()
	return [c0.lerp(c1, f), q0.slerp(q1, f), lerpf(secs[o0 + 8], secs[o1 + 8], f)]


## Section arc lengths of chain ch strictly between a and b.
static func section_s(skel: RefCounted, ch: Dictionary, a: float, b: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var secs: PackedFloat32Array = skel.sections
	var off := int(ch["sec_off"])
	for k in int(ch["sec_count"]):
		var s := secs[(off + k) * SECTION_FLOATS]
		if s > a + 1e-4 and s < b - 1e-4:
			out.append(s)
	return out


## Direction of the branch at s (model frame).
static func tangent_at(skel: RefCounted, ch: Dictionary, s: float) -> Vector3:
	var sec: Array = section_at(skel, ch, s)
	return ((sec[1] as Quaternion) * Vector3.UP).normalized()


# --- Building a piece's visual ------------------------------------------------------------------

## The geometry of a piece of wood that left the model: thick chains (by id: Vector2(s_a, s_b), the
## stretch it holds), twig clusters, leaves straight on thick limbs (limb ids), and cuts in progress
## on its chains (notches: {ci, s, p (0..1 how deep), h (model: the side the strokes come from)}).
## A stretch ending before the chain's tip, or starting after its root, ends in a wood cap.
## Returns {"bark": arrays, "leaves": arrays, "wood": arrays} (empty arrays where nothing).
func build(skel: RefCounted, scale: float, chains: Dictionary, clusters: PackedInt32Array, leaf_limbs: PackedInt32Array,
		notches: Array = []) -> Dictionary:
	wait()
	var t0 := Time.get_ticks_usec()
	var bb := Buf.new()
	var lb := Buf.new()
	var wb := Buf.new()
	wb.wood = true
	var all_ch: Array = skel.header["chains"]
	for ci: int in chains:
		var ch: Dictionary = all_ch[ci]
		var rg: Vector2 = chains[ci]
		var owner := int(ch["limb"])
		var cuts: Array = []
		for nt: Dictionary in notches:
			if int(nt["ci"]) == ci and float(nt["s"]) > rg.x and float(nt["s"]) < rg.y:
				cuts.append(nt)
		if cuts.is_empty():
			_tube(bb, wb, skel, ch, owner, rg.x, rg.y, scale, rg.x > 1e-4, rg.y < float(ch["length"]) - 1e-4)
			continue
		cuts.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["s"]) < float(b["s"]))
		var a := rg.x
		var cap_a := rg.x > 1e-4
		for nt: Dictionary in cuts:
			var s := float(nt["s"])
			var r := float((section_at(skel, ch, s))[2])
			var g := notch_gap(r, float(nt["p"]))
			_tube(bb, wb, skel, ch, owner, a, s - g, scale, cap_a, true)
			_core(wb, skel, ch, s - g, s + g, r, float(nt["p"]), nt["h"])
			a = s + g
			cap_a = true
		_tube(bb, wb, skel, ch, owner, a, rg.y, scale, cap_a, rg.y < float(ch["length"]) - 1e-4)
	var bsel := PackedInt32Array()
	var lsel := PackedInt32Array()
	for cid in clusters:
		bsel.append_array(bark_tris.get(cid, PackedInt32Array()))
		lsel.append_array(leaf_tris.get(cid, PackedInt32Array()))
	for lid in leaf_limbs:
		lsel.append_array(leaf_tris.get(-lid, PackedInt32Array()))
	bb.add_tris(bark, bsel)
	lb.add_tris(leaves, lsel)
	var out := {"bark": bb.arrays(), "leaves": lb.arrays(), "wood": wb.arrays()}
	build_us_max = maxi(build_us_max, Time.get_ticks_usec() - t0)
	return out


## A twig cluster alone (a twig item): its bark and leaves.
func build_cluster(cid: int) -> Dictionary:
	wait()
	var bb := Buf.new()
	var lb := Buf.new()
	bb.add_tris(bark, bark_tris.get(cid, PackedInt32Array()))
	lb.add_tris(leaves, leaf_tris.get(cid, PackedInt32Array()))
	return {"bark": bb.arrays(), "leaves": lb.arrays(), "wood": []}


## Half the opening of a notch at the surface (model units): wider as it gets deeper.
static func notch_gap(r: float, p: float) -> float:
	return r * (0.18 + 0.5 * clampf(p, 0.0, 1.0))


## An ArrayMesh from build()'s arrays with the right materials.
func make_mesh(parts: Dictionary, wood_mat: Material) -> ArrayMesh:
	var t0 := Time.get_ticks_usec()
	var m := ArrayMesh.new()
	var b: Array = parts.get("bark", [])
	if not b.is_empty():
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, b)
		m.surface_set_material(m.get_surface_count() - 1, bark_mat)
	var l: Array = parts.get("leaves", [])
	if not l.is_empty():
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, l)
		m.surface_set_material(m.get_surface_count() - 1, leaf_mat)
	var w: Array = parts.get("wood", [])
	if not w.is_empty():
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, w, [], {}, WOOD_FLAGS)
		m.surface_set_material(m.get_surface_count() - 1, wood_mat)
	mesh_us_max = maxi(mesh_us_max, Time.get_ticks_usec() - t0)
	return m


## A round tube along chain ch from a to b (the limb's own bark), with wood caps at the ends asked.
static func _tube(bb: Buf, wb: Buf, skel: RefCounted, ch: Dictionary, owner: int, a: float, b: float, scale: float,
		cap_a: bool, cap_b: bool) -> void:
	if b - a < 1e-4:
		return
	var ss := PackedFloat32Array([a])
	ss.append_array(section_s(skel, ch, a, b))
	ss.append(b)
	var r_root := float(ch["root_r"]) * scale
	var sides := SIDES_THICK if r_root >= 0.04 else SIDES_THIN
	var colr := Color(owner / 255.0, 0.0, 0.0, KIND_TWIG)
	var base := bb.pos.size()
	for s in ss:
		var sec: Array = section_at(skel, ch, s)
		var c: Vector3 = sec[0]
		var q: Quaternion = sec[1]
		var r := maxf(float(sec[2]), 0.0005)
		for k in sides + 1:
			var ang := TAU * k / sides
			var ca := cos(ang)
			var sa := sin(ang)
			var nrm := q * Vector3(ca, 0.0, sa)
			bb.vert(c + nrm * r, nrm, q * Vector3(-sa, 0.0, ca), colr, Vector2(r * ca, r * sa), Vector2(s, r))
	var row := sides + 1
	for i in ss.size() - 1:
		var p0 := base + i * row
		var p1 := p0 + row
		for k in sides:
			bb.idx.append_array([p0 + k, p0 + k + 1, p1 + k, p0 + k + 1, p1 + k + 1, p1 + k])
	if cap_a:
		_cap(wb, skel, ch, a, -1.0, sides)
	if cap_b:
		_cap(wb, skel, ch, b, 1.0, sides)


## The end grain where a limb was cut: a disc across it at s, facing out (dir: +1 towards the tip).
static func _cap(wb: Buf, skel: RefCounted, ch: Dictionary, s: float, dir: float, sides: int) -> void:
	var sec: Array = section_at(skel, ch, s)
	var c: Vector3 = sec[0]
	var q: Quaternion = sec[1]
	var r := maxf(float(sec[2]), 0.0005)
	var ax := (q * Vector3.UP).normalized()
	var nrm := ax * dir
	var colr := Color(0.0, 0.0, 1.0, 0.0) # across the grain, cut (not torn), open
	var t := q * Vector3.RIGHT
	var mid := wb.vert(c, nrm, t, colr, Vector2.ZERO, Vector2(s, r), ax)
	var first := wb.pos.size()
	for k in sides + 1:
		var ang := TAU * k / sides
		var p := Vector3(cos(ang), 0.0, sin(ang)) * r
		wb.vert(c + q * p, nrm, t, colr, Vector2(p.x, p.z), Vector2(s, r), ax)
	# Godot's front faces wind clockwise seen from outside
	for k in sides:
		if dir > 0.0:
			wb.idx.append_array([mid, first + k, first + k + 1])
		else:
			wb.idx.append_array([mid, first + k + 1, first + k])


## The wood still holding in a notch (a cut in progress): a short cylinder between the two faces,
## thinner as the cut goes deeper, on the side away from the strokes.
static func _core(wb: Buf, skel: RefCounted, ch: Dictionary, a: float, b: float, r: float, p: float, h: Vector3) -> void:
	var rc := r * maxf(1.0 - clampf(p, 0.0, 1.0), 0.1)
	var sides := 10
	var base := wb.pos.size()
	for s in [a, b]:
		var sec: Array = section_at(skel, ch, s)
		var c: Vector3 = sec[0]
		var q: Quaternion = sec[1]
		var ax := (q * Vector3.UP).normalized()
		var hl := q.inverse() * h
		var off := Vector2(hl.x, hl.z)
		off = off.normalized() * -(r - rc) if off.length() > 1e-5 else Vector2.ZERO
		for k in sides + 1:
			var ang := TAU * k / sides
			var d := Vector2(cos(ang), sin(ang))
			var pl := off + d * rc
			var nrm := q * Vector3(d.x, 0.0, d.y)
			wb.vert(c + q * Vector3(pl.x, 0.0, pl.y), nrm, q * Vector3(-d.y, 0.0, d.x), Color(1.0, 0.0, 1.0, 0.0),
				pl, Vector2(s, r), ax)
	var row := sides + 1
	for k in sides:
		wb.idx.append_array([base + k, base + k + 1, base + row + k, base + k + 1, base + row + k + 1, base + row + k])


# --- Shape of a piece (aim and collision) ------------------------------------------------------

## Segments of the chains held (tree frame, real metres): [a, b, ra, rb, ci, sa, sb] each.
static func segments(skel: RefCounted, scale: float, chains: Dictionary) -> Array:
	var out: Array = []
	var all_ch: Array = skel.header["chains"]
	for ci: int in chains:
		var ch: Dictionary = all_ch[ci]
		var rg: Vector2 = chains[ci]
		var ss := PackedFloat32Array([rg.x])
		ss.append_array(section_s(skel, ch, rg.x, rg.y))
		ss.append(rg.y)
		var prev: Array = section_at(skel, ch, ss[0])
		for i in range(1, ss.size()):
			var cur: Array = section_at(skel, ch, ss[i])
			out.append([(prev[0] as Vector3) * scale, (cur[0] as Vector3) * scale, float(prev[2]) * scale,
				float(cur[2]) * scale, ci, ss[i - 1], ss[i]])
			prev = cur
	return out


## Signed distance (real metres) of p from a list of segments, and the nearest: [d, index, t].
static func seg_sdf(segs: Array, p: Vector3) -> Array:
	var best := 1e9
	var bi := -1
	var bt := 0.0
	for i in segs.size():
		var sg: Array = segs[i]
		var a: Vector3 = sg[0]
		var ab: Vector3 = (sg[1] as Vector3) - a
		var l2 := ab.length_squared()
		var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0) if l2 > 1e-10 else 0.0
		var d := p.distance_to(a + ab * t) - lerpf(float(sg[2]), float(sg[3]), t)
		if d < best:
			best = d
			bi = i
			bt = t
	return [best, bi, bt]


## The segments near a ray (from, unit dir, length): the only ones a sphere trace along it can meet.
static func near_ray(segs: Array, from: Vector3, dir: Vector3, length: float, margin: float) -> Array:
	var out: Array = []
	for sg: Array in segs:
		var a: Vector3 = sg[0]
		var b: Vector3 = sg[1]
		var r := maxf(float(sg[2]), float(sg[3])) + margin
		# closest approach of the segment to the ray, sampled (segments are short)
		var hit := false
		for k in 5:
			var p := a.lerp(b, k / 4.0)
			var t := clampf((p - from).dot(dir), 0.0, length)
			if p.distance_to(from + dir * t) < r + a.distance_to(b) * 0.125:
				hit = true
				break
		if hit:
			out.append(sg)
	return out


## Sphere trace along a ray against segments: the first point on their surface, or null.
static func trace(segs: Array, from: Vector3, dir: Vector3, max_dist: float) -> Variant:
	var near := near_ray(segs, from, dir, max_dist, 0.05)
	if near.is_empty():
		return null
	var t := 0.0
	while t < max_dist:
		var p := from + dir * t
		var d := float(seg_sdf(near, p)[0])
		if d < 0.003:
			return p
		t += maxf(d * 0.9, 0.004)
	return null


# --- Coming to rest on the ground ----------------------------------------------------------------

## Where wood lying at xf comes to rest: it drops until its lowest point touches the ground, then
## tips about that point the way its weight pulls, until a second point touches. pts: points of it
## (body frame), rads: their radii, ground: Callable(world point) -> terrain height.
## Points already deep in the ground (deeper than BURIED: a branch that dug in when the tree fell)
## are left out: they would lift the whole piece. The first n_firm points (a trunk) always count.
const BURIED := -0.15


static func rest_pose(xf: Transform3D, pts_in: Array, rads_in: Array, ground: Callable, n_firm := 0) -> Transform3D:
	var pts: Array = []
	var rads: Array = []
	for i in pts_in.size():
		var p0: Vector3 = xf * (pts_in[i] as Vector3)
		if i < n_firm or p0.y - float(rads_in[i]) - float(ground.call(p0)) > BURIED:
			pts.append(pts_in[i])
			rads.append(rads_in[i])
	if pts.is_empty():
		return xf
	var w: Array[Vector3] = []
	var drop := 1e9
	var c := 0
	for i in pts.size():
		var p: Vector3 = xf * (pts[i] as Vector3)
		w.append(p)
		var gap := p.y - float(rads[i]) - float(ground.call(p))
		if gap < drop:
			drop = gap
			c = i
	var x1 := Transform3D(xf.basis, xf.origin - Vector3.UP * drop)
	var com := Vector3.ZERO
	var wsum := 0.0
	for i in w.size():
		w[i] = w[i] - Vector3.UP * drop
		var k := maxf(float(rads[i]), 0.005)
		com += w[i] * k * k
		wsum += k * k
	com /= maxf(wsum, 1e-9)
	var pc := w[c]
	var dh := Vector3(com.x - pc.x, 0.0, com.z - pc.z)
	if dh.length() < 0.05:
		return x1
	var axis := Vector3.UP.cross(dh.normalized()).normalized() # a positive turn lowers the weight
	var ok_at := func(th: float) -> bool:
		var b := Basis(axis, th)
		for i in w.size():
			if i == c:
				continue
			var q := b * (w[i] - pc) + pc
			if q.y - float(rads[i]) < float(ground.call(q)) - 0.02:
				return false
		return true
	var lo := 0.0
	var hi := 1.4
	if not ok_at.call(hi):
		for it in 10:
			var mid := (lo + hi) * 0.5
			if ok_at.call(mid):
				lo = mid
			else:
				hi = mid
		hi = lo
	var rb := Basis(axis, hi)
	var x2 := Transform3D(rb, pc - rb * pc) * x1
	if hi >= 1.4:
		return x2
	# then it rolls about the line through its two contacts, the way its weight pulls, until a
	# third point touches (a curved trunk ends on its side, not balanced on its bend)
	var w2: Array[Vector3] = []
	var c2 := -1
	var best := 1e9
	for i in w.size():
		var q := rb * (w[i] - pc) + pc
		w2.append(q)
		if i != c:
			var gap := q.y - float(rads[i]) - float(ground.call(q))
			if gap < best:
				best = gap
				c2 = i
	if c2 < 0 or w2[c2].distance_to(pc) < 0.2:
		return x2
	var ax2 := (w2[c2] - pc).normalized()
	var com2 := rb * (com - pc) + pc
	var off := com2 - pc
	off -= ax2 * off.dot(ax2)
	if off.length() < 0.03:
		return x2
	# the sign that lowers the weight
	var sgn := 1.0 if (Basis(ax2, 0.05) * off).y < off.y else -1.0
	var ok2 := func(th: float) -> bool:
		var b2 := Basis(ax2, sgn * th)
		for i in w2.size():
			if i == c or i == c2:
				continue
			var q := b2 * (w2[i] - pc) + pc
			if q.y - float(rads[i]) < float(ground.call(q)) - 0.02:
				return false
		return true
	var lo2 := 0.0
	var hi2 := 1.2
	if not ok2.call(hi2):
		for it in 10:
			var mid := (lo2 + hi2) * 0.5
			if ok2.call(mid):
				lo2 = mid
			else:
				hi2 = mid
		hi2 = lo2
	var rb2 := Basis(ax2, sgn * hi2)
	return Transform3D(rb2, pc - rb2 * pc) * x2


## Drops the per-model parts (the forest is leaving).
static func clear() -> void:
	wait_all()
	_cache.clear()
