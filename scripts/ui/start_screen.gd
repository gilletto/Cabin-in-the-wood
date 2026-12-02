extends Control
## The first screen: choose the world and play.
## - "The cabin forest": the forest designed by hand (world seed 0).
## - "A new forest": a seed (a number or any word) or "Random", then "Play": terrain,
##   stream, path and trees are generated from it during the loading screen.
## Started with test flags (anything but --lang= / --seed= is a test) or with --seed=,
## it goes straight to the cabin.

const GAME := "res://scenes/cabin.tscn"
const WorldScript := preload("res://scripts/util/world.gd")
const BG := Color(0.1, 0.075, 0.055)
const INK := Color(0.93, 0.86, 0.74)
const ACCENT := Color(0.86, 0.5, 0.2)

var _seed_edit: LineEdit


func _ready() -> void:
	var direct := false
	for a in OS.get_cmdline_user_args():
		if not a.begins_with("--lang="):
			direct = true
	if direct:
		_go.call_deferred()
		return
	_build()


func _world() -> Node:
	return get_node("/root/World")


func _go() -> void:
	get_tree().change_scene_to_file(GAME)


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
	cabin.grab_focus()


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
