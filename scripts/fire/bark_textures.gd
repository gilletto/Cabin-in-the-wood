extends RefCounted
## Photographic bark of the logs (CC0 textures in assets/textures/logs/<species>/)
## and small differences in the inner wood between logs of the same species.
##
## Like the piece on the bench, the photo shows only in the realistic graphic
## styles (F6: "Neutral realistic" and "Warm semi-realistic"); in the others the
## procedural bark stays. Textures are loaded once and shared.
## If a folder is missing the log stays procedural.

const TEX_DIR := "res://assets/textures/logs/"

## Per species: file, metres of bark per repetition (around, along the
## log: respects the photo's proportions), tint and how much of the moss
## green to remove. The tint moves the photo's average colour toward the species'.
const SETS := {
	"beech": {"name": "Bark005", "tile": Vector2(0.36, 0.18),
		"tint": Color(1.40, 1.36, 1.50), "desat": 0.65},
	"oak": {"name": "jolcham_oak_bark_01", "tile": Vector2(0.20, 0.40),
		"tint": Color(1.05, 1.02, 1.0), "desat": 0.35},
	"birch": {"name": "BirchBark01", "tile": Vector2(0.22, 0.44),
		"tint": Color(1.25, 1.24, 1.24), "desat": 0.3},
	"spruce": {"name": "Bark014", "tile": Vector2(0.26, 0.26),
		"tint": Color(0.95, 0.95, 0.98), "desat": 0.2},
}

## Warm cast of style 2, like the piece's bark (look_presets.gd).
const WARM_TINT := Color(1.10, 0.95, 0.80)

## Current graphic style (F6) and quality (F4): updated by fireplace.gd.
static var style := 0
static var quality := 1
static var _cache := {}


## How much the photo covers in the current style (0 = procedural bark).
static func photo_mix() -> float:
	return 1.0 if style == 1 or style == 2 else 0.0


## The three maps of a species ({} if missing).
static func textures(species: String) -> Dictionary:
	if _cache.has(species):
		return _cache[species]
	var out := {}
	var s: Dictionary = SETS.get(species, {})
	if not s.is_empty():
		var base := TEX_DIR + species + "/" + String(s.name)
		var alb := base + "_diff_1k.jpg"
		if ResourceLoader.exists(alb):
			out["albedo"] = load(alb)
			for k: String in ["nor_gl", "arm"]:
				var f := base + "_" + k + "_1k.jpg"
				if ResourceLoader.exists(f):
					out[k] = load(f)
	_cache[species] = out
	return out


## Puts (or removes) the photographic bark on a log material.
static func apply(m: ShaderMaterial, species: String, kindling: bool) -> void:
	var tex := textures(species)
	var mix := photo_mix()
	# kindling is finely split: no bark
	if tex.is_empty() or kindling:
		mix = 0.0
	m.set_shader_parameter("bark_tex_mix", mix)
	if mix <= 0.0:
		return
	var s: Dictionary = SETS[species]
	var tint: Color = s.tint
	if style == 2:
		tint = Color(tint.r * WARM_TINT.r, tint.g * WARM_TINT.g, tint.b * WARM_TINT.b)
	m.set_shader_parameter("bark_albedo", tex.albedo)
	m.set_shader_parameter("bark_normal", tex.get("nor_gl"))
	m.set_shader_parameter("bark_arm", tex.get("arm"))
	m.set_shader_parameter("bark_tile", s.tile)
	m.set_shader_parameter("bark_tint", Vector3(tint.r, tint.g, tint.b))
	m.set_shader_parameter("bark_desat", float(s.desat))
	# Low quality: colour only, like the piece's bark
	m.set_shader_parameter("bark_normal_strength", 0.0 if quality == 0 else 1.0)
	m.set_shader_parameter("bark_use_arm", 0.0 if quality == 0 else 1.0)


## Every tree grows in its own way: denser or wider rings, more or less
## wavy, wider or narrower sapwood, wood a bit lighter or darker,
## warmer or cooler. It depends only on the log's seed, so the pieces of
## a split log stay alike.
static func vary_interior(m: ShaderMaterial, sp: Dictionary, seed: int) -> void:
	var r := RandomNumberGenerator.new()
	r.seed = seed * 2654435761 + 12345
	var rings := float(sp.get("rings", 230.0)) * r.randf_range(0.65, 1.45)
	m.set_shader_parameter("ring_density", rings)
	m.set_shader_parameter("ring_wobble", 0.0025 * r.randf_range(0.4, 2.2))
	m.set_shader_parameter("sapwood_width", 0.012 * r.randf_range(0.5, 1.7))
	m.set_shader_parameter("fiber_strength", 0.14 * r.randf_range(0.7, 1.4))
	if not sp.has("early"):
		return
	var light := r.randf_range(0.88, 1.1)
	var warm := r.randf_range(-0.035, 0.035)
	# contrast between earlywood and latewood (more or less marked rings)
	var contrast := r.randf_range(0.7, 1.3)
	var early: Color = sp.early
	var late: Color = early.lerp(sp.late, contrast)
	m.set_shader_parameter("early_color", _shade(early, light, warm))
	m.set_shader_parameter("late_color", _shade(late, light, warm))
	m.set_shader_parameter("sap_color", _shade(sp.sap, light, warm * 0.5))
	var bl := r.randf_range(0.85, 1.15)
	m.set_shader_parameter("bark_color", _shade(sp.bark_color, bl, 0.0))
	m.set_shader_parameter("bark_dark", _shade(sp.bark_dark, bl, 0.0))


static func _shade(c: Color, light: float, warm: float) -> Color:
	return Color(clampf(c.r * light + warm, 0.0, 1.0), clampf(c.g * light, 0.0, 1.0),
			clampf(c.b * light - warm, 0.0, 1.0))
