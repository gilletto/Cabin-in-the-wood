extends RefCounted
## The skeleton of a tree model, read from its .skel sidecar (tools/eztree/skeleton.mjs).
##
## The main chain (trunk and its continuations up to the tip) is a round tube made of rings:
## centre c, tangent T (along the trunk), normal n (θ = 0), nominal radius r_nom and side count.
## A ring vertex is c + R(s, θ)·(cos θ·n + sin θ·b), b = n × T, with
## R = r_nom · flare(s, θ) · underground(s). Between two rings the surface is the tube's
## triangles; poly_radius() measures exactly that surface, so the SDF of the felling band
## (and of every piece later) coincides with the drawn tube.
## Units: model units (the GLB's), post-lean; multiply by the tree's scale for real metres.
## Immutable after load: safe to read from worker threads.

const RING_FLOATS := 12
const SECTION_FLOATS := 9

var rs := PackedFloat32Array() ## ring s
var rc := PackedVector3Array() ## ring centre
var rt := PackedVector3Array() ## ring tangent (along the trunk)
var rn := PackedVector3Array() ## ring normal (θ = 0)
var rr := PackedFloat32Array() ## ring nominal radius
var rsides := PackedInt32Array()
var rv_off := PackedInt32Array() ## start of each ring's vertex radii in rv
var rv := PackedFloat32Array() ## vertex radius R(s_i, θ_k), k = 0..sides
var length := 0.0
var header := {}
var sections := PackedFloat32Array()
# flare
var amp := 0.0
var lobes := 5.0
var phase := 0.0
var decay := 0.45
var k2 := 0.04
var ph2 := 0.0
var ell_end := 1.0
var under := 0.0

static var _cache := {}
static var _mutex := Mutex.new()


## The skeleton of a tree file ("beech/beech_1.glb"), loaded once; null if missing.
static func for_model(file: String) -> RefCounted:
	_mutex.lock()
	var sk: RefCounted = _cache.get(file)
	if sk == null and not _cache.has(file):
		sk = _load("res://assets/nature/trees/" + file.get_basename() + ".skel")
		_cache[file] = sk
	_mutex.unlock()
	return sk


static func _load(path: String) -> RefCounted:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_warning("tree skeleton missing: " + path)
		return null
	var magic := f.get_buffer(4).get_string_from_ascii()
	if magic != "SKEL":
		push_warning("not a .skel file: " + path)
		return null
	f.get_32() # version
	var jl := f.get_32()
	var head: Variant = JSON.parse_string(f.get_buffer(jl).get_string_from_utf8())
	if not head is Dictionary:
		return null
	var blocks: Array[PackedFloat32Array] = []
	for i in (head["blocks"] as Array).size():
		var n := f.get_32()
		blocks.append(f.get_buffer(n * 4).to_float32_array())
	var sk := new()
	sk._init_from(head, blocks)
	return sk


func _init_from(head: Dictionary, blocks: Array[PackedFloat32Array]) -> void:
	header = head
	var fl: Dictionary = head["flare"]
	amp = float(fl["amp"])
	lobes = float(fl["lobes"])
	phase = float(fl["phase"])
	decay = float(fl["decay"])
	k2 = float(fl["k2"])
	ph2 = float(fl["ph2"])
	ell_end = float(fl.get("ell_end", 1.0))
	under = -float((head["under"] as Dictionary)["s0"])
	var rings := blocks[0]
	var count := int((head["main"] as Dictionary)["ring_count"])
	length = float((head["main"] as Dictionary)["length"])
	for i in count:
		var o := i * RING_FLOATS
		rs.append(rings[o])
		rc.append(Vector3(rings[o + 1], rings[o + 2], rings[o + 3]))
		rt.append(Vector3(rings[o + 4], rings[o + 5], rings[o + 6]))
		rn.append(Vector3(rings[o + 7], rings[o + 8], rings[o + 9]))
		rr.append(rings[o + 10])
		rsides.append(int(rings[o + 11]))
	for i in count:
		rv_off.append(rv.size())
		var n := rsides[i]
		for k in n + 1:
			rv.append(radius(rs[i], TAU * k / n, rr[i]))
	sections = blocks[1]


## Surface radius at (s, θ) for a nominal radius r0: the generator's formula.
func radius(s: float, th: float, r0: float) -> float:
	var ell := clampf((ell_end - s) / 1.0, 0.0, 1.0)
	var f := 1.0 + amp * exp(-maxf(s, 0.0) / decay) * (1.0 + 0.6 * cos(lobes * th + phase)) + k2 * cos(2.0 * th + ph2) * ell
	var u := 1.0 + 0.05 * clampf(-s / maxf(under, 0.001), 0.0, 1.0) if s < 0.0 else 1.0
	return r0 * f * u


## Index i of the ring below s (rs[i] <= s < rs[i + 1]), clamped to [0, count - 2].
func ring_below(s: float) -> int:
	var lo := 0
	var hi := rs.size() - 1
	while hi - lo > 1:
		var m := (lo + hi) >> 1
		if rs[m] <= s:
			lo = m
		else:
			hi = m
	return lo


## Frame at s: [c, T, n, b, r_nom], lerped between the rings (T and n re-orthonormalized).
func frame(s: float) -> Array:
	var i := ring_below(s)
	var f := clampf((s - rs[i]) / maxf(rs[i + 1] - rs[i], 1e-6), 0.0, 1.0)
	var t := rt[i].lerp(rt[i + 1], f).normalized()
	var n := rn[i].lerp(rn[i + 1], f)
	n = (n - t * n.dot(t)).normalized()
	return [rc[i].lerp(rc[i + 1], f), t, n, n.cross(t), lerpf(rr[i], rr[i + 1], f)]


## Nominal radius at s.
func r_nom(s: float) -> float:
	var i := ring_below(s)
	var f := clampf((s - rs[i]) / maxf(rs[i + 1] - rs[i], 1e-6), 0.0, 1.0)
	return lerpf(rr[i], rr[i + 1], f)


## Point p (model units) in tube coordinates: Vector3(s, px, pz). hint: a nearby s.
func project(p: Vector3, hint: float) -> Vector3:
	var s := hint
	var fr: Array = []
	for it in 3:
		fr = frame(s)
		var ds: float = (p - (fr[0] as Vector3)).dot(fr[1])
		s = clampf(s + ds, rs[0], length)
		if absf(ds) < 1e-5:
			break
	fr = frame(s)
	var d: Vector3 = p - (fr[0] as Vector3)
	return Vector3(s, d.dot(fr[2]), d.dot(fr[3]))


## The tube surface's distance from the axis at (s, θ): the ring polygons (exact chords) at the
## two rings around s, lerped in s, as the tube's triangles are.
func poly_radius(s: float, th: float) -> float:
	var i := ring_below(s)
	var f := clampf((s - rs[i]) / maxf(rs[i + 1] - rs[i], 1e-6), 0.0, 1.0)
	return lerpf(_ring_poly(i, th), _ring_poly(i + 1, th), f)


func _ring_poly(i: int, th: float) -> float:
	var n := rsides[i]
	var a := fposmod(th, TAU)
	var step := TAU / n
	var k := mini(int(a / step), n - 1)
	var o := rv_off[i]
	var a0 := k * step
	var r0 := rv[o + k]
	var r1 := rv[o + k + 1]
	# chord between the two vertices, intersected with the ray at angle a
	var p0 := Vector2(cos(a0), sin(a0)) * r0
	var p1 := Vector2(cos(a0 + step), sin(a0 + step)) * r1
	var d := Vector2(cos(a), sin(a))
	var e := p1 - p0
	var den := d.cross(e)
	if absf(den) < 1e-9:
		return lerpf(r0, r1, (a - a0) / step)
	return p0.cross(e) / den


## Signed distance (model units, < 0 inside) of p from the intact tube. hint: a nearby s.
func sdf(p: Vector3, hint: float) -> float:
	var q := project(p, hint)
	return Vector2(q.y, q.z).length() - poly_radius(q.x, atan2(q.z, q.y))


## Analytic outward normal of the tube at (s, θ) (same formula as the generator).
func surface_normal(s: float, th: float) -> Vector3:
	var fr := frame(s)
	var r0: float = fr[4]
	var er: Vector3 = (fr[2] as Vector3) * cos(th) + (fr[3] as Vector3) * sin(th)
	var et: Vector3 = (fr[2] as Vector3) * -sin(th) + (fr[3] as Vector3) * cos(th)
	var R := radius(s, th, r0)
	var h := 0.005
	var drds := (radius(s + h, th, r_nom(s + h)) - radius(s - h, th, r_nom(s - h))) / (2.0 * h)
	var drdt := (radius(s, th + 0.01, r0) - radius(s, th - 0.01, r0)) / 0.02
	return (er - (fr[1] as Vector3) * drds - et * (drdt / maxf(R, 1e-5))).normalized()


## s where the trunk axis is at height y (model units), near the base: one Newton step from y.
func s_at_height(y: float) -> float:
	var s := y
	for it in 3:
		var fr := frame(s)
		var t: Vector3 = fr[1]
		var dy: float = y - (fr[0] as Vector3).y
		s += dy / maxf(t.y, 0.2)
		if absf(dy) < 1e-5:
			break
	return clampf(s, rs[0], length)
