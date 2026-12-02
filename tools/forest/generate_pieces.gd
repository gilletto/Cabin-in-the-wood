extends SceneTree
## Creates the scenes of the pieces to be placed by hand in the forest (scenes/forest/pieces/):
## one tree for each EZ-Tree model (plus the saplings), one rock / stump /
## trunk / plant for each mesh of the Poly Haven models, and the clear zone.
## The model meshes go into scenes/forest/pieces/mesh/ (one file per mesh: the rock
## sets have several rocks in a single file).
## Usage: godot --path . --script tools/forest/generate_pieces.gd

const PIECE := preload("res://scripts/outdoor/forest_piece.gd")
const ZONE := preload("res://scripts/outdoor/clear_zone.gd")
const TREES_DIR := "res://assets/nature/trees/"
const MODELS_DIR := "res://assets/nature/models/"
const OUT := "res://scenes/forest/pieces/"

## model -> [kind, sink (fraction of the height), autumn, view_distance, folder]
const MODELS := {
	"rock_07": [1, 0.3, 0.0, 0.0, "rocks"], "rock_09": [1, 0.3, 0.0, 0.0, "rocks"],
	"rock_face_01": [1, 0.3, 0.0, 0.0, "rocks"], "rock_face_02": [1, 0.3, 0.0, 0.0, "rocks"],
	"rock_moss_set_01": [1, 0.3, 0.0, 0.0, "rocks"], "rock_moss_set_02": [1, 0.3, 0.0, 0.0, "rocks"],
	"tree_stump_01": [1, 0.12, 0.0, 0.0, "wood"], "dead_tree_trunk_02": [1, 0.18, 0.0, 0.0, "wood"],
	"fern_02": [2, 0.0, 0.65, 48.0, "plants"], "shrub_02": [2, 0.0, 0.55, 80.0, "plants"],
	"shrub_03": [2, 0.0, 0.55, 80.0, "plants"], "shrub_sorrel_01": [2, 0.0, 0.55, 60.0, "plants"],
	"grass_medium_02": [2, 0.0, 0.55, 30.0, "plants"], "weed_plant_02": [2, 0.0, 0.6, 28.0, "plants"],
	"nettle_plant": [2, 0.0, 0.6, 28.0, "plants"], "moss_01": [2, 0.0, 0.2, 22.0, "plants"],
	"dry_branches_medium_01": [2, 0.0, 0.0, 45.0, "plants"],
}


func _init() -> void:
	var n := 0
	for sp in ["beech", "oak", "birch", "spruce"]:
		for f in DirAccess.get_files_at(TREES_DIR + sp):
			if not f.ends_with(".glb"):
				continue
			n += _tree_piece(sp + "/" + f, f.get_basename(), 1.0)
			if sp == "spruce":
				n += _tree_piece(sp + "/" + f, f.get_basename().replace("spruce", "spruce_sapling"), 0.25)
	for slug: String in MODELS:
		n += _model_pieces(slug, MODELS[slug])
	var z := Node3D.new()
	z.name = "ClearZone"
	z.set_script(ZONE)
	n += _save(z, OUT + "clear_zone.tscn")
	print("PIECES: %d scenes in %s" % [n, OUT])
	quit()


func _tree_piece(file: String, name: String, scale: float) -> int:
	var ps := load(TREES_DIR + file) as PackedScene
	if ps == null:
		push_warning("missing " + file)
		return 0
	var root := Node3D.new()
	root.name = name
	root.set_script(PIECE)
	root.set("kind", 0)
	root.set("model", file)
	root.set("model_scale", scale)
	var m := ps.instantiate() as Node3D
	m.name = "Model"
	m.scale = Vector3.ONE * scale
	root.add_child(m)
	m.owner = root
	return _save(root, OUT + "trees/" + name + ".tscn")


func _model_pieces(slug: String, info: Array) -> int:
	var path := MODELS_DIR + slug + "/" + slug + ".gltf"
	var ps := load(path) as PackedScene
	if ps == null:
		push_warning("missing " + path)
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
		root.set_script(PIECE)
		root.set("kind", int(info[0]))
		root.set("model", slug)
		root.set("mesh_index", i)
		root.set("sink", float(info[1]) * aabb.size.y)
		root.set("autumn", float(info[2]))
		root.set("view_distance", float(info[3]))
		var mi := MeshInstance3D.new()
		mi.name = "Model"
		mi.mesh = mesh
		# base of the model at the piece's origin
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
		push_error("save %s: %d" % [path, err])
		return 0
	return 1
