extends SceneTree
## Prova del letto di braci da solo (senza ciocchi): un mucchio pieno (~1 L
## sotto il centro) contro poche braci sparse (~30 cm³ in tre punti).
## Uso: godot --headless --path . -s res://scripts/tests/fire_bed_probe.gd
## Il passo segue la combustione a 1x: un passo del letto ogni 3 tick da 0.1 s
## di gioco, PACE 6 → 1.8 s "veri" per passo.

const EmberBed := preload("res://scripts/fire/ember_bed.gd")
const H := 1.8
const PACE := 6.0


func _init() -> void:
	for cfg in ["mucchio", "sparse"]:
		var bed := EmberBed.new()
		root.add_child(bed)
		bed.setup(Vector2(0.64, 0.40))
		bed.t_env = 60.0
		if cfg == "mucchio":
			for i in 10:
				bed.add_coals(Vector3(randf_range(-0.12, 0.12), 0.0, randf_range(-0.06, 0.06)), 100.0e-6, 850.0)
		else:
			for p: Vector3 in [Vector3(-0.22, 0, -0.1), Vector3(0.05, 0, 0.12), Vector3(0.24, 0, -0.05)]:
				bed.add_coals(p, 10.0e-6, 850.0)
		print("== %s: %.0f cm³" % [cfg, bed.total_coal() * 1e6])
		var steps_per_game_min := int(60.0 * PACE / H)
		for minute in 13:
			print("  %2d min di gioco: %s  Tmax %.0f°C" % [minute, bed.debug_text(), _tmax(bed)])
			for k in steps_per_game_min:
				bed.begin_inputs()
				bed.step(H)
		bed.queue_free()
	quit()


func _tmax(bed) -> float:
	var m := 0.0
	for c in bed.coal.size():
		if bed.coal[c] > 1e-9:
			m = maxf(m, bed.temp[c])
	return m
