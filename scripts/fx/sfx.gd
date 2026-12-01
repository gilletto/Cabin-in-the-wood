extends Node
## Suoni del banco e degli oggetti di legno (non posizionali): registrazioni
## vere (Freesound, CC0) in assets/audio/legno/, caricate per prefisso
## (vedi assets/audio/legno/LEGGIMI.md). Si suona per nome di gruppo
## ("banco_sega") o con i vecchi nomi brevi ("saw"), che restano validi.

const SoundBank := preload("res://scripts/fx/sound_bank.gd")
const SOUND_DIR := "res://assets/audio/legno/"

## Vecchi nomi brevi → gruppo di file.
const ALIAS := {
	"chop": "banco_ascia",
	"knock": "banco_scalpello",
	"tap": "banco_tocco",
	"thud": "ciocco_urto",
	"shave": "banco_coltello",
	"saw": "banco_sega",
	"sand": "banco_carta",
}
## Se un gruppo non ha file si usa il più simile.
const FALLBACK := {
	"banco_sgorbia": "banco_coltello",
	"banco_due_manici": "banco_coltello",
	"banco_raschietto": "banco_carta",
	"ciocco_urto": "banco_tocco",
	"griglia_tocco": "banco_tocco",
	"sacco_fruscio": "banco_carta",
	"accendifuoco": "sacco_fruscio",
}
## Correzione di volume per gruppo (dB): porta ogni gruppo circa al volume
## percepito dei vecchi suoni sintetici, su cui sono tarate le chiamate a play()
## (misurato in LUFS, 1/12/2026). Dove pareggiare del tutto farebbe saturare i
## colpi secchi (picco del file + volume della chiamata sopra -1 dBFS) si alza meno.
const TRIM_DB := {
	"banco_ascia": 4.0,
	"banco_scalpello": 4.0,
	"banco_tocco": 8.0,
	"banco_coltello": 4.0,
	"banco_sgorbia": 4.0,
	"banco_due_manici": -1.5,
	"banco_raschietto": 3.5,
	"banco_sega": 3.0,
	"banco_carta": 5.0,
	"ciocco_urto": 4.5,
	"griglia_tocco": 3.0,
	"sacco_fruscio": 5.0,
	"accendifuoco": 7.0,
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
