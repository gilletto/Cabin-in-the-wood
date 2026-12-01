extends Node3D
## Il bosco attorno alla casetta (scena scenes/bosco.tscn, generata da
## tools/bosco/genera_bosco.gd): il terreno Terrain3D è già nella scena; qui si
## aggiungono a ogni avvio alberi, rocce, piante e il torrente (forest_scatter.gd,
## sempre uguali: semi fissi), e si seguono qualità (F4), stile (F6) e ora (F7).

const Scatter := preload("res://scripts/outdoor/forest_scatter.gd")
const FIELDS := "res://scenes/bosco/campi.res"

## Caricamento: alberi vicini alla casetta preparati per l'ascia (fatti, totale).
signal loading_progress(done: int, total: int)
signal loaded
## Avanzamento complessivo del caricamento (0..1) e la fase in corso.
signal loading_step(fraction: float, phase: String)

var quality := 1
var loading_done := false
var look := 2
var time_index := 1
var scatter: Scatter
var terrain: Node3D


func _ready() -> void:
	terrain = get_node_or_null("Terrain3D")
	if terrain == null or Engine.is_editor_hint():
		return
	var fields := load(FIELDS) as Image
	if fields == null:
		push_warning("Bosco: manca " + FIELDS + " (rilancia tools/bosco/genera_bosco.gd)")
		return
	var q: Variant = get_parent().get("quality") if get_parent() != null else null
	quality = int(q) if q != null else 1
	# un fotogramma prima di cominciare: la schermata di caricamento fa in tempo ad apparire
	await get_tree().process_frame
	scatter = Scatter.new()
	scatter.begin(self, terrain, fields, quality)
	var st: Array = scatter.steps(self)
	for k in st.size():
		loading_step.emit(0.45 * k / st.size(), str(st[k][0]))
		await get_tree().process_frame
		(st[k][1] as Callable).call()
	scatter.finish_build()
	scatter.set_look(look)
	scatter.set_time(time_index)
	# gli alberi lontani (impostori): servono qualche fotogramma per le "foto"
	loading_step.emit(0.45, "Si fotografano gli alberi lontani")
	await scatter.bake_far(self, func(done: int, total: int) -> void:
		loading_step.emit(0.45 + 0.2 * done / maxf(total, 1.0), "Si fotografano gli alberi lontani"))
	scatter.set_look(look)
	# le copie dei modelli per l'ascia (lettura dalla scheda video, duplicazione):
	# ora, all'avvio, un modello per fotogramma; in gioco resta solo il lavoro leggero
	var files: Array = []
	for t: Dictionary in scatter.trees:
		if not t.get("young", false) and not files.has(t["file"]):
			files.append(t["file"])
	for fi in files.size():
		loading_step.emit(0.65 + 0.1 * fi / maxf(files.size(), 1.0), "Si preparano i modelli per l'ascia")
		FellingTree._model_cache(files[fi], scatter.tree_mesh(files[fi]))
		await get_tree().process_frame
	await _preload_near_cabin()
	loading_done = true
	loaded.emit()


## Il terreno segue la telecamera attiva (occhi del giocatore, telecamera delle
## transizioni, banco): i dettagli vicini sono sempre attorno a chi guarda.
func _process(delta: float) -> void:
	if terrain == null:
		return
	_update_preparation(delta)
	if not _shaking.is_empty():
		_update_shaking(delta)
	var cam := get_viewport().get_camera_3d()
	if cam != null and cam != _cam:
		_cam = cam
		terrain.call("set_camera", cam)
	# il rumore del torrente scivola verso il punto d'acqua più vicino a chi ascolta
	_sound_timer -= delta
	if cam != null and scatter != null and scatter.stream_sound != null and _sound_timer <= 0.0:
		_sound_timer = 0.2
		var target := scatter.nearest_stream_point(cam.global_position)
		var snd := scatter.stream_sound
		snd.global_position = target if snd.global_position.distance_to(target) > 8.0 \
			else snd.global_position.lerp(target, 0.5)


var _cam: Camera3D = null
var _sound_timer := 0.0


func set_quality(q: int) -> void:
	quality = q
	if scatter != null:
		scatter.set_quality(q)


## Fuori valgono solo gli stili realistici: 1 neutro, tutti gli altri caldo.
func set_look(i: int) -> void:
	look = 1 if i == 1 else 2
	if scatter != null:
		scatter.set_look(look)


func set_time(i: int) -> void:
	time_index = i
	if scatter != null:
		scatter.set_time(i)


# --- Alberi da abbattere (ascia) -------------------------------------------------------

const FellingTree := preload("res://scripts/felling/felling_tree.gd")

## Alberi "staccati" dal bosco per l'ascia: indice -> FellingTree.
var felling := {}
var _last_aimed := -1
## Area attorno al giocatore in cui gli alberi si preparano in sottofondo (solo
## col l'ascia in mano): raggio, quanti al massimo, raggio oltre cui si liberano.
const PREP_RADIUS := [8.0, 12.0, 16.0]
const PREP_MAX := [6, 10, 16]
const PREP_RELEASE := 6.0 ## metri in più del raggio prima di liberare
var prepare_enabled := false
var _prep_timer := 0.0


func tree_from_hit(collider: Object, shape_idx: int) -> int:
	if scatter == null:
		return -1
	return scatter.tree_from_hit(collider, shape_idx)


## Crea (o ritrova) l'albero da abbattere i, senza mostrarlo: si prepara in un
## thread, intanto resta disegnato l'albero del bosco.
func _ensure_tree(i: int) -> FellingTree:
	if felling.has(i):
		return felling[i]
	var t: Dictionary = scatter.trees[i]
	if t.get("young", false) or not t.has("xf"):
		return null # i giovani alberi: per ora no (troppo sottili per la tacca)
	t["index"] = i
	t["custom"] = scatter.instance_custom(i)
	var ft := FellingTree.new()
	ft.name = "Abbattimento_%d" % i
	add_child(ft)
	ft.setup(t, scatter.tree_mesh(t["file"]), scatter.tree_meta(t["file"]), terrain)
	# l'istanza del bosco sparisce solo quando il legno si vede, e torna se si nasconde
	ft.shown.connect(func() -> void: scatter.hide_tree(i))
	ft.fell.connect(func(_r: Dictionary) -> void: scatter.set_trunk_collision(i, false))
	ft.swept.connect(_on_swept.bind(i))
	felling[i] = ft
	return ft


## Gli alberi nella striscia dove si è posato il fusto vengono scossi (perdono foglie,
## schioccano i rami): a quelli vicini all'asse più forte.
signal tree_hit(world_point: Vector3, strength: float)
var _shaking := {} ## indice -> forza che cala


func _on_swept(base: Vector3, dir: Vector3, length: float, width: float, fallen: int) -> void:
	var d2 := Vector2(dir.x, dir.z).normalized()
	var b2 := Vector2(base.x, base.z)
	for i in scatter.trees.size():
		if i == fallen:
			continue
		var t: Dictionary = scatter.trees[i]
		var p: Vector2 = t["pos"]
		var rel := p - b2
		var along := rel.dot(d2)
		if along < 2.0 or along > length:
			continue
		var side := absf(rel.x * d2.y - rel.y * d2.x)
		if side > width:
			continue
		var amt := clampf(1.2 - side / width, 0.3, 1.0)
		_shaking[i] = amt
		scatter.set_tree_shake(i, amt)
		var top := Vector3(p.x, (t["xf"] as Transform3D).origin.y + 6.0, p.y)
		tree_hit.emit(top, amt)


func _update_shaking(delta: float) -> void:
	for i: int in _shaking.keys():
		var a: float = _shaking[i] - delta * 0.45
		if a <= 0.0:
			_shaking.erase(i)
			scatter.set_tree_shake(i, 0.0)
		else:
			_shaking[i] = a
			scatter.set_tree_shake(i, a)


## L'albero mirato con l'ascia: si mostra appena è pronto (lo scambio è
## invisibile). Gli altri mostrati ma mai colpiti tornano al bosco (meno disegno).
func activate_tree(i: int) -> FellingTree:
	var ft := _ensure_tree(i)
	if ft == null:
		return null
	ft.reveal()
	if _last_aimed != i:
		for j: int in felling:
			if j != i:
				var old: FellingTree = felling[j]
				if old.revealed and old.hits == 0 and old.state == "in_piedi":
					old.conceal()
					scatter.show_tree(j)
	_last_aimed = i
	return ft


## Gli alberi adulti più vicini alla casetta, quelli che si useranno per primi:
## preparati durante il caricamento (3 alla volta, in thread), e tenuti sempre.
const PRELOAD_COUNT := [6, 12, 20]
const PRELOAD_CENTER := Vector2(0.0, 3.0)
const PRELOAD_PARALLEL := 3


func _preload_near_cabin() -> void:
	var cand: Array = []
	for i in scatter.trees.size():
		var t: Dictionary = scatter.trees[i]
		if t.get("young", false) or not t.has("xf"):
			continue
		cand.append([(t["pos"] as Vector2).distance_to(PRELOAD_CENTER), i])
	cand.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var n := mini(int(PRELOAD_COUNT[clampi(quality, 0, 2)]), cand.size())
	var queue: Array = []
	for k in n:
		queue.append(cand[k][1])
	var running: Array = []
	var done := 0
	var t0 := Time.get_ticks_msec()
	loading_progress.emit(0, n)
	loading_step.emit(0.75, "Gli alberi vicini alla casetta si preparano all'ascia")
	while not queue.is_empty() or not running.is_empty():
		while running.size() < PRELOAD_PARALLEL and not queue.is_empty():
			var i: int = queue.pop_front()
			var ft := _ensure_tree(i)
			if ft == null:
				done += 1
				continue
			ft.set_meta("tenere", true)
			running.append(ft)
		await get_tree().process_frame
		for ft: FellingTree in running.duplicate():
			if ft.is_ready():
				running.erase(ft)
				done += 1
				loading_progress.emit(done, n)
				loading_step.emit(0.75 + 0.25 * done / maxf(n, 1.0), "Gli alberi vicini alla casetta si preparano all'ascia (%d/%d)" % [done, n])
	print("BOSCO: %d alberi vicini alla casetta pronti per l'ascia in %.1f s" % [n, (Time.get_ticks_msec() - t0) / 1000.0])


## Ogni mezzo secondo: prepara il prossimo albero dell'area (uno alla volta, il
## più vicino, preferendo quelli davanti), libera quelli lontani mai colpiti.
func _update_preparation(delta: float) -> void:
	_prep_timer -= delta
	if _prep_timer > 0.0 or scatter == null:
		return
	_prep_timer = 0.5
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var q := clampi(quality, 0, 2)
	var radius: float = PREP_RADIUS[q]
	var here := Vector2(cam.global_position.x, cam.global_position.z)
	var fwd3 := -cam.global_transform.basis.z
	var fwd := Vector2(fwd3.x, fwd3.z).normalized()
	# liberare: lontani e mai colpiti
	for j: int in felling.keys():
		var ft: FellingTree = felling[j]
		if not is_instance_valid(ft):
			felling.erase(j)
			continue
		var d := Vector2(ft.global_position.x, ft.global_position.z).distance_to(here)
		if d > radius + PREP_RELEASE and ft.hits == 0 and ft.is_ready() and j != _last_aimed and not ft.has_meta("tenere"):
			if ft.revealed:
				scatter.show_tree(j)
			ft.queue_free()
			felling.erase(j)
	if not prepare_enabled or not loading_done:
		return
	# uno alla volta: se uno si sta preparando, si aspetta
	for j: int in felling:
		if not (felling[j] as FellingTree).is_ready():
			return
	if felling.size() >= int(PREP_MAX[q]):
		return
	var best := -1
	var best_score := 1e9
	var trees: Array = scatter.trees
	for i in trees.size():
		if felling.has(i):
			continue
		var t: Dictionary = trees[i]
		if t.get("young", false) or not t.has("xf"):
			continue
		var p: Vector2 = t["pos"]
		var d := p.distance_to(here)
		if d > radius:
			continue
		# davanti conta di più: un albero alle spalle "vale" più lontano
		var ahead := fwd.dot((p - here) / maxf(d, 0.01))
		var score := d * (1.6 - 0.6 * ahead)
		if score < best_score:
			best_score = score
			best = i
	if best >= 0:
		_ensure_tree(best)


## Un albero in abbattimento vicino a un punto (per mirare al ceppo o al tronco
## quando la collisione del tronco non c'è più).
func felling_near(p: Vector3, radius: float) -> FellingTree:
	for i: int in felling:
		var ft: FellingTree = felling[i]
		if is_instance_valid(ft) and Vector2(ft.global_position.x - p.x, ft.global_position.z - p.z).length() < radius:
			return ft
	return null
