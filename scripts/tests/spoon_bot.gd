extends Node
## Test di gioco: un "giocatore automatico" intaglia il cucchiaio della sagoma
## guida usando solo gli attrezzi del banco, con i gesti di una persona:
## sega per sgrossare, ascia e scalpello per il grosso, sgorbia per la coppa,
## coltello per rifinire, carta vetrata alla fine.
## La sagoma è solo VISIBILE (non protetta): se un attrezzo sbaglia, il
## cucchiaio si rovina come capiterebbe a un giocatore vero.
## Avvio: godot --path . -- --spoon --shots=<cartella>

const GuideShapes := preload("res://scripts/wood/guide_shapes.gd")
# Margine dalla sagoma, come un intagliatore che non vuole rovinare il pezzo:
# il coltello scende di 2,2 mm, quindi lascia circa 1 mm di legno sopra la forma;
# il due manici (lama da 36 mm, più larga del manico) lavora solo dove ce n'è tanto.
const KNIFE_MARGIN := 0.0032
const DRAWKNIFE_MARGIN := 0.007
# passata sottile (Maiusc, 0,6 mm): la si usa finché alla forma manca più di 1 mm
const FINE_MARGIN := 0.001
const ToolController := preload("res://scripts/tools/tool_controller.gd")
const WoodPiece := preload("res://scripts/wood/wood_piece.gd")

# Pose del pezzo: colonne = dove vanno gli assi locali x (lunghezza), y (faccia
# spaccata in alto), z (larghezza).
var TOP := Basis()
var BOTTOM := Basis(Vector3(1, 0, 0), Vector3(0, -1, 0), Vector3(0, 0, -1))
var RIP := Basis(Vector3(0, 0, -1), Vector3(0, 1, 0), Vector3(1, 0, 0)) # larghezza verso destra
var SIDE_LYING := Basis(Vector3(0, 0, -1), Vector3(1, 0, 0), Vector3(0, -1, 0)) # faccia sopra verso destra
var ZPOS_UP := Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0))
var ZNEG_UP := Basis(Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(0, -1, 0))
var TIP_UP := Basis(Vector3(0, -1, 0), Vector3(0, 0, -1), Vector3(1, 0, 0)) # punta del manico in alto
var BOWL_UP := Basis(Vector3(0, 1, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1)) # coppa in alto
var RAISED := Vector3(0.0, 0.1, 0.0) # pezzo in piedi: lo alzo per non entrare nel tavolo

var wb: Node
var piece
var tools
var camera
var shots := ""
var shape := 0 ## forma da intagliare (--forma=uovo / coniglietto)
var careful := true ## guarda l'anteprima e si ferma sul rosso (--distratto per il comportamento di prima)
var BUNNY_UP := Basis(Vector3(0, 1, 0), Vector3(0, 0, 1), Vector3(1, 0, 0)) # coniglietto in piedi, muso verso di te
var stats := {"sega (passate)": 0, "ascia": 0, "scalpello": 0, "due manici": 0, "sgorbia": 0, "coltello": 0, "coltello ortogonale": 0, "carta vetrata": 0, "raschietto": 0, "rotazioni": 0,
		"passate evitate (rosso)": 0, "passate fermate (rosso)": 0}
var _under_cache := {}


func run(p_wb: Node, p_shots: String) -> void:
	wb = p_wb
	piece = wb.piece
	tools = wb.tools
	camera = wb.camera
	shots = p_shots
	careful = not ("--careless" in OS.get_cmdline_user_args())
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shape="):
			shape = maxi(GuideShapes.NAMES.find(a.trim_prefix("--shape=")), 0)
	if shape != piece.guide_shape:
		piece.guide_shape = shape
		piece.new_blank()
	await _frames(60)
	while not piece.guide_ready:
		await _frames(5)
	piece.cycle_guide() # sagoma visibile, non protetta
	wb._update_status()
	var t0 := Time.get_ticks_msec()
	await _shot("s00_pezzo_grezzo")
	var top: float = piece.top_y()
	if shape != GuideShapes.SPOON:
		await _run_generic(t0)
		return

	# 1) Sega: a misura, larghezza, faccia sopra e lato corteccia
	await _saw(TOP, Vector3.ZERO, Vector3(0.096, top, 0.0), Vector3.INF)
	await _saw(RIP, Vector3.ZERO, Vector3(0.0, top, 0.028), Vector3.INF)
	await _saw(RIP, Vector3.ZERO, Vector3(0.0, top, -0.028), Vector3.INF)
	# faccia sopra e sotto: la punta del manico sale fino a ~20,6 mm e il fondo
	# della coppa scende a -3 mm; il taglio è largo 2,7 mm
	await _saw(SIDE_LYING, Vector3.ZERO, Vector3(0.0, 0.0235 if careful else 0.0185, -0.028), Vector3.INF)
	await _saw(SIDE_LYING, Vector3.ZERO, Vector3(0.0, -0.0055 if careful else -0.004, -0.028), Vector3.INF)
	# manico: taglio d'arresto dove comincia la coppa + taglio lungo la vena
	# (con un margine: il taglio della sega è largo 2,7 mm e il collo si allarga verso la coppa)
	var sx := 0.009 if careful else 0.012
	var sz := 0.0112 if careful else 0.0095
	await _saw(ZPOS_UP, Vector3.ZERO, Vector3(sx, 0.007, 0.028), Vector3(sx, 0.007, sz - 0.001))
	await _saw(TIP_UP, RAISED, Vector3(-0.11, 0.007, sz), Vector3(sx, 0.007, sz))
	await _saw(ZNEG_UP, Vector3.ZERO, Vector3(sx, 0.007, -0.028), Vector3(sx, 0.007, -sz + 0.001))
	await _saw(TIP_UP, RAISED, Vector3(-0.11, 0.007, -sz), Vector3(sx, 0.007, -sz))
	await _saw_chamfers()
	camera.set_ortho(false)
	_report_phase("sega", t0)
	await _pose_shot(Basis(Vector3.RIGHT, 0.35), Vector3.ZERO, "s01_sgrossato_con_la_sega")
	if "--saw-only" in OS.get_cmdline_user_args():
		return

	# 1b) (con --orto) coltello in vista ortogonale: contorno dall'alto e profilo di
	# lato, seguendo le linee a matita come farebbe un giocatore
	if "--ortho" in OS.get_cmdline_user_args():
		for round_i in 8:
			var n: int = await _ortho_round()
			print("  giro %d di coltello in ortogonale: %d passate" % [round_i + 1, n])
			if n == 0:
				break
		camera.set_ortho(false)
		_report_phase("coltello in ortogonale", t0)
		await _pose_shot(Basis(Vector3.RIGHT, 0.35), Vector3.ZERO, "s01b_contorno_e_profilo")

	# 2) Ascia e scalpello: il grosso, girando il pezzo da tutti i lati
	var views := [
		[TOP, Vector3.ZERO], [BOTTOM, Vector3.ZERO], [ZPOS_UP, Vector3.ZERO], [ZNEG_UP, Vector3.ZERO],
		[BOWL_UP, RAISED], [Basis(Vector3.RIGHT, 0.7), Vector3.ZERO], [Basis(Vector3.RIGHT, -0.7), Vector3.ZERO],
		[Basis(Vector3.RIGHT, PI + 0.7), Vector3.ZERO], [Basis(Vector3.RIGHT, PI - 0.7), Vector3.ZERO],
		[Basis(Vector3.UP, 0.9) * Basis(Vector3.RIGHT, 0.5), Vector3.ZERO],
		[Basis(Vector3.UP, -0.9) * Basis(Vector3.RIGHT, 0.5), Vector3.ZERO],
		[Basis(Vector3.UP, 0.9) * BOTTOM, Vector3.ZERO], [Basis(Vector3.UP, -0.9) * BOTTOM, Vector3.ZERO],
	]
	for round_i in 4:
		var n := 0
		for v in views:
			n += await _greedy(v[0], v[1], 30, true)
		print("  giro %d di ascia/scalpello: %d colpi" % [round_i + 1, n])
		if n < 6:
			break
	_report_phase("ascia e scalpello", t0)
	await _pose_shot(Basis(Vector3.RIGHT, 0.35), Vector3.ZERO, "s02_dopo_ascia_e_scalpello")

	# 3) Sgorbia: la coppa, a strati
	await _hollow_bowl()
	_report_phase("sgorbia", t0)
	await _pose_shot(Basis(Vector3.RIGHT, 0.45), Vector3.ZERO, "s03_coppa_scavata")

	# 4) Coltello, raschietto e carta vetrata: rifinitura
	await _finish(views + [[Basis(Vector3.RIGHT, 0.6), Vector3.ZERO]], t0)

	# Foto finali: prima con la sagoma, poi senza
	await _pose_shot(Basis(Vector3.RIGHT, 0.45), Vector3.ZERO, "s04_finito_con_sagoma")
	while piece.guide_mode != 0:
		piece.cycle_guide()
	wb._update_status()
	camera.zoom(2.0)
	await _pose_shot(Basis(Vector3.UP, 0.35) * Basis(Vector3.RIGHT, 0.55), Vector3.ZERO, "s05_finito_tre_quarti")
	await _pose_shot(Basis(Vector3.RIGHT, 0.0), Vector3.ZERO, "s06_finito_dall_alto")
	await _pose_shot(Basis(Vector3.RIGHT, PI / 2.0) * Basis(Vector3.RIGHT, 0.0), Vector3.ZERO, "s07_finito_di_lato")
	await _pose_shot(Basis(Vector3.UP, -0.4) * BOTTOM * Basis(Vector3.RIGHT, -0.3), Vector3.ZERO, "s08_finito_dal_dorso")
	camera.zoom(-2.0)
	await _pose_shot(Basis(Vector3.UP, 0.35) * Basis(Vector3.RIGHT, 0.55), Vector3.ZERO, "s09_banco")

	var r: Dictionary = piece.guide_report()
	print("RISULTATO: sagoma %.1f cm3, intatta al %.1f%%, legno in eccesso %.1f cm3, scarto medio dalla forma %.2f mm, superficie entro 0,75 mm %.0f%%, deviazione delle normali %.1f°" % [
		r["sagoma_cm3"], r["intatto_pct"], r["eccesso_cm3"], r["scarto_mm"], r["entro_075mm_pct"], r["normali_gradi"]])
	print("AZIONI: ", stats)
	# stima del tempo di un giocatore (secondi per azione, più le rotazioni)
	print("TEMPO: test %.0f s, stima per un giocatore %.1f minuti" % [(Time.get_ticks_msec() - t0) / 1000.0, _human_seconds() / 60.0])


# Uovo, coniglietto e altre forme senza coppa: lo stesso giocatore, con un metodo
# generale. Sega attorno all'ingombro della forma (in ortogonale), coltello in
# ortogonale sui contorni da tre viste, ascia e scalpello per il grosso rimasto,
# coltello per arrotondare, carta vetrata.
func _run_generic(t0: int) -> void:
	await _saw_box()
	await _saw_chamfers()
	camera.set_ortho(false)
	_report_phase("sega", t0)
	await _pose_shot(Basis(Vector3.RIGHT, 0.35), Vector3.ZERO, "s01_sgrossato_con_la_sega")
	for round_i in 8:
		var n: int = await _ortho_round()
		print("  giro %d di coltello in ortogonale: %d passate" % [round_i + 1, n])
		if n == 0:
			break
	camera.set_ortho(false)
	_report_phase("coltello in ortogonale", t0)
	await _pose_shot(Basis(Vector3.RIGHT, 0.35), Vector3.ZERO, "s02_contorni")
	if "--diag-ortho" in OS.get_cmdline_user_args():
		return
	var views := [
		[TOP, Vector3.ZERO], [BOTTOM, Vector3.ZERO], [ZPOS_UP, Vector3.ZERO], [ZNEG_UP, Vector3.ZERO],
		[Basis(Vector3.RIGHT, 0.7), Vector3.ZERO], [Basis(Vector3.RIGHT, -0.7), Vector3.ZERO],
		[Basis(Vector3.RIGHT, PI + 0.7), Vector3.ZERO], [Basis(Vector3.RIGHT, PI - 0.7), Vector3.ZERO],
		[Basis(Vector3.UP, 0.9) * Basis(Vector3.RIGHT, 0.5), Vector3.ZERO],
		[Basis(Vector3.UP, -0.9) * Basis(Vector3.RIGHT, 0.5), Vector3.ZERO],
		[Basis(Vector3.UP, 0.9) * BOTTOM, Vector3.ZERO], [Basis(Vector3.UP, -0.9) * BOTTOM, Vector3.ZERO],
		[BUNNY_UP, RAISED], [BUNNY_UP * Basis(Vector3.RIGHT, PI), RAISED],
		[Basis(Vector3.UP, 0.8) * BUNNY_UP, RAISED], [Basis(Vector3.UP, -0.8) * BUNNY_UP, RAISED],
		[Basis(Vector3.RIGHT, 0.5) * BUNNY_UP, RAISED],
	]
	for round_i in 3:
		var n := 0
		for v in views:
			n += await _greedy(v[0], v[1], 30, true)
		print("  giro %d di ascia/scalpello: %d colpi" % [round_i + 1, n])
		if n < 6:
			break
	_report_phase("ascia e scalpello", t0)
	await _finish(views, t0)
	await _pose_shot(Basis(Vector3.RIGHT, 0.45), Vector3.ZERO, "s04_finito_con_sagoma")
	while piece.guide_mode != 0:
		piece.cycle_guide()
	wb._update_status()
	camera.zoom(2.0)
	await _pose_shot(Basis(Vector3.UP, 0.35) * Basis(Vector3.RIGHT, 0.55), Vector3.ZERO, "s05_finito_tre_quarti")
	await _pose_shot(BUNNY_UP, RAISED, "s06_finito_in_piedi")
	await _pose_shot(Basis(Vector3.UP, 0.7) * BUNNY_UP, RAISED, "s07_finito_in_piedi_girato")
	await _pose_shot(Basis(Vector3.UP, PI * 0.5) * BUNNY_UP, RAISED, "s08_finito_di_lato")
	camera.zoom(-2.0)
	var r: Dictionary = piece.guide_report()
	print("RISULTATO %s: sagoma %.1f cm3, intatta al %.1f%%, legno in eccesso %.1f cm3, scarto medio dalla forma %.2f mm, superficie entro 0,75 mm %.0f%%, deviazione delle normali %.1f°" % [
		GuideShapes.NAMES[shape], r["sagoma_cm3"], r["intatto_pct"], r["eccesso_cm3"], r["scarto_mm"], r["entro_075mm_pct"], r["normali_gradi"]])
	print("AZIONI: ", stats)
	print("TEMPO: test %.0f s, stima per un giocatore %.1f minuti" % [(Time.get_ticks_msec() - t0) / 1000.0, _human_seconds() / 60.0])


# Sega in ortogonale attorno all'ingombro della forma (3 mm di margine), solo
# dove avanza abbastanza legno. Sopra: tagli in x (verticale) e in z
# (orizzontale); Davanti: tagli in y (orizzontale).
func _saw_box() -> void:
	var bb: AABB = GuideShapes.bounds(shape)
	var ext: Vector3 = piece.half_extents() - Vector3.ONE * piece.voxel_size * 2.0
	var blank_lo := Vector3(-ext.x, -ext.y, -ext.z)
	var blank_hi := Vector3(ext.x, piece.top_y(), ext.z)
	for axis in [0, 2, 1]:
		for side: float in [1.0, -1.0]:
			var c: float = (bb.end[axis] + 0.003) if side > 0.0 else (bb.position[axis] - 0.003)
			var far: float = blank_hi[axis] if side > 0.0 else blank_lo[axis]
			if (far - c) * side < 0.004:
				continue
			var p := Vector3.ZERO
			p[axis] = c
			await _saw_ortho(0 if axis != 1 else 2, axis != 0, p)


func _saw_ortho(view_i: int, horizontal: bool, local_point: Vector3) -> void:
	wb.snap_view(view_i)
	stats["rotazioni"] += 1
	await _frames(30)
	tools.select_tool(ToolController.SAW)
	if tools.saw_horizontal != horizontal:
		tools.toggle_saw_dir()
	var sp := _screen(local_point)
	tools.pointer_moved(sp, Vector2.ZERO)
	await _frames(1)
	tools.press(sp)
	if tools.saw_dir_local() == Vector3.ZERO:
		print("ATTENZIONE: il clic della sega non ha colpito il pezzo in ", local_point)
		tools.release(sp)
		return
	var strokes := 0
	while strokes < 1500 and not tools.saw_through():
		tools.pointer_moved(sp, Vector2(0.0, 36.0 if strokes % 2 == 0 else -36.0))
		strokes += 1
		if strokes % 3 == 0:
			await _frames(1)
	tools.release(sp)
	stats["sega (passate)"] += strokes
	await _frames(10)
	while piece.is_checking():
		await _frames(2)
	await _frames(20)
	if tools.saw_horizontal:
		tools.toggle_saw_dir()


func _gd(p: Vector3) -> float:
	return GuideShapes.dist(shape, p)


# Stima del tempo di un giocatore: secondi per azione, più le rotazioni.
func _human_seconds() -> float:
	return stats["sega (passate)"] * 0.35 + stats["ascia"] * 1.6 + stats["scalpello"] * 0.8 \
			+ stats["due manici"] * 1.4 + stats["sgorbia"] * 1.5 + stats["coltello"] * 1.2 \
			+ stats["coltello ortogonale"] * 1.5 + stats["carta vetrata"] * 1.5 + stats["raschietto"] * 1.0 \
			+ stats["rotazioni"] * 2.0


# Rifinitura: coltello (gli ultimi mm con la passata sottile), raschietto per
# gli ultimi decimi, un po' di carta vetrata fine per lisciare le faccette.
func _finish(views: Array, t0: int) -> void:
	for round_i in 2:
		var n := 0
		for v in views:
			n += await _greedy(v[0], v[1], 40, false)
		print("  giro %d di coltello: %d passate" % [round_i + 1, n])
		if n < 6:
			break
	_report_phase("coltello", t0)
	await _pose_shot(Basis(Vector3.RIGHT, 0.45), Vector3.ZERO, "s03b_prima_della_rifinitura")
	for round_i in 1:
		var n := 0
		for v in views:
			n += await _scrape_view(v[0], v[1], 30)
		print("  giro %d di raschietto: %d passate" % [round_i + 1, n])
		if n < 6:
			break
	_report_phase("raschietto", t0)
	tools.select_tool(ToolController.SAND)
	tools.toggle_grit()
	for v in views:
		await _sand_view(v[0], v[1], 2)
	tools.toggle_grit()
	_report_phase("carta vetrata fine", t0)


# Raschietto: dove resta ancora qualche decimo sopra la forma, una strofinata
# corta (circa 12 mm); il giocatore attento si ferma se l'impronta diventa rossa.
func _scrape_view(view: Basis, offset: Vector3, spots: int) -> int:
	await _pose(view, offset)
	tools.select_tool(ToolController.SCRAPER)
	var pts := _samples(10.0)
	pts.sort_custom(func(a, b): return a[2] > b[2])
	var used: Array[Vector3] = []
	var done := 0
	var cb: Basis = camera.global_transform.basis
	for s in pts:
		if done >= spots:
			break
		if s[2] > 0.0025 or s[2] < WoodPiece.TOL_ON:
			continue
		var near := false
		for u in used:
			if u.distance_to(s[1]) < 0.008:
				near = true
				break
		if near:
			continue
		used.append(s[1])
		var sp: Vector2 = s[0]
		tools.fine = s[2] < 0.0006
		var left: float = tools.scrape_left_at(sp)
		if not is_nan(left) and left < -WoodPiece.TOL_OVER:
			stats["passate evitate (rosso)"] += 1
			tools.fine = false
			continue
		var start: Vector3 = piece.to_global(s[1])
		tools.pointer_moved(sp, Vector2.ZERO)
		tools.press(sp)
		var prev := sp
		for k in range(1, 9):
			var p: Vector2 = camera.unproject_position(start + cb.x * (0.0016 * k - 0.006))
			var l2: float = tools.scrape_left_at(p)
			if not is_nan(l2) and l2 < -WoodPiece.TOL_OVER:
				stats["passate fermate (rosso)"] += 1
				break
			tools.pointer_moved(p, p - prev)
			prev = p
			await _frames(1)
		tools.release(prev)
		tools.fine = false
		done += 1
		stats["raschietto"] += 1
	if done == 0:
		stats["rotazioni"] -= 1
	return done


# Smussi con la sega: in ogni vista ortogonale il pezzo si gira di 45° nel piano
# dello schermo e si sega tangente alla forma (3 mm di margine), da tutte e due
# le parti. Porta via gli spigoli del blocco in pochi colpi di sega.
var _inside := PackedVector3Array()


func _saw_chamfers() -> void:
	if not careful:
		return
	if _inside.is_empty():
		var bb: AABB = GuideShapes.bounds(shape)
		var x := bb.position.x
		while x <= bb.end.x:
			var y := bb.position.y
			while y <= bb.end.y:
				var z := bb.position.z
				while z <= bb.end.z:
					if _gd(Vector3(x, y, z)) < 0.0:
						_inside.append(Vector3(x, y, z))
					z += 0.0015
				y += 0.0015
			x += 0.0015
	var c: Vector3 = GuideShapes.bounds(shape).get_center()
	tools.select_tool(ToolController.SAW)
	if tools.saw_horizontal:
		tools.toggle_saw_dir()
	for view_i in [0, 2, 5]:
		for ang: float in [PI / 4.0, -PI / 4.0]:
			wb.snap_view(view_i)
			await _frames(5)
			wb.roll_step(ang)
			stats["rotazioni"] += 1
			await _frames(30)
			var cb: Basis = camera.global_transform.basis
			var r_world := Vector3(cb.x.x, 0.0, cb.x.z).normalized()
			var gt: Transform3D = piece.goal_transform()
			var r_local := (gt.basis.orthonormalized().transposed() * r_world).normalized()
			for side: float in [1.0, -1.0]:
				var d := r_local * side
				var sup := -INF
				for q in _inside:
					sup = maxf(sup, q.dot(d))
				var p_local := c + d * (sup + 0.003 - c.dot(d))
				await _saw_at(p_local)


# Sega verticale (in ortogonale) nel piano che passa per p_local: cerca lungo la
# riga sullo schermo un punto di legno su cui cliccare, poi sega fino in fondo.
func _saw_at(p_local: Vector3) -> void:
	var sp := _screen(p_local)
	var hit := Vector2(INF, INF)
	for k in 80:
		for sgn: float in [1.0, -1.0]:
			var q := sp + Vector2(0.0, 5.0 * k * sgn)
			if _hit(q):
				hit = q
				break
		if hit.x != INF:
			break
	if hit.x == INF:
		return
	tools.pointer_moved(hit, Vector2.ZERO)
	await _frames(1)
	tools.press(hit)
	if tools.saw_dir_local() == Vector3.ZERO:
		tools.release(hit)
		return
	var strokes := 0
	while strokes < 1500 and not tools.saw_through():
		tools.pointer_moved(hit, Vector2(0.0, 36.0 if strokes % 2 == 0 else -36.0))
		strokes += 1
		if strokes % 3 == 0:
			await _frames(1)
	tools.release(hit)
	stats["sega (passate)"] += strokes
	await _frames(10)
	while piece.is_checking():
		await _frames(2)
	await _frames(15)


func _report_phase(name: String, t0: int) -> void:
	var sr: Dictionary = piece.surface_report()
	print("[%5.0f s] SUPERFICIE dopo %s: errore medio %.2f mm, entro 0,25 mm %.0f%%, entro 0,5 mm %.0f%%, sulla forma per il gioco %.0f%%, oltre la forma %.1f%% (max %.2f mm), ancora da togliere (>0,5 mm) %.1f%%" % [
		(Time.get_ticks_msec() - t0) / 1000.0, name, sr["errore_medio_mm"], sr["entro_025_pct"], sr["entro_05_pct"],
		sr["entro_tolleranza_pct"], sr["oltre_forma_pct"], sr["oltre_max_mm"], sr["da_togliere_pct"]])
	# dove si è andati oltre: riquadro dei punti e punto peggiore (coordinate del pezzo, mm)
	var op: PackedVector3Array = sr["oltre_punti"]
	if op.size() > 0:
		var box := AABB(op[0], Vector3.ZERO)
		for q in op:
			box = box.expand(q)
		print("        oltre la forma: %d punti, riquadro da %s a %s mm, peggiore in %s mm" % [
			op.size(), (box.position * 1000.0).snapped(Vector3.ONE * 0.1), (box.end * 1000.0).snapped(Vector3.ONE * 0.1),
			((sr["oltre_max_dove"] as Vector3) * 1000.0).snapped(Vector3.ONE * 0.1)])
	var r: Dictionary = piece.guide_report()
	print("[%5.0f s] dopo %s: intatta %.1f%%, eccesso %.1f cm3, scarto %.2f mm, entro 0,75 mm %.0f%%, normali %.1f°, azioni %s" % [
		(Time.get_ticks_msec() - t0) / 1000.0, name, r["intatto_pct"], r["eccesso_cm3"], r["scarto_mm"],
		r["entro_075mm_pct"], r["normali_gradi"], stats])


# --- Azioni del giocatore ---------------------------------------------------------

func _pose(view: Basis, offset: Vector3) -> void:
	piece.set_goal_pose(view, offset)
	stats["rotazioni"] += 1
	await _frames(25)


func _saw(view: Basis, offset: Vector3, click: Vector3, stop: Vector3) -> void:
	await _pose(view, offset)
	tools.select_tool(ToolController.SAW)
	var sp := _screen(click)
	tools.pointer_moved(sp, Vector2.ZERO)
	tools.press(sp)
	if tools.saw_dir_local() == Vector3.ZERO:
		print("ATTENZIONE: il clic della sega non ha colpito il pezzo in ", click)
		tools.release(sp)
		return
	var strokes := 0
	while strokes < 1500:
		tools.pointer_moved(sp, Vector2(0.0, 36.0 if strokes % 2 == 0 else -36.0))
		strokes += 1
		if strokes % 3 == 0:
			await _frames(1)
		if stop.is_finite():
			if (stop - tools.saw_front_local()).dot(tools.saw_dir_local()) <= 0.0:
				break
		elif tools.saw_through():
			break
	if "--saw-only" in OS.get_cmdline_user_args():
		print("  sega in %s: %d passate, attraversato=%s, profondità %.1f mm, legno tagliato %.2f cm3" % [
			click, strokes, tools.saw_through(), float(tools._saw["depth"]) * 1000.0, float(tools._saw["cut"]) * 1e6])
	tools.release(sp)
	stats["sega (passate)"] += strokes
	await _frames(10)
	while piece.is_checking():
		await _frames(2)
	await _frames(20)


# Il giocatore guarda il pezzo, trova dove c'è ancora legno fuori dalla sagoma
# e interviene: ascia se ce n'è molto, scalpello se meno, coltello per gli ultimi mm.
func _greedy(view: Basis, offset: Vector3, max_actions: int, rough: bool) -> int:
	await _pose(view, offset)
	var done := await _greedy_here(max_actions, rough)
	if done == 0:
		stats["rotazioni"] -= 1 # qui non c'era niente da fare: un giocatore non ci sarebbe andato
	return done


func _greedy_here(max_actions: int, rough: bool) -> int:
	var pts := _samples(16.0)
	pts.sort_custom(func(a, b): return a[2] > b[2])
	var done := 0
	var used: Array[Vector3] = []
	for s in pts:
		if done >= max_actions:
			break
		var d0: float = s[2]
		if d0 < (0.0072 if rough else (FINE_MARGIN if careful else KNIFE_MARGIN)):
			break
		var sp: Vector2 = s[0]
		var too_close := false
		for u in used:
			if u.distance_to(s[1]) < (0.008 if rough else 0.005):
				too_close = true
				break
		if too_close:
			continue
		# il pezzo è cambiato dalle azioni precedenti: guardo di nuovo
		var res: Dictionary = piece.raycast(camera.project_ray_origin(sp), camera.project_ray_normal(sp))
		if res.is_empty():
			continue
		var lp: Vector3 = piece.to_local(res["position"])
		var d := _gd(lp)
		# la coppa si scava con la sgorbia, non con ascia e scalpello
		if rough and shape == GuideShapes.SPOON and _in_bowl_hollow(lp):
			continue
		if rough:
			if d > 0.0095:
				await _axe(sp, d)
			elif d > 0.0072:
				await _chisel(sp)
			else:
				continue
		else:
			if d < (FINE_MARGIN if careful else KNIFE_MARGIN):
				continue
			# tanto legno: coltello a due manici (fette larghe); poco: coltello;
			# gli ultimi millimetri con la passata sottile (Maiusc)
			if d > DRAWKNIFE_MARGIN:
				await _knife_away(sp, lp, res["normal"], ToolController.DRAWKNIFE, 0.014)
			elif d >= KNIFE_MARGIN or not careful:
				await _knife_away(sp, lp, res["normal"], ToolController.KNIFE, 0.0064)
			else:
				tools.fine = true
				await _knife_away(sp, lp, res["normal"], ToolController.KNIFE, 0.0064)
				tools.fine = false
		used.append(lp)
		done += 1
	return done


func _axe(sp: Vector2, d: float) -> void:
	# carica il colpo quanto basta per non arrivare alla sagoma
	var k := clampf((d - 0.003) / 0.0138, 0.45, 1.25)
	var c := clampf((k - 0.45) / 0.8, 0.0, 1.0)
	tools.select_tool(ToolController.AXE)
	tools.pointer_moved(sp, Vector2.ZERO)
	tools.press(sp)
	var guard := 0
	while tools.axe_charge() < c and guard < 120:
		await _frames(1)
		guard += 1
	tools.release(sp)
	stats["ascia"] += 1
	await _frames(1)


func _chisel(sp: Vector2) -> void:
	tools.select_tool(ToolController.CHISEL)
	tools.pointer_moved(sp, Vector2.ZERO)
	tools.press(sp)
	tools.release(sp)
	stats["scalpello"] += 1
	await _frames(1)


# Passata breve di coltello (o due manici) che si allontana dalla sagoma.
func _knife_away(sp: Vector2, lp: Vector3, n_world: Vector3, tool_id: int, length: float) -> void:
	var g := _spoon_grad(lp)
	var gw: Vector3 = piece.global_transform.basis * g
	var t := gw - n_world * gw.dot(n_world)
	if t.length() < 1e-5:
		t = camera.global_transform.basis.x - n_world * camera.global_transform.basis.x.dot(n_world)
	t = t.normalized()
	var start: Vector3 = piece.to_global(lp)
	tools.select_tool(tool_id)
	var pts: Array[Vector2] = [sp]
	for i in range(1, 5):
		pts.append(camera.unproject_position(start + t * (length * i / 4.0)))
	if await _careful_stroke(pts) > 0:
		stats["due manici" if tool_id == ToolController.DRAWKNIFE else "coltello"] += 1


# Passata come la farebbe un giocatore attento: se l'anteprima è già rossa
# (la passata andrebbe oltre la forma) non comincia; durante la passata guarda
# dove sta andando la lama e si ferma prima del tratto che andrebbe oltre.
# Restituisce i tratti fatti (-1 = non cominciata).
func _careful_stroke(pts: Array[Vector2]) -> int:
	tools.pointer_moved(pts[0], Vector2.ZERO)
	await _frames(3) # l'anteprima si aggiorna (sul profilo ogni 3 frame)
	if careful and not is_nan(tools.pass_left) and tools.pass_left < -WoodPiece.TOL_OVER:
		stats["passate evitate (rosso)"] += 1
		return -1
	tools.press(pts[0])
	var prev := pts[0]
	var done := 0
	for i in range(1, pts.size()):
		if careful:
			var left: float = tools.pass_left_at(pts[i])
			if not is_nan(left) and left < -WoodPiece.TOL_OVER:
				stats["passate fermate (rosso)"] += 1
				break
		tools.pointer_moved(pts[i], pts[i] - prev)
		prev = pts[i]
		done += 1
		await _frames(1)
	tools.release(prev)
	return done


# Coltello in vista ortogonale (Sopra = contorno, Davanti = profilo): il giocatore
# guarda il bordo del pezzo, vede quanto manca alla linea a matita e, dove manca
# più di ~3 mm, fa una passata dritta lungo il bordo (toglie 2,2 mm per tutto lo
# spessore) senza mai avvicinarsi alla linea a meno di 1 mm.
func _ortho_trim(view_i: int, max_passes: int, tilt_axis := 0, tilt := 0.0) -> int:
	wb.snap_view(view_i)
	stats["rotazioni"] += 1
	await _frames(10)
	if tilt != 0.0:
		# vista diagonale: dalla vista della faccia, 45° con le frecce
		var cbt: Basis = camera.global_transform.basis
		piece.rotate_step(cbt.x if tilt_axis == 0 else cbt.y, tilt)
	await _frames(30)
	_under_cache.clear()
	tools.select_tool(ToolController.KNIFE)
	var cb: Basis = camera.global_transform.basis
	var px: float = get_viewport().get_visible_rect().size.y / camera.size / 1000.0 # pixel per mm
	var rect := _piece_screen_rect()
	var cands := []
	var step := 6.0
	var y := rect.position.y
	while y < rect.end.y:
		var x := rect.position.x
		while x < rect.end.x:
			var sp := Vector2(x, y)
			if _hit(sp) and (not _hit(sp + Vector2(step, 0)) or not _hit(sp - Vector2(step, 0)) \
					or not _hit(sp + Vector2(0, step)) or not _hit(sp - Vector2(0, step))):
				var e: Dictionary = tools._ortho_edge(sp)
				if not e.is_empty():
					var n: Vector3 = e["n"]
					var n2 := Vector2(n.dot(cb.x), -n.dot(cb.y)).normalized()
					var e2: Vector2 = camera.unproject_position(e["p"])
					var dist := _line_dist(e2, n2, px)
					if dist > (1.2 if careful else 3.4):
						cands.append([dist, e2, n2])
			x += step
		y += step
	cands.sort_custom(func(a, b): return a[0] > b[0])
	var done := 0
	var used: Array[Vector2] = []
	for c in cands:
		if done >= max_passes:
			break
		var e2: Vector2 = c[1]
		var n2: Vector2 = c[2]
		var near := false
		for u in used:
			if u.distance_to(e2) < 5.0 * px:
				near = true
				break
		if near:
			continue
		# il bordo può essersi spostato con le passate precedenti: lo ritrovo
		var e: Dictionary = tools._ortho_edge(e2 - n2 * 2.0)
		if e.is_empty():
			continue
		var n: Vector3 = e["n"]
		var n2b := Vector2(n.dot(cb.x), -n.dot(cb.y)).normalized()
		if n2b.dot(n2) < 0.9:
			continue
		n2 = n2b
		e2 = camera.unproject_position(e["p"])
		var ld := _line_dist(e2, n2, px)
		if ld <= (1.2 if careful else 3.4):
			continue
		# passata normale (2,2 mm) se c'è spazio, altrimenti sottile (0,6 mm);
		# il nuovo bordo resta ad almeno 1 mm (0,5 per la sottile) dalla linea
		# il coltello taglia fino al cursore: fetta grossa (fino a 5 mm) quando la
		# linea è lontana, sottile (Maiusc, 0,6 mm) negli ultimi millimetri; il
		# nuovo bordo resta ad almeno 1 mm dalla linea (0,5 mm per la sottile)
		var margin := 1.0 if ld > 3.0 else 0.5
		var depth_mm := clampf(ld - margin, 0.4, 5.0)
		var thin := depth_mm < 0.75
		if thin:
			depth_mm = 0.6
		var check_mm := depth_mm + margin
		var inset := 1.5 if thin else depth_mm * px
		# tratto dritto lungo il bordo dove il nuovo bordo resta ad almeno 1 mm dalla linea
		var t2 := Vector2(-n2.y, n2.x)
		var s_lo := 0.0
		var s_hi := 0.0
		while s_hi < 12.0 and not _guide_under(e2 + t2 * (s_hi + 1.0) * px - n2 * check_mm * px):
			s_hi += 1.0
		while s_lo > -12.0 and not _guide_under(e2 + t2 * (s_lo - 1.0) * px - n2 * check_mm * px):
			s_lo -= 1.0
		if s_hi - s_lo < 4.0:
			continue
		# il coltello prende il bordo dove si clicca: se all'inizio del tratto il
		# bordo è storto o più in là (curva), parto dal punto controllato
		var es: Dictionary = tools._ortho_edge(e2 + t2 * s_lo * px - n2 * 1.5)
		if es.is_empty():
			s_lo = 0.0
		else:
			var ns: Vector3 = es["n"]
			var es2: Vector2 = camera.unproject_position(es["p"])
			if Vector2(ns.dot(cb.x), -ns.dot(cb.y)).normalized().dot(n2) < 0.97 or absf((es2 - e2).dot(n2)) > 0.8 * px:
				s_lo = 0.0
		if s_hi - s_lo < 3.0:
			continue
		var pts: Array[Vector2] = [e2 + t2 * s_lo * px - n2 * inset]
		var s := s_lo
		while s < s_hi:
			s = minf(s + 2.0, s_hi)
			pts.append(e2 + t2 * s * px - n2 * inset)
		used.append(e2)
		tools.fine = thin
		var diag := "--diag-ortho" in OS.get_cmdline_user_args()
		var before := 0.0
		if diag:
			before = piece.surface_report()["oltre_max_mm"]
		var made := await _careful_stroke(pts)
		tools.fine = false
		if diag and made > 0:
			var sr: Dictionary = piece.surface_report()
			if float(sr["oltre_max_mm"]) > before + 0.3:
				print("    DIAG vista %d: passata %s da %s, n2=%s, tratti %d, prevista %.2f mm -> oltre max %.2f mm in %s" % [
					view_i, "sottile" if thin else "normale", pts[0].snapped(Vector2.ONE), n2.snapped(Vector2.ONE * 0.01), made,
					tools.pass_left * 1000.0, sr["oltre_max_mm"], ((sr["oltre_max_dove"] as Vector3) * 1000.0).snapped(Vector3.ONE * 0.1)])
		if made > 0:
			done += 1
			stats["coltello ortogonale"] += 1
	return done


# Un giro di coltello in ortogonale: le tre viste delle facce e quattro viste
# diagonali (45° con le frecce), così il contorno si rifila da più direzioni.
func _ortho_round() -> int:
	var n := 0
	for v: Array in [[0, 0, 0.0], [2, 0, 0.0], [5, 0, 0.0],
			[2, 0, PI / 4.0], [2, 0, -PI / 4.0], [0, 1, PI / 4.0], [0, 1, -PI / 4.0]]:
		var k: int = await _ortho_trim(v[0], 40, v[1], v[2])
		if k == 0:
			stats["rotazioni"] -= 1
		n += k
	return n


func _hit(sp: Vector2) -> bool:
	return not piece.raycast(camera.project_ray_origin(sp), camera.project_ray_normal(sp)).is_empty()


# Distanza (mm) dal bordo alla linea a matita, andando verso l'interno.
func _line_dist(e2: Vector2, n2: Vector2, px: float) -> float:
	var s := 0.5
	while s < 30.0:
		if _guide_under(e2 - n2 * s * px):
			return s
		s += 0.5
	return 30.0


# In ortogonale: sotto questo punto dello schermo, attraverso tutto il pezzo,
# c'è la sagoma? (cioè: il punto sta dentro la linea a matita)
func _guide_under(sp: Vector2) -> bool:
	var key := Vector2i(roundi(sp.x * 2.0), roundi(sp.y * 2.0))
	if _under_cache.has(key):
		return _under_cache[key]
	var o: Vector3 = camera.project_ray_origin(sp)
	var d: Vector3 = camera.project_ray_normal(sp)
	var inv: Transform3D = piece.global_transform.affine_inverse()
	var ld: Vector3 = (inv.basis * d).normalized()
	var ext: Vector3 = piece.half_extents()
	var span: float = absf(ld.x) * ext.x + absf(ld.y) * ext.y + absf(ld.z) * ext.z
	var lc: Vector3 = inv * (o + d * (piece.global_position - o).dot(d))
	var found := false
	var t := -span
	while t <= span:
		if _gd(lc + ld * t) < 0.0:
			found = true
			break
		t += 0.0012
	_under_cache[key] = found
	return found


# La coppa: passate di sgorbia lungo il cucchiaio, riga per riga, a strati.
func _hollow_bowl() -> void:
	# il pezzo inclinato verso di sé: si vede bene il fondo della coppa
	await _pose(Basis(Vector3.RIGHT, 0.6), Vector3.ZERO)
	tools.select_tool(ToolController.GOUGE)
	for layer in 9:
		var strokes := 0
		for zi in range(-3, 4):
			var z := zi * 0.0045
			var run: Array[Vector2] = []
			var run_min := INF
			for xi in 34:
				var x := 0.02 + xi * 0.002
				var inside := pow((x - 0.052) / 0.03, 2.0) + pow(z / 0.0192, 2.0) <= 0.62
				var ok := false
				var dd := INF
				var sp := _screen(Vector3(x, 0.03, z))
				if inside:
					var res: Dictionary = piece.raycast(camera.project_ray_origin(sp), camera.project_ray_normal(sp))
					if not res.is_empty():
						dd = _gd(piece.to_local(res["position"]))
						ok = dd > (0.0013 if careful else 0.0028)
				if ok:
					run.append(sp)
					run_min = minf(run_min, dd)
				elif run.size() >= 2:
					await _gouge_run(run, careful and run_min < 0.0036)
					strokes += 1
					run.clear()
					run_min = INF
				else:
					run.clear()
					run_min = INF
			if run.size() >= 2:
				await _gouge_run(run, careful and run_min < 0.0036)
				strokes += 1
		print("  strato %d di sgorbia: %d passate" % [layer + 1, strokes])
		if strokes == 0:
			break


func _gouge_run(run: Array[Vector2], thin := false) -> void:
	tools.fine = thin
	var made := await _careful_stroke(run)
	tools.fine = false
	if made > 0:
		stats["sgorbia"] += 1


func _sand_view(view: Basis, offset: Vector3, spots: int) -> void:
	await _pose(view, offset)
	tools.select_tool(ToolController.SAND)
	var pts := _samples(12.0)
	# prima dove sporge di più (creste e gradini), mai dove è già sotto la forma
	pts.sort_custom(func(a, b): return a[2] > b[2])
	var used: Array[Vector3] = []
	var done := 0
	for s in pts:
		if done >= spots:
			break
		if s[2] > 0.004 or s[2] < (0.0002 if careful else -0.0006):
			continue
		var too_close := false
		for u in used:
			if u.distance_to(s[1]) < 0.007:
				too_close = true
				break
		if too_close:
			continue
		var sp: Vector2 = s[0]
		if careful:
			var left: float = tools.sand_left_at(sp)
			if not is_nan(left) and left < -WoodPiece.TOL_OVER:
				stats["passate evitate (rosso)"] += 1
				used.append(s[1])
				continue
		tools.pointer_moved(sp, Vector2.ZERO)
		tools.press(sp)
		var prev := sp
		for k in 14:
			var p := sp + Vector2(sin(k * 1.1) * 14.0, cos(k * 1.7) * 8.0)
			# la carta qui consumerebbe la forma: il giocatore attento si ferma
			if careful and k % 3 == 0:
				var left2: float = tools.sand_left_at(p)
				if not is_nan(left2) and left2 < -WoodPiece.TOL_OVER:
					stats["passate fermate (rosso)"] += 1
					break
			tools.pointer_moved(p, p - prev)
			prev = p
			await _frames(1)
		tools.release(prev)
		used.append(s[1])
		done += 1
		stats["carta vetrata"] += 1


# --- Strumenti del test --------------------------------------------------------------

# Punti della superficie visibili da qui: [schermo, punto locale, distanza dalla sagoma].
func _samples(step: float) -> Array:
	var rect := _piece_screen_rect()
	var out := []
	var y := rect.position.y
	while y < rect.end.y:
		var x := rect.position.x
		while x < rect.end.x:
			var sp := Vector2(x, y)
			var res: Dictionary = piece.raycast(camera.project_ray_origin(sp), camera.project_ray_normal(sp))
			if not res.is_empty():
				var lp: Vector3 = piece.to_local(res["position"])
				out.append([sp, lp, _gd(lp)])
			x += step
		y += step
	return out


func _piece_screen_rect() -> Rect2:
	var ext: Vector3 = piece.half_extents()
	var r := Rect2()
	var first := true
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				var p: Vector2 = camera.unproject_position(piece.to_global(Vector3(sx * ext.x, sy * ext.y, sz * ext.z)))
				if first:
					r = Rect2(p, Vector2.ZERO)
					first = false
				else:
					r = r.expand(p)
	var vp := Rect2(Vector2.ZERO, get_viewport().get_visible_rect().size)
	# l'interfaccia in basso copre il pezzo: lì non si clicca
	vp.size.y -= 150.0
	return r.intersection(vp)


# Sopra la coppa (dentro il bordo, sopra il fondo dell'incavo).
func _in_bowl_hollow(p: Vector3) -> bool:
	return p.y > 0.002 and pow((p.x - 0.052) / 0.031, 2.0) + pow(p.z / 0.0198, 2.0) < 1.0


func _spoon_grad(p: Vector3) -> Vector3:
	var h := 0.0005
	return Vector3(
			_gd(p + Vector3(h, 0, 0)) - _gd(p - Vector3(h, 0, 0)),
			_gd(p + Vector3(0, h, 0)) - _gd(p - Vector3(0, h, 0)),
			_gd(p + Vector3(0, 0, h)) - _gd(p - Vector3(0, 0, h))).normalized()


func _screen(local_point: Vector3) -> Vector2:
	return camera.unproject_position(piece.to_global(local_point))


func _pose_shot(view: Basis, offset: Vector3, shot_name: String) -> void:
	await _pose(view, offset)
	tools.visible = false # nelle foto niente attrezzo davanti al pezzo
	await _frames(20)
	await _shot(shot_name)
	tools.visible = true


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _shot(shot_name: String) -> void:
	if shots == "":
		return
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var path := shots.path_join(shot_name + ".png")
	img.save_png(path)
	print("foto: ", path)
