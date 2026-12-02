extends SceneTree
## Genera il terreno del bosco (Terrain3D) e la scena scenes/forest.tscn.
## Da rilanciare quando cambia il disegno (scripts/outdoor/forest_layout.gd).
## Uso (con la finestra: Terrain3D vuole la scheda video):
##   godot --path . --script res://tools/forest/generate_forest.gd
## Scrive:
##   scenes/forest/terrain/terrain3d_*.res  (altezze, texture, colori per regione)
##   scenes/forest/fields.res               (distanze da sentiero e torrente, quota del fondo)
##   scenes/forest.tscn                    (Terrain3D già configurato + forest.gd)
## Dopo, il terreno si può ritoccare a mano nell'editor con i pennelli di Terrain3D:
## ma rilanciando il generatore i ritocchi si perdono.

const Layout := preload("res://scripts/outdoor/forest_layout.gd")
const ForestScript := preload("res://scripts/outdoor/forest.gd")
const OUT := "res://scenes/forest/"
const PACKED := "res://assets/nature/terrain/_packed/"
## [nome, metri per ripetizione della foto]
const LAYERS := [["foglie", 2.0], ["aghi", 1.5], ["fango", 2.35], ["sentiero", 3.15], ["erba", 2.0],
	["roccia", 3.0], ["ghiaia", 2.16]]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var t0 := Time.get_ticks_msec()
	var L := Layout.new()
	var vs := Layout.VERTEX_SPACING
	var n := int(Layout.HALF * 2.0 / vs) # 512 vertici per lato (0,5 m)
	var nc := n / 2 # griglia grossa di 1 m per le forme larghe
	# distanze: fini (0,5 m) vicino a sentiero e alveo, grosse (1 m) per la valle
	var ff := L.distance_fields(vs, 8.0, 4.0)
	var fc := L.distance_fields(1.0, 34.0, 8.0)
	print("BOSCO: campi di distanza %d ms" % (Time.get_ticks_msec() - t0))
	var ford := _crossing(L)
	print("BOSCO: guado in %s" % ford)
	# --- campi larghi a 1 m (rumore, radura, quota di base), poi ingranditi a 0,5 m
	var names := ["base", "clear", "n_foglie", "n_erba", "n_erba2", "n_fango", "n_w", "tint", "n_spruce", "n_rot", "ds", "bed"]
	var coarse := {}
	for nm: String in names:
		var arr := PackedFloat32Array()
		arr.resize(nc * nc)
		coarse[nm] = arr
	var fcs: PackedFloat32Array = fc["stream"]
	var fcb: PackedFloat32Array = fc["bed"]
	var c_base: PackedFloat32Array = coarse["base"]
	var c_clear: PackedFloat32Array = coarse["clear"]
	var c_fog: PackedFloat32Array = coarse["n_foglie"]
	var c_erb: PackedFloat32Array = coarse["n_erba"]
	var c_erb2: PackedFloat32Array = coarse["n_erba2"]
	var c_fan: PackedFloat32Array = coarse["n_fango"]
	var c_w: PackedFloat32Array = coarse["n_w"]
	var c_tint: PackedFloat32Array = coarse["tint"]
	var c_spr: PackedFloat32Array = coarse["n_spruce"]
	var c_rot: PackedFloat32Array = coarse["n_rot"]
	var c_ds: PackedFloat32Array = coarse["ds"]
	var c_bed: PackedFloat32Array = coarse["bed"]
	for zi in nc:
		var z := -Layout.HALF + zi * 1.0
		for xi in nc:
			var x := -Layout.HALF + xi * 1.0
			var k := zi * nc + xi
			c_base[k] = L.base_height(x, z)
			c_clear[k] = L.clearing(x, z)
			c_fog[k] = L.n2(x, z, 9.0)
			c_erb[k] = L.n2(x, z, 5.0, 1)
			c_erb2[k] = L.n2(x, z, 21.0, 1)
			c_fan[k] = L.n2(x, z, 4.0)
			c_w[k] = L.n2(x, z, 13.0)
			c_tint[k] = L.fbm(x, z, 25.0, 2)
			c_spr[k] = L.n2(x, z, 34.0, 1)
			c_rot[k] = L.n2(x, z, 6.0, 1)
			c_ds[k] = Layout.sample(fcs, nc, 1.0, x, z)
			c_bed[k] = Layout.sample(fcb, nc, 1.0, x, z)
	var coarse_arrays := [c_base, c_clear, c_fog, c_erb, c_erb2, c_fan, c_w, c_tint, c_spr, c_rot, c_ds, c_bed]
	var fine := {}
	for i in names.size():
		var src: PackedFloat32Array = coarse_arrays[i]
		var img := Image.create_from_data(nc, nc, false, Image.FORMAT_RF, src.to_byte_array())
		img.resize(n, n, Image.INTERPOLATE_BILINEAR)
		fine[names[i]] = img.get_data().to_float32_array()
	print("BOSCO: campi larghi %d ms" % (Time.get_ticks_msec() - t0))
	var base: PackedFloat32Array = fine["base"]
	var clear: PackedFloat32Array = fine["clear"]
	var dsc: PackedFloat32Array = fine["ds"]
	var bedc: PackedFloat32Array = fine["bed"]
	var nw: PackedFloat32Array = fine["n_w"]
	var dsf: PackedFloat32Array = ff["stream"]
	var bedf: PackedFloat32Array = ff["bed"]
	var dpf: PackedFloat32Array = ff["path"]
	var nf := int(ff["size"])

	# --- altezze -----------------------------------------------------------------
	var h := PackedFloat32Array()
	h.resize(n * n)
	var wet := PackedFloat32Array() # 1 = acqua
	wet.resize(n * n)
	var dsv := PackedFloat32Array() # distanza dall'acqua, la migliore delle due griglie
	dsv.resize(n * n)
	for zi in n:
		var z := -Layout.HALF + zi * vs
		for xi in n:
			var x := -Layout.HALF + xi * vs
			var k := zi * n + xi
			var hv := base[k]
			var ds := dsc[k]
			var bed := bedc[k]
			if ds < 7.0:
				ds = Layout.sample(dsf, nf, vs, x, z)
				bed = Layout.sample(bedf, nf, vs, x, z)
			dsv[k] = ds
			# valle larga attorno al torrente
			var valley := exp(-(ds / 24.0) * (ds / 24.0))
			hv = lerpf(hv, bed + 0.55 + ds * 0.08, valley * 0.85)
			# alveo: fondo arrotondato, sponde ripide, più largo e basso al guado
			if ds < 12.0:
				var fd := Vector2(x, z).distance_to(ford)
				var fk := exp(-(fd / 5.0) * (fd / 5.0))
				var w := (0.78 + 0.32 * nw[k]) * (1.0 + 0.9 * fk)
				var ch := bed + 0.14 * pow(minf(ds / w, 1.0), 2.0)
				if ds > w:
					ch = bed + 0.14 + (ds - w) * lerpf(0.42, 0.2, fk) + 0.06 * L.n2(x, z, 2.5)
				hv = minf(hv, ch)
				wet[k] = 1.0 - smoothstep(w * 0.85, w * 1.25, ds)
			# radura della casetta, quasi in piano
			var c := clear[k]
			if c > 0.0:
				hv = lerpf(hv, Layout.GROUND_Y + 0.05 * nw[k], pow(c, 1.4))
			# sotto la casetta esatto, perché il basamento ci appoggi
			var cd := Layout.cabin_dist(x, z)
			if cd < 1.5:
				hv = lerpf(Layout.GROUND_Y, hv, smoothstep(0.3, 1.5, cd))
			h[k] = hv
	print("BOSCO: altezze %d ms" % (Time.get_ticks_msec() - t0))
	# sentiero: in sezione quasi in piano (media delle quote vicine) e un filo più basso
	var blur := _box_blur(h, n, 4)
	for k in n * n:
		var dp := dpf[k]
		if dp >= 2.4:
			continue
		var wp := 1.0 - smoothstep(0.9, 2.4, dp)
		var cab := Layout.cabin_dist(-Layout.HALF + (k % n) * vs, -Layout.HALF + (k / n) * vs)
		var core := 1.0 - smoothstep(0.2, 1.0, dp)
		var target := minf(blur[k], h[k]) - 0.05 * core
		h[k] = lerpf(h[k], target, wp * smoothstep(1.5, 4.0, cab))

	# --- texture (mappa di controllo) e colori -------------------------------------------
	var ctrl := PackedByteArray()
	ctrl.resize(n * n * 4)
	var colors := PackedByteArray()
	colors.resize(n * n * 4)
	var n_fog: PackedFloat32Array = fine["n_foglie"]
	var n_erb: PackedFloat32Array = fine["n_erba"]
	var n_erb2: PackedFloat32Array = fine["n_erba2"]
	var n_fan: PackedFloat32Array = fine["n_fango"]
	var n_tint: PackedFloat32Array = fine["tint"]
	var n_spr: PackedFloat32Array = fine["n_spruce"]
	var n_rot: PackedFloat32Array = fine["n_rot"]
	var ids := [Layout.TEX["foglie"], Layout.TEX["aghi"], Layout.TEX["erba"], Layout.TEX["fango"],
		Layout.TEX["ghiaia"], Layout.TEX["roccia"], Layout.TEX["sentiero"]]
	var wv := PackedFloat32Array()
	wv.resize(7)
	for zi in n:
		var z := -Layout.HALF + zi * vs
		for xi in n:
			var k := zi * n + xi
			var nrm := _normal(h, n, xi, zi, vs)
			var slope := rad_to_deg(acos(clampf(nrm.y, -1.0, 1.0)))
			var dp := dpf[k]
			var ds := dsv[k]
			var c := clear[k]
			var we := wet[k]
			# abeti: in alto, a nord, a chiazze (come spruce_weight del disegno)
			var high := smoothstep(1.0, 6.0, h[k])
			var north := smoothstep(10.0, -40.0, z)
			var sw := clampf(0.75 * high * (0.5 + 0.5 * north) + 0.5 * smoothstep(-0.1, 0.45, n_spr[k]) * north, 0.0, 1.0)
			wv[0] = 1.0 + 0.3 * n_fog[k]
			wv[1] = 2.2 * sw * (1.0 - c)
			wv[2] = 1.6 * c * smoothstep(-0.3, 0.3, n_erb[k] + 0.2) + 0.7 * smoothstep(0.35, 0.7, n_erb2[k]) * (1.0 - sw)
			wv[3] = 2.0 * (1.0 - smoothstep(1.2, 4.5, ds)) * (0.6 + 0.4 * n_fan[k]) * (1.0 - we)
			wv[4] = 4.0 * we
			wv[5] = 3.0 * smoothstep(30.0, 42.0, slope) * (1.0 - we)
			wv[6] = 3.0 * (1.0 - smoothstep(0.55, 1.25, dp)) * (1.0 - we * 0.7)
			var i1 := 0
			var i2 := 2
			var w1 := -1.0
			var w2 := -1.0
			for j in 7:
				var v := wv[j]
				if v > w1:
					i2 = i1
					w2 = w1
					i1 = j
					w1 = v
				elif v > w2:
					i2 = j
					w2 = v
			var blend := clampi(int(255.0 * w2 / maxf(w1 + w2, 0.001)), 0, 255)
			var bits: int = Terrain3DUtil.enc_base(ids[i1]) | Terrain3DUtil.enc_overlay(ids[i2]) \
				| Terrain3DUtil.enc_blend(blend) | Terrain3DUtil.enc_uv_rotation(int(absf(n_rot[k]) * 15.0) % 16)
			ctrl.encode_u32(k * 4, bits)
			# colore: variazioni larghe e lente, più scuro e lucido dove è bagnato
			# (la mappa colore moltiplica: 0,5 di byte... no: 1,0 = 255 = neutro)
			var tint := 1.0 + 0.07 * n_tint[k] + 0.04 * n_fan[k]
			var damp := 1.0 - smoothstep(0.8, 3.5, ds)
			var f := clampf(tint * (1.0 - 0.18 * damp), 0.0, 1.0)
			colors[k * 4] = clampi(int(f * 255.0), 0, 255)
			colors[k * 4 + 1] = clampi(int(f * (1.0 - 0.02 * damp) * 255.0), 0, 255)
			colors[k * 4 + 2] = clampi(int(f * (1.0 - 0.03 * damp) * 255.0), 0, 255)
			colors[k * 4 + 3] = clampi(int((0.5 - 0.22 * damp) * 255.0), 0, 255) # rugosità: 0,5 neutra
	var col := Image.create_from_data(n, n, false, Image.FORMAT_RGBA8, colors)
	print("BOSCO: texture %d ms" % (Time.get_ticks_msec() - t0))

	# --- Terrain3D ---------------------------------------------------------------
	var root := Node3D.new()
	root.name = "Bosco"
	root.set_script(ForestScript)
	get_root().add_child(root)
	var cam := Camera3D.new()
	get_root().add_child(cam)
	var terrain := Terrain3D.new()
	terrain.name = "Terrain3D"
	terrain.region_size = Terrain3D.SIZE_256
	terrain.vertex_spacing = vs
	terrain.free_editor_textures = false
	root.add_child(terrain)
	terrain.owner = root
	terrain.set_camera(cam)
	_setup_material(terrain)
	_setup_assets(terrain)
	var himg := Image.create_from_data(n, n, false, Image.FORMAT_RF, h.to_byte_array())
	var cimg := Image.create_from_data(n, n, false, Image.FORMAT_RF, ctrl)
	var origin := Vector3(-Layout.HALF, 0.0, -Layout.HALF)
	terrain.data.import_images([himg, cimg, col], origin, 0.0, 1.0)
	print("BOSCO: regioni %d, quota a (0, 8) = %.2f, al guado = %.2f" % [terrain.data.get_region_count(),
		terrain.data.get_height(Vector3(0, 0, 8)), terrain.data.get_height(Vector3(ford.x, 0, ford.y))])
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT + "terrain"))
	for old in DirAccess.get_files_at(OUT + "terrain"):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(OUT + "terrain/" + old))
	terrain.data.save_directory(OUT + "terrain")
	ResourceSaver.save(terrain.assets, OUT + "terrain_textures.tres")
	ResourceSaver.save(terrain.material, OUT + "terrain_material.tres")
	# campi per la disposizione di alberi e piante (griglia di 1 m)
	_save_fields(fc, h, n)
	# la scena: un Terrain3D nuovo (fuori dall'albero) che legge la cartella salvata.
	# (cambiare data_directory al nodo vivo fa cadere Terrain3D)
	var scene_root := Node3D.new()
	scene_root.name = "Bosco"
	scene_root.set_script(ForestScript)
	var t2 := Terrain3D.new()
	t2.name = "Terrain3D"
	t2.vertex_spacing = vs
	t2.free_editor_textures = false
	t2.mesh_lods = terrain.mesh_lods
	t2.mesh_size = terrain.mesh_size
	t2.cast_shadows = RenderingServer.SHADOW_CASTING_SETTING_ON
	t2.data_directory = OUT + "terrain"
	t2.assets = load(OUT + "terrain_textures.tres")
	t2.material = load(OUT + "terrain_material.tres")
	scene_root.add_child(t2)
	t2.owner = scene_root
	_keep_hand(scene_root)
	var ps := PackedScene.new()
	var err := ps.pack(scene_root)
	if err == OK:
		err = ResourceSaver.save(ps, "res://scenes/forest.tscn")
	print("BOSCO: scena salvata (%s) in %d ms" % [error_string(err), Time.get_ticks_msec() - t0])
	quit(0 if err == OK else 1)


## I pezzi messi a mano (nodo "HandPlaced" della scena di prima) passano nella scena
## nuova: rigenerare il terreno non cancella il lavoro fatto nell'editor.
func _keep_hand(scene_root: Node3D) -> void:
	var path := "res://scenes/forest.tscn"
	if not ResourceLoader.exists(path):
		return
	var old_ps := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	if old_ps == null:
		return
	var old := old_ps.instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE)
	var hand := old.get_node_or_null("HandPlaced")
	if hand != null:
		var owned: Array[Node] = [hand]
		for n in hand.find_children("*", "", true, false):
			if n.owner == old:
				owned.append(n)
		old.remove_child(hand)
		scene_root.add_child(hand)
		for n in owned:
			n.owner = scene_root
		print("BOSCO: tenuti i pezzi a mano (%d nodi)" % owned.size())
	old.free()


func _setup_material(terrain: Terrain3D) -> void:
	var m := terrain.material
	m.world_background = Terrain3DMaterial.NONE
	m.auto_shader_enabled = false
	m.macro_variation_enabled = true
	m.set_shader_param("macro_variation1", Color(1.0, 0.96, 0.9))
	m.set_shader_param("macro_variation2", Color(0.93, 0.95, 0.9))
	m.set_shader_param("blend_sharpness", 0.72)
	m.texture_filtering = Terrain3DMaterial.LINEAR_ANISOTROPIC
	terrain.mesh_lods = 6
	terrain.mesh_size = 40
	terrain.cast_shadows = RenderingServer.SHADOW_CASTING_SETTING_ON


func _setup_assets(terrain: Terrain3D) -> void:
	for i in LAYERS.size():
		var name: String = LAYERS[i][0]
		var ta := Terrain3DTextureAsset.new()
		ta.name = name
		ta.albedo_texture = load(PACKED + name + "_albedo_altezza.png")
		ta.normal_texture = load(PACKED + name + "_normal_rugosita.png")
		# Terrain3D: una ripetizione ogni 1/uv_scale metri
		ta.uv_scale = 1.0 / float(LAYERS[i][1])
		ta.detiling_rotation = 0.25
		ta.detiling_shift = 0.25
		ta.ao_strength = 0.6
		ta.normal_depth = 1.0
		terrain.assets.set_texture_asset(i, ta)


## Punto del sentiero più vicino al torrente.
func _crossing(L: Layout) -> Vector2:
	var best := Vector2.ZERO
	var bd := 1e9
	for p in L.path:
		for q in L.stream:
			var d := p.distance_squared_to(q)
			if d < bd:
				bd = d
				best = (p + q) * 0.5
	return best


func _normal(h: PackedFloat32Array, n: int, xi: int, zi: int, vs: float) -> Vector3:
	var xa := maxi(xi - 1, 0)
	var xb := mini(xi + 1, n - 1)
	var za := maxi(zi - 1, 0)
	var zb := mini(zi + 1, n - 1)
	var dx := (h[zi * n + xb] - h[zi * n + xa]) / ((xb - xa) * vs)
	var dz := (h[zb * n + xi] - h[za * n + xi]) / ((zb - za) * vs)
	return Vector3(-dx, 1.0, -dz).normalized()


## Media mobile separabile (raggio r celle).
func _box_blur(src: PackedFloat32Array, n: int, r: int) -> PackedFloat32Array:
	var tmp := PackedFloat32Array()
	tmp.resize(n * n)
	var out := PackedFloat32Array()
	out.resize(n * n)
	for z in n:
		var acc := 0.0
		var cnt := 0
		for x in range(-r, n + r):
			if x + r < n and x + r >= 0:
				acc += src[z * n + x + r]
				cnt += 1
			if x - r - 1 >= 0 and x - r - 1 < n:
				acc -= src[z * n + x - r - 1]
				cnt -= 1
			if x >= 0 and x < n:
				tmp[z * n + x] = acc / maxi(cnt, 1)
	for x in n:
		var acc := 0.0
		var cnt := 0
		for z in range(-r, n + r):
			if z + r < n and z + r >= 0:
				acc += tmp[(z + r) * n + x]
				cnt += 1
			if z - r - 1 >= 0 and z - r - 1 < n:
				acc -= tmp[(z - r - 1) * n + x]
				cnt -= 1
			if z >= 0 and z < n:
				out[z * n + x] = acc / maxi(cnt, 1)
	return out


## Campi a 1 m per forest_scatter.gd: R = distanza dal sentiero, G = dal torrente,
## B = quota del fondo del torrente, A = quota del terreno.
func _save_fields(f1: Dictionary, h: PackedFloat32Array, n: int) -> void:
	var m: int = f1["size"]
	var data := PackedFloat32Array()
	data.resize(m * m * 4)
	var fpath: PackedFloat32Array = f1["path"]
	var fstream: PackedFloat32Array = f1["stream"]
	var fbed: PackedFloat32Array = f1["bed"]
	for zi in m:
		for xi in m:
			var k := zi * m + xi
			var hx := clampi(xi * 2 + 1, 0, n - 1)
			var hz := clampi(zi * 2 + 1, 0, n - 1)
			data[k * 4] = fpath[k]
			data[k * 4 + 1] = fstream[k]
			data[k * 4 + 2] = fbed[k]
			data[k * 4 + 3] = h[hz * n + hx]
	var img := Image.create_from_data(m, m, false, Image.FORMAT_RGBAF, data.to_byte_array())
	ResourceSaver.save(img, OUT + "fields.res")
