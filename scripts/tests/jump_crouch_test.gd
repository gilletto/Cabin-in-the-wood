extends SceneTree
## Test of jump and crouch (player.gd) on a flat floor with a low beam.
##   godot --headless --path . -s res://scripts/tests/jump_crouch_test.gd
## 1) the jump lifts the feet about jump_height and lands back;
## 2) crouched the capsule and eyes go down; it stands up again in the open;
## 3) under the beam it stays crouched, out from under it stands up.
## Exits with code 1 if something is wrong.

const Player := preload("res://scripts/level/player.gd")

var _fails := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  NO   ") + what)
	if not ok:
		_fails += 1


func _box(size: Vector3, pos: Vector3) -> void:
	var b := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	b.add_child(cs)
	b.position = pos
	root.add_child(b)


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _run() -> void:
	_box(Vector3(40, 1, 40), Vector3(0, -0.5, 0)) # floor
	_box(Vector3(2, 0.4, 2), Vector3(5, 1.55, 0)) # low beam: underside at 1.35 m
	var p := CharacterBody3D.new()
	var cs := CollisionShape3D.new()
	cs.name = "Shape"
	var cap := CapsuleShape3D.new()
	cap.radius = 0.28
	cap.height = 1.75
	cs.shape = cap
	cs.position.y = 0.875
	p.add_child(cs)
	var cam := Camera3D.new()
	cam.name = "Eyes"
	p.add_child(cam)
	p.set_script(Player)
	root.add_child(p)
	p.place(Vector3.ZERO, 0.0)
	await _frames(20)
	_check(p.is_on_floor(), "on the floor at start")

	print("== jump")
	var want: float = p.jump_height
	p.set("_jump_buffer", 0.12)
	var top := 0.0
	for i in 90:
		await physics_frame
		top = maxf(top, p.global_position.y)
	_check(absf(top - want) < 0.06, "peak %.3f m (want %.2f)" % [top, want])
	_check(p.is_on_floor() and p.global_position.y < 0.02, "back on the ground")

	print("== crouch in the open")
	var shape: CapsuleShape3D = (p.get_node("Shape") as CollisionShape3D).shape
	p.scripted_crouch = true
	await _frames(30)
	var eye_c: float = (p.get_node("Eyes") as Camera3D).position.y
	_check(p.is_crouched() and absf(shape.height - p.crouch_body_height) < 0.001, "capsule %.2f m" % shape.height)
	_check(absf(eye_c - p.crouch_eye_height) < 0.03, "eyes %.2f m" % eye_c)
	p.set("_jump_buffer", 0.12)
	await _frames(10)
	_check(p.is_crouched() and p.global_position.y < 0.02, "no jump while crouched")
	p.scripted_crouch = false
	await _frames(30)
	eye_c = (p.get_node("Eyes") as Camera3D).position.y
	_check(not p.is_crouched() and absf(eye_c - p.eye_height) < 0.03, "stands up again, eyes %.2f m" % eye_c)

	print("== under the beam")
	p.global_position = Vector3(3, 0, 0)
	p.scripted_crouch = true
	await _frames(10)
	p.scripted_input = Vector2(1, 0) # yaw 0: right = +x, walks in under the beam
	await _frames(150)
	p.scripted_input = Vector2.ZERO
	await _frames(10)
	_check(absf(p.global_position.x - 5.0) < 1.0, "crouched walk under the beam (x %.2f)" % p.global_position.x)
	p.global_position.x = 5.0
	p.scripted_crouch = false
	await _frames(20)
	_check(p.is_crouched(), "under the beam it stays crouched, even with the key released")
	p.global_position = Vector3(8, 0, 0)
	await _frames(20)
	_check(not p.is_crouched(), "out from under it stands up by itself")

	print("FAILURES: %d" % _fails)
	quit(1 if _fails > 0 else 0)
