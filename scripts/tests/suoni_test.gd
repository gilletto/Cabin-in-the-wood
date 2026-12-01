extends SceneTree
## Prova dei suoni registrati (banco, oggetti del camino, passi).
##   godot --headless --path . -s res://scripts/tests/suoni_test.gd
## 1) sfx.gd: ogni nome usato nel codice trova un gruppo con file veri.
## 2) passi: il giocatore cammina in casa e nel bosco su ogni texture del terreno,
##    sui sassi e nel torrente; per ogni prova stampa le superfici sentite.
## Esce con codice 1 se qualcosa non va.

const Sfx := preload("res://scripts/fx/sfx.gd")
const SoundBank := preload("res://scripts/fx/sound_bank.gd")

const SFX_NAMES := ["chop", "knock", "tap", "shave", "saw", "sand", "thud", "banco_sgorbia",
	"banco_due_manici", "banco_raschietto", "ciocco_urto", "griglia_tocco", "sacco_fruscio", "accendifuoco"]
const STEP_GROUPS := ["passo_legno", "asse_scricchiolio", "passo_foglie", "passo_erba", "passo_terra",
	"passo_fango", "passo_ghiaia", "passo_roccia", "passo_acqua"]

var _fails := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  NO   ") + what)
	if not ok:
		_fails += 1


func _run() -> void:
	print("== sfx.gd")
	var sfx := Sfx.new()
	root.add_child(sfx)
	for nm: String in SFX_NAMES:
		var g := sfx.call("_resolve", nm) as String
		_check(g != "" and g == String(Sfx.ALIAS.get(nm, nm)), "%s -> %s (%d file)" % [nm, g,
				(sfx.get("_groups") as Dictionary).get(g, []).size()])
		sfx.play(nm, -60.0)
	var extra := SoundBank.load_dir("res://assets/audio/fire/")
	_check(extra.has("camino_soffio"), "camino_soffio: %d file" % extra.get("camino_soffio", []).size())
	extra = SoundBank.load_dir("res://assets/audio/bosco/")
	_check(extra.has("ascia_fruscio"), "ascia_fruscio: %d file" % extra.get("ascia_fruscio", []).size())

	print("== passi: file")
	var steps := SoundBank.load_dir("res://assets/audio/passi/")
	for g: String in STEP_GROUPS:
		_check(steps.has(g), "%s: %d file" % [g, steps.get(g, []).size()])

	print("== passi: superfici")
	var cabin := (load("res://scenes/cabin.tscn") as PackedScene).instantiate()
	root.add_child(cabin)
	for i in 30:
		await physics_frame
	var player := cabin.get("player") as CharacterBody3D
	var forest := cabin.get("forest") as Node3D
	if player == null:
		_check(false, "giocatore trovato")
		_finish()
		return
	player.call("set_active", true)
	# in casa
	await _walk(player, Vector3(0.0, 0.05, 3.0), 0.0, "casa", ["passo_legno"])
	if forest == null or forest.get("terrain") == null:
		_check(false, "bosco con Terrain3D caricato (serve il DLL di Terrain3D)")
		_finish()
		return
	var terrain := forest.get("terrain") as Node
	var data: Object = terrain.get("data")
	var names := ["foglie", "aghi", "fango", "sentiero", "erba", "roccia", "ghiaia"]
	var want := ["passo_foglie", "passo_terra", "passo_fango", "passo_terra", "passo_erba", "passo_roccia", "passo_ghiaia"]
	var found := {}
	# punti dove una texture domina per tutta la camminata di prova (1 s, ~1,7 m):
	# si controlla qualche metro in più verso -z, la direzione in cui si cammina
	for gz in range(-120, 121, 1):
		for gx in range(-120, 121, 1):
			var p := Vector3(gx, 0.0, gz)
			if absf(p.x) < 10.0 and p.z > -6.0 and p.z < 16.0:
				continue # casetta e portico
			var ok := true
			var id := -1
			for k in 6:
				var q := p + Vector3(0.0, 0.0, -0.45 * k)
				var t: Vector3 = data.call("get_texture_id", q)
				var sc: Object = forest.get("scatter")
				if not t.is_finite() or (sc != null and float(sc.call("stream_d", q.x, q.z)) < 1.5):
					ok = false
					break
				var b := t.z / 255.0 if t.z > 1.0 else t.z
				var tid := int(t.y if b > 0.5 else t.x)
				if id == -1:
					id = tid
				elif tid != id:
					ok = false
					break
			if ok and id >= 0 and not found.has(id):
				found[id] = p
	for id: int in found:
		var p: Vector3 = found[id]
		p.y = float(data.call("get_height", p)) + 0.05
		await _walk(player, p, 0.0, names[id], [want[id]], 1.0)
	for id in names.size():
		if not found.has(id):
			print("  --   nessun tratto di %s abbastanza largo per la prova" % names[id])
	# nel torrente, lontano dal guado
	var sc2: Object = forest.get("scatter")
	var lay: Object = sc2.get("layout") if sc2 != null else null
	if lay != null:
		var st: PackedVector2Array = lay.get("stream")
		var ford: Vector2 = (sc2.get("stats") as Dictionary).get("guado", Vector2(1e9, 1e9))
		var best := Vector2.ZERO
		for i in range(10, st.size() - 10, 7):
			if st[i].distance_to(ford) > 12.0:
				best = st[i]
				break
		var dir2 := (st[st.find(best) + 1] - best).normalized()
		var yaw := atan2(-dir2.x, -dir2.y)
		var w := Vector3(best.x, float(data.call("get_height", Vector3(best.x, 0, best.y))) + 0.05, best.y)
		await _walk(player, w, yaw, "torrente", ["passo_acqua"], 1.2)
	_finish()


func _walk(player: CharacterBody3D, pos: Vector3, yaw: float, label: String, expect: Array, secs := 2.0) -> void:
	player.call("place", pos, yaw)
	# place() non scende sotto quota 0: si aspetta di toccare terra prima di camminare
	for i in 120:
		await physics_frame
		if player.is_on_floor():
			break
	player.set("_step_dist", 0.3) # primo passo dopo ~0,4 m, uguale per ogni prova
	player.set("scripted_input", Vector2(0.0, 1.0))
	player.set("_surface", "") # si legge solo quello deciso dai passi di questa prova
	var heard := {}
	for i in int(secs * 60.0):
		await physics_frame
		var s := String(player.get("_surface"))
		if s != "":
			heard[s] = true
	player.set("scripted_input", Vector2.ZERO)
	if heard.is_empty():
		print("       (fine prova: pos %s, a terra %s, velocità %s)" % [player.global_position.snapped(Vector3.ONE * 0.01),
				player.is_on_floor(), player.velocity.snapped(Vector3.ONE * 0.01)])
	for i in 10:
		await physics_frame
	var ok := heard.size() > 0
	for s: String in heard:
		if not expect.has(s):
			ok = false
	_check(ok, "%s a %s: %s" % [label, pos.snapped(Vector3.ONE * 0.1), ", ".join(heard.keys())])


func _finish() -> void:
	print("== %s" % ("TUTTO OK" if _fails == 0 else "%d problemi" % _fails))
	quit(1 if _fails > 0 else 0)
