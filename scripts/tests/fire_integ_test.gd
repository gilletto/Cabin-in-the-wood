extends Node3D
## Fireplace integration test (no window):
##   godot --headless --path . res://scenes/tests/fire_integ_test.tscn --fixed-fps 60 -- --stack=cabin|classic|three [--time-scale=10] [--minutes=6]
## Sets up the fireplace as in the cabin, takes the logs from the bag and places
## them with the same code as the cabin (take_log_from_bag + place_log), lights
## with F and prints every ~20 s of game time the state of the fire and of each log.

const FIREPLACE_SCENE := "res://scenes/fireplace.tscn"

var fp: Node3D
var time_scale := 10.0
var minutes := 6.0
var stack := "cabin"


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--time-scale="):
			time_scale = a.trim_prefix("--time-scale=").to_float()
		elif a.begins_with("--minutes="):
			minutes = a.trim_prefix("--minutes=").to_float()
		elif a.begins_with("--stack="):
			stack = a.trim_prefix("--stack=")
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
	match stack:
		"classic":
			return [
				["round", Vector3(0.0, 0.33, 0.22), 0.0],
				["half", Vector3(0.0, 0.33, 0.38), 0.0],
				["kindling", Vector3(-0.1, 0.45, 0.3), 90.0],
				["kindling", Vector3(-0.03, 0.45, 0.3), 84.0],
				["kindling", Vector3(0.04, 0.45, 0.3), 96.0],
				["kindling", Vector3(0.11, 0.45, 0.3), 88.0],
				["quarter", Vector3(0.0, 0.56, 0.3), 4.0],
			]
		"new":
			# kindling across the bars (it doesn't fall between the bars), two logs
			# at the sides squeezing it, a quarter bridging on top, a kindling stick on top
			return [
				["kindling", Vector3(-0.01, 0.30, 0.25), 0.0],
				["kindling", Vector3(0.01, 0.30, 0.30), 0.0],
				["kindling", Vector3(0.0, 0.30, 0.35), 0.0],
				["half", Vector3(0.0, 0.34, 0.18), 0.0],
				["round", Vector3(0.0, 0.34, 0.42), 0.0],
				["quarter", Vector3(0.0, 0.5, 0.3), 0.0],
				["kindling", Vector3(0.0, 0.62, 0.3), 80.0],
			]
		"three":
			return [
				["round", Vector3(0.0, 0.33, 0.22), 0.0],
				["round", Vector3(0.0, 0.33, 0.37), 0.0],
				["kindling", Vector3(-0.05, 0.45, 0.3), 90.0],
				["kindling", Vector3(0.05, 0.45, 0.3), 90.0],
				["half", Vector3(0.0, 0.56, 0.3), 0.0],
			]
		_:
			return [
				["half", Vector3(0.0, 0.33, 0.16), 0.0],
				["round", Vector3(0.02, 0.33, 0.4), 0.0],
				["kindling", Vector3(-0.1, 0.44, 0.28), 90.0],
				["kindling", Vector3(-0.02, 0.45, 0.28), 84.0],
				["kindling", Vector3(0.06, 0.44, 0.28), 96.0],
				["kindling", Vector3(0.14, 0.45, 0.28), 88.0],
				["quarter", Vector3(0.0, 0.54, 0.28), 4.0],
			]


func _run() -> void:
	await _wait(0.5)
	if stack == "crossed":
		await _crossed()
	else:
		for p: Array in _plan():
			var lg: RigidBody3D = fp.take_log_from_bag(p[0])
			fp.place_log(lg, p[1], p[2], 0.0)
			await _wait(0.9)
	await _wait(2.0)
	var comb: Node = fp.combustion
	for lg: RigidBody3D in fp.logs():
		var lp: Vector3 = fp.to_local(lg.global_position)
		print("LOG %s %s r=%.3f L=%.2f moist=%.2f  local pos (%.2f, %.2f, %.2f) asleep=%s" % [lg.params.species, lg.params.kind,
				lg.radius_avg(), float(lg.params.length), float(lg.params.get("moisture", 0.0)), lp.x, lp.y, lp.z, lg.sleeping])
	fp.ignite()
	fp.set_time_scale(time_scale)
	var steps := int(minutes * 60.0 / (20.0 / 1.0))
	var game_t := 0.0
	for i in steps:
		await _wait(20.0 / time_scale)
		game_t += 20.0
		print("--- %d s of game time  %s" % [game_t, fp.status_text()])
		print(comb.debug_text())
		print(comb.log_lines())
	print("INTEG done")
	get_tree().quit()


## Like the combustion test scene ("three_logs"): kindling on the
## grate, two parallel logs ~3.5 cm apart, one across on top.
func _crossed() -> void:
	var zc := 0.30
	for z: float in [zc - 0.015, zc + 0.02]:
		fp.place_log(fp.take_log_from_bag("kindling"), Vector3(0.0, 0.29, z), 0.0)
		await _wait(0.6)
	var a: RigidBody3D = fp.take_log_from_bag("half")
	var b: RigidBody3D = fp.take_log_from_bag("round")
	var ra: float = a.radius_avg()
	var rb: float = b.radius_avg()
	var span := ra + rb + 0.035
	fp.place_log(a, Vector3(0.0, 0.36, zc - span * 0.5), 0.0)
	await _wait(0.8)
	fp.place_log(b, Vector3(0.0, 0.36, zc + span * 0.5), 0.0)
	await _wait(0.8)
	fp.place_log(fp.take_log_from_bag("kindling"), Vector3(0.0, 0.42, zc), 0.0)
	await _wait(0.6)
	fp.place_log(fp.take_log_from_bag("quarter"), Vector3(0.0, 0.55, zc), 90.0)
	await _wait(0.8)
	fp.place_log(fp.take_log_from_bag("kindling"), Vector3(0.09, 0.6, zc), 90.0)
	await _wait(0.8)


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout
