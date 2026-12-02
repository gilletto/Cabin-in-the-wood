extends RefCounted
## Surface Nets: turns the wood's SDF grid into triangles.
##
## Every cell crossed by the surface gets one vertex: the average of the
## points where the surface cuts its edges. Every grid edge where the sign
## changes becomes a quad joining the four cells around it.
##
## Two outputs:
## - indexed mesh [vertices, normals, indices] for rendering: each vertex is
##   shared by neighbouring triangles (about 6 times fewer vertices to process);
## - "loose" triangles [positions] for collisions.
## With `stride` = 2 it reads every other cell: a coarser surface, used for the
## shavings' collisions (about a quarter of the triangles).
##
## It touches nothing outside itself, so it can be called in parallel from
## several threads. It is the part to port to C++ if more speed is ever needed.


## Builds the chunk with corner (cx, cy, cz) and side cs, in cells of the
## grid read with step `stride`. Returns [] if there is no surface there.
@warning_ignore("integer_division")
static func build_chunk(sdf: PackedFloat32Array, nx: int, ny: int, nz: int,
		cx: int, cy: int, cz: int, cs: int, voxel: float, origin: Vector3,
		stride: int = 1, soup: bool = false) -> Array:
	var mx := (nx - 1) / stride + 1
	var my := (ny - 1) / stride + 1
	var mz := (nz - 1) / stride + 1
	var ex := mini(cx + cs, mx - 1)
	var ey := mini(cy + cs, my - 1)
	var ez := mini(cz + cs, mz - 1)
	if cx >= ex or cy >= ey or cz >= ez:
		return []
	# The vertices of the cells just before the chunk are needed too:
	# the quads on the lower border use them.
	var bx := maxi(cx - 1, 0)
	var by := maxi(cy - 1, 0)
	var bz := maxi(cz - 1, 0)
	var w := ex - bx
	var wh := w * (ey - by)
	var vmap := PackedInt32Array()
	vmap.resize(wh * (ez - bz))
	vmap.fill(-1)
	var cell_pos := PackedVector3Array()
	var cell_nrm := PackedVector3Array()
	var sx := stride
	var sy := nx * stride
	var sz := nx * ny * stride
	var step := voxel * stride

	# Step 1: one vertex per cell crossed by the surface.
	for z in range(bz, ez):
		for y in range(by, ey):
			var row := sy * y + sz * z
			var lrow := (y - by) * w + (z - bz) * wh - bx
			for x in range(bx, ex):
				var i := row + x * sx
				var v0 := sdf[i]
				var v1 := sdf[i + sx]
				var v2 := sdf[i + sy]
				var v3 := sdf[i + sy + sx]
				var v4 := sdf[i + sz]
				var v5 := sdf[i + sz + sx]
				var v6 := sdf[i + sz + sy]
				var v7 := sdf[i + sz + sy + sx]
				var s0 := v0 < 0.0
				if (s0 == (v1 < 0.0) and s0 == (v2 < 0.0) and s0 == (v3 < 0.0) and s0 == (v4 < 0.0)
						and s0 == (v5 < 0.0) and s0 == (v6 < 0.0) and s0 == (v7 < 0.0)):
					continue
				var s1 := v1 < 0.0
				var s2 := v2 < 0.0
				var s3 := v3 < 0.0
				var s4 := v4 < 0.0
				var s5 := v5 < 0.0
				var s6 := v6 < 0.0
				var s7 := v7 < 0.0
				var px := 0.0
				var py := 0.0
				var pz := 0.0
				var cnt := 0
				# edges along X
				if s0 != s1:
					px += v0 / (v0 - v1)
					cnt += 1
				if s2 != s3:
					px += v2 / (v2 - v3)
					py += 1.0
					cnt += 1
				if s4 != s5:
					px += v4 / (v4 - v5)
					pz += 1.0
					cnt += 1
				if s6 != s7:
					px += v6 / (v6 - v7)
					py += 1.0
					pz += 1.0
					cnt += 1
				# edges along Y
				if s0 != s2:
					py += v0 / (v0 - v2)
					cnt += 1
				if s1 != s3:
					px += 1.0
					py += v1 / (v1 - v3)
					cnt += 1
				if s4 != s6:
					py += v4 / (v4 - v6)
					pz += 1.0
					cnt += 1
				if s5 != s7:
					px += 1.0
					py += v5 / (v5 - v7)
					pz += 1.0
					cnt += 1
				# edges along Z
				if s0 != s4:
					pz += v0 / (v0 - v4)
					cnt += 1
				if s1 != s5:
					px += 1.0
					pz += v1 / (v1 - v5)
					cnt += 1
				if s2 != s6:
					py += 1.0
					pz += v2 / (v2 - v6)
					cnt += 1
				if s3 != s7:
					px += 1.0
					py += 1.0
					pz += v3 / (v3 - v7)
					cnt += 1
				var inv := 1.0 / cnt
				vmap[lrow + x] = cell_pos.size()
				cell_pos.append(origin + Vector3(x + px * inv, y + py * inv, z + pz * inv) * step)
				if not soup:
					# normal = direction in which the distance grows (outwards)
					cell_nrm.append(Vector3(
							(v1 - v0) + (v3 - v2) + (v5 - v4) + (v7 - v6),
							(v2 - v0) + (v3 - v1) + (v6 - v4) + (v7 - v5),
							(v4 - v0) + (v5 - v1) + (v6 - v2) + (v7 - v3)).normalized())
	if cell_pos.is_empty():
		return []

	# Step 2: one quad per edge with a sign change.
	var idx := PackedInt32Array()
	for z in range(cz, ez):
		for y in range(cy, ey):
			var row := sy * y + sz * z
			var lrow := (y - by) * w + (z - bz) * wh - bx
			for x in range(cx, ex):
				var i := row + x * sx
				var inside := sdf[i] < 0.0
				var l := lrow + x
				# edge along X: cells (x,y,z) (x,y-1,z) (x,y-1,z-1) (x,y,z-1)
				if y > by and z > bz and inside != (sdf[i + sx] < 0.0):
					_quad(idx, vmap[l], vmap[l - w], vmap[l - w - wh], vmap[l - wh], inside)
				# edge along Y: cells (x,y,z) (x,y,z-1) (x-1,y,z-1) (x-1,y,z)
				if x > bx and z > bz and inside != (sdf[i + sy] < 0.0):
					_quad(idx, vmap[l], vmap[l - wh], vmap[l - 1 - wh], vmap[l - 1], inside)
				# edge along Z: cells (x,y,z) (x-1,y,z) (x-1,y-1,z) (x,y-1,z)
				if x > bx and y > by and inside != (sdf[i + sz] < 0.0):
					_quad(idx, vmap[l], vmap[l - 1], vmap[l - 1 - w], vmap[l - w], inside)
	if idx.is_empty():
		return []
	if soup:
		# for collisions: discard squashed triangles (almost zero area),
		# which the Jolt physics rejects
		var faces := PackedVector3Array()
		var min_area2 := pow(0.2 * step * step, 2.0) # minimum area: 10% of a cell face
		for k in range(0, idx.size(), 3):
			var a := cell_pos[idx[k]]
			var b := cell_pos[idx[k + 1]]
			var c := cell_pos[idx[k + 2]]
			if (b - a).cross(c - a).length_squared() > min_area2:
				faces.append(a)
				faces.append(b)
				faces.append(c)
		# few triangles (crumbs, thin sheets): not worth a collision shape, and
		# Jolt would reject shapes made only of tiny triangles
		if faces.size() < 24:
			return []
		return [faces]
	return [cell_pos, cell_nrm, idx]


# Adds two triangles. Godot treats as "front" the faces whose vertices are
# clockwise seen from outside: if the wood is on the side of the edge's start
# vertex, the order must be flipped.
static func _quad(idx: PackedInt32Array, a: int, b: int, c: int, d: int, flip: bool) -> void:
	if flip:
		var t := b
		b = d
		d = t
	idx.append(a)
	idx.append(b)
	idx.append(c)
	idx.append(a)
	idx.append(c)
	idx.append(d)
