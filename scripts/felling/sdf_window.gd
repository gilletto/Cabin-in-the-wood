extends RefCounted
## A box of SDF wood along a stretch of trunk (docs/design/destructible_trees.md, sections 5-7).
##
## Two uses:
##  - a VIEW of the felling band of a standing tree (felling_tree.gd): grid frame = tree frame;
##  - a WINDOW cut on a felled trunk (tree_piece.gd, bucking): a grid aligned with the trunk at the
##    kerf (local Y = the chain's tangent T, local X = the direction the V is cut from), filled from
##    the skeleton's tube, carved by the axe into a V, then split in two when little wood holds.
##
## Grid layout as the band's: index x + y·nx + z·nx·ny, value = signed distance in metres (< 0 =
## wood), voxel (x, y, z) at local position origin + (x, y, z)·voxel. Local metres map to the tree
## frame (real metres) by xf. Meshes come out already in the tree frame, with the tube's bark
## coordinates (UV, UV2, TANGENT, COLOR: see felling_wood.gdshaderinc), so a window looks exactly
## like the tube it replaces.
## Every function here may run in a worker thread: no scene access, the skeleton is read only.

const SN := preload("res://scripts/wood/surface_nets.gd")
const CHUNK := 16

var xf := Transform3D.IDENTITY ## local (metres) -> tree frame (metres)
var nx := 0
var ny := 0
var nz := 0
var voxel := 0.012
var origin := Vector3.ZERO ## local position of voxel (0, 0, 0)
var grid := PackedFloat32Array()
var skel: RefCounted = null
var scale := 1.0
## per column (x + z·nx): local y where the wood tore (-1e9 = not torn): the torn flag while meshing
var torn := PackedFloat32Array()

# --- bucking ---------------------------------------------------------------------------
var band := false ## the felling band kept on the butt of a felled trunk (not cut again)
var sealed := false ## the cut is finished: this is the end of a piece
var s_k := 0.0 ## kerf centre on the main chain (model units)
var radius := 0.2 ## mean radius of the trunk at the kerf (m)
var half_len := 0.3 ## the window's half length along the trunk (m)
var half_xz := 0.3
var phi := deg_to_rad(30.0) ## half angle of the V
var depth := Vector2.ZERO ## how deep each face of the V has gone, from the top of the log (m): x = face A (-T side), y = face B
var hits := 0
var held_frac := 1.0
## main thread only: the meshes of this window (chunk -> MeshInstance3D) and their parent
var chunk_nodes := {}
var node: Node3D = null


## A view of an existing grid in the tree frame (the standing tree's band).
static func view(g: PackedFloat32Array, dims: Vector3i, org: Vector3, vox: float, sk: RefCounted, sc: float) -> RefCounted:
	var w := new()
	w.grid = g
	w.nx = dims.x
	w.ny = dims.y
	w.nz = dims.z
	w.origin = org
	w.voxel = vox
	w.skel = sk
	w.scale = sc
	return w


## A bucking window at s (model units) of the main chain, the V cut from `down` (tree frame).
## Only sizes and frame: fill() builds the grid (worker).
func setup_buck(sk: RefCounted, sc: float, s: float, down_tree: Vector3, phi_deg: float) -> void:
	skel = sk
	scale = sc
	s_k = s
	phi = deg_to_rad(phi_deg)
	var fr: Array = skel.frame(s_k)
	var c: Vector3 = (fr[0] as Vector3) * scale
	var t: Vector3 = fr[1]
	var rsum := 0.0
	var rmax := 0.0
	for k in 32:
		var r: float = skel.poly_radius(s_k, TAU * k / 32.0) * scale
		rsum += r
		rmax = maxf(rmax, r)
	radius = rsum / 32.0
	# thin stretches get finer voxels (about 12 across the diameter at least)
	voxel = clampf(radius * 2.0 / 12.0, 0.006, 0.012)
	var x := (down_tree - t * down_tree.dot(t)).normalized()
	if x.length() < 0.5:
		x = (fr[2] as Vector3)
	var z := x.cross(t).normalized()
	xf = Transform3D(Basis(x, t, z), c)
	# along the trunk: the V's mouth (its faces meet near the bottom) plus a margin for the
	# bites' cheeks and the tear
	half_len = 1.9 * rmax * tan(phi) + 0.05 + voxel * 2.0
	# across: the trunk plus how far its pith wanders from the window's axis in that stretch
	var drift := 0.0
	var inv := xf.affine_inverse()
	for k in 9:
		var sk2 := s_k + (k / 4.0 - 1.0) * half_len / scale
		var cl: Vector3 = inv * ((skel.frame(sk2)[0] as Vector3) * scale)
		drift = maxf(drift, Vector2(cl.x, cl.z).length())
	half_xz = rmax * 1.04 + drift + 0.02 + voxel * 2.0
	nx = int(ceil(half_xz * 2.0 / voxel)) + 1
	nz = nx
	ny = int(ceil(half_len * 2.0 / voxel)) + 1
	origin = Vector3(-half_xz, -half_len, -half_xz)


## The intact tube in the window (worker): per row the skeleton's frame at that s and the tube's
## radius by angle (the exact ring polygons), as the band's grid (felling_tree.gd _make_grid).
func fill() -> void:
	const ANG := 128
	var g := PackedFloat32Array()
	g.resize(nx * ny * nz)
	var inv_s := 1.0 / scale
	var bx := xf.basis.x * voxel
	var bz := xf.basis.z * voxel
	var k_ang := ANG / TAU
	var s0: float = skel.rs[0]
	var s1: float = skel.length
	for y in ny:
		var ly := origin.y + y * voxel
		var sy := s_k + ly * inv_s
		if sy < s0 or sy > s1:
			for z in nz:
				var k0 := (z * ny + y) * nx
				for x in nx:
					g[k0 + x] = voxel * 2.0
			continue
		var fr: Array = skel.frame(sy)
		var c: Vector3 = (fr[0] as Vector3) * scale
		var n: Vector3 = fr[2]
		var b: Vector3 = fr[3]
		var tab := PackedFloat32Array()
		tab.resize(ANG + 1)
		for a in ANG + 1:
			tab[a] = skel.poly_radius(sy, TAU * a / ANG - PI) * scale
		var p0: Vector3 = xf * Vector3(origin.x, ly, origin.z) - c
		for z in nz:
			var pz := p0 + bz * z
			var k := (z * ny + y) * nx
			for x in nx:
				var d := pz + bx * x
				var qx := d.dot(n)
				var qz := d.dot(b)
				var fa := (atan2(qz, qx) + PI) * k_ang
				var ia := mini(int(fa), ANG - 1)
				g[k + x] = sqrt(qx * qx + qz * qz) - lerpf(tab[ia], tab[ia + 1], fa - ia)
	grid = g


# --- Sampling ------------------------------------------------------------------------------

## Trilinear sample of grid g at a local point (outside: +1, far).
func sample(g: PackedFloat32Array, p: Vector3) -> float:
	var f := (p - origin) / voxel
	if f.x < 0.0 or f.y < 0.0 or f.z < 0.0 or f.x >= nx - 1 or f.y >= ny - 1 or f.z >= nz - 1:
		return 1.0
	var ix := int(f.x)
	var iy := int(f.y)
	var iz := int(f.z)
	var tx := f.x - ix
	var ty := f.y - iy
	var tz := f.z - iz
	var sy := nx
	var sz := nx * ny
	var i := ix + iy * sy + iz * sz
	var c00 := lerpf(g[i], g[i + 1], tx)
	var c10 := lerpf(g[i + sy], g[i + sy + 1], tx)
	var c01 := lerpf(g[i + sz], g[i + sz + 1], tx)
	var c11 := lerpf(g[i + sy + sz], g[i + sy + sz + 1], tx)
	return lerpf(lerpf(c00, c10, ty), lerpf(c01, c11, ty), tz)


## True if the local point is inside the grid box (shrunk by `margin` metres).
func contains_local(p: Vector3, margin := 0.0) -> bool:
	var lo := origin + Vector3.ONE * margin
	var hi := origin + Vector3(nx - 1, ny - 1, nz - 1) * voxel - Vector3.ONE * margin
	return p.x >= lo.x and p.y >= lo.y and p.z >= lo.z and p.x <= hi.x and p.y <= hi.y and p.z <= hi.z


# --- The blade -------------------------------------------------------------------------------

## Removes one bite from grid g. The blade frame b (tree frame): "p" where the edge enters the
## wood, "t" the way it travels, "e" along the edge, "n" towards the side the chip flies off,
## "depth" how far it goes, "beta" the chip's cheek angle, "half_w" half the edge, "edge_r" the
## edge's curvature radius, "nseed" a seed for the faces' roughness.
## The chip is the prism between the blade face and the cheek: the blade face is smooth but not
## flat (a slight wave; the curved edge leaves a scallop), the cheek, split along the fibres, is
## rough. Returns the box of touched voxels (size zero if nothing changed).
func carve(g: PackedFloat32Array, b: Dictionary) -> AABB:
	var inv := xf.affine_inverse()
	var t: Vector3 = (inv.basis * (b["t"] as Vector3)).normalized()
	var e: Vector3 = (inv.basis * (b["e"] as Vector3)).normalized()
	var n: Vector3 = (inv.basis * (b["n"] as Vector3)).normalized()
	var p0: Vector3 = inv * (b["p"] as Vector3)
	var dep := float(b["depth"])
	var beta := float(b["beta"])
	var half_w := float(b["half_w"])
	var edge_r := float(b.get("edge_r", 0.15))
	var nseed := float(b.get("nseed", 0.0))
	var cb := cos(beta)
	var sb := sin(beta)
	# the start point slightly outside the wood, so the blade really "enters"
	var start := p0 - t * 0.01
	var dmax := dep + 0.01
	var mouth := dmax * tan(beta) + 0.01
	var corners: Array[Vector3] = []
	for a: float in [0.0, dmax]:
		for bb: float in [-half_w, half_w]:
			for c: float in [0.0, mouth]:
				corners.append(start + t * a + e * bb + n * c)
	var lo := corners[0]
	var hi := corners[0]
	for c in corners:
		lo = lo.min(c)
		hi = hi.max(c)
	var i0 := ((lo - origin) / voxel).floor() - Vector3.ONE
	var i1 := ((hi - origin) / voxel).ceil() + Vector3.ONE
	var x0 := clampi(int(i0.x), 0, nx - 1)
	var y0 := clampi(int(i0.y), 0, ny - 1)
	var z0 := clampi(int(i0.z), 0, nz - 1)
	var x1 := clampi(int(i1.x), 0, nx - 1)
	var y1 := clampi(int(i1.y), 0, ny - 1)
	var z1 := clampi(int(i1.z), 0, nz - 1)
	if x1 <= x0 or y1 <= y0 or z1 <= z0:
		return AABB()
	var touched := false
	for z in range(z0, z1 + 1):
		for y in range(y0, y1 + 1):
			var row := y * nx + z * nx * ny
			for x in range(x0, x1 + 1):
				var q := origin + Vector3(x, y, z) * voxel - start
				var u := q.dot(t) # depth along the blade
				var v := q.dot(n) # from the blade face towards the chip side
				var we := absf(q.dot(e)) - half_w - 0.01
				var pw := q + Vector3(nseed, nseed * 0.37, nseed * 0.71)
				var qe := q.dot(e)
				var face := -v + qe * qe / (2.0 * edge_r) + (vnoise3(pw * 70.0) - 0.5) * 0.0016
				var cheek := v * cb + (u - dmax) * sb + (vnoise3(Vector3(pw.x * 120.0, pw.y * 12.0, pw.z * 120.0)) - 0.5) * 0.007
				var chip := maxf(maxf(face, u - dmax), maxf(cheek, we))
				var k := row + x
				var nd := maxf(g[k], -chip)
				if nd != g[k]:
					g[k] = nd
					touched = true
	if not touched:
		return AABB()
	return AABB(Vector3(x0, y0, z0), Vector3(x1 - x0, y1 - y0, z1 - z0))


## Bucking: local direction a face's blade travels (sigma +1: face A on the -T side, going down it
## moves towards the kerf; -1: face B) and the normal towards the inside of the V.
func face_t(sigma: float) -> Vector3:
	return Vector3(cos(phi), sigma * sin(phi), 0.0)


func face_n(sigma: float) -> Vector3:
	return Vector3(-sin(phi), sigma * cos(phi), 0.0)


## Local point where the two faces of the V meet (near the bottom of the log).
func apex_local() -> Vector3:
	return Vector3(radius * 0.9, 0.0, 0.0)


## Where the blade of face sigma enters the wood now (local), or null if that face is done:
## along the face's plane, on the log's centre line, the first wood from above.
func face_entry(g: PackedFloat32Array, sigma: float) -> Variant:
	var t := face_t(sigma)
	var len0 := (1.9 * radius + 0.06) / cos(phi)
	var start := apex_local() - t * len0
	var step := voxel * 0.5
	var d := 0.0
	while d < len0 + 0.01:
		var p := start + t * d
		if sample(g, p) < 0.0:
			return p
		d += step
	return null


## The V's core: the wood between the two faces, above where both have gone, splits off.
## (Each bite only cuts along its face; the wedge between them pops out when both faces are
## deep enough, as the chips of a real V-notch do.) Returns the touched box.
func pop_core(g: PackedFloat32Array, nseed: float) -> AABB:
	var d_pop := minf(depth.x, depth.y) + absf(depth.x - depth.y) * 0.25
	if d_pop <= 0.0:
		return AABB()
	var ax := apex_local().x
	var tp := tan(phi)
	var x_top := -radius - voxel * 2.0
	var x0 := clampi(int(floor((x_top - origin.x) / voxel)), 0, nx - 1)
	var x1 := clampi(int(ceil((-radius + d_pop + voxel * 2.0 - origin.x) / voxel)), 0, nx - 1)
	var y_half := (ax - x_top) * tp + voxel * 2.0
	var y0 := clampi(int(floor((-y_half - origin.y) / voxel)), 0, ny - 1)
	var y1 := clampi(int(ceil((y_half - origin.y) / voxel)), 0, ny - 1)
	var touched := false
	for z in nz:
		var lz := origin.z + z * voxel
		for y in range(y0, y1 + 1):
			var ly := origin.y + y * voxel
			var row := y * nx + z * nx * ny
			for x in range(x0, x1 + 1):
				var lx := origin.x + x * voxel
				# inside the V: |y| <= (apex - x)·tan(phi); above the split line: x <= top + d_pop
				var vin := absf(ly) - (ax - lx) * tp
				var rough := (vnoise3(Vector3(lx * 60.0 + nseed, ly * 25.0, lz * 60.0)) - 0.5) * 0.008
				var below := lx - (-radius + d_pop) + rough
				var sdf := maxf(vin, below)
				var k := row + x
				var nd := maxf(g[k], -sdf)
				if nd != g[k]:
					g[k] = nd
					touched = true
	if not touched:
		return AABB()
	return AABB(Vector3(x0, y0, 0), Vector3(x1 - x0, y1 - y0, nz - 1))


## Fibres along the window (local Y) inside the trunk: the fraction with no gap anywhere.
func analyze_axial(g: PackedFloat32Array) -> float:
	var r_in := (radius - 0.01) * 0.92
	var total := 0
	var held := 0
	for z in range(0, nz, 2):
		var lz := origin.z + z * voxel
		for x in range(0, nx, 2):
			var lx := origin.x + x * voxel
			if lx * lx + lz * lz > r_in * r_in:
				continue
			total += 1
			var cut := false
			var k := x + z * nx * ny
			for y in ny:
				if g[k + y * nx] > 0.0:
					cut = true
					break
			if not cut:
				held += 1
	return float(held) / maxf(total, 1.0)


## Splits the window's wood in two (worker): side A (local y below the kerf, the piece towards
## the butt) and side B. Fibres already cut part along their gap; the few still whole tear,
## jagged, with slabs along the growth rings. Wood left without a hold on its own side falls
## off as chips. Returns [grid A, grid B, torn per column, loose points (tree frame)].
func split_halves(g: PackedFloat32Array, seed_i: int) -> Array:
	var ga := g.duplicate()
	var gb := g.duplicate()
	var tor := PackedFloat32Array()
	tor.resize(nx * nz)
	tor.fill(-1e9)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_i
	var lim := 2.0 * voxel
	for z in nz:
		for x in nx:
			var lo := -1
			var hi := -1
			var best := 1e9
			var any_wood := false
			var y := 0
			# gaps along the fibre: the one nearest the kerf decides where it parts
			while y < ny:
				var k := x + y * nx + z * nx * ny
				if g[k] < 0.0:
					any_wood = true
					y += 1
					continue
				var y_start := y
				while y < ny and g[x + y * nx + z * nx * ny] >= 0.0:
					y += 1
				var y_end := y - 1
				if y_start == 0 or y_end == ny - 1:
					continue # open to the window's ends: outside the trunk, not a cut
				var mid := (y_start + y_end) * 0.5
				var dist := absf(origin.y + mid * voxel)
				if dist < best:
					best = dist
					lo = y_start
					hi = y_end
			if not any_wood:
				continue
			var h: float
			if lo >= 0:
				h = origin.y + (lo + hi) * 0.5 * voxel
			else:
				# a whole fibre tears: near the kerf, with slabs along the rings sticking out
				var lx := origin.x + x * voxel
				var lz := origin.z + z * voxel
				var r := sqrt(lx * lx + lz * lz)
				var tang := atan2(lz, lx) * r
				var key := hash(Vector3i(floori(r / 0.012), floori(tang / 0.05), seed_i))
				h = 0.0
				if float(key & 1023) / 1023.0 < 0.35:
					var length := 0.02 + 0.07 * float((key >> 10) & 1023) / 1023.0
					var dd := absf(fposmod(tang / 0.05, 1.0) - 0.5) * 2.0
					var taper := pow(maxf(0.0, 1.0 - dd), 1.5)
					h += length * taper * (1.0 if (key >> 20) & 1 == 0 else -1.0)
				h += rng.randf_range(-0.004, 0.004)
				tor[x + z * nx] = h
			for yy in ny:
				var k := x + yy * nx + z * nx * ny
				var py := origin.y + yy * voxel
				ga[k] = maxf(ga[k], clampf(py - h, -lim, lim))
				gb[k] = maxf(gb[k], clampf(h - py, -lim, lim))
	var loose := keep_connected(ga, false)
	loose.append_array(keep_connected(gb, true))
	var loose_tree := PackedVector3Array()
	for p in loose:
		loose_tree.append(xf * p)
	return [ga, gb, tor, loose_tree]


## Drops the rows (along local Y) with no wood, keeping 2 rows of air beyond it: a half after
## the split keeps only its side (about half the memory). Main or worker thread, before meshing.
func crop_y() -> void:
	var lo := ny
	var hi := -1
	var layer := nx * ny
	for y in ny:
		var any := false
		for z in nz:
			var k := y * nx + z * layer
			for x in nx:
				if grid[k + x] < 0.0:
					any = true
					break
			if any:
				break
		if any:
			lo = mini(lo, y)
			hi = maxi(hi, y)
	if hi < 0:
		return
	lo = maxi(lo - 2, 0)
	hi = mini(hi + 2, ny - 1)
	if lo == 0 and hi == ny - 1:
		return
	var n2 := hi - lo + 1
	var g := PackedFloat32Array()
	g.resize(nx * n2 * nz)
	for z in nz:
		for y in n2:
			var src := (y + lo) * nx + z * layer
			var dst := y * nx + z * nx * n2
			for x in nx:
				g[dst + x] = grid[src + x]
	grid = g
	origin.y += lo * voxel
	ny = n2


## Keeps only the wood connected to the bottom layer (from_top false) or the top layer of the
## grid, 6-neighbours; the rest becomes air. Returns a few points (local) of what was removed.
func keep_connected(g: PackedFloat32Array, from_top: bool) -> PackedVector3Array:
	var n := nx * ny * nz
	var layer := nx * ny
	var seen := PackedByteArray()
	seen.resize(n)
	var q := PackedInt32Array()
	q.resize(n)
	var head := 0
	var tail := 0
	var ys := ny - 1 if from_top else 0
	for z in nz:
		for x in nx:
			var k := x + ys * nx + z * layer
			if g[k] < 0.0:
				seen[k] = 1
				q[tail] = k
				tail += 1
	while head < tail:
		var k := q[head]
		head += 1
		var x := k % nx
		var y := (k / nx) % ny
		var z := k / layer
		for nb: int in [k - 1 if x > 0 else -1, k + 1 if x < nx - 1 else -1,
				k - nx if y > 0 else -1, k + nx if y < ny - 1 else -1,
				k - layer if z > 0 else -1, k + layer if z < nz - 1 else -1]:
			if nb >= 0 and seen[nb] == 0 and g[nb] < 0.0:
				seen[nb] = 1
				q[tail] = nb
				tail += 1
	var loose := PackedVector3Array()
	var cnt := 0
	for k in n:
		if g[k] < 0.0 and seen[k] == 0:
			g[k] = voxel * 0.5
			cnt += 1
			if cnt % 60 == 1 and loose.size() < 12:
				loose.append(origin + Vector3(k % nx, (k / nx) % ny, k / layer) * voxel)
	return loose


# --- Meshes ------------------------------------------------------------------------------------

func all_chunks() -> Array[Vector3i]:
	var all: Array[Vector3i] = []
	for cz in range(0, nz - 1, CHUNK):
		for cy in range(0, ny - 1, CHUNK):
			for cx in range(0, nx - 1, CHUNK):
				all.append(Vector3i(cx, cy, cz))
	return all


## The chunks touched by a box of voxels (with a 2-voxel border for Surface Nets).
func chunks_in(box: AABB) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	if box.size == Vector3.ZERO:
		return out
	var b0 := Vector3i(box.position)
	var e := Vector3i(box.position + box.size) + Vector3i(2, 2, 2)
	var c0 := Vector3i(maxi(b0.x - 2, 0) / CHUNK, maxi(b0.y - 2, 0) / CHUNK, maxi(b0.z - 2, 0) / CHUNK)
	var c1 := Vector3i(mini(e.x, nx - 1) / CHUNK, mini(e.y, ny - 1) / CHUNK, mini(e.z, nz - 1) / CHUNK)
	for cz in range(c0.z, c1.z + 1):
		for cy in range(c0.y, c1.y + 1):
			for cx in range(c0.x, c1.x + 1):
				out.append(Vector3i(cx * CHUNK, cy * CHUNK, cz * CHUNK))
	return out


## Surface Nets meshes of the listed chunks of grid g, with bark attributes, in the tree frame.
func mesh_chunks(g: PackedFloat32Array, list: Array[Vector3i]) -> Dictionary:
	var out := {}
	for c in list:
		var res := SN.build_chunk(g, nx, ny, nz, c.x, c.y, c.z, CHUNK, voxel, origin)
		out[c] = bark_attrs(res, g)
	return out


## Bark coordinates of Surface-Nets vertices, as the tube's own vertices: UV = (px, pz),
## UV2 = (s, r_nom) in model units, TANGENT around the trunk, COLOR = (how much the face looks
## outwards, on the original bark surface, how open the place is, torn). On the original surface
## the normal becomes the tube's analytic one: no flat facets, the same light as the tube.
## Vertices, normals and tangents come out in the tree frame.
func bark_attrs(res: Array, g: PackedFloat32Array) -> Array:
	if res.is_empty() or skel == null:
		return res
	var verts: PackedVector3Array = res[0]
	var nor: PackedVector3Array = res[1]
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var tan := PackedFloat32Array()
	var col := PackedColorArray()
	uv.resize(verts.size())
	uv2.resize(verts.size())
	tan.resize(verts.size() * 4)
	col.resize(verts.size())
	var inv := 1.0 / scale
	var outer_d := 0.004 * inv
	var ident := xf == Transform3D.IDENTITY
	var bas := xf.basis
	for i in verts.size():
		var vl := verts[i]
		var vt := vl if ident else xf * vl
		var nl := nor[i]
		var nt := nl if ident else (bas * nl).normalized()
		var pm := vt * inv
		var q: Vector3 = skel.project(pm, s_k + vl.y * inv if not ident else pm.y)
		var fr: Array = skel.frame(q.x)
		var th := atan2(q.z, q.y)
		var er: Vector3 = (fr[2] as Vector3) * cos(th) + (fr[3] as Vector3) * sin(th)
		var et: Vector3 = (fr[2] as Vector3) * -sin(th) + (fr[3] as Vector3) * cos(th)
		uv[i] = Vector2(q.y, q.z)
		uv2[i] = Vector2(q.x, fr[4])
		tan[i * 4] = et.x
		tan[i * 4 + 1] = et.y
		tan[i * 4 + 2] = et.z
		tan[i * 4 + 3] = -1.0
		var radial := nt.dot(er)
		var dep: float = skel.poly_radius(q.x, th) - Vector2(q.y, q.z).length()
		var on_surface := 0.0
		if dep < outer_d and radial > 0.55:
			nt = skel.surface_normal(q.x, th)
			radial = 1.0
			on_surface = 1.0
		# how open the place is (1) or deep in a crack or a notch (0): the grid along the normal
		var open := 1.0
		if not g.is_empty() and on_surface < 0.5:
			var occ := 0.0
			for k in 3:
				var dk := voxel * (k + 1) * 1.5
				occ += maxf(dk - sample(g, vl + nl * dk), 0.0) / dk / float(k + 1)
			open = clampf(1.0 - occ * 0.9, 0.0, 1.0)
		var tn := 0.0
		if not torn.is_empty():
			var cx := int(round((vl.x - origin.x) / voxel))
			var cz := int(round((vl.z - origin.z) / voxel))
			if cx >= 0 and cz >= 0 and cx < nx and cz < nz:
				var th_y := torn[cx + cz * nx]
				tn = 1.0 - smoothstep(0.04, 0.12, absf(vl.y - th_y))
		col[i] = Color(clampf(radial, 0.0, 1.0), on_surface, open, tn)
		verts[i] = vt
		nor[i] = nt
	return [verts, nor, res[2], uv, uv2, tan, col]


## Main thread: an ArrayMesh from mesh_chunks() arrays.
static func array_mesh(res: Array) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = res[0]
	arrays[Mesh.ARRAY_NORMAL] = res[1]
	arrays[Mesh.ARRAY_INDEX] = res[2]
	if res.size() >= 7:
		arrays[Mesh.ARRAY_TEX_UV] = res[3]
		arrays[Mesh.ARRAY_TEX_UV2] = res[4]
		arrays[Mesh.ARRAY_TANGENT] = res[5]
		arrays[Mesh.ARRAY_COLOR] = res[6]
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return am


## Memory of the grid (bytes).
func bytes() -> int:
	return grid.size() * 4


# --- Noise ---------------------------------------------------------------------------------------

## Value noise in [0, 1] (thread-safe, no state): the roughness of the cut faces.
static func vnoise3(p: Vector3) -> float:
	var i := p.floor()
	var f := p - i
	var u := f * f * (Vector3(3.0, 3.0, 3.0) - 2.0 * f)
	var a := _h3(i)
	var b := _h3(i + Vector3(1, 0, 0))
	var c := _h3(i + Vector3(0, 1, 0))
	var d := _h3(i + Vector3(1, 1, 0))
	var e := _h3(i + Vector3(0, 0, 1))
	var f2 := _h3(i + Vector3(1, 0, 1))
	var g := _h3(i + Vector3(0, 1, 1))
	var h := _h3(i + Vector3(1, 1, 1))
	return lerpf(lerpf(lerpf(a, b, u.x), lerpf(c, d, u.x), u.y), lerpf(lerpf(e, f2, u.x), lerpf(g, h, u.x), u.y), u.z)


static func _h3(i: Vector3) -> float:
	return float(hash(Vector3i(int(i.x), int(i.y), int(i.z))) & 65535) / 65535.0
