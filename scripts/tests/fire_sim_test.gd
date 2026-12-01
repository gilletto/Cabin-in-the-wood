extends Node3D
## Banco di prova del fuoco GPU (FireSim): un focolare di pietra scura delle misure del
## camino, 3 ciocchi cilindrici come ostacoli con emettitori sulle superfici, viste
## "camino", "da vicino" e "dalla sedia"; misura i ms GPU per qualità e salva schermate.
## Uso (finestra, serve la GPU):
##   godot --path . res://scenes/tests/fire_sim_test.tscn -- --shots=<cartella>
## Opzioni: --quality=<0|1|2> (una sola qualità), --quick, --fallback (particelle),
##   --look (solo schermate della qualità scelta, più tempi), --stress (64 emettitori + prove),
##   --set=nome=valore,nome=valore (prova dei parametri di FireSim senza toccare il codice).

const FireSim := preload("res://scripts/fire/fire_sim.gd")

const HEARTH_Y := 0.18 ## piano del focolare rialzato
const FIRE_Z := -0.25 ## centro del volume (il fondo del focolare è a z = -0.5, la bocca a z = 0)
const GRATE_TOP := 0.075

var fire: FireSim
var cam: Camera3D
var light: OmniLight3D
var ember_light: OmniLight3D
var shots_dir := ""
var only_quality := -1
var quick := false
var look := false
var stress := false
var bench := false
var under := false ## solo emettitori sotto i ciocchi (come la brace): il gas deve girarci attorno
var no_obstacles := false
var fallback := false
var logs: Array = [] ## [centro, asse (unitario), lunghezza, raggio]
var vp_rid: RID
var results: Array[String] = []
var t := 0.0
var emit_timer := 0.0
var views := {}
var overrides := {}


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots_dir = a.substr(8)
		elif a.begins_with("--quality="):
			only_quality = int(a.substr(10))
		elif a == "--quick":
			quick = true
		elif a == "--look":
			look = true
		elif a == "--rot":
			rotation_degrees.y = 90.0 # come il camino vero, ruotato sulla parete ovest
		elif a == "--under":
			under = true
		elif a == "--no-obstacles":
			no_obstacles = true
		elif a == "--bench":
			bench = true
		elif a == "--stress":
			stress = true
		elif a == "--fallback":
			fallback = true
		elif a.begins_with("--set="):
			for kv in a.substr(6).split(","):
				var p := kv.split("=")
				if p.size() == 2:
					overrides[p[0]] = float(p[1])
	if shots_dir != "":
		DirAccess.make_dir_recursive_absolute(shots_dir)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	print("GPU: ", RenderingServer.get_video_adapter_name(), " | ", RenderingServer.get_video_adapter_api_version())
	_build_scene()
	vp_rid = get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp_rid, true)
	_run()


func _build_scene() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.012, 0.011, 0.012)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.45, 0.42, 0.45)
	env.ambient_light_energy = 0.18
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.glow_enabled = true
	env.glow_intensity = 0.55
	env.glow_bloom = 0.03
	env.glow_hdr_threshold = 1.1
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.ssao_enabled = true
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	cam = Camera3D.new()
	cam.fov = 62.0
	add_child(cam)
	views = {
		"camino": [Vector3(0.0, 0.85, 1.15), Vector3(0.0, 0.36, FIRE_Z)],
		"vicino": [Vector3(0.1, 0.42, 0.32), Vector3(0.0, 0.42, FIRE_Z)],
		"sedia": [Vector3(0.35, 1.1, 1.55), Vector3(0.0, 0.38, FIRE_Z)],
		"lato": [Vector3(0.95, 0.5, FIRE_Z), Vector3(0.0, 0.45, FIRE_Z)],
	}
	_set_view("camino")

	_build_hearth()
	_build_logs()

	light = OmniLight3D.new()
	light.light_color = Color(1.0, 0.56, 0.24)
	light.omni_range = 6.0
	light.position = Vector3(0.0, HEARTH_Y + 0.55, 0.12) # sopra e davanti ai ciocchi: niente ombre nere davanti
	light.shadow_enabled = true
	light.light_size = 0.15
	add_child(light)
	ember_light = OmniLight3D.new()
	ember_light.light_color = Color(1.0, 0.35, 0.1)
	ember_light.omni_range = 1.2
	ember_light.light_energy = 0.4
	ember_light.position = Vector3(0.0, HEARTH_Y + 0.06, -0.15)
	add_child(ember_light)

	fire = FireSim.new()
	fire.name = "FireSim"
	fire.force_fallback = fallback
	fire.debug_timing = true
	fire.position = Vector3(0.0, HEARTH_Y, FIRE_Z)
	for k: String in overrides:
		fire.set(k, overrides[k])
	add_child(fire)
	fire.apply_look()


func _stone(albedo: Color, scale: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	var nt := NoiseTexture2D.new()
	var fn := FastNoiseLite.new()
	fn.frequency = 0.03
	fn.fractal_octaves = 4
	nt.noise = fn
	nt.seamless = true
	nt.width = 256
	nt.height = 256
	var g := Gradient.new()
	g.set_color(0, albedo.darkened(0.45))
	g.set_color(1, albedo.lightened(0.25))
	nt.color_ramp = g
	m.albedo_texture = nt
	m.uv1_triplanar = true
	m.uv1_scale = Vector3.ONE * scale
	m.roughness = 0.95
	return m


func _box(size: Vector3, pos: Vector3, mat: Material, rot_y := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.rotation.y = rot_y
	add_child(mi)
	return mi


func _build_hearth() -> void:
	var stone := _stone(Color(0.16, 0.15, 0.14), 2.5)
	var soot := _stone(Color(0.035, 0.032, 0.03), 3.0)
	var floor_mat := _stone(Color(0.1, 0.085, 0.075), 1.5)
	var iron := StandardMaterial3D.new()
	iron.albedo_color = Color(0.05, 0.05, 0.055)
	iron.metallic = 0.6
	iron.roughness = 0.55
	# Pavimento della stanza e focolare rialzato.
	_box(Vector3(5.0, 0.02, 5.0), Vector3(0, -0.01, 1.5), floor_mat)
	_box(Vector3(1.5, HEARTH_Y, 1.0), Vector3(0, HEARTH_Y * 0.5, 0.0), stone)
	# Petto del camino: due spalle ai lati della bocca, architrave, muro sopra.
	var open_w := 0.9
	var open_h := 0.75
	var face_z := 0.0
	_box(Vector3(0.3, 2.4, 0.45), Vector3(-(open_w * 0.5 + 0.15), 1.2, face_z - 0.225), stone)
	if not under: # con --under il lato destro è in sezione, per guardare il fuoco di fianco
		_box(Vector3(0.3, 2.4, 0.45), Vector3(open_w * 0.5 + 0.15, 1.2, face_z - 0.225), stone)
	_box(Vector3(open_w + 0.02, 0.22, 0.45), Vector3(0, HEARTH_Y + open_h + 0.11, face_z - 0.225), stone)
	_box(Vector3(1.5, 1.4, 0.45), Vector3(0, HEARTH_Y + open_h + 0.22 + 0.7, face_z - 0.225), stone)
	var mantel := StandardMaterial3D.new()
	mantel.albedo_color = Color(0.22, 0.13, 0.07)
	mantel.roughness = 0.8
	_box(Vector3(1.6, 0.1, 0.25), Vector3(0, HEARTH_Y + open_h + 0.27, 0.06), mantel)
	# Interno: fondo e fianchi svasati anneriti, cielo con la canna fumaria scura.
	_box(Vector3(0.7, 1.3, 0.06), Vector3(0, HEARTH_Y + 0.65, -0.53), soot)
	var splay := atan2(0.1, 0.5)
	_box(Vector3(0.06, 1.3, 0.55), Vector3(-0.4, HEARTH_Y + 0.65, -0.26), soot, -splay)
	if not under:
		_box(Vector3(0.06, 1.3, 0.55), Vector3(0.4, HEARTH_Y + 0.65, -0.26), soot, splay)
	_box(Vector3(0.9, 0.04, 0.5), Vector3(0, HEARTH_Y - 0.02 + 0.001, -0.25), soot)
	# Griglia di ghisa: due alari e quattro barre.
	for x in [-0.2, 0.2]:
		_box(Vector3(0.03, GRATE_TOP, 0.42), Vector3(x, HEARTH_Y + GRATE_TOP * 0.5, -0.25), iron)
	for i in 4:
		_box(Vector3(0.6, 0.015, 0.015), Vector3(0, HEARTH_Y + GRATE_TOP - 0.0075, -0.4 + i * 0.1), iron)


func _build_logs() -> void:
	var bark := StandardMaterial3D.new()
	bark.albedo_color = Color(0.045, 0.032, 0.024)
	bark.roughness = 0.9
	var end_grain := Color(0.5, 0.33, 0.2)
	# [centro, imbardata (gradi), lunghezza, raggio, beccheggio]
	var defs := [
		[Vector3(0.0, 0.0, -0.36), 6.0, 0.4, 0.06, 0.0],
		[Vector3(0.03, 0.0, -0.15), -9.0, 0.36, 0.055, 0.0],
		[Vector3(-0.02, 0.0, -0.255), 78.0, 0.32, 0.045, 0.0],
	]
	for i in defs.size():
		var d: Array = defs[i]
		var r: float = d[3]
		var c: Vector3 = d[0]
		c.y = HEARTH_Y + GRATE_TOP + r
		if i == 2:
			c.y = HEARTH_Y + GRATE_TOP + 0.095 # appoggiato di traverso sopra gli altri due
		var yaw := deg_to_rad(float(d[1]))
		var axis := Vector3(cos(yaw), 0.0, -sin(yaw))
		var mi := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = r
		cm.bottom_radius = r
		cm.height = d[2]
		cm.radial_segments = 20
		mi.mesh = cm
		var m := bark.duplicate() as StandardMaterial3D
		m.albedo_color = bark.albedo_color.lerp(end_grain, 0.15 * i)
		mi.material_override = m
		add_child(mi)
		# Il cilindro è lungo Y: lo si gira perché Y vada sull'asse del ciocco.
		mi.transform = Transform3D(Basis(Quaternion(Vector3.UP, axis)), c)
		logs.append([c, axis, float(d[2]), r])


func _set_view(n: String) -> void:
	var v: Array = views[n]
	cam.position = v[0]
	cam.look_at(to_global(v[1]))


## Emettitori come li darebbe la combustione: lungo i ciocchi, sulle superfici superiori
## e sui fianchi (più forti dove i ciocchi si guardano), spostati ~1.5 celle all'esterno.
func _emitters() -> Array:
	var out: Array = []
	if under:
		# Una fila di "braci" sotto i ciocchi: fiamma che sale e deve aggirarli.
		for i in 9:
			var x := -0.16 + i * 0.04
			for z in [-0.36, -0.15]:
				out.append({"pos": Vector3(x, HEARTH_Y + 0.035, z), "radius": 0.035, "fuel": 0.9, "heat": 1.0,
						"smoke": 0.1, "vel": Vector3.UP * 0.4})
		return out
	var off := 1.5 * fire.cell_size()
	var k := 0
	for L: Array in logs:
		var c: Vector3 = L[0]
		var axis: Vector3 = L[1]
		var length: float = L[2]
		var r: float = L[3]
		var side := axis.cross(Vector3.UP).normalized()
		var nseg := int(length / 0.05)
		for s in nseg:
			var u := (float(s) + 0.5) / nseg - 0.5
			var p0 := c + axis * u * length * 0.92
			for ang in [0.0, 1.2, -1.2, 2.1, -2.1]:
				k += 1
				var n := (Vector3.UP * cos(ang) + side * sin(ang)).normalized()
				# Come la combustione: brucia di più dove i ciocchi si guardano (si scaldano a
				# vicenda) e in alto; le facce esterne verso la stanza restano quasi spente.
				var facing := _facing(p0, n)
				if not stress and absf(ang) > 0.5 and facing < 0.5:
					continue
				if not stress and absf(ang) > 1.5 and (s + k) % 2 != 0:
					continue
				var w := 0.55 + 0.45 * sin(t * 0.7 + k * 1.37) * sin(t * 0.31 + k * 0.53)
				if absf(ang) > 1.5:
					w *= 0.8 # dal basso: il gas lambisce il ciocco salendo
				var end_fade := 1.0 - smoothstep(0.38, 0.5, absf(u))
				out.append({
					"pos": p0 + n * (r + off),
					"radius": 0.032,
					"fuel": clampf(w * (0.6 + 0.4 * end_fade), 0.0, 1.0),
					"heat": 0.9,
					"smoke": 0.12,
					"vel": n * 0.12 + Vector3.UP * 0.45,
				})
	return out


## 1 se dalla superficie in direzione n c'è un altro ciocco vicino (canale tra i ciocchi).
func _facing(p: Vector3, n: Vector3) -> float:
	var best := 0.0
	for L: Array in logs:
		var c: Vector3 = L[0]
		var axis: Vector3 = L[1]
		var d := p - c
		var radial := d - axis * d.dot(axis)
		if radial.length() < float(L[3]) * 1.2 and absf(d.dot(axis)) < float(L[2]) * 0.5:
			continue # è il ciocco stesso
		var to := (c + axis * clampf(d.dot(axis), -float(L[2]) * 0.5, float(L[2]) * 0.5)) - p
		if to.length() < 0.2:
			best = maxf(best, to.normalized().dot(n))
	return best


func _obstacles() -> Array:
	var out: Array = []
	for L: Array in logs:
		var c: Vector3 = L[0]
		var axis: Vector3 = L[1]
		var half := float(L[2]) * 0.5 - float(L[3])
		out.append({"a": c - axis * half, "b": c + axis * half, "radius": L[3]})
	return out


var feeding := true


func _process(delta: float) -> void:
	t += delta
	emit_timer -= delta
	if emit_timer <= 0.0:
		emit_timer = 0.1 # 10 Hz come il modello di combustione
		# La scena di prova lavora in coordinate locali: FireSim vuole il mondo.
		var em: Array = _emitters() if feeding else []
		for e: Dictionary in em:
			e.pos = global_transform * (e.pos as Vector3)
			e.vel = global_transform.basis * (e.vel as Vector3)
		var obs: Array = [] if no_obstacles else _obstacles()
		for o: Dictionary in obs:
			o.a = global_transform * (o.a as Vector3)
			o.b = global_transform * (o.b as Vector3)
		fire.set_emitters(em)
		fire.set_obstacles(obs)
	var f := 0.75 + 0.25 * sin(t * 2.3) * sin(t * 1.3 + 0.7) + 0.05 * sin(t * 11.0)
	light.light_energy = (0.2 + 1.8 * fire.light_hint) * f
	ember_light.light_energy = 0.15 + 0.5 * fire.light_hint


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _wait(sec: float) -> void:
	var t0 := t
	while t - t0 < sec:
		await get_tree().process_frame


func _shot(name: String) -> void:
	if shots_dir == "":
		return
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var path := shots_dir.path_join(name + ".png")
	img.save_png(path)
	print("SHOT ", path)


func _avg(a: PackedFloat64Array) -> float:
	if a.is_empty():
		return 0.0
	var s := 0.0
	for v in a:
		s += v
	return s / a.size()


## Tempo GPU del viewport: mediana e minimo (altri processi possono usare la GPU).
func _vp_gpu(frames: int) -> Dictionary:
	var g := PackedFloat64Array()
	var ft := PackedFloat64Array()
	for i in frames:
		await get_tree().process_frame
		g.append(RenderingServer.viewport_get_measured_render_time_gpu(vp_rid))
		ft.append(get_process_delta_time() * 1000.0)
	g.sort()
	ft.sort()
	return {"gpu": g[g.size() / 2], "min": g[0], "frame": ft[ft.size() / 2]}


## Come workbench.set_quality: Media e Bassa disegnano in 3D a risoluzione ridotta (FSR).
func _apply_viewport_quality(q: int) -> void:
	var vp := get_viewport()
	match q:
		0:
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR
			vp.scaling_3d_scale = 0.67
		1:
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR
			vp.scaling_3d_scale = 0.8
		2:
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
			vp.scaling_3d_scale = 1.0


func _measure_quality(q: int) -> void:
	_apply_viewport_quality(q)
	fire.set_quality(q)
	var g := fire.grid_size()
	var tag := "q%d_%dx%dx%d" % [q, g.x, g.y, g.z]
	_set_view("camino")
	await _wait(3.0 if quick else 5.0)
	await _shot(tag + "_camino_a")
	fire.reset_timing()
	var vol := fire.get_node("Volume") as MeshInstance3D
	var lines := []
	for vn: String in ["camino", "vicino", "sedia"]:
		_set_view(vn)
		await _frames(20)
		var on := await _vp_gpu(90)
		await _shot("%s_%s" % [tag, vn])
		vol.visible = false
		await _frames(10)
		var off := await _vp_gpu(90)
		vol.visible = true
		lines.append("%s: vp GPU med %.2f min %.2f ms, volume med %.2f min %.2f ms, frame %.2f ms" % [vn, on.gpu,
				on.min, on.gpu - off.gpu, on.min - off.min, on.frame])
	_set_view("camino")
	await _wait(0.6)
	await _shot(tag + "_camino_b")
	var st := fire.debug_stats()
	var sm := fire.gpu_ms_stats()
	var line := "RESULT %s hz=%.0f sim GPU/passo med %.3f min %.3f ms (min %.3f ms per frame a 60 fps) | %s | %s" % [
			tag, fire.sim_rate(), sm.x, sm.y, sm.y * fire.sim_rate() / 60.0, " ; ".join(lines), _fmt_stats(st)]
	print(line)
	results.append(line)


func _fmt_stats(st: Dictionary) -> String:
	if st.is_empty():
		return "-"
	return "Tmax=%.2f Tavg=%.4f fuel=%.2f smoke=%.2f prod=%.2f hot=%d vmax=%.1f m/s" % [st.temp_max, st.temp_avg,
			st.fuel_max, st.smoke_max, st.prod_max, st.hot_cells, st.vmax_cells * fire.cell_size()]


func _run() -> void:
	await _frames(5)
	if fallback:
		print("supported=", fire.is_supported())
		_set_view("camino")
		await _wait(3.0)
		await _shot("fallback_camino")
		_set_view("vicino")
		await _wait(1.0)
		await _shot("fallback_vicino")
		get_tree().quit()
		return
	if not fire.is_supported():
		push_error("FireSim non supportato su questo renderer")
		get_tree().quit()
		return
	if look:
		var q := only_quality if only_quality >= 0 else 1
		_apply_viewport_quality(q)
		fire.set_quality(q)
		_set_view("camino")
		await _wait(2.0)
		for i in 4:
			await _shot("look_q%d_camino_%d" % [q, i])
			await _wait(0.37)
		_set_view("vicino")
		await _wait(0.5)
		for i in 3:
			await _shot("look_q%d_vicino_%d" % [q, i])
			await _wait(0.29)
		_set_view("sedia")
		await _wait(0.4)
		await _shot("look_q%d_sedia" % q)
		_set_view("lato")
		await _wait(0.4)
		await _shot("look_q%d_lato" % q)
		print("STATS ", _fmt_stats(fire.debug_stats()), " light_hint=%.2f" % fire.light_hint)
		get_tree().quit()
		return
	if bench:
		await _bench()
		get_tree().quit()
		return
	var qs: Array = [only_quality] if only_quality >= 0 else [0, 1, 2]
	for q: int in qs:
		await _measure_quality(q)
	if stress:
		await _stress()
	print("==== SUMMARY ====")
	for l in results:
		print(l)
	await _frames(3)
	get_tree().quit()


## Confronto del costo del raymarch con varianti dei parametri (minimo su N frame).
func _bench() -> void:
	var qs: Array = [only_quality] if only_quality >= 0 else [0, 1, 2]
	var mat := fire.get_volume_material()
	var vol := fire.get_node("Volume") as MeshInstance3D
	for q: int in qs:
		_apply_viewport_quality(q)
		fire.set_quality(q)
		await _wait(3.0)
		var base_step: float = FireSim.TIERS[q].step
		var configs := [["base", base_step, 0.9, 0.25], ["no_detail", base_step, 0.0, 0.0],
				["step1.5x", base_step * 1.5, 0.9, 0.25]]
		fire.reset_timing()
		for vn: String in ["vicino", "camino", "sedia"]:
			_set_view(vn)
			await _frames(15)
			var parts := []
			var off_min := INF
			for c: Array in configs:
				mat.set_shader_parameter("step_cells", c[1])
				mat.set_shader_parameter("warp_cells", c[2])
				mat.set_shader_parameter("detail_amount", c[3])
				# Blocchi alternati acceso/spento: il minimo di ciascuno regge alla GPU condivisa.
				var on_min := INF
				for r in 5:
					vol.visible = false
					await _frames(3)
					off_min = minf(off_min, (await _vp_gpu(10)).min)
					vol.visible = true
					await _frames(3)
					on_min = minf(on_min, (await _vp_gpu(10)).min)
				parts.append("%s %.2f" % [c[0], on_min - off_min])
			var off := {"min": off_min}
			mat.set_shader_parameter("step_cells", base_step)
			mat.set_shader_parameter("warp_cells", 0.9)
			mat.set_shader_parameter("detail_amount", fire.detail_amount)
			var sm := fire.gpu_ms_stats()
			print("BENCH q%d %s: vp(off) min %.2f | volume min ms: %s | sim/passo min %.3f med %.3f" % [q, vn, off.min,
					", ".join(parts), sm.y, sm.x])


## Prove di robustezza: cambio qualità a raffica, sonno e risveglio, nessun emettitore.
func _stress() -> void:
	for i in 6:
		fire.set_quality(i % 3)
		await _frames(2)
	fire.set_quality(1)
	await _wait(1.0)
	feeding = false
	await _wait(fire.sleep_delay + 1.5)
	print("STRESS asleep after no emitters: ", fire.is_sleeping())
	await _shot("stress_asleep")
	feeding = true
	await _wait(2.0)
	print("STRESS awake again: ", not fire.is_sleeping())
	await _shot("stress_woken")
	# Fuori schermo: niente passi (nessun nuovo timestamp), poi riprende.
	cam.look_at(cam.global_position + global_transform.basis.z)
	await _frames(5)
	fire.reset_timing()
	await _wait(1.0)
	print("STRESS off-screen steps (expect -1): ", fire.gpu_ms_stats().x)
	_set_view("camino")
	await _wait(1.0)
	print("STRESS back on screen steps: ", fire.gpu_ms_stats().x > 0.0)
	await _shot("stress_back")
