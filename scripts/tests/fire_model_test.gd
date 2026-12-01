extends Node3D
## Banco di prova del modello di combustione (senza GPU).
##
##   godot --headless --path . res://scenes/tests/fire_model_test.tscn --fixed-fps 60 -- --scenario=<nome>
##
## Scenari: lone_log, three_logs, kindling_teepee ("castello" di legnetti),
## wet_log, embers_relight, collapse, perf (12 ciocchi), gallery (un pezzo per
## tipo e specie, da guardare con --shots).
## Opzioni: --tscale=N (velocità del tempo del fuoco, default 1), --minutes=M
## (minuti di gioco a 1x), --shots=<dir> (in finestra: foto ogni tanto),
## --probe=<nome> (bilancio di calore delle toppe del tratto centrale di quel
## ciocco), --no-adapt (turni fissi: misura il costo vero), --quiet.
## Stampa una cronologia compatta (ogni 10 s di gioco a 1x) e alla fine le
## verifiche dei comportamenti attesi (OK / FALLITO).
## Con --fixed-fps 60 il gioco avanza di 1/60 s per fotogramma senza aspettare
## l'orologio: 15 minuti di fuoco girano in poche decine di secondi.

const LogFactory := preload("res://scripts/fire/log_factory.gd")
const Combustion := preload("res://scripts/fire/combustion.gd")
const EmberBed := preload("res://scripts/fire/ember_bed.gd")

const GRATE_TOP := 0.06
const BED_SIZE := Vector2(0.72, 0.36)

var scenario := "lone_log"
var tscale := 1.0
var minutes := -1.0
var shots_dir := ""
var quiet := false
var no_adapt := false

var comb: Node
var bed: Node3D
var rng := RandomNumberGenerator.new()
var tracked: Dictionary = {}      # nome → ciocco
var first: Dictionary = {}        # evento/condizione → t (s a 1x)
var counts: Dictionary = {}
var _next_print := 0.0
var _next_logs := 0.0
var _next_shot := 0.0
var _started := false
var _t_start_frames := 0
var _end_t := 600.0
var _ms_samples: Array = []
var _y_after_split: Dictionary = {}
var _split_t := -1.0
var _pieces: Array = []
var _scenario_list: Array = []
var _cam: Camera3D
var _hrr_max := 0.0
var _flame_secs := 0.0
var _flame_after_pilot := 0.0
var _last_flame_t := -1.0
var _settle := 0.0


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--scenario="):
			scenario = a.get_slice("=", 1)
		elif a.begins_with("--tscale="):
			tscale = float(a.get_slice("=", 1))
		elif a.begins_with("--minutes="):
			minutes = float(a.get_slice("=", 1))
		elif a.begins_with("--shots="):
			shots_dir = a.get_slice("=", 1)
		elif a.begins_with("--probe="):
			probe_tag = a.get_slice("=", 1)
		elif a == "--no-adapt":
			no_adapt = true
		elif a == "--quiet":
			quiet = true
	rng.seed = 1234
	_build_world()
	_setup_scenario()
	print("=== scenario %s  (tempo x%.0f, durata %.0f s a 1x) ===" % [scenario, tscale, _end_t])


func _build_world() -> void:
	var floor_body := StaticBody3D.new()
	floor_body.collision_layer = 1
	var fs := CollisionShape3D.new()
	fs.shape = WorldBoundaryShape3D.new()
	floor_body.add_child(fs)
	add_child(floor_body)
	# griglia: sbarre lungo z (i ciocchi ci stanno di traverso, lungo x)
	for i in 6:
		var bar := StaticBody3D.new()
		bar.collision_layer = 1
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(0.014, 0.018, 0.34)
		cs.shape = bs
		bar.add_child(cs)
		bar.position = Vector3(-0.25 + i * 0.1, GRATE_TOP - 0.009, 0.0)
		add_child(bar)
	bed = EmberBed.new()
	bed.name = "EmberBed"
	add_child(bed)
	bed.setup(BED_SIZE)
	comb = Combustion.new()
	comb.name = "Combustion"
	add_child(comb)
	comb.set_ember_bed(bed)
	comb.set_time_scale(tscale)
	comb.event.connect(_on_event)
	if no_adapt:
		comb.adaptive_budget = false
	if shots_dir != "":
		_build_view()


func _build_view() -> void:
	_cam = Camera3D.new()
	_cam.fov = 50.0
	add_child(_cam)
	if scenario == "gallery":
		_cam.look_at_from_position(Vector3(0.0, 0.85, 0.65), Vector3(0.0, 0.0, -0.08))
	else:
		_cam.look_at_from_position(Vector3(0.0, 0.42, 0.75), Vector3(0.0, 0.1, 0.0))
	_cam.make_current()
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.03, 0.025, 0.02)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.5, 0.45, 0.4)
	e.ambient_light_energy = 0.35
	e.tonemap_mode = Environment.TONE_MAPPER_AGX
	e.glow_enabled = true
	e.glow_intensity = 0.6
	env.environment = e
	add_child(env)
	var l := DirectionalLight3D.new()
	l.rotation_degrees = Vector3(-50, 30, 0)
	l.light_energy = 0.6
	add_child(l)
	var floor_mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(2, 2)
	floor_mi.mesh = pm
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.25, 0.23, 0.22)
	floor_mi.material_override = fm
	floor_mi.position.y = -0.001
	add_child(floor_mi)
	for i in 6:
		var bar := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.014, 0.018, 0.34)
		bar.mesh = bm
		var im := StandardMaterial3D.new()
		im.albedo_color = Color(0.08, 0.08, 0.085)
		im.metallic = 0.6
		bar.material_override = im
		bar.position = Vector3(-0.25 + i * 0.1, GRATE_TOP - 0.009, 0.0)
		add_child(bar)


# ------------------------------------------------------------------ scenari

func _spawn(tag: String, kind: String, species: String, moisture: float, length: float, diameter: float,
		pos: Vector3, yaw_deg: float, pitch_deg := 0.0, roll_deg := 0.0) -> RigidBody3D:
	var p := LogFactory.params_for(kind, rng, species, moisture, length, diameter)
	var lg := LogFactory.make(p)
	add_child(lg)
	lg.global_transform = Transform3D(Basis.from_euler(Vector3(deg_to_rad(roll_deg), deg_to_rad(yaw_deg), deg_to_rad(pitch_deg)), EULER_ORDER_YXZ), pos)
	comb.register_log(lg)
	tracked[tag] = lg
	return lg


func _setup_scenario() -> void:
	match scenario:
		"lone_log":
			_end_t = 720.0
			var r := 0.05
			_spawn("ciocco", "tondo", "faggio", 0.15, 0.30, 0.10, Vector3(0, GRATE_TOP + r + 0.006, 0), 0.0)
			_pilot_later(Vector3(0.0, 0.045, 0.0))
		"three_logs":
			_end_t = 900.0
			_spawn("basso_A", "tondo", "faggio", 0.15, 0.30, 0.09, Vector3(0, GRATE_TOP + 0.045 + 0.006, -0.065), 0.0)
			_spawn("basso_B", "tondo", "faggio", 0.15, 0.30, 0.09, Vector3(0, GRATE_TOP + 0.045 + 0.006, 0.065), 0.0)
			_spawn("sopra", "tondo", "faggio", 0.15, 0.30, 0.09, Vector3(0, GRATE_TOP + 0.09 + 0.045 + 0.01, 0.0), 90.0)
			_spawn("legnetto_1", "legnetto", "abete", 0.12, 0.25, 0.028, Vector3(0.0, GRATE_TOP + 0.015, -0.012), 0.0)
			_spawn("legnetto_2", "legnetto", "abete", 0.12, 0.25, 0.028, Vector3(0.0, GRATE_TOP + 0.015, 0.018), 0.0)
			_pilot_later(Vector3(0.0, 0.045, 0.0))
		"wet_log":
			_end_t = 900.0
			_spawn("umido_A", "tondo", "faggio", 0.42, 0.30, 0.09, Vector3(0, GRATE_TOP + 0.045 + 0.006, -0.065), 0.0)
			_spawn("umido_B", "tondo", "faggio", 0.42, 0.30, 0.09, Vector3(0, GRATE_TOP + 0.045 + 0.006, 0.065), 0.0)
			_spawn("umido_sopra", "tondo", "faggio", 0.42, 0.30, 0.09, Vector3(0, GRATE_TOP + 0.09 + 0.045 + 0.01, 0.0), 90.0)
			_spawn("legnetto_1", "legnetto", "abete", 0.12, 0.25, 0.028, Vector3(0.0, GRATE_TOP + 0.015, -0.012), 0.0)
			_spawn("legnetto_2", "legnetto", "abete", 0.12, 0.25, 0.028, Vector3(0.0, GRATE_TOP + 0.015, 0.018), 0.0)
			_pilot_later(Vector3(0.0, 0.045, 0.0))
		"kindling_teepee":
			# "castello" di legnetti (due strati incrociati) sopra l'accendifuoco
			_end_t = 300.0
			for i in 3:
				_spawn("legnetto_%d" % i, "legnetto", "abete", 0.12, 0.24, 0.026,
						Vector3(0.0, GRATE_TOP + 0.013, -0.05 + i * 0.05), 0.0)
			for i in 3:
				_spawn("legnetto_%d" % (i + 3), "legnetto", ["abete", "betulla", "faggio"][i], 0.12, 0.22, 0.026,
						Vector3(-0.06 + i * 0.06, GRATE_TOP + 0.04, 0.0), 90.0)
			_pilot_later(Vector3(0.0, 0.045, 0.0))
		"embers_relight":
			_end_t = 480.0
			# un letto di braci vive, come dopo un'ora di fuoco
			for cz in 6:
				for cx in 10:
					bed.add_coals(Vector3(-0.16 + cx * 0.035, 0.0, -0.08 + cz * 0.032), 10.0e-6, 820.0)
			_spawn("nuovo", "mezzo", "quercia", 0.16, 0.28, 0.12, Vector3(0, GRATE_TOP + 0.05, 0), 0.0, 0.0, 180.0)
		"collapse":
			_end_t = 1500.0
			_spawn("appoggio_A", "tondo", "faggio", 0.15, 0.32, 0.10, Vector3(0, GRATE_TOP + 0.05 + 0.006, -0.075), 0.0)
			_spawn("appoggio_B", "tondo", "faggio", 0.15, 0.32, 0.10, Vector3(0, GRATE_TOP + 0.05 + 0.006, 0.075), 0.0)
			_spawn("traverso", "tondo", "betulla", 0.15, 0.32, 0.075, Vector3(0, GRATE_TOP + 0.10 + 0.0375 + 0.01, 0.0), 90.0)
			tracked.traverso.split.connect(_on_main_split)
			_spawn("legnetto_1", "legnetto", "abete", 0.12, 0.25, 0.028, Vector3(0.0, GRATE_TOP + 0.015, -0.015), 0.0)
			_spawn("legnetto_2", "legnetto", "abete", 0.12, 0.25, 0.028, Vector3(0.0, GRATE_TOP + 0.015, 0.015), 0.0)
			_spawn("legnetto_3", "legnetto", "betulla", 0.12, 0.25, 0.026, Vector3(0.0, GRATE_TOP + 0.045, 0.0), 0.0)
			_pilot_later(Vector3(0.0, 0.045, 0.0))
		"gallery":
			# un pezzo per tipo e specie, fermi, per guardarli (con --shots)
			_end_t = 2.0
			var kinds := ["tondo", "mezzo", "quarto", "nodoso", "legnetto"]
			var sps := ["faggio", "quercia", "betulla", "abete"]
			for i in kinds.size():
				for j in sps.size():
					var lg := _spawn("g%d%d" % [i, j], kinds[i], sps[j], 0.15 if j != 2 else 0.4, 0.26, -1.0,
							Vector3(-0.45 + j * 0.3, 0.12, -0.5 + i * 0.22), 0.0, 0.0, 30.0 * i)
					lg.freeze = true
		"perf":
			_end_t = 240.0
			var zs := [-0.14, -0.047, 0.047, 0.14]
			for i in 4:
				_spawn("p%d" % i, "tondo", ["faggio", "quercia", "betulla", "abete"][i], 0.15, 0.30, 0.085,
						Vector3(0, GRATE_TOP + 0.043 + 0.006, zs[i]), 0.0)
			for i in 4:
				_spawn("q%d" % i, "mezzo" if i % 2 == 0 else "quarto", "faggio", 0.15, 0.26, 0.12,
						Vector3(-0.15 + i * 0.1, GRATE_TOP + 0.085 + 0.06, 0.0), 90.0)
			for i in 4:
				_spawn("r%d" % i, "tondo", "abete", 0.15, 0.30, 0.08,
						Vector3(0, GRATE_TOP + 0.21 + 0.04, zs[i]), 0.0)
			_pilot_later(Vector3(-0.1, 0.045, 0.0))
			_pilot_later(Vector3(0.1, 0.045, 0.0))
		_:
			push_error("scenario sconosciuto: " + scenario)
			get_tree().quit(1)
	if minutes > 0.0:
		_end_t = minutes * 60.0


var _pilot_pos: Array = []


func _pilot_later(p: Vector3) -> void:
	_pilot_pos.append(p)


# ------------------------------------------------------------------ ciclo

func _process(delta: float) -> void:
	# prima si lasciano posare i ciocchi (1 s), poi si accende
	if not _started:
		_settle += delta
		if _settle < 1.0:
			comb.set_time_scale(0.0)
			return
		_started = true
		comb.set_time_scale(tscale)
		comb.sim_time = 0.0
		comb.game_time = 0.0
		for p in _pilot_pos:
			comb.ignite_pilot(p, 2.0, 100.0)
		_print_header()
		return
	var t: float = comb.sim_time / Combustion.PACE
	if comb.last_tick_ms > 0.0:
		_ms_samples.append(comb.last_tick_ms)
	_hrr_max = maxf(_hrr_max, comb.hrr_kw())
	var any_fl := false
	for lg in _valid_logs():
		if lg.flaming_count > 0:
			any_fl = true
	if any_fl:
		_flame_secs += delta * tscale
		_last_flame_t = t
	_checks(t)
	if t >= _next_print:
		_next_print += 10.0
		_print_line(t)
		_probe()
		if t >= _next_logs:
			_next_logs += 60.0 if quiet else 30.0
			print(comb.log_lines())
	if shots_dir != "" and t >= _next_shot:
		_next_shot += 30.0 if scenario != "kindling_teepee" else 10.0
		_shot(t)
	if t >= _end_t:
		_finish(t)


func _print_header() -> void:
	print("   t(s)    HRR kW  fiamme  braci  emett  bed                                         ms/tick(avg/max)")


var _ms_win_max := 0.0


func _print_line(t: float) -> void:
	var nfl := 0
	var ngl := 0
	for lg in _valid_logs():
		if lg.flaming_count > 0:
			nfl += 1
		elif lg.glow_area > 1e-4:
			ngl += 1
	var mx := 0.0
	var avg := 0.0
	var n := 0
	for i in range(maxi(0, _ms_samples.size() - 100), _ms_samples.size()):
		mx = maxf(mx, _ms_samples[i])
		avg += _ms_samples[i]
		n += 1
	avg /= maxf(n, 1)
	print("  %5.0f  %7.2f   %2d/%-2d   %2d    %2d    %-42s  %.2f / %.2f" % [t, comb.hrr_kw(), nfl, _valid_logs().size(), ngl,
			comb.emitters().size(), bed.debug_text(), avg, mx])


func _checks(t: float) -> void:
	for tag in tracked:
		var lg = tracked[tag]
		if not is_instance_valid(lg):
			continue
		if lg.flaming_count > 0 and not first.has("fiamma:" + tag):
			first["fiamma:" + tag] = t
		if lg.flaming_count == 0 and first.has("fiamma:" + tag) and not first.has("spenta:" + tag):
			first["spenta:" + tag] = t
		if lg.glow_area > 1e-4 and not first.has("brace:" + tag):
			first["brace:" + tag] = t
	if not _pieces.is_empty():
		for p in _pieces:
			if is_instance_valid(p):
				var id: int = p.get_instance_id()
				if not _y_after_split.has(id):
					_y_after_split[id] = [p.global_position.y, p.global_position.y]
				else:
					_y_after_split[id][1] = minf(float(_y_after_split[id][1]), p.global_position.y)


func _on_event(kind: String, pos: Vector3, strength: float) -> void:
	var t: float = comb.sim_time / Combustion.PACE
	counts[kind] = int(counts.get(kind, 0)) + 1
	if not first.has(kind):
		first[kind] = t
	if kind == "collapse" and strength >= 1.0:
		print("  >>> %.0f s: rottura in (%.2f, %.2f, %.2f)" % [t, pos.x, pos.y, pos.z])


# Il ciocco di traverso si spezza: si seguono i suoi pezzi (cadono?).
func _on_main_split(pieces: Array) -> void:
	if _split_t >= 0.0:
		return
	_split_t = comb.sim_time / Combustion.PACE
	_pieces = pieces.duplicate()
	var line := "  >>> %.0f s: IL CIOCCO DI TRAVERSO SI SPEZZA in %d pezzi:" % [_split_t, pieces.size()]
	for p in pieces:
		line += " (y %.3f, %.0f cm³)" % [(p as Node3D).global_position.y, p.volume() * 1e6]
	print(line)


func _shot(t: float) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(shots_dir)
	img.save_png(shots_dir.path_join("%s_%04d.png" % [scenario, int(t)]))


func _finish(t: float) -> void:
	set_process(false)
	_print_line(t)
	print(comb.log_lines())
	print("--- eventi: %s" % str(counts))
	var keys := first.keys()
	keys.sort_custom(func(a, b) -> bool: return float(first[a]) < float(first[b]))
	var line := "--- tempi (s a 1x):"
	for k in keys:
		line += "  %s=%.0f" % [k, first[k]]
	print(line)
	var avg := 0.0
	var mx := 0.0
	var n := 0
	for i in range(mini(20, _ms_samples.size()), _ms_samples.size()):
		avg += _ms_samples[i]
		mx = maxf(mx, _ms_samples[i])
		n += 1
	avg /= maxf(n, 1)
	print("--- ms/tick: media %.3f  max %.3f  (%d tick)  HRR max %.1f kW  fiamme per %.0f s  turno %d (+%d adattivo)" % [avg, mx, n, _hrr_max, _flame_secs, comb._stride, comb._stride_bias])
	print("--- costi cumulati (ms): " + comb.prof_text())
	_verify(avg)
	get_tree().quit()


func _ok(cond: bool, what: String) -> void:
	print(("  OK       " if cond else "  FALLITO  ") + what)


func _t(k: String) -> float:
	return float(first.get(k, -1.0))


func _verify(avg_ms: float) -> void:
	print("--- verifiche:")
	match scenario:
		"lone_log":
			var ign := _t("fiamma:ciocco")
			var out := _t("spenta:ciocco")
			_ok(ign >= 0.0 and ign < 90.0, "il ciocco prende fuoco con l'accendifuoco (%.0f s)" % ign)
			_ok(out > 0.0 and out < 420.0, "da solo le fiamme si spengono (%.0f s)" % out)
			var lg = tracked.get("ciocco")
			_ok(is_instance_valid(lg) and lg.flaming_count == 0, "alla fine niente fiamme")
			_ok(first.has("brace:ciocco"), "resta brace/carbone che cova")
		"three_logs", "wet_log":
			var a := _t("fiamma:basso_A") if scenario == "three_logs" else _t("fiamma:umido_A")
			var top := _t("fiamma:sopra") if scenario == "three_logs" else _t("fiamma:umido_sopra")
			_ok(a >= 0.0, "i ciocchi prendono fuoco (%.0f s, sopra %.0f s)" % [a, top])
			if scenario == "three_logs":
				_ok(_flame_secs > 300.0, "fiamme per minuti (%.0f s)" % _flame_secs)
			else:
				_ok(a > 20.0, "la legna umida prende più tardi di quella secca (~15 s): %.0f s" % a)
			if scenario == "wet_log":
				_ok(int(counts.get("hiss", 0)) >= 5, "la legna umida sfrigola (%d)" % int(counts.get("hiss", 0)))
		"kindling_teepee":
			var k0 := 1e9
			for i in 6:
				var tt := _t("fiamma:legnetto_%d" % i)
				if tt >= 0.0:
					k0 = minf(k0, tt)
			_ok(k0 >= 8.0 and k0 <= 30.0, "i legnetti prendono in 10-30 s (%.0f s)" % k0)
		"embers_relight":
			var r := _t("fiamma:nuovo")
			_ok(r >= 0.0 and r < 180.0, "ciocco nuovo sulle braci si riaccende (%.0f s)" % r)
		"collapse":
			_ok(_split_t > 0.0, "il ciocco di traverso si rompe (%.0f s)" % _split_t)
			var dropped := 0.0
			for id in _y_after_split:
				dropped = maxf(dropped, float(_y_after_split[id][0]) - float(_y_after_split[id][1]))
			_ok(dropped > 0.03, "un pezzo perde l'appoggio e cade (%.1f cm)" % (dropped * 100.0))
		"perf":
			_ok(avg_ms <= 1.5, "costo medio per tick con 12 ciocchi ≤ 1.5 ms (%.2f)" % avg_ms)


func _valid_logs() -> Array:
	var out: Array = []
	for lg in comb.logs:
		if is_instance_valid(lg) and not lg.is_queued_for_deletion():
			out.append(lg)
	return out


# Sonda: il bilancio delle toppe del tratto centrale di un ciocco (W/m²).
var probe_tag := ""


func _probe() -> void:
	if probe_tag == "all":
		# tutti i ciocchi in gioco (anche i pezzi nati dalle rotture)
		for lg in _valid_logs():
			lg.debug_patch = lg.ns / 2
			print("    -- %s V%.0fcc fl%d" % [String(lg.params.get("kind", "")), lg.volume() * 1e6, lg.flaming_count])
			_probe_lines(lg)
		return
	if probe_tag == "" or not tracked.has(probe_tag) or not is_instance_valid(tracked[probe_tag]):
		return
	var lg = tracked[probe_tag]
	lg.debug_patch = lg.ns / 2
	_probe_lines(lg)


func _probe_lines(lg) -> void:
	for k in lg.debug_info:
		var d: Dictionary = lg.debug_info[k]
		var line := "      [%d ny%+.1f] T%4.0f fl%d c%4.1f m%.2f mf%4.1f | in: rad%5.1f bed%5.1f self%5.1f wrap%5.1f adj%5.1f up%5.1f ox%5.1f | out: em%5.1f conv%4.1f core%4.1f" % [
			k, d.ny, d.T, int(d.fl), d.c, d.m, d.mf, d.rad * 0.001, d.bed * 0.001, d.self * 0.001, d.wrap * 0.001,
			d.adj * 0.001, d.up * 0.001, d.ox * 0.001, d.em * 0.001, d.conv * 0.001, d.core * 0.001]
		print(line)
