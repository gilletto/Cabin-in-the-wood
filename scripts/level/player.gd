extends CharacterBody3D
## Giocatore in prima persona nella casetta: WASD per camminare, Maiusc per
## correre, mouse per guardarsi intorno. Accelerazione morbida, oscillazione
## della testa leggera e passi registrati (assets/audio/passi/) che cambiano con
## quello che c'è sotto i piedi: assi di legno in casa, fuori la texture del
## terreno (foglie, erba, terra, fango, ghiaia, roccia), sassi e acqua del torrente.
## Layer 8 (giocatore), collide solo con il mondo statico (layer 1).

const SoundBank := preload("res://scripts/fx/sound_bank.gd")
const STEP_DIR := "res://assets/audio/passi/"
## Texture del terreno (id di forest_layout.gd TEX) → gruppo di passi.
const TERRAIN_STEPS := ["passo_foglie", "passo_terra", "passo_fango", "passo_terra", "passo_erba",
	"passo_roccia", "passo_ghiaia"]
## Se una superficie non ha file si usa la più simile.
const STEP_FALLBACK := {"passo_foglie": "passo_terra", "passo_erba": "passo_terra", "passo_fango": "passo_terra",
	"passo_ghiaia": "passo_terra", "passo_roccia": "passo_terra", "passo_acqua": "passo_fango",
	"passo_terra": "passo_legno"}
## Volume di ogni superficie (dB, camminando): pareggia registrazioni diverse
## (misurate in LUFS) al volume dei vecchi passi; le foglie restano un filo più
## forti e l'erba più piana, come nella realtà.
const STEP_DB := {"passo_legno": -16.0, "passo_foglie": -20.0, "passo_erba": -16.5, "passo_terra": -16.0,
	"passo_fango": -18.0, "passo_ghiaia": -15.5, "passo_roccia": -15.5, "passo_acqua": -14.5}
## Distanza dal centro del torrente (m) entro cui si cammina nell'acqua.
const WATER_REACH := 0.5

@export var walk_speed := 1.9
@export var run_speed := 3.5
@export var accel := 9.0 ## quanto in fretta si raggiunge la velocità (1/s)
@export var decel := 12.0
@export var mouse_sensitivity := 0.0022 ## radianti per pixel
@export var eye_height := 1.65
@export var bob_amount := 0.018 ## metri, su e giù a ogni passo
@export var step_length := 0.68 ## metri tra un passo e l'altro (camminando)
@export var gravity := 9.8

## Se falso il giocatore sta fermo e ignora tastiera e mouse (banco, camino, sedia).
var active := true
## Per i test: direzione forzata (x = destra, y = avanti) al posto dei tasti.
var scripted_input := Vector2.ZERO
var scripted_run := false

var yaw := 0.0
var pitch := 0.0

@onready var eyes: Camera3D = $Eyes

var _bob_phase := 0.0
var _bob_weight := 0.0
var _step_dist := 0.0
var _sounds := {}
var _last_variant := {}
var _step_players: Array[AudioStreamPlayer] = []
var _step_next := 0
var _surface := "passo_legno"
var _last_step_side := 1.0
var _ignore_motion_until := 0


func _ready() -> void:
	collision_layer = 8
	collision_mask = 1
	floor_max_angle = deg_to_rad(40.0)
	floor_snap_length = 0.12
	yaw = rotation.y
	rotation = Vector3(0.0, yaw, 0.0)
	_apply_look()
	_sounds = SoundBank.load_dir(STEP_DIR)
	# due voci alternate: la coda di un passo non viene tagliata dal successivo
	for i in 2:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_step_players.append(p)


func set_active(on: bool) -> void:
	active = on
	if not on:
		velocity = Vector3.ZERO
		_bob_weight = 0.0
		_apply_look()


## Mette il giocatore in un punto (piedi a terra) con un orientamento.
func place(pos: Vector3, yaw_rad: float, pitch_rad := 0.0) -> void:
	global_position = Vector3(pos.x, maxf(pos.y, 0.0), pos.z)
	yaw = yaw_rad
	pitch = clampf(pitch_rad, deg_to_rad(-85.0), deg_to_rad(85.0))
	rotation = Vector3(0.0, yaw, 0.0)
	velocity = Vector3.ZERO
	_bob_weight = 0.0
	_apply_look()


## Si gira verso un punto del mondo (per i test e quando ci si alza).
func look_toward(point: Vector3) -> void:
	var eye := global_position + Vector3.UP * eye_height
	var d := point - eye
	if d.length() < 0.01:
		return
	var flat := Vector2(d.x, d.z).length()
	place(global_position, atan2(-d.x, -d.z), atan2(d.y, flat))


## Posa degli occhi (senza oscillazione) in coordinate del mondo: è il punto
## d'arrivo delle transizioni della telecamera quando si torna a camminare.
func eye_transform() -> Transform3D:
	var b := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
	return Transform3D(b, global_position + Vector3.UP * eye_height)


## Posa degli occhi per un punto e un orientamento qualsiasi (senza spostarsi).
static func eye_transform_at(pos: Vector3, yaw_rad: float, pitch_rad: float, height := 1.65) -> Transform3D:
	var b := Basis(Vector3.UP, yaw_rad) * Basis(Vector3.RIGHT, pitch_rad)
	return Transform3D(b, Vector3(pos.x, 0.0, pos.z) + Vector3.UP * height)


## Ignora i movimenti del mouse per un attimo (subito dopo la cattura del cursore).
func ignore_motion(seconds: float) -> void:
	_ignore_motion_until = Time.get_ticks_msec() + int(seconds * 1000.0)


func motion_ok() -> bool:
	return Time.get_ticks_msec() >= _ignore_motion_until


func _unhandled_input(event: InputEvent) -> void:
	if not active:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and motion_ok():
		var mm := event as InputEventMouseMotion
		yaw -= mm.relative.x * mouse_sensitivity
		pitch = clampf(pitch - mm.relative.y * mouse_sensitivity, deg_to_rad(-85.0), deg_to_rad(85.0))
		rotation = Vector3(0.0, yaw, 0.0)
		_apply_look()


func _physics_process(delta: float) -> void:
	var dir2 := Vector2.ZERO
	var run := false
	if active:
		dir2 = scripted_input
		run = scripted_run
		if dir2 == Vector2.ZERO and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			# tasti fisici: funziona anche con tastiere non QWERTY
			if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
				dir2.y += 1.0
			if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
				dir2.y -= 1.0
			if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
				dir2.x -= 1.0
			if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
				dir2.x += 1.0
			run = Input.is_physical_key_pressed(KEY_SHIFT)
	if dir2.length() > 1.0:
		dir2 = dir2.normalized()
	var fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))
	var right := Vector3(cos(yaw), 0.0, -sin(yaw))
	# correre solo in avanti: all'indietro e di lato si resta al passo
	var speed := run_speed if run and dir2.y > 0.3 else walk_speed
	var want := (fwd * dir2.y + right * dir2.x) * speed
	var horiz := Vector3(velocity.x, 0.0, velocity.z)
	var rate := accel if want.length() > horiz.length() * 0.9 else decel
	horiz = horiz.lerp(want, 1.0 - exp(-rate * delta))
	if horiz.length() < 0.01 and want == Vector3.ZERO:
		horiz = Vector3.ZERO
	velocity.x = horiz.x
	velocity.z = horiz.z
	if is_on_floor():
		velocity.y = -0.1
	else:
		velocity.y -= gravity * delta
	move_and_slide()
	_head_bob(delta)


# Oscillazione della testa legata alla distanza percorsa (non al tempo), così
# i passi cadono sempre allo stesso punto del ciclo; si spegne dolcemente da fermi.
func _head_bob(delta: float) -> void:
	var v := Vector2(velocity.x, velocity.z).length()
	if not active or not is_on_floor():
		v = 0.0
	var target_w := clampf(v / walk_speed, 0.0, 1.35)
	_bob_weight = lerpf(_bob_weight, target_w, 1.0 - exp(-8.0 * delta))
	var stride := step_length * (1.0 + 0.25 * clampf((v - walk_speed) / (run_speed - walk_speed), 0.0, 1.0))
	var dist := v * delta
	_bob_phase += dist / stride * PI
	_step_dist += dist
	if _step_dist >= stride:
		_step_dist -= stride
		_play_step(v)
	_apply_look()


func _apply_look() -> void:
	if eyes == null:
		return
	var w := _bob_weight
	var bob_y := -absf(sin(_bob_phase)) * bob_amount * w + bob_amount * 0.5 * w
	var bob_x := sin(_bob_phase) * bob_amount * 0.45 * w
	eyes.position = Vector3(bob_x, eye_height + bob_y, 0.0)
	# un filo di rollio col passo: si sente il peso senza dare la nausea
	eyes.rotation = Vector3(pitch, 0.0, -sin(_bob_phase) * 0.0035 * w)


func _play_step(speed: float) -> void:
	_surface = _floor_surface(_surface)
	var group := _surface
	for i in 4:
		if _sounds.has(group) or not STEP_FALLBACK.has(group):
			break
		group = STEP_FALLBACK[group]
	if not _sounds.has(group):
		return
	_last_step_side = -_last_step_side
	var p := _step_players[_step_next]
	_step_next = (_step_next + 1) % _step_players.size()
	p.stream = SoundBank.pick(_sounds[group], group, _last_variant)
	p.pitch_scale = randf_range(0.96, 1.04) * (1.0 + 0.015 * _last_step_side)
	p.volume_db = float(STEP_DB.get(group, -20.0)) + clampf(speed - walk_speed, 0.0, 2.0) * 2.5 			+ randf_range(-1.5, 0.5)
	p.play()
	# ogni tanto un'asse del pavimento scricchiola
	if group == "passo_legno" and randf() < 0.07 and _sounds.has("asse_scricchiolio"):
		var c := AudioStreamPlayer.new()
		c.stream = SoundBank.pick(_sounds["asse_scricchiolio"], "asse_scricchiolio", _last_variant)
		c.volume_db = -27.0
		c.pitch_scale = randf_range(0.92, 1.08)
		add_child(c)
		c.play()
		c.finished.connect(c.queue_free)


## Su cosa poggiano i piedi (gruppo di passi). Se non si tocca niente resta l'ultimo.
func _floor_surface(current: String) -> String:
	for i in get_slide_collision_count():
		var col := get_slide_collision(i)
		if col.get_normal().y >= 0.5 and col.get_collider() != null:
			return _surface_of(col.get_collider())
	# in discesa l'aggancio al suolo tiene giù il giocatore senza un urto:
	# allora si guarda con un raggio sotto i piedi
	var from := global_position + Vector3.UP * 0.3
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 0.7, collision_mask, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty() and hit.collider != null:
		return _surface_of(hit.collider)
	return current


func _surface_of(obj: Object) -> String:
	if obj.is_class("Terrain3D"):
		return _terrain_surface(obj as Node)
	if obj is Node and (obj as Node).name == "Ostacoli":
		return "passo_roccia" # massi e pietre del guado (forest_scatter.gd)
	return "passo_legno" # pavimento, portico, gradino, ceppi e tronchi


func _terrain_surface(terrain: Node) -> String:
	var pos := global_position
	# nel torrente: la distanza dal centro dell'acqua la sa il bosco
	var forest := terrain.get_parent()
	var scatter: Object = forest.get("scatter") if forest != null else null
	if scatter != null and scatter.has_method("stream_d") 			and float(scatter.call("stream_d", pos.x, pos.z)) < WATER_REACH:
		return "passo_acqua"
	var data: Object = terrain.get("data")
	if data == null or not data.has_method("get_texture_id"):
		return "passo_terra"
	var t: Vector3 = data.call("get_texture_id", pos)
	if not t.is_finite():
		return "passo_terra"
	var blend := t.z / 255.0 if t.z > 1.0 else t.z
	var id := int(t.y if blend > 0.5 else t.x)
	return TERRAIN_STEPS[id] if id >= 0 and id < TERRAIN_STEPS.size() else "passo_terra"
