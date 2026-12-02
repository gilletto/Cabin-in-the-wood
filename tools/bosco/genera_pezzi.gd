extends SceneTree
## Crea le scene dei pezzi da mettere a mano nel bosco (scenes/bosco/pezzi/):
## un albero per ogni modello EZ-Tree (più gli abetini), un sasso / ceppo /
## tronco / pianta per ogni mesh dei modelli Poly Haven, e la zona libera.
## Le mesh dei modelli vanno in scenes/bosco/pezzi/mesh/ (un file per mesh: i set
## di sassi hanno più sassi in un file solo).
## Uso: godot --path . --script tools/bosco/genera_pezzi.gd

const PEZZO := preload("res://scripts/outdoor/pezzo_bosco.gd")
const ZONA := preload("res://scripts/outdoor/zona_libera.gd")
const TREES_DIR := "res://assets/nature/alberi/"
const MODELS_DIR := "res://assets/nature/modelli/"
const OUT := "res://scenes/bosco/pezzi/"

## modello -> [tipo, affonda (frazione dell'altezza), autunno, distanza, cartella]
const MODELS := {
	"rock_07": [1, 0.3, 0.0, 0.0, "sassi"], "rock_09": [1, 0.3, 0.0, 0.0, "sassi"],
	"rock_face_01": [1, 0.3, 0.0, 0.0, "sassi"], "rock_face_02": [1, 0.3, 0.0, 0.0, "sassi"],
	"rock_moss_set_01": [1, 0.3, 0.0, 0.0, "sassi"], "rock_moss_set_02": [1, 0.3, 0.0, 0.0, "sassi"],
	"tree_stump_01": [1, 0.12, 0.0, 0.0, "legno"], "dead_tree_trunk_02": [1, 0.18, 0.0, 0.0, "legno"],
	"fern_02": [2, 0.0, 0.65, 48.0, "piante"], "shrub_02": [2, 0.0, 0.55, 80.0, "piante"],
	"shrub_03": [2, 0.0, 0.55, 80.0, "piante"], "shrub_sorrel_01": [2, 0.0, 0.55, 60.0, "piante"],
	"grass_medium_02": [2, 0.0, 0.55, 30.0, "piante"], "weed_plant_02": [2, 0.0, 0.6, 28.0, "piante"],
	"nettle_plant": [2, 0.0, 0.6, 28.0, "piante"], "moss_01": [2, 0.0, 0.2, 22.0, "piante"],
	"dry_branches_medium_01": [2, 0.0, 0.0, 45.0, "piante"],
}


func _init() -> void:
	var n := 0
	for sp in ["faggio", "quercia", "betulla", "abete"]:
		for f in DirAccess.get_files_at(TREES_DIR + sp):
			if not f.ends_with(".glb"):
				continue
			n += _tree_piece(sp + "/" + f, f.get_basename(), 1.0)
			if sp == "abete":
				n += _tree_piece(sp + "/" + f, f.get_basename().replace("abete", "abetino"), 0.25)
	for slug: String in MODELS:
		n += _model_pieces(slug, MODELS[slug])
	var z := Node3D.new()
	z.name = "ZonaLibera"
	z.set_script(ZONA)
	n += _save(z, OUT + "zona_libera.tscn")
	print("PEZZI: %d scene in %s" % [n, OUT])
	quit()


func _tree_piece(file: String, name: String, scale: float) -> int:
	var ps := load(TREES_DIR + file) as PackedScene
	if ps == null:
		push_warning("manca " + file)
		return 0
	var root := Node3D.new()
	root.name = name
	root.set_script(PEZZO)
	root.set("tipo", 0)
	root.set("modello", file)
	root.set("scala", scale)
	var m := ps.instantiate() as Node3D
	m.name = "Modello"
	m.scale = Vector3.ONE * scale
	root.add_child(m)
	m.owner = root
	return _save(root, OUT + "alberi/" + name + ".tscn")


func _model_pieces(slug: String, info: Array) -> int:
	var path := MODELS_DIR + slug + "/" + slug + ".gltf"
	var ps := load(path) as PackedScene
	if ps == null:
		push_warning("manca " + path)
		return 0
	var inst := ps.instantiate()
	var meshes: Array = []
	for mi: MeshInstance3D in inst.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh != null:
			meshes.append(mi.mesh)
	inst.free()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT + "mesh"))
	var n := 0
	for i in meshes.size():
		var mesh := (meshes[i] as Mesh).duplicate() as Mesh
		var mpath := OUT + "mesh/%s_%d.res" % [slug, i]
		ResourceSaver.save(mesh, mpath)
		mesh = load(mpath)
		var aabb := mesh.get_aabb()
		var root := Node3D.new()
		root.name = slug if meshes.size() == 1 else "%s_%d" % [slug, i]
		root.set_script(PEZZO)
		root.set("tipo", int(info[0]))
		root.set("modello", slug)
		root.set("indice", i)
		root.set("affonda", float(info[1]) * aabb.size.y)
		root.set("autunno", float(info[2]))
		root.set("distanza", float(info[3]))
		var mi := MeshInstance3D.new()
		mi.name = "Modello"
		mi.mesh = mesh
		# base del modello nell'origine del pezzo
		mi.position = -Vector3(aabb.get_center().x, aabb.position.y, aabb.get_center().z)
		root.add_child(mi)
		mi.owner = root
		n += _save(root, OUT + str(info[4]) + "/" + str(root.name) + ".tscn")
	return n


func _save(root: Node, path: String) -> int:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var ps := PackedScene.new()
	var err := ps.pack(root)
	root.free()
	if err != OK:
		push_error("pack %s: %d" % [path, err])
		return 0
	err = ResourceSaver.save(ps, path)
	if err != OK:
		push_error("salva %s: %d" % [path, err])
		return 0
	return 1
