@tool
extends RefCounted
## The layout of the forest around the cabin, in one place: used by the
## terrain builder (terrain_builder.gd, at runtime or from tools/forest/generate_forest.gd)
## and by the placement of trees, rocks and plants (forest_scatter.gd), so path,
## stream and clearing always coincide.
##
## Orientation: +x east, +z south. The cabin occupies x -4..4, z -0.6..6 (door on the south
## at x 2.05..2.95) and never moves: every world is built around it.
##
## World seed 0 = "the cabin forest", designed by hand: the terrain slopes gently from
## north-west to south-east, the stream comes from the north-west, passes about thirty
## metres south of the cabin and leaves to the south-east; the path leaves the door,
## goes down to the stream (ford with stepping stones) and continues south-east.
##
## Any other seed = a new world: the tilt of the land, a hill, the cold side (spruces),
## the clearing and the routes of stream and path all come from the seed. The routes
## are found like water and walkers would: the stream follows the lowest, downhill way
## from the high edge to the low edge and keeps away from the cabin; the path leaves
## the door and takes the least steep way to the edge, crossing the stream once if it
## has to (there the ford goes). Everything is deterministic: same seed, same world.

const VERTEX_SPACING := 0.5
const REGION_SIZE := 256 ## vertices per side of a region (128 m)
const REGIONS := 2 ## regions per side: 2 x 2 = 256 m x 256 m
const HALF := 128.0 ## the world goes from -HALF to +HALF in x and z
const GROUND_Y := -0.24 ## terrain height around the cabin (see cabin_exterior.gd)
const SEED := 20261201

## Terrain texture indices (Terrain3DTextureAsset id) and folders in
## res://assets/nature/terrain/
const TEX := {"leaves": 0, "needles": 1, "mud": 2, "path": 3, "grass": 4, "rock": 5, "gravel": 6}

## Control points (x, z): then smoothed with Catmull-Rom and slightly rippled.
const PATH_POINTS := [
	Vector2(2.5, 6.9), Vector2(2.9, 9.5), Vector2(4.6, 14.0), Vector2(7.8, 19.5), Vector2(10.6, 25.0),
	Vector2(12.4, 30.0), Vector2(13.6, 33.8), Vector2(15.8, 38.5), Vector2(17.0, 45.0), Vector2(15.6, 53.0),
	Vector2(18.5, 61.0), Vector2(24.0, 70.0), Vector2(29.0, 81.0), Vector2(31.0, 93.0), Vector2(36.0, 106.0),
	Vector2(41.0, 118.0), Vector2(45.0, 132.0)]
const STREAM_POINTS := [
	Vector2(-134.0, -70.0), Vector2(-112.0, -58.0), Vector2(-92.0, -41.0), Vector2(-74.0, -30.0),
	Vector2(-60.0, -12.0), Vector2(-46.0, 2.0), Vector2(-33.0, 15.0), Vector2(-18.0, 24.0), Vector2(-3.0, 31.0),
	Vector2(12.0, 34.5), Vector2(25.0, 40.0), Vector2(36.0, 50.0), Vector2(48.0, 61.0), Vector2(61.0, 70.0),
	Vector2(74.0, 84.0), Vector2(90.0, 97.0), Vector2(106.0, 108.0), Vector2(120.0, 121.0), Vector2(136.0, 134.0)]
## Height of the stream bed at the start and at the end (always descends).
const STREAM_BED_START := 5.5
const STREAM_BED_END := -9.0

var world_seed := 0 ## 0 = the cabin forest (designed by hand)
var path: PackedVector2Array ## smoothed path, one point every ~0.5 m
var stream: PackedVector2Array ## smoothed stream
var stream_len: PackedFloat32Array ## distance along the stream for each point
var _noise: FastNoiseLite
var _noise2: FastNoiseLite
## Shape of the world (seed 0 values: the cabin forest).
var _trend := Vector2(-0.032, -0.03) ## height change per metre along x and z: the tilt
var _hill := Vector3(-45.0, -55.0, 6.0) ## hill centre (x, z) and height
var _hill_r := 32.0
var _cold := Vector2(0.0, -1.0) ## the side where spruces grow (north here)
var _clear_r := 9.5 ## clearing radius around the cabin (m)


func _init(seed_value := 0) -> void:
	world_seed = seed_value
	var s := SEED if world_seed == 0 else world_seed
	_noise = FastNoiseLite.new()
	_noise.seed = s
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 1.0
	_noise2 = FastNoiseLite.new()
	_noise2.seed = s + 7
	_noise2.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise2.frequency = 1.0
	if world_seed == 0:
		path = _smooth(PATH_POINTS, 0.5, 0.6, 31.0)
		stream = _smooth(STREAM_POINTS, 1.0, 1.6, 57.0)
	else:
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(world_seed)
		var downhill := _shape_world(rng)
		stream = _smooth(_route_stream(rng, downhill), 1.0, 1.6, 57.0)
		path = _smooth(_route_path(rng), 0.5, 0.6, 31.0)
	stream_len = PackedFloat32Array()
	stream_len.resize(stream.size())
	var acc := 0.0
	for i in stream.size():
		if i > 0:
			acc += stream[i].distance_to(stream[i - 1])
		stream_len[i] = acc


## 2D noise in [-1, 1] at a given scale (metres per "wave").
func n2(x: float, z: float, scale: float, which := 0) -> float:
	var nz := _noise if which == 0 else _noise2
	return nz.get_noise_2d(x / scale, z / scale)


func fbm(x: float, z: float, scale: float, octaves := 4) -> float:
	var s := 0.0
	var a := 0.5
	var f := 1.0
	for i in octaves:
		s += a * n2(x * f + i * 37.1, z * f - i * 11.3, scale)
		f *= 2.03
		a *= 0.5
	return s


## Catmull-Rom with a step of ~step metres, plus a lateral ripple
## (noise) of amplitude `wiggle` metres: real paths are not perfect curves.
func _smooth(pts: Array, step: float, wiggle: float, seed_off: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n := pts.size()
	for i in n - 1:
		var p0: Vector2 = pts[maxi(i - 1, 0)]
		var p1: Vector2 = pts[i]
		var p2: Vector2 = pts[i + 1]
		var p3: Vector2 = pts[mini(i + 2, n - 1)]
		var seg := p1.distance_to(p2)
		var k := maxi(2, ceili(seg / step))
		for j in k:
			var t := float(j) / k
			var t2 := t * t
			var t3 := t2 * t
			var p := 0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)
			out.append(p)
	out.append(pts[n - 1])
	# perpendicular ripple, stronger away from the ends
	var res := PackedVector2Array()
	res.resize(out.size())
	var acc := 0.0
	for i in out.size():
		if i > 0:
			acc += out[i].distance_to(out[i - 1])
		var a := out[maxi(i - 1, 0)]
		var b := out[mini(i + 1, out.size() - 1)]
		var tang := (b - a).normalized()
		var nrm := Vector2(-tang.y, tang.x)
		var fade := clampf(acc / 6.0, 0.0, 1.0)
		res[i] = out[i] + nrm * wiggle * fade * (n2(acc, seed_off, 9.0) * 0.7 + n2(acc, seed_off + 3.0, 3.5) * 0.3)
	return res


# --- Distance fields (1 m or 0.5 m grid) ---------------------------------

## Distance from the path and from the stream for each cell of a grid covering the
## world, and height of the nearby stream bed. Computed segment by segment
## only within `reach` metres (fast even in GDScript).
## Restituisce {"size": n, "cell": m, "path": PackedFloat32Array, "stream": ..., "bed": ..., "flow": PackedVector2Array}
func distance_fields(cell: float, reach := 30.0, reach_path := -1.0) -> Dictionary:
	var n := int(round(HALF * 2.0 / cell))
	var dp := PackedFloat32Array()
	dp.resize(n * n)
	dp.fill(1e9)
	var ds := dp.duplicate()
	var bed := PackedFloat32Array()
	bed.resize(n * n)
	bed.fill(0.0)
	var flow := PackedVector2Array()
	flow.resize(n * n)
	var none := PackedFloat32Array()
	var none2 := PackedVector2Array()
	_rasterize(path, dp, none, none, n, cell, reach if reach_path < 0.0 else reach_path, none2)
	_rasterize(stream, ds, stream_bed(), bed, n, cell, reach, flow)
	return {"size": n, "cell": cell, "path": dp, "stream": ds, "bed": bed, "flow": flow}


## Height of the stream bed for each point: follows the base terrain (average
## over a few metres) one metre lower, but always descends (running minimum),
## so the water never flows uphill.
func stream_bed() -> PackedFloat32Array:
	var vals := PackedFloat32Array()
	vals.resize(stream.size())
	var prev := 1e9
	for i in stream.size():
		var p := stream[i]
		var h := 0.0
		for o: Vector2 in [Vector2.ZERO, Vector2(4, 0), Vector2(-4, 0), Vector2(0, 4), Vector2(0, -4)]:
			h += base_height(p.x + o.x, p.y + o.y)
		h = h / 5.0 - 1.1
		var step := 0.0 if i == 0 else stream[i].distance_to(stream[i - 1])
		prev = minf(prev - step * 0.004, h)
		vals[i] = prev
	return vals


## For each segment of the line, updates the cells within `reach`: minimum distance,
## interpolated value (vals -> out_vals, if vals is not empty) and direction (flow, if
## not empty). The arrays are passed typed: writing to a conversion
## ("as") would make a copy on every write.
func _rasterize(line: PackedVector2Array, dist: PackedFloat32Array, vals: PackedFloat32Array, out_vals: PackedFloat32Array,
		n: int, cell: float, reach: float, flow: PackedVector2Array) -> void:
	var has_vals := not vals.is_empty()
	var has_flow := not flow.is_empty()
	for i in line.size() - 1:
		var a := line[i]
		var b := line[i + 1]
		var ab := b - a
		var l2 := maxf(ab.length_squared(), 1e-6)
		var x0 := clampi(int(floor((minf(a.x, b.x) - reach + HALF) / cell)), 0, n - 1)
		var x1 := clampi(int(ceil((maxf(a.x, b.x) + reach + HALF) / cell)), 0, n - 1)
		var z0 := clampi(int(floor((minf(a.y, b.y) - reach + HALF) / cell)), 0, n - 1)
		var z1 := clampi(int(ceil((maxf(a.y, b.y) + reach + HALF) / cell)), 0, n - 1)
		var dir := ab.normalized()
		var va := vals[i] if has_vals else 0.0
		var vb := vals[i + 1] if has_vals else 0.0
		for zi in range(z0, z1 + 1):
			var pz := -HALF + (zi + 0.5) * cell
			var row := zi * n
			for xi in range(x0, x1 + 1):
				var px := -HALF + (xi + 0.5) * cell
				var t := clampf(((px - a.x) * ab.x + (pz - a.y) * ab.y) / l2, 0.0, 1.0)
				var qx := a.x + ab.x * t - px
				var qz := a.y + ab.y * t - pz
				var d := sqrt(qx * qx + qz * qz)
				var k := row + xi
				if d < dist[k]:
					dist[k] = d
					if has_vals:
						out_vals[k] = lerpf(va, vb, t)
					if has_flow:
						flow[k] = dir


## Reads a field at a point in the world (bilinear interpolation).
static func sample(field: PackedFloat32Array, n: int, cell: float, x: float, z: float) -> float:
	var fx := clampf((x + HALF) / cell - 0.5, 0.0, n - 1.001)
	var fz := clampf((z + HALF) / cell - 0.5, 0.0, n - 1.001)
	var ix := int(fx)
	var iz := int(fz)
	var tx := fx - ix
	var tz := fz - iz
	var a := lerpf(field[iz * n + ix], field[iz * n + ix + 1], tx)
	var b := lerpf(field[(iz + 1) * n + ix], field[(iz + 1) * n + ix + 1], tx)
	return lerpf(a, b, tz)


# --- Landscape shapes --------------------------------------------------------------

## Distance from the cabin rectangle (0 inside), for the clearing.
static func cabin_dist(x: float, z: float) -> float:
	var dx := maxf(maxf(-4.6 - x, x - 4.6), 0.0)
	var dz := maxf(maxf(-1.2 - z, z - 6.6), 0.0)
	return sqrt(dx * dx + dz * dz)


## How much one is "in the clearing" (1 near the cabin, 0 in the forest), irregular edge.
## Its size comes from the cabin (cabin_dist measures from the walls) plus room for
## the yard: _clear_r metres all around, more in front of the door.
func clearing(x: float, z: float) -> float:
	var d := cabin_dist(x, z)
	# the clearing stretches a little to the south (in front of the door) and toward the path
	var r := _clear_r + 3.0 * n2(x, z, 11.0) + 2.5 * clampf(z / 12.0, 0.0, 1.0)
	return 1.0 - smoothstep(r - 3.0, r + 2.5, d)


## "Base" height of the terrain, without stream, path and clearing.
func base_height(x: float, z: float) -> float:
	var trend := _trend.x * x + _trend.y * z
	var rolling := 3.2 * fbm(x, z, 70.0, 3) + 0.7 * fbm(x + 300.0, z, 18.0, 3) + 0.12 * fbm(x, z + 500.0, 4.0, 2)
	# hills at the edge of the world (the forest ends behind a ridge, not against a wall)
	var edge := maxf(absf(x), absf(z))
	var rim := smoothstep(78.0, 126.0, edge + 8.0 * n2(x, z, 23.0)) * (9.0 + 5.0 * n2(x, z, 40.0, 1))
	# a rise on the cold side, behind the cabin: the spruces grow there
	var dx := x - _hill.x
	var dz := z - _hill.y
	var hill := _hill.z * exp(-(dx * dx + dz * dz) / (2.0 * _hill_r * _hill_r))
	return trend + rolling + rim + hill


## 1 on the cold side of the world (north in the cabin forest), 0 on the other.
func cold_side(x: float, z: float) -> float:
	return smoothstep(-10.0, 40.0, x * _cold.x + z * _cold.y)


## How "spruce-like" a point is: high up, on the cold side, in patches.
func spruce_weight(x: float, z: float, h: float) -> float:
	var high := smoothstep(1.0, 6.0, h)
	var north := cold_side(x, z)
	var patch := smoothstep(-0.1, 0.45, n2(x, z, 34.0, 1))
	return clampf(0.75 * high * (0.5 + 0.5 * north) + 0.5 * patch * north, 0.0, 1.0)


# --- New worlds (seed != 0): shape and routes ------------------------------------------

## Tilt, hill, cold side and clearing from the seed. Returns the downhill direction.
func _shape_world(rng: RandomNumberGenerator) -> Vector2:
	var ang := rng.randf() * TAU
	var downhill := Vector2(cos(ang), sin(ang))
	_trend = -downhill * rng.randf_range(0.024, 0.04)
	# the cold side is uphill, give or take; the hill stands there, away from the cabin
	_cold = (-downhill).rotated(rng.randf_range(-0.6, 0.6))
	var hd := _cold.rotated(rng.randf_range(-0.9, 0.9)) * rng.randf_range(45.0, 85.0)
	_hill = Vector3(hd.x, hd.y, rng.randf_range(3.5, 8.0))
	_hill_r = rng.randf_range(24.0, 40.0)
	_clear_r = rng.randf_range(8.5, 11.5)
	return downhill


## Point on the border of the terrain (inset by `inset`) in the direction `dir`.
static func _edge_point(dir: Vector2, inset: float) -> Vector2:
	var m := maxf(absf(dir.x), absf(dir.y))
	return dir / maxf(m, 1e-4) * (HALF - inset)


const ROUTE_CELL := 4.0 ## grid used to find the routes (m)


## The stream: from the high edge to the low edge, the cheapest way for water
## (downhill, around rises), never closer than ~22 m to the cabin.
func _route_stream(rng: RandomNumberGenerator, downhill: Vector2) -> Array:
	var src := _edge_point((-downhill).rotated(rng.randf_range(-0.7, 0.7)), 2.0)
	var dst := _edge_point(downhill.rotated(rng.randf_range(-0.7, 0.7)), 2.0)
	var hts := _height_grid()
	var cost := func(a: Vector2, b: Vector2, ha: float, hb: float) -> float:
		var cd := cabin_dist(b.x, b.y)
		if cd < 22.0:
			return INF
		var len := a.distance_to(b)
		var c := len * (0.6 + 0.4 * (n2(b.x, b.y, 30.0, 1) * 0.5 + 0.5))
		c += maxf(hb - ha, 0.0) * 30.0 # water does not like to climb
		c += maxf(0.0, 36.0 - cd) * 3.0
		return c
	var pts := _route(src, dst, hts, cost)
	return _with_ends(pts, 8.0)


## The path: leaves the door, then the least steep way to an edge in front of the
## cabin; crossing the stream costs (one ford, where it is easiest).
func _route_path(rng: RandomNumberGenerator) -> Array:
	var start := [Vector2(2.5, 6.9), Vector2(2.9, 9.5), Vector2(3.6, 13.0)]
	var goal := _edge_point(Vector2(0.0, 1.0).rotated(rng.randf_range(-1.5, 1.5)), 2.0)
	var hts := _height_grid()
	# which route cells the water runs through (computed once)
	var n := int(HALF * 2.0 / ROUTE_CELL)
	var wet := PackedByteArray()
	wet.resize(n * n)
	for i in stream.size():
		var p := stream[i]
		var xi := int((p.x + HALF) / ROUTE_CELL)
		var zi := int((p.y + HALF) / ROUTE_CELL)
		if xi >= 0 and zi >= 0 and xi < n and zi < n:
			wet[zi * n + xi] = 1
	var cost := func(a: Vector2, b: Vector2, ha: float, hb: float) -> float:
		if cabin_dist(b.x, b.y) < 2.5:
			return INF
		var len := a.distance_to(b)
		var slope := absf(hb - ha) / maxf(len, 0.01)
		var c := len * (1.0 + 60.0 * slope * slope + 0.3 * (n2(b.x, b.y, 25.0) * 0.5 + 0.5))
		var xi := clampi(int((b.x + HALF) / ROUTE_CELL), 0, n - 1)
		var zi := clampi(int((b.y + HALF) / ROUTE_CELL), 0, n - 1)
		if wet[zi * n + xi] == 1:
			c += 25.0 # wading costs: one crossing, where it is easiest
		return c
	var pts := _route(start[2], goal, hts, cost)
	var out: Array = start.duplicate()
	for i in range(1, pts.size()):
		out.append(pts[i])
	return _with_ends(out, 4.0, false)


## Base heights on the route grid (with a flat yard around the cabin).
func _height_grid() -> PackedFloat32Array:
	var n := int(HALF * 2.0 / ROUTE_CELL)
	var g := PackedFloat32Array()
	g.resize(n * n)
	for zi in n:
		for xi in n:
			var x := -HALF + (xi + 0.5) * ROUTE_CELL
			var z := -HALF + (zi + 0.5) * ROUTE_CELL
			g[zi * n + xi] = base_height(x, z)
	return g


## Cheapest route on the grid from a to b (Dijkstra/A* with a binary heap, 8 neighbours).
## cost(a, b, height_a, height_b) -> float (INF = blocked). Returns world points,
## every second cell (the smoothing fills the rest).
func _route(a: Vector2, b: Vector2, hts: PackedFloat32Array, cost: Callable) -> Array:
	var n := int(HALF * 2.0 / ROUTE_CELL)
	var cell := func(p: Vector2) -> int:
		var xi := clampi(int((p.x + HALF) / ROUTE_CELL), 0, n - 1)
		var zi := clampi(int((p.y + HALF) / ROUTE_CELL), 0, n - 1)
		return zi * n + xi
	var center := func(k: int) -> Vector2:
		return Vector2(-HALF + (k % n + 0.5) * ROUTE_CELL, -HALF + (k / n + 0.5) * ROUTE_CELL)
	var start: int = cell.call(a)
	var goal: int = cell.call(b)
	var gpos: Vector2 = center.call(goal)
	var dist := PackedFloat32Array()
	dist.resize(n * n)
	dist.fill(INF)
	var prev := PackedInt32Array()
	prev.resize(n * n)
	prev.fill(-1)
	dist[start] = 0.0
	var heap: Array = [[0.0, start]]
	var nb := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
		Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]
	while not heap.is_empty():
		var top: Array = _heap_pop(heap)
		var k: int = top[1]
		if k == goal:
			break
		var pk: Vector2 = center.call(k)
		if float(top[0]) - pk.distance_to(gpos) * 0.6 > dist[k] + 1e-3:
			continue
		var kx := k % n
		var kz := k / n
		for d: Vector2i in nb:
			var x := kx + d.x
			var z := kz + d.y
			if x < 0 or z < 0 or x >= n or z >= n:
				continue
			var j := z * n + x
			var pj: Vector2 = center.call(j)
			var c: float = cost.call(pk, pj, hts[k], hts[j])
			if c == INF:
				continue
			var nd := dist[k] + c
			if nd < dist[j]:
				dist[j] = nd
				prev[j] = k
				_heap_push(heap, [nd + pj.distance_to(gpos) * 0.6, j])
	var cells: Array[int] = []
	var k := goal
	while k != -1:
		cells.push_front(k)
		if k == start:
			break
		k = prev[k]
	var out: Array = [a]
	for i in range(1, cells.size() - 1, 2):
		out.append(center.call(cells[i]))
	out.append(b)
	return out


## Extends the first (optional) and the last point of a route outward, beyond the
## edge of the terrain, so water and path do not stop at the border.
func _with_ends(pts: Array, beyond: float, both := true) -> Array:
	var out := pts.duplicate()
	var last: Vector2 = out[out.size() - 1]
	out.append(_edge_point(last.normalized(), -beyond))
	if both:
		var first: Vector2 = out[0]
		out.push_front(_edge_point(first.normalized(), -beyond))
	return out


static func _heap_push(h: Array, item: Array) -> void:
	h.append(item)
	var i := h.size() - 1
	while i > 0:
		var p := (i - 1) / 2
		if float(h[p][0]) <= float(item[0]):
			break
		h[i] = h[p]
		i = p
	h[i] = item


static func _heap_pop(h: Array) -> Array:
	var top: Array = h[0]
	var last: Array = h.pop_back()
	if h.is_empty():
		return top
	var i := 0
	var n := h.size()
	while true:
		var l := i * 2 + 1
		if l >= n:
			break
		var r := l + 1
		var c := r if r < n and float(h[r][0]) < float(h[l][0]) else l
		if float(h[c][0]) >= float(last[0]):
			break
		h[i] = h[c]
		i = c
	h[i] = last
	return top
