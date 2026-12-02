extends SceneTree
## Generates the terrain of the cabin forest (world seed 0, the hand-designed one)
## and the scene scenes/forest.tscn. Worlds from other seeds are built at runtime
## by the same code (scripts/outdoor/terrain_builder.gd) and never saved.
## To be rerun when the layout of the cabin forest changes (forest_layout.gd).
## Usage (with the window: Terrain3D needs the video card):
##   godot --path . --script res://tools/forest/generate_forest.gd
## Writes:
##   scenes/forest/terrain/terrain3d_*.res  (heights, textures, colours per region)
##   scenes/forest/fields.res               (distances from path and stream, bed height)
##   scenes/forest.tscn                    (Terrain3D already configured + forest.gd)
## The hand-placed pieces (HandPlaced) of the existing scene are kept.
## Afterwards the terrain can be touched up by hand in the editor with the Terrain3D brushes:
## but if the generator is rerun the touch-ups are lost.

const Layout := preload("res://scripts/outdoor/forest_layout.gd")
const TerrainBuilder := preload("res://scripts/outdoor/terrain_builder.gd")
const ForestScript := preload("res://scripts/outdoor/forest.gd")
const OUT := "res://scenes/forest/"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var t0 := Time.get_ticks_msec()
	var L := Layout.new(0)
	var data := TerrainBuilder.build(L, true)
	# --- Terrain3D ---------------------------------------------------------------
	var root := Node3D.new()
	root.name = "Forest"
	get_root().add_child(root)
	var cam := Camera3D.new()
	get_root().add_child(cam)
	var terrain := TerrainBuilder.make_terrain(root, data, null, null) as Terrain3D
	terrain.set_camera(cam)
	TerrainBuilder.setup_material(terrain)
	TerrainBuilder.setup_assets(terrain)
	var ford: Vector2 = data["ford"]
	print("FOREST: regions %d, height at (0, 8) = %.2f, at the ford = %.2f" % [terrain.data.get_region_count(),
		terrain.data.get_height(Vector3(0, 0, 8)), terrain.data.get_height(Vector3(ford.x, 0, ford.y))])
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT + "terrain"))
	for old in DirAccess.get_files_at(OUT + "terrain"):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(OUT + "terrain/" + old))
	terrain.data.save_directory(OUT + "terrain")
	ResourceSaver.save(terrain.assets, OUT + "terrain_textures.tres")
	ResourceSaver.save(terrain.material, OUT + "terrain_material.tres")
	# fields for the placement of trees and plants (1 m grid)
	ResourceSaver.save(data["fields"], OUT + "fields.res")
	# the scene: a new Terrain3D (outside the tree) that reads the saved folder.
	# (changing data_directory on the live node makes Terrain3D crash)
	var scene_root := Node3D.new()
	scene_root.name = "Forest"
	scene_root.set_script(ForestScript)
	var t2 := Terrain3D.new()
	t2.name = "Terrain3D"
	t2.vertex_spacing = Layout.VERTEX_SPACING
	t2.free_editor_textures = false
	t2.mesh_lods = terrain.mesh_lods
	t2.mesh_size = terrain.mesh_size
	t2.cast_shadows = RenderingServer.SHADOW_CASTING_SETTING_ON
	t2.data_directory = OUT + "terrain"
	t2.assets = load(OUT + "terrain_textures.tres")
	t2.material = load(OUT + "terrain_material.tres")
	scene_root.add_child(t2)
	t2.owner = scene_root
	_keep_from_old_scene(scene_root)
	var ps := PackedScene.new()
	var err := ps.pack(scene_root)
	if err == OK:
		err = ResourceSaver.save(ps, "res://scenes/forest.tscn")
	print("FOREST: scene saved (%s) in %d ms" % [error_string(err), Time.get_ticks_msec() - t0])
	quit(0 if err == OK else 1)


## The hand-placed pieces ("HandPlaced") and the world preview of the previous scene
## move into the new scene: regenerating the terrain does not delete the work done
## in the editor.
func _keep_from_old_scene(scene_root: Node3D) -> void:
	var path := "res://scenes/forest.tscn"
	if not ResourceLoader.exists(path):
		return
	var old_ps := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	if old_ps == null:
		return
	var old := old_ps.instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE)
	for keep in ["HandPlaced", "WorldPreview"]:
		var node := old.get_node_or_null(keep)
		if node == null:
			continue
		var owned: Array[Node] = [node]
		for n in node.find_children("*", "", true, false):
			if n.owner == old:
				owned.append(n)
		old.remove_child(node)
		scene_root.add_child(node)
		for n in owned:
			n.owner = scene_root
		print("FOREST: kept %s (%d nodes)" % [keep, owned.size()])
	old.free()
