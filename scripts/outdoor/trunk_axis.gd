extends RefCounted
## The real centre line of a tree model's trunk, from the base up to TOP (model units).
## The bark projection around the trunk (bark_cyl.gdshaderinc) turns around this line
## and not around the model's vertical axis: oaks and birches lean, and at 2-3 m the
## trunk is already 0.25-0.5 m off the axis, more than its radius. Around an axis
## outside the wood the angle barely changes across the trunk, and the photo stretched
## into horizontal streaks.
## The shaders read the line as a uniform array (`trunk_axis`, COUNT centres, one every
## STEP model units) and interpolate between two samples; above TOP the last one counts.

const COUNT := 16 ## must match TRUNK_AXIS_N in bark_cyl.gdshaderinc
const TOP := 4.5 ## model units: the projection reaches 3 m real on trees scaled down to ~0.7
const STEP := TOP / (COUNT - 1)


## Centres (x, z) of the trunk at heights 0, STEP, 2*STEP, ... in model units.
## One pass over the triangles collects where they cross each height; then, level by
## level from the ground up, only the crossings near the previous centre are kept (the
## trunk, not the branches that start from it).
static func measure(verts: PackedVector3Array, idx: PackedInt32Array) -> PackedVector2Array:
	var levels: Array[PackedVector2Array] = []
	levels.resize(COUNT)
	for k in COUNT:
		levels[k] = PackedVector2Array()
	for t in range(0, idx.size(), 3):
		var p0 := verts[idx[t]]
		var p1 := verts[idx[t + 1]]
		var p2 := verts[idx[t + 2]]
		var lo := minf(p0.y, minf(p1.y, p2.y))
		var hi := maxf(p0.y, maxf(p1.y, p2.y))
		if hi < 0.0 or lo > TOP:
			continue
		if Vector2(p0.x, p0.z).length_squared() > 4.0:
			continue
		for k in range(maxi(ceili(lo / STEP), 0), mini(floori(hi / STEP), COUNT - 1) + 1):
			var y := k * STEP
			for e: Array in [[p0, p1], [p1, p2], [p2, p0]]:
				var a: Vector3 = e[0]
				var b: Vector3 = e[1]
				if (a.y - y) * (b.y - y) <= 0.0 and absf(a.y - b.y) > 1e-6:
					var q := a.lerp(b, (y - a.y) / (b.y - a.y))
					levels[k].append(Vector2(q.x, q.z))
	var out := PackedVector2Array()
	out.resize(COUNT)
	var c := Vector2.ZERO
	var r := 0.3
	for k in COUNT:
		var near: Array[Vector2] = []
		var lim := r * 2.5 + 0.08
		for q in levels[k]:
			if q.distance_to(c) < lim:
				near.append(q)
		if near.size() >= 6:
			# mean, then again without the points far beyond the median (branches)
			var m := Vector2.ZERO
			for q in near:
				m += q
			m /= near.size()
			var ds: Array[float] = []
			for q in near:
				ds.append(q.distance_to(m))
			ds.sort()
			var cut := ds[ds.size() / 2] * 1.35
			var m2 := Vector2.ZERO
			var n := 0
			var rr := 0.0
			for q in near:
				if q.distance_to(m) <= cut:
					m2 += q
					n += 1
			if n >= 4:
				m2 /= n
				for q in near:
					if q.distance_to(m) <= cut:
						rr += q.distance_to(m2)
				c = m2
				r = rr / n
		out[k] = c
	# a light smoothing: the line must bend gently (it decides where the photo wraps)
	var sm := out.duplicate()
	for k in range(1, COUNT - 1):
		sm[k] = (out[k - 1] + out[k] * 2.0 + out[k + 1]) * 0.25
	return sm


## Sets the line on a bark material (tree_bark / tree_bark_clip / felling_wood).
static func apply(mat: ShaderMaterial, axis: PackedVector2Array) -> void:
	mat.set_shader_parameter("trunk_axis", axis)
	mat.set_shader_parameter("trunk_axis_step", STEP)
