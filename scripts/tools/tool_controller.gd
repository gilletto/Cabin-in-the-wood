extends Node3D
## Attrezzi: selezione, movimento sul pezzo e azione sul legno.
##
## Come in Trash Goblin l'attrezzo segue il cursore e si appoggia alla
## superficie del pezzo; poi ogni attrezzo ha il suo gesto:
##   Ascia ........... tieni premuto per caricare, rilascia per colpire
##   Scalpello ....... clic = colpo di mazzuolo
##   Coltello ........ trascina: toglie fettine a fondo piatto (faccette)
##   Sgorbia ......... trascina: scava un canale a U
##   Sega ............ clicca dove tagliare, poi muovi il mouse su e giù
##   Carta vetrata ... tieni premuto e strofina
##
## Coltello e sgorbia mantengono la quota per tutta la passata: il filo scorre
## su un piano fissato all'inizio del gesto, attraversa un solco vuoto senza
## ricadervi e riprende a tagliare sulla cresta successiva. A mouse fermo non
## approfondisce. Mentre taglia, sulla lama cresce un solo ricciolo.

signal tool_changed(index: int)

const ToolModels := preload("res://scripts/tools/tool_models.gd")
const WoodPiece := preload("res://scripts/wood/wood_piece.gd")
const ChipSystem := preload("res://scripts/fx/chip_system.gd")
const Sfx := preload("res://scripts/fx/sfx.gd")
const BenchCamera := preload("res://scripts/bench_camera.gd")

enum { AXE, CHISEL, KNIFE, GOUGE, SAW, SAND, DRAWKNIFE, SCRAPER }

const INFO := [
	{"name": "Ascia", "hint": "Tieni premuto per caricare il colpo, rilascia per colpire"},
	{"name": "Scalpello", "hint": "Clicca per dare un colpo di mazzuolo"},
	{"name": "Coltello", "hint": "Trascina in linea retta. In ortogonale sul bordo taglia fino al cursore (max 5 mm): la linea mostra il nuovo contorno. Maiusc: passata sottile"},
	{"name": "Sgorbia", "hint": "Trascina: scava la conca seguendo la superficie. Maiusc: passata sottile. Rosso = andresti oltre la forma"},
	{"name": "Sega", "hint": "Clicca sulla linea e muovi il mouse. Tasto destro o Alt: gira il pezzo mentre seghi. Clic sul solco: riprendi. V: verticale/orizzontale"},
	{"name": "Carta vetrata", "hint": "Strofina per levigare. T cambia grana: grossa (spiana) / fine (liscia)"},
	{"name": "Due manici", "hint": "Coltello a due manici: tira in linea retta, toglie fette larghe e lunghe. Maiusc: passata sottile"},
	{"name": "Raschietto", "hint": "Strofina: toglie un velo di 0,4 mm seguendo la curva, per rifinire. Maiusc: 0,15 mm. Rosso = qui consumi la forma"},
]

## Carta vetrata: [raggio m, forza dello smusso, legno consumato per passata (voxel),
## spianatura massima per passata (voxel), sporgenza minima che si tocca (voxel)].
## La grossa spiana creste e gradini seguendo la curva del pezzo; la fine
## rifinisce le ondine rimaste. Nessuna delle due aggiunge legno.
const GRITS := [[0.011, 0.35, 0.0, 0.3, 0.15], [0.009, 0.5, 0.0, 0.1, 0.05]]
const GRIT_NAMES := ["grossa (spiana)", "fine (liscia)"]

const SAW_RATE := 0.00009 ## metri di taglio per pixel di movimento
const CUT_STEP := 0.0018 ## ogni quanto coltello e sgorbia tolgono legno (m)
const CURL_MAX := 0.07 ## oltre questa lunghezza il ricciolo si stacca da solo

var piece: WoodPiece
var camera: BenchCamera
var chips: ChipSystem
var sfx: Sfx
var current: int = CHISEL

var _models: Array[Node3D] = []
var _pointer := Vector2.ZERO
var _hit := false
var _hit_pos := Vector3.ZERO
var _hit_normal := Vector3.UP
var _hover_frame := -1
var _hover_pointer := Vector2(-1.0, -1.0)
var _pressing := false
var _stroke_active := false
var _charge := 0.0
var _kick := 0.0
var _scrub_phase := 0.0
var _sound_accum := 0.0

# passata di coltello/sgorbia (piano fisso, in coordinate del pezzo)
var _plane_p := Vector3.ZERO
var _plane_n := Vector3.UP
var _last_pos := Vector3.ZERO
var _blade := Vector3.ZERO
var _stroke_dir := Vector3.ZERO

# ricciolo che cresce sulla lama
var _curl_node: MeshInstance3D
var _curl_len := 0.0
var _curl_built := 0.0
var _curl_air := 0.0
var _curl_color := Color(0.86, 0.72, 0.54)

# anteprima del taglio: impronta della lama + freccia nella direzione del taglio
var _preview: MeshInstance3D
var _preview_mat: StandardMaterial3D
var _preview_meshes := {}
var _hover_dir := Vector3.ZERO # direzione prevista prima di cliccare (mondo)
var _prev_hover := Vector3.ZERO
var _prev_hover_ok := false
var _cutting_now := false
# il coltello taglia in linea retta: direzione bloccata dopo i primi millimetri
var _line_origin := Vector3.ZERO # coordinate del pezzo
var _line_dir := Vector3.ZERO
var _line_t := 0.0
# piano medio della superficie sotto il cursore (ignora piccoli colpi e solchi)
var _hover_fit_n := Vector3.ZERO
var _fit_pointer := Vector2(-999.0, -999.0)
# coltelli in vista ortogonale: vicino al contorno la lama si appoggia sul
# profilo che vedi e lo rifila per tutto lo spessore ("bordo"); in mezzo alla
# faccia si appoggia piatta sulla faccia rivolta verso di te
var _edge_mode := false
var _hover_edge := {}
var _edge_pointer := Vector2(-999.0, -999.0)
var _edge_frame := -1
const EDGE_DEPTH := 0.0022 ## passata standard sul profilo (cliccando fuori dal legno)
const EDGE_MAX := 0.005 ## sul profilo il coltello taglia fino al cursore, al massimo così
var _edge_depth := EDGE_DEPTH
var _edge_depth_hover := EDGE_DEPTH
## Maiusc tenuto premuto: passata sottile (coltelli e sgorbia), per gli ultimi
## millimetri. La scena lo aggiorna; si blocca all'inizio della passata.
var fine := false
var _fine := false
const ABOVE := 0.008 ## la fetta del coltello porta via anche quanto sta sopra la lama, fino a qui
## Raschietto: abbassa la superficie di un velo uniforme sotto la lama (rifinitura)
const SCRAPE_RADIUS := 0.006
const SCRAPE_DEPTH := 0.0004
const SCRAPE_DEPTH_FINE := 0.00015
var _scrape_last := Vector3.ZERO

# sgorbia: segue la superficie con una normale smussata; entra piano e poi affonda
var _gouge_n := Vector3.UP
var _stroke_len := 0.0
var grit := 0 ## carta vetrata: 0 grossa, 1 fine

var _saw := {}
var _saw_guide: MeshInstance3D # linea di taglio della sega
var _saw_guide_mat: StandardMaterial3D
const SAW_GUIDE_ALPHA := 0.28 ## linea leggera prima del clic
const SAW_GUIDE_ALPHA_CUT := 0.16 ## mentre si sega: solo il tratto ancora da tagliare
var saw_horizontal := false ## sega: taglio orizzontale sullo schermo (tasto V)
var _kerf := {} ## ultimo taglio di sega, per riprenderlo nello stesso solco
const KERF_SNAP := 0.003 ## entro quanti metri dal solco il clic riprende il taglio
var _sand_timer := 0.0
var _sand_moved := false
var _sand_sound := 0.0

const PREVIEW_READY := Color(0.6, 0.9, 1.0) ## celeste: pronto a tagliare
const PREVIEW_CUTTING := Color(1.0, 0.82, 0.35) ## giallo: sta togliendo legno
const PREVIEW_AIR := Color(0.75, 0.75, 0.75, 0.6) ## grigio: la lama passa nel vuoto
const PREVIEW_LAST := Color(1.0, 0.6, 0.2) ## arancio: ultima passata, poi c'è la forma
const PREVIEW_OVER := Color(1.0, 0.25, 0.2) ## rosso: questa passata va oltre la forma

## Con la sagoma accesa: quanto legno resterebbe sopra la forma dopo questa
## passata (m, negativo = la passata va oltre la forma). NAN se non si sa.
var pass_left := NAN


func setup(p_piece: WoodPiece, p_camera: BenchCamera, p_chips: ChipSystem, p_sfx: Sfx) -> void:
	piece = p_piece
	camera = p_camera
	chips = p_chips
	sfx = p_sfx
	for i in INFO.size():
		var m := ToolModels.make(i)
		m.visible = false
		add_child(m)
		_models.append(m)
	_curl_node = MeshInstance3D.new()
	_curl_node.material_override = chips.chip_material
	_curl_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_curl_node.visible = false
	add_child(_curl_node)
	_preview_mat = StandardMaterial3D.new()
	_preview_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_preview_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_preview_mat.vertex_color_use_as_albedo = true
	_preview_mat.no_depth_test = true # sempre visibile, anche sotto la lama
	_preview_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_preview_mat.render_priority = 10
	_preview_meshes[KNIFE] = _make_preview(0.009, false)
	_preview_meshes[GOUGE] = _make_preview(0.0092, true)
	_preview_meshes[DRAWKNIFE] = _make_preview(0.036, false)
	_preview_meshes[SCRAPER] = _make_disk(SCRAPE_RADIUS)
	_preview_meshes["edge"] = _make_edge_preview()
	_preview = MeshInstance3D.new()
	_preview.material_override = _preview_mat
	_preview.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_preview.visible = false
	add_child(_preview)
	# sega: lastra sottile larga quanto il taglio vero, sul piano dove scenderà la lama
	var guide_mat := StandardMaterial3D.new()
	guide_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	guide_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	guide_mat.no_depth_test = true
	guide_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	guide_mat.render_priority = 10
	guide_mat.albedo_color = Color(PREVIEW_READY, SAW_GUIDE_ALPHA)
	_saw_guide_mat = guide_mat
	var box := BoxMesh.new()
	box.size = Vector3(0.0012, 1.0, 1.0)
	_saw_guide = MeshInstance3D.new()
	_saw_guide.mesh = box
	_saw_guide.material_override = guide_mat
	_saw_guide.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_saw_guide.visible = false
	add_child(_saw_guide)
	select_tool(CHISEL)


func select_tool(i: int) -> void:
	if _pressing:
		release(_pointer)
	current = clampi(i, 0, INFO.size() - 1)
	for k in _models.size():
		_models[k].visible = k == current
	_charge = 0.0
	tool_changed.emit(current)


func is_busy() -> bool:
	return _pressing


func toggle_grit() -> void:
	grit = (grit + 1) % GRITS.size()


func _is_blade() -> bool:
	return current == KNIFE or current == GOUGE or current == DRAWKNIFE


# Coltello e coltello a due manici tagliano in linea retta a quota fissa.
func _is_straight() -> bool:
	return current == KNIFE or current == DRAWKNIFE


# Normale del taglio in corso: piano fisso per i coltelli, superficie per la sgorbia.
func _cut_normal() -> Vector3:
	return _gouge_n if current == GOUGE else _plane_normal()


## Punto del legno sotto il cursore (mondo), oppure INF se il cursore è fuori dal pezzo.
func hover_point() -> Vector3:
	return _hit_pos if _hit else Vector3(INF, INF, INF)


## Per il test automatico: carica attuale dell'ascia (0-1).
func axe_charge() -> float:
	return _charge


## Per il test automatico: fronte del taglio di sega e sua direzione (coordinate del pezzo).
func saw_front_local() -> Vector3:
	if _saw.is_empty():
		return Vector3(INF, INF, INF)
	return _saw["p0"] + _saw["f"] * float(_saw["depth"])


func saw_dir_local() -> Vector3:
	return Vector3.ZERO if _saw.is_empty() else _saw["f"]


## Per il test automatico: true quando la sega ha attraversato tutto il pezzo.
func saw_through() -> bool:
	return not _saw.is_empty() and bool(_saw["checked"])


## Solo per il test automatico: stato del gesto in corso.
func debug_state() -> String:
	var n := _cut_normal() if _stroke_active else _hit_normal
	return "attivo=%s hit=%s normale=%s linea=%s gesto=%s previsto=%s taglio=%s modello_x=%s" % [
		_stroke_active, _hit, n.snapped(Vector3.ONE * 0.01), _line_dir.snapped(Vector3.ONE * 0.01),
		_stroke_dir.snapped(Vector3.ONE * 0.01), _hover_dir.snapped(Vector3.ONE * 0.01),
		_current_cut_dir(n).snapped(Vector3.ONE * 0.01),
		_models[current].global_transform.basis.x.snapped(Vector3.ONE * 0.01)]


# --- Input (chiamati dalla scena, oppure dal test automatico) -----------------

func pointer_moved(pos: Vector2, relative: Vector2) -> void:
	_pointer = pos
	if not _pressing:
		if _is_blade():
			_track_hover_dir()
		return
	match current:
		KNIFE, GOUGE, DRAWKNIFE:
			_drag_cut()
		SAW:
			_drag_saw(relative)
		SAND:
			_sand_moved = true
			_scrub_phase += relative.length() * 0.08
		SCRAPER:
			_update_hover()
			_scrape_step()
			_scrub_phase += relative.length() * 0.08


func press(pos: Vector2) -> void:
	_pointer = pos
	_pressing = true
	_update_hover()
	match current:
		AXE:
			_charge = 0.0
		CHISEL:
			if _hit:
				_strike(0.0)
		KNIFE, GOUGE, DRAWKNIFE:
			# in ortogonale si può partire anche appena fuori dal contorno
			if _hit or _ortho_straight():
				_begin_cut()
		SAND:
			if _hit:
				piece.begin_stroke()
				_stroke_active = true
		SCRAPER:
			if _hit:
				piece.begin_stroke()
				_stroke_active = true
				_fine = fine
				_scrape_last = _hit_pos
		SAW:
			if _hit:
				_start_saw()


func release(pos: Vector2) -> void:
	_pointer = pos
	if not _pressing:
		return
	_pressing = false
	_update_hover()
	if current == AXE and _hit:
		_strike(_charge)
	_charge = 0.0
	if current == SAW:
		_end_saw()
	if current == GOUGE and _stroke_active and _cutting_now and _stroke_dir != Vector3.ZERO:
		_gouge_exit()
	if _is_blade():
		_detach_curl()
	_stroke_active = false
	_edge_mode = false
	_stroke_dir = Vector3.ZERO
	chips.dust_at(Vector3.ZERO, false)
	# lamine sottili e pezzi rimasti isolati si staccano a fine gesto
	piece.end_stroke()


func _process(delta: float) -> void:
	if camera == null:
		return
	if _saw.is_empty():
		_update_hover()
	if _pressing and current == AXE:
		_charge = minf(_charge + delta / 0.7, 1.0)
	_kick = move_toward(_kick, 0.0, delta * 6.0)
	if _pressing and current == SAND:
		_sand_step(delta)
	# carta vetrata e raschietto: con la sagoma accesa dicono se qui si andrebbe
	# dentro la forma oltre la tolleranza
	if current == SAND and Engine.get_process_frames() % 4 == 0:
		var over := sand_left_at(_pointer)
		pass_left = over if not is_nan(over) and over < -WoodPiece.TOL_OVER else NAN
	if current == SCRAPER and Engine.get_process_frames() % 3 == 0:
		var over2 := scrape_left_at(_pointer)
		pass_left = over2 if not is_nan(over2) and over2 < -WoodPiece.TOL_OVER else NAN
	_place_model(delta)
	_place_curl()
	_place_preview()
	_place_saw_guide()


# --- Dove punta il cursore -----------------------------------------------------

# Il raggio va direttamente contro la griglia del legno (non contro le
# collisioni), così è preciso anche a metà di un gesto.
func _update_hover() -> void:
	var frame := Engine.get_process_frames()
	if frame == _hover_frame and _hover_pointer == _pointer:
		return
	_hover_frame = frame
	_hover_pointer = _pointer
	var res := piece.raycast(camera.project_ray_origin(_pointer), camera.project_ray_normal(_pointer))
	_hit = not res.is_empty()
	if _hit:
		_hit_pos = res["position"]
		_hit_normal = res["normal"]


# --- Ascia e scalpello: colpi -------------------------------------------------

func _strike(charge: float) -> void:
	var axe := current == AXE
	var cb := camera.global_transform.basis
	var dir := _strike_dir()
	# asse del filo: per l'ascia è lungo la testa, per lo scalpello è la larghezza della lama
	var across := _perp(cb.x, -dir).cross(-dir).normalized() if axe else _perp(cb.z, -dir)
	var third := dir.cross(across).normalized()
	var k := lerpf(0.45, 1.25, charge) if axe else 1.0
	# semiassi: lungo il filo, in profondità, di spessore
	var radii := Vector3(0.011, 0.0065, 0.008) * k if axe else Vector3(0.0048, 0.0034, 0.0026)
	var center := _hit_pos + dir * radii.y * 0.45
	var inv := piece.global_transform.affine_inverse()
	piece.begin_stroke()
	var vol := piece.carve_ellipsoid(inv * center, Basis(inv.basis * across, inv.basis * dir, inv.basis * third), radii)
	_kick = 1.0
	camera.shake(0.003 + 0.01 * charge if axe else 0.0025)
	if vol <= 0.0:
		sfx.play("tap", -10.0)
		return
	var color := piece.wood_color_at(inv * _hit_pos)
	var mm3 := vol * 1e9
	var n := clampi(int(mm3 / (60.0 if axe else 14.0)) + 1, 1, 10 if axe else 5)
	var size := 0.006 * k if axe else 0.0032
	chips.spawn_wedges(_hit_pos + _hit_normal * 0.004, _hit_normal, n, size * 0.6, size * 1.3, color, 0.9 if axe else 0.55)
	sfx.play("chop" if axe else "knock", -2.0 if axe else -4.0)


# Direzione del colpo: dentro la superficie, con il manico inclinato verso
# destra e un po' verso di te, così l'attrezzo non copre il punto di lavoro.
func _strike_dir() -> Vector3:
	var cb := camera.global_transform.basis
	var handle := _hit_normal * 0.6 + cb.x * 0.35 + cb.z * 0.35 if current == AXE else _hit_normal * 0.75 + cb.x * 0.45 + cb.z * 0.15
	return -handle.normalized()


# --- Coltello e sgorbia: passata a quota fissa ----------------------------------

func _begin_cut() -> void:
	var inv := piece.global_transform.affine_inverse()
	var fit: Array
	_edge_mode = false
	_fine = fine
	if _ortho_straight():
		# ortogonale: sul contorno la lama si appoggia sul profilo (normale nel
		# piano dello schermo), altrimenti piatta sulla faccia rivolta verso di te
		var e := _ortho_edge(_pointer)
		if not e.is_empty():
			_edge_mode = true
			fit = [e["n"], e["p"]]
			_edge_depth = _edge_depth_at(e["p"], e["n"])
		elif _hit:
			fit = [camera.global_transform.basis.z, _hit_pos]
		else:
			return
	elif _hit:
		# il piano della passata è quello medio della superficie attorno al cursore,
		# non quello del singolo punto (che può stare sulla parete di una buca)
		fit = _fit_surface(_hit_pos, _hit_normal)
	else:
		return
	piece.begin_stroke(current == GOUGE)
	_stroke_active = true
	_plane_p = inv * (fit[1] as Vector3)
	_plane_n = (inv.basis * (fit[0] as Vector3)).normalized()
	var start := _blade_on_plane()
	if not start.is_finite():
		start = fit[1]
	_last_pos = start
	_blade = start
	_stroke_dir = Vector3.ZERO
	_line_origin = inv * start
	_gouge_n = fit[0]
	_stroke_len = 0.0
	if current == GOUGE:
		_last_pos = _hit_pos
		_blade = _hit_pos
	_line_dir = Vector3.ZERO
	_line_t = 0.0
	_cutting_now = true
	_reset_curl()


# Sgorbia: di quanto la superficie attorno alla lama (com'era a inizio passata)
# sta sopra (+) o sotto (-) il punto sotto il cursore, lungo la normale.
func _gouge_level(target: Vector3, n: Vector3) -> float:
	var cs := camera.unproject_position(target)
	var r := maxf(cs.distance_to(camera.unproject_position(target + camera.global_transform.basis.x * 0.005)), 4.0)
	var sum := 0.0
	var cnt := 1 # il punto sotto il cursore conta zero
	for k in 8:
		var a := TAU * k / 8.0
		var sp := cs + Vector2(cos(a), sin(a)) * r
		var res := piece.raycast(camera.project_ray_origin(sp), camera.project_ray_normal(sp), 3.0, true)
		if res.is_empty():
			continue
		var off: Vector3 = (res["position"] as Vector3) - target
		var h := off.dot(n)
		# oltre il bordo della coppa o su un'altra faccia: non conta
		if absf(h) > 0.004 or off.length() > 0.012:
			continue
		sum += h
		cnt += 1
	if cnt < 5:
		return 0.0
	return clampf(sum / cnt, -0.002, 0.002)


# Fine della passata di sgorbia: la lama esce risalendo per qualche millimetro,
# come quando si fa leva per staccare il truciolo, invece di lasciare un gradino.
func _gouge_exit() -> void:
	var n := _gouge_n
	var inv := piece.global_transform.affine_inverse()
	var r := 0.0052
	var depth := _below(false) * clampf(_stroke_len / 0.005, 0.35, 1.0)
	var a := _last_pos + n * (r - depth)
	# breve: l'uscita deve stare vicino a dove si lascia il mouse, non 7 mm più in là
	var b := _last_pos + _stroke_dir * 0.0035 + n * (r + 0.0003)
	piece.carve_capsule(inv * a, inv * b, r)


func _plane_normal() -> Vector3:
	return (piece.global_transform.basis * _plane_n).normalized()


# Dove il raggio del cursore incontra il piano della passata.
func _blade_on_plane() -> Vector3:
	var p := piece.to_global(_plane_p)
	var n := _plane_normal()
	if _edge_mode:
		# il piano contiene la visuale: la lama sta dove il cursore "tocca" il profilo
		var q := _ray_at_piece_depth(_pointer)
		return q - n * (q - p).dot(n)
	var o := camera.project_ray_origin(_pointer)
	var d := camera.project_ray_normal(_pointer)
	var den := d.dot(n)
	if absf(den) < 0.08:
		return Vector3(INF, INF, INF)
	var t := (p - o).dot(n) / den
	if t <= 0.0:
		return Vector3(INF, INF, INF)
	return o + d * t


func _drag_cut() -> void:
	if not _stroke_active:
		# la passata può cominciare anche entrando sul pezzo durante il trascinamento
		_update_hover()
		if _hit or _ortho_straight():
			_begin_cut()
		return
	var target: Vector3
	if current == GOUGE:
		# la sgorbia segue la superficie com'era all'inizio della passata (non il
		# solco che sta scavando, altrimenti sprofonderebbe a ogni passo) e scava
		# sempre nella direzione decisa all'inizio (come tenere la sgorbia allo
		# stesso angolo): passando sopra una parete non la mangia di lato
		var res := piece.raycast(camera.project_ray_origin(_pointer), camera.project_ray_normal(_pointer), 3.0, true)
		if res.is_empty():
			return
		target = res["position"]
		# e prende la quota media attorno alla lama, non quella del punto sotto il
		# cursore: sulle creste lasciate dalle passate prima affonda un po' di più,
		# nelle valli un po' di meno, così il fondo della coppa si fa liscio
		target += _gouge_n * _gouge_level(target, _gouge_n)
	else:
		target = _blade_on_plane()
		if not target.is_finite():
			return
		target = _knife_line(target)
		if not target.is_finite():
			return
	var dist := target.distance_to(_last_pos)
	if dist < CUT_STEP or dist > 0.12:
		return
	# i tratti lunghi (mouse veloce) si dividono in passi da 1 cm
	var steps := ceili(dist / 0.01)
	var start := _last_pos
	for k in steps:
		_cut_segment(start.lerp(target, float(k) / steps), start.lerp(target, float(k + 1) / steps))
	_last_pos = target
	_blade = target


func _cut_segment(a: Vector3, b: Vector3) -> void:
	var seg := b - a
	var dist := seg.length()
	if dist < 1e-6:
		return
	var n := _cut_normal()
	var dir := seg / dist
	_stroke_dir = dir
	var inv := piece.global_transform.affine_inverse()
	var vol := 0.0
	if current == GOUGE:
		# canale a U sotto la superficie: entra piano nei primi 5 mm e poi
		# affonda di 3,2 mm, così ogni passata è una "cucchiaiata" liscia
		_stroke_len += dist
		var depth := _below(false) * clampf(_stroke_len / 0.005, 0.35, 1.0)
		var r := 0.0052
		var off := n * (r - depth)
		vol = piece.carve_capsule(inv * (a + off), inv * (b + off), r)
	else:
		# fettina a fondo piatto: toglie tutto ciò che sta sopra il filo per la
		# larghezza della lama. Coltello: 9 mm, 1,8 mm sotto il piano;
		# due manici: 32 mm, 2,5 mm sotto il piano. Lascia faccette nette.
		var half_w := 0.018 if current == DRAWKNIFE else 0.0045
		var below := _below(_edge_mode)
		if _edge_mode:
			# sul profilo in ortogonale: la fetta attraversa tutto lo spessore, così
			# il contorno che vedi è quello che tagli
			half_w = 0.4
		var above := ABOVE
		var half_n := (above + below) * 0.5
		var across := n.cross(dir).normalized()
		var c := (a + b) * 0.5 + n * (above - half_n)
		vol = piece.carve_slab(inv * c, (inv.basis * across).normalized(), (inv.basis * n).normalized(),
				(inv.basis * dir).normalized(), half_w, half_n, dist * 0.5 + 0.001)
	_cutting_now = vol > 0.0
	if vol > 0.0:
		_curl_len += dist
		_curl_air = 0.0
		_curl_color = piece.wood_color_at(inv * b)
		_sound_accum += dist
		if _sound_accum > 0.012:
			_sound_accum = 0.0
			sfx.play("banco_sgorbia" if current == GOUGE else "banco_due_manici" if current == DRAWKNIFE else "banco_coltello", -6.0)
		if _curl_len >= CURL_MAX:
			_detach_curl()
	else:
		# il filo attraversa il vuoto: niente suono, e il ricciolo si stacca
		_curl_air += dist
		if _curl_air > 0.004 and _curl_len > 0.0:
			_detach_curl()


# Il coltello taglia in linea retta: dopo 3 mm la direzione si blocca e la lama
# può solo avanzare lungo la linea (niente tremolii, faccette dritte).
# Per cambiare direzione si rilascia e si riparte, come nell'intaglio vero.
func _knife_line(target: Vector3) -> Vector3:
	var lt := piece.global_transform.affine_inverse() * target
	var off := lt - _line_origin
	off -= _plane_n * off.dot(_plane_n)
	if _line_dir == Vector3.ZERO:
		if off.length() < 0.003:
			return Vector3(INF, INF, INF)
		_line_dir = off.normalized()
	var t := off.dot(_line_dir)
	if t <= _line_t:
		return Vector3(INF, INF, INF) # indietro o fermo: la lama non torna
	_line_t = t
	return piece.to_global(_line_origin + _line_dir * t)


# --- Coltelli in vista ortogonale -------------------------------------------------

# In ortogonale coltello e due manici lavorano "come li vedi": la direzione non
# dipende più dalle piccole irregolarità della superficie ma dalla vista.
func _ortho_straight() -> bool:
	return camera.ortho and _is_straight()


func _screen_hit(sp: Vector2) -> bool:
	return not piece.raycast(camera.project_ray_origin(sp), camera.project_ray_normal(sp)).is_empty()


# Punto del raggio del cursore alla profondità del centro del pezzo: in
# ortogonale la profondità non si vede, il taglio sul profilo la attraversa tutta.
func _ray_at_piece_depth(sp: Vector2) -> Vector3:
	var o := camera.project_ray_origin(sp)
	var d := camera.project_ray_normal(sp)
	return o + d * (piece.global_position - o).dot(d)


# Contorno del pezzo vicino al cursore (sullo schermo, entro ~6 mm): normale verso
# il vuoto (nel piano dello schermo) e punto sul bordo. Vuoto se il cursore è in
# mezzo a una faccia (o lontano dal pezzo).
func _ortho_edge(sp: Vector2) -> Dictionary:
	var vh := get_viewport().get_visible_rect().size.y if get_viewport() != null else 900.0
	var px_per_m := vh / maxf(camera.size, 1e-4)
	var r := maxf(0.006 * px_per_m, 6.0)
	var acc := Vector2.ZERO
	var hits := 0
	for k in 16:
		var a := TAU * k / 16.0
		var dir := Vector2(cos(a), sin(a))
		if _screen_hit(sp + dir * r):
			acc -= dir
			hits += 1
		else:
			acc += dir
	if hits == 0 or hits == 16 or acc.length() < 1.0:
		return {}
	var n2 := acc.normalized()
	# un punto nel legno e uno nel vuoto lungo la normale, poi si stringe sul bordo
	var a_in := 0.0
	var b_out := 0.0
	if _screen_hit(sp):
		b_out = INF
		for s in range(1, 9):
			if not _screen_hit(sp + n2 * r * 0.25 * s):
				b_out = r * 0.25 * s
				break
		if b_out == INF:
			return {}
		a_in = b_out - r * 0.25
	else:
		a_in = -INF
		for s in range(1, 9):
			if _screen_hit(sp - n2 * r * 0.25 * s):
				a_in = -r * 0.25 * s
				break
		if a_in == -INF:
			return {}
		b_out = a_in + r * 0.25
	for i in 8:
		var m := (a_in + b_out) * 0.5
		if _screen_hit(sp + n2 * m):
			a_in = m
		else:
			b_out = m
	var cb := camera.global_transform.basis
	var n := (cb.x * n2.x - cb.y * n2.y).normalized()
	return {"n": n, "p": _ray_at_piece_depth(sp + n2 * a_in)}


# Il bordo sotto il cursore prima di cliccare (ricalcolato quando il cursore o il pezzo si muovono).
func _update_hover_edge() -> void:
	if not _ortho_straight():
		_hover_edge = {}
		return
	var frame := Engine.get_process_frames()
	if _pointer.distance_to(_edge_pointer) < 2.0 and frame - _edge_frame < 6:
		return
	_edge_pointer = _pointer
	_edge_frame = frame
	_hover_edge = _ortho_edge(_pointer)


# --- Anteprima del taglio ---------------------------------------------------------

# Piano medio della superficie "come la vedi": alcuni raggi in cerchio attorno
# al cursore (circa 6 mm) e il piano che passa meglio per i punti colpiti.
# Restituisce [normale, punto sul piano sotto il cursore].
func _fit_surface(center: Vector3, fallback_n: Vector3) -> Array:
	var cb := camera.global_transform.basis
	var cs := camera.unproject_position(center)
	var r := maxf(cs.distance_to(camera.unproject_position(center + cb.x * 0.006)), 5.0)
	var pts: Array[Vector3] = []
	for k in 6:
		var a := TAU * k / 6.0
		var sp := cs + Vector2(cos(a), sin(a)) * r
		var res := piece.raycast(camera.project_ray_origin(sp), camera.project_ray_normal(sp))
		# vicino a un bordo il raggio scavalca la superficie e colpisce il legno
		# dietro (o un'altra faccia lontana): quei punti storcerebbero il piano
		if not res.is_empty() and (res["position"] as Vector3).distance_to(center) < 0.015 \
				and (res["normal"] as Vector3).dot(fallback_n) > 0.0:
			pts.append(res["position"])
	if pts.size() < 4:
		return [fallback_n, center]
	var mean := center
	for p in pts:
		mean += p
	mean /= pts.size() + 1
	var n := Vector3.ZERO
	for k in pts.size():
		n += (pts[k] - mean).cross(pts[(k + 1) % pts.size()] - mean)
	if n.length_squared() < 1e-14:
		return [fallback_n, center]
	n = n.normalized()
	if n.dot(cb.z) < 0.0:
		n = -n # verso chi guarda
	# un piano quasi di taglio rispetto alla visuale non si può lavorare (la lama
	# andrebbe "dietro"): meglio la normale del punto sotto il cursore
	if n.dot(cb.z) < 0.2 or n.dot(fallback_n) < 0.3:
		return [fallback_n, center]
	# il punto sul piano medio proprio sotto il cursore
	var o := camera.project_ray_origin(cs)
	var d := camera.project_ray_normal(cs)
	var den := d.dot(n)
	var p0 := center
	if absf(den) > 0.05:
		p0 = o + d * ((mean - o).dot(n) / den)
	return [n, p0]


# Direzione prevista prima di cliccare: segue il movimento del mouse sul pezzo.
func _track_hover_dir() -> void:
	_update_hover()
	if not _hit:
		_prev_hover_ok = false
		return
	if _pointer.distance_to(_fit_pointer) > 4.0:
		_fit_pointer = _pointer
		_hover_fit_n = _fit_surface(_hit_pos, _hit_normal)[0]
	var n := _hover_fit_n if _hover_fit_n != Vector3.ZERO else _hit_normal
	if _ortho_straight():
		n = camera.global_transform.basis.z # il gesto conta per come lo vedi sullo schermo
	if not _prev_hover_ok:
		_prev_hover = _hit_pos
		_prev_hover_ok = true
		return
	var d := _hit_pos - _prev_hover
	d -= n * d.dot(n)
	if d.length() < 0.0008:
		return
	var nd := d.normalized()
	var mixed := _hover_dir * 0.5 + nd * 0.5
	_hover_dir = nd if mixed.length() < 0.1 else mixed.normalized()
	_prev_hover = _hit_pos


func _place_preview() -> void:
	if current == SCRAPER:
		# impronta del raschietto sulla superficie: celeste, gialla mentre toglie,
		# rossa se lì consumeresti la forma
		if not _hit:
			_preview.visible = false
			return
		var col := PREVIEW_CUTTING if _stroke_active and _cutting_now else PREVIEW_READY
		if not is_nan(pass_left) and pass_left < 0.0:
			col = PREVIEW_OVER
		_preview_mat.albedo_color = col
		_preview.mesh = _preview_meshes[SCRAPER]
		var x := _perp(camera.global_transform.basis.x, _hit_normal)
		_preview.global_transform = Transform3D(Basis(x, _hit_normal, x.cross(_hit_normal).normalized()), _hit_pos)
		_preview.visible = true
		return
	if not (_is_blade()):
		_preview.visible = false
		if current != SAND:
			pass_left = NAN
		return
	var pos: Vector3
	var n: Vector3
	var col := PREVIEW_READY
	var edge := false
	if not _stroke_active:
		_update_hover_edge()
	if _stroke_active:
		pos = _blade
		n = _cut_normal()
		edge = _edge_mode
		col = PREVIEW_CUTTING if _cutting_now else PREVIEW_AIR
	elif not _hover_edge.is_empty():
		pos = _hover_edge["p"]
		n = _hover_edge["n"]
		edge = true
		_edge_depth_hover = _edge_depth_at(pos, n)
	elif _hit and _ortho_straight():
		pos = _hit_pos
		n = camera.global_transform.basis.z
	elif _hit:
		pos = _hit_pos
		# il piano medio si aggiorna anche quando il pezzo ruota sotto il cursore fermo
		if Engine.get_process_frames() % 6 == 0:
			_hover_fit_n = _fit_surface(_hit_pos, _hit_normal)[0]
		n = _hover_fit_n if _hover_fit_n != Vector3.ZERO else _hit_normal
	else:
		_preview.visible = false
		pass_left = NAN
		return
	var dir := _current_cut_dir(n)
	# sul profilo il calcolo attraversa tutto lo spessore: basta ogni 3 frame
	if not edge or Engine.get_process_frames() % 3 == 0 or is_nan(pass_left):
		pass_left = _predict_left(pos, n, edge)
	if not is_nan(pass_left) and (not _stroke_active or _cutting_now):
		# rosso solo oltre la tolleranza; arancio = dopo questa passata sei sulla forma
		if pass_left < -WoodPiece.TOL_OVER:
			col = PREVIEW_OVER
		elif pass_left < WoodPiece.TOL_ON and not _stroke_active:
			col = PREVIEW_LAST
	_preview_mat.albedo_color = col
	if edge:
		# sul profilo: linea del nuovo contorno, fascia che verrà tolta e freccia,
		# disegnate nel piano dello schermo (X = verso il vuoto, Z = direzione)
		var v := camera.global_transform.basis.z
		var depth := _below(true)
		_preview.mesh = _preview_meshes["edge"]
		_preview.global_transform = Transform3D(Basis(n * (depth / EDGE_DEPTH), v, dir), pos - n * depth + v * 0.05)
		_preview.visible = true
		return
	_preview.mesh = _preview_meshes[current]
	# X = larghezza della lama, Y = normale, Z = direzione del taglio
	_preview.global_transform = Transform3D(Basis(n.cross(dir).normalized(), n, dir), pos)
	_preview.visible = true


## Carta vetrata: quanto andrebbe dentro la forma strofinando qui (m, negativo
## = consuma la forma). NAN se la sagoma è spenta o il cursore è fuori dal pezzo.
func sand_left_at(sp: Vector2) -> float:
	if piece.guide_mode == WoodPiece.GUIDE_OFF or not piece.guide_ready:
		return NAN
	var res := piece.raycast(camera.project_ray_origin(sp), camera.project_ray_normal(sp))
	if res.is_empty():
		return NAN
	var g: Array = GRITS[grit]
	var over := piece.sand_preview(piece.to_local(res["position"]), g[0], g[1], g[2], g[3], g[4])
	return -over


## Come l'anteprima, ma per un punto dello schermo qualsiasi durante una passata:
## quanto resterebbe sopra la forma se la lama arrivasse lì (m). È quello che
## vede un giocatore attento guardando dove sta andando la lama.
func pass_left_at(sp: Vector2) -> float:
	if not _stroke_active or not _is_blade():
		return NAN
	var keep := _pointer
	_pointer = sp
	var target := Vector3(INF, INF, INF)
	if current == GOUGE:
		var res := piece.raycast(camera.project_ray_origin(sp), camera.project_ray_normal(sp), 3.0, true)
		if not res.is_empty():
			target = res["position"]
			target += _gouge_n * _gouge_level(target, _gouge_n)
	else:
		target = _blade_on_plane()
		# il coltello scorre sulla sua linea dritta (bloccata dopo 3 mm), non
		# sotto il cursore: la previsione guarda dove andrà davvero la lama
		if target.is_finite() and _is_straight() and _line_dir != Vector3.ZERO:
			var lt := piece.to_local(target) - _line_origin
			target = piece.to_global(_line_origin + _line_dir * maxf(lt.dot(_line_dir), _line_t))
	_pointer = keep
	if not target.is_finite():
		return NAN
	return _predict_left(target, _cut_normal(), _edge_mode)


# Quanto scende la lama sotto la superficie (o sotto il profilo).
func _below(edge: bool) -> float:
	var f := _fine if _stroke_active else fine
	match current:
		GOUGE:
			return 0.001 if f else 0.0032
		DRAWKNIFE:
			if f:
				return 0.0008
			if edge:
				return _edge_depth if _stroke_active else _edge_depth_hover
			return 0.003
	if f:
		return 0.0006
	if edge:
		return _edge_depth if _stroke_active else _edge_depth_hover
	return 0.0022


# Sul profilo in ortogonale il coltello taglia fino al cursore: il nuovo
# contorno passa dove clicchi (da 0,4 a 5 mm sotto il bordo; 6 mm il due
# manici). Cliccando fuori dal legno, o proprio sul bordo, la passata standard.
func _edge_depth_at(edge_p: Vector3, edge_n: Vector3) -> float:
	var std := EDGE_DEPTH * (1.4 if current == DRAWKNIFE else 1.0)
	var q := _ray_at_piece_depth(_pointer)
	var d_in := (edge_p - q).dot(edge_n)
	if d_in < 0.0004:
		return std
	return minf(d_in, EDGE_MAX * (1.2 if current == DRAWKNIFE else 1.0))


# Quanto resterebbe sopra la forma nel punto più profondo della passata.
# Sul profilo in ortogonale il taglio attraversa tutto lo spessore: conta il
# punto della forma più vicino lungo la visuale.
func _predict_left(pos: Vector3, n: Vector3, edge: bool) -> float:
	if piece.guide_mode == WoodPiece.GUIDE_OFF or not piece.guide_ready:
		return NAN
	var below := _below(edge)
	var bottom := pos - n * below
	# il punto più profondo conta con la distanza vera dalla forma (quanto resta)...
	var left := piece.guide_distance_at(piece.to_local(bottom))
	# ...ma la lama porta via anche il legno sopra di sé e ai lati: se lì c'è la
	# forma (un'orecchia che sporge, il bordo di una coppa) la passata la taglia
	var dir := _current_cut_dir(n)
	var across := n.cross(dir).normalized()
	var hw := 0.0
	var heights: Array[float] = [0.0, 0.002, 0.004, 0.006, ABOVE]
	match current:
		GOUGE:
			hw = 0.004
			heights = [0.0, 0.002, 0.004]
		DRAWKNIFE:
			hw = 0.018
		KNIFE:
			hw = 0.0045
	if edge:
		# sul profilo la fetta attraversa tutto lo spessore: si guarda la forma
		# lungo la visuale, al fondo e sopra la lama, sotto la lama e 1 mm più
		# avanti (la fetta sporge oltre la lama)
		var v := camera.global_transform.basis.z
		var lv := (piece.global_transform.basis.inverse() * v).normalized()
		var he := piece.half_extents()
		var span := absf(lv.x) * he.x + absf(lv.y) * he.y + absf(lv.z) * he.z
		for ahead: float in [0.0, 0.001]:
			for h in heights:
				var c := bottom + n * h + dir * ahead
				c += v * v.dot(piece.global_position - c)
				var t := -span
				while t <= span:
					var g := piece.guide_sample(piece.to_local(c + v * t))
					left = minf(left, g if h == 0.0 and ahead == 0.0 else g + 0.0002)
					t += 0.0015
		return left
	for ahead: float in [0.0, 0.001]:
		for h in heights:
			for w: float in [-1.0, -0.5, 0.0, 0.5, 1.0]:
				if h == 0.0 and w == 0.0 and ahead == 0.0:
					continue
				var q := bottom + n * h + across * hw * w + dir * ahead
				# i lati della sgorbia sono più alti del fondo (canale a U)
				if current == GOUGE:
					q += n * (hw * w) * (hw * w) / 0.0104
				var g := piece.guide_sample(piece.to_local(q))
				if g < 0.0:
					left = minf(left, g)
	return left


# Linea di taglio della sega: prima di cliccare il piano che userà la lama
# (verticale, di fronte a te), durante il taglio quello bloccato al clic. In
# vista ortogonale si vede come una striscia dritta larga quanto il taglio.
func _place_saw_guide() -> void:
	if current != SAW or (_saw.is_empty() and not _hit):
		_saw_guide.visible = false
		return
	var r: Vector3
	var u: Vector3
	var p: Vector3
	var front := -INF # mentre si sega la linea copre solo il tratto ancora da tagliare
	_saw_guide_mat.albedo_color = Color(PREVIEW_READY, SAW_GUIDE_ALPHA if _saw.is_empty() else SAW_GUIDE_ALPHA_CUT)
	if _saw.is_empty():
		var axes := _saw_axes(_hit_pos)
		r = axes[0]
		u = axes[1]
		p = _hit_pos
		# vicino al solco di prima la striscia ci si aggancia: il clic riprende quel taglio
		if _kerf_continues(_saw_plane_local(_hit_pos)):
			r = (piece.global_transform.basis * _kerf["r"]).normalized()
			u = (piece.global_transform.basis * _kerf["f"]).normalized()
			p = piece.to_global(_kerf["p0"])
			front = float(_kerf["depth"])
	else:
		r = (piece.global_transform.basis * _saw["r"]).normalized()
		u = (piece.global_transform.basis * _saw["f"]).normalized()
		p = piece.to_global(_saw["p0"])
		front = float(_saw["depth"])
	var w := r.cross(u).normalized()
	# la striscia è una riga solo se il piano è visto di taglio: girando il pezzo
	# diventerebbe una fascia larga che copre il legno, quindi sfuma e sparisce
	var edge_on := clampf(1.0 - absf(r.dot(camera.global_transform.basis.z)) * 4.0, 0.0, 1.0)
	if edge_on <= 0.0:
		_saw_guide.visible = false
		return
	_saw_guide_mat.albedo_color.a *= edge_on
	# la striscia copre solo l'ingombro del pezzo, non tutto il banco
	var c := piece.global_position
	var ext := piece.half_extents()
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for sx: float in [-1.0, 1.0]:
		for sy: float in [-1.0, 1.0]:
			for sz: float in [-1.0, 1.0]:
				var q := piece.to_global(Vector3(sx * ext.x, sy * ext.y, sz * ext.z)) - c
				var k := Vector2(q.dot(u), q.dot(w))
				lo = lo.min(k)
				hi = hi.max(k)
	if front > -INF:
		lo.x = maxf(lo.x, (p - c).dot(u) + front)
		if lo.x >= hi.x:
			_saw_guide.visible = false
			return
	var mid := (lo + hi) * 0.5
	var span := hi - lo + Vector2(0.004, 0.01)
	var b := Basis(r, u * span.x, w * span.y)
	_saw_guide.global_transform = Transform3D(b, c + r * r.dot(p - c) + u * mid.x + w * mid.y)
	_saw_guide.visible = true


# Direzione del taglio: durante la passata quella vera (per il coltello la linea
# bloccata), prima di cliccare quella prevista dal movimento del mouse; senza
# movimento recente il taglio va lontano da te.
func _current_cut_dir(n: Vector3) -> Vector3:
	var d := Vector3.ZERO
	if _stroke_active:
		d = _stroke_dir
		if _is_straight() and _line_dir != Vector3.ZERO:
			d = (piece.global_transform.basis * _line_dir).normalized()
	if d == Vector3.ZERO:
		d = _hover_dir if _hover_dir != Vector3.ZERO else -camera.global_transform.basis.z
	if camera.ortho and _is_straight():
		# in ortogonale il taglio va sempre lungo lo schermo (mai "dentro" la visuale):
		# sul profilo segue il contorno, sulla faccia segue il mouse
		var v := camera.global_transform.basis.z
		d -= v * d.dot(v)
		if d.length_squared() < 1e-8:
			d = n.cross(v) if absf(n.dot(v)) < 0.9 else -camera.global_transform.basis.y
	return _perp(d, n)


# Impronta della lama (dove toglie legno) e freccia (dove va il taglio),
# disegnate sul piano XZ: X = larghezza, Z = direzione del taglio.
func _make_preview(width: float, rounded: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw := width * 0.5
	var y := 0.0003
	var fill := Color(1.0, 1.0, 1.0, 0.35)
	var line := Color(1.0, 1.0, 1.0, 0.95)
	# impronta della lama, in scala vera, con il bordo ben visibile
	var b := 0.0008
	_tri(st, Vector3(-hw, y, -0.006), Vector3(hw, y, -0.006), Vector3(hw, y, 0.003), fill)
	_tri(st, Vector3(-hw, y, -0.006), Vector3(hw, y, 0.003), Vector3(-hw, y, 0.003), fill)
	for side in [-1.0, 1.0]:
		var x0: float = side * hw
		var x1: float = side * (hw + b)
		_tri(st, Vector3(x0, y, -0.006), Vector3(x1, y, -0.006), Vector3(x1, y, 0.003), line)
		_tri(st, Vector3(x0, y, -0.006), Vector3(x1, y, 0.003), Vector3(x0, y, 0.003), line)
	if rounded:
		# sgorbia: filo a U
		var seg := 12
		for i in seg:
			var a0 := PI * float(i) / seg
			var a1 := PI * float(i + 1) / seg
			var o0 := Vector3(-cos(a0) * hw, y, 0.003 + sin(a0) * hw * 0.7)
			var o1 := Vector3(-cos(a1) * hw, y, 0.003 + sin(a1) * hw * 0.7)
			var i0 := Vector3(-cos(a0) * hw * 0.7, y, 0.003 + sin(a0) * hw * 0.45)
			var i1 := Vector3(-cos(a1) * hw * 0.7, y, 0.003 + sin(a1) * hw * 0.45)
			_tri(st, Vector3(0.0, y, 0.003), i0, i1, fill)
			_tri(st, i0, o0, o1, line)
			_tri(st, i0, o1, i1, line)
	else:
		# coltello: filo dritto
		_tri(st, Vector3(-hw, y, 0.003), Vector3(hw, y, 0.003), Vector3(hw, y, 0.0045), line)
		_tri(st, Vector3(-hw, y, 0.003), Vector3(hw, y, 0.0045), Vector3(-hw, y, 0.0045), line)
	# freccia grande davanti alla lama: dove andrà il taglio
	_tri(st, Vector3(-0.0022, y, 0.009), Vector3(0.0022, y, 0.009), Vector3(0.0022, y, 0.03), line)
	_tri(st, Vector3(-0.0022, y, 0.009), Vector3(0.0022, y, 0.03), Vector3(-0.0022, y, 0.03), line)
	_tri(st, Vector3(-0.009, y, 0.03), Vector3(0.009, y, 0.03), Vector3(0.0, y, 0.045), line)
	return st.commit()


# Anteprima sul profilo (coltelli in ortogonale): X = verso il vuoto, Z = direzione.
# x = 0 è il nuovo contorno dopo la passata, la fascia fino a EDGE_DEPTH è il legno tolto.
func _make_edge_preview() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var fill := Color(1.0, 1.0, 1.0, 0.3)
	var line := Color(1.0, 1.0, 1.0, 0.95)
	var d := EDGE_DEPTH
	_quad_xz(st, 0.0, d, -0.008, 0.004, fill)
	_quad_xz(st, -0.0005, 0.0, -0.012, 0.03, line) # linea del nuovo contorno, anche davanti
	# freccia nella direzione del taglio, appena fuori dal legno
	var ax := d + 0.004
	_quad_xz(st, ax - 0.0011, ax + 0.0011, 0.008, 0.024, line)
	_tri(st, Vector3(ax - 0.0045, 0.0, 0.024), Vector3(ax + 0.0045, 0.0, 0.024), Vector3(ax, 0.0, 0.033), line)
	return st.commit()


func _quad_xz(st: SurfaceTool, x0: float, x1: float, z0: float, z1: float, col: Color) -> void:
	_tri(st, Vector3(x0, 0.0, z0), Vector3(x1, 0.0, z0), Vector3(x1, 0.0, z1), col)
	_tri(st, Vector3(x0, 0.0, z0), Vector3(x1, 0.0, z1), Vector3(x0, 0.0, z1), col)


func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, col: Color) -> void:
	st.set_color(col)
	st.add_vertex(a)
	st.set_color(col)
	st.add_vertex(b)
	st.set_color(col)
	st.add_vertex(c)


# --- Ricciolo sulla lama ----------------------------------------------------------

func _reset_curl() -> void:
	_curl_len = 0.0
	_curl_built = 0.0
	_curl_air = 0.0
	_curl_node.visible = false


func _curl_frame() -> Transform3D:
	var n := _cut_normal()
	var dir := _stroke_dir if _stroke_dir != Vector3.ZERO else _perp(-camera.global_transform.basis.z, n)
	# X = larghezza, Y = normale, Z = indietro rispetto al gesto
	return Transform3D(Basis(dir.cross(n).normalized(), n, -dir), _blade + n * 0.0002)


func _place_curl() -> void:
	if not _stroke_active or not (_is_blade()) or _curl_len < 0.002:
		_curl_node.visible = false
		return
	if _curl_len - _curl_built > 0.0015:
		var dims: Vector2 = ChipSystem.CURL_KINDS[_curl_kind()]
		_curl_node.mesh = ChipSystem.curl_mesh(_curl_len, dims.x, dims.y)
		_curl_node.set_instance_shader_parameter("chip_tint", ChipSystem.lin(_curl_color))
		_curl_built = _curl_len
	_curl_node.global_transform = _curl_frame()
	_curl_node.visible = true


func _detach_curl() -> void:
	if _curl_len >= 0.004:
		var xf := _curl_frame()
		var vel := xf.basis.y * 0.15 + xf.basis.z * 0.08 + Vector3(randf_range(-0.05, 0.05), 0.0, randf_range(-0.05, 0.05))
		chips.spawn_curl_at(_curl_len, _curl_kind(), xf, _curl_color, vel)
	_reset_curl()


func _curl_kind() -> String:
	if current == GOUGE:
		return "g"
	return "d" if current == DRAWKNIFE else "k"


# --- Sega -----------------------------------------------------------------------

## Sega: true = taglio orizzontale sullo schermo, false = verticale (tasto V).
func toggle_saw_dir() -> void:
	if _saw.is_empty():
		saw_horizontal = not saw_horizontal


# Assi del taglio di sega nel mondo: [normale del piano, direzione in cui avanza la lama].
# Verticale: riga verticale sullo schermo, la lama scende dall'alto dello schermo.
# Orizzontale: riga orizzontale sullo schermo, la lama entra dal lato del pezzo
# più vicino al cursore e va verso l'altro.
# In entrambi i casi la lama avanza lungo la riga sullo schermo e il fronte del
# taglio è parallelo alla visuale: il pezzo viene tagliato per tutto lo spessore
# man mano, e il solco che si vede è dritto fino in fondo (prima scendeva verso
# il pavimento, cioè di sbieco nello spessore, e la fine del solco era storta).
func _saw_axes(at: Vector3) -> Array:
	var cb := camera.global_transform.basis
	if saw_horizontal:
		var side := cb.x.dot(at - piece.global_position)
		return [cb.y.normalized(), -cb.x.normalized() if side >= 0.0 else cb.x.normalized()]
	var r := Vector3(cb.x.x, 0.0, cb.x.z).normalized()
	# in prospettiva (pezzo visto inclinato sul banco) la lama scende a piombo, come
	# una sega vera; in ortogonale lungo la riga dello schermo
	return [r, _perp(-cb.y if camera.ortho else Vector3.DOWN, r)]


# Piano di taglio nel pezzo per il punto `at` (mondo): [p0, normale, avanzamento,
# colpi] in coordinate locali. Le direzioni sono riferite alla posa che il pezzo
# sta raggiungendo: se si clicca mentre il pezzo finisce di girare (dopo una
# vista o una freccia) il taglio resta comunque dritto sullo schermo.
func _saw_plane_local(at: Vector3) -> Array:
	var axes := _saw_axes(at)
	var r: Vector3 = axes[0] # normale del piano di taglio
	var f: Vector3 = axes[1] # dove avanza il taglio
	var u := r.cross(f).normalized() # direzione dei colpi di sega
	var gt: Transform3D = piece.goal_transform()
	var gi: Basis = gt.basis.orthonormalized().transposed()
	return [piece.global_transform.affine_inverse() * at,
			(gi * r).normalized(), (gi * f).normalized(), (gi * u).normalized()]


# L'ultimo taglio di sega si può riprendere se il pezzo non è stato girato, la
# storia non è tornata indietro e si clicca vicino al solco: la lama rientra nel
# suo taglio invece di aprirne uno nuovo accanto (come una sega vera).
func _kerf_continues(plane: Array) -> bool:
	if _kerf.is_empty() or int(_kerf["serial"]) != piece.history_serial():
		return false
	# un taglio che ha già attraversato il pezzo è finito: cliccare sulla faccia
	# segata vuol dire cominciarne un altro
	if bool(_kerf["checked"]):
		return false
	var kr: Vector3 = _kerf["r"]
	var kf: Vector3 = _kerf["f"]
	var off := (plane[0] as Vector3) - (_kerf["p0"] as Vector3)
	if absf(off.dot(kr)) >= KERF_SNAP:
		return false
	# stessa vista (piano parallelo) oppure, dopo aver girato il pezzo, un clic
	# dentro il solco già fatto: la lama rientra nel taglio com'era
	var same_view := absf(kr.dot(plane[1])) > 0.9995 and kf.dot(plane[2]) > 0.99
	return same_view or off.dot(kf) <= float(_kerf["depth"]) + 0.004


## true mentre si sega: si può girare il pezzo per guardare il taglio (il piano
## resta attaccato al pezzo), ma non riavvolgere.
func is_sawing() -> bool:
	return _pressing and current == SAW


func _start_saw() -> void:
	var plane := _saw_plane_local(_hit_pos)
	var p0: Vector3 = plane[0]
	var lf: Vector3 = plane[2]
	var depth := 0.0
	var cut := 0.0
	if _kerf_continues(plane):
		# stesso piano, stessa profondità: si riprende da dove ci si era fermati
		plane = [_kerf["p0"], _kerf["r"], _kerf["f"], _kerf["u"]]
		p0 = plane[0]
		lf = plane[2]
		depth = _kerf["depth"]
		cut = _kerf["cut"]
	else:
		# il taglio parte dal punto più alto del pezzo, così lo attraversa tutto
		var ext := piece.half_extents()
		var start := INF
		for sx in [-1.0, 1.0]:
			for sy in [-1.0, 1.0]:
				for sz in [-1.0, 1.0]:
					start = minf(start, (Vector3(sx * ext.x, sy * ext.y, sz * ext.z) - p0).dot(lf))
		depth = minf(start, -0.002)
	piece.begin_stroke()
	_stroke_active = true
	_saw = {
		"p0": p0,
		"r": plane[1],
		"f": lf,
		"u": plane[3],
		"depth": depth,
		"travel": 0.0,
		"cut": cut,
		"idle": 0.0,
		"checked": false,
		"h": saw_horizontal,
	}
	sfx.play("tap", -8.0)


func _drag_saw(relative: Vector2) -> void:
	if _saw.is_empty():
		return
	# si sega muovendo il mouse lungo la linea di taglio
	# conta ogni movimento: dopo aver girato il pezzo la linea sullo schermo può
	# essere orientata in qualunque modo
	var along := relative.x if bool(_saw["h"]) else relative.y
	var amount := relative.length()
	if amount <= 0.0:
		return
	_saw["travel"] += along
	var d0: float = _saw["depth"]
	# finché la lama è ancora in aria scende più in fretta
	var cut: float = _saw["cut"]
	var d1 := d0 + amount * SAW_RATE * (6.0 if cut <= 0.0 else 1.0)
	var p0: Vector3 = _saw["p0"]
	var lf: Vector3 = _saw["f"]
	var vol := piece.carve_slab(p0 + lf * ((d0 + d1) * 0.5), _saw["r"], lf, _saw["u"],
			piece.voxel_size * 0.9, (d1 - d0) * 0.5 + 0.0002, 0.35)
	_saw["depth"] = d1
	_saw["cut"] = cut + vol
	chips.dust_at(piece.to_global(p0), vol > 0.0)
	_sound_accum += amount
	if _sound_accum > 70.0 and vol > 0.0:
		_sound_accum = 0.0
		sfx.play("saw", -5.0)
	if vol > 0.0:
		_saw["idle"] = 0.0
	elif cut > 0.0:
		# la lama non trova più legno: il taglio ha attraversato il pezzo
		_saw["idle"] += amount
		if _saw["idle"] > 90.0 and not _saw["checked"]:
			_saw["checked"] = true
			piece.request_component_check()


func _end_saw() -> void:
	# il controllo delle parti staccate lo fa piece.end_stroke() al rilascio
	if _saw.is_empty():
		return
	_kerf = _saw.duplicate()
	_kerf["serial"] = piece.history_serial()
	# il cursore torna sul solco: segando si sposta un po' di lato, così il
	# prossimo clic riprende lo stesso taglio
	var a := camera.unproject_position(piece.to_global(_saw["p0"]))
	var gb := piece.global_transform.basis
	var dir := Vector2.ZERO
	for v: Vector3 in [_saw["f"], _saw["u"]]:
		var d := camera.unproject_position(piece.to_global(_saw["p0"]) + (gb * v).normalized() * 0.05) - a
		if d.length() > dir.length():
			dir = d
	_saw = {}
	if dir.length() > 1.0 and get_viewport() != null:
		dir = dir.normalized()
		var to := a + dir * dir.dot(_pointer - a)
		if to.distance_to(_pointer) > 1.0 and to.distance_to(_pointer) < 120.0:
			_pointer = to
			get_viewport().warp_mouse(to)


# --- Raschietto -------------------------------------------------------------------

# Ogni 2,5 mm di strofinata il raschietto abbassa la superficie sotto di sé di
# un velo uniforme: segue le curve (concave e convesse), serve per gli ultimi decimi.
func _scrape_step() -> void:
	if not _stroke_active or not _hit:
		return
	if _hit_pos.distance_to(_scrape_last) < 0.0025:
		return
	_scrape_last = _hit_pos
	var depth := SCRAPE_DEPTH_FINE if _fine else SCRAPE_DEPTH
	var vol := piece.scrape(piece.to_local(_hit_pos), SCRAPE_RADIUS, depth)
	_cutting_now = vol > 0.0
	if vol > 0.0:
		chips.dust_at(_hit_pos + _hit_normal * 0.002, true)
		_sound_accum += 0.0015
		if _sound_accum > 0.006:
			_sound_accum = 0.0
			sfx.play("banco_raschietto", -14.0)


## Raschietto: quanto andrebbe dentro la forma passando qui (m, negativo =
## consuma la forma). NAN se la sagoma è spenta o il cursore è fuori dal pezzo.
func scrape_left_at(sp: Vector2) -> float:
	if piece.guide_mode == WoodPiece.GUIDE_OFF or not piece.guide_ready:
		return NAN
	var res := piece.raycast(camera.project_ray_origin(sp), camera.project_ray_normal(sp))
	if res.is_empty():
		return NAN
	var f := _fine if _stroke_active else fine
	return -piece.scrape(piece.to_local(res["position"]), SCRAPE_RADIUS, SCRAPE_DEPTH_FINE if f else SCRAPE_DEPTH, true)


# Anello piatto (impronta del raschietto) sul piano XZ.
func _make_disk(r: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var fill := Color(1.0, 1.0, 1.0, 0.25)
	var line := Color(1.0, 1.0, 1.0, 0.95)
	var seg := 24
	for i in seg:
		var a0 := TAU * i / seg
		var a1 := TAU * (i + 1) / seg
		var o0 := Vector3(cos(a0), 0.0, sin(a0))
		var o1 := Vector3(cos(a1), 0.0, sin(a1))
		_tri(st, Vector3(0.0, 0.0003, 0.0), o0 * r + Vector3.UP * 0.0003, o1 * r + Vector3.UP * 0.0003, fill)
		_tri(st, o0 * r, o0 * (r + 0.0007), o1 * (r + 0.0007), line)
		_tri(st, o0 * r, o1 * (r + 0.0007), o1 * r, line)
	return st.commit()


# --- Carta vetrata --------------------------------------------------------------

func _sand_step(delta: float) -> void:
	_sand_timer += delta
	_sand_sound -= delta
	if _sand_timer < 1.0 / 30.0:
		return
	_sand_timer = 0.0
	if not (_hit and _sand_moved):
		chips.dust_at(Vector3.ZERO, false)
		return
	_sand_moved = false
	if not _stroke_active:
		piece.begin_stroke()
		_stroke_active = true
	var inv := piece.global_transform.affine_inverse()
	var g: Array = GRITS[grit]
	piece.sand(inv * _hit_pos, g[0], g[1], g[2], g[3], g[4])
	chips.dust_at(_hit_pos + _hit_normal * 0.002, true)
	if _sand_sound <= 0.0:
		_sand_sound = 0.2
		sfx.play("sand", -14.0)


# --- Modello 3D dell'attrezzo --------------------------------------------------

func _place_model(delta: float) -> void:
	var m := _models[current]
	var cb := camera.global_transform.basis
	var target := Transform3D()
	if current == SAW and not _saw.is_empty():
		var gb := piece.global_transform.basis
		var f: Vector3 = (gb * _saw["f"]).normalized()
		var r: Vector3 = (gb * _saw["r"]).normalized()
		var u: Vector3 = (gb * _saw["u"]).normalized()
		var p0 := piece.to_global(_saw["p0"])
		var depth := maxf(float(_saw["depth"]), 0.0)
		# manico verso di te, denti verso il basso, lama nel piano di taglio
		target.basis = Basis(-u, -f, -r)
		target.origin = p0 + f * depth + u * sin(float(_saw["travel"]) * 0.025) * 0.04
	elif _stroke_active and (_is_blade()):
		target = _pose_on_surface(cb, _blade, _cut_normal())
	elif _ortho_straight() and not _hover_edge.is_empty():
		target = _pose_on_surface(cb, _hover_edge["p"], _hover_edge["n"])
	elif _hit:
		var hn := _hit_normal
		if _ortho_straight():
			hn = cb.z
		elif (_is_blade()) and _hover_fit_n != Vector3.ZERO:
			hn = _hover_fit_n
		target = _pose_on_surface(cb, _hit_pos, hn)
	else:
		# attrezzo "in mano", sotto il cursore
		var from := camera.project_ray_origin(_pointer)
		var dir := camera.project_ray_normal(_pointer)
		target.origin = from + dir * 0.3
		target.basis = cb * Basis(Vector3.RIGHT, deg_to_rad(-50.0))
	var t := 1.0 - exp(-delta * 30.0)
	m.global_transform = m.global_transform.interpolate_with(target, t)


func _pose_on_surface(cb: Basis, pos: Vector3, n: Vector3) -> Transform3D:
	var t := Transform3D()
	match current:
		AXE, CHISEL:
			var d := _strike_dir()
			var y := -d
			# ascia: manico verso destra; scalpello: lama vista di piatto
			var x := _perp(cb.x, y) if current == AXE else _perp(cb.z, y)
			t.basis = Basis(x, y, x.cross(y).normalized())
			var lift := 0.06 * _charge if current == AXE else 0.0
			t.origin = pos - d * (0.012 * _kick + lift + 0.0005)
		KNIFE:
			# come nell'intaglio vero: filo di traverso al taglio, lama quasi
			# coricata sulla superficie (dorso un po' sollevato, dietro al filo),
			# manico di lato verso destra. Il punto di taglio è vicino alla punta.
			var s := _current_cut_dir(n)
			var across := n.cross(s).normalized()
			# manico verso destra o verso di te (mai verso il fondo, dove sembra in piedi)
			if across.dot(cb.x) + across.dot(cb.z) * 0.8 < 0.0:
				across = -across
			if camera.ortho and absf(n.dot(cb.z)) < 0.5:
				# sul profilo il filo attraversa lo spessore (verso di te): il manico
				# si inclina indietro e fuori dal legno, così si vede di tre quarti
				across = (cb.z * 0.75 + n * 0.45 - s * 0.45).normalized()
			var x := (across + n * 0.22).normalized() # dalla punta verso il manico
			var y := _perp(-s + n * 0.3, x) # dal filo verso il dorso
			t.basis = Basis(x, y, x.cross(y).normalized())
			t.origin = pos - x * 0.012
		GOUGE:
			var s := _current_cut_dir(n)
			var y := (n * 0.55 - s * 0.45 + cb.x * 0.3).normalized()
			var x := _perp(cb.z, y)
			t.basis = Basis(x, y, x.cross(y).normalized())
			t.origin = pos
		DRAWKNIFE:
			# lama di traverso rispetto al gesto, manici che vengono verso chi tira
			var s := _current_cut_dir(n)
			var x := _perp(n.cross(s), n)
			if x.dot(cb.x) < 0.0:
				x = -x
			var y := _perp(n * 0.8 - s * 0.6, x)
			t.basis = Basis(x, y, x.cross(y).normalized())
			t.origin = pos
		SAW:
			var axes := _saw_axes(pos)
			var r: Vector3 = axes[0]
			var f: Vector3 = axes[1]
			t.basis = Basis(-r.cross(f).normalized(), -f, -r)
			t.origin = pos
		SAND:
			var x := _perp(cb.x, n)
			t.basis = Basis(x, n, x.cross(n).normalized())
			t.origin = pos + n * 0.0006 + x * sin(_scrub_phase) * 0.004
		SCRAPER:
			# lama di acciaio inclinata in avanti, il filo appoggiato alla superficie
			var x := _perp(cb.x, n)
			var y := (n * 0.6 + cb.z * 0.5 - x.cross(n).normalized() * 0.2).normalized()
			y = _perp(y, x)
			t.basis = Basis(x, y, x.cross(y).normalized())
			t.origin = pos + n * 0.0003
	return t


# Componente di v perpendicolare a n (normalizzata), con un ripiego sicuro.
func _perp(v: Vector3, n: Vector3) -> Vector3:
	var p := v - n * v.dot(n)
	if p.length_squared() < 1e-10:
		p = n.cross(Vector3.UP)
		if p.length_squared() < 1e-10:
			p = n.cross(Vector3.RIGHT)
	return p.normalized()
