extends Node3D
## Il bosco attorno alla casetta (scena scenes/bosco.tscn, generata da
## tools/bosco/genera_bosco.gd): il terreno Terrain3D è già nella scena; qui si
## aggiungono a ogni avvio alberi, rocce, piante e il torrente (forest_scatter.gd,
## sempre uguali: semi fissi), e si seguono qualità (F4), stile (F6) e ora (F7).

const Scatter := preload("res://scripts/outdoor/forest_scatter.gd")
const FIELDS := "res://scenes/bosco/campi.res"

var quality := 1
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
	scatter = Scatter.new()
	scatter.build(self, terrain, fields, quality)
	scatter.set_look(look)
	# gli alberi lontani (impostori): servono qualche fotogramma per le "foto"
	await scatter.bake_far(self)
	scatter.set_look(look)


## Il terreno segue la telecamera attiva (occhi del giocatore, telecamera delle
## transizioni, banco): i dettagli vicini sono sempre attorno a chi guarda.
func _process(_delta: float) -> void:
	if terrain == null:
		return
	var cam := get_viewport().get_camera_3d()
	if cam != null and cam != _cam:
		_cam = cam
		terrain.call("set_camera", cam)


var _cam: Camera3D = null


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


# --- Alberi da abbattere (ascia) -------------------------------------------------------

const FellingTree := preload("res://scripts/felling/felling_tree.gd")

## Alberi "staccati" dal bosco per l'ascia: indice -> FellingTree.
var felling := {}
var _last_aimed := -1


func tree_from_hit(collider: Object, shape_idx: int) -> int:
	if scatter == null:
		return -1
	return scatter.tree_from_hit(collider, shape_idx)


## L'albero i diventa abbattibile: tolto dal MultiMesh, sostituito da un
## FellingTree (tronco SDF + modello). Se si mirava un altro albero non ancora
## colpito, quello torna com'era (così non restano alberi "staccati" a caso).
func activate_tree(i: int) -> FellingTree:
	if felling.has(i):
		_last_aimed = i
		return felling[i]
	# gli alberi guardati ma mai colpiti tornano al bosco (non restano in memoria)
	for j: int in felling.keys():
		var old: FellingTree = felling[j]
		if j != i and old.hits == 0 and old.is_ready():
			scatter.show_tree(j)
			old.queue_free()
			felling.erase(j)
	var t: Dictionary = scatter.trees[i]
	if t.get("young", false):
		return null # i giovani alberi: per ora no (troppo sottili per la tacca)
	t["index"] = i
	t["custom"] = scatter.instance_custom(i)
	var ft := FellingTree.new()
	ft.name = "Abbattimento_%d" % i
	add_child(ft)
	ft.setup(t, scatter.tree_mesh(t["file"]), scatter.tree_meta(t["file"]), terrain)
	# l'istanza del bosco sparisce solo quando il legno è pronto e si vede
	ft.shown.connect(func() -> void: scatter.hide_tree(i))
	ft.fell.connect(func(_r: Dictionary) -> void: scatter.set_trunk_collision(i, false))
	felling[i] = ft
	_last_aimed = i
	return ft


## Un albero in abbattimento vicino a un punto (per mirare al ceppo o al tronco
## quando la collisione del tronco non c'è più).
func felling_near(p: Vector3, radius: float) -> FellingTree:
	for i: int in felling:
		var ft: FellingTree = felling[i]
		if is_instance_valid(ft) and Vector2(ft.global_position.x - p.x, ft.global_position.z - p.z).length() < radius:
			return ft
	return null
