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
