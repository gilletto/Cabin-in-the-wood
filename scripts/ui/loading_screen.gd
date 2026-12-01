extends CanvasLayer
## Schermata di caricamento: sfondo caldo, titolo, barra di avanzamento con la
## fase in corso e frasi d'attesa generate combinando pezzi (cambiano ogni pochi
## secondi, mai due volte di fila uguali), più qualche consiglio vero sul gioco.
## Uso: set_progress(0..1, "fase"); finish() la dissolve e la toglie.

const SUBJECTS := ["Il torrente", "Un picchio", "La nebbia del mattino", "Il vento", "Una ghiandaia",
	"Lo scoiattolo", "Il muschio", "Una volpe curiosa", "Il vecchio faggio", "La brina",
	"Un riccio", "Il fumo del camino", "Una cinciallegra", "La quercia più grande", "Il sentiero"]
const ACTIONS := ["cerca la sua strada tra i sassi", "conta le foglie cadute", "si stiracchia tra i faggi",
	"ripassa il sentiero fino al guado", "nasconde le ghiande per l'inverno", "si scalda al sole del tramonto",
	"ascolta il rumore dell'ascia", "sistema i rami secchi", "annusa l'odore della resina",
	"prova a contare gli anelli di un ceppo", "aspetta che il tè sia pronto", "si posa sulla catasta",
	"segue le orme fino alla casetta", "fa il giro largo attorno alle felci", "guarda le foglie scendere"]
const TIPS := [
	"Consiglio: colpi dritti sotto e inclinati sopra aprono la tacca dal lato dove vuoi farlo cadere.",
	"Consiglio: il taglio dall'altra parte va un filo più in alto della base della tacca.",
	"Consiglio: lascia una striscia di legno intera, la cerniera: è lei che guida l'albero.",
	"Consiglio: quando l'albero scricchiola, allontanati dal lato della tacca.",
	"Consiglio: tira indietro il mouse fino al verde della barra per il colpo migliore.",
	"Consiglio: con la rotellina inclini la lama; il clic destro passa da dritta a 45°.",
	"Consiglio: F7 cambia l'ora del giorno, F6 lo stile, F4 la qualità grafica.",
]
const PHRASE_SECONDS := 3.2

var _bg: ColorRect
var _title: Label
var _phrase: Label
var _phase: Label
var _bar: Control
var _progress := 0.0
var _shown := 0.0
var _t := 0.0
var _last := ""
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	layer = 100
	_rng.randomize()
	_bg = ColorRect.new()
	_bg.color = Color(0.075, 0.055, 0.045)
	_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bg)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 18)
	_bg.add_child(box)
	_title = _label(46, Color(0.95, 0.84, 0.66))
	_title.text = "Woodland"
	box.add_child(_title)
	_phrase = _label(20, Color(0.88, 0.8, 0.7))
	_phrase.custom_minimum_size = Vector2(900, 60)
	_phrase.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_phrase)
	_bar = Control.new()
	_bar.custom_minimum_size = Vector2(520, 14)
	_bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_bar.draw.connect(_draw_bar)
	box.add_child(_bar)
	_phase = _label(15, Color(0.7, 0.62, 0.54))
	box.add_child(_phase)
	_next_phrase()


func _label(size: int, color: Color) -> Label:
	var l := Label.new()
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


func set_progress(f: float, phase_text := "") -> void:
	_progress = clampf(maxf(f, _progress), 0.0, 1.0)
	if phase_text != "":
		_phase.text = phase_text


## Dissolvenza e via.
func finish(seconds := 0.8) -> void:
	_progress = 1.0
	var tw := create_tween()
	tw.tween_property(_bg, "modulate:a", 0.0, seconds).set_delay(0.25)
	tw.tween_callback(queue_free)


func _process(delta: float) -> void:
	_t += delta
	if _t >= PHRASE_SECONDS:
		_t = 0.0
		_next_phrase()
	# la barra segue il valore vero con un po' di morbidezza
	_shown = lerpf(_shown, _progress, 1.0 - exp(-delta * 6.0))
	_bar.queue_redraw()


func _next_phrase() -> void:
	var text := _last
	var guard := 0
	while text == _last and guard < 10:
		guard += 1
		if _rng.randf() < 0.3:
			text = TIPS[_rng.randi() % TIPS.size()]
		else:
			text = "%s %s…" % [SUBJECTS[_rng.randi() % SUBJECTS.size()], ACTIONS[_rng.randi() % ACTIONS.size()]]
	_last = text
	_phrase.text = text


func _draw_bar() -> void:
	var r := Rect2(Vector2.ZERO, _bar.size)
	_bar.draw_rect(r, Color(1, 1, 1, 0.08))
	_bar.draw_rect(Rect2(r.position, Vector2(r.size.x * _shown, r.size.y)), Color(0.86, 0.58, 0.28, 0.9))
	_bar.draw_rect(r, Color(0.9, 0.75, 0.55, 0.35), false, 1.0)
