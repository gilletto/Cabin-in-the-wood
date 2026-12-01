extends RefCounted
## Sagome guida, descritte come campi di distanza (negativo = dentro la forma).
## Cucchiaio (la coppa verso la faccia spaccata, il dorso verso la corteccia),
## uovo e coniglietto, pensati per il mezzo tronco del banco.
##
## Con la protezione attiva un attrezzo toglie solo la parte del taglio fuori
## dalla sagoma: legno = max(legno, min(-taglio, sagoma)).


static func smin(a: float, b: float, k: float) -> float:
	var h := clampf(0.5 + 0.5 * (b - a) / k, 0.0, 1.0)
	return lerpf(b, a, h) - k * h * (1.0 - h)


## Distanza (metri, approssimata) dal cucchiaio, in coordinate locali del pezzo.
static func spoon(p: Vector3) -> float:
	# coppa: mezzo ellissoide con il bordo piatto in alto...
	var q := (p - Vector3(0.052, 0.017, 0.0)) / Vector3(0.038, 0.02, 0.025)
	var bowl := maxf((q.length() - 1.0) * 0.02, p.y - 0.017)
	# ...scavata dentro
	var qc := (p - Vector3(0.052, 0.024, 0.0)) / Vector3(0.032, 0.02, 0.0205)
	bowl = maxf(bowl, -(qc.length() - 1.0) * 0.018)
	# manico: sezione ovale che si assottiglia verso la punta
	var a := Vector3(0.018, 0.012, 0.0)
	var ba := Vector3(-0.12, 0.005, 0.0)
	var h := clampf((p - a).dot(ba) / ba.dot(ba), 0.0, 1.0)
	var d := p - (a + ba * h)
	d.y *= 1.7
	var handle := (d.length() - lerpf(0.0085, 0.0062, h)) * 0.8
	return smin(bowl, handle, 0.008)


## Forme disponibili (tasto M). Il pezzo grezzo è un mezzo tronco lungo x
## (220 mm), alto y (57 mm, faccia spaccata in alto) e largo z (129 mm).
const NAMES := ["cucchiaio", "uovo", "coniglietto"]
enum { SPOON, EGG, BUNNY }


## Distanza dalla forma scelta (metri, negativa dentro), coordinate locali del pezzo.
static func dist(shape: int, p: Vector3) -> float:
	match shape:
		EGG:
			return egg(p)
		BUNNY:
			return bunny(p)
	return spoon(p)


## Riquadro che contiene la forma (senza margini).
static func bounds(shape: int) -> AABB:
	match shape:
		EGG:
			return AABB(Vector3(-0.031, -0.021, -0.021), Vector3(0.062, 0.042, 0.042))
		BUNNY:
			return AABB(Vector3(-0.041, -0.024, -0.022), Vector3(0.097, 0.048, 0.044))
	return AABB(Vector3(-0.115, -0.012, -0.032), Vector3(0.211, 0.038, 0.064))


# Ellissoide (distanza approssimata, buona vicino alla superficie).
static func _ellipsoid(p: Vector3, c: Vector3, r: Vector3) -> float:
	var q := (p - c) / r
	return (q.length() - 1.0) * minf(r.x, minf(r.y, r.z))


static func _capsule(p: Vector3, a: Vector3, b: Vector3, r: float) -> float:
	var ba := b - a
	var h := clampf((p - a).dot(ba) / ba.dot(ba), 0.0, 1.0)
	return (p - (a + ba * h)).length() - r


## Uovo sdraiato lungo il pezzo: 60 mm, diametro 40 mm, più largo verso +x.
static func egg(p: Vector3) -> float:
	var q := p - Vector3(0.0, -0.0005, 0.0)
	var t := clampf(q.x / 0.03, -1.0, 1.0)
	# il raggio della sezione cresce verso la punta larga (+x)
	var s := 1.0 + 0.11 * t
	var e := Vector3(q.x / 0.03, q.y / (0.0195 * s), q.z / (0.0195 * s))
	return (e.length() - 1.0) * 0.0185


## Coniglietto seduto, alto 85 mm lungo il pezzo (+x = in alto, +y = il muso,
## che guarda verso la faccia spaccata). Si lavora con il pezzo in piedi.
static func bunny(p: Vector3) -> float:
	# corpo a pera e testa
	var body := _ellipsoid(p, Vector3(-0.017, -0.003, 0.0), Vector3(0.023, 0.019, 0.0185))
	var head := _ellipsoid(p, Vector3(0.015, 0.004, 0.0), Vector3(0.0135, 0.0135, 0.0125))
	var d := smin(body, head, 0.006)
	# orecchie: lunghe, un po' schiacciate e aperte a V
	for side: float in [-1.0, 1.0]:
		var a := Vector3(0.024, 0.001, side * 0.005)
		var b := Vector3(0.047, -0.003, side * 0.0105)
		var q := p
		q.y = a.y + (p.y - a.y) * 1.6 # più sottili nel senso del muso
		var ear := _capsule(q, a, b, 0.0048) / 1.3
		d = smin(d, ear, 0.003)
		# zampe davanti e zampone dietro, appena accennate
		d = smin(d, _ellipsoid(p, Vector3(-0.034, 0.013, side * 0.008), Vector3(0.0065, 0.0075, 0.0055)), 0.004)
		d = smin(d, _ellipsoid(p, Vector3(-0.033, -0.004, side * 0.0135), Vector3(0.0075, 0.012, 0.0055)), 0.004)
	# coda a pompon
	d = smin(d, _ellipsoid(p, Vector3(-0.028, -0.0175, 0.0), Vector3(0.0055, 0.005, 0.0055)), 0.003)
	# base piatta, così sta in piedi
	return maxf(d, -(p.x + 0.04))


## Campo della sagoma sulla griglia del pezzo, in voxel e limitato a ±band.
## Pensato per girare su un thread separato.
static func build_grid(nx: int, ny: int, nz: int, origin: Vector3, voxel: float, band: float, shape := SPOON) -> PackedFloat32Array:
	var g := PackedFloat32Array()
	g.resize(nx * ny * nz)
	g.fill(band)
	var inv := 1.0 / voxel
	# fuori da questo riquadro la forma non c'è: si salta il calcolo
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
