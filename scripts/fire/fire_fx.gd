extends Node3D
## Effetti attorno al fuoco, tutti guidati dai numeri della combustione (non da
## animazioni a giro): la luce che respira con la potenza del fuoco, la
## luce bassa delle braci, le scintille (flusso continuo + scoppi sugli eventi),
## le braci che salgono nella canna, sbuffi di vapore dalla legna umida, fumo
## e cenere sui crolli, e il tremolio dell'aria calda (qualità alta).
## Il nodo va messo con +Z locale verso la stanza (come il camino).

const SPARK_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
#include "res://shaders/fire/wood_common.gdshaderinc"
uniform float intensity = 7.0;
uniform float t_hot = 1750.0;
uniform float t_cold = 950.0;
uniform float twinkle = 0.0;
uniform float round_dot = 0.0;
varying float v_age;
varying float v_rand;
void vertex() {
	v_age = INSTANCE_CUSTOM.y;
	v_rand = fract(float(INSTANCE_ID) * 0.6180339);
}
void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	float streak = exp(-q.x * q.x * 7.0) * (1.0 - smoothstep(0.15, 1.0, abs(q.y)));
	float dot_ = exp(-dot(q, q) * 4.5);
	float shape = mix(streak, dot_, round_dot);
	float age = clamp(v_age, 0.0, 1.0);
	// si raffredda volando: dal giallo-bianco al rosso cupo, poi si spegne
	float tk = mix(t_hot, t_cold, pow(age, 0.6)) * (0.92 + 0.16 * v_rand);
	float life = (1.0 - smoothstep(0.65, 1.0, age)) * smoothstep(0.0, 0.04, age);
	float tw = 1.0 + twinkle * (0.6 * sin(TIME * (9.0 + 13.0 * v_rand) + v_rand * 40.0) - 0.2);
	float rad = pow(tk / t_hot, 6.0);
	ALBEDO = wc_blackbody(tk) * intensity * rad * life * tw;
	ALPHA = shape;
}
"""

const PUFF_SHADER := """
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, shadows_disabled, specular_disabled;
#include "res://shaders/fire/wood_common.gdshaderinc"
uniform vec3 tint : source_color = vec3(0.85, 0.85, 0.85);
uniform float opacity = 0.35;
uniform float hot_glow = 0.0;
varying float v_age;
varying float v_rand;
void vertex() {
	v_age = INSTANCE_CUSTOM.y;
	v_rand = fract(float(INSTANCE_ID) * 0.7548776);
}
void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	float age = clamp(v_age, 0.0, 1.0);
	float n = wc_fbm(vec3(q * 1.8, v_rand * 7.0 + age * 1.5));
	float r = length(q) + (n - 0.5) * 0.7;
	float a = 1.0 - smoothstep(0.15, 0.95, r);
	a *= smoothstep(0.0, 0.12, age) * (1.0 - smoothstep(0.35, 1.0, age));
	ALBEDO = tint * (0.85 + 0.3 * n);
	ALPHA = clamp(a * opacity, 0.0, 1.0);
	BACKLIGHT = tint * 0.35;
	EMISSION = vec3(1.0, 0.35, 0.08) * hot_glow * (1.0 - age) * a;
}
"""

const FLAKE_SHADER := """
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
#include "res://shaders/fire/wood_common.gdshaderinc"
varying float v_age;
varying float v_rand;
void vertex() {
	v_age = INSTANCE_CUSTOM.y;
	v_rand = fract(float(INSTANCE_ID) * 0.5698403);
}
void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	float n = wc_vnoise(vec3(q * 3.0, v_rand * 11.0));
	float a = 1.0 - smoothstep(0.45, 0.75, length(q) + (n - 0.5) * 0.6);
	float age = clamp(v_age, 0.0, 1.0);
	a *= 1.0 - smoothstep(0.7, 1.0, age);
	ALBEDO = mix(vec3(0.35, 0.34, 0.33), vec3(0.72, 0.7, 0.67), n);
	ALPHA = a;
	ROUGHNESS = 1.0;
	BACKLIGHT = vec3(0.4);
	// appena staccati sono ancora braci: si spengono in volo
	EMISSION = wc_ember_emission(mix(820.0, 380.0, smoothstep(0.0, 0.35, age))) * a * step(0.45, v_rand);
}
"""

const SHIMMER_SHADER := """
shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
#include "res://shaders/fire/wood_common.gdshaderinc"
uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
uniform float strength = 0.0;
void vertex() {
	// rivolto sempre alla camera, ruota solo attorno all'asse verticale
	vec3 up = vec3(0.0, 1.0, 0.0);
	vec3 to_cam = normalize(INV_VIEW_MATRIX[3].xyz - MODEL_MATRIX[3].xyz);
	vec3 right = normalize(cross(up, to_cam));
	vec3 fwd = cross(right, up);
	mat4 bb = mat4(vec4(right, 0.0), vec4(up, 0.0), vec4(fwd, 0.0), MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = VIEW_MATRIX * bb * mat4(vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
			vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0), vec4(0.0, 0.0, 1.0, 0.0), vec4(0.0, 0.0, 0.0, 1.0));
}
void fragment() {
	vec2 uv = UV;
	// più forte in basso (sopra le fiamme), sfuma ai bordi e in alto
	float fade = sin(uv.x * PI) * smoothstep(0.0, 0.45, uv.y) * (1.0 - smoothstep(0.85, 1.0, uv.y));
	vec3 nq = vec3(uv.x * 7.0, uv.y * 5.0 + TIME * 2.2, TIME * 0.6);
	vec2 off = vec2(wc_vnoise(nq), wc_vnoise(nq + 17.0)) - 0.5;
	off += 0.5 * (vec2(wc_vnoise(nq * 2.1 + 5.0), wc_vnoise(nq * 2.1 + 9.0)) - 0.5);
	vec2 px = 1.0 / vec2(textureSize(screen_tex, 0));
	vec2 suv = SCREEN_UV + off * strength * fade * px * 6.0;
	ALBEDO = textureLod(screen_tex, suv, 0.0).rgb;
	ALPHA = smoothstep(0.0, 0.05, fade * strength);
}
"""

const FLAME_COLOR := Color(1.0, 0.56, 0.24)   # ~1900 K
const EMBER_COLOR := Color(1.0, 0.38, 0.11)   # ~1500 K
const BURST_POOL := 6
const PUFF_POOL := 5

## Guadagno complessivo delle luci (da tarare nella scena vera).
@export var light_gain := 1.0
## Dove sta il fuoco quando la combustione non dà ancora un centro (locale al
## nodo, che il camino mette al centro del focolare).
@export var hearth_center_local := Vector3(0.0, 0.15, 0.0)
## Quota massima della luce sopra il nodo: resta sotto l'architrave della bocca
## (altrimenti la trave le fa ombra su tutta la stanza).
@export var light_max_height := 0.62

var quality := 1
## La luce segue il pennacchio di qualche cm (ombre che si muovono). Costa un
## aggiornamento della mappa d'ombra a ogni fotogramma.
var light_motion := true
## Per i test senza combustione: se >= 0 sostituiscono i valori letti.
var demo_hrr := -1.0
var demo_glow := -1.0

var light: OmniLight3D
var glow_light: OmniLight3D

var _comb: Object
var _sim: Object
var _bed: Node3D
var _sparks: GPUParticles3D
var _floaters: GPUParticles3D
var _bursts: Array[GPUParticles3D] = []
var _flakes: Array[GPUParticles3D] = []
var _steam: Array[GPUParticles3D] = []
var _smoke: Array[GPUParticles3D] = []
var _shimmer: MeshInstance3D
var _shimmer_mat: ShaderMaterial
var _next_burst := 0
var _next_puff := 0
var _next_smoke := 0
var _noise := FastNoiseLite.new()
var _t := 0.0
var _hrr := 0.0
var _glow := 0.0
var _centroid := Vector3.ZERO
var _top := 0.0
var _have_centroid := false
var _burst_budget := 0.0
var _puff_budget := 0.0


func _ready() -> void:
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 1.0
	_noise.seed = randi()
	_build()
	set_quality(quality)


## Collega la combustione (combustion.gd), la simulazione (fire_sim.gd) e il
## letto di braci (ember_bed.gd). Tutti facoltativi.
func setup(combustion: Object, fire_sim: Object = null, ember_bed: Node3D = null) -> void:
	_comb = combustion
	_sim = fire_sim
	_bed = ember_bed
	if _comb != null and _comb.has_signal("event"):
		var cb := Callable(self, "_on_event")
		if not _comb.is_connected("event", cb):
			_comb.connect("event", cb)
	if _bed != null:
		for sig in ["stirred", "event"]:
			if _bed.has_signal(sig):
				var cb2 := Callable(self, "_on_bed_signal")
				if not _bed.is_connected(sig, cb2):
					_bed.connect(sig, cb2)


func set_quality(q: int) -> void:
	quality = clampi(q, 0, 2)
	if light == null:
		return
	# niente ombre PCSS (light_size): misurate ~4 ms sull'iGPU da vicino;
	# la sfocatura del filtro basta. In bassa la luce sta ferma (la mappa
	# d'ombra non va ridisegnata a ogni fotogramma).
	light.shadow_enabled = true
	# sempre il cubo: il doppio paraboloide deforma i quadrilateri grandi
	# (pareti, lastra, gola del camino) e disegna strisce di luce sulle pareti,
	# un arco falso sul focolare e macchie sul soffitto. In Bassa la luce si
	# sposta solo a scatti (vedi _update_lights): la mappa d'ombra si ridisegna
	# di rado e il cubo costa quasi come il paraboloide.
	light.omni_shadow_mode = OmniLight3D.SHADOW_CUBE
	light.light_size = 0.0
	light.shadow_blur = 2.0 if quality > 0 else 1.2
	light_motion = quality > 0
	_sparks.amount = [10, 18, 28][quality]
	_floaters.amount = [4, 7, 10][quality]
	for b in _bursts:
		b.amount = [16, 28, 40][quality]
	_shimmer.visible = quality == 2


## Scoppio di scintille in un punto (forza 0..1). kind: "pop", "collapse", "stir".
func burst(pos: Vector3, strength := 0.5, kind := "pop") -> void:
	if _burst_budget < 1.0:
		return
	_burst_budget -= 1.0
	var b := _bursts[_next_burst]
	_next_burst = (_next_burst + 1) % _bursts.size()
	b.global_position = pos
	var big := kind == "collapse" or kind == "stir"
	var pm := b.process_material as ParticleProcessMaterial
	pm.initial_velocity_max = 2.6 if big else 2.0
	b.amount_ratio = clampf(0.2 + strength * (1.0 if big else 0.8), 0.15, 1.0)
	b.restart()
	if big:
		_spawn_flakes(pos, strength)


## Sbuffo di vapore (legna umida che sfrigola).
func steam(pos: Vector3, strength := 0.5) -> void:
	if _puff_budget < 1.0:
		return
	_puff_budget -= 1.0
	var s := _steam[_next_puff]
	_next_puff = (_next_puff + 1) % _steam.size()
	s.global_position = pos + Vector3(0.0, 0.02, 0.0)
	s.amount_ratio = clampf(0.3 + strength * 0.7, 0.3, 1.0)
	s.restart()


## Sbuffo di fumo grigio-azzurro (accensione, crollo, fuoco che si spegne).
func smoke(pos: Vector3, strength := 0.5) -> void:
	var s := _smoke[_next_smoke]
	_next_smoke = (_next_smoke + 1) % _smoke.size()
	s.global_position = pos + Vector3(0.0, 0.05, 0.0)
	s.amount_ratio = clampf(0.3 + strength * 0.7, 0.3, 1.0)
	s.restart()


## Valori correnti (smorzati) per chi vuole usarli: HUD, audio, ambiente.
func flame_level() -> float:
	return clampf(sqrt(_hrr / 20.0), 0.0, 1.5)


func ember_level() -> float:
	return _glow


## Aspetto "fresco" consigliato per specie (colori sRGB per burning_wood.gdshader).
## Chiavi = nomi degli uniform. Specie: faggio, quercia, betulla, abete.
static func wood_look(species: String) -> Dictionary:
	match species:
		"quercia":
			return {"bark_style": 1, "early_color": Color(0.70, 0.55, 0.37), "late_color": Color(0.50, 0.35, 0.21),
				"sap_color": Color(0.82, 0.72, 0.56), "bark_color": Color(0.33, 0.30, 0.27),
				"bark_dark": Color(0.09, 0.08, 0.07), "ring_density": 240.0, "sapwood_width": 0.02}
		"betulla":
			return {"bark_style": 2, "early_color": Color(0.87, 0.79, 0.66), "late_color": Color(0.78, 0.68, 0.53),
				"sap_color": Color(0.89, 0.82, 0.70), "bark_color": Color(0.90, 0.88, 0.84),
				"bark_dark": Color(0.10, 0.09, 0.08), "ring_density": 280.0, "sapwood_width": 0.01}
		"abete":
			return {"bark_style": 3, "early_color": Color(0.90, 0.79, 0.62), "late_color": Color(0.70, 0.50, 0.32),
				"sap_color": Color(0.92, 0.84, 0.68), "bark_color": Color(0.46, 0.32, 0.23),
				"bark_dark": Color(0.17, 0.11, 0.08), "ring_density": 190.0, "sapwood_width": 0.018}
		_:
			return {"bark_style": 0, "early_color": Color(0.80, 0.63, 0.47), "late_color": Color(0.66, 0.47, 0.33),
				"sap_color": Color(0.84, 0.70, 0.55), "bark_color": Color(0.58, 0.58, 0.55),
				"bark_dark": Color(0.33, 0.33, 0.31), "ring_density": 300.0, "sapwood_width": 0.01}


func _process(delta: float) -> void:
	_t += delta
	_burst_budget = minf(_burst_budget + delta * 8.0, 4.0)
	_puff_budget = minf(_puff_budget + delta * 5.0, 3.0)
	var hrr := demo_hrr
	var glow := demo_glow
	if hrr < 0.0:
		hrr = float(_comb.call("hrr_kw")) if _comb != null and _comb.has_method("hrr_kw") else 0.0
	if glow < 0.0:
		glow = float(_comb.call("ember_glow")) if _comb != null and _comb.has_method("ember_glow") else 0.0
		if _bed != null and _bed.has_method("glow"):
			glow = maxf(glow, float(_bed.call("glow")))
	if is_nan(hrr) or is_nan(glow):
		hrr = 0.0
		glow = 0.0
	# la combustione aggiorna a 10 Hz: qui si smorza, niente scatti
	_hrr = lerpf(_hrr, maxf(hrr, 0.0), 1.0 - exp(-delta / 0.35))
	_glow = lerpf(_glow, clampf(glow, 0.0, 1.5), 1.0 - exp(-delta / 0.8))
	_update_centroid(delta)
	_update_lights()
	_update_particles()


func _update_centroid(delta: float) -> void:
	var fallback := global_transform * hearth_center_local
	var c := fallback
	if _comb != null and _comb.has_method("flame_centroid") and _hrr > 0.05:
		var v: Variant = _comb.call("flame_centroid")
		if v is Vector3 and (v as Vector3).is_finite() and (v as Vector3) != Vector3.ZERO:
			c = v
	# sommità dei ciocchi vicini: la luce deve stare sopra, mai sotto la legna
	var top := c.y
	if _comb != null and _comb.has_method("obstacles"):
		for ob in _comb.call("obstacles"):
			if not (ob is Dictionary and ob.has("a") and ob.has("b")):
				continue
			var a: Vector3 = ob["a"]
			var b: Vector3 = ob["b"]
			var rr: float = ob.get("radius", 0.05)
			var mid := (a + b) * 0.5
			if Vector2(mid.x - c.x, mid.z - c.z).length() < 0.45:
				top = maxf(top, maxf(a.y, b.y) + rr)
	if not _have_centroid:
		_centroid = c
		_top = top
		_have_centroid = true
	var k := 1.0 - exp(-delta / 0.6)
	_centroid = _centroid.lerp(c, k)
	_top = lerpf(_top, top, k)


func _update_lights() -> void:
	var front := global_basis.z.normalized()
	var flame := light_gain * 0.9 * sqrt(_hrr / 10.0)
	flame = minf(flame, 3.0 * light_gain)
	var ember := light_gain * 0.3 * _glow
	var lit := flame + ember > 0.004
	light.visible = lit
	glow_light.visible = _glow > 0.01
	if not lit:
		return
	# respiro lento alla frequenza di pulsazione delle fiamme (~2-3 Hz) + guizzi
	# veloci; il tremolio vale solo per la parte di fiamma, la brace è calma
	var fl := clampf(flame / (flame + ember + 1e-4), 0.0, 1.0)
	var slow := _noise.get_noise_2d(_t * 2.4, 0.0)
	var fast := _noise.get_noise_2d(_t * 11.0, 50.0)
	var wob := _noise.get_noise_2d(_t * 0.7, 100.0)
	var e := flame * (1.0 + 0.17 * slow + 0.06 * fast + 0.06 * wob) + ember
	light.light_energy = maxf(e, 0.0)
	light.light_color = EMBER_COLOR.lerp(FLAME_COLOR, fl * (0.9 + 0.1 * slow))
	# la fiamma è una sorgente estesa: la luce sta nel suo corpo, ben sopra la
	# legna e un po' verso il fondo, così le superfici a pochi cm (cime dei
	# ciocchi, fondo del focolare) non si bruciano di luce e la fuliggine del
	# vano resta leggibile; davanti ai ciocchi niente ombre nere
	var h := 0.16 + 0.14 * clampf(_hrr / 25.0, 0.0, 1.0)
	var pos := Vector3(_centroid.x, maxf(_centroid.y + h, _top + 0.30), _centroid.z) - front * 0.02
	pos.y = minf(pos.y, global_position.y + light_max_height)
	var j := Vector3(_noise.get_noise_2d(_t * 2.0, 200.0), _noise.get_noise_2d(_t * 2.6, 300.0),
			_noise.get_noise_2d(_t * 1.8, 400.0)) * Vector3(0.03, 0.025, 0.02) * fl
	if light_motion:
		light.global_position = pos + j
	elif light.global_position.distance_squared_to(pos) > 0.04 * 0.04:
		# Bassa: la luce si sposta solo quando il fuoco si è spostato davvero
		light.global_position = pos
	# (anche la portata cambia la mappa d'ombra: in Bassa solo a scatti)
	var rng := 4.0 + 3.0 * clampf(e / 3.0, 0.0, 1.0)
	if light_motion or absf(light.omni_range - rng) > 0.35:
		light.omni_range = rng
	# luce bassa delle braci, senza ombre, appena davanti al letto
	var gp := Vector3(_centroid.x, _top, _centroid.z)
	if _bed != null:
		gp = _bed.global_position
	gp = Vector3(gp.x, gp.y + 0.09, gp.z) + front * 0.14
	glow_light.global_position = gp
	var gb := 0.85 + 0.15 * _noise.get_noise_2d(_t * 0.35, 500.0)
	glow_light.light_energy = light_gain * 0.45 * _glow * gb
	glow_light.light_color = EMBER_COLOR.lerp(Color(1.0, 0.25, 0.06), 0.4)


func _update_particles() -> void:
	var fl := clampf(_hrr / 22.0, 0.0, 1.0)
	_sparks.global_position = Vector3(_centroid.x, _top - 0.01, _centroid.z)
	_sparks.amount_ratio = fl
	_sparks.emitting = fl > 0.02
	_floaters.global_position = _sparks.global_position + Vector3(0.0, 0.05, 0.0)
	_floaters.amount_ratio = clampf(fl * 0.8 + _glow * 0.25, 0.0, 1.0)
	_floaters.emitting = _floaters.amount_ratio > 0.03
	if _shimmer.visible:
		_shimmer.global_position = Vector3(_centroid.x, _top + 0.32, _centroid.z) + global_basis.z * 0.04
		_shimmer_mat.set_shader_parameter("strength", clampf(_hrr / 12.0, 0.0, 1.4))


func _on_event(kind: String, pos: Vector3, strength: float) -> void:
	if not pos.is_finite():
		return
	match kind:
		"pop":
			burst(pos, strength * 0.7, "pop")
		"collapse":
			burst(pos, maxf(strength, 0.6), "collapse")
			smoke(pos, strength)
		"hiss":
			steam(pos, strength)
		"ignite":
			smoke(pos, 0.3)
		"extinguish":
			smoke(pos, 0.6)
		"stir":
			burst(pos, maxf(strength, 0.5), "stir")


func _on_bed_signal(a: Variant = null, b: Variant = null, c: Variant = null) -> void:
	# ember_bed può segnalare la rimestata come stirred(pos) o event(kind, pos, s)
	if a is Vector3:
		burst(a, 0.7, "stir")
	elif a is String and b is Vector3:
		_on_event(a, b, float(c) if c != null else 0.5)


# ---------------------------------------------------------------- costruzione

func _build() -> void:
	light = OmniLight3D.new()
	light.name = "FireLight"
	light.light_color = FLAME_COLOR
	light.omni_range = 6.0
	# fiamma = sorgente estesa: decadimento più dolce di un punto vicino
	light.omni_attenuation = 0.85
	light.shadow_enabled = true
	light.shadow_bias = 0.04
	light.shadow_normal_bias = 1.2
	light.light_volumetric_fog_energy = 0.8
	light.light_specular = 0.6
	light.visible = false
	add_child(light)
	glow_light = OmniLight3D.new()
	glow_light.name = "EmberLight"
	glow_light.light_color = EMBER_COLOR
	glow_light.omni_range = 2.2
	glow_light.omni_attenuation = 1.6
	glow_light.shadow_enabled = false
	glow_light.light_specular = 0.2
	glow_light.light_volumetric_fog_energy = 0.3
	# non illumina i pezzi di brace (strato 19, vedi ember_bed.gd): li sbiancherebbe
	glow_light.light_cull_mask = 0xFFFFF & ~(1 << 18)
	glow_light.visible = false
	add_child(glow_light)

	var spark_mat := _shader_mat(SPARK_SHADER)
	spark_mat.set_shader_parameter("intensity", 7.0)
	_sparks = _particles("Sparks", 18, 1.3, Vector2(0.003, 0.017), spark_mat,
			GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD_Y_TO_VELOCITY)
	var pm := _sparks.process_material as ParticleProcessMaterial
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(0.16, 0.03, 0.08)
	pm.direction = Vector3.UP
	pm.spread = 22.0
	pm.initial_velocity_min = 0.7
	pm.initial_velocity_max = 2.1
	pm.gravity = Vector3(0.0, 0.7, 0.0)   # spinta del pennacchio caldo
	pm.damping_min = 0.4
	pm.damping_max = 1.2
	pm.lifetime_randomness = 0.6
	pm.scale_min = 0.6
	pm.scale_max = 1.3
	_turbulence(pm, 1.6, 0.6, 0.12, 0.3)

	var float_mat := _shader_mat(SPARK_SHADER)
	float_mat.set_shader_parameter("intensity", 5.0)
	float_mat.set_shader_parameter("round_dot", 1.0)
	float_mat.set_shader_parameter("twinkle", 1.0)
	float_mat.set_shader_parameter("t_hot", 1450.0)
	float_mat.set_shader_parameter("t_cold", 900.0)
	_floaters = _particles("Embers", 12, 3.6, Vector2(0.0065, 0.0065), float_mat,
			GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD)
	pm = _floaters.process_material as ParticleProcessMaterial
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(0.14, 0.03, 0.07)
	pm.direction = Vector3.UP
	pm.spread = 15.0
	pm.initial_velocity_min = 0.25
	pm.initial_velocity_max = 0.6
	pm.gravity = Vector3(0.0, 0.18, 0.0)
	pm.damping_min = 0.1
	pm.damping_max = 0.3
	pm.lifetime_randomness = 0.4
	pm.scale_min = 0.5
	pm.scale_max = 1.4
	_turbulence(pm, 2.2, 0.9, 0.2, 0.45)

	for i in BURST_POOL:
		var b := _particles("Burst%d" % i, 28, 1.4, Vector2(0.003, 0.018), spark_mat,
				GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD_Y_TO_VELOCITY)
		b.one_shot = true
		b.explosiveness = 0.92
		b.emitting = false
		pm = b.process_material as ParticleProcessMaterial
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		pm.emission_sphere_radius = 0.015
		pm.direction = Vector3.UP
		pm.spread = 45.0
		pm.initial_velocity_min = 0.6
		pm.initial_velocity_max = 2.0
		pm.gravity = Vector3(0.0, 0.5, 0.0)
		pm.damping_min = 1.0
		pm.damping_max = 2.5   # resistenza dell'aria: volano veloci e frenano
		pm.lifetime_randomness = 0.55
		pm.scale_min = 0.6
		pm.scale_max = 1.4
		_turbulence(pm, 1.8, 0.7, 0.08, 0.25)
		_bursts.append(b)

	var flake_mat := _shader_mat(FLAKE_SHADER)
	for i in 2:
		var f := _particles("Ash%d" % i, 18, 2.6, Vector2(0.007, 0.007), flake_mat,
				GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD)
		f.one_shot = true
		f.explosiveness = 0.8
		f.emitting = false
		pm = f.process_material as ParticleProcessMaterial
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		pm.emission_sphere_radius = 0.06
		pm.direction = Vector3.UP
		pm.spread = 80.0
		pm.initial_velocity_min = 0.2
		pm.initial_velocity_max = 0.7
		pm.gravity = Vector3(0.0, 0.12, 0.0)
		pm.damping_min = 0.8
		pm.damping_max = 1.6
		pm.angle_min = -180.0
		pm.angle_max = 180.0
		pm.angular_velocity_min = -200.0
		pm.angular_velocity_max = 200.0
		pm.scale_min = 0.5
		pm.scale_max = 1.6
		_turbulence(pm, 2.0, 0.8, 0.2, 0.5)
		_flakes.append(f)

	var steam_mat := _shader_mat(PUFF_SHADER)
	steam_mat.set_shader_parameter("tint", Color(0.9, 0.9, 0.9))
	steam_mat.set_shader_parameter("opacity", 0.12)
	var smoke_mat := _shader_mat(PUFF_SHADER)
	smoke_mat.set_shader_parameter("tint", Color(0.32, 0.33, 0.37))
	smoke_mat.set_shader_parameter("opacity", 0.14)
	for i in PUFF_POOL:
		_steam.append(_puff("Steam%d" % i, steam_mat, 6, 1.3, 0.06, 0.15, 0.35))
	for i in 3:
		_smoke.append(_puff("Smoke%d" % i, smoke_mat, 8, 2.6, 0.1, 0.25, 0.5))

	_shimmer_mat = _shader_mat(SHIMMER_SHADER)
	_shimmer_mat.render_priority = -1
	_shimmer = MeshInstance3D.new()
	_shimmer.name = "HeatShimmer"
	var qm := QuadMesh.new()
	qm.size = Vector2(0.6, 0.55)
	_shimmer.mesh = qm
	_shimmer.material_override = _shimmer_mat
	_shimmer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_shimmer.extra_cull_margin = 0.5
	add_child(_shimmer)


func _shader_mat(code: String) -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = code
	var m := ShaderMaterial.new()
	m.shader = sh
	return m


func _particles(nm: String, amount: int, lifetime: float, size: Vector2, mat: Material,
		align: int) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = nm
	p.amount = amount
	p.lifetime = lifetime
	p.local_coords = false
	p.transform_align = align
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-1.2, -0.6, -1.2), Vector3(2.4, 3.2, 2.4))
	var qm := QuadMesh.new()
	qm.size = size
	qm.material = mat
	p.draw_pass_1 = qm
	p.process_material = ParticleProcessMaterial.new()
	add_child(p)
	return p


func _turbulence(pm: ParticleProcessMaterial, strength: float, scale: float, inf_min: float, inf_max: float) -> void:
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = strength
	pm.turbulence_noise_scale = scale
	pm.turbulence_noise_speed = Vector3(0.0, 0.6, 0.0)
	pm.turbulence_influence_min = inf_min
	pm.turbulence_influence_max = inf_max


func _puff(nm: String, mat: Material, amount: int, life: float, size: float, vmin: float, vmax: float) -> GPUParticles3D:
	var p := _particles(nm, amount, life, Vector2(size, size), mat, GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD)
	p.one_shot = true
	p.explosiveness = 0.55
	p.emitting = false
	var pm := p.process_material as ParticleProcessMaterial
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.03
	pm.direction = Vector3.UP
	pm.spread = 25.0
	pm.initial_velocity_min = vmin
	pm.initial_velocity_max = vmax
	pm.gravity = Vector3(0.0, 0.22, 0.0)
	pm.damping_min = 0.3
	pm.damping_max = 0.6
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.angular_velocity_min = -25.0
	pm.angular_velocity_max = 25.0
	pm.lifetime_randomness = 0.3
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, 0.45))
	curve.add_point(Vector2(1.0, 1.0))
	curve.max_value = 1.0
	var ct := CurveTexture.new()
	ct.curve = curve
	pm.scale_curve = ct
	pm.scale_min = 0.9
	pm.scale_max = 1.6
	_turbulence(pm, 1.2, 1.0, 0.05, 0.15)
	return p


func _spawn_flakes(pos: Vector3, strength: float) -> void:
	for f in _flakes:
		if not f.emitting:
			f.global_position = pos
			f.amount_ratio = clampf(0.3 + strength * 0.7, 0.3, 1.0)
			f.restart()
			return
