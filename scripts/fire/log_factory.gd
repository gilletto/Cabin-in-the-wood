extends RefCounted
## Factory of fireplace logs.
##
## random_params(rng) picks species, shape, size and moisture as in a real
## sack (a quarter kindling sticks, the rest logs); make(params)
## builds the rigid body (firewood.gd) ready to put in the scene.
##
## The shape is a coarse SDF grid in metres (negative = inside the wood),
## in the "shape frame": pith along X through (0, 0), the log goes
## from x = -L/2 to x = +L/2. firewood.gd then moves it to the centre of mass.
##
## The split faces are placed on purpose so that every ray from the pith
## meets the surface only once ("star-shaped" with respect to the
## pith): this way the patches (angular sector × stretch along X) cover
## halves and quarters well too, and the material's state texture stays coherent.

const Firewood := preload("res://scripts/fire/firewood.gd")

## Species: dry density (kg/m³), bark (m), colours for the material,
## and the traits that matter in the fire.
## pop = crackling (resin, water pockets); ign = offset of the ignition
## temperature (°C, negative = catches earlier); ox = ember speed;
## bark_fuel = the bark burns like paper (birch).
const SPECIES := {
	"beech": {
		"label": "Beech", "density": 690.0, "bark": 0.003, "style": 0,
		"early": Color(0.82, 0.64, 0.50), "late": Color(0.68, 0.49, 0.36), "sap": Color(0.86, 0.72, 0.58),
		"bark_color": Color(0.56, 0.56, 0.53), "bark_dark": Color(0.31, 0.31, 0.30),
		"pop": 0.6, "ign": 0.0, "ox": 1.0, "bark_fuel": 0.0, "rings": 230.0,
	},
	"oak": {
		"label": "Oak", "density": 730.0, "bark": 0.010, "style": 1,
		"early": Color(0.74, 0.58, 0.40), "late": Color(0.55, 0.40, 0.25), "sap": Color(0.85, 0.76, 0.60),
		"bark_color": Color(0.34, 0.29, 0.25), "bark_dark": Color(0.13, 0.11, 0.10),
		"pop": 0.45, "ign": 15.0, "ox": 0.85, "bark_fuel": 0.0, "rings": 300.0,
	},
	"birch": {
		"label": "Birch", "density": 620.0, "bark": 0.003, "style": 2,
		"early": Color(0.90, 0.82, 0.68), "late": Color(0.80, 0.69, 0.54), "sap": Color(0.92, 0.86, 0.75),
		"bark_color": Color(0.90, 0.88, 0.83), "bark_dark": Color(0.16, 0.15, 0.14),
		"pop": 0.7, "ign": -10.0, "ox": 1.05, "bark_fuel": 1.0, "rings": 200.0,
	},
	"spruce": {
		"label": "Spruce", "density": 450.0, "bark": 0.006, "style": 3,
		"early": Color(0.90, 0.80, 0.64), "late": Color(0.74, 0.57, 0.39), "sap": Color(0.92, 0.84, 0.70),
		"bark_color": Color(0.45, 0.33, 0.27), "bark_dark": Color(0.20, 0.14, 0.11),
		"pop": 2.6, "ign": -15.0, "ox": 1.15, "bark_fuel": 0.3, "rings": 160.0,
	},
}

## Display names of the log kinds (the keys are the kind values used everywhere).
const KIND_LABEL := {
	"round": "round", "half": "half", "quarter": "quarter", "knotty": "knotty", "kindling": "kindling",
}

const VOXEL_LOG := 0.006
const VOXEL_KINDLING := 0.0035

# Directions (angle around the pith, atan2(z, y)) of the centres of the
# patch sectors: with 8 sectors sector k has centre ((k + 0.5)/8 - 0.5)·360°.
const SECTOR_DEG := 45.0


## Random parameters for a piece from the sack (~25% kindling).
## If a piece of the same class (kindling or log) is already ready in the
## background, that one is used: make() then has nothing to compute.
static func random_params(rng: RandomNumberGenerator) -> Dictionary:
	var want_kindling := rng.randf() < 0.25
	var pooled := _take_pooled(want_kindling)
	if not pooled.is_empty():
		return pooled
	if want_kindling:
		return params_for("kindling", rng)
	return _random_log_params(rng)


static func _random_log_params(rng: RandomNumberGenerator) -> Dictionary:
	var u := rng.randf()
	var kind := "round"
	if u < 0.28:
		kind = "round"
	elif u < 0.58:
		kind = "half"
	elif u < 0.84:
		kind = "quarter"
	else:
		kind = "knotty"
	return params_for(kind, rng)


## Parameters for a specific kind; species "" = random. moisture < 0 = random.
static func params_for(kind: String, rng: RandomNumberGenerator, species := "",
		moisture := -1.0, length := -1.0, diameter := -1.0) -> Dictionary:
	if not KIND_LABEL.has(kind):
		kind = "round"
	if species == "" or not SPECIES.has(species):
		species = _random_species(rng, kind == "kindling")
	var sp: Dictionary = SPECIES[species]
	var p := {
		"kind": kind, "species": species, "seed": rng.randi() % 100000,
		"density": float(sp.density) * rng.randf_range(0.94, 1.06),
	}
	if moisture < 0.0:
		# seasoned wood almost always; now and then a piece left damp
		var damp_p := 0.08 if kind == "kindling" else 0.22
		if rng.randf() < damp_p:
			moisture = rng.randf_range(0.30, 0.45)
		elif kind == "kindling":
			moisture = rng.randf_range(0.10, 0.15)
		else:
			moisture = rng.randf_range(0.12, 0.20)
	p["moisture"] = moisture
	if kind == "kindling":
		p["length"] = length if length > 0.0 else rng.randf_range(0.20, 0.30)
		var w := rng.randf_range(0.022, 0.035)
		if diameter > 0.0:
			w = clampf(diameter, 0.015, 0.045)
		var h := w * rng.randf_range(0.65, 0.95)
		p["width"] = w
		p["height"] = h
		# pith at the centre of the stick (see note at the top)
		p["radius"] = Vector2(w, h).length() * 0.5
		p["bark"] = 0.0
		p["voxel"] = VOXEL_KINDLING
	else:
		p["length"] = length if length > 0.0 else rng.randf_range(0.18, 0.38)
		var d := diameter
		if d <= 0.0:
			match kind:
				"round":
					d = rng.randf_range(0.06, 0.11)
				"knotty":
					d = rng.randf_range(0.08, 0.13)
				"half":
					d = rng.randf_range(0.10, 0.15)
				"quarter":
					d = rng.randf_range(0.13, 0.18)
		p["radius"] = d * 0.5
		p["bark"] = float(sp.bark) * rng.randf_range(0.8, 1.2)
		p["voxel"] = VOXEL_LOG
		if kind == "knotty":
			p["knot_x"] = rng.randf_range(-0.25, 0.25) * float(p.length)
			p["knot_angle"] = rng.randf_range(-PI, PI)
			p["knot_tilt"] = rng.randf_range(-0.45, 0.45)
			p["knot_r"] = rng.randf_range(0.012, 0.019)
			p["knot_out"] = rng.randf_range(0.012, 0.035)
	p["diameter"] = float(p.radius) * 2.0
	return p


static func _random_species(rng: RandomNumberGenerator, kindling: bool) -> String:
	var u := rng.randf()
	if kindling:
		return "spruce" if u < 0.6 else ("birch" if u < 0.8 else "beech")
	if u < 0.35:
		return "beech"
	if u < 0.6:
		return "oak"
	if u < 0.8:
		return "birch"
	return "spruce"


## "Beech · round · 28 cm" (+ "· damp").
static func describe(p: Dictionary) -> String:
	var sp: Dictionary = SPECIES.get(String(p.get("species", "beech")), SPECIES.beech)
	var t := "%s · %s · %d cm" % [TranslationServer.translate(sp.label), TranslationServer.translate(KIND_LABEL.get(String(p.get("kind", "round")), "round")),
			roundi(float(p.get("length", 0.25)) * 100.0)]
	if float(p.get("moisture", 0.15)) > 0.28:
		t += " · " + TranslationServer.translate("damp")
	return t


## The finished log (not yet in the scene).
static func make(params: Dictionary) -> RigidBody3D:
	var p := params.duplicate()
	p["sp"] = SPECIES.get(String(p.get("species", "beech")), SPECIES.beech)
	var fw: RigidBody3D = Firewood.new()
	var pre := _claim_prebuilt(int(p.get("_pool_id", -1)))
	p.erase("_pool_id")
	if not pre.is_empty():
		fw.call("setup", p, pre.field, pre.mesh)
	else:
		fw.call("setup", p, build_field(p))
	return fw


# ---------------------------------------------------------------- background supply
# Making a log costs 50-200 ms of GDScript (shape + mesh): the sack keeps
# a couple ready, prepared on WorkerThreadPool, so the click is immediate.

const POOL_PER_CLASS := 2
static var _pool: Array = []          # {id, kindling, job: PrebuildJob, task}
static var _next_id := 1
static var _pool_rng: RandomNumberGenerator


class PrebuildJob extends RefCounted:
	var factory: Script
	var params: Dictionary
	var field: Dictionary
	var mesh: RefCounted

	func run() -> void:
		field = factory.call("build_field", params)
		mesh = factory.call("_first_mesh", params, field)


static func _first_mesh(p: Dictionary, field: Dictionary) -> RefCounted:
	var j: RefCounted = Firewood.first_mesh_job(p, field)
	j.call("run")
	return j


## Prepares a few logs and kindling sticks in the background (call it when the sack starts).
static func warm_up() -> void:
	_refill()


static func _refill() -> void:
	if _pool_rng == null:
		_pool_rng = RandomNumberGenerator.new()
		_pool_rng.randomize()
	var nk := 0
	var nl := 0
	for e in _pool:
		if bool(e.kindling):
			nk += 1
		else:
			nl += 1
	var factory: Script = load("res://scripts/fire/log_factory.gd")
	while nk < POOL_PER_CLASS or nl < POOL_PER_CLASS:
		var kindling := nk < POOL_PER_CLASS
		var p := params_for("kindling", _pool_rng) if kindling else _random_log_params(_pool_rng)
		p["sp"] = SPECIES.get(String(p.species), SPECIES.beech)
		var job := PrebuildJob.new()
		job.factory = factory
		job.params = p
		var task := WorkerThreadPool.add_task(job.run, false, "firewood prebuild")
		_pool.append({"id": _next_id, "kindling": kindling, "job": job, "task": task})
		_next_id += 1
		if kindling:
			nk += 1
		else:
			nl += 1


static func _take_pooled(kindling: bool) -> Dictionary:
	_refill()
	for e in _pool:
		if bool(e.kindling) == kindling and WorkerThreadPool.is_task_completed(int(e.task)):
			var p: Dictionary = (e.job as PrebuildJob).params.duplicate()
			p.erase("sp")
			p["_pool_id"] = int(e.id)
			return p
	return {}


static func _claim_prebuilt(id: int) -> Dictionary:
	if id < 0:
		return {}
	for k in _pool.size():
		var e: Dictionary = _pool[k]
		if int(e.id) != id:
			continue
		WorkerThreadPool.wait_for_task_completion(int(e.task))
		_pool.remove_at(k)
		var job: PrebuildJob = e.job
		_refill()
		if job.mesh == null:
			return {}
		return {"field": job.field, "mesh": job.mesh}
	return {}


## SDF grid of the shape (metres) in the shape frame.
## Returns {sdf, dims: Vector3i, voxel, g0: Vector3 (grid corner)}.
static func build_field(p: Dictionary) -> Dictionary:
	var kind := String(p.get("kind", "round"))
	var L := float(p.get("length", 0.28))
	var r := float(p.get("radius", 0.05))
	var v := float(p.get("voxel", VOXEL_LOG))
	var rng := RandomNumberGenerator.new()
	rng.seed = int(p.get("seed", 1)) * 7919 + 17
	var kindling := kind == "kindling"

	# heads: saw cuts that are not perfectly square
	var tilt := 0.07 if not kindling else 0.14
	var e1 := Vector3(1.0, rng.randf_range(-tilt, tilt), rng.randf_range(-tilt, tilt)).normalized()
	var e2 := Vector3(-1.0, rng.randf_range(-tilt, tilt), rng.randf_range(-tilt, tilt)).normalized()

	var ext := r * 1.1 + 2.5 * v
	if kind == "knotty":
		ext = r + float(p.get("knot_out", 0.03)) + float(p.get("knot_r", 0.015)) + 3.0 * v
	var half_x := L * 0.5 + 0.03 + 2.5 * v
	var nx := int(ceil(2.0 * half_x / v)) + 1
	var nyz := int(ceil(2.0 * ext / v)) + 1
	var ny := nyz
	var nz := nyz
	var g0 := Vector3(-half_x, -ext, -ext)

	# irregular radius: a few slow lobes around and along the log, little taper
	const NT := 32
	var lobes: Array[Vector4] = []
	var irr := 0.022
	if kind == "knotty":
		irr = 0.045
	for k in [2, 3, 4, 5]:
		lobes.append(Vector4(float(k), rng.randf_range(0.3, 1.0) * irr / (float(k) * 0.5),
				rng.randf_range(0.0, TAU), rng.randf_range(-6.0, 6.0)))
	var taper := rng.randf_range(-0.05, 0.05)
	var knot_x := float(p.get("knot_x", 0.0))
	var knot_a := float(p.get("knot_angle", 0.0))
	var rtab := PackedFloat32Array()
	rtab.resize(nx * NT)
	for ix in nx:
		var x := g0.x + ix * v
		var xn := x / maxf(L, 0.05)
		for it in NT:
			var th := -PI + (it + 0.5) * TAU / NT
			var f := 1.0 + taper * xn * 2.0
			for lb in lobes:
				f += lb.y * cos(lb.x * th + lb.z + lb.w * xn)
			if kind == "knotty":
				# bulge around the knot
				var dth := wrapf(th - knot_a, -PI, PI)
				f += 0.12 * exp(-pow((x - knot_x) / 0.035, 2.0) - pow(dth / 0.6, 2.0))
			rtab[ix * NT + it] = r * f

	# section: angle and radius of each point (y, z), computed only once
	var n2 := ny * nz
	var th_i := PackedInt32Array()
	th_i.resize(n2)
	var th_f := PackedFloat32Array()
	th_f.resize(n2)
	var rho := PackedFloat32Array()
	rho.resize(n2)
	var dsec := PackedFloat32Array() # distance from the split planes (or from the kindling rectangle)
	dsec.resize(n2)
	var face_u := PackedFloat32Array() # coordinate along the split face (for roughness)
	face_u.resize(n2)
	var rr := 0.004
	var hw := float(p.get("width", 0.03)) * 0.5
	var hh := float(p.get("height", 0.025)) * 0.5
	# half: plane through the pith (slightly beyond), faces along 22.5° and 202.5° (centres of sectors 4 and 0)
	var mz_n := Vector2(cos(deg_to_rad(112.5)), sin(deg_to_rad(112.5)))
	var mz_off := 0.2 * r
	# quarter: 90° wedge with the bisector at 67.5° (centre of sector 5) and the
	# edge 0.3·r behind the pith: the faces cover ~2.7 sectors each
	var qb := deg_to_rad(67.5)
	var q_apex := -Vector2(cos(qb), sin(qb)) * 0.3 * r
	var q_n1 := Vector2(cos(qb + deg_to_rad(135.0)), sin(qb + deg_to_rad(135.0)))
	var q_n2 := Vector2(cos(qb - deg_to_rad(135.0)), sin(qb - deg_to_rad(135.0)))
	for iz in nz:
		var z := g0.z + iz * v
		for iy in ny:
			var y := g0.y + iy * v
			var j := iy + ny * iz
			var a := atan2(z, y)
			var ft := (a + PI) / TAU * NT - 0.5
			var i0 := int(floor(ft))
			th_f[j] = ft - i0
			th_i[j] = posmod(i0, NT)
			rho[j] = sqrt(y * y + z * z)
			var q := Vector2(y, z)
			match kind:
				"half":
					dsec[j] = q.dot(mz_n) - mz_off
					face_u[j] = q.dot(Vector2(-mz_n.y, mz_n.x))
				"quarter":
					var d1 := (q - q_apex).dot(q_n1)
					var d2 := (q - q_apex).dot(q_n2)
					dsec[j] = maxf(d1, d2)
					face_u[j] = (q - q_apex).length()
				"kindling":
					var bx := absf(y) - (hw - rr)
					var bz := absf(z) - (hh - rr)
					dsec[j] = Vector2(maxf(bx, 0.0), maxf(bz, 0.0)).length() + minf(maxf(bx, bz), 0.0) - rr
					face_u[j] = y + z
				_:
					dsec[j] = -1.0
					face_u[j] = 0.0

	# roughness of the split faces: torn fibres along X. The noise
	# sin(a·x + b·u + φ) splits into x and u parts (sin(A+B) = sAcB + cAsB):
	# no sines per point
	var ph1 := rng.randf_range(0.0, TAU)
	var ph2 := rng.randf_range(0.0, TAU)
	var rough_amp := 0.0012 if kindling else 0.0016
	var round_kind := kind != "kindling"
	var has_sec := kind == "half" or kind == "quarter" or kindling
	var xs1 := PackedFloat32Array()
	var xc1 := PackedFloat32Array()
	var xs2 := PackedFloat32Array()
	var xc2 := PackedFloat32Array()
	xs1.resize(nx)
	xc1.resize(nx)
	xs2.resize(nx)
	xc2.resize(nx)
	for ix in nx:
		var x := g0.x + ix * v
		xs1[ix] = sin(x * 97.0 + ph1)
		xc1[ix] = cos(x * 97.0 + ph1)
		xs2[ix] = sin(x * 23.0 + ph2)
		xc2[ix] = cos(x * 23.0 + ph2)

	# knot: radial branch stub (slightly tilted along X)
	var knot := kind == "knotty"
	var ka := Vector3(knot_x, 0.0, 0.0)
	var kt := float(p.get("knot_tilt", 0.0))
	var kd := Vector3(sin(kt), cos(knot_a) * cos(kt), sin(knot_a) * cos(kt)).normalized()
	var kr := float(p.get("knot_r", 0.015))
	var kl := r + float(p.get("knot_out", 0.025))
	var kseg := Vector2(kd.y, kd.z) * kl

	var rmax := 0.0
	for rv in rtab:
		rmax = maxf(rmax, rv)
	var sdf := PackedFloat32Array()
	sdf.resize(nx * ny * nz)
	var hl := L * 0.5
	# wood bounding box (to crop the grid: halves and quarters fill only part of it)
	var bmin := Vector3i(nx, ny, nz)
	var bmax := Vector3i(-1, -1, -1)
	var near := 1.5 * v
	var ex1 := e1.x
	var ex2 := e2.x
	for iz in nz:
		var z := g0.z + iz * v
		for iy in ny:
			var y := g0.y + iy * v
			var j := iy + ny * iz
			var ds := dsec[j]
			var rh := rho[j]
			var row := j * nx
			# column entirely of air (outside the round or beyond the split): one value is enough
			var lb := ds - rough_amp
			if round_kind:
				lb = maxf(lb, rh - rmax)
			var knot_near := false
			if knot:
				var q := Vector2(y, z)
				var tt := clampf(q.dot(kseg) / kseg.length_squared(), 0.0, 1.0)
				knot_near = q.distance_to(kseg * tt) < kr + 0.015 + 3.0 * v
			if lb > 3.0 * v and not knot_near:
				for ix in nx:
					sdf[row + ix] = lb
				continue
			var ti := th_i[j]
			var tf := th_f[j]
			var tn := (ti + 1) % NT
			var fu := face_u[j]
			var su1 := sin(fu * 61.0)
			var cu1 := cos(fu * 61.0)
			var su2 := sin(-fu * 140.0)
			var cu2 := cos(-fu * 140.0)
			if not round_kind:
				su1 = sin(fu * 70.0)
				cu1 = cos(fu * 70.0)
				su2 = 0.0
				cu2 = 1.0
			var near_face := absf(ds) < 4.0 * v
			var yz1 := y * e1.y + z * e1.z - hl
			var yz2 := y * e2.y + z * e2.z - hl
			var col_hit := false
			for ix in nx:
				var x := g0.x + ix * v
				var d: float
				if round_kind:
					var rb := ix * NT
					var r0 := rtab[rb + ti]
					d = rh - (r0 + (rtab[rb + tn] - r0) * tf)
					if has_sec:
						var dd := ds
						if near_face:
							dd += rough_amp * (xs1[ix] * cu1 + xc1[ix] * su1) * (xs2[ix] * cu2 + xc2[ix] * su2)
						if dd > d:
							d = dd
				else:
					d = ds
					if near_face:
						d += rough_amp * (xs1[ix] * cu1 + xc1[ix] * su1) * xs2[ix]
				# heads
				var de1 := x * ex1 + yz1
				var de2 := x * ex2 + yz2
				if de1 > d:
					d = de1
				if de2 > d:
					d = de2
				if knot_near:
					var pk := Vector3(x, y, z) - ka
					var t := clampf(pk.dot(kd), 0.0, kl)
					var dk := (pk - kd * t).length() - kr * (1.0 - 0.3 * t / kl)
					dk = maxf(dk, maxf(de1, de2))
					d = _smin(d, dk, 0.012)
				sdf[row + ix] = d
				if d < near:
					col_hit = true
					if ix < bmin.x:
						bmin.x = ix
					if ix > bmax.x:
						bmax.x = ix
			if col_hit:
				if iy < bmin.y:
					bmin.y = iy
				if iy > bmax.y:
					bmax.y = iy
				if iz < bmin.z:
					bmin.z = iz
				if iz > bmax.z:
					bmax.z = iz
	# the grid is x-fastest: i = x + nx*(y + ny*z); I crop it
	# around the wood leaving 2 cells of air
	var b0 := Vector3i(maxi(bmin.x - 2, 0), maxi(bmin.y - 2, 0), maxi(bmin.z - 2, 0))
	var b1 := Vector3i(mini(bmax.x + 2, nx - 1), mini(bmax.y + 2, ny - 1), mini(bmax.z + 2, nz - 1))
	var cx := b1.x - b0.x + 1
	var cy := b1.y - b0.y + 1
	var cz := b1.z - b0.z + 1
	if cx == nx and cy == ny and cz == nz:
		return {"sdf": sdf, "dims": Vector3i(nx, ny, nz), "voxel": v, "g0": g0}
	var crop := PackedFloat32Array()
	for z in cz:
		for y in cy:
			var src := b0.x + nx * ((y + b0.y) + ny * (z + b0.z))
			crop.append_array(sdf.slice(src, src + cx))
	return {"sdf": crop, "dims": Vector3i(cx, cy, cz), "voxel": v, "g0": g0 + Vector3(b0) * v}


static func _smin(a: float, b: float, k: float) -> float:
	var h := clampf(0.5 + 0.5 * (b - a) / k, 0.0, 1.0)
	return lerpf(b, a, h) - k * h * (1.0 - h)
