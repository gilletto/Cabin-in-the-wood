extends SceneTree
# Micro-misure del modulo legna (usa e getta): costo di LogFactory.make,
# del bilancio termico per toppa, della texture di stato e del rifacimento
# della mesh. godot --headless --path . -s res://scripts/tests/fire_bench.gd
const LogFactory := preload("res://scripts/fire/log_factory.gd")

func _init() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var t0 := Time.get_ticks_usec()
	var lg = LogFactory.make(LogFactory.params_for("tondo", rng, "faggio", 0.15, 0.30, 0.10))
	print("make tondo 30x10: %.1f ms" % ((Time.get_ticks_usec() - t0) * 0.001))
	t0 = Time.get_ticks_usec()
	var lq = LogFactory.make(LogFactory.params_for("quarto", rng, "quercia", 0.15, 0.36, 0.17))
	print("make quarto 36x17: %.1f ms" % ((Time.get_ticks_usec() - t0) * 0.001))
	t0 = Time.get_ticks_usec()
	var lk = LogFactory.make(LogFactory.params_for("legnetto", rng, "abete", 0.12, 0.28, 0.03))
	print("make legnetto: %.1f ms" % ((Time.get_ticks_usec() - t0) * 0.001))
	var sg := PackedFloat32Array()
	sg.resize(lg.ns * 14)
	for s in lg.ns:
		var b: int = s * 14
		sg[b] = 20000.0
		sg[b + 4] = 0.3
		sg[b + 8] = 15000.0
		sg[b + 9] = 20000.0
		sg[b + 10] = 0.5
		sg[b + 12] = 1.0
		sg[b + 13] = pow(293.15, 4.0)
	var np := 0
	for i in lg.patch_count():
		if lg.patch_area(i) > 0.0:
			np += 1
	print("patches attive: %d / %d" % [np, lg.patch_count()])
	t0 = Time.get_ticks_usec()
	var n := 500
	for k in n:
		lg.thermal_step(0.4, sg, 0, 1.0)
	var us := float(Time.get_ticks_usec() - t0)
	print("thermal_step: %.1f us/step, %.2f us/patch" % [us / n, us / n / np])
	print(lg.state_summary())
	t0 = Time.get_ticks_usec()
	for k in n:
		lg.update_state_texture()
	us = float(Time.get_ticks_usec() - t0)
	print("state tex: %.1f us" % (us / n))
	var j = lg._make_job(true, true)
	t0 = Time.get_ticks_usec()
	j.run()
	print("remesh job (with components): %.1f ms" % ((Time.get_ticks_usec() - t0) * 0.001))
	lg.free()
	lq.free()
	lk.free()
	quit()
