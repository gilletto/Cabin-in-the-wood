extends RefCounted
## Guide shapes, described as distance fields (negative = inside the shape).
## Spoon (bowl towards the split face, back towards the bark),
## egg and bunny, designed for the half-log on the bench.
##
## With protection on, a tool removes only the part of the cut outside
## the shape: wood = max(wood, min(-cut, shape)).


static func smin(a: float, b: float, k: float) -> float:
	var h := clampf(0.5 + 0.5 * (b - a) / k, 0.0, 1.0)
	return lerpf(b, a, h) - k * h * (1.0 - h)


## Distance (metres, approximate) from the spoon, in the piece's local coordinates.
static func spoon(p: Vector3) -> float:
	# bowl: half an ellipsoid with a flat rim on top...
	var q := (p - Vector3(0.052, 0.017, 0.0)) / Vector3(0.038, 0.02, 0.025)
	var bowl := maxf((q.length() - 1.0) * 0.02, p.y - 0.017)
	# ...hollowed out inside
	var qc := (p - Vector3(0.052, 0.024, 0.0)) / Vector3(0.032, 0.02, 0.0205)
	bowl = maxf(bowl, -(qc.length() - 1.0) * 0.018)
	# handle: oval section that thins towards the tip
	var a := Vector3(0.018, 0.012, 0.0)
	var ba := Vector3(-0.12, 0.005, 0.0)
	var h := clampf((p - a).dot(ba) / ba.dot(ba), 0.0, 1.0)
	var d := p - (a + ba * h)
	d.y *= 1.7
	var handle := (d.length() - lerpf(0.0085, 0.0062, h)) * 0.8
	return smin(bowl, handle, 0.008)


## Available shapes (M key). The raw piece is a half-log, long along x
## (220 mm), high along y (57 mm, split face on top) and wide along z (129 mm).
const NAMES := ["spoon", "egg", "bunny"]
enum { SPOON, EGG, BUNNY }


## Distance from the chosen shape (metres, negative inside), piece local coordinates.
static func dist(shape: int, p: Vector3) -> float:
	match shape:
		EGG:
			return egg(p)
		BUNNY:
			return bunny(p)
	return spoon(p)


## Box that contains the shape (no margins).
static func bounds(shape: int) -> AABB:
	match shape:
		EGG:
			return AABB(Vector3(-0.031, -0.021, -0.021), Vector3(0.062, 0.042, 0.042))
		BUNNY:
			return AABB(Vector3(-0.041, -0.024, -0.022), Vector3(0.097, 0.048, 0.044))
	return AABB(Vector3(-0.115, -0.012, -0.032), Vector3(0.211, 0.038, 0.064))


# Ellipsoid (approximate distance, good near the surface).
static func _ellipsoid(p: Vector3, c: Vector3, r: Vector3) -> float:
	var q := (p - c) / r
	return (q.length() - 1.0) * minf(r.x, minf(r.y, r.z))


static func _capsule(p: Vector3, a: Vector3, b: Vector3, r: float) -> float:
	var ba := b - a
	var h := clampf((p - a).dot(ba) / ba.dot(ba), 0.0, 1.0)
	return (p - (a + ba * h)).length() - r


## Egg lying along the piece: 60 mm, diameter 40 mm, wider towards +x.
static func egg(p: Vector3) -> float:
	var q := p - Vector3(0.0, -0.0005, 0.0)
	var t := clampf(q.x / 0.03, -1.0, 1.0)
	# the section radius grows towards the wide end (+x)
	var s := 1.0 + 0.11 * t
	var e := Vector3(q.x / 0.03, q.y / (0.0195 * s), q.z / (0.0195 * s))
	return (e.length() - 1.0) * 0.0185


## Sitting bunny, 85 mm tall along the piece (+x = up, +y = the muzzle,
## which faces the split face). It is worked with the piece standing.
static func bunny(p: Vector3) -> float:
	# pear-shaped body and head
	var body := _ellipsoid(p, Vector3(-0.017, -0.003, 0.0), Vector3(0.023, 0.019, 0.0185))
	var head := _ellipsoid(p, Vector3(0.015, 0.004, 0.0), Vector3(0.0135, 0.0135, 0.0125))
	var d := smin(body, head, 0.006)
	# ears: long, a bit flattened and opened in a V
	for side: float in [-1.0, 1.0]:
		var a := Vector3(0.024, 0.001, side * 0.005)
		var b := Vector3(0.047, -0.003, side * 0.0105)
		var q := p
		q.y = a.y + (p.y - a.y) * 1.6 # thinner along the muzzle direction
		var ear := _capsule(q, a, b, 0.0048) / 1.3
		d = smin(d, ear, 0.003)
		# front paws and big hind foot, barely hinted
		d = smin(d, _ellipsoid(p, Vector3(-0.034, 0.013, side * 0.008), Vector3(0.0065, 0.0075, 0.0055)), 0.004)
		d = smin(d, _ellipsoid(p, Vector3(-0.033, -0.004, side * 0.0135), Vector3(0.0075, 0.012, 0.0055)), 0.004)
	# pompom tail
	d = smin(d, _ellipsoid(p, Vector3(-0.028, -0.0175, 0.0), Vector3(0.0055, 0.005, 0.0055)), 0.003)
	# flat base, so it stands up
	return maxf(d, -(p.x + 0.04))


## Shape field on the piece's grid, in voxels and clamped to ±band.
## Meant to run on a separate thread.
static func build_grid(nx: int, ny: int, nz: int, origin: Vector3, voxel: float, band: float, shape := SPOON) -> PackedFloat32Array:
	var g := PackedFloat32Array()
	g.resize(nx * ny * nz)
	g.fill(band)
	var inv := 1.0 / voxel
	# outside this box the shape is absent: the computation is skipped
	var bb := bounds(shape)
	var lo := bb.position - Vector3.ONE * band * voxel
	var hi := bb.end + Vector3.ONE * band * voxel
	for z in nz:
		var pz := origin.z + z * voxel
		if pz < lo.z or pz > hi.z:
			continue
		for y in ny:
			var py := origin.y + y * voxel
			if py < lo.y or py > hi.y:
				continue
			var row := nx * (y + ny * z)
			for x in nx:
				var px := origin.x + x * voxel
				if px < lo.x or px > hi.x:
					continue
				g[row + x] = clampf(dist(shape, Vector3(px, py, pz)) * inv, -band, band)
	return g
