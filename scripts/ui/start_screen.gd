extends Control
## The first screen: choose the world and play.
## - "The cabin forest": the forest designed by hand (world seed 0).
## - "A new forest": a seed (a number or any word) or "Random", then "Play": terrain,
##   stream, path and trees are generated from it during the loading screen.
## Started with test flags (anything but --lang= / --seed= is a test) or with --seed=,
## it goes straight to the cabin.

const GAME := "res://scenes/cabin.tscn"
const WorldScript := preload("res://scripts/util/world.gd")
const LoadingScreen := preload("res://scripts/ui/loading_screen.gd")
## Loaded in the background while the loading screen is already up (they take seconds).
const FOREST := "res://scenes/forest.tscn"
const BG := Color(0.1, 0.075, 0.055)
const INK := Color(0.93, 0.86, 0.74)
const ACCENT := Color(0.86, 0.5, 0.2)

var _seed_edit: LineEdit


func _ready() -> void:
	var direct := false
	var auto := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--autostart="):
			auto = a.trim_prefix("--autostart=") # test of this screen: "presses Play" by itself
		elif a.begins_with("--start-shot="):
			_shot_dir = a.trim_prefix("--start-shot=") # test: photos of this screen per language
		elif not a.begins_with("--lang="):
			direct = true
	if direct:
		_go_now.call_deferred()
		return
	_build()
	if _shot_dir != "":
		_shots.call_deferred()
		return
	if auto != "":
		await get_tree().create_timer(1.0).timeout
		_seed_edit.text = auto
		_play_seed()


func _world() -> Node:
	return get_node("/root/World")


## Tests and --seed=: straight to the cabin.
func _go_now() -> void:
	get_tree().change_scene_to_file(GAME)


## From the buttons: the loading screen appears at once, the scenes of the cabin and of
## the forest load in the background (several seconds), then the game starts. The
## screen is kept across the scene change ("/root/StartLoading"): the cabin takes over
## with its own as soon as it has one.
func _go() -> void:
	if _going:
		return
	_going = true
	var screen: CanvasLayer = LoadingScreen.new()
	screen.name = "StartLoading"
	screen.set_meta("t0", Time.get_ticks_msec())
	get_tree().root.add_child(screen)
	screen.call("set_progress", 0.0, tr("Opening the cabin door"))
	visible = false
	ResourceLoader.load_threaded_request(GAME)
	ResourceLoader.load_threaded_request(FOREST)
	while true:
		var p := [0.0]
		var st := ResourceLoader.load_threaded_get_status(FOREST, p)
		var p2 := [0.0]
		var st2 := ResourceLoader.load_threaded_get_status(GAME, p2)
		if st != ResourceLoader.THREAD_LOAD_IN_PROGRESS and st2 != ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			break
		screen.call("set_progress", 0.03 * (float(p[0]) + float(p2[0])) * 0.5, tr("Opening the cabin door"))
		await get_tree().process_frame
	var game := ResourceLoader.load_threaded_get(GAME) as PackedScene
	# keep the forest scene alive until the cabin loads it (from the cache, at once)
	screen.set_meta("forest_scene", ResourceLoader.load_threaded_get(FOREST))
	if game == null:
		_go_now()
		return
	screen.set_meta("t_change", Time.get_ticks_msec())
	get_tree().change_scene_to_packed(game)


var _going := false
var _shot_dir := ""


## Test: one photo of the screen per language, then the language is put back.
func _shots() -> void:
	var loc := get_node("/root/Locale")
	var before := str(loc.get("language"))
	DirAccess.make_dir_recursive_absolute(_shot_dir)
	for lang: String in loc.call("available"):
		loc.call("set_language", lang)
		await _rebuild()
		await get_tree().create_timer(0.6).timeout
		var path := _shot_dir.path_join("start_%s.png" % lang)
		get_viewport().get_texture().get_image().save_png(path)
		print("START: %s" % path)
	loc.call("set_language", before)
	get_tree().quit()


func _play_cabin_forest() -> void:
	_world().set("world_seed", WorldScript.CABIN_FOREST)
	_go()


func _play_seed() -> void:
	var s := WorldScript.seed_from_text(_seed_edit.text)
	if s == WorldScript.CABIN_FOREST:
		s = WorldScript.random_seed()
		_seed_edit.text = str(s)
	_world().set("world_seed", s)
	_go()


func _random() -> void:
	_seed_edit.text = str(WorldScript.random_seed())


func _build() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 18)
	box.custom_minimum_size = Vector2(520, 0)
	center.add_child(box)
	var title := _label("Woodland", 64)
	title.add_theme_color_override("font_color", ACCENT)
	box.add_child(title)
	box.add_child(_label(tr("A cabin, a workbench and a fire in an autumn forest"), 20))
	box.add_child(_gap(24))
	var cabin := _button(tr("The cabin forest"))
	cabin.pressed.connect(_play_cabin_forest)
	box.add_child(cabin)
	box.add_child(_label(tr("The forest around the cabin, designed by hand."), 16))
	box.add_child(_gap(20))
	box.add_child(_label(tr("A new forest"), 28))
	box.add_child(_label(tr("Hills, stream, path and trees come from a seed: the same seed is always the same forest."), 16))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	_seed_edit = LineEdit.new()
	_seed_edit.placeholder_text = tr("Seed: a number or a word")
	_seed_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_seed_edit.custom_minimum_size = Vector2(0, 44)
	_seed_edit.add_theme_font_size_override("font_size", 20)
	_seed_edit.text = str(WorldScript.random_seed())
	_seed_edit.text_submitted.connect(func(_t: String) -> void: _play_seed())
	row.add_child(_seed_edit)
	var rnd := _button(tr("Random"))
	rnd.custom_minimum_size = Vector2(130, 44)
	rnd.pressed.connect(_random)
	row.add_child(rnd)
	box.add_child(row)
	var play := _button(tr("Play the new forest"))
	play.pressed.connect(_play_seed)
	box.add_child(play)
	box.add_child(_gap(10))
	box.add_child(_label(tr("Generating a new forest takes a minute or two: the whole world is built, every tree ready for the axe."), 14))
	_add_language_picker()
	cabin.grab_focus()


## Top right: the language (remembered for the next start by the Locale autoload).
## Changing it rebuilds the screen in the new language, keeping the typed seed.
func _add_language_picker() -> void:
	var loc := get_node_or_null("/root/Locale")
	if loc == null:
		return
	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	row.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	row.position += Vector2(-24.0, 20.0)
	row.add_theme_constant_override("separation", 8)
	var l := Label.new()
	l.text = tr("Language")
	l.add_theme_color_override("font_color", INK)
	l.add_theme_font_size_override("font_size", 18)
	row.add_child(l)
	var pick := OptionButton.new()
	pick.add_theme_font_size_override("font_size", 18)
	var langs: Array = loc.call("available")
	for i in langs.size():
		pick.add_item(str(loc.call("display_name", langs[i])), i)
		if langs[i] == str(loc.get("language")):
			pick.select(i)
	pick.item_selected.connect(func(i: int) -> void:
		loc.call("set_language", langs[i])
		_rebuild())
	row.add_child(pick)
	add_child(row)


func _rebuild() -> void:
	var typed := _seed_edit.text
	for c in get_children():
		c.queue_free()
	await get_tree().process_frame
	_build()
	_seed_edit.text = typed


func _label(text: String, size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", INK)
	return l


func _button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 52)
	b.add_theme_font_size_override("font_size", 22)
	return b


func _gap(h: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	return c
