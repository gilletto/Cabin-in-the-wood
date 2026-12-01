extends Node
## Suoni provvisori generati via codice, così il prototipo non richiede file
## audio. Andranno sostituiti con registrazioni vere (Freesound, Sonniss GDC).

const RATE := 44100

var _streams := {}
var _players: Array[AudioStreamPlayer] = []
var _next := 0


func _ready() -> void:
	_streams["knock"] = _knock(620.0, 0.18, 0.55)
	_streams["chop"] = _knock(240.0, 0.32, 0.9)
	_streams["tap"] = _knock(900.0, 0.08, 0.3)
	_streams["thud"] = _knock(140.0, 0.35, 0.6)
	_streams["shave"] = _noise(0.16, 0.3, 0.0)
	_streams["saw"] = _noise(0.22, 0.65, 1.0)
	_streams["sand"] = _noise(0.14, 0.85, 0.0)
	for i in 12:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_players.append(p)


func play(sound: String, volume_db := 0.0, pitch_var := 0.08) -> void:
	if not _streams.has(sound):
		return
	var p := _players[_next]
	_next = (_next + 1) % _players.size()
	p.stream = _streams[sound]
	p.volume_db = volume_db
	p.pitch_scale = 1.0 + randf_range(-pitch_var, pitch_var)
	p.play()


# Colpo secco su legno: tre risonanze che si spengono in fretta + un "clic".
func _knock(freq: float, dur: float, noise: float) -> AudioStreamWAV:
	var n := int(dur * RATE)
	var data := PackedByteArray()
	data.resize(n * 2)
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		var body := sin(TAU * freq * t) * exp(-t * 22.0) * 0.55
		body += sin(TAU * freq * 2.37 * t) * exp(-t * 40.0) * 0.25
		body += sin(TAU * freq * 0.51 * t) * exp(-t * 16.0) * 0.2
		lp += (randf_range(-1.0, 1.0) - lp) * 0.35
		var s := clampf(body + lp * exp(-t * 140.0) * noise, -1.0, 1.0)
		data.encode_s16(i * 2, int(s * 30000.0))
	return _wav(data)


# Fruscio: rumore filtrato con un inviluppo; "rasp" aggiunge il ritmo dei denti della sega.
func _noise(dur: float, brightness: float, rasp: float) -> AudioStreamWAV:
	var n := int(dur * RATE)
	var data := PackedByteArray()
	data.resize(n * 2)
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		var env := minf(t / 0.015, 1.0) * clampf((dur - t) / (dur * 0.6), 0.0, 1.0)
		lp += (randf_range(-1.0, 1.0) - lp) * brightness
		var mod := 1.0 - rasp * 0.5 * (1.0 + sin(TAU * 38.0 * t))
		var s := clampf(lp * env * mod * 0.9, -1.0, 1.0)
		data.encode_s16(i * 2, int(s * 30000.0))
	return _wav(data)


func _wav(data: PackedByteArray) -> AudioStreamWAV:
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = data
	return w
