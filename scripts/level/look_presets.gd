extends RefCounted
## Graphic styles compared (F6): the same place with four different "looks",
## so you can choose by eye on your own computer instead of by description.
##   0 Current               everything procedural, exactly as before (default)
##   1 Neutral realistic     CC0 textures at full strength, white lights (~5000 K), no color grade
##   2 Warm semi-realistic   tamed textures (softer relief, color brought closer to
##                           the procedural one), warm lights, light warm grade, glow
##   3 Stylized              no photos: flat soft colors, little relief, high ambient light
##
## What it touches: the Environments (the bench WorldEnvironment, the cabin camera
## environments), the cabin and bench lights (not the fire ones) and the
## ShaderMaterials of boards, wall logs, fireplace stones and the wood piece.
## It remembers the starting values and style 0 puts them all back as they were.
## The fireplace logs have their own photographic bark per species
## (scripts/fire/bark_textures.gd, only in styles 1 and 2): the fireplace governs them,
## not this file. The rug, the cloth and the objects (small jars, books, iron) stay
## procedural: the comparison is about boards, walls, stones and the piece on the bench.
## The forest outside (scripts/outdoor/) is always photographic: the style only chooses
## between neutral (1) and warm (2, also for 0 and 3) rendering, see forest.gd and outdoor_light.gd.
## It does not turn anything expensive on or off (ambient occlusion, fog, glow):
## those stay with the graphics quality (F4). The styles only change colors,
## intensities and the texture parameters.
## The carved wood inside always stays procedural (volumetric grain):
## the bark photo goes only on the outer surface of the rough piece.

const NAMES := ["Current", "Neutral realistic", "Warm semi-realistic", "Stylized"]
const TEX_DIR := "res://assets/textures/"

const SHADER_KINDS := {
	"res://shaders/planks.gdshader": "planks",
	"res://shaders/level/log_wall.gdshader": "logs",
	"res://shaders/fire/stone.gdshader": "stone",
	"res://shaders/wood_grain.gdshader": "wood",
}

## Average color (sRGB) of each photo, measured once on the downloaded files:
## the warm style uses it to bring the photo's tint closer to the procedural
## colors of each surface (the floor stays darker than the table, etc.).
const TEX_AVG := {
	"table": Color(0.325, 0.184, 0.082),
	"floor": Color(0.537, 0.345, 0.184),
	"trunks": Color(0.416, 0.384, 0.341),
	"stone": Color(0.435, 0.376, 0.318),
	"bark": Color(0.373, 0.337, 0.251),
}
## Meters of surface per photo repetition. Stone at 0.5 m: with stones of
## ~15 cm a wider repetition gives each one a smooth patch.
## The wall logs use LOG_TILE (1.5 m, with a different starting point for
## each log): the big cracks of rough_wood do not repeat at a fixed step.
const TILE := {"table": 1.0, "floor": 2.0, "trunks": 1.0, "stone": 0.5}
const LOG_TILE := 1.5
## wood_floor_worn ("floor") has 13 boards per repetition, first joint at v = 0.034:
## each of our boards uses ONE board of the photo (no double joints): our board
## is rescaled onto the central 84% of the photo's one (planks.gdshader), and the
## repetition along the grain has the same scale (width x 13 / 0.84).
const FLOOR_BOARDS := 13.0
const FLOOR_BOARD_PHASE := 0.034
## Bark: ~1 cm plates, no visible repetition on a 22 cm piece.
const BARK_TILE := 0.25
## How much the bark photo covers the procedural one (style 1, style 2).
const BARK_MIX := {1: 1.0, 2: 1.0}
## bark_brown_02 has gray-green moss patches: it is desaturated a bit (style 1)
## and in the warm style it is also tinted toward brown.
const BARK_DESAT := {1: 0.4, 2: 0.5}
const BARK_TINT := {1: Color(1.0, 1.0, 1.0), 2: Color(1.10, 0.95, 0.80)}

## Hand-made corrections per role, on top of the automatic calculation:
## - style 1: even "neutral" the photo goes toward indoor wood (rough_wood alone
##   is silver-gray like an outdoor barn; the floor too orange)
## - style 2: the table (wood_table_worn, dark mahogany with water stains) stays
##   at 70% over the procedural honey, with a less red tint; the logs a bit
##   warmer and lighter than the automatic calculation (next to the fire they looked dull)
const TINT_OVERRIDE := {
	1: {"trunks": Color(1.0, 0.90, 0.78), "floor": Color(0.85, 0.80, 0.76)},
	2: {"table": Color(1.10, 1.04, 0.96), "trunks": Color(1.14, 0.97, 0.76)},
}
const MIX_OVERRIDE := {2: {"table": 0.7}}
## Mortar between the logs: with the photographed (darker) wood the procedural cream
## becomes a series of light lines; it is lowered and warmed a bit.
const CHINK := {1: Color(0.52, 0.49, 0.44), 2: Color(0.50, 0.43, 0.35)}

const DETAIL_PARAMS := ["detail_albedo", "detail_normal", "detail_arm", "detail_mix", "detail_tile",
	"detail_normal_strength", "detail_use_arm", "detail_tint", "stylize"]
## Only planks.gdshader: boards already present in the photo and grain along V.
const PLANK_PARAMS := ["detail_boards", "detail_board_phase", "detail_grain_v"]
## Only log_wall.gdshader
const LOG_PARAMS := ["chink_color"]
const BARK_PARAMS := ["bark_albedo", "bark_normal", "bark_arm", "bark_tex_mix", "bark_tile",
	"bark_normal_strength", "bark_use_arm", "bark_tint", "bark_desat", "stylize"]
## Only colors and intensities: the switches (ssao_enabled, glow_enabled,
## volumetric_fog_enabled) belong to the graphics quality.
const ENV_PROPS := ["tonemap_exposure", "ambient_light_color", "ambient_light_energy",
	"adjustment_enabled", "adjustment_brightness", "adjustment_contrast", "adjustment_saturation",
	"adjustment_color_correction", "glow_intensity", "glow_bloom", "ssao_intensity",
	"volumetric_fog_density", "volumetric_fog_albedo", "background_color"]

## Light color temperatures (sRGB)
const K2700 := Color(1.0, 0.655, 0.36)
const K2900 := Color(1.0, 0.69, 0.42)
const K5000 := Color(1.0, 0.894, 0.808)
const K5500 := Color(1.0, 0.925, 0.871)
const SUN_GOLD := Color(1.0, 0.87, 0.7)

const STYLIZE := 0.85 ## how "stylized" in style 3 (0..1, the shaders' `stylize` uniform)
const SOFT_NORMAL := 0.6 ## relief of the photos in the warm style

static var _tex_cache := {}
static var _lut_cache := {}

var names: Array = NAMES
var current := 0
## Graphics quality (0 Low, 1 Medium, 2 High): in Low the photos are read only for
## color (no normal map or AO/roughness: one read per pixel instead of three).
var quality := 1

var _root: Node
var _envs := {} ## Environment -> {property: starting value}
var _lights := {} ## Light3D -> {role, color, energy, applied}
var _mats := {} ## ShaderMaterial -> {kind, role, orig, avg, applied, owners (WeakRefs of the nodes)}
var _pending: Array[Node] = []
var _flush_queued := false


## Starting style from the command line: --look=N (0..3), otherwise 0.
static func start_index_from_args() -> int:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--look="):
			return clampi(a.trim_prefix("--look=").to_int(), 0, NAMES.size() - 1)
	return 0


## Looks under `root` for environments, lights and materials and remembers their starting state.
## Call when the scene is ready (before changing style).
func setup(root: Node) -> void:
	_root = root
	scan()
	var tree := root.get_tree()
	if tree != null and not tree.node_added.is_connected(_on_node_added):
		tree.node_added.connect(_on_node_added)


## Manually adds an environment that is not on a camera or a WorldEnvironment.
func add_environment(env: Environment) -> void:
	_add_env(env)


## Goes over the tree again (for example after creating the fireplace).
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


## Call when the graphics quality changes (F4).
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


## Changes the "base" of environments and lights (for example the forest's time of day):
## puts the starting values back, calls `mutate`, remembers them as the new
## starting point and reapplies the current style. Materials are not touched.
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


## Name of the current style, translated (shown to the player).
func current_name() -> String:
	return TranslationServer.translate(NAMES[current])


## For tests: how many values differ from the starting ones (with style 0 it must be 0).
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


## For tests: how many things it governs (environments, lights, materials).
func summary() -> String:
	var roles := {}
	for m: ShaderMaterial in _mats:
		var r: String = _mats[m]["role"]
		roles[r] = int(roles.get(r, 0)) + 1
	return "%d environments, %d lights, %d materials %s" % [_envs.size(), _lights.size(), _mats.size(), roles]


# --- Discovery --------------------------------------------------------------------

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


## The fire lights (children of the fireplace) are governed by the simulation: not touched.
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
		role = "window" # cold twilight light from the windows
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
		# same material on another node (e.g. the piece's cut-outs)
		var owners: Array = _mats[sm]["owners"]
		for w: WeakRef in owners:
			if w.get_ref() == owner_node:
				return
		owners.append(weakref(owner_node))
		return
	var kind: String = SHADER_KINDS.get(sm.shader.resource_path, "")
	if kind == "":
		return
	# the fireplace logs (also the spare ones with the piece's grain)
	# come and go and burn: they stay procedural like real firewood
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


## Removes the materials that are no longer on any live node (thrown away pieces, burnt
## logs): so they do not stay in memory for the whole game.
func _prune_materials() -> void:
	for sm: ShaderMaterial in _mats.keys():
		var alive: Array = []
		for w: WeakRef in _mats[sm]["owners"]:
			var o: Variant = w.get_ref()
			if o != null and is_instance_valid(o):
				alive.append(w)
		if alive.is_empty():
			# put back as it was: if it reappears on a new node it restarts from the right values
			var orig: Dictionary = _mats[sm]["orig"]
			for p: String in orig:
				sm.set_shader_parameter(p, orig[p])
			_mats.erase(sm)
		else:
			_mats[sm]["owners"] = alive


## Which photo goes on which surface. Boards are recognized by the parameters with which
## cabin_builder.gd, workbench.tscn and the fireplace create them:
## - side-by-side boards (floor, ceiling, wall, door) -> floor;
##   the table top (seed 1) and the chair seat (seed 23) -> table
## - single boards: ceiling beams (seed 33) and fireplace beam (seed 3) -> trunks,
##   the rest (legs, shelves, frames, small table, chair) -> table
func _role(sm: ShaderMaterial, kind: String) -> String:
	match kind:
		"logs":
			return "trunks"
		"stone":
			return "stone"
		"wood":
			return "bark"
	var width := float(_param(sm, "plank_width", 0.125))
	var sd := float(_param(sm, "seed", 1.0))
	if width < 0.5:
		return "table" if sd in [1.0, 23.0] else "floor"
	return "trunks" if sd in [3.0, 33.0] else "table"


## Procedural average color of the surface (sRGB).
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


# Nodes that appear later (fireplace created later, logs, cut-outs): they receive
# the current style. The cut-outs use the piece's material, already registered.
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
	# materials assigned in the _ready of the new nodes arrive now
	_prune_materials()
	for m: ShaderMaterial in _mats:
		if int(_mats[m]["applied"]) != current:
			_apply_material(m)


# --- Application ------------------------------------------------------------------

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
			env.adjustment_color_correction = _lut("warm")
			env.glow_intensity = float(o["glow_intensity"]) * 1.25
			env.glow_bloom = maxf(float(o["glow_bloom"]), 0.02)
			# fog exists only in High (quality turns it on): here only denser and warmer
			env.volumetric_fog_density = float(o["volumetric_fog_density"]) * 1.4
			env.volumetric_fog_albedo = Color(0.95, 0.82, 0.68)
		3:
			env.ambient_light_color = amb.lerp(Color(0.78, 0.7, 0.64), 0.35)
			# soft but not washed out: the blacks stay (contrast and glow as before)
			env.ambient_light_energy = float(o["ambient_light_energy"]) * 1.2
			env.adjustment_enabled = true
			env.adjustment_brightness = 1.0
			env.adjustment_contrast = 1.0
			env.adjustment_saturation = 0.95
			env.adjustment_color_correction = _lut("pastel")
			env.ssao_intensity = float(o["ssao_intensity"]) * 0.6
			env.volumetric_fog_density = float(o["volumetric_fog_density"]) * 0.6


## The bench Sun's energy is governed by the cabin (it turns on at the bench): here only the color.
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
				energy *= 0.85 # there is more ambient light: shadows stay soft
	l.light_color = col
	if role != "sun":
		l.light_energy = energy
	o["applied"] = current


func _apply_material(m: ShaderMaterial) -> void:
	var info: Dictionary = _mats[m]
	info["applied"] = current
	var orig: Dictionary = info["orig"]
	for p: String in orig:
		# null removes the value and goes back to the shader's default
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
	# in Low only the photo's color: no normal map or AO/roughness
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
		if role == "floor":
			var width := float(_param(m, "plank_width", 0.16))
			m.set_shader_parameter("detail_boards", FLOOR_BOARDS)
			m.set_shader_parameter("detail_board_phase", FLOOR_BOARD_PHASE)
			m.set_shader_parameter("detail_tile", width * FLOOR_BOARDS / 0.84)
		elif role == "trunks":
			# rough_wood has the grain vertical in the image
			m.set_shader_parameter("detail_grain_v", true)


## Warm style: the photo's tint moves halfway toward the procedural one
## of the surface, then a bit warmer. It changes only the tint, not the brightness
## (otherwise the walls become darker and duller than in style 0).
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


# --- Resources (loaded only once) ---------------------------------------------------

## PBR photos from an assets/textures folder: {albedo, normal, arm}.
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
		push_warning("Graphic styles: no photo in " + dir)
	_tex_cache[folder] = out
	return out


## Color grade as a small 3D LUT, computed here (no files):
## "warm" = shadows barely lifted toward amber and cream-colored whites (less contrast);
## "pastel" = lifted blacks and dampened highlights, slightly less saturated.
static func _lut(kind: String) -> ImageTexture3D:
	if _lut_cache.has(kind):
		return _lut_cache[kind]
	const N := 24
	var lift := Vector3(0.03, 0.018, 0.0)
	var gain := Vector3(1.0, 0.98, 0.93)
	var desat := 0.0
	if kind == "pastel":
		lift = Vector3(0.015, 0.012, 0.012)
		gain = Vector3(0.98, 0.965, 0.94)
		desat = 0.05
	var images: Array[Image] = []
	for z in N:
		var img := Image.create_empty(N, N, false, Image.FORMAT_RGB8)
		for y in N:
			for x in N:
				# the color is read as a coordinate: texel i stands for (i + 0.5) / N
				var c := Vector3(x + 0.5, y + 0.5, z + 0.5) / float(N)
				var g := lift + c * (gain - lift)
				if desat > 0.0:
					var l := g.dot(Vector3(0.2126, 0.7152, 0.0722))
					g = g.lerp(Vector3(l, l, l), desat)
				img.set_pixel(x, y, Color(g.x, g.y, g.z))
		images.append(img)
	var tex := ImageTexture3D.new()
	if tex.create(Image.FORMAT_RGB8, N, N, N, false, images) != OK:
		push_warning("Graphic styles: unable to create the LUT " + kind)
		return null
	_lut_cache[kind] = tex
	return tex
