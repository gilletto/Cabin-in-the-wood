extends Node
## Combustione: il bilancio di calore che fa vivere il fuoco.
##
## Tutto quello che si vede (chi prende fuoco, chi si spegne, le braci, i
## crolli) nasce da un bilancio per toppa di superficie (in firewood.gd) con i
## flussi che arrivano da fuori, calcolati qui per TRATTO di ciocco (~4 cm):
## - irraggiamento reciproco tra tratti di ciocchi diversi con fattori di vista
##   (cilindri vicini si "vedono" e si scaldano: un ciocco da solo perde il
##   suo calore verso la stanza, due o tre si tengono accesi a vicenda);
## - fiamme e gas caldi che salgono (pennacchio): scaldano i ciocchi sopra;
## - il letto di braci sotto, l'accendifuoco, le pareti del focolare calde.
## Nessun calcolo toppa×toppa: i costi crescono col numero di tratti.
##
## Il tempo: 1 s di gioco a velocità 1x = PACE secondi "veri" di fuoco, poi
## time_scale (1..30) accelera ancora. Il passo è implicito (stabile): con
## tanti ciocchi ognuno avanza a turno (ogni 2-10 tick, col suo dt accumulato)
## per stare nel budget di CPU.

signal event(kind: String, pos: Vector3, strength: float)

const Firewood := preload("res://scripts/fire/firewood.gd")

const SEGW := 14
const NA := 8
const PACE := 6.0
const TICK := 0.1
const MAX_SUB_DT := 30.0      # s fisici per sottopasso a 1x-5x (il passo è implicito)
const SUB_BUDGET := 4         # sottopassi del bilancio per tick, oltre si allunga il passo
const PATCH_BUDGET := 110     # toppe aggiornate per tick (oltre si va a turno)
const MAX_STRIDE := 10
const MAX_LAG_S := 50.0       # s di fuoco al massimo tra due passi dello stesso ciocco (a 10x)
const EV_HOLD := 1.0          # s di gioco: uno stato di fiamma deve durare tanto per diventare un evento
const EV_REIGNITE := 3.0      # s di gioco: un ciocco appena spento non "riesplode" in un'accensione
const BUDGET_MS := 1.5        # ms per tick che la combustione si concede
const T_AMB := 20.0
const SIG := 5.670e-8
const PAIR_RANGE := 0.3       # m oltre i raggi: più in là due tratti non si scambiano quasi nulla
const K_VF := 0.18            # taratura: cilindri paralleli a contatto → F ≈ 0.18 (Incropera)
const Q_PLUME := 24000.0      # W/m² dalle fiamme che salgono da un tratto pieno
const PLUME_MAX := 32000.0    # tante fiamme insieme non scaldano più di così (immersione nella fiamma)
const PLUME_REF := 900.0      # W di un tratto (4 cm) che brucia bene
const PLUME_H := 0.16         # m: scala di altezza delle fiamme dei singoli tratti
const Q_PILOT := 33000.0      # W/m² dentro la fiamma dell'accendifuoco (a piena potenza)
const VENT_KW := 40.0         # kW di fiamme oltre i quali l'aria del focolare non basta più
const MAX_EMITTERS := 48
const MAX_NB := 12            # vicini per tratto nello scambio di calore
const MAX_OBSTACLES := 24
const UP := Vector3.UP

@export var vigor := 1.0
@export var auto_register := true
@export var adaptive_budget := true   ## allarga il turno se il tick supera BUDGET_MS

var time_scale := 1.0
var logs: Array = []
var bed: Node3D = null
var game_time := 0.0          # s di gioco (non accelerati)
var sim_time := 0.0           # s "veri" di fuoco simulati
var last_tick_ms := 0.0
var avg_tick_ms := 0.0
var t_wall := T_AMB           # pareti del focolare

var _acc := 0.0
var _tick_n := 0
var _stride := 1
var _pilots: Array = []
var _layout_dirty := true
var _pairs_dirty := true
var _pairs_t := -10.0
var _scan_t := 0.0
var _G := 0
var _seg_off := PackedInt32Array()
var _sg := PackedFloat32Array()
var _E := PackedFloat32Array()
var _PS := PackedFloat32Array()
var _nb_beg := PackedInt32Array()
var _nb_idx := PackedInt32Array()
var _nb_F := PackedFloat32Array()
var _nb_dir := PackedVector3Array()
var _nb_pw := PackedFloat32Array()
var _emitters: Array = []
var _hrr_kw := 0.0
var _hrr_raw := 0.0
var _centroid := Vector3.ZERO
var _glow := 0.0
var _lit_flames := false
var _info := {}               # per ciocco: stato per gli eventi
var _pair_xf := {}            # per ciocco: posa all'ultimo calcolo dei fattori di vista
var _rng := RandomNumberGenerator.new()
var _vent := 1.0              # 0.5..1: fuochi troppo grandi per l'aria che entra
var _bed_dt := 0.0
var _tune_t := 0.0
var _stride_bias := 0
var _pilot_cache: Array = []
var _noflame_t := 0.0         # s di gioco senza fiamme (per l'evento di spegnimento generale)
var prof := {}


func _ready() -> void:
	_rng.randomize()


# ================================================================= API

func register_log(lg: Node) -> void:
	if lg == null or not is_instance_valid(lg) or logs.has(lg) or not lg.has_method("thermal_step"):
		return
	logs.append(lg)
	if not lg.is_connected("split", _on_split):
		lg.connect("split", _on_split)
	lg.connect("crumbled", _on_crumbled.bind(lg))
	_info.erase(lg.get_instance_id())
	var inf := _info_of(lg)
	inf.fl = lg.flaming_count > 0
	inf.fl_ev = inf.fl
	_layout_dirty = true


func unregister_log(lg: Node) -> void:
	if logs.has(lg):
		logs.erase(lg)
		_layout_dirty = true
	if is_instance_valid(lg):
		_info.erase(lg.get_instance_id())
		for c in lg.get_signal_connection_list("crumbled"):
			if (c.callable as Callable).get_object() == self:
				lg.disconnect("crumbled", c.callable)


func set_ember_bed(b: Node3D) -> void:
	bed = b


## Accendifuoco: calore forte e locale con la sua fiammella, per duration_s
## secondi di gioco a velocità 1x.
func ignite_pilot(world_pos: Vector3, power_kw := 2.0, duration_s := 100.0) -> void:
	_pilots.append({"pos": world_pos, "kw": power_kw, "life": duration_s * PACE, "age": 0.0})
	event.emit("ignite", world_pos, 0.4)


func set_time_scale(s: float) -> void:
	time_scale = clampf(s, 0.0, 30.0)


func emitters() -> Array:
	return _emitters


func obstacles() -> Array:
	var list: Array = []
	for lg in logs:
		if not is_instance_valid(lg):
			continue
		var ax: Array = lg.axis_world()
		list.append({"a": ax[0], "b": ax[1], "radius": lg.radius_avg(),
				"d": ((ax[0] + ax[1]) * 0.5).distance_squared_to(_centroid)})
	if list.size() > MAX_OBSTACLES:
		list.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return float(x.d) < float(y.d))
		list.resize(MAX_OBSTACLES)
	for o in list:
		o.erase("d")
	return list


## Calore liberato (kW "veri", non accelerati), smorzato.
func hrr_kw() -> float:
	return _hrr_kw


func flame_centroid() -> Vector3:
	return _centroid


func ember_glow() -> float:
	return _glow


func is_lit() -> bool:
	return _lit_flames or not _pilots.is_empty() or _glow > 0.03


## Accendifuochi ancora accesi: [{pos, power (0..1), remaining (s di gioco a 1x)}].
func pilot_list() -> Array:
	var out: Array = []
	for p in _pilots:
		out.append({"pos": p.pos, "power": _pilot_env(p), "remaining": (float(p.life) - float(p.age)) / PACE})
	return out


func debug_text() -> String:
	var nfl := 0
	var nglow := 0
	for lg in logs:
		if not is_instance_valid(lg):
			continue
		if lg.flaming_count > 0:
			nfl += 1
		elif lg.glow_area > 1e-4:
			nglow += 1
	var t := "Fuoco t=%.0fs x%.0f  %.1f kW  fiamme %d/%d  braci-ciocchi %d  bagliore %.2f  pareti %.0f°C  %.2f ms (turno %d)" % [
		game_time, time_scale, _hrr_kw, nfl, logs.size(), nglow, _glow, t_wall, avg_tick_ms, _stride]
	if bed != null and is_instance_valid(bed) and bed.has_method("debug_text"):
		t += "\n" + String(bed.call("debug_text"))
	if not _pilots.is_empty():
		t += "\naccendifuoco %.0f s" % ((float(_pilots[0].life) - float(_pilots[0].age)) / PACE)
	return t


## Rapporto per i test: una riga per ciocco.
func log_lines() -> String:
	var s := ""
	for lg in logs:
		if is_instance_valid(lg):
			s += "    %-26s %s\n" % [String(lg.params.get("species", "")) + "/" + String(lg.params.get("kind", "")) + "#" + str(lg.get_instance_id() % 1000), lg.state_summary()]
	return s


func prof_text() -> String:
	var s := ""
	for k in prof:
		s += "%s %.0f  " % [k, prof[k]]
	return s


# ================================================================= tick

func _process(delta: float) -> void:
	_acc += delta
	if _acc < TICK:
		return
	_acc = minf(_acc - TICK, TICK)
	tick(TICK)


## Un tick della combustione (dt_game secondi di gioco).
func tick(dt_game: float) -> void:
	var t0 := Time.get_ticks_usec()
	game_time += dt_game
	_tick_n += 1
	if auto_register:
		_scan_t -= dt_game
		if _scan_t <= 0.0:
			_scan_t = 1.0
			for n in get_tree().get_nodes_in_group("firewood"):
				# le decorazioni (ciocchi fermi nella sacca, senza collisioni) non bruciano
				if not logs.has(n) and not (n is RigidBody3D and ((n as RigidBody3D).freeze or (n as RigidBody3D).collision_layer == 0)):
					register_log(n)
	_clean_logs()
	if _layout_dirty:
		_rebuild_layout()
	var dt_phys := dt_game * PACE * time_scale
	# chi si è mosso? (geometria nel mondo, cenere che cade)
	var moved := false
	var active_patches := 0
	for lg in logs:
		# un ciocco addormentato (fermo) non si è mosso: niente da rifare
		if not lg.sleeping:
			lg.refresh_world()
			if _moved_since_pairs(lg):
				moved = true
			_motion_effects(lg, dt_game)
		if not lg.dormant:
			active_patches += (lg.active as PackedInt32Array).size()
	_prof_add("world", t0)
	var tp := Time.get_ticks_usec()
	if _pairs_dirty or (moved and game_time - _pairs_t > 1.0):
		_build_pairs()
	_prof_add("pairs", tp)
	tp = Time.get_ticks_usec()
	# a turno: con molte toppe ogni ciocco avanza ogni _stride tick col suo dt accumulato
	# e se la CPU non basta (macchina lenta) si allarga il turno: il passo implicito lo regge
	_tune_t += dt_game
	if _tune_t >= 1.0 and adaptive_budget:
		_tune_t = 0.0
		if avg_tick_ms > BUDGET_MS * 0.9 and _stride_bias < MAX_STRIDE:
			_stride_bias += 1
		elif avg_tick_ms < BUDGET_MS * 0.5 and _stride_bias > 0:
			_stride_bias -= 1
	_stride = clampi(ceili(float(active_patches) / PATCH_BUDGET) + _stride_bias, 1, MAX_STRIDE)
	# a tempo accelerato un turno lungo vuol dire minuti di fuoco tra due passi di
	# un ciocco: vedrebbe i vicini com'erano minuti prima e si spegnerebbero a vicenda
	# (a 30x il ritardo ammesso cresce un po': il turno minimo di 2 costerebbe
	# troppo, e i ciocchi si vedono comunque entro ~1.5 s di gioco)
	var max_lag := MAX_LAG_S * clampf(sqrt(time_scale / 10.0), 1.0, 1.4)
	if dt_phys > 0.0:
		_stride = mini(_stride, maxi(2, floori(max_lag / dt_phys)))
	# il passo implicito regge sottopassi più lunghi a tempo accelerato: così il
	# costo per tick non cresce con la velocità del tempo
	var max_sub := MAX_SUB_DT * clampf(time_scale / 5.0, 1.0, 3.0)
	var subs_done := 0
	var stepped: Array = []
	if dt_phys > 0.0:
		var tq := Time.get_ticks_usec()
		_gather_emission()
		var vig := vigor * _vent
		var bed_ok := bed != null and is_instance_valid(bed)
		_pilot_cache = _pilot_params()
		_prof_add("t_static", tq)
		for li in logs.size():
			var lg = logs[li]
			lg.pending_dt += dt_phys
			var inf: Dictionary = _info_of(lg)
			inf.acc = float(inf.acc) + dt_game
			if (_tick_n + li) % _stride != 0:
				continue
			var pend: float = lg.pending_dt
			var dtg: float = inf.acc
			inf.acc = 0.0
			lg.pending_dt = 0.0
			tq = Time.get_ticks_usec()
			_fill_static_terms_for(li)
			_fill_rad_terms_for(li)
			_prof_add("t_rad", tq)
			if lg.dormant and not _has_input(li):
				if float(inf.hrr) > 0.0 or bool(inf.fl):
					_log_after(lg, dtg)
				continue
			tq = Time.get_ticks_usec()
			var nsub := maxi(1, ceili(pend / max_sub))
			# tetto ai sottopassi per tick: oltre, i ciocchi che restano fanno un
			# passo solo (più lungo) invece di far sforare il tick
			if subs_done + nsub > SUB_BUDGET:
				nsub = maxi(1, SUB_BUDGET - subs_done)
			subs_done += nsub
			var h := pend / nsub
			for sub in nsub:
				lg.thermal_step(h, _sg, _seg_off[li], vig)
			stepped.append(lg)
			_log_after(lg, dtg)
			_prof_add("t_kernel", tq)
		tq = Time.get_ticks_usec()
		if bed_ok:
			# il letto cambia lentamente: apporti dai ciocchi e un passo ogni tre tick
			_bed_dt += dt_phys
			if _tick_n % 3 == 0:
				bed.call("begin_inputs")
				_bed_inputs()
				var nb := maxi(1, ceili(_bed_dt / MAX_SUB_DT))
				for sub in nb:
					_bed_step(_bed_dt / nb)
				_bed_dt = 0.0
		_prof_add("t_bed", tq)
		_age_pilots(dt_phys)
		sim_time += dt_phys
		_update_wall(dt_phys)
	_prof_add("thermal", tp)
	tp = Time.get_ticks_usec()
	_after_step(dt_game)
	_prof_add("after", tp)
	tp = Time.get_ticks_usec()
	for lg in stepped:
		lg.update_state_texture()
	_prof_add("tex", tp)
	tp = Time.get_ticks_usec()
	for lg in logs.duplicate():
		if is_instance_valid(lg):
			lg.maintain(game_time, time_scale)
	_prof_add("maintain", tp)
	last_tick_ms = (Time.get_ticks_usec() - t0) * 0.001
	avg_tick_ms = lerpf(avg_tick_ms, last_tick_ms, 0.1)


func _prof_add(k: String, since: int) -> void:
	prof[k] = float(prof.get(k, 0.0)) + (Time.get_ticks_usec() - since) * 0.001


func _clean_logs() -> void:
	var keep: Array = []
	for lg in logs:
		if is_instance_valid(lg) and not lg.is_queued_for_deletion() and lg.is_inside_tree():
			keep.append(lg)
	if keep.size() != logs.size():
		logs = keep
		_layout_dirty = true


func _rebuild_layout() -> void:
	_layout_dirty = false
	_seg_off.resize(logs.size())
	var g := 0
	for li in logs.size():
		_seg_off[li] = g
		g += int(logs[li].ns)
	_G = g
	_sg.resize(g * SEGW)
	_sg.fill(0.0)
	_E.resize(g)
	_E.fill(0.0)
	_PS.resize(g)
	_PS.fill(0.0)
	_pairs_dirty = true


func _moved_since_pairs(lg) -> bool:
	var id: int = lg.get_instance_id()
	var xf: Transform3D = lg.global_transform
	if not _pair_xf.has(id):
		return true
	var old: Transform3D = _pair_xf[id]
	return old.origin.distance_squared_to(xf.origin) > 0.004 * 0.004 or old.basis.x.dot(xf.basis.x) < 0.9995 \
			or old.basis.y.dot(xf.basis.y) < 0.9995


# Fattori di vista e pesi del pennacchio tra tratti di ciocchi diversi.
# Si rifà solo quando qualcosa si muove (al massimo ~3 volte al secondo).
func _build_pairs() -> void:
	_pairs_dirty = false
	_pairs_t = game_time
	var G := _G
	var nl := logs.size()
	# copie locali (accedere alle proprietà di un nodo per nome costa)
	var wc: Array = []
	var rr: Array = []
	var ar: Array = []
	var ax: Array = []
	var sl := PackedFloat32Array()
	var cen := PackedVector3Array()
	var half := PackedFloat32Array()
	sl.resize(nl)
	cen.resize(nl)
	half.resize(nl)
	for li in nl:
		var lg = logs[li]
		_pair_xf[lg.get_instance_id()] = lg.global_transform
		var w: PackedVector3Array = lg.seg_wc
		wc.append(w)
		rr.append(lg.seg_r)
		ar.append(lg.seg_area)
		ax.append(lg.axis_dir)
		sl[li] = lg.log_length / lg.ns
		cen[li] = (w[0] + w[w.size() - 1]) * 0.5
		half[li] = lg.log_length * 0.5 + 0.1
	var idx_l: Array = []
	var f_l: Array = []
	var d_l: Array = []
	var pw_l: Array = []
	idx_l.resize(G)
	f_l.resize(G)
	d_l.resize(G)
	pw_l.resize(G)
	for g in G:
		idx_l[g] = PackedInt32Array()
		f_l[g] = PackedFloat32Array()
		d_l[g] = PackedVector3Array()
		pw_l[g] = PackedFloat32Array()
	for li in nl:
		var wa: PackedVector3Array = wc[li]
		var ra_: PackedFloat32Array = rr[li]
		var aa: PackedFloat32Array = ar[li]
		var ua: Vector3 = ax[li]
		var la_len := sl[li]
		var offa := _seg_off[li]
		for lj in range(li + 1, nl):
			if cen[li].distance_to(cen[lj]) > half[li] + half[lj] + PAIR_RANGE:
				continue
			var wb: PackedVector3Array = wc[lj]
			var rb_: PackedFloat32Array = rr[lj]
			var ab: PackedFloat32Array = ar[lj]
			var ub: Vector3 = ax[lj]
			var lb_len := sl[lj]
			var offb := _seg_off[lj]
			for sa in wa.size():
				if aa[sa] <= 0.0:
					continue
				var pa := wa[sa]
				var ra := maxf(ra_[sa], 0.008)
				for sb in wb.size():
					if ab[sb] <= 0.0:
						continue
					var d := wb[sb] - pa
					var rb := maxf(rb_[sb], 0.008)
					var dist := d.length()
					if dist > PAIR_RANGE + ra + rb or dist < 1e-5:
						continue
					var dir := d / dist
					var D := maxf(dist, ra + rb)
					var inv := K_VF / (PI * D * D)
					var ca_ := absf(dir.dot(ua))
					var cb_ := absf(dir.dot(ub))
					# area che ciascun tratto mostra all'altro (fianco + testa)
					var proj_a := 2.0 * ra * la_len * sqrt(maxf(1.0 - ca_ * ca_, 0.0)) + PI * ra * ra * ca_
					var proj_b := 2.0 * rb * lb_len * sqrt(maxf(1.0 - cb_ * cb_, 0.0)) + PI * rb * rb * cb_
					var f_ab := minf(proj_b * inv, 0.25)
					var f_ba := minf(proj_a * inv, 0.25)
					# pennacchio: fiamme del tratto più basso che lambiscono quello sopra
					var dy := d.y
					var hd := sqrt(d.x * d.x + d.z * d.z)
					var pw_ab := 0.0 # a riceve da b
					var pw_ba := 0.0 # b riceve da a
					if dy > 0.0:
						var tol := ra + 0.025 + 0.3 * dy
						pw_ba = (1.0 - smoothstep(tol, tol + 0.05, hd)) * exp(-maxf(dy - ra - rb, 0.0) / PLUME_H)
					elif dy < 0.0:
						var tol2 := rb + 0.025 - 0.3 * dy
						pw_ab = (1.0 - smoothstep(tol2, tol2 + 0.05, hd)) * exp(-maxf(-dy - ra - rb, 0.0) / PLUME_H)
					# coppie trascurabili: niente vista e niente fiamme che arrivano
					if f_ab < 0.003 and f_ba < 0.003 and pw_ab < 0.02 and pw_ba < 0.02:
						continue
					var ga := offa + sa
					var gb := offb + sb
					var il: PackedInt32Array = idx_l[ga]
					var fla: PackedFloat32Array = f_l[ga]
					var dla: PackedVector3Array = d_l[ga]
					var pla: PackedFloat32Array = pw_l[ga]
					il.append(gb)
					fla.append(f_ab)
					dla.append(dir)
					pla.append(pw_ab)
					var jl: PackedInt32Array = idx_l[gb]
					var flb: PackedFloat32Array = f_l[gb]
					var dlb: PackedVector3Array = d_l[gb]
					var plb: PackedFloat32Array = pw_l[gb]
					jl.append(ga)
					flb.append(f_ba)
					dlb.append(-dir)
					plb.append(pw_ba)
	_nb_beg.resize(G + 1)
	_nb_idx = PackedInt32Array()
	_nb_F = PackedFloat32Array()
	_nb_dir = PackedVector3Array()
	_nb_pw = PackedFloat32Array()
	var tot := 0
	for g in G:
		_nb_beg[g] = tot
		var fl: PackedFloat32Array = f_l[g]
		var il: PackedInt32Array = idx_l[g]
		var dl: PackedVector3Array = d_l[g]
		var pl: PackedFloat32Array = pw_l[g]
		# la somma delle viste non può superare l'emisfero (si conta prima di sfoltire)
		var fsum := 0.0
		for v in fl:
			fsum += v
		var k := 1.0 if fsum <= 0.8 else 0.8 / fsum
		var n := fl.size()
		var keep_min := -1.0
		if n > MAX_NB:
			# solo i vicini che contano di più (vista + fiamme): il costo resta limitato
			var w := PackedFloat32Array()
			w.resize(n)
			for q in n:
				w[q] = fl[q] + pl[q] * 0.1
			var ws := w.duplicate()
			ws.sort()
			keep_min = ws[n - MAX_NB]
			for q in n:
				if w[q] < keep_min:
					continue
				_nb_idx.append(il[q])
				_nb_F.append(fl[q] * k)
				_nb_dir.append(dl[q])
				_nb_pw.append(pl[q])
				tot += 1
		else:
			for q in n:
				fl[q] *= k
			_nb_idx.append_array(il)
			_nb_F.append_array(fl)
			_nb_dir.append_array(dl)
			_nb_pw.append_array(pl)
			tot += n
	_nb_beg[G] = tot


# Accendifuochi accesi: [pos, kW, altezza della fiamma, flusso dentro la fiamma].
func _pilot_params() -> Array:
	var pil: Array = []
	for p in _pilots:
		var env := _pilot_env(p)
		if env > 0.0:
			var kw: float = float(p.kw) * env
			pil.append([p.pos, kw, 0.235 * pow(kw, 0.4) + 0.05, Q_PILOT * pow(kw / 2.0, 0.6)])
	return pil


# Termini di un ciocco che non dipendono dagli altri ciocchi: braci sotto,
# accendifuoco, pareti del focolare.
func _fill_static_terms_for(li: int) -> void:
	var room4 := pow(T_AMB + 273.15, 4.0)
	var box4 := pow(lerpf(T_AMB, t_wall, 0.5) + 273.15, 4.0)
	var has_bed := bed != null and is_instance_valid(bed)
	var inv := Transform3D()
	var half := Vector2.ZERO
	if has_bed:
		inv = bed.global_transform.affine_inverse()
		half = (bed.get("size") as Vector2) * 0.5
	var pil := _pilot_cache
	var sg := _sg
	var lg = logs[li]
	var off: int = _seg_off[li]
	var wcs: PackedVector3Array = lg.seg_wc
	var rs: PackedFloat32Array = lg.seg_r
	var n := wcs.size()
	var smp := PackedVector2Array()
	if has_bed:
		var pts := PackedVector3Array()
		pts.resize(n)
		for s in n:
			pts[s] = wcs[s] - Vector3(0.0, rs[s], 0.0)
		smp = bed.call("sample_many", pts)
	for s in n:
		var b: int = (off + s) * SEGW
		var c := wcs[s]
		var r := rs[s]
		var pilot := 0.0
		var tenv4 := room4
		var bq := 0.0
		var bv := 0.0
		if has_bed:
			var lp := inv * c
			if absf(lp.x) < half.x + 0.12 and absf(lp.z) < half.y + 0.12 and lp.y < 0.9:
				tenv4 = box4
			bq = smp[s].x
			bv = smp[s].y
			# braci vive vicino: accendono i gas come una fiamma pilota
			if bq > 18000.0 and lp.y - r < 0.12:
				pilot = 1.0
		var pq := 0.0
		for pp in pil:
			var dv: Vector3 = c - (pp[0] as Vector3)
			var lf: float = pp[2]
			var dy := dv.y
			var hd := sqrt(dv.x * dv.x + dv.z * dv.z)
			if dy > -r and dy < lf + r and hd < r + 0.06 + 0.15 * maxf(dy, 0.0):
				pq += float(pp[3]) * (1.0 - 0.6 * clampf(dy / lf, 0.0, 1.0))
				pilot = 1.0
			else:
				var dd := maxf(dv.length() - r, 0.03)
				pq += float(pp[1]) * 1000.0 * 0.35 / (4.0 * PI * dd * dd)
		sg[b + 9] = bq
		sg[b + 10] = bv
		sg[b + 11] = pq
		sg[b + 12] = pilot
		sg[b + 13] = tenv4


# Potere emissivo e fiamme di tutti i tratti, letti una volta per tick.
func _gather_emission() -> void:
	var E := _E
	var PS := _PS
	var hf := 0.0
	for li in logs.size():
		var lg = logs[li]
		var off: int = _seg_off[li]
		var se: PackedFloat32Array = lg.seg_E
		var sh: PackedFloat32Array = lg.seg_hrr
		var sf: PackedFloat32Array = lg.seg_flame
		for s in se.size():
			E[off + s] = se[s]
			var x := sh[s] / PLUME_REF
			PS[off + s] = Q_PLUME * vigor * _vent * (x if x < 1.0 else 1.0)
			if sf[s] > 0.0:
				hf += sh[s]
	# aria limitata: un focolare aperto non brucia più di tanto, oltre le
	# fiamme si fanno pigre e scaldano meno (tiene a bada i fuochi enormi)
	var want := clampf(VENT_KW / maxf(hf * 0.001, 0.001), 0.5, 1.0)
	_vent = lerpf(_vent, want, 0.2)


# Irraggiamento e pennacchio dagli altri tratti, per i tratti di un ciocco.
func _fill_rad_terms_for(li: int) -> void:
	var E := _E
	var PS := _PS
	var hp := PI * 0.5
	var sg := _sg
	var beg := _nb_beg
	var nidx := _nb_idx
	var nf := _nb_F
	var nd := _nb_dir
	var npw := _nb_pw
	var off: int = _seg_off[li]
	var ns: int = logs[li].ns
	for g in range(off, off + ns):
		var A := 0.0
		var bx := 0.0
		var by := 0.0
		var bz := 0.0
		var fs := 0.0
		var fx := 0.0
		var fy := 0.0
		var fz := 0.0
		var pl := 0.0
		for e in range(beg[g], beg[g + 1]):
			var j := nidx[e]
			var F := nf[e]
			var d := nd[e]
			var fe := F * E[j]
			A += fe
			bx += fe * d.x
			by += fe * d.y
			bz += fe * d.z
			fs += F
			fx += F * d.x
			fy += F * d.y
			fz += F * d.z
			pl += npw[e] * PS[j]
		var b := g * SEGW
		sg[b] = A
		sg[b + 1] = bx * hp
		sg[b + 2] = by * hp
		sg[b + 3] = bz * hp
		sg[b + 4] = fs
		sg[b + 5] = fx * hp
		sg[b + 6] = fy * hp
		sg[b + 7] = fz * hp
		sg[b + 8] = PLUME_MAX * (1.0 - exp(-pl / PLUME_MAX))


# Un ciocco freddo si salta se non gli arriva niente di caldo.
func _has_input(li: int) -> bool:
	var lg = logs[li]
	var off: int = _seg_off[li]
	var room := SIG * pow(T_AMB + 273.15, 4.0)
	for s in lg.ns:
		var b: int = (off + s) * SEGW
		if _sg[b] - _sg[b + 4] * room > 300.0 or _sg[b + 8] > 100.0 or _sg[b + 9] > 300.0 or _sg[b + 11] > 200.0:
			return true
	return false


# Il calore che dai ciocchi scende sul letto di braci, e quanto lo coprono.
func _bed_inputs() -> void:
	if bed == null or not is_instance_valid(bed):
		return
	for lg in logs:
		var wcs: PackedVector3Array = lg.seg_wc
		var hs: PackedFloat32Array = lg.seg_hrr
		var se: PackedFloat32Array = lg.seg_E
		var sa: PackedFloat32Array = lg.seg_area
		var n := wcs.size()
		var pts := PackedVector3Array()
		var w := PackedFloat32Array()
		pts.resize(n)
		w.resize(n)
		for s in n:
			pts[s] = wcs[s] + Vector3(0.0, -0.1, 0.0)
			w[s] = hs[s] * 0.03 + se[s] * sa[s] * 0.08
		bed.call("add_log_inputs", pts, w, lg.seg_r)


func _bed_step(h: float) -> void:
	if bed == null or not is_instance_valid(bed):
		return
	bed.set("t_env", lerpf(T_AMB, t_wall, 0.6))
	bed.call("step", h)


func _pilot_env(p: Dictionary) -> float:
	var life: float = p.life
	var age: float = p.age
	if age >= life:
		return 0.0
	var x := age / life
	# prende in pochi secondi, brucia, poi si consuma
	return clampf(x / 0.1, 0.0, 1.0) * clampf((1.0 - x) / 0.25, 0.0, 1.0)


func _age_pilots(h: float) -> void:
	var keep: Array = []
	for p in _pilots:
		p.age = float(p.age) + h
		if float(p.age) < float(p.life):
			keep.append(p)
	_pilots = keep


func _update_wall(dt_phys: float) -> void:
	# le pareti del focolare si scaldano lentamente con il fuoco (~25 min veri)
	var t_ss := T_AMB + minf(_hrr_raw * 14.0, 330.0)
	t_wall += (t_ss - t_wall) * minf(dt_phys / 1500.0, 1.0)


# ================================================================ dopo il passo

## Dopo il passo di un ciocco: eventi (accensione, spegnimento, sfrigolio,
## scoppiettii), carbone che cade sul letto, e i suoi contributi (calore,
## centro delle fiamme, emettitori) messi da parte fino al prossimo passo.
## dtg = secondi di gioco trascorsi dal passo precedente di questo ciocco.
func _log_after(lg, dtg: float) -> void:
	var inf: Dictionary = _info_of(lg)
	var lh: float = lg.hrr_w
	var fl: bool = lg.flaming_count > 0
	var gp: Vector3 = lg.global_position
	# eventi solo per cambi che durano (EV_HOLD): una toppa al limite che
	# sfarfalla non deve dare raffiche di "whoomp" e sfrigolii
	if fl != bool(inf.fl):
		inf.since = game_time
	inf.fl = fl
	if fl != bool(inf.fl_ev) and game_time - float(inf.since) >= EV_HOLD:
		inf.fl_ev = fl
		if fl:
			if game_time - float(inf.out_t) > EV_REIGNITE:
				event.emit("ignite", _flame_pos(lg), clampf(lh / 2000.0, 0.3, 1.0))
		else:
			inf.out_t = game_time
			event.emit("extinguish", gp + UP * 0.05, 0.4)
	var ev: float = lg.evap_kgps
	if ev > 2.2e-5:
		inf.hiss = float(inf.hiss) + dtg * minf(time_scale, 3.0)
		if float(inf.hiss) > _rng.randf_range(0.7, 1.6):
			inf.hiss = 0.0
			event.emit("hiss", gp + UP * lg.radius_avg(), clampf(ev / 1.5e-4, 0.15, 1.0))
	var ga: float = lg.glow_area
	var pop_k: float = float(lg._sp.get("pop", 0.6))
	var wet: float = clampf((float(lg._mc) - 0.2) / 0.2, 0.0, 1.0)
	var rate: float = pop_k * (float(lg.pop_area) * 5.0 + float(lg.flame_area) * 1.5 + ga * 0.5) * (1.0 + wet)
	if rate > 0.0 and _rng.randf() < rate * dtg * minf(time_scale, 4.0):
		var pos := _random_hot_patch(lg)
		var st := clampf(_rng.randf_range(0.25, 1.0) * (0.6 + 0.25 * pop_k), 0.1, 1.0)
		lg.emit_signal("popped", pos, st)
		event.emit("pop", pos, st)
	# carbone caduto dal ciocco → letto di braci
	if lg.shed_m3 > 6.0e-6:
		if bed != null and is_instance_valid(bed):
			bed.call("add_coals", gp, lg.shed_m3, clampf(float(lg.max_temp) * 0.85, 300.0, 950.0))
		lg.shed_m3 = 0.0
	inf.hrr = lh
	inf.ga = ga
	_log_geometry_terms(lg, inf)


# Contributi che dipendono dalla posizione: centro delle fiamme ed emettitori.
func _log_geometry_terms(lg, inf: Dictionary) -> void:
	inf.ver = lg.world_version
	var csum := Vector3.ZERO
	var cw := 0.0
	var gsum := Vector3.ZERO
	var gw := 0.0
	var ec: Array = []
	if float(inf.hrr) > 0.0 or float(inf.ga) > 0.0:
		_log_emitters(lg, ec)
		var wcs: PackedVector3Array = lg.seg_wc
		var sh: PackedFloat32Array = lg.seg_hrr
		var sf: PackedFloat32Array = lg.seg_flame
		for s in wcs.size():
			var hs := sh[s]
			if hs <= 0.0:
				continue
			if sf[s] > 0.0:
				csum += wcs[s] * hs
				cw += hs
			else:
				gsum += wcs[s] * hs
				gw += hs
	inf.cs = csum
	inf.cw = cw
	inf.gs = gsum
	inf.gw = gw
	inf.em = ec


func _info_of(lg) -> Dictionary:
	var id: int = lg.get_instance_id()
	var inf: Dictionary = _info.get(id, {})
	if inf.is_empty():
		inf = {"fl": false, "fl_ev": false, "since": -100.0, "out_t": -100.0, "hiss": 0.0, "moved": 0.0, "acc": 0.0,
				"hrr": 0.0, "ga": 0.0, "ver": -1,
				"cs": Vector3.ZERO, "cw": 0.0, "gs": Vector3.ZERO, "gw": 0.0, "em": []}
		_info[id] = inf
	return inf


func _after_step(dt_game: float) -> void:
	var hrr := 0.0
	var csum := Vector3.ZERO
	var cw := 0.0
	var gsum := Vector3.ZERO
	var gw := 0.0
	var glow_a := 0.0
	var any_flame := false
	var has_bed := bed != null and is_instance_valid(bed)
	var cand: Array = []
	var do_emit := _tick_n % 2 == 0
	# somma dei contributi messi da parte (si aggiornano quando il ciocco avanza)
	for lg in logs:
		var inf: Dictionary = _info_of(lg)
		if int(inf.ver) != int(lg.world_version):
			_log_geometry_terms(lg, inf) # si è mosso: posizioni nuove
		hrr += float(inf.hrr)
		glow_a += float(inf.ga)
		if bool(inf.fl):
			any_flame = true
		csum += inf.cs
		cw += float(inf.cw)
		gsum += inf.gs
		gw += float(inf.gw)
		if do_emit:
			cand.append_array(inf.em)
	for p in _pilots:
		var env := _pilot_env(p)
		var pw := float(p.kw) * 1000.0 * env
		hrr += pw
		csum += (p.pos as Vector3) * pw
		cw += pw
		if env > 0.0:
			cand.append({"pos": (p.pos as Vector3) + UP * 0.02, "radius": 0.035, "fuel": 0.7 * env, "heat": 0.8 * env,
					"smoke": 0.05, "vel": UP * 0.4, "w": 10.0})
	var bed_glow := 0.0
	if has_bed:
		hrr += float(bed.get("hrr_w"))
		bed_glow = float(bed.get("glow_cached"))
		if do_emit:
			_bed_emitters(cand)
	_hrr_raw = hrr * 0.001
	var k := clampf(dt_game / 0.6, 0.0, 1.0)
	_hrr_kw = lerpf(_hrr_kw, _hrr_raw, k)
	if cw > 0.0:
		_centroid = _centroid.lerp(csum / cw, k if _hrr_kw > 0.2 else 1.0)
	elif gw > 0.0:
		_centroid = _centroid.lerp(gsum / gw, k)
	elif has_bed:
		_centroid = _centroid.lerp(bed.global_position + UP * 0.05, k)
	_glow = lerpf(_glow, clampf(bed_glow + glow_a / 0.03, 0.0, 1.0), k)
	# il fuoco "si spegne" (fumo, suono) solo dopo un paio di secondi senza fiamme
	var flames_now := any_flame or not _pilots.is_empty()
	_noflame_t = 0.0 if flames_now else _noflame_t + dt_game
	if _lit_flames and _noflame_t >= 2.0 * EV_HOLD:
		event.emit("extinguish", _centroid, 1.0)
		_lit_flames = false
	elif flames_now:
		_lit_flames = true
	if do_emit:
		_finish_emitters(cand)


func _flame_pos(lg) -> Vector3:
	var best := -1.0
	var pos: Vector3 = lg.global_position
	var fl: PackedFloat32Array = lg.flaming
	var hr: PackedFloat32Array = lg.hrr_p
	var wp: PackedVector3Array = lg.wpos
	for i in lg.active:
		if fl[i] > 0.5 and hr[i] > best:
			best = hr[i]
			pos = wp[i]
	return pos


func _random_hot_patch(lg) -> Vector3:
	var act: PackedInt32Array = lg.active
	if act.is_empty():
		return lg.global_position
	var tt: PackedFloat32Array = lg.temp
	for k in 6:
		var i := act[_rng.randi() % act.size()]
		if tt[i] > 100.0:
			return (lg.wpos[i] as Vector3) + Vector3(lg.nwx[i], lg.nwy[i], lg.nwz[i]) * 0.01
	return lg.global_position


# Il ciocco si muove: la cenere cade, e se brucia fa scintille.
func _motion_effects(lg, dt_game: float) -> void:
	var v: float = lg.linear_velocity.length()
	var w: float = lg.angular_velocity.length()
	if v < 0.12 and w < 1.0:
		return
	lg.knock_ash(clampf((v - 0.08) * 1.5 + (w - 0.8) * 0.2, 0.05, 0.5) * minf(dt_game * 10.0, 1.0))
	var inf: Dictionary = _info.get(lg.get_instance_id(), {})
	if inf.is_empty():
		return
	inf.moved = float(inf.get("moved", 0.0)) - dt_game
	if v > 0.35 and lg.is_burning() and float(inf.moved) <= 0.0:
		inf.moved = 1.0
		event.emit("collapse", lg.global_position, clampf(v / 1.5, 0.3, 0.95))


# Punti di emissione per la simulazione del gas: per tratto, appena fuori dalla
# superficie dalla parte delle fiamme (e un po' in su).
func _log_emitters(lg, cand: Array) -> void:
	var wcs: PackedVector3Array = lg.seg_wc
	var rs: PackedFloat32Array = lg.seg_r
	var sf: PackedFloat32Array = lg.seg_flame
	var sh: PackedFloat32Array = lg.seg_hrr
	var sgl: PackedFloat32Array = lg.seg_glow
	var fd: PackedVector3Array = lg.seg_fdir
	for s in wcs.size():
		var ff := sf[s]
		var c := wcs[s]
		var r := rs[s]
		if ff > 0.0:
			var dir := fd[s]
			var hs := sh[s]
			var d := dir.normalized() if dir.length() > hs * 0.25 else UP
			d = (d + UP * 0.5).normalized()
			var fuel := clampf(sqrt(hs / 1200.0), 0.12, 1.0)
			cand.append({"pos": c + d * (r + 0.03), "radius": 0.03 + 0.025 * fuel, "fuel": fuel,
					"heat": 0.5 + 0.5 * fuel, "smoke": 0.12 + 0.2 * (1.0 - ff),
					"vel": UP * (0.25 + 0.5 * fuel), "w": fuel * 2.0 + 1.0})
		elif sgl[s] > 0.0004:
			var g := clampf(sgl[s] / 0.004, 0.05, 0.6)
			cand.append({"pos": c + UP * (r + 0.02), "radius": 0.035, "fuel": 0.06 * g, "heat": g * 0.5,
					"smoke": 0.1, "vel": UP * 0.15, "w": g * 0.5})


func _bed_emitters(cand: Array) -> void:
	var tt: PackedFloat32Array = bed.get("temp")
	var cl: PackedFloat32Array = bed.get("coal")
	# le 4 celle più calde (sopra ~520 °C): calore e, se roventi, fiammelle blu
	var best := PackedInt32Array([-1, -1, -1, -1])
	var bt := PackedFloat32Array([520.0, 520.0, 520.0, 520.0])
	for c in tt.size():
		var t := tt[c]
		if t <= bt[3] or cl[c] <= 1e-6:
			continue
		var q := 3
		while q > 0 and t > bt[q - 1]:
			bt[q] = bt[q - 1]
			best[q] = best[q - 1]
			q -= 1
		bt[q] = t
		best[q] = c
	var sz: Vector2 = bed.get("size")
	var gd: Vector2i = bed.call("grid_dims")
	var nx := gd.x
	var nz := gd.y
	var xf: Transform3D = bed.global_transform
	for q in 4:
		var c: int = best[q]
		if c < 0:
			break
		var cx := c % nx
		@warning_ignore("integer_division")
		var cz := c / nx
		var lp := Vector3((cx + 0.5 - nx * 0.5) * sz.x / nx, 0.03, (cz + 0.5 - nz * 0.5) * sz.y / nz)
		var hh := clampf((bt[q] - 520.0) / 400.0, 0.0, 1.0)
		cand.append({"pos": xf * lp, "radius": 0.045, "fuel": 0.12 * hh if bt[q] > 750.0 else 0.0,
				"heat": 0.35 * hh, "smoke": 0.03, "vel": UP * 0.2, "w": hh})


func _finish_emitters(cand: Array) -> void:
	# i più forti; copie, perché i candidati restano nelle cache dei ciocchi
	var n := cand.size()
	var wmin := -1.0
	if n > MAX_EMITTERS:
		var ws := PackedFloat32Array()
		ws.resize(n)
		for x in n:
			ws[x] = float(cand[x].w)
		ws.sort()
		wmin = ws[n - MAX_EMITTERS]
	var out: Array = []
	for x in n:
		var e: Dictionary = cand[x]
		if float(e.w) < wmin or out.size() >= MAX_EMITTERS:
			continue
		out.append({"pos": e.pos, "radius": e.radius, "fuel": e.fuel, "heat": e.heat, "smoke": e.smoke, "vel": e.vel})
	_emitters = out


# ================================================================ segnali dei ciocchi

func _on_split(pieces: Array) -> void:
	var pos := Vector3.ZERO
	for p in pieces:
		register_log(p)
		# i pezzi bruciano già: calore, brace ed emettitori subito, senza
		# aspettare il loro primo passo (niente buco nelle fiamme a ogni rottura)
		var inf := _info_of(p)
		inf.hrr = float(p.hrr_w)
		inf.ga = float(p.glow_area)
		inf.since = game_time
		_log_geometry_terms(p, inf)
		pos += (p as Node3D).global_position
	if not pieces.is_empty():
		event.emit("collapse", pos / pieces.size(), 1.0)
	_layout_dirty = true


func _on_crumbled(pos: Vector3, vol: float, temp: float, lg: Node) -> void:
	if bed != null and is_instance_valid(bed):
		bed.call("add_coals", pos, vol * 0.85, temp)
	event.emit("collapse", pos, clampf(vol / 60.0e-6, 0.2, 0.8))
	if lg != null and is_instance_valid(lg) and lg.is_queued_for_deletion():
		unregister_log(lg)
