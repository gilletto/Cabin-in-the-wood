extends "res://scripts/tests/fire_sim_test.gd"
## Misura del MOTO del fuoco (stessa scena di fire_sim_test, qualità Media, vista "camino"):
## - ogni 6 frame legge la temperatura dalla GPU (solo debug) e scrive in field.csv il
##   baricentro laterale delle fiamme, l'inclinazione (pendenza del baricentro con la quota),
##   larghezza, altezza e il baricentro delle sorgenti;
## - salva il ritaglio della fiamma di ogni frame (pieno per i primi secondi, ridotto dopo):
##   periodicità, sbuffi e fogli di provini li calcola motion_analyze.py.
## Va lanciato a passo fisso, così un frame vale sempre 1/30 s:
##   godot --path . --fixed-fps 30 res://scenes/tests/fire_motion_test.tscn -- --out=<cartella>
## Opzioni: --dur=40 (s registrati), --warm=8 (s di avvio), --full=12 (s a piena risoluzione),
##   --pops (scoppiettii finti verso FireSim.on_fire_event, come fa il camino),
##   --set=nome=valore,... (parametri di FireSim, vedi fire_sim_test), --mirror (catasta di
##   prova specchiata), --real (camino vero con catasta incrociata, accesa a x10 per 6 s poi x1).

var out_dir := ""
var dur := 40.0
var warm := 8.0
var full_sec := 12.0
var fake_pops := false
var crop := Rect2i()
var px_per_m := 1.0
var rng := RandomNumberGenerator.new()
var mirror := false ## sorgenti e ostacoli specchiati in x: l'inclinazione dovuta alla catasta cambia segno
var real := false ## il camino vero (fireplace.tscn) con la catasta incrociata e la combustione
var fp: Node3D
## "sim:nome=valore", "mat:nome=valore" o "shader:<file .gdshader>": costo GPU con e senza, a
## blocchi alternati (minimo di ogni blocco: regge alla GPU condivisa con altri processi).
## Niente registrazione.
var ab := ""
var view := "camino" ## vista della scena di prova (camino, vicino, sedia, lato)


func _ab_test() -> void:
	var parts := ab.split(":", true, 1)
	var mat := fire.get_volume_material()
	var on_sim := parts[0] == "sim"
	var nm := ""
	var val: Variant = null
	var base: Variant = null
	if parts[0] == "shader":
		# "shader:<percorso assoluto>": il raymarch del progetto contro un'altra versione
		var alt := Shader.new()
		alt.code = FileAccess.get_file_as_string(parts[1])
		nm = "shader"
		base = mat.shader
		val = alt
	else:
		var kv := parts[1].split("=")
		nm = kv[0]
		val = float(kv[1])
		base = fire.get(nm) if on_sim else mat.get_shader_parameter(nm)
		if base == null:
			base = RenderingServer.shader_get_parameter_default(mat.shader.get_rid(), nm)
	var sim_min := [INF, INF]
	var sim_med: Array = [[], []]
	var vp_min := [INF, INF]
	for r in 14:
		for c in 2:
			var v: Variant = base if c == 0 else val
			if on_sim:
				fire.set(nm, v)
			elif nm == "shader":
				mat.shader = v
			else:
				mat.set_shader_parameter(nm, v)
			await _frames(8)
			fire.reset_timing()
			var g := await _vp_gpu(30)
			await _frames(4)
			var sm := fire.gpu_ms_stats()
			sim_min[c] = minf(sim_min[c], sm.y)
			(sim_med[c] as Array).append(sm.x)
			vp_min[c] = minf(vp_min[c], g.min)
	for c in 2:
		var m: Array = sim_med[c]
		m.sort()
		print("AB %s %s=%s: sim/passo min %.3f med %.3f ms | viewport GPU min %.2f ms" % [parts[0], nm,
				("progetto" if nm == "shader" and c == 0 else "alternativo" if nm == "shader" else str(base if c == 0 else val)),
				sim_min[c], m[m.size() / 2], vp_min[c]])


func _build_scene() -> void:
	if not real:
		super._build_scene()
		return
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.012, 0.011, 0.012)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.45, 0.42, 0.45)
	env.ambient_light_energy = 0.18
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.glow_enabled = true
	env.glow_intensity = 0.55
	env.glow_hdr_threshold = 1.1
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var floor_body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	cs.shape = WorldBoundaryShape3D.new()
	floor_body.add_child(cs)
	add_child(floor_body)
	fp = (load("res://scenes/fireplace.tscn") as PackedScene).instantiate()
	fp.transform = Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(-4.0, 0.0, 3.0))
	add_child(fp)
	fire = fp.get("fire_sim")
	fire.debug_timing = true
	cam = Camera3D.new()
	add_child(cam)
	cam.global_transform = fp.call("get_view_transform")
	cam.fov = float(fp.call("get_view_fov"))
	cam.make_current()


## Come fire_integ_test "incrociata": legnetti sulla griglia, due ciocchi paralleli, uno di traverso.
func _build_pile() -> void:
	var zc := 0.30
	for z: float in [zc - 0.015, zc + 0.02]:
		fp.call("place_log", fp.call("take_log_from_bag", "legnetto"), Vector3(0.0, 0.29, z), 0.0)
		await _wait(0.6)
	var a: RigidBody3D = fp.call("take_log_from_bag", "mezzo")
	var b: RigidBody3D = fp.call("take_log_from_bag", "tondo")
	var span := float(a.call("radius_avg")) + float(b.call("radius_avg")) + 0.035
	fp.call("place_log", a, Vector3(0.0, 0.36, zc - span * 0.5), 0.0)
	await _wait(0.8)
	fp.call("place_log", b, Vector3(0.0, 0.36, zc + span * 0.5), 0.0)
	await _wait(0.8)
	fp.call("place_log", fp.call("take_log_from_bag", "legnetto"), Vector3(0.0, 0.42, zc), 0.0)
	await _wait(0.6)
	fp.call("place_log", fp.call("take_log_from_bag", "quarto"), Vector3(0.0, 0.55, zc), 90.0)
	await _wait(0.8)
	fp.call("place_log", fp.call("take_log_from_bag", "legnetto"), Vector3(0.09, 0.6, zc), 90.0)
	await _wait(1.5)


func _process(delta: float) -> void:
	if real:
		t += delta
		return
	super._process(delta)


func _emitters() -> Array:
	if real:
		var comb: Node = fp.get("combustion")
		var list: Array = comb.call("emitters") if comb else []
		var out: Array = []
		for e: Dictionary in list:
			# il resto del test lavora in coordinate di questo nodo (identità qui)
			out.append({"pos": global_transform.affine_inverse() * (e.pos as Vector3), "radius": e.radius,
					"fuel": e.fuel})
		return out
	var out: Array = super._emitters()
	if mirror:
		for e: Dictionary in out:
			e.pos = Vector3(-(e.pos as Vector3).x, (e.pos as Vector3).y, (e.pos as Vector3).z)
			e.vel = Vector3(-(e.vel as Vector3).x, (e.vel as Vector3).y, (e.vel as Vector3).z)
	return out


func _obstacles() -> Array:
	var out: Array = super._obstacles()
	if mirror:
		for o: Dictionary in out:
			o.a = Vector3(-(o.a as Vector3).x, (o.a as Vector3).y, (o.a as Vector3).z)
			o.b = Vector3(-(o.b as Vector3).x, (o.b as Vector3).y, (o.b as Vector3).z)
	return out


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_dir = a.substr(6)
		elif a.begins_with("--dur="):
			dur = float(a.substr(6))
		elif a.begins_with("--warm="):
			warm = float(a.substr(7))
		elif a.begins_with("--full="):
			full_sec = float(a.substr(7))
		elif a == "--pops":
			fake_pops = true
		elif a == "--mirror":
			mirror = true
		elif a == "--real":
			real = true
		elif a.begins_with("--ab="):
			ab = a.substr(5)
		elif a.begins_with("--view="):
			view = a.substr(7)
	rng.seed = 1234
	DirAccess.make_dir_recursive_absolute(out_dir.path_join("full"))
	DirAccess.make_dir_recursive_absolute(out_dir.path_join("small"))
	super._ready()


## Rettangolo dello schermo che contiene il fuoco (scatola locale del fuoco proiettata).
func _flame_crop() -> Rect2i:
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for x in [-0.3, 0.3]:
		for y in [0.03, 0.72]:
			for z in [-0.12, 0.12]:
				var p := cam.unproject_position(fire.to_global(Vector3(x, y, z)))
				lo = lo.min(p)
				hi = hi.max(p)
	var vs := get_viewport().get_visible_rect().size
	lo = lo.max(Vector2.ZERO)
	hi = hi.min(vs - Vector2.ONE)
	var a := cam.unproject_position(fire.to_global(Vector3(-0.25, 0.3, 0.0)))
	var b := cam.unproject_position(fire.to_global(Vector3(0.25, 0.3, 0.0)))
	px_per_m = a.distance_to(b) / 0.5
	return Rect2i(Vector2i(lo), Vector2i(hi - lo))


## Baricentro (pesato col combustibile) delle sorgenti, in coordinate locali del fuoco.
func _source_x() -> float:
	var sw := 0.0
	var sx := 0.0
	for e: Dictionary in _emitters():
		var w := float(e.fuel) * float(e.radius) * float(e.radius)
		sx += fire.to_local(global_transform * (e.pos as Vector3)).x * w
		sw += w
	return sx / sw if sw > 0.0 else 0.0


## Metriche dalla temperatura simulata: soglia ~ fiamma visibile (la LUT si accende da 0.3).
func _field_metrics() -> Dictionary:
	var data := fire.debug_field()
	var g := fire.grid_size()
	var h := fire.cell_size()
	if data.size() < g.x * g.y * g.z * 8:
		return {}
	var hx := g.x * h * 0.5
	var hz := g.z * h * 0.5
	var lw := PackedFloat64Array()
	var lx := PackedFloat64Array()
	var lz := PackedFloat64Array()
	lw.resize(g.y)
	lx.resize(g.y)
	lz.resize(g.y)
	var w_all := 0.0
	var sx := 0.0
	var sxx := 0.0
	var sz := 0.0
	for iz in g.z:
		var zm := (iz + 0.5) * h - hz
		for iy in g.y:
			var base := ((iz * g.y + iy) * g.x) * 8 + 2
			for ix in g.x:
				var t := data.decode_half(base + ix * 8) - 0.35
				if t <= 0.0:
					continue
				var xm := (ix + 0.5) * h - hx
				lw[iy] += t
				lx[iy] += t * xm
				lz[iy] += t * zm
				w_all += t
				sx += t * xm
				sxx += t * xm * xm
				sz += t * zm
	if w_all <= 1e-4:
		return {}
	var cx := sx / w_all
	# Pendenza pesata del baricentro di strato con la quota (sopra le braci, sotto lo sbiadire).
	var sw := 0.0
	var sy := 0.0
	var scx := 0.0
	var scz := 0.0
	for iy in g.y:
		var y := (iy + 0.5) * h
		if y < 0.1 or y > 0.65 or lw[iy] < 0.05:
			continue
		sw += lw[iy]
		sy += lw[iy] * y
		scx += lx[iy]
		scz += lz[iy]
	var lean_x := 0.0
	var lean_z := 0.0
	var tip := 0.0
	if sw > 0.0:
		var my := sy / sw
		var mx := scx / sw
		var mz := scz / sw
		var cyy := 0.0
		var cyx := 0.0
		var cyz := 0.0
		for iy in g.y:
			var y := (iy + 0.5) * h
			if y < 0.1 or y > 0.65 or lw[iy] < 0.05:
				continue
			var dy := y - my
			cyy += lw[iy] * dy * dy
			cyx += lw[iy] * dy * (lx[iy] / lw[iy] - mx)
			cyz += lw[iy] * dy * (lz[iy] / lw[iy] - mz)
		if cyy > 0.0:
			lean_x = rad_to_deg(atan(cyx / cyy))
			lean_z = rad_to_deg(atan(cyz / cyy))
	# Punta: baricentro della metà alta del fuoco meno quello della base.
	var acc := 0.0
	var h90 := 0.0
	var top_w := 0.0
	var top_x := 0.0
	var bot_w := 0.0
	var bot_x := 0.0
	for iy in g.y:
		var y := (iy + 0.5) * h
		acc += lw[iy]
		if h90 == 0.0 and acc >= 0.9 * w_all:
			h90 = y
		if y >= 0.3:
			top_w += lw[iy]
			top_x += lx[iy]
		elif y < 0.2:
			bot_w += lw[iy]
			bot_x += lx[iy]
	if top_w > 0.02 and bot_w > 0.02:
		tip = top_x / top_w - bot_x / bot_w
	return {"cx": cx, "cz": sz / w_all, "width": sqrt(maxf(sxx / w_all - cx * cx, 0.0)), "lean_x": lean_x,
			"lean_z": lean_z, "tip": tip, "h90": h90, "mass": w_all}


func _run() -> void:
	await _frames(5)
	if not fire.is_supported():
		push_error("FireSim non supportato")
		get_tree().quit()
		return
	_apply_viewport_quality(1)
	fire.set_quality(1)
	if real:
		await _build_pile()
		fp.call("ignite")
		fp.call("set_time_scale", 10.0)
		await _wait(6.0)
		fp.call("set_time_scale", 1.0)
	else:
		_set_view(view)
	await _wait(maxf(warm - 4.0, 1.0))
	if ab != "":
		await _wait(3.0)
		await _ab_test()
		get_tree().quit()
		return
	fire.reset_timing()
	await _wait(4.0)
	var sm := fire.gpu_ms_stats()
	crop = _flame_crop()
	print("MOTION sim GPU/passo med %.3f min %.3f ms | crop %s | px/m %.1f" % [sm.x, sm.y, crop, px_per_m])
	var meta := {"sim_ms_med": sm.x, "sim_ms_min": sm.y, "crop": [crop.position.x, crop.position.y, crop.size.x,
			crop.size.y], "px_per_m": px_per_m, "fps": 30, "dur": dur, "full_sec": full_sec,
			"cell": fire.cell_size(), "grid": [fire.grid_size().x, fire.grid_size().y, fire.grid_size().z]}
	var csv := PackedStringArray(["t,cx,cz,width,lean_x,lean_z,tip,h90,mass,src_x"])
	var n := int(dur * 30.0)
	var small := Vector2i(crop.size.x / 2, crop.size.y / 2)
	var t_rec := 0.0
	for f in n:
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image().get_region(crop)
		if f < int(full_sec * 30.0):
			img.save_png(out_dir.path_join("full/f%05d.png" % f))
		img.resize(small.x, small.y, Image.INTERPOLATE_BILINEAR)
		img.save_png(out_dir.path_join("small/f%05d.png" % f))
		if f % 6 == 0:
			var m := _field_metrics()
			if not m.is_empty():
				csv.append("%.4f,%.5f,%.5f,%.5f,%.3f,%.3f,%.5f,%.4f,%.3f,%.5f" % [t_rec, m.cx, m.cz, m.width, m.lean_x,
						m.lean_z, m.tip, m.h90, m.mass, _source_x()])
		if fake_pops and not real and fire.has_method("on_fire_event") and rng.randf() < 1.2 / 30.0:
			var em := _emitters()
			if not em.is_empty():
				var e: Dictionary = em[rng.randi() % em.size()]
				fire.call("on_fire_event", "pop", global_transform * (e.pos as Vector3), rng.randf_range(0.25, 1.0))
		t_rec += 1.0 / 30.0
	var fa := FileAccess.open(out_dir.path_join("field.csv"), FileAccess.WRITE)
	fa.store_string("\n".join(csv) + "\n")
	fa.close()
	var fm := FileAccess.open(out_dir.path_join("meta.json"), FileAccess.WRITE)
	fm.store_string(JSON.stringify(meta))
	fm.close()
	print("MOTION done: %d frames, %d field samples -> %s" % [n, csv.size() - 1, out_dir])
	await _frames(3)
	get_tree().quit()
