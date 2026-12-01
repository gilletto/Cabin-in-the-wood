extends Camera3D
## Visuale in prima persona davanti al banco da lavoro.
## Rotellina: ti avvicini o ti allontani dal pezzo. Tasto centrale o WASD: ti
## sporgi di lato o in avanti. Piccoli scossoni sui colpi d'ascia e di scalpello.

@export var pitch_deg := -38.0
@export var home_distance := 0.4
@export var min_distance := 0.12
@export var max_distance := 1.0

var target := Vector3.ZERO
var home_target := Vector3.ZERO
var distance := 0.4
## Vista ortogonale (senza prospettiva), come le viste di un editor 3D: le
## linee dritte restano dritte e parallele, così si mira con precisione.
var ortho := false

var _distance_goal := 0.4
var _target_goal := Vector3.ZERO
var _shake := 0.0
var _time := 0.0


func setup(focus: Vector3) -> void:
	home_target = focus
	target = focus
	_target_goal = focus
	distance = home_distance
	_distance_goal = home_distance
	_apply()


func zoom(steps: float) -> void:
	_distance_goal = clampf(_distance_goal * pow(0.87, steps), min_distance, max_distance)


func pan(rel: Vector2) -> void:
	var b := global_transform.basis
	_target_goal += (-b.x * rel.x + b.y * rel.y) * distance * 0.0016
	_clamp_target()


func pan_keys(dir: Vector2, delta: float) -> void:
	var b := global_transform.basis
	var flat_fwd := Vector3(-b.z.x, 0.0, -b.z.z).normalized()
	_target_goal += (b.x * dir.x + flat_fwd * dir.y) * delta * 0.35
	_clamp_target()


func shake(amount: float) -> void:
	# in ortogonale niente scossoni: la mira deve restare ferma
	if not ortho:
		_shake = maxf(_shake, amount)


func set_ortho(on: bool) -> void:
	if on == ortho:
		return
	ortho = on
	projection = PROJECTION_ORTHOGONAL if on else PROJECTION_PERSPECTIVE
	_shake = 0.0
	_apply()


func reset_view() -> void:
	_target_goal = home_target
	_distance_goal = home_distance


func _clamp_target() -> void:
	var off := (_target_goal - home_target).clamp(Vector3(-0.5, -0.12, -0.3), Vector3(0.5, 0.25, 0.3))
	_target_goal = home_target + off


func _process(delta: float) -> void:
	_time += delta
	var k := 1.0 - exp(-delta * 10.0)
	distance = lerpf(distance, _distance_goal, k)
	target = target.lerp(_target_goal, k)
	_shake = move_toward(_shake, 0.0, delta * 0.08)
	_apply()


func _apply() -> void:
	var p := deg_to_rad(pitch_deg)
	var fwd := Vector3(0.0, sin(p), -cos(p))
	if ortho:
		# stessa inquadratura della prospettiva alla stessa distanza; la telecamera
		# resta lontana, così avvicinandosi non taglia il pezzo (lo zoom è "size")
		size = 2.0 * distance * tan(deg_to_rad(fov) * 0.5)
		global_position = target - fwd * maxf(distance, 0.6)
		look_at(target, Vector3.UP)
		return
	var pos := target - fwd * distance
	# respiro leggerissimo, per non sembrare una telecamera fissa
	pos.y += sin(_time * 1.1) * 0.0012
	var jitter := Vector3(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * _shake
	global_position = pos + jitter
	look_at(target + jitter * 0.5, Vector3.UP)
