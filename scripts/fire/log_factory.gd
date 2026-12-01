extends RefCounted
## Fabbrica dei ciocchi da camino.
##
## random_params(rng) sceglie specie, forma, misure e umidità come in una sacca
## vera (un quarto di legnetti da accensione, il resto ciocchi); make(params)
## costruisce il corpo rigido (firewood.gd) pronto da mettere in scena.
##
## La forma è una griglia SDF grossolana in metri (negativo = dentro il legno),
## nel "riferimento forma": midollo lungo X passante per (0, 0), il ciocco va
## da x = -L/2 a x = +L/2. firewood.gd la sposta poi sul baricentro.
##
## Le facce di spacco sono messe apposta in modo che ogni raggio dal midollo
## incontri la superficie una volta sola (forma "stellata" rispetto al
## midollo): così le toppe (settore angolare × tratto lungo X) coprono bene
## anche mezzi e quarti, e la texture di stato del materiale resta coerente.

const Firewood := preload("res://scripts/fire/firewood.gd")

## Specie: densità secca (kg/m³), corteccia (m), colori per il materiale,
## e i caratteri che contano nel fuoco.
## pop = scoppiettii (resina, sacche d'acqua); ign = scarto della temperatura
## di accensione (°C, negativo = prende prima); ox = velocità della brace;
## bark_fuel = la corteccia brucia come carta (betulla).
const SPECIES := {
	"faggio": {
		"label": "Faggio", "density": 690.0, "bark": 0.003, "style": 0,
		"early": Color(0.82, 0.64, 0.50), "late": Color(0.68, 0.49, 0.36), "sap": Color(0.86, 0.72, 0.58),
		"bark_color": Color(0.56, 0.56, 0.53), "bark_dark": Color(0.31, 0.31, 0.30),
		"pop": 0.6, "ign": 0.0, "ox": 1.0, "bark_fuel": 0.0, "rings": 230.0,
	},
	"quercia": {
		"label": "Quercia", "density": 730.0, "bark": 0.010, "style": 1,
		"early": Color(0.74, 0.58, 0.40), "late": Color(0.55, 0.40, 0.25), "sap": Color(0.85, 0.76, 0.60),
		"bark_color": Color(0.34, 0.29, 0.25), "bark_dark": Color(0.13, 0.11, 0.10),
		"pop": 0.45, "ign": 15.0, "ox": 0.85, "bark_fuel": 0.0, "rings": 300.0,
	},
	"betulla": {
		"label": "Betulla", "density": 620.0, "bark": 0.003, "style": 2,
		"early": Color(0.90, 0.82, 0.68), "late": Color(0.80, 0.69, 0.54), "sap": Color(0.92, 0.86, 0.75),
		"bark_color": Color(0.90, 0.88, 0.83), "bark_dark": Color(0.16, 0.15, 0.14),
		"pop": 0.7, "ign": -10.0, "ox": 1.05, "bark_fuel": 1.0, "rings": 200.0,
	},
	"abete": {
		"label": "Abete", "density": 450.0, "bark": 0.006, "style": 3,
		"early": Color(0.90, 0.80, 0.64), "late": Color(0.74, 0.57, 0.39), "sap": Color(0.92, 0.84, 0.70),
		"bark_color": Color(0.45, 0.33, 0.27), "bark_dark": Color(0.20, 0.14, 0.11),
		"pop": 2.6, "ign": -15.0, "ox": 1.15, "bark_fuel": 0.3, "rings": 160.0,
	},
}

const KIND_LABEL := {
	"tondo": "tondo", "mezzo": "mezzo", "quarto": "quarto", "nodoso": "nodoso", "legnetto": "legnetto",
}

const VOXEL_LOG := 0.006
const VOXEL_KINDLING := 0.0035

# Direzioni (angolo attorno al midollo, atan2(z, y)) dei centri dei settori
# delle toppe: con 8 settori il settore k ha centro ((k + 0.5)/8 - 0.5)·360°.
const SECTOR_DEG := 45.0


## Parametri a caso per un pezzo della sacca (~25% legnetti).
## Se in background c'è già un pezzo pronto della stessa classe (legnetto o
## ciocco) si usa quello: make() allora non deve calcolare niente.
static func random_params(rng: RandomNumberGenerator) -> Dictionary:
	var want_kindling := rng.randf() < 0.25
	var pooled := _take_pooled(want_kindling)
	if not pooled.is_empty():
		return pooled
	if want_kindling:
		return params_for("legnetto", rng)
	return _random_log_params(rng)


static func _random_log_params(rng: RandomNumberGenerator) -> Dictionary:
	var u := rng.randf()
	var kind := "tondo"
	if u < 0.28:
		kind = "tondo"
	elif u < 0.58:
		kind = "mezzo"
	elif u < 0.84:
		kind = "quarto"
	else:
		kind = "nodoso"
	return params_for(kind, rng)


## Parametri per un tipo preciso; species "" = a caso. moisture < 0 = a caso.
static func params_for(kind: String, rng: RandomNumberGenerator, species := "",
		moisture := -1.0, length := -1.0, diameter := -1.0) -> Dictionary:
	if not KIND_LABEL.has(kind):
		kind = "tondo"
	if species == "" or not SPECIES.has(species):
		species = _random_species(rng, kind == "legnetto")
	var sp: Dictionary = SPECIES[species]
	var p := {
		"kind": kind, "species": species, "seed": rng.randi() % 100000,
		"density": float(sp.density) * rng.randf_range(0.94, 1.06),
	}
	if moisture < 0.0:
		# legna stagionata quasi sempre; ogni tanto un pezzo rimasto umido
		var damp_p := 0.08 if kind == "legnetto" else 0.22
		if rng.randf() < damp_p:
			moisture = rng.randf_range(0.30, 0.45)
		elif kind == "legnetto":
			moisture = rng.randf_range(0.10, 0.15)
		else:
			moisture = rng.randf_range(0.12, 0.20)
	p["moisture"] = moisture
	if kind == "legnetto":
		p["length"] = length if length > 0.0 else rng.randf_range(0.20, 0.30)
		var w := rng.randf_range(0.022, 0.035)
		if diameter > 0.0:
			w = clampf(diameter, 0.015, 0.045)
		var h := w * rng.randf_range(0.65, 0.95)
		p["width"] = w
		p["height"] = h
		# midollo al centro del bastoncino (vedi nota in cima)
		p["radius"] = Vector2(w, h).length() * 0.5
		p["bark"] = 0.0
		p["voxel"] = VOXEL_KINDLING
	else:
		p["length"] = length if length > 0.0 else rng.randf_range(0.18, 0.38)
		var d := diameter
		if d <= 0.0:
			match kind:
				"tondo":
					d = rng.randf_range(0.06, 0.11)
				"nodoso":
					d = rng.randf_range(0.08, 0.13)
				"mezzo":
					d = rng.randf_range(0.10, 0.15)
				"quarto":
					d = rng.randf_range(0.13, 0.18)
		p["radius"] = d * 0.5
		p["bark"] = float(sp.bark) * rng.randf_range(0.8, 1.2)
		p["voxel"] = VOXEL_LOG
		if kind == "nodoso":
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
		return "abete" if u < 0.6 else ("betulla" if u < 0.8 else "faggio")
	if u < 0.35:
		return "faggio"
	if u < 0.6:
		return "quercia"
	if u < 0.8:
		return "betulla"
	return "abete"


## "Faggio · tondo · 28 cm" (+ "· umido").
static func describe(p: Dictionary) -> String:
	var sp: Dictionary = SPECIES.get(String(p.get("species", "faggio")), SPECIES.faggio)
	var t := "%s · %s · %d cm" % [sp.label, KIND_LABEL.get(String(p.get("kind", "tondo")), "tondo"),
			roundi(float(p.get("length", 0.25)) * 100.0)]
	if float(p.get("moisture", 0.15)) > 0.28:
		t += " · umido"
	return t


## Il ciocco pronto (non ancora nella scena).
static func make(params: Dictionary) -> RigidBody3D:
	var p := params.duplicate()
	p["sp"] = SPECIES.get(String(p.get("species", "faggio")), SPECIES.faggio)
	var fw: RigidBody3D = Firewood.new()
	var pre := _claim_prebuilt(int(p.get("_pool_id", -1)))
	p.erase("_pool_id")
	if not pre.is_empty():
		fw.call("setup", p, pre.field, pre.mesh)
	else:
		fw.call("setup", p, build_field(p))
	return fw


# ---------------------------------------------------------------- scorta in background
# Fare un ciocco costa 50-200 ms di GDScript (forma + mesh): la sacca ne tiene
# pronti un paio, preparati su WorkerThreadPool, così il clic è immediato.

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


## Prepara in background qualche ciocco e legnetto (chiamarla all'avvio della sacca).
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
		var p := params_for("legnetto", _pool_rng) if kindling else _random_log_params(_pool_rng)
		p["sp"] = SPECIES.get(String(p.species), SPECIES.faggio)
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


## Griglia SDF della forma (metri) nel riferimento forma.
## Restituisce {sdf, dims: Vector3i, voxel, g0: Vector3 (angolo della griglia)}.
static func build_field(p: Dictionary) -> Dictionary:
	var kind := String(p.get("kind", "tondo"))
	var L := float(p.get("length", 0.28))
	var r := float(p.get("radius", 0.05))
	var v := float(p.get("voxel", VOXEL_LOG))
	var rng := RandomNumberGenerator.new()
	rng.seed = int(p.get("seed", 1)) * 7919 + 17
	var kindling := kind == "legnetto"

	# teste: tagli di sega non perfettamente squadrati
	var tilt := 0.07 if not kindling else 0.14
	var e1 := Vector3(1.0, rng.randf_range(-tilt, tilt), rng.randf_range(-tilt, tilt)).normalized()
	var e2 := Vector3(-1.0, rng.randf_range(-tilt, tilt), rng.randf_range(-tilt, tilt)).normalized()

	var ext := r * 1.1 + 2.5 * v
	if kind == "nodoso":
		ext = r + float(p.get("knot_out", 0.03)) + float(p.get("knot_r", 0.015)) + 3.0 * v
	var half_x := L * 0.5 + 0.03 + 2.5 * v
	var nx := int(ceil(2.0 * half_x / v)) + 1
	var nyz := int(ceil(2.0 * ext / v)) + 1
	var ny := nyz
	var nz := nyz
	var g0 := Vector3(-half_x, -ext, -ext)

	# raggio irregolare: qualche lobo lento attorno e lungo il ciocco, poca rastremazione
	const NT := 32
	var lobes: Array[Vector4] = []
	var irr := 0.022
	if kind == "nodoso":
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
			if kind == "nodoso":
				# rigonfiamento attorno al nodo
				var dth := wrapf(th - knot_a, -PI, PI)
				f += 0.12 * exp(-pow((x - knot_x) / 0.035, 2.0) - pow(dth / 0.6, 2.0))
			rtab[ix * NT + it] = r * f

	# sezione: angolo e raggio di ogni punto (y, z), calcolati una volta sola
	var n2 := ny * nz
	var th_i := PackedInt32Array()
	th_i.resize(n2)
	var th_f := PackedFloat32Array()
	th_f.resize(n2)
	var rho := PackedFloat32Array()
	rho.resize(n2)
	var dsec := PackedFloat32Array() # distanza dai piani di spacco (o dal rettangolo del legnetto)
	dsec.resize(n2)
	var face_u := PackedFloat32Array() # coordinata lungo la faccia di spacco (per la ruvidità)
	face_u.resize(n2)
	var rr := 0.004
	var hw := float(p.get("width", 0.03)) * 0.5
	var hh := float(p.get("height", 0.025)) * 0.5
	# mezzo: piano per il midollo (poco oltre), facce lungo 22.5° e 202.5° (centri dei settori 4 e 0)
	var mz_n := Vector2(cos(deg_to_rad(112.5)), sin(deg_to_rad(112.5)))
	var mz_off := 0.2 * r
	# quarto: cuneo di 90° con la bisettrice a 67.5° (centro del settore 5) e lo
	# spigolo 0.3·r dietro il midollo: le facce coprono ~2.7 settori ciascuna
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
				"mezzo":
					dsec[j] = q.dot(mz_n) - mz_off
					face_u[j] = q.dot(Vector2(-mz_n.y, mz_n.x))
				"quarto":
					var d1 := (q - q_apex).dot(q_n1)
					var d2 := (q - q_apex).dot(q_n2)
					dsec[j] = maxf(d1, d2)
					face_u[j] = (q - q_apex).length()
				"legnetto":
					var bx := absf(y) - (hw - rr)
					var bz := absf(z) - (hh - rr)
					dsec[j] = Vector2(maxf(bx, 0.0), maxf(bz, 0.0)).length() + minf(maxf(bx, bz), 0.0) - rr
					face_u[j] = y + z
				_:
					dsec[j] = -1.0
					face_u[j] = 0.0

	# ruvidità delle facce spaccate: fibre strappate lungo X. Il rumore
	# sin(a·x + b·u + φ) si separa in parti in x e in u (sin(A+B) = sAcB + cAsB):
	# niente seni per punto
	var ph1 := rng.randf_range(0.0, TAU)
	var ph2 := rng.randf_range(0.0, TAU)
	var rough_amp := 0.0012 if kindling else 0.0016
	var round_kind := kind != "legnetto"
	var has_sec := kind == "mezzo" or kind == "quarto" or kindling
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

	# nodo: moncone di ramo radiale (un po' inclinato lungo X)
	var knot := kind == "nodoso"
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
	# riquadro del legno (per ritagliare la griglia: mezzi e quarti ne occupano una parte)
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
			# colonna tutta d'aria (fuori dal tondo o oltre lo spacco): basta un valore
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
				# teste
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
	# la griglia è in ordine x-veloce: i = x + nx*(y + ny*z); la ritaglio
	# attorno al legno lasciando 2 celle d'aria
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
