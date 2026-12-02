extends RefCounted
## The layout of the forest around the cabin, in one place: used by the
## terrain generator (tools/forest/generate_forest.gd) and by the placement of
## trees, rocks and plants (forest_scatter.gd), so path, stream and clearing
## always coincide.
##
## Orientation: +x east, +z south. The cabin occupies x -4..4, z -0.6..6 (door on the south
## at x 2.05..2.95). The terrain slopes gently from north-west to south-east: the stream
## comes from the north-west, passes about thirty metres south of the cabin and leaves
## to the south-east. The path leaves the door, goes down to the stream (ford with stepping stones)
## and continues south-east into the forest. Everything is deterministic (same seeds).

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

var path: PackedVector2Array ## smoothed path, one point every ~0.5 m
var stream: PackedVector2Array ## smoothed stream
var stream_len: PackedFloat32Array ## distance along the stream for each point
var _noise: FastNoiseLite
var _noise2: FastNoiseLite


func _init() -> void:
	_noise = FastNoiseLite.new()
	_noise.seed = SEED
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 1.0
	_noise2 = FastNoiseLite.new()
	_noise2.seed = SEED + 7
	_noise2.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise2.frequency = 1.0
	path = _smooth(PATH_POINTS, 0.5, 0.6, 31.0)
	stream = _smooth(STREAM_POINTS, 1.0, 1.6, 57.0)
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
func clearing(x: float, z: float) -> float:
	var d := cabin_dist(x, z)
	# the clearing stretches a little to the south (in front of the door) and toward the path
	var r := 9.5 + 3.0 * n2(x, z, 11.0) + 2.5 * clampf(z / 12.0, 0.0, 1.0)
	return 1.0 - smoothstep(r - 3.0, r + 2.5, d)


## "Base" height of the terrain, without stream, path and clearing.
func base_height(x: float, z: float) -> float:
	var trend := -0.032 * x - 0.03 * z
	var rolling := 3.2 * fbm(x, z, 70.0, 3) + 0.7 * fbm(x + 300.0, z, 18.0, 3) + 0.12 * fbm(x, z + 500.0, 4.0, 2)
	# hills at the edge of the world (the forest ends behind a ridge, not against a wall)
	var edge := maxf(absf(x), absf(z))
	var rim := smoothstep(78.0, 126.0, edge + 8.0 * n2(x, z, 23.0)) * (9.0 + 5.0 * n2(x, z, 40.0, 1))
	# a rise to the north-west, behind the cabin: the spruces grow there
	var hill := 6.0 * exp(-((x + 45.0) * (x + 45.0) + (z + 55.0) * (z + 55.0)) / (2.0 * 32.0 * 32.0))
	return trend + rolling + rim + hill


## How "spruce-like" a point is: high up, to the north, in patches.
func spruce_weight(x: float, z: float, h: float) -> float:
	var high := smoothstep(1.0, 6.0, h)
	var north := smoothstep(10.0, -40.0, z)
	var patch := smoothstep(-0.1, 0.45, n2(x, z, 34.0, 1))
	return clampf(0.75 * high * (0.5 + 0.5 * north) + 0.5 * patch * north, 0.0, 1.0)
