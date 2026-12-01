extends Node3D
## Il camino della casetta: muratura, griglia, sacca della legna, sedia, aree
## di interazione e i moduli del fuoco (simulazione GPU, combustione, braci,
## effetti, audio), ognuno caricato solo se il suo file esiste.
## Sistema locale: origine sulla faccia interna del muro al livello del
## pavimento, x attraverso la bocca, +z verso la stanza.
## La cabina usa: get_view_transform / get_seat_transform / get_stand_transform,
## enter_station / exit_station / station_input, ignite, set_time_scale,
## set_quality, is_lit, status_text, hints_text. I test usano
## take_log_from_bag / place_log / logs.

const HearthBuilder := preload("res://scripts/fire/hearth_builder.gd")
const FireStation := preload("res://scripts/fire/fire_station.gd")
const LogBag := preload("res://scripts/fire/log_bag.gd")
const BarkTextures := preload("res://scripts/fire/bark_textures.gd")
const Sfx := preload("res://scripts/fx/sfx.gd")
const PLANKS_SHADER := preload("res://shaders/planks.gdshader")
const WOOD_GRAIN_SHADER := preload("res://shaders/wood_grain.gdshader")

const FIRE_SIM_PATH := "res://scripts/fire/fire_sim.gd"
const COMBUSTION_PATH := "res://scripts/fire/combustion.gd"
const EMBER_BED_PATH := "res://scripts/fire/ember_bed.gd"
const FIRE_FX_PATH := "res://scripts/fire/fire_fx.gd"
const FIRE_AUDIO_PATH := "res://scripts/fire/fire_audio.gd"
const LOG_FACTORY_PATH := "res://scripts/fire/log_factory.gd"

const CHAIR_POS := Vector3(0.6, 0.0, 1.95)
const BAG_POS := Vector3(-1.0, 0.0, 0.36)
const TIME_SCALES: Array[float] = [1.0, 3.0, 10.0, 30.0]
const FEED_INTERVAL := 0.1        # emettitori alla simulazione GPU a 10 Hz
const SCAN_INTERVAL := 0.5        # ciocchi nuovi (pezzi spaccati) da registrare
const FIRELIGHTER_LIFE := 100.0   # s di tempo di gioco
const PILOT_KW := 2.0
const LAYER_FIREWOOD := 16
const MASK_FIREWOOD := 1 | 2 | 16

signal log_added(wood: RigidBody3D)
## Messaggio breve per il giocatore (la casetta lo mostra come avviso).
signal notice(text: String)

var quality := 1
var time_scale := 1.0
var fire_sim: Node3D
var combustion: Node
var ember_bed: Node3D
var fire_fx: Node3D
var fire_audio: Node3D
var station: Node
var bag: Node3D
var chair: Node3D
var hearth_area: Area3D
var chair_area: Area3D
var logs_root: Node3D
var sfx: Node
var rng := RandomNumberGenerator.new()
## false: niente LogFactory, ciocchi sostitutivi (cilindri) per i test
var use_factory := true

var _logs: Array[RigidBody3D] = []
var _registered := {}
var _feed_t := 0.0
var _scan_t := 0.0
var _hearth := {}
var _factory: Script
var _factory_checked := false
var _factory_has_params_for := false
var _firelighters: Array[Dictionary] = []
var _contact_cd := {}
var _flame_shader: Shader
## Luce di lavoro della postazione: col fuoco spento il focolare annerito è
## buio pesto e non si vede dove posare i ciocchi. Si spegne quando il fuoco
## basta a illuminare.
var _work_light: OmniLight3D
var _look_t := 0.0
var _look_style := 0 ## stile grafico (F6) con cui sono fatte le cortecce
const WORK_LIGHT_ENERGY := 0.45


func _ready() -> void:
	rng.randomize()
	if "--standin" in OS.get_cmdline_user_args():
		use_factory = false
	_hearth = HearthBuilder.build(self, quality)
	logs_root = Node3D.new()
	logs_root.name = "Logs"
	add_child(logs_root)
	sfx = Sfx.new()
	sfx.name = "FireSfx"
	add_child(sfx)
	_make_chair()
	_make_areas()
	_work_light = OmniLight3D.new()
	_work_light.name = "WorkLight"
	_work_light.light_color = Color(1.0, 0.86, 0.7)
	_work_light.light_energy = 0.0
	_work_light.light_specular = 0.15
	_work_light.omni_range = 2.2
	_work_light.omni_attenuation = 0.7
	_work_light.shadow_enabled = false
	_work_light.visible = false
	# davanti alla bocca, sotto l'architrave: entra nel focolare
	_work_light.position = Vector3(0.15, 0.78, HearthBuilder.FRONT_Z + 0.5)
	add_child(_work_light)
	bag = LogBag.new()
	bag.name = "LogBag"
	bag.position = BAG_POS
	add_child(bag)
	bag.fill(_make_deco_log, 5)
	_make_fire_modules()
	station = FireStation.new()
	station.name = "FireStation"
	add_child(station)
	station.setup(self)


func _make_fire_modules() -> void:
	var c := HearthBuilder.FIREBOX_CENTER
	fire_sim = _instance(FIRE_SIM_PATH) as Node3D
	if fire_sim:
		fire_sim.name = "FireSim"
		if "box_size" in fire_sim:
			fire_sim.set("box_size", HearthBuilder.SIM_BOX)
		fire_sim.position = c
		add_child(fire_sim)
	ember_bed = _instance(EMBER_BED_PATH) as Node3D
	if ember_bed:
		ember_bed.name = "EmberBed"
		ember_bed.position = c
		add_child(ember_bed)
		if ember_bed.has_method("setup"):
			ember_bed.call("setup", HearthBuilder.EMBER_SIZE)
	combustion = _instance(COMBUSTION_PATH)
	if combustion:
		combustion.name = "Combustion"
		add_child(combustion)
		if ember_bed and combustion.has_method("set_ember_bed"):
			combustion.call("set_ember_bed", ember_bed)
		if combustion.has_method("set_time_scale"):
			combustion.call("set_time_scale", time_scale)
		# scoppi, sfiati e crolli danno getti e sbuffi anche al gas simulato
		if fire_sim and fire_sim.has_method("on_fire_event") and combustion.has_signal("event"):
			combustion.connect("event", Callable(fire_sim, "on_fire_event"))
	fire_fx = _instance(FIRE_FX_PATH) as Node3D
	if fire_fx:
		fire_fx.name = "FireFX"
		fire_fx.position = c
		add_child(fire_fx)
		if fire_fx.has_method("setup"):
			fire_fx.call("setup", combustion, fire_sim, ember_bed)
	fire_audio = _instance(FIRE_AUDIO_PATH) as Node3D
	if fire_audio:
		fire_audio.name = "FireAudio"
		fire_audio.position = c + Vector3(0, 0.2, 0)
		add_child(fire_audio)
		if fire_audio.has_method("setup"):
			fire_audio.call("setup", combustion)
	set_quality(quality)


## Istanzia uno script opzionale solo se esiste ed è valido.
func _instance(path: String) -> Node:
	if not ResourceLoader.exists(path):
		return null
	var s := load(path) as Script
	if s == null or not s.can_instantiate():
		push_warning("Camino: %s non valido, salto il modulo" % path)
		return null
	return s.new() as Node


func _process(delta: float) -> void:
	_feed_t += delta
	if _feed_t >= FEED_INTERVAL:
		_feed_t = 0.0
		_feed_sim()
	_scan_t += delta
	if _scan_t >= SCAN_INTERVAL:
		_scan_t = 0.0
		_scan_logs()
	_update_firelighters(delta)
	_update_work_light(delta)
	_look_t += delta
	if _look_t >= 0.5:
		_look_t = 0.0
		_check_look()
	for k in _contact_cd.keys():
		_contact_cd[k] = float(_contact_cd[k]) - delta
		if _contact_cd[k] <= 0.0:
			_contact_cd.erase(k)


func _update_work_light(delta: float) -> void:
	if _work_light == null:
		return
	var want := 0.0
	if is_station_active():
		want = WORK_LIGHT_ENERGY * (1.0 - smoothstep(0.5, 5.0, hrr_kw()))
	_work_light.light_energy = lerpf(_work_light.light_energy, want, 1.0 - exp(-delta / 0.4))
	_work_light.visible = _work_light.light_energy > 0.005


func _feed_sim() -> void:
	if fire_sim == null:
		return
	var em: Array = []
	var ob: Array = []
	if combustion:
		if combustion.has_method("emitters"):
			em = combustion.call("emitters")
		if combustion.has_method("obstacles"):
			ob = combustion.call("obstacles")
	else:
		# senza modello di combustione la fiammella della diavolina si vede lo stesso
		for f in _firelighters:
			var life := 1.0 - float(f.age) / FIRELIGHTER_LIFE
			if life > 0.0:
				em.append({"pos": (f.node as Node3D).global_position + Vector3(0, 0.02, 0),
						"radius": 0.03, "fuel": 0.7 * life, "heat": 0.8 * life, "smoke": 0.05})
	if fire_sim.has_method("set_emitters"):
		fire_sim.call("set_emitters", em)
	if fire_sim.has_method("set_obstacles"):
		fire_sim.call("set_obstacles", ob)


# --- API per la cabina -------------------------------------------------------

## Vista della modalità FUOCO: ~1.15 m davanti alla bocca, ~0.85 m d'altezza,
## lo sguardo un po' in basso dentro il focolare.
func get_view_transform() -> Transform3D:
	var eye := to_global(Vector3(-0.15, 0.88, HearthBuilder.FRONT_Z + 1.15))
	var target := to_global(Vector3(-0.05, HearthBuilder.FLOOR_Y + 0.15, 0.28))
	return Transform3D(Basis.looking_at(target - eye, Vector3.UP), eye)


func get_view_fov() -> float:
	return 52.0


## Occhi di chi è seduto sulla sedia (~1.1 m), verso il fuoco.
func get_seat_transform() -> Transform3D:
	var eye := chair.to_global(Vector3(0.0, 1.1, 0.07))
	var target := to_global(Vector3(0.0, HearthBuilder.FLOOR_Y + 0.25, 0.3))
	return Transform3D(Basis.looking_at(target - eye, Vector3.UP), eye)


## Dove si ritrova il giocatore a piedi uscendo dal camino (piedi a terra,
## -Z della base verso il focolare): davanti alla lastra, a sinistra della sedia.
func get_stand_transform() -> Transform3D:
	var feet := to_global(Vector3(-0.35, 0.0, HearthBuilder.SLAB_Z + 0.6))
	var target := to_global(Vector3(0.0, 0.0, 0.3))
	var d := target - feet
	d.y = 0.0
	return Transform3D(Basis.looking_at(d.normalized(), Vector3.UP), feet)


func enter_station(cam: Camera3D) -> void:
	station.enter(cam)


func exit_station() -> void:
	station.exit()


func is_station_active() -> bool:
	return station != null and station.active


func station_input(event: InputEvent) -> bool:
	return station.handle_input(event)


func set_time_scale(s: float) -> void:
	time_scale = clampf(s, 0.1, 60.0)
	if combustion and combustion.has_method("set_time_scale"):
		combustion.call("set_time_scale", time_scale)


func set_time_index(i: int) -> void:
	set_time_scale(TIME_SCALES[clampi(i, 0, TIME_SCALES.size() - 1)])


func set_quality(q: int) -> void:
	quality = clampi(q, 0, 2)
	if _hearth.has("materials"):
		HearthBuilder.set_quality(_hearth.materials, quality)
	for n in [fire_sim, fire_fx, ember_bed, fire_audio]:
		if n and n.has_method("set_quality"):
			n.call("set_quality", quality)
	if BarkTextures.quality != quality:
		BarkTextures.quality = quality
		_refresh_bark()


## Lo stile grafico (F6) lo tiene la casetta (look_presets.gd): la corteccia
## fotografica dei ciocchi segue lo stesso stile del pezzo sul banco.
func _check_look() -> void:
	var cab := get_tree().current_scene
	if cab == null:
		return
	var looks: Variant = cab.get("looks")
	if looks == null or not (looks is Object) or not ("current" in looks):
		return
	var st := int(looks.current)
	if st != _look_style:
		_look_style = st
		BarkTextures.style = st
		_refresh_bark()


func _refresh_bark() -> void:
	for g in ["firewood", "firewood_deco"]:
		for n in get_tree().get_nodes_in_group(g):
			if n.has_method("refresh_bark"):
				n.call("refresh_bark")


func is_lit() -> bool:
	if combustion and combustion.has_method("is_lit") and combustion.call("is_lit"):
		return true
	for f in _firelighters:
		if float(f.age) < FIRELIGHTER_LIFE:
			return true
	return false


func hrr_kw() -> float:
	if combustion and combustion.has_method("hrr_kw"):
		return float(combustion.call("hrr_kw"))
	return 0.0


func status_text() -> String:
	var hrr := hrr_kw()
	var glow := 0.0
	if combustion and combustion.has_method("ember_glow"):
		glow = float(combustion.call("ember_glow"))
	var state := "spento"
	if hrr > 12.0:
		state = "vivace"
	elif hrr > 4.0:
		state = "acceso"
	elif hrr > 0.4:
		state = "debole"
	elif glow > 0.12:
		state = "braci"
	elif not _firelighters.is_empty():
		state = "si accende"
	var s := "Fuoco: %s" % state
	if hrr > 0.05:
		s += " · %d kW" % roundi(hrr)
	s += " · Tempo x%d" % roundi(time_scale)
	return s


## Aiuti in italiano. mode: "fire" (postazione), "seated" (sedia), "" = automatico.
func hints_text(mode := "") -> String:
	if mode == "":
		mode = "fire" if is_station_active() else "seated"
	if mode == "fire":
		if station and not station.hints_visible:
			return "H — aiuti"
		return "Clic sulla sacca — prendi un ciocco (Maiusc: legnetti)\n" \
				+ "Trascina un ciocco — spostalo (clic breve: resta in mano)\n" \
				+ "Rotella / Q E — gira · Maiusc+rotella — inclina · R — raddrizza\n" \
				+ "Tasto destro — lascia o rimetti nella sacca · Spazio — lancia piano\n" \
				+ "Alt+clic o rotella premuta — attizza · F — accendi\n" \
				+ "1-4 — velocità del tempo · tasto destro trascinato — guardati intorno\n" \
				+ "Legnetti sotto, due ciocchi vicini e uno di traverso sopra: da soli si spengono\n" \
				+ "H — nascondi aiuti · Esc — torna nella stanza"
	return "F — accendi · 1-4 — velocità del tempo · E / Esc — alzati"


func logs() -> Array:
	_prune()
	return _logs.duplicate()


# --- legna ---------------------------------------------------------------------

func _log_factory() -> Script:
	if not use_factory:
		return null
	if not _factory_checked:
		_factory_checked = true
		if ResourceLoader.exists(LOG_FACTORY_PATH):
			var s := load(LOG_FACTORY_PATH) as Script
			if s and s.can_instantiate():
				var names := {}
				for m in s.get_script_method_list():
					names[m.name] = true
				if names.has("make") and names.has("random_params"):
					_factory = s
					_factory_has_params_for = names.has("params_for")
	return _factory


## Parametri di un ciocco a caso dalla sacca; kind forza il tipo ("legnetto"...).
func random_params(kind := "") -> Dictionary:
	var lf := _log_factory()
	var p: Dictionary = {}
	if lf and kind != "" and _factory_has_params_for:
		# random_params rende i pezzi già pronti in background (sempre gli stessi
		# finché non si usano): se non sono del tipo chiesto, si fa quel tipo
		for i in 3:
			p = lf.call("random_params", rng)
			if String(p.get("kind", "")) == kind:
				return p
		return lf.call("params_for", kind, rng)
	for i in 80:
		p = lf.call("random_params", rng) if lf else _standin_params()
		if kind == "" or String(p.get("kind", "")) == kind:
			return p
	# mai cambiare solo l'etichetta: i parametri (e il pezzo pronto) sono di un altro tipo
	p = _standin_params()
	p["kind"] = kind
	return p


## Un ciocco nuovo (non ancora nell'albero).
func make_log(params := {}) -> RigidBody3D:
	if params.is_empty():
		params = random_params()
	var lf := _log_factory()
	if lf:
		var b: Variant = lf.call("make", params)
		if b is RigidBody3D:
			return b
	return _make_standin(params)


## Prende un ciocco dalla sacca: lo mette nell'albero appena sopra la bocca,
## registrato con la combustione. kind = "" a caso, "legnetto" per i legnetti.
func take_log_from_bag(kind := "") -> RigidBody3D:
	var b := make_log(random_params(kind))
	logs_root.add_child(b)
	var mouth: Vector3 = bag.mouth_position()
	var half := log_half_length(b)
	# esce in piedi dalla bocca, girato a caso
	var basis := Basis(Vector3.UP, rng.randf() * TAU) * Basis(Vector3.BACK, PI * 0.5 - 0.15)
	b.global_transform = Transform3D(basis, mouth + Vector3(0, half + 0.03, 0))
	b.linear_velocity = Vector3.ZERO
	b.angular_velocity = Vector3.ZERO
	_register_log(b)
	bag.rustle()
	sfx.play("shave", -20.0, 0.15)
	return b


## Posa un ciocco nel focolare (per i test): local_pos = centro voluto nel
## sistema del camino, yaw in gradi (0 = di traverso alla bocca, lungo x),
## pitch = inclinazione dell'asse. Lo cala dall'alto fino al contatto, così non
## compenetra niente, e lo lascia assestare con la gravità.
func place_log(wood: RigidBody3D, local_pos: Vector3, yaw_deg: float, pitch_deg := 0.0) -> void:
	if wood.get_parent() == null:
		logs_root.add_child(wood)
	_register_log(wood)
	if station.held_log() == wood:
		station.cancel_hold()
	var bl := Basis(Vector3.UP, deg_to_rad(yaw_deg)) * Basis(Vector3.BACK, deg_to_rad(pitch_deg))
	var bw := (global_basis * bl).orthonormalized()
	# girato attorno al suo asse nella posa più stabile (mezzi e quarti sulla
	# faccia piatta): se no si posano in bilico, si ribaltano e rotolano via
	if station.has_method("stable_basis"):
		bw = station.stable_basis(wood, bw)
	var p := to_global(local_pos)
	var land: Dictionary = station.find_landing(wood, bw, p, Vector3.ZERO)
	var com: Vector3 = land.com if land.ok else p
	wood.global_transform = Transform3D(bw, com + Vector3(0, 0.002, 0))
	wood.linear_velocity = Vector3.ZERO
	wood.angular_velocity = Vector3.ZERO
	wood.gravity_scale = 1.0
	wood.sleeping = false


## Rimette un ciocco nella sacca: scivola nella bocca e sparisce.
func return_log_to_bag(wood: RigidBody3D) -> void:
	_unregister_log(wood)
	wood.freeze = true
	wood.collision_layer = 0
	wood.collision_mask = 0
	var mouth: Vector3 = bag.mouth_position()
	var tw := create_tween()
	tw.tween_property(wood, "global_position", mouth + Vector3(0, 0.1, 0), 0.18)
	tw.tween_property(wood, "global_position", mouth - Vector3(0, 0.25, 0), 0.22)
	tw.tween_callback(wood.queue_free)
	bag.rustle()
	sfx.play("shave", -18.0, 0.15)


func log_half_length(b: Node3D) -> float:
	var p := log_params(b)
	var l := float(p.get("length", p.get("length_m", 0.0)))
	if l > 0.0:
		return l * 0.5
	return maxf(_local_aabb(b).size.x * 0.5, 0.05)


func log_params(b: Object) -> Dictionary:
	if b == null:
		return {}
	var p: Variant = b.get("params")
	if p is Dictionary:
		return p
	return b.get_meta("params", {})


## "Faggio · tondo · 28 cm" (+ stato).
func describe_log(b: RigidBody3D) -> String:
	var p := log_params(b)
	var lf := _log_factory()
	if lf and p.has("kind"):
		var t := String(lf.call("describe", p))
		if b.has_method("is_flaming") and b.call("is_flaming"):
			t += " · in fiamme"
		elif b.has_method("is_burning") and b.call("is_burning"):
			t += " · brace"
		return t
	var species := String(p.get("species", "legno"))
	var kind := String(p.get("kind", ""))
	var l := float(p.get("length", p.get("length_m", 0.0)))
	if l <= 0.0:
		l = _local_aabb(b).size.x
	var s := species.capitalize()
	if kind != "":
		s += " · " + kind
	s += " · %d cm" % roundi(l * 100.0)
	var extra: Array[String] = []
	if b.has_method("is_burning") and b.call("is_burning"):
		extra.append("in fiamme")
	elif float(p.get("moisture", 0.0)) >= 0.28:
		extra.append("umido")
	if not extra.is_empty():
		s += " · " + ", ".join(extra)
	return s


## Brucia o scotta: si prende con le molle.
func is_hot(b: RigidBody3D) -> bool:
	if b == null:
		return false
	if b.has_method("is_burning") and b.call("is_burning"):
		return true
	if b.has_method("mean_temp"):
		return float(b.call("mean_temp")) > 120.0
	return false


func _register_log(b: RigidBody3D) -> void:
	var id := b.get_instance_id()
	if _registered.has(id):
		return
	_registered[id] = true
	_logs.append(b)
	if combustion and combustion.has_method("register_log"):
		combustion.call("register_log", b)
	b.tree_exiting.connect(_on_log_exiting.bind(b), CONNECT_ONE_SHOT)
	b.contact_monitor = true
	b.max_contacts_reported = maxi(b.max_contacts_reported, 4)
	if not b.body_entered.is_connected(_on_log_contact):
		b.body_entered.connect(_on_log_contact.bind(b))
	log_added.emit(b)


func _unregister_log(b: RigidBody3D) -> void:
	var id := b.get_instance_id()
	if not _registered.has(id):
		return
	_registered.erase(id)
	_logs.erase(b)
	if is_instance_valid(combustion) and not combustion.is_queued_for_deletion() \
			and combustion.has_method("unregister_log"):
		combustion.call("unregister_log", b)


func _on_log_exiting(b: RigidBody3D) -> void:
	if is_instance_valid(station) and station.held_log() == b:
		station.cancel_hold()
	_unregister_log(b)


## I pezzi nati da una spaccatura (o ciocchi aggiunti da altri) entrano nel
## registro senza bisogno di avvisi espliciti.
func _scan_logs() -> void:
	_prune()
	for n in get_tree().get_nodes_in_group("firewood"):
		var b := n as RigidBody3D
		if b == null or _registered.has(b.get_instance_id()) or b.is_queued_for_deletion():
			continue
		if b.collision_layer == 0 or b.freeze:
			continue # decorazioni (sacca) o pezzi in uscita
		if not is_ancestor_of(b):
			continue
		_register_log(b)
	# caduti fuori dal mondo
	for b in _logs:
		if b.global_position.y < -2.0:
			b.queue_free()


func _prune() -> void:
	var keep: Array[RigidBody3D] = []
	for b in _logs:
		if is_instance_valid(b) and not b.is_queued_for_deletion():
			keep.append(b)
	_logs = keep


## Colpi di legno quando un ciocco tocca qualcosa con una certa velocità.
func _on_log_contact(other: Node, b: RigidBody3D) -> void:
	if not is_instance_valid(b):
		return
	var id := b.get_instance_id()
	if _contact_cd.has(id):
		return
	var v := b.linear_velocity.length() + b.angular_velocity.length() * 0.05
	if other is RigidBody3D:
		v = maxf(v, ((other as RigidBody3D).linear_velocity - b.linear_velocity).length())
	if v < 0.22:
		return
	_contact_cd[id] = 0.12
	var db := linear_to_db(clampf(v / 2.0, 0.05, 1.0)) - 6.0
	var cam := get_viewport().get_camera_3d()
	if cam:
		var d := cam.global_position.distance_to(b.global_position)
		db -= 20.0 * log(maxf(d, 1.0)) / log(10.0)
	var sound := "knock" if other is RigidBody3D or other is StaticBody3D else "tap"
	if other is StaticBody3D and HearthBuilder.in_firebox(to_local(b.global_position), 0.02) \
			and to_local(b.global_position).y < HearthBuilder.GRATE_TOP + 0.12:
		sound = "tap" # sulla griglia di ferro
	sfx.play(sound, db, 0.18)


func _local_aabb(b: Node3D) -> AABB:
	var aabb := AABB()
	var first := true
	for c in b.find_children("*", "GeometryInstance3D", true, false):
		var gi := c as GeometryInstance3D
		var xf := b.global_transform.affine_inverse() * gi.global_transform if b.is_inside_tree() \
				else gi.transform
		var a := xf * gi.get_aabb()
		aabb = a if first else aabb.merge(a)
		first = false
	return aabb


# --- accensione ----------------------------------------------------------------

## F: una diavolina sotto il ciocco più basso e più vicino al centro del
## focolare (o al centro della griglia se è vuota), che brucia per ~100 s.
func ignite() -> void:
	# una sola diavolina alla volta: un doppio F per sbaglio raddoppierebbe il
	# calore e falserebbe la prova della catasta
	for f in _firelighters:
		if float(f.age) < FIRELIGHTER_LIFE * 0.5:
			notice.emit("C'è già un accendifuoco acceso")
			return
	var spot := _ignite_spot()
	var world := to_global(spot)
	if combustion and combustion.has_method("ignite_pilot"):
		combustion.call("ignite_pilot", world + Vector3(0, 0.02, 0), PILOT_KW, FIRELIGHTER_LIFE)
	_spawn_firelighter(world)
	sfx.play("shave", -16.0, 0.3)


func _ignite_spot() -> Vector3:
	var best := Vector3(0.0, 0.0, HearthBuilder.FIREBOX_CENTER.z)
	var best_score := INF
	for b in logs():
		var lp := to_local(b.global_position)
		if not HearthBuilder.in_firebox(lp, -0.02):
			continue
		# i pezzi bassi, sottili (legnetti) e vicini al centro prendono prima
		var r := float(b.call("radius_avg")) if b.has_method("radius_avg") else 0.04
		var score := lp.y + 0.6 * Vector2(lp.x, lp.z - HearthBuilder.FIREBOX_CENTER.z).length() + 0.8 * r
		if score < best_score:
			best_score = score
			best = lp
	var x := clampf(best.x, -HearthBuilder.GRATE_HALF_X + 0.03, HearthBuilder.GRATE_HALF_X - 0.03)
	var z := clampf(best.z, HearthBuilder.GRATE_Z0 + 0.05, HearthBuilder.GRATE_Z1 - 0.06)
	# tra due sbarre, appoggiata sul fondo sotto la griglia
	var step := 2.0 * HearthBuilder.GRATE_HALF_X / (HearthBuilder.GRATE_BARS - 1)
	x = (floor((x + HearthBuilder.GRATE_HALF_X) / step) + 0.5) * step - HearthBuilder.GRATE_HALF_X
	return Vector3(x, HearthBuilder.FLOOR_Y + 0.011, z)


func _spawn_firelighter(world: Vector3) -> void:
	var node := Node3D.new()
	node.name = "Firelighter"
	add_child(node)
	node.global_position = world
	var cube := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.034, 0.022, 0.026)
	cube.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.86, 0.84, 0.78)
	mat.roughness = 0.8
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.45, 0.12)
	mat.emission_energy_multiplier = 0.0
	cube.material_override = mat
	cube.rotation.y = rng.randf_range(-0.4, 0.4)
	node.add_child(cube)
	var flame := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(0.05, 0.09)
	qm.center_offset = Vector3(0, 0.045, 0)
	flame.mesh = qm
	if _flame_shader == null:
		_flame_shader = Shader.new()
		_flame_shader.code = FLAME_CODE
	var fm := ShaderMaterial.new()
	fm.shader = _flame_shader
	fm.set_shader_parameter("seed", rng.randf() * 10.0)
	flame.material_override = fm
	flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	flame.position = Vector3(0, 0.008, 0)
	node.add_child(flame)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.62, 0.3)
	light.omni_range = 1.1
	light.light_energy = 0.0
	light.shadow_enabled = false
	light.position = Vector3(0, 0.07, 0.04)
	node.add_child(light)
	_firelighters.append({"node": node, "cube": cube, "mat": mat, "flame": fm, "light": light, "age": 0.0})


func _update_firelighters(delta: float) -> void:
	var t := Time.get_ticks_msec() * 0.001
	for i in range(_firelighters.size() - 1, -1, -1):
		var f: Dictionary = _firelighters[i]
		f.age = float(f.age) + delta * time_scale
		var age: float = f.age
		# accensione rapida, fiamma piena, poi si consuma e si spegne
		var k := clampf(age / 3.0, 0.0, 1.0) * (1.0 - smoothstep(FIRELIGHTER_LIFE * 0.75, FIRELIGHTER_LIFE, age))
		var remain := 1.0 - 0.8 * clampf(age / FIRELIGHTER_LIFE, 0.0, 1.0)
		var cube := f.cube as MeshInstance3D
		cube.scale = Vector3(remain * 0.4 + 0.6, remain, remain * 0.4 + 0.6)
		cube.position.y = -0.011 * (1.0 - remain)
		(f.mat as StandardMaterial3D).emission_energy_multiplier = 1.5 * k
		(f.mat as StandardMaterial3D).albedo_color = Color(0.86, 0.84, 0.78).lerp(Color(0.15, 0.12, 0.1), clampf(age / FIRELIGHTER_LIFE, 0.0, 1.0))
		(f.flame as ShaderMaterial).set_shader_parameter("strength", k)
		var flick := 0.85 + 0.1 * sin(t * 13.0 + i) + 0.05 * sin(t * 31.0)
		(f.light as OmniLight3D).light_energy = 0.5 * k * flick
		if age > FIRELIGHTER_LIFE + 2.0:
			(f.node as Node3D).queue_free()
			_firelighters.remove_at(i)


const FLAME_CODE := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
uniform float strength = 1.0;
uniform float seed = 0.0;
varying vec2 v_uv;
void vertex() {
	// cartellone che ruota solo attorno all'asse verticale
	vec3 up = vec3(0.0, 1.0, 0.0);
	vec3 right = normalize(cross(up, INV_VIEW_MATRIX[2].xyz));
	vec3 fwd = cross(right, up);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(vec4(right, 0.0), vec4(up, 0.0), vec4(fwd, 0.0), MODEL_MATRIX[3]);
	v_uv = UV;
}
void fragment() {
	float y = 1.0 - v_uv.y;
	float x = (v_uv.x - 0.5) * 2.0;
	float t = TIME * 1.0 + seed;
	x += 0.18 * y * sin(t * 9.0 + y * 7.0) + 0.08 * y * sin(t * 17.0 + y * 13.0);
	float h = 0.75 + 0.15 * sin(t * 6.3) + 0.1 * sin(t * 11.7);
	float w = 0.6 * sqrt(max(y, 0.0)) * (1.0 - smoothstep(0.2, h, y)) + 0.02;
	float d = abs(x) / w;
	float body = 1.0 - smoothstep(0.35, 1.0, d);
	body *= 1.0 - smoothstep(h * 0.7, h, y);
	float core = (1.0 - smoothstep(0.0, 0.6, d)) * (1.0 - smoothstep(0.1, h * 0.6, y));
	vec3 col = mix(vec3(1.0, 0.32, 0.06), vec3(1.0, 0.75, 0.38), core);
	col += vec3(0.15, 0.25, 0.9) * (1.0 - smoothstep(0.0, 0.12, y)) * body * 0.6;
	ALBEDO = col * body * strength * 3.0;
}
"""


# --- sedia, aree ---------------------------------------------------------------

func _make_chair() -> void:
	chair = Node3D.new()
	chair.name = "Chair"
	var target := Vector3(0.0, 0.0, 0.3)
	var d := target - CHAIR_POS
	d.y = 0.0
	chair.transform = Transform3D(Basis.looking_at(d.normalized(), Vector3.UP), CHAIR_POS)
	add_child(chair)
	var wood := ShaderMaterial.new()
	wood.shader = PLANKS_SHADER
	wood.set_shader_parameter("plank_width", 1.0)
	wood.set_shader_parameter("plank_offset", 0.5)
	wood.set_shader_parameter("light_color", Color(0.44, 0.3, 0.19))
	wood.set_shader_parameter("dark_color", Color(0.27, 0.18, 0.11))
	wood.set_shader_parameter("ring_density", 160.0)
	wood.set_shader_parameter("seed", 21.0)
	var seat_mat := wood.duplicate() as ShaderMaterial
	seat_mat.set_shader_parameter("plank_width", 0.148)
	seat_mat.set_shader_parameter("plank_offset", 0.0)
	seat_mat.set_shader_parameter("seed", 23.0)
	# fronte della sedia verso -Z locale, schienale verso +Z
	var seat_y := 0.45
	_part(chair, Vector3(0.0, seat_y - 0.02, 0.0), Vector3(0.48, 0.04, 0.44), Basis.IDENTITY, seat_mat)
	var vert := Basis(Vector3.BACK, PI * 0.5) # asse lungo X locale -> verticale
	var rake := Basis(Vector3.RIGHT, -0.07)
	for sx in [-1.0, 1.0]:
		_part(chair, Vector3(sx * 0.2, (seat_y - 0.04) * 0.5, -0.18), Vector3(seat_y - 0.04, 0.042, 0.042), vert, wood)
		# gamba posteriore + montante dello schienale, un po' inclinato all'indietro
		_part(chair, Vector3(sx * 0.2, 0.49, 0.2), Vector3(0.98, 0.046, 0.046), rake * vert, wood)
		# bracciolo e suo sostegno
		_part(chair, Vector3(sx * 0.235, 0.665, -0.005), Vector3(0.47, 0.03, 0.06), Basis(Vector3.UP, PI * 0.5), wood)
		_part(chair, Vector3(sx * 0.225, (seat_y + 0.65) * 0.5, -0.17), Vector3(0.2, 0.034, 0.034), vert, wood)
		# traversi laterali
		_part(chair, Vector3(sx * 0.2, 0.14, 0.01), Vector3(0.36, 0.026, 0.026), Basis(Vector3.UP, PI * 0.5), wood)
	for z in [-0.18, 0.2]:
		_part(chair, Vector3(0.0, 0.17, z), Vector3(0.36, 0.026, 0.026), Basis.IDENTITY, wood)
	for i in 3:
		var y := 0.6 + i * 0.12
		var z := 0.2 + (y - 0.49) * 0.07
		_part(chair, Vector3(0.0, y, z + 0.004), Vector3(0.38, 0.07 if i < 2 else 0.09, 0.02), rake, wood)
	var body := StaticBody3D.new()
	body.name = "ChairBody"
	body.collision_layer = 1
	body.collision_mask = 0
	chair.add_child(body)
	HearthBuilder._col_box(body, Vector3(0, seat_y * 0.5, 0.0), Vector3(0.5, seat_y, 0.46))
	HearthBuilder._col_box(body, Vector3(0, 0.75, 0.22), Vector3(0.5, 0.55, 0.06))


func _part(parent: Node3D, pos: Vector3, size: Vector3, basis: Basis, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.transform = Transform3D(basis, pos)
	parent.add_child(mi)
	return mi


func _make_areas() -> void:
	hearth_area = _area("HearthArea", "interact_fireplace", "E — Camino",
			Vector3(0.0, 0.72, HearthBuilder.FRONT_Z + 0.12), Vector3(1.75, 1.44, 0.6), self)
	chair_area = _area("ChairArea", "interact_chair", "E — Siediti",
			Vector3(0.0, 0.5, 0.02), Vector3(0.62, 1.0, 0.6), chair)


func _area(node_name: String, group: String, prompt: String, pos: Vector3, size: Vector3, parent: Node3D) -> Area3D:
	var a := Area3D.new()
	a.name = node_name
	a.collision_layer = 32
	a.collision_mask = 0
	a.monitoring = false
	a.monitorable = true
	a.add_to_group(group)
	a.set_meta("prompt", prompt)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	a.add_child(cs)
	a.position = pos
	parent.add_child(a)
	return a


# --- ciocchi sostitutivi (senza LogFactory) e decorazioni della sacca --------

## Decorazione per la sacca: con LogFactory un ciocco vero, congelato e senza
## collisioni; altrimenti la mesh del sostituto.
func _make_deco_log(i: int) -> Node3D:
	var r := RandomNumberGenerator.new()
	r.seed = 77 + i * 13
	var p := _standin_params(r)
	if i == 0:
		p.kind = "legnetto"
		p.diameter = 0.03
		p.length = 0.26
	var lf := _log_factory()
	if lf:
		var fp: Dictionary = lf.call("random_params", r)
		var b: Variant = lf.call("make", fp)
		if b is RigidBody3D:
			var rb := b as RigidBody3D
			rb.freeze = true
			rb.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
			rb.collision_layer = 0
			rb.collision_mask = 0
			rb.set_meta("deco", true)
			rb.add_to_group("firewood_deco")
			return rb
	var standin := _make_standin(p)
	var vis := Node3D.new()
	for c in standin.get_children():
		if c is MeshInstance3D:
			standin.remove_child(c)
			vis.add_child(c)
	standin.free()
	return vis


func _standin_params(r: RandomNumberGenerator = null) -> Dictionary:
	if r == null:
		r = rng
	var kinds := ["tondo", "tondo", "mezzo", "mezzo", "quarto", "quarto", "nodoso", "legnetto", "legnetto", "legnetto"]
	var species := ["faggio", "faggio", "quercia", "betulla", "abete"]
	var kind: String = kinds[r.randi() % kinds.size()]
	var p := {
		"kind": kind,
		"species": species[r.randi() % species.size()],
		"length": r.randf_range(0.2, 0.3) if kind == "legnetto" else r.randf_range(0.18, 0.38),
		"diameter": r.randf_range(0.022, 0.035) if kind == "legnetto" else r.randf_range(0.06, 0.14),
		"moisture": r.randf_range(0.3, 0.45) if r.randf() < 0.15 else r.randf_range(0.12, 0.2),
		"seed": r.randi() % 100000,
	}
	if kind == "tondo" or kind == "nodoso":
		p.diameter = minf(float(p.diameter), 0.11)
	return p


const SPECIES_LOOK := {
	"faggio": {"early": Color(0.8, 0.62, 0.45), "late": Color(0.66, 0.46, 0.3), "sap": Color(0.84, 0.68, 0.5),
			"bark": Color(0.45, 0.43, 0.4), "bark_dark": Color(0.2, 0.19, 0.18), "density": 690.0},
	"quercia": {"early": Color(0.72, 0.55, 0.36), "late": Color(0.5, 0.34, 0.2), "sap": Color(0.8, 0.66, 0.48),
			"bark": Color(0.27, 0.22, 0.17), "bark_dark": Color(0.08, 0.06, 0.05), "density": 750.0},
	"betulla": {"early": Color(0.88, 0.8, 0.66), "late": Color(0.78, 0.66, 0.5), "sap": Color(0.9, 0.84, 0.72),
			"bark": Color(0.86, 0.84, 0.8), "bark_dark": Color(0.14, 0.12, 0.11), "density": 640.0},
	"abete": {"early": Color(0.9, 0.78, 0.6), "late": Color(0.74, 0.54, 0.34), "sap": Color(0.92, 0.82, 0.66),
			"bark": Color(0.4, 0.3, 0.24), "bark_dark": Color(0.14, 0.1, 0.08), "density": 450.0},
}


## Ciocco sostitutivo: prisma convesso (tondo, mezzo, quarto, legnetto) con
## il materiale della venatura del banco. Stesso sistema locale dei ciocchi
## veri: asse lungo X, origine nel baricentro.
func _make_standin(p: Dictionary) -> RigidBody3D:
	var r := RandomNumberGenerator.new()
	r.seed = int(p.get("seed", 1))
	var kind := String(p.get("kind", "tondo"))
	var length := float(p.get("length", 0.3))
	var rad := float(p.get("diameter", 0.1)) * 0.5
	var look: Dictionary = SPECIES_LOOK.get(String(p.get("species", "faggio")), SPECIES_LOOK.faggio)
	# sezione nel piano (y, z), midollo in (0, 0)
	var poly := PackedVector2Array()
	var smooth: Array[bool] = []
	var bark_r := rad
	match kind:
		"mezzo":
			for i in 9:
				var a := PI * i / 8.0
				poly.append(Vector2(sin(a), cos(a)) * rad * r.randf_range(0.97, 1.03))
				smooth.append(true)
		"quarto":
			poly.append(Vector2.ZERO)
			smooth.append(false)
			for i in 6:
				var a := PI * 0.5 * i / 5.0
				poly.append(Vector2(sin(a), cos(a)) * rad * 1.15 * r.randf_range(0.97, 1.03))
				smooth.append(true)
			bark_r = rad * 1.15
		"legnetto":
			# stecca spaccata: un quarto sottile di un ciocco più grosso
			var rr := rad * 1.6
			var a0 := r.randf_range(0.0, 1.0)
			poly.append(Vector2(sin(a0), cos(a0)) * rr * 0.35)
			smooth.append(false)
			for i in 4:
				var a := a0 + 0.55 * i / 3.0
				poly.append(Vector2(sin(a), cos(a)) * rr)
				smooth.append(true)
			bark_r = rr
		_:
			var n := 14
			var wob := 0.07 if kind == "nodoso" else 0.03
			for i in n:
				var a := TAU * i / n
				poly.append(Vector2(sin(a), cos(a)) * rad * (1.0 + r.randf_range(-wob, wob)))
				smooth.append(true)
	# baricentro della sezione
	var area := 0.0
	var cen := Vector2.ZERO
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		var cr := a.x * b.y - b.x * a.y
		area += cr
		cen += (a + b) * cr
	area *= 0.5
	cen /= (6.0 * area)
	area = absf(area)
	for i in poly.size():
		poly[i] -= cen
	var pith := -cen
	var hl := length * 0.5
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n_poly := poly.size()
	for i in n_poly:
		var a := poly[i]
		var b := poly[(i + 1) % n_poly]
		var face_n := Vector3(0, (b - a).y, -(b - a).x).normalized()
		# normale verso l'esterno rispetto al baricentro
		var mid := (a + b) * 0.5
		if face_n.dot(Vector3(0, mid.x, mid.y)) < 0.0:
			face_n = -face_n
		var both := smooth[i] and smooth[(i + 1) % n_poly]
		var na := Vector3(0, a.x - pith.x, a.y - pith.y).normalized() if both else face_n
		var nb := Vector3(0, b.x - pith.x, b.y - pith.y).normalized() if both else face_n
		var p0 := Vector3(-hl, a.x, a.y)
		var p1 := Vector3(hl, a.x, a.y)
		var p2 := Vector3(hl, b.x, b.y)
		var p3 := Vector3(-hl, b.x, b.y)
		_tri(st, [p0, p1, p2], [na, na, nb], face_n)
		_tri(st, [p0, p2, p3], [na, nb, nb], face_n)
	for s in [-1.0, 1.0]:
		var nn := Vector3(s, 0, 0)
		for i in range(1, n_poly - 1):
			var a := Vector3(s * hl, poly[0].x, poly[0].y)
			var b := Vector3(s * hl, poly[i].x, poly[i].y)
			var c := Vector3(s * hl, poly[i + 1].x, poly[i + 1].y)
			_tri(st, [a, b, c], [nn, nn, nn], nn)
	var mat := ShaderMaterial.new()
	mat.shader = WOOD_GRAIN_SHADER
	mat.set_shader_parameter("pith_yz", pith)
	mat.set_shader_parameter("log_radius", bark_r)
	mat.set_shader_parameter("bark_thickness", 0.006 if kind != "legnetto" else 0.002)
	mat.set_shader_parameter("ring_density", 150.0 if kind != "legnetto" else 220.0)
	mat.set_shader_parameter("early_color", look.early)
	mat.set_shader_parameter("late_color", look.late)
	mat.set_shader_parameter("sap_color", look.sap)
	mat.set_shader_parameter("bark_color", look.bark)
	mat.set_shader_parameter("bark_dark", look.bark_dark)
	var body := RigidBody3D.new()
	body.name = "Ciocco"
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	body.add_child(mi)
	var pts := PackedVector3Array()
	for v in poly:
		pts.append(Vector3(-hl, v.x, v.y))
		pts.append(Vector3(hl, v.x, v.y))
	var shape := ConvexPolygonShape3D.new()
	shape.points = pts
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	var moist := float(p.get("moisture", 0.15))
	body.mass = maxf(area * length * float(look.density) * (1.0 + moist * 0.6), 0.02)
	body.collision_layer = LAYER_FIREWOOD
	body.collision_mask = MASK_FIREWOOD
	var pm := PhysicsMaterial.new()
	pm.friction = 0.75
	pm.bounce = 0.05
	body.physics_material_override = pm
	body.linear_damp = 0.1
	body.angular_damp = 0.8
	body.add_to_group("firewood")
	body.set_meta("params", p)
	body.set_meta("standin", true)
	return body


static func _tri(st: SurfaceTool, v: Array, n: Array, face_n: Vector3) -> void:
	# senso orario visto da fuori
	var a: Vector3 = v[0]
	var b: Vector3 = v[1]
	var c: Vector3 = v[2]
	var na: Vector3 = n[0]
	var nb: Vector3 = n[1]
	var nc: Vector3 = n[2]
	if (b - a).cross(c - a).dot(face_n) > 0.0:
		var t := b
		b = c
		c = t
		var tn := nb
		nb = nc
		nc = tn
	st.set_normal(na)
	st.add_vertex(a)
	st.set_normal(nb)
	st.add_vertex(b)
	st.set_normal(nc)
	st.add_vertex(c)
