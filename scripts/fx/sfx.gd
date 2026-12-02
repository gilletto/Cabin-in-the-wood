extends Node
## Suoni del banco e degli oggetti di legno (non posizionali): registrazioni
## vere (Freesound, CC0) in assets/audio/wood/, caricate per prefisso
## (vedi assets/audio/wood/README.md). Si suona per nome di gruppo
## ("bench_saw") o con i vecchi nomi brevi ("saw"), che restano validi.

const SoundBank := preload("res://scripts/fx/sound_bank.gd")
const SOUND_DIR := "res://assets/audio/wood/"

## Vecchi nomi brevi → gruppo di file.
const ALIAS := {
	"chop": "bench_axe",
	"knock": "bench_chisel",
	"tap": "bench_tap",
	"thud": "log_knock",
	"shave": "bench_knife",
	"saw": "bench_saw",
	"sand": "bench_sandpaper",
}
## Se un gruppo non ha file si usa il più simile.
const FALLBACK := {
	"bench_gouge": "bench_knife",
	"bench_drawknife": "bench_knife",
	"bench_scraper": "bench_sandpaper",
	"log_knock": "bench_tap",
	"grate_tap": "bench_tap",
	"bag_rustle": "bench_sandpaper",
	"firelighter": "bag_rustle",
}
## Correzione di volume per gruppo (dB): porta ogni gruppo circa al volume
## percepito dei vecchi suoni sintetici, su cui sono tarate le chiamate a play()
## (misurato in LUFS, 1/12/2026). Dove pareggiare del tutto farebbe saturare i
## colpi secchi (picco del file + volume della chiamata sopra -1 dBFS) si alza meno.
const TRIM_DB := {
	"bench_axe": 4.0,
	"bench_chisel": 4.0,
	"bench_tap": 8.0,
	"bench_knife": 4.0,
	"bench_gouge": 4.0,
	"bench_drawknife": -1.5,
	"bench_scraper": 3.5,
	"bench_saw": 3.0,
	"bench_sandpaper": 5.0,
	"log_knock": 4.5,
	"grate_tap": 3.0,
	"bag_rustle": 5.0,
	"firelighter": 7.0,
}

var _groups := {}
var _last := {}
var _players: Array[AudioStreamPlayer] = []
var _next := 0


func _ready() -> void:
	_groups = SoundBank.load_dir(SOUND_DIR)
	for i in 12:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_players.append(p)


func has_sound(sound: String) -> bool:
	return _resolve(sound) != ""


## Suona una variante a caso del gruppo `sound` (o di un vecchio nome breve).
func play(sound: String, volume_db := 0.0, pitch_var := 0.08) -> void:
	var group := _resolve(sound)
	if group == "":
		return
	var st := SoundBank.pick(_groups[group], group, _last)
	var p := _players[_next]
	_next = (_next + 1) % _players.size()
	p.stream = st
	p.volume_db = volume_db + float(TRIM_DB.get(group, 0.0))
	# registrazioni vere: poca variazione di tono basta, troppa si sente finta
	var pv := minf(pitch_var, 0.1) * 0.6
	p.pitch_scale = 1.0 + randf_range(-pv, pv)
	p.play()


func _resolve(sound: String) -> String:
	var g: String = ALIAS.get(sound, sound)
	for i in 3:
		if _groups.has(g):
			return g
		if not FALLBACK.has(g):
			return ""
		g = FALLBACK[g]
	return ""
