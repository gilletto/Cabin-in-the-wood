extends CanvasLayer
## Interfaccia della casetta (fuori dal banco): mirino, scritta dell'azione
## ("E — Camino"), aiuti piccoli nell'angolo secondo la modalità, stato del
## fuoco, contatore delle prestazioni (F3) e dissolvenza a nero.
## Stesso stile del banco: crema su marrone scuro, angoli tondi.

const CREAM := Color(0.96, 0.9, 0.8)
const PANEL := Color(0.1, 0.075, 0.055, 0.78)

var _root: Control
var _dot: Control
var _prompt_panel: PanelContainer
var _prompt: Label
var _hints: Label
var _status: Label
var _perf: Label
var _tooltip: Label
var _toast: Label
var _fade: ColorRect
var _dot_alpha := 0.0
var _dot_target := 0.0
var _dot_hot := 0.0 ## 1 quando il mirino è su qualcosa di interattivo
var _dot_hot_target := 0.0
var _prompt_alpha := 0.0
var _prompt_target := 0.0
var _toast_time := 0.0


func _ready() -> void:
	layer = 5
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	# mirino: un puntino che si allarga un poco sugli oggetti con cui si interagisce
	_dot = Control.new()
	_dot.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dot.draw.connect(_draw_dot)
	_root.add_child(_dot)

	_prompt_panel = PanelContainer.new()
	_prompt_panel.add_theme_stylebox_override("panel", _box(PANEL, 12, 8))
	_prompt_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt_panel.anchor_left = 0.5
	_prompt_panel.anchor_right = 0.5
	_prompt_panel.anchor_top = 0.5
	_prompt_panel.anchor_bottom = 0.5
	_prompt_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_prompt_panel.offset_top = 34.0
	_root.add_child(_prompt_panel)
	_prompt = _label(17)
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_panel.add_child(_prompt)
	_prompt_panel.modulate.a = 0.0

	_hints = _label(13)
	_hints.anchor_top = 1.0
	_hints.anchor_bottom = 1.0
	_hints.offset_left = 18.0
	_hints.offset_top = -18.0
	_hints.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hints.modulate.a = 0.8
	_root.add_child(_hints)

	_status = _label(15)
	_status.anchor_left = 1.0
	_status.anchor_right = 1.0
	_status.offset_right = -18.0
	_status.offset_top = 14.0
	_status.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_root.add_child(_status)

	_perf = _label(12)
	_perf.offset_left = 18.0
	_perf.offset_top = 14.0
	_perf.visible = false
	_root.add_child(_perf)

	_tooltip = _label(14)
	_tooltip.visible = false
	_root.add_child(_tooltip)

	_toast = _label(16)
	_toast.anchor_left = 0.5
	_toast.anchor_right = 0.5
	_toast.offset_top = 60.0
	_toast.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.modulate.a = 0.0
	_root.add_child(_toast)

	_fade = ColorRect.new()
	_fade.color = Color(0.0, 0.0, 0.0, 0.0)
	_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_fade)


func _process(delta: float) -> void:
	var k := 1.0 - exp(-delta * 12.0)
	_dot_alpha = lerpf(_dot_alpha, _dot_target, k)
	_dot_hot = lerpf(_dot_hot, _dot_hot_target, k)
	_dot.queue_redraw()
	_prompt_alpha = lerpf(_prompt_alpha, _prompt_target, 1.0 - exp(-delta * 14.0))
	_prompt_panel.modulate.a = _prompt_alpha
	if _toast_time > 0.0:
		_toast_time -= delta
		_toast.modulate.a = clampf(_toast_time / 0.4, 0.0, 1.0)


func _draw_dot() -> void:
	if _dot_alpha < 0.01:
		return
	var c := _dot.size * 0.5
	var r := lerpf(2.2, 4.0, _dot_hot)
	_dot.draw_circle(c, r + 1.4, Color(0.05, 0.03, 0.02, 0.55 * _dot_alpha))
	_dot.draw_circle(c, r, Color(CREAM.r, CREAM.g, CREAM.b, (0.75 + 0.25 * _dot_hot) * _dot_alpha))
	if _dot_hot > 0.05:
		_dot.draw_arc(c, r + 6.0, 0.0, TAU, 32, Color(CREAM.r, CREAM.g, CREAM.b, 0.5 * _dot_hot * _dot_alpha), 1.5, true)


## Mirino visibile (camminando, seduti) e "acceso" sopra un oggetto interattivo.
func set_crosshair(on: bool, hot := false) -> void:
	_dot_target = 1.0 if on else 0.0
	_dot_hot_target = 1.0 if hot else 0.0


## Scritta dell'azione sotto il mirino (vuota = nascosta, con dissolvenza).
func set_prompt(text: String) -> void:
	if text != "":
		_prompt.text = text
	_prompt_target = 1.0 if text != "" else 0.0


func set_hints(text: String) -> void:
	_hints.text = text


func set_status(text: String) -> void:
	_status.text = text


func set_perf(text: String) -> void:
	_perf.text = text


func toggle_perf() -> void:
	_perf.visible = not _perf.visible


func perf_visible() -> bool:
	return _perf.visible


## Testo vicino al cursore (modalità camino): vuoto = nascosto.
func set_tooltip(text: String, pos: Vector2) -> void:
	_tooltip.visible = text != ""
	if text != "":
		_tooltip.text = text
		_tooltip.position = pos + Vector2(20.0, 16.0)


## Messaggio breve al centro in alto (es. "Qualità: Alta"), si spegne da solo.
func toast(text: String, seconds := 1.6) -> void:
	_toast.text = text
	_toast_time = seconds
	_toast.modulate.a = 1.0


## Dissolvenza a nero: alpha 0 = scena visibile, 1 = nero.
func fade_to(alpha: float, seconds: float) -> Tween:
	var tw := create_tween()
	tw.tween_property(_fade, "color:a", alpha, maxf(seconds, 0.01))
	return tw


func set_fade(alpha: float) -> void:
	_fade.color.a = alpha


func _label(font_size: int) -> Label:
	var l := Label.new()
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", CREAM)
	l.add_theme_color_override("font_outline_color", Color(0.05, 0.03, 0.02, 0.9))
	l.add_theme_constant_override("outline_size", 5)
	return l


func _box(color: Color, radius: int, margin: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = margin + 6
	sb.content_margin_right = margin + 6
	sb.content_margin_top = margin * 0.5
	sb.content_margin_bottom = margin * 0.5
	return sb
