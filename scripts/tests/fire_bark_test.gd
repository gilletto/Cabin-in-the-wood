extends SceneTree
## Prova visiva della corteccia fotografica e delle differenze del legno interno.
## Uso: godot --path . -s res://scripts/tests/fire_bark_test.gd -- --shots=<cartella>
## Fila di ciocchi: una riga per specie, tre ciocchi diversi per riga (due tondi
## e un mezzo), fotografati con la corteccia procedurale (stile 0) e con la foto
## (stile 1), poi le teste da vicino per vedere gli anelli.

const LogFactory := preload("res://scripts/fire/log_factory.gd")
const BarkTextures := preload("res://scripts/fire/bark_textures.gd")

var _dir := ""
var _logs: Array = []


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			_dir = a.substr(8)
	if _dir != "":
		DirAccess.make_dir_recursive_absolute(_dir)
	_run.call_deferred()


func _run() -> void:
	var root := Node3D.new()
	get_root().add_child(root)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.05, 0.045, 0.04)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.8, 0.75, 0.7)
	e.ambient_light_energy = 0.35
	e.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.environment = e
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -35, 0)
	sun.light_energy = 1.6
	sun.light_color = Color(1.0, 0.9, 0.78)
	sun.shadow_enabled = true
	root.add_child(sun)
	var cam := Camera3D.new()
	cam.fov = 40.0
	root.add_child(cam)
	cam.make_current()
	var rng := RandomNumberGenerator.new()
	var species := ["faggio", "quercia", "betulla", "abete"]
	var kinds := ["tondo", "tondo", "mezzo"]
	for si in species.size():
		for ki in kinds.size():
			rng.seed = 1000 + si * 31 + ki * 7
			var p: Dictionary = LogFactory.params_for(kinds[ki], rng, species[si], 0.15)
			p["length"] = 0.30
			var lg: RigidBody3D = LogFactory.make(p)
			lg.freeze = true
			root.add_child(lg)
			lg.global_position = Vector3((ki - 1) * 0.36, 0.0, -si * 0.2)
			# corteccia verso la camera, i mezzi con lo spacco in alto
			lg.rotation_degrees = Vector3(-90.0 if kinds[ki] == "mezzo" else 0.0, 0, 0)
			_logs.append(lg)
	for i in 12:
		await process_frame
	for st in [0, 1]:
		BarkTextures.style = st
		for lg in _logs:
			lg.call("refresh_bark")
		# fianco: corteccia
		cam.global_position = Vector3(0.0, 0.42, 0.55)
		cam.look_at(Vector3(0.0, 0.0, -0.3))
		await _shot("fila_stile%d" % st)
		# da vicino: quercia e betulla
		cam.global_position = Vector3(-0.2, 0.14, -0.05)
		cam.look_at(Vector3(-0.2, 0.0, -0.32))
		await _shot("vicino_stile%d" % st)
	# teste: anelli diversi nella stessa specie
	cam.global_position = Vector3(0.75, 0.25, -0.3)
	cam.look_at(Vector3(0.0, 0.0, -0.3))
	await _shot("teste")
	quit()


func _shot(n: String) -> void:
	for i in 6:
		await process_frame
	if _dir != "":
		get_root().get_texture().get_image().save_png(_dir.path_join(n + ".png"))
		print("foto ", n)
