extends Node3D
## Prova d'integrazione del camino (senza finestra):
##   godot --headless --path . res://scenes/tests/fire_integ_test.tscn --fixed-fps 60 -- --catasta=casetta|classica|tre [--tempo=10] [--minuti=6]
## Monta il camino come nella casetta, prende i ciocchi dalla sacca e li posa
## con lo stesso codice della casetta (take_log_from_bag + place_log), accende
## con F e stampa ogni ~20 s di gioco lo stato del fuoco e di ogni ciocco.

const FIREPLACE_SCENE := "res://scenes/fireplace.tscn"

var fp: Node3D
var tempo := 10.0
var minuti := 6.0
var catasta := "casetta"


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--time-scale="):
			tempo = a.trim_prefix("--time-scale=").to_float()
		elif a.begins_with("--minutes="):
			minuti = a.trim_prefix("--minutes=").to_float()
		elif a.begins_with("--stack="):
			catasta = a.trim_prefix("--stack=")
	var floor_body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	cs.shape = WorldBoundaryShape3D.new()
	floor_body.add_child(cs)
	add_child(floor_body)
	fp = (load(FIREPLACE_SCENE) as PackedScene).instantiate()
	fp.transform = Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(-4.0, 0.0, 3.0))
	add_child(fp)
	_run.call_deferred()


func _plan() -> Array:
	match catasta:
		"classica":
			return [
				["tondo", Vector3(0.0, 0.33, 0.22), 0.0],
				["mezzo", Vector3(0.0, 0.33, 0.38), 0.0],
				["legnetto", Vector3(-0.1, 0.45, 0.3), 90.0],
				["legnetto", Vector3(-0.03, 0.45, 0.3), 84.0],
				["legnetto", Vector3(0.04, 0.45, 0.3), 96.0],
				["legnetto", Vector3(0.11, 0.45, 0.3), 88.0],
				["quarto", Vector3(0.0, 0.56, 0.3), 4.0],
			]
		"nuova":
			# legnetti di traverso alle sbarre (non cadono tra le sbarre), due ciocchi
			# ai lati che li stringono, un quarto a ponte sopra, un legnetto in cima
			return [
				["legnetto", Vector3(-0.01, 0.30, 0.25), 0.0],
				["legnetto", Vector3(0.01, 0.30, 0.30), 0.0],
				["legnetto", Vector3(0.0, 0.30, 0.35), 0.0],
				["mezzo", Vector3(0.0, 0.34, 0.18), 0.0],
				["tondo", Vector3(0.0, 0.34, 0.42), 0.0],
				["quarto", Vector3(0.0, 0.5, 0.3), 0.0],
				["legnetto", Vector3(0.0, 0.62, 0.3), 80.0],
			]
		"tre":
			return [
				["tondo", Vector3(0.0, 0.33, 0.22), 0.0],
				["tondo", Vector3(0.0, 0.33, 0.37), 0.0],
				["legnetto", Vector3(-0.05, 0.45, 0.3), 90.0],
				["legnetto", Vector3(0.05, 0.45, 0.3), 90.0],
				["mezzo", Vector3(0.0, 0.56, 0.3), 0.0],
			]
		_:
			return [
				["mezzo", Vector3(0.0, 0.33, 0.16), 0.0],
				["tondo", Vector3(0.02, 0.33, 0.4), 0.0],
				["legnetto", Vector3(-0.1, 0.44, 0.28), 90.0],
				["legnetto", Vector3(-0.02, 0.45, 0.28), 84.0],
				["legnetto", Vector3(0.06, 0.44, 0.28), 96.0],
				["legnetto", Vector3(0.14, 0.45, 0.28), 88.0],
				["quarto", Vector3(0.0, 0.54, 0.28), 4.0],
			]


func _run() -> void:
	await _wait(0.5)
	if catasta == "incrociata":
		await _incrociata()
	else:
		for p: Array in _plan():
			var lg: RigidBody3D = fp.take_log_from_bag(p[0])
			fp.place_log(lg, p[1], p[2], 0.0)
			await _wait(0.9)
	await _wait(2.0)
	var comb: Node = fp.combustion
	for lg: RigidBody3D in fp.logs():
		var lp: Vector3 = fp.to_local(lg.global_position)
		print("CIOCCO %s %s r=%.3f L=%.2f umid=%.2f  pos locale (%.2f, %.2f, %.2f) dorme=%s" % [lg.params.species, lg.params.kind,
				lg.radius_avg(), float(lg.params.length), float(lg.params.get("moisture", 0.0)), lp.x, lp.y, lp.z, lg.sleeping])
	fp.ignite()
	fp.set_time_scale(tempo)
	var steps := int(minuti * 60.0 / (20.0 / 1.0))
	var game_t := 0.0
	for i in steps:
		await _wait(20.0 / tempo)
		game_t += 20.0
		print("--- %d s di gioco  %s" % [game_t, fp.status_text()])
		print(comb.debug_text())
		print(comb.log_lines())
	print("INTEG fine")
	get_tree().quit()


## Come la scena di prova della combustione ("three_logs"): legnetti sulla
## griglia, due ciocchi paralleli a ~3.5 cm uno dall'altro, uno di traverso sopra.
func _incrociata() -> void:
	var zc := 0.30
	for z: float in [zc - 0.015, zc + 0.02]:
		fp.place_log(fp.take_log_from_bag("legnetto"), Vector3(0.0, 0.29, z), 0.0)
		await _wait(0.6)
	var a: RigidBody3D = fp.take_log_from_bag("mezzo")
	var b: RigidBody3D = fp.take_log_from_bag("tondo")
	var ra: float = a.radius_avg()
	var rb: float = b.radius_avg()
	var span := ra + rb + 0.035
	fp.place_log(a, Vector3(0.0, 0.36, zc - span * 0.5), 0.0)
	await _wait(0.8)
	fp.place_log(b, Vector3(0.0, 0.36, zc + span * 0.5), 0.0)
	await _wait(0.8)
	fp.place_log(fp.take_log_from_bag("legnetto"), Vector3(0.0, 0.42, zc), 0.0)
	await _wait(0.6)
	fp.place_log(fp.take_log_from_bag("quarto"), Vector3(0.0, 0.55, zc), 90.0)
	await _wait(0.8)
	fp.place_log(fp.take_log_from_bag("legnetto"), Vector3(0.09, 0.6, zc), 90.0)
	await _wait(0.8)


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout
