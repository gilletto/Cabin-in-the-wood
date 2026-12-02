extends RefCounted
## Il disegno del bosco attorno alla casetta, in un posto solo: lo usano il
## generatore del terreno (tools/forest/generate_forest.gd) e la disposizione di
## alberi, rocce e piante (forest_scatter.gd), così sentiero, torrente e radura
## coincidono sempre.
##
## Orientamento: +x est, +z sud. La casetta occupa x -4..4, z -0.6..6 (porta a sud
## in x 2.05..2.95). Il terreno scende piano da nord-ovest a sud-est: il torrente
## arriva da nord-ovest, passa una trentina di metri a sud della casetta e se ne va
## a sud-est. Il sentiero esce dalla porta, scende al torrente (guado con le pietre)
## e prosegue verso sud-est nel bosco. Tutto deterministico (stessi semi).

const VERTEX_SPACING := 0.5
const REGION_SIZE := 256 ## vertici per lato di una regione (128 m)
const REGIONS := 2 ## regioni per lato: 2 x 2 = 256 m x 256 m
const HALF := 128.0 ## il mondo va da -HALF a +HALF in x e in z
const GROUND_Y := -0.24 ## quota del terreno attorno alla casetta (vedi cabin_exterior.gd)
const SEED := 20261201

## Indici delle texture del terreno (Terrain3DTextureAsset id) e cartelle in
## res://assets/nature/terrain/
const TEX := {"foglie": 0, "aghi": 1, "fango": 2, "sentiero": 3, "erba": 4, "roccia": 5, "ghiaia": 6}

## Punti di controllo (x, z): poi lisciati con Catmull-Rom e increspati un poco.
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
## Quota del fondo del torrente all'inizio e alla fine (scende sempre).
const STREAM_BED_START := 5.5
const STREAM_BED_END := -9.0

var path: PackedVector2Array ## sentiero lisciato, un punto ogni ~0,5 m
var stream: PackedVector2Array ## torrente lisciato
var stream_len: PackedFloat32Array ## distanza lungo il torrente per ogni punto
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


## Rumore 2D in [-1, 1] a una certa scala (metri per "onda").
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


## Catmull-Rom con un passo di ~step metri, più un'increspatura laterale
## (rumore) di ampiezza `wiggle` metri: i sentieri veri non sono curve perfette.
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
	# increspatura perpendicolare, più forte lontano dagli estremi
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


# --- Campi di distanza (griglia di 1 m o 0,5 m) ---------------------------------

## Distanza dal sentiero e dal torrente per ogni cella di una griglia che copre il
## mondo, e quota del fondo del torrente vicino. Calcolata segmento per segmento
## solo entro `reach` metri (veloce anche in GDScript).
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


## Quota del fondo del torrente per ogni punto: segue il terreno di base (media
## su qualche metro) un metro più in basso, ma scende sempre (minimo progressivo),
## così l'acqua non risale mai.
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


## Per ogni segmento della linea, aggiorna le celle entro `reach`: distanza minima,
## valore interpolato (vals -> out_vals, se vals non è vuoto) e direzione (flow, se
## non è vuoto). Gli array si passano tipizzati: scrivere su una conversione
## ("as") ne farebbe una copia a ogni scrittura.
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


## Legge un campo in un punto del mondo (interpolazione bilineare).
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


# --- Forme del paesaggio --------------------------------------------------------------

## Distanza dal rettangolo della casetta (0 dentro), per la radura.
static func cabin_dist(x: float, z: float) -> float:
	var dx := maxf(maxf(-4.6 - x, x - 4.6), 0.0)
	var dz := maxf(maxf(-1.2 - z, z - 6.6), 0.0)
	return sqrt(dx * dx + dz * dz)


## Quanto si è "nella radura" (1 vicino alla casetta, 0 nel bosco), bordo irregolare.
func clearing(x: float, z: float) -> float:
	var d := cabin_dist(x, z)
	# la radura si allunga un po' verso sud (davanti alla porta) e verso il sentiero
	var r := 9.5 + 3.0 * n2(x, z, 11.0) + 2.5 * clampf(z / 12.0, 0.0, 1.0)
	return 1.0 - smoothstep(r - 3.0, r + 2.5, d)


## Quota "di base" del terreno, senza torrente, sentiero e radura.
func base_height(x: float, z: float) -> float:
	var trend := -0.032 * x - 0.03 * z
	var rolling := 3.2 * fbm(x, z, 70.0, 3) + 0.7 * fbm(x + 300.0, z, 18.0, 3) + 0.12 * fbm(x, z + 500.0, 4.0, 2)
	# colline sul bordo del mondo (il bosco finisce dietro una cresta, non contro un muro)
	var edge := maxf(absf(x), absf(z))
	var rim := smoothstep(78.0, 126.0, edge + 8.0 * n2(x, z, 23.0)) * (9.0 + 5.0 * n2(x, z, 40.0, 1))
	# un dosso a nord-ovest, dietro la casetta: lì crescono gli abeti
	var hill := 6.0 * exp(-((x + 45.0) * (x + 45.0) + (z + 55.0) * (z + 55.0)) / (2.0 * 32.0 * 32.0))
	return trend + rolling + rim + hill


## Quanto è "da abeti" un punto: in alto, a nord, a chiazze.
func spruce_weight(x: float, z: float, h: float) -> float:
	var high := smoothstep(1.0, 6.0, h)
	var north := smoothstep(10.0, -40.0, z)
	var patch := smoothstep(-0.1, 0.45, n2(x, z, 34.0, 1))
	return clampf(0.75 * high * (0.5 + 0.5 * north) + 0.5 * patch * north, 0.0, 1.0)
