extends CharacterBody3D
## Giocatore in prima persona nella casetta: WASD per camminare, Maiusc per
## correre, mouse per guardarsi intorno. Accelerazione morbida, oscillazione
## della testa leggera e passi sul pavimento di legno (suoni generati via codice).
## Layer 8 (giocatore), collide solo con il mondo statico (layer 1).

const RATE := 44100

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
var _steps: Array[AudioStreamWAV] = []
var _creak: AudioStreamWAV
var _step_player: AudioStreamPlayer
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
	_step_player = AudioStreamPlayer.new()
	_step_player.volume_db = -19.0
	add_child(_step_player)
	for i in 4:
		_steps.append(_footstep(i))
	_creak = _make_creak()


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
	if _steps.is_empty():
		return
	_last_step_side = -_last_step_side
	_step_player.stream = _steps[randi() % _steps.size()]
	_step_player.pitch_scale = randf_range(0.92, 1.06) * (1.0 + 0.03 * _last_step_side)
	_step_player.volume_db = -21.0 + clampf(speed - walk_speed, 0.0, 2.0) * 2.5
	_step_player.play()
	# ogni tanto un'asse del pavimento scricchiola
	if randf() < 0.07 and _creak != null:
		var p := AudioStreamPlayer.new()
		p.stream = _creak
		p.volume_db = -26.0
		p.pitch_scale = randf_range(0.8, 1.2)
		add_child(p)
		p.play()
		p.finished.connect(p.queue_free)


# Passo su tavolato: tonfo sordo (risonanza bassa dell'asse) + un fruscio breve
# della suola. Variazioni diverse per non sentire sempre lo stesso suono.
func _footstep(variant: int) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 91 + variant * 17
	var dur := 0.2
	var n := int(dur * RATE)
	var data := PackedByteArray()
	data.resize(n * 2)
	var f0 := rng.randf_range(78.0, 102.0)
	var f1 := rng.randf_range(180.0, 240.0)
	var lp := 0.0
	var lp2 := 0.0
	for i in n:
		var t := float(i) / RATE
		var att := minf(t / 0.004, 1.0)
		var body := sin(TAU * f0 * t) * exp(-t * 30.0) * 0.7 + sin(TAU * f1 * t) * exp(-t * 55.0) * 0.25
		lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.18
		lp2 += (lp - lp2) * 0.3
		var scuff := lp2 * exp(-t * 38.0) * 1.6
		var s := clampf((body + scuff) * att, -1.0, 1.0)
		data.encode_s16(i * 2, int(s * 26000.0))
	return _wav(data)


# Scricchiolio: rumore filtrato da una risonanza che scivola di frequenza.
func _make_creak() -> AudioStreamWAV:
	var dur := 0.45
	var n := int(dur * RATE)
	var data := PackedByteArray()
	data.resize(n * 2)
	var y1 := 0.0
	var y2 := 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for i in n:
		var t := float(i) / RATE
		var f := 420.0 + 260.0 * sin(t * 7.0) + 120.0 * t
		var r := 0.995
		var c := 2.0 * r * cos(TAU * f / RATE)
		# impulsi irregolari (stick-slip del legno) dentro un risuonatore
		var x := rng.randf_range(-1.0, 1.0) * (0.15 + 0.85 * float(rng.randf() < 0.02))
		var y := x + c * y1 - r * r * y2
		y2 = y1
		y1 = y
		var env := sin(PI * t / dur)
		var s := clampf(y * 0.05 * env, -1.0, 1.0)
		data.encode_s16(i * 2, int(s * 24000.0))
	return _wav(data)


func _wav(data: PackedByteArray) -> AudioStreamWAV:
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = data
	return w
