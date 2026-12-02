extends CanvasLayer
## Bench interface: tool icons (click to change), gesture hint,
## performance counter (F3) and controls help (H).

signal tool_selected(index: int)
signal view_selected(index: int)
signal roll_selected(direction: float) ## -1 counter-clockwise, +1 clockwise (90°)
signal timer_toggled
signal timer_reset

const ToolIcons := preload("res://scripts/ui/tool_icons.gd")
const CREAM := Color(0.96, 0.9, 0.8)
## Help text, one line per entry: each line is translated on its own (see _help_text).
const HELP := """Left button: use the tool
Right button + drag: rotate the piece
   (trackpad: Alt + drag)
Shift + right button: move the piece
Scroll wheel: zoom in / out
Middle button or WASD: move the view
Q / E: turn the piece    Arrows: 15° steps
   Ctrl+arrows: 90°  Shift+←/→: roll
Views: panel on the left or numeric keypad
   7 / 1 / 3 (Ctrl = opposite), 5 = 3/4 view
P: perspective / orthographic
V: vertical / horizontal saw
1-8 or click the icons: change tool
Shift (held): thin pass
G: guide shape (off, visible, protected)
C: reference spoon on the bench
T: sandpaper grit
Z (hold): rewind    R: put back in place
N: new piece   M: another shape   Del: clear the table
F3: performance      F4: graphics quality
K: stopwatch (start/pause)   Ctrl+K: reset
H: hide the help"""

var _buttons: Array[Button] = []
var _info: Array = []
var _hint: Label
var _perf: Label
var _help: Label
var _status: Label
var _cursor: Label # how much is missing to the shape, next to the cursor
var _timer_label: Label
var _timer_button: Button


func build(info: Array) -> void:
	_info = info
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# tool bar at the bottom centre
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _box(Color(0.1, 0.075, 0.055, 0.85), 14, 10))
	root.add_child(panel)
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 1.0
	panel.anchor_bottom = 1.0
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	panel.offset_bottom = -16.0
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	panel.add_child(row)
	var group := ButtonGroup.new()
	for i in info.size():
		var b := Button.new()
		b.toggle_mode = true
		b.button_group = group
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(104, 96)
		b.icon = ToolIcons.get_icon(i, 64)
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		b.text = "%d  %s" % [i + 1, tr(info[i]["name"])]
		b.tooltip_text = tr("%s  (key %d)") % [tr(info[i]["name"]), i + 1] + "\n" + tr(info[i]["hint"])
		b.add_theme_font_size_override("font_size", 13)
		_style_button(b)
		b.pressed.connect(func() -> void: tool_selected.emit(i))
		row.add_child(b)
		_buttons.append(b)

	# gesture hint, above the bar
	_hint = _label(18)
	root.add_child(_hint)
	_hint.anchor_left = 0.0
	_hint.anchor_right = 1.0
	_hint.anchor_top = 1.0
	_hint.anchor_bottom = 1.0
	_hint.offset_top = -158.0
	_hint.offset_bottom = -128.0
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	# performance counter, top left
	_perf = _label(14)
	root.add_child(_perf)
	_perf.position = Vector2(16.0, 12.0)

	# controls help, top right
	_help = _label(14)
	_help.text = _help_text()
	root.add_child(_help)
	_help.anchor_left = 1.0
	_help.anchor_right = 1.0
	_help.offset_left = -330.0
	_help.offset_right = -16.0
	_help.offset_top = 12.0

	# guide shape and graphics quality status, bottom left
	_status = _label(15)
	root.add_child(_status)
	_status.anchor_top = 1.0
	_status.anchor_bottom = 1.0
	_status.offset_left = 16.0
	# above the tool bar, so it does not overlap the icons
	_status.offset_top = -230.0
	_status.offset_bottom = -168.0
	_status.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_status.grow_vertical = Control.GROW_DIRECTION_BEGIN # with more lines it grows upwards

	_cursor = _label(15)
	_cursor.visible = false
	root.add_child(_cursor)

	# stopwatch at the top centre: to measure how long carving takes
	var tp := PanelContainer.new()
	tp.add_theme_stylebox_override("panel", _box(Color(0.1, 0.075, 0.055, 0.85), 12, 6))
	root.add_child(tp)
	tp.anchor_left = 0.5
	tp.anchor_right = 0.5
	tp.grow_horizontal = Control.GROW_DIRECTION_BOTH
	tp.offset_top = 10.0
	var trow := HBoxContainer.new()
	trow.add_theme_constant_override("separation", 6)
	tp.add_child(trow)
	_timer_label = _label(20)
	_timer_label.text = "00:00"
	_timer_label.custom_minimum_size = Vector2(70, 0)
	_timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	trow.add_child(_timer_label)
	_timer_button = Button.new()
	_timer_button.text = tr("Start")
	_timer_button.focus_mode = Control.FOCUS_NONE
	_timer_button.custom_minimum_size = Vector2(70, 30)
	_timer_button.tooltip_text = tr("Stopwatch: start / pause (K)")
	_style_button(_timer_button)
	_timer_button.pressed.connect(func() -> void: timer_toggled.emit())
	trow.add_child(_timer_button)
	var rb := Button.new()
	rb.text = tr("Reset")
	rb.focus_mode = Control.FOCUS_NONE
	rb.custom_minimum_size = Vector2(64, 30)
	rb.tooltip_text = tr("Stopwatch: reset (Ctrl+K)")
	_style_button(rb)
	rb.pressed.connect(func() -> void: timer_reset.emit())
	trow.add_child(rb)


## Views panel, on the left at mid height (like the view cube of a 3D editor).
func build_views(names: Array) -> void:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _box(Color(0.1, 0.075, 0.055, 0.85), 12, 8))
	add_child(panel)
	panel.anchor_top = 0.5
	panel.anchor_bottom = 0.5
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	panel.offset_left = 16.0
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	panel.add_child(col)
	var title := _label(13)
	title.text = tr("View")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)
	for i in names.size():
		var b := Button.new()
		b.text = tr(names[i])
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(92, 30)
		b.add_theme_font_size_override("font_size", 13)
		_style_button(b)
		b.tooltip_text = tr("Align the piece: %s face towards you") % tr(names[i]).to_lower()
		b.pressed.connect(func() -> void: view_selected.emit(i))
		col.add_child(b)
	# rolls the piece in the screen plane: standing / lying
	var roll := HBoxContainer.new()
	roll.add_theme_constant_override("separation", 4)
	col.add_child(roll)
	for d: float in [-1.0, 1.0]:
		var b := Button.new()
		b.text = "‹ 90°" if d < 0.0 else "90° ›"
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(44, 30)
		b.add_theme_font_size_override("font_size", 12)
		_style_button(b)
		b.tooltip_text = tr("Rotate the piece by 90° %s (standing / lying)") % (
				tr("counter-clockwise") if d < 0.0 else tr("clockwise")) + "\n" + tr("Shift + %s") % ("←" if d < 0.0 else "→")
		b.pressed.connect(func() -> void: roll_selected.emit(d))
		roll.add_child(b)
	var keys := _label(11)
	keys.text = tr("Arrows: 15°  Ctrl: 90°") + "\n" + tr("Shift+←/→: roll") + "\n" + tr("Keypad 7/1/3") + "\n" + tr("P: orthographic")
	keys.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(keys)


func set_selected(i: int) -> void:
	for k in _buttons.size():
		_buttons[k].set_pressed_no_signal(k == i)
	if i >= 0 and i < _info.size():
		_hint.text = "%s: %s" % [tr(_info[i]["name"]), tr(_info[i]["hint"])]


## Stopwatch: elapsed seconds and whether it is running.
func set_timer(seconds: float, running: bool) -> void:
	var s := int(seconds)
	_timer_label.text = "%02d:%02d" % [s / 60, s % 60]
	_timer_label.modulate = Color(1, 1, 1) if running else Color(1, 1, 1, 0.6)
	_timer_button.text = tr("Pause") if running else (tr("Start") if seconds <= 0.0 else tr("Resume"))


func set_perf(text: String) -> void:
	_perf.text = text


func set_status(text: String) -> void:
	_status.text = text


## Small text next to the cursor (empty = hidden).
func set_cursor_info(text: String, pos: Vector2, color: Color = CREAM) -> void:
	_cursor.visible = text != ""
	if text == "":
		return
	_cursor.text = text
	_cursor.position = pos + Vector2(22.0, 14.0)
	_cursor.add_theme_color_override("font_color", color)


func toggle_perf() -> void:
	_perf.visible = not _perf.visible


func toggle_help() -> void:
	_help.visible = not _help.visible


# The help text with every line translated separately.
func _help_text() -> String:
	var lines := PackedStringArray()
	for line in HELP.split("\n"):
		lines.append(tr(line))
	return "\n".join(lines)


func _label(font_size: int) -> Label:
	var l := Label.new()
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", CREAM)
	l.add_theme_color_override("font_outline_color", Color(0.05, 0.03, 0.02, 0.9))
	l.add_theme_constant_override("outline_size", 5)
	return l


func _style_button(b: Button) -> void:
	b.add_theme_stylebox_override("normal", _box(Color(0.2, 0.15, 0.11, 0.95), 10, 6))
	b.add_theme_stylebox_override("hover", _box(Color(0.29, 0.21, 0.15, 0.95), 10, 6))
	var sel := _box(Color(0.55, 0.37, 0.18, 0.98), 10, 6)
	sel.border_color = CREAM
	sel.set_border_width_all(2)
	b.add_theme_stylebox_override("pressed", sel)
	b.add_theme_stylebox_override("hover_pressed", sel)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	for c in ["font_color", "font_hover_color", "icon_normal_color", "icon_hover_color"]:
		b.add_theme_color_override(c, CREAM)
	for c in ["font_pressed_color", "font_hover_pressed_color", "icon_pressed_color", "icon_hover_pressed_color"]:
		b.add_theme_color_override(c, Color.WHITE)


func _box(color: Color, radius: int, margin: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(margin)
	return s
