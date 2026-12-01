extends RefCounted
## Corteccia fotografica dei ciocchi (texture CC0 in assets/textures/ciocchi/<specie>/)
## e piccole differenze del legno interno tra ciocchi della stessa specie.
##
## Come il pezzo sul banco, la foto si vede solo negli stili grafici realistici
## (F6: "Realistico neutro" e "Semi-realistico caldo"); negli altri resta la
## corteccia procedurale. Le texture si caricano una volta sola e si condividono.
## Se una cartella manca il ciocco resta procedurale.

const TEX_DIR := "res://assets/textures/ciocchi/"

## Per specie: file, metri di corteccia per ogni ripetizione (attorno, lungo il
## ciocco: rispetta le proporzioni della foto), tinta e quanto togliere del verde
## del muschio. La tinta porta il colore medio della foto verso quello della specie.
const SETS := {
	"faggio": {"name": "Bark005", "tile": Vector2(0.36, 0.18),
		"tint": Color(1.40, 1.36, 1.50), "desat": 0.65},
	"quercia": {"name": "jolcham_oak_bark_01", "tile": Vector2(0.20, 0.40),
		"tint": Color(1.05, 1.02, 1.0), "desat": 0.35},
	"betulla": {"name": "BirchBark01", "tile": Vector2(0.22, 0.44),
		"tint": Color(1.25, 1.24, 1.24), "desat": 0.3},
	"abete": {"name": "Bark014", "tile": Vector2(0.26, 0.26),
		"tint": Color(0.95, 0.95, 0.98), "desat": 0.2},
}

## Viraggio caldo dello stile 2, come la corteccia del pezzo (look_presets.gd).
const WARM_TINT := Color(1.10, 0.95, 0.80)

## Stile grafico corrente (F6) e qualità (F4): li aggiorna fireplace.gd.
static var style := 0
static var quality := 1
static var _cache := {}


## Quanto copre la foto nello stile corrente (0 = corteccia procedurale).
static func photo_mix() -> float:
	return 1.0 if style == 1 or style == 2 else 0.0


## Le tre mappe di una specie ({} se mancano).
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


## Mette (o toglie) la corteccia fotografica su un materiale di ciocco.
static func apply(m: ShaderMaterial, species: String, kindling: bool) -> void:
	var tex := textures(species)
	var mix := photo_mix()
	# i legnetti sono spaccati fini: niente corteccia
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
	# qualità Bassa: solo il colore, come la corteccia del pezzo
	m.set_shader_parameter("bark_normal_strength", 0.0 if quality == 0 else 1.0)
	m.set_shader_parameter("bark_use_arm", 0.0 if quality == 0 else 1.0)


## Ogni albero cresce a modo suo: anelli più fitti o più larghi, più o meno
## ondulati, alburno più o meno largo, legno un po' più chiaro o più scuro,
## più caldo o più freddo. Dipende solo dal seme del ciocco, così i pezzi di
## un ciocco spezzato restano uguali tra loro.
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
	# contrasto tra legno primaticcio e tardivo (anelli più o meno marcati)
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
