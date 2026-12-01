extends RefCounted
## Stili grafici a confronto (F6): lo stesso posto con quattro "look" diversi,
## per scegliere a occhio sul proprio computer invece che a parole.
##   0 Attuale               tutto procedurale, esattamente come prima (predefinito)
##   1 Realistico neutro     texture CC0 a piena forza, luci bianche (~5000 K), niente viraggio
##   2 Semi-realistico caldo texture addomesticate (rilievo più morbido, colore avvicinato a
##                           quello procedurale), luci calde, viraggio caldo leggero, bagliore
##   3 Stilizzato            niente foto: colori piatti e morbidi, poco rilievo, ambiente alto
##
## Cosa tocca: gli Environment (WorldEnvironment del banco, ambienti delle telecamere
## della casetta), le luci della casetta e del banco (non quelle del fuoco) e i
## ShaderMaterial di assi, tronchi delle pareti, pietre del camino e legno del pezzo.
## Ricorda i valori di partenza e lo stile 0 li rimette tutti com'erano.
## I ciocchi del camino hanno la loro corteccia fotografica per specie
## (scripts/fire/bark_textures.gd, solo negli stili 1 e 2): li governa il camino,
## non questo file. Restano procedurali il tappeto, la stoffa e gli oggetti
## (vasetti, libri, ferro): il confronto riguarda assi, pareti, pietre e il pezzo sul banco.
## Il bosco fuori (scripts/outdoor/) è sempre fotografico: lo stile sceglie solo
## tra resa neutra (1) e calda (2, anche per 0 e 3), vedi forest.gd e outdoor_light.gd.
## Non accende né spegne niente di costoso (occlusione ambientale, nebbia, bagliore):
## quelli restano della qualità grafica (F4). Gli stili cambiano solo colori,
## intensità e i parametri delle texture.
## Il legno intagliato dentro resta sempre procedurale (venatura volumetrica):
## la foto della corteccia va solo sulla superficie esterna del pezzo grezzo.

const NAMES := ["Attuale", "Realistico neutro", "Semi-realistico caldo", "Stilizzato"]
const TEX_DIR := "res://assets/textures/"

const SHADER_KINDS := {
	"res://shaders/planks.gdshader": "planks",
	"res://shaders/level/log_wall.gdshader": "logs",
	"res://shaders/fire/stone.gdshader": "stone",
	"res://shaders/wood_grain.gdshader": "wood",
}

## Colore medio (sRGB) di ogni foto, misurato una volta sui file scaricati:
## serve allo stile caldo per avvicinare la tinta della foto ai colori
## procedurali di ogni superficie (il pavimento resta più scuro del tavolo, ecc.).
const TEX_AVG := {
	"tavolo": Color(0.325, 0.184, 0.082),
	"pavimento": Color(0.537, 0.345, 0.184),
	"tronchi": Color(0.416, 0.384, 0.341),
	"pietra": Color(0.435, 0.376, 0.318),
	"corteccia": Color(0.373, 0.337, 0.251),
}
## Metri di superficie per ogni ripetizione della foto. La pietra a 0,5 m: con
## pietre da ~15 cm una ripetizione più larga dà a ognuna una macchia liscia.
## I tronchi delle pareti usano LOG_TILE (1,5 m, con un punto di partenza diverso per
## ogni tronco): le crepe grandi di rough_wood non si ripetono a passo fisso.
const TILE := {"tavolo": 1.0, "pavimento": 2.0, "tronchi": 1.0, "pietra": 0.5}
const LOG_TILE := 1.5
## wood_floor_worn ("pavimento") ha 13 assi per ripetizione, prima fuga a v = 0,034:
## ogni asse nostra usa UNA asse della foto (niente fughe doppie): la nostra asse
## si riscala sull'84% centrale di quella della foto (planks.gdshader), e la
## ripetizione lungo la fibra ha la stessa scala (larghezza x 13 / 0,84).
const FLOOR_BOARDS := 13.0
const FLOOR_BOARD_PHASE := 0.034
## Corteccia: ~1 cm di placche, nessuna ripetizione visibile su un pezzo da 22 cm.
const BARK_TILE := 0.25
## Quanto la foto della corteccia copre quella procedurale (stile 1, stile 2).
const BARK_MIX := {1: 1.0, 2: 1.0}
## bark_brown_02 ha macchie di muschio grigio-verde: si desatura un po' (stile 1)
## e nello stile caldo si tinge anche verso il marrone.
const BARK_DESAT := {1: 0.4, 2: 0.5}
const BARK_TINT := {1: Color(1.0, 1.0, 1.0), 2: Color(1.10, 0.95, 0.80)}

## Correzioni fatte a mano per ruolo, sopra il calcolo automatico:
## - stile 1: anche "neutro" la foto va verso il legno d'interno (rough_wood da sola
##   è grigio-argento come un fienile all'aperto; il pavimento troppo arancione)
## - stile 2: il tavolo (wood_table_worn, mogano scuro con macchie d'acqua) resta
##   al 70% sopra il miele procedurale, con una tinta meno rossa; i tronchi un filo
##   più caldi e chiari del calcolo automatico (accanto al fuoco sembravano spenti)
const TINT_OVERRIDE := {
	1: {"tronchi": Color(1.0, 0.90, 0.78), "pavimento": Color(0.85, 0.80, 0.76)},
	2: {"tavolo": Color(1.10, 1.04, 0.96), "tronchi": Color(1.14, 0.97, 0.76)},
}
const MIX_OVERRIDE := {2: {"tavolo": 0.7}}
## Malta tra i tronchi: col legno fotografato (più scuro) la crema procedurale
## diventa una serie di righe chiare; si abbassa e si scalda un po'.
const CHINK := {1: Color(0.52, 0.49, 0.44), 2: Color(0.50, 0.43, 0.35)}

const DETAIL_PARAMS := ["detail_albedo", "detail_normal", "detail_arm", "detail_mix", "detail_tile",
	"detail_normal_strength", "detail_use_arm", "detail_tint", "stylize"]
## Solo planks.gdshader: assi già presenti nella foto e venatura lungo V.
const PLANK_PARAMS := ["detail_boards", "detail_board_phase", "detail_grain_v"]
## Solo log_wall.gdshader
const LOG_PARAMS := ["chink_color"]
const BARK_PARAMS := ["bark_albedo", "bark_normal", "bark_arm", "bark_tex_mix", "bark_tile",
	"bark_normal_strength", "bark_use_arm", "bark_tint", "bark_desat", "stylize"]
## Solo colori e intensità: gli interruttori (ssao_enabled, glow_enabled,
## volumetric_fog_enabled) sono della qualità grafica.
const ENV_PROPS := ["tonemap_exposure", "ambient_light_color", "ambient_light_energy",
	"adjustment_enabled", "adjustment_brightness", "adjustment_contrast", "adjustment_saturation",
	"adjustment_color_correction", "glow_intensity", "glow_bloom", "ssao_intensity",
	"volumetric_fog_density", "volumetric_fog_albedo", "background_color"]

## Temperature di colore delle luci (sRGB)
const K2700 := Color(1.0, 0.655, 0.36)
const K2900 := Color(1.0, 0.69, 0.42)
const K5000 := Color(1.0, 0.894, 0.808)
const K5500 := Color(1.0, 0.925, 0.871)
const SUN_GOLD := Color(1.0, 0.87, 0.7)

const STYLIZE := 0.85 ## quanto "stilizzato" nello stile 3 (0..1, uniform `stylize` degli shader)
const SOFT_NORMAL := 0.6 ## rilievo delle foto nello stile caldo

static var _tex_cache := {}
static var _lut_cache := {}

var names: Array = NAMES
var current := 0
## Qualità grafica (0 Bassa, 1 Media, 2 Alta): in Bassa le foto si leggono solo per
## il colore (niente normal map né AO/rugosità: una lettura per pixel invece di tre).
var quality := 1

var _root: Node
var _envs := {} ## Environment -> {proprietà: valore di partenza}
var _lights := {} ## Light3D -> {role, color, energy, applied}
var _mats := {} ## ShaderMaterial -> {kind, role, orig, avg, applied, owners (WeakRef dei nodi)}
var _pending: Array[Node] = []
var _flush_queued := false


## Stile di partenza dalla riga di comando: --look=N (0..3), altrimenti 0.
static func start_index_from_args() -> int:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--look="):
			return clampi(a.trim_prefix("--look=").to_int(), 0, NAMES.size() - 1)
	return 0


## Cerca sotto `root` ambienti, luci e materiali e ne ricorda lo stato di partenza.
## Da chiamare quando la scena è pronta (prima di cambiare stile).
func setup(root: Node) -> void:
	_root = root
	scan()
	var tree := root.get_tree()
	if tree != null and not tree.node_added.is_connected(_on_node_added):
		tree.node_added.connect(_on_node_added)


## Aggiunge a mano un ambiente che non sta su una telecamera o un WorldEnvironment.
func add_environment(env: Environment) -> void:
	_add_env(env)


## Ripassa l'albero (per esempio dopo aver creato il camino).
func scan() -> void:
	if _root == null:
		return
	_visit(_root)
	for n in _root.find_children("*", "", true, false):
		_visit(n)


func apply(index: int) -> void:
	current = posmod(index, NAMES.size())
	scan()
	for env: Environment in _envs:
		_apply_env(env)
	for l: Variant in _lights.keys():
		if not is_instance_valid(l):
			_lights.erase(l)
			continue
		_apply_light(l as Light3D)
	_prune_materials()
	for m: ShaderMaterial in _mats:
		_apply_material(m)


## Da chiamare quando cambia la qualità grafica (F4).
func set_quality(q: int) -> void:
	if q == quality:
		return
	quality = q
	if current == 1 or current == 2:
		_prune_materials()
		for m: ShaderMaterial in _mats:
			_apply_material(m)


func next() -> int:
	apply(current + 1)
	return current


## Cambia la "base" di ambienti e luci (per esempio l'ora del giorno del bosco):
## rimette i valori di partenza, chiama `mutate`, li ricorda come nuova
## partenza e riapplica lo stile corrente. I materiali non si toccano.
func rebase_lighting(mutate: Callable) -> void:
	for env: Environment in _envs:
		var o: Dictionary = _envs[env]
		for p: String in o:
			env.set(p, o[p])
	for l: Variant in _lights:
		if is_instance_valid(l):
			(l as Light3D).light_color = _lights[l]["color"]
			(l as Light3D).light_energy = _lights[l]["energy"]
	mutate.call()
	_envs.clear()
	_lights.clear()
	var keep := current
	current = 0
	scan()
	apply(keep)


func current_name() -> String:
	return NAMES[current]


## Per i test: quanti valori sono diversi da quelli di partenza (con lo stile 0 deve essere 0).
func count_differences() -> int:
	var n := 0
	for env: Environment in _envs:
		var o: Dictionary = _envs[env]
		for p: String in o:
			if env.get(p) != o[p]:
				n += 1
	for l: Variant in _lights:
		if is_instance_valid(l):
			var lo: Dictionary = _lights[l]
			if (l as Light3D).light_color != lo["color"] or (l as Light3D).light_energy != lo["energy"]:
				n += 1
	for m: ShaderMaterial in _mats:
		var orig: Dictionary = _mats[m]["orig"]
		for p: String in orig:
			if m.get_shader_parameter(p) != orig[p]:
				n += 1
	return n


## Per i test: quante cose governa (ambienti, luci, materiali).
func summary() -> String:
	var roles := {}
	for m: ShaderMaterial in _mats:
		var r: String = _mats[m]["role"]
		roles[r] = int(roles.get(r, 0)) + 1
	return "%d ambienti, %d luci, %d materiali %s" % [_envs.size(), _lights.size(), _mats.size(), roles]


# --- Scoperta ---------------------------------------------------------------------

func _visit(n: Node) -> void:
	if n is WorldEnvironment:
		_add_env((n as WorldEnvironment).environment)
	elif n is Camera3D:
		_add_env((n as Camera3D).environment)
	elif n is Light3D:
		_add_light(n as Light3D)
	if n is GeometryInstance3D:
		_add_geometry(n as GeometryInstance3D)


func _add_env(env: Environment) -> void:
	if env == null or _envs.has(env):
		return
	var o := {}
	for p: String in ENV_PROPS:
		o[p] = env.get(p)
	_envs[env] = o
	if current != 0:
		_apply_env(env)


## Le luci del fuoco (figlie del camino) le governa la simulazione: non si toccano.
func _add_light(l: Light3D) -> void:
	if _lights.has(l) or _under_fire(l):
		return
	var role := ""
	if l.name == "Sun" and l is DirectionalLight3D:
		role = "sun"
	elif l.name == "Lamp":
		role = "lamp"
	elif l.name == "LanternLight":
		role = "lantern"
	elif l is OmniLight3D and l.light_color.b > l.light_color.r:
		role = "window" # luce fredda del crepuscolo dalle finestre
	if role == "":
		return
	_lights[l] = {"role": role, "color": l.light_color, "energy": l.light_energy, "applied": 0}
	if current != 0:
		_apply_light(l)


func _under_fire(n: Node) -> bool:
	var p := n.get_parent()
	while p != null and p != _root:
		if p.name == "Fireplace" or p.has_method("ignite"):
			return true
		p = p.get_parent()
	return false


func _add_geometry(gi: GeometryInstance3D) -> void:
	_add_material(gi.material_override, gi)
	var mi := gi as MeshInstance3D
	if mi == null:
		return
	for s in mi.get_surface_override_material_count():
		_add_material(mi.get_surface_override_material(s), gi)
	if mi.mesh != null:
		for s in mi.mesh.get_surface_count():
			_add_material(mi.mesh.surface_get_material(s), gi)


func _add_material(m: Material, owner_node: GeometryInstance3D) -> void:
	var sm := m as ShaderMaterial
	if sm == null or sm.shader == null:
		return
	if _mats.has(sm):
		# stesso materiale su un altro nodo (es. i ritagli del pezzo)
		var owners: Array = _mats[sm]["owners"]
		for w: WeakRef in owners:
			if w.get_ref() == owner_node:
				return
		owners.append(weakref(owner_node))
		return
	var kind: String = SHADER_KINDS.get(sm.shader.resource_path, "")
	if kind == "":
		return
	# i ciocchi del camino (anche quelli di riserva con la venatura del pezzo)
	# vanno e vengono e bruciano: restano procedurali come la legna vera
	if kind == "wood" and _under_fire(owner_node):
		return
	var orig := {}
	var params: Array = BARK_PARAMS if kind == "wood" else DETAIL_PARAMS
	if kind == "planks":
		params = DETAIL_PARAMS + PLANK_PARAMS
	elif kind == "logs":
		params = DETAIL_PARAMS + LOG_PARAMS
	for p: String in params:
		orig[p] = sm.get_shader_parameter(p)
	_mats[sm] = {"kind": kind, "role": _role(sm, kind), "orig": orig, "avg": _proc_avg(sm, kind),
		"applied": 0, "owners": [weakref(owner_node)]}
	if current != 0:
		_apply_material(sm)


## Toglie i materiali che non sono più su nessun nodo vivo (pezzi buttati, ciocchi
## bruciati): così non restano in memoria per tutta la partita.
func _prune_materials() -> void:
	for sm: ShaderMaterial in _mats.keys():
		var alive: Array = []
		for w: WeakRef in _mats[sm]["owners"]:
			var o: Variant = w.get_ref()
			if o != null and is_instance_valid(o):
				alive.append(w)
		if alive.is_empty():
			# rimesso com'era: se ricompare su un nodo nuovo riparte dai valori giusti
			var orig: Dictionary = _mats[sm]["orig"]
			for p: String in orig:
				sm.set_shader_parameter(p, orig[p])
			_mats.erase(sm)
		else:
			_mats[sm]["owners"] = alive


## Quale foto va su quale superficie. Le assi si riconoscono dai parametri con cui
## le creano cabin_builder.gd, workbench.tscn e il camino:
## - assi affiancate (pavimento, soffitto, parete, porta) -> pavimento;
##   il piano del tavolo (seme 1) e la seduta della sedia (seme 23) -> tavolo
## - assi singole: travi del soffitto (seme 33) e trave del camino (seme 3) -> tronchi,
##   il resto (gambe, mensole, cornici, tavolino, sedia) -> tavolo
func _role(sm: ShaderMaterial, kind: String) -> String:
	match kind:
		"logs":
			return "tronchi"
		"stone":
			return "pietra"
		"wood":
			return "corteccia"
	var width := float(_param(sm, "plank_width", 0.125))
	var sd := float(_param(sm, "seed", 1.0))
	if width < 0.5:
		return "tavolo" if sd in [1.0, 23.0] else "pavimento"
	return "tronchi" if sd in [3.0, 33.0] else "tavolo"


## Colore medio procedurale della superficie (sRGB).
func _proc_avg(sm: ShaderMaterial, kind: String) -> Color:
	match kind:
		"planks":
			return (_col(_param(sm, "light_color")) + _col(_param(sm, "dark_color"))) * 0.5
		"logs":
			return (_col(_param(sm, "wood_light")) + _col(_param(sm, "wood_dark")) + _col(_param(sm, "wood_grey"))) / 3.0
		"stone":
			return (_col(_param(sm, "stone_a")) + _col(_param(sm, "stone_b")) + _col(_param(sm, "stone_c"))) / 3.0
	return Color.WHITE


func _param(sm: ShaderMaterial, p: String, fallback: Variant = null) -> Variant:
	var v: Variant = sm.get_shader_parameter(p)
	if v == null:
		v = RenderingServer.shader_get_parameter_default(sm.shader.get_rid(), p)
	return fallback if v == null else v


static func _col(v: Variant) -> Color:
	if v is Color:
		return v
	if v is Vector3:
		var w: Vector3 = v
		return Color(w.x, w.y, w.z)
	if v is Vector4:
		var w4: Vector4 = v
		return Color(w4.x, w4.y, w4.z)
	return Color(0.5, 0.5, 0.5)


# Nodi che compaiono dopo (camino creato più tardi, ciocchi, ritagli): ricevono
# lo stile corrente. I ritagli usano il materiale del pezzo, già registrato.
func _on_node_added(n: Node) -> void:
	if current == 0 or not (n is GeometryInstance3D or n is Light3D):
		return
	_pending.append(n)
	if not _flush_queued:
		_flush_queued = true
		_flush.call_deferred()


func _flush() -> void:
	_flush_queued = false
	var list := _pending
	_pending = []
	if _root == null or not is_instance_valid(_root):
		return
	for n in list:
		if is_instance_valid(n) and n.is_inside_tree() and _root.is_ancestor_of(n):
			_visit(n)
	# i materiali assegnati nel _ready dei nodi nuovi arrivano adesso
	_prune_materials()
	for m: ShaderMaterial in _mats:
		if int(_mats[m]["applied"]) != current:
			_apply_material(m)


# --- Applicazione -----------------------------------------------------------------

func _apply_env(env: Environment) -> void:
	var o: Dictionary = _envs[env]
	for p: String in o:
		env.set(p, o[p])
	var amb: Color = o["ambient_light_color"]
	match current:
		1:
			env.ambient_light_color = _desaturate(amb, 0.85)
			env.adjustment_enabled = true
			env.adjustment_brightness = 1.0
			env.adjustment_contrast = 1.0
			env.adjustment_saturation = 1.0
			env.adjustment_color_correction = null
			env.volumetric_fog_albedo = Color(0.8, 0.8, 0.8)
			env.background_color = _desaturate(o["background_color"], 0.7)
		2:
			env.ambient_light_color = amb.lerp(Color(0.74, 0.58, 0.44), 0.25)
			env.ambient_light_energy = float(o["ambient_light_energy"]) * 1.25
			env.adjustment_enabled = true
			env.adjustment_brightness = 1.0
			env.adjustment_contrast = 0.97
			env.adjustment_saturation = 0.98
			env.adjustment_color_correction = _lut("caldo")
			env.glow_intensity = float(o["glow_intensity"]) * 1.25
			env.glow_bloom = maxf(float(o["glow_bloom"]), 0.02)
			# la nebbia c'è solo in Alta (la accende la qualità): qui solo più densa e calda
			env.volumetric_fog_density = float(o["volumetric_fog_density"]) * 1.4
			env.volumetric_fog_albedo = Color(0.95, 0.82, 0.68)
		3:
			env.ambient_light_color = amb.lerp(Color(0.78, 0.7, 0.64), 0.35)
			# morbido ma non slavato: i neri restano (contrasto e bagliore come prima)
			env.ambient_light_energy = float(o["ambient_light_energy"]) * 1.2
			env.adjustment_enabled = true
			env.adjustment_brightness = 1.0
			env.adjustment_contrast = 1.0
			env.adjustment_saturation = 0.95
			env.adjustment_color_correction = _lut("pastello")
			env.ssao_intensity = float(o["ssao_intensity"]) * 0.6
			env.volumetric_fog_density = float(o["volumetric_fog_density"]) * 0.6


## L'energia del Sole del banco la governa la casetta (si accende al banco): qui solo il colore.
func _apply_light(l: Light3D) -> void:
	var o: Dictionary = _lights[l]
	var role: String = o["role"]
	var col: Color = o["color"]
	var energy: float = o["energy"]
	match current:
		1:
			match role:
				"sun":
					col = K5500
				"lamp", "lantern":
					col = K5000
				"window":
					col = col.lerp(Color(0.72, 0.76, 0.86), 0.5)
		2:
			match role:
				"sun":
					col = SUN_GOLD
				"lamp":
					col = K2900
				"lantern":
					col = K2700
					energy *= 1.05
		3:
			if role != "sun":
				energy *= 0.85 # c'è più luce ambiente: le ombre restano morbide
	l.light_color = col
	if role != "sun":
		l.light_energy = energy
	o["applied"] = current


func _apply_material(m: ShaderMaterial) -> void:
	var info: Dictionary = _mats[m]
	info["applied"] = current
	var orig: Dictionary = info["orig"]
	for p: String in orig:
		# null toglie il valore e torna a quello predefinito dello shader
		m.set_shader_parameter(p, orig[p])
	if current == 0:
		return
	if current == 3:
		m.set_shader_parameter("stylize", STYLIZE)
		return
	var role: String = info["role"]
	var tex := _textures(role)
	if not tex.has("albedo"):
		return
	var neutral := current == 1
	# in Bassa solo il colore della foto: niente normal map né AO/rugosità
	var low := quality <= 0
	var nstr := (1.0 if neutral else SOFT_NORMAL) if tex.has("normal") and not low else 0.0
	var use_arm := 1.0 if tex.has("arm") and not low else 0.0
	if info["kind"] == "wood":
		m.set_shader_parameter("bark_albedo", tex["albedo"])
		m.set_shader_parameter("bark_normal", tex.get("normal"))
		m.set_shader_parameter("bark_arm", tex.get("arm"))
		m.set_shader_parameter("bark_tex_mix", BARK_MIX.get(current, 1.0))
		m.set_shader_parameter("bark_tile", BARK_TILE)
		m.set_shader_parameter("bark_normal_strength", nstr)
		m.set_shader_parameter("bark_use_arm", use_arm)
		m.set_shader_parameter("bark_desat", BARK_DESAT.get(current, 0.0))
		m.set_shader_parameter("bark_tint", BARK_TINT.get(current, Color.WHITE))
		return
	var tint: Color = Color.WHITE if neutral else _warm_tint(info)
	tint = (TINT_OVERRIDE.get(current, {}) as Dictionary).get(role, tint)
	m.set_shader_parameter("detail_albedo", tex["albedo"])
	m.set_shader_parameter("detail_normal", tex.get("normal"))
	m.set_shader_parameter("detail_arm", tex.get("arm"))
	m.set_shader_parameter("detail_mix", (MIX_OVERRIDE.get(current, {}) as Dictionary).get(role, 1.0))
	m.set_shader_parameter("detail_tile", TILE.get(role, 0.5))
	m.set_shader_parameter("detail_normal_strength", nstr)
	m.set_shader_parameter("detail_use_arm", use_arm)
	m.set_shader_parameter("detail_tint", tint)
	if info["kind"] == "logs":
		m.set_shader_parameter("detail_tile", LOG_TILE)
		if CHINK.has(current):
			m.set_shader_parameter("chink_color", CHINK[current])
	elif info["kind"] == "planks":
		if role == "pavimento":
			var width := float(_param(m, "plank_width", 0.16))
			m.set_shader_parameter("detail_boards", FLOOR_BOARDS)
			m.set_shader_parameter("detail_board_phase", FLOOR_BOARD_PHASE)
			m.set_shader_parameter("detail_tile", width * FLOOR_BOARDS / 0.84)
		elif role == "tronchi":
			# rough_wood ha la venatura in verticale nell'immagine
			m.set_shader_parameter("detail_grain_v", true)


## Stile caldo: la tinta della foto si avvicina a metà strada a quella procedurale
## della superficie, poi un filo più calda. Cambia solo la tinta, non la luminosità
## (altrimenti le pareti diventano più scure e spente dello stile 0).
func _warm_tint(info: Dictionary) -> Color:
	var avg: Color = info["avg"]
	var ref: Color = TEX_AVG.get(info["role"], Color(0.5, 0.5, 0.5))
	var ratio := Color(
		clampf(avg.r / maxf(ref.r, 0.01), 0.45, 1.6),
		clampf(avg.g / maxf(ref.g, 0.01), 0.45, 1.6),
		clampf(avg.b / maxf(ref.b, 0.01), 0.45, 1.6))
	var t := Color.WHITE.lerp(ratio, 0.5)
	var lum := maxf(t.get_luminance(), 0.01)
	return Color(t.r / lum * 1.04, t.g / lum, t.b / lum * 0.90)


static func _desaturate(c: Color, amount: float) -> Color:
	var l := c.r * 0.2126 + c.g * 0.7152 + c.b * 0.0722
	return c.lerp(Color(l, l, l), amount)


# --- Risorse (caricate una volta sola) ----------------------------------------------

## Foto PBR di una cartella di assets/textures: {albedo, normal, arm}.
static func _textures(folder: String) -> Dictionary:
	if _tex_cache.has(folder):
		return _tex_cache[folder]
	var out := {}
	var dir := TEX_DIR + folder
	if DirAccess.dir_exists_absolute(dir):
		for f in DirAccess.get_files_at(dir):
			var file := f.trim_suffix(".import").trim_suffix(".remap")
			var low := file.to_lower()
			if not low.get_extension() in ["jpg", "jpeg", "png", "webp"]:
				continue
			var key := ""
			if "_diff" in low or "color" in low or "albedo" in low:
				key = "albedo"
			elif "nor_gl" in low or "normalgl" in low:
				key = "normal"
			elif "_arm" in low:
				key = "arm"
			if key == "" or out.has(key):
				continue
			var path := dir.path_join(file)
			if ResourceLoader.exists(path):
				var t := load(path) as Texture2D
				if t != null:
					out[key] = t
	if not out.has("albedo"):
		push_warning("Stili grafici: nessuna foto in " + dir)
	_tex_cache[folder] = out
	return out


## Viraggio come LUT 3D piccola, calcolata qui (niente file):
## "caldo" = ombre appena sollevate verso l'ambra e bianchi color crema (meno contrasto);
## "pastello" = neri sollevati e alte luci smorzate, un po' meno saturo.
static func _lut(kind: String) -> ImageTexture3D:
	if _lut_cache.has(kind):
		return _lut_cache[kind]
	const N := 24
	var lift := Vector3(0.03, 0.018, 0.0)
	var gain := Vector3(1.0, 0.98, 0.93)
	var desat := 0.0
	if kind == "pastello":
		lift = Vector3(0.015, 0.012, 0.012)
		gain = Vector3(0.98, 0.965, 0.94)
		desat = 0.05
	var images: Array[Image] = []
	for z in N:
		var img := Image.create_empty(N, N, false, Image.FORMAT_RGB8)
		for y in N:
			for x in N:
				# il colore si legge come coordinata: il texel i vale per (i + 0,5) / N
				var c := Vector3(x + 0.5, y + 0.5, z + 0.5) / float(N)
				var g := lift + c * (gain - lift)
				if desat > 0.0:
					var l := g.dot(Vector3(0.2126, 0.7152, 0.0722))
					g = g.lerp(Vector3(l, l, l), desat)
				img.set_pixel(x, y, Color(g.x, g.y, g.z))
		images.append(img)
	var tex := ImageTexture3D.new()
	if tex.create(Image.FORMAT_RGB8, N, N, N, false, images) != OK:
		push_warning("Stili grafici: impossibile creare la LUT " + kind)
		return null
	_lut_cache[kind] = tex
	return tex
