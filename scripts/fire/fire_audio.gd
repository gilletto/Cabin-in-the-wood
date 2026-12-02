extends Node3D
## Fire sounds. If res://assets/audio/fire/ contains the real recordings
## (see README.md in there) it uses those, otherwise it synthesizes them in code:
## - two looping "beds" (calm fire and lively fire) that crossfade
##   according to the fire's power;
## - the crackle: short crackles at random times (Poisson process) with a
##   rate that grows with the fire, denser with spruce;
## - the real snaps on the combustion's "pop" events, the hissing of
##   damp wood ("hiss"), the thud of collapses, the poker ("stir"), the
##   "whoomp" of the ignition and the ticking of the cooling embers.
## Every group without a file falls back to the synthesized sound. All of them
## AudioStreamPlayer3D in the hearth. Files are loaded in the background and the
## synthesis runs on a WorkerThreadPool thread (no hitches at startup).

const RATE := 44100
const BED_RATE := 22050
const VOICES := 10
const SPECIES_POP := {"beech": 1.0, "oak": 0.8, "birch": 1.1, "spruce": 2.2}
const AUDIO_DIR := "res://assets/audio/fire"
## File groups (name prefix → group). Longer prefixes first:
## "fire_sizzle_loop_" must not end up among the short sizzles.
const FILE_GROUPS := [
	["fire_sizzle_loop_", "sizzle_loop"],
	["fire_loop_calm_", "loop_calm"],
	["fire_loop_lively_", "loop_lively"],
	["fire_poker_", "poker"],
	["fire_sizzle_", "sizzle"],
	["fire_crackle_", "crackle"],
	["fire_pop_", "pop"],
	["fire_collapse_", "collapse"],
	["fire_embers_", "embers"],
	["fire_puff_", "puff"],
]
## Synthesized sound to use if a group has no files.
const FALLBACK := {"crackle": "crackle", "pop": "snap", "embers": "tick", "sizzle": "sizzle",
		"collapse": "thud", "poker": "crunch", "puff": "whoomp"}
const AUDIO_EXT := ["ogg", "wav", "mp3"]
## Levels of the recorded beds at full fire (dB): the files are normalized
## to a similar perceived volume (about -34/-36 dB A-weighted, peaks below -1 dBFS).
const BED_CALM_DB := -7.0
const BED_LIVE_DB := -6.0
const HISS_DB := -10.0

## Overall volume (dB) to add to everything.
@export var volume_db := 0.0

var _comb: Object
var _ready_streams := false
var _task := -1
var _bank := {}
var _files := {}
var _pending: Array = []
var _last := {}
var _roar: AudioStreamPlayer3D
var _flutter: AudioStreamPlayer3D
var _hiss: AudioStreamPlayer3D
var _bed_calm: AudioStreamPlayer3D
var _bed_live: AudioStreamPlayer3D
var _voices: Array[AudioStreamPlayer3D] = []
var _next_voice := 0
var _hrr := 0.0
var _glow := 0.0
var _hiss_env := 0.0
var _g_calm := 0.0
var _g_live := 0.0
var _pop_k := 1.0
var _centroid := Vector3.ZERO
var _rng := RandomNumberGenerator.new()
var _cap := 0.0
var _species_t := 0.0
## Fake audio driver (--headless, tests): all the logic runs but no
## playback is started. There the audio does not advance and the playbacks still
## active at exit stay hanging ("resources still in use at exit").
var _no_output := false


func _ready() -> void:
	_rng.randomize()
	_no_output = AudioServer.get_driver_name() == "Dummy"
	_roar = _player("Roar", 3.0)
	_flutter = _player("Flutter", 2.5)
	_hiss = _player("Hiss", 2.0)
	_bed_calm = _player("BedCalm", 3.0)
	_bed_live = _player("BedLive", 3.0)
	for i in VOICES:
		_voices.append(_player("Voice%d" % i, 2.0))
	_request_files()
	_task = WorkerThreadPool.add_task(_synth_all, false, "fire_audio_synth")


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
	# requests still open: they must be collected, otherwise they stay hanging
	_collect_files()


## Connects the combustion ("event" signal + hrr_kw/ember_glow/flame_centroid).
func setup(combustion: Object) -> void:
	_comb = combustion
	if _comb != null and _comb.has_signal("event"):
		var cb := Callable(self, "_on_event")
		if not _comb.is_connected("event", cb):
			_comb.connect("event", cb)


func is_ready() -> bool:
	return _ready_streams


## Plays an event by hand (same names as the combustion).
func play_event(kind: String, pos: Vector3, strength := 0.5) -> void:
	_on_event(kind, pos, strength)


## For the tests: the synthesized sounds (name → AudioStreamWAV, or Array of variants).
func bank() -> Dictionary:
	return _bank


## For the tests: the loaded recordings (group → Array of AudioStream).
func files() -> Dictionary:
	return _files


func _player(nm: String, unit: float) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.name = nm
	p.unit_size = unit
	p.max_db = 4.0
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	p.attenuation_filter_db = -8.0
	p.attenuation_filter_cutoff_hz = 9000.0
	p.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
	p.panning_strength = 0.8
	add_child(p)
	return p


func _has(group: String) -> bool:
	return _files.has(group) and not (_files[group] as Array).is_empty()


func _process(delta: float) -> void:
	if not _ready_streams:
		if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
			WorkerThreadPool.wait_for_task_completion(_task)
			_task = -1
		if _task < 0 and _files_done():
			_collect_files()
			_start_loops()
		return
	var hrr := 0.0
	var glow := 0.0
	if _comb != null:
		if _comb.has_method("hrr_kw"):
			hrr = float(_comb.call("hrr_kw"))
		if _comb.has_method("ember_glow"):
			glow = float(_comb.call("ember_glow"))
		if _comb.has_method("flame_centroid") and hrr > 0.05:
			var c: Variant = _comb.call("flame_centroid")
			if c is Vector3 and (c as Vector3).is_finite() and c != Vector3.ZERO:
				_centroid = _centroid.lerp(c, 1.0 - exp(-delta / 0.5)) if _centroid != Vector3.ZERO else c
	if _centroid == Vector3.ZERO:
		_centroid = global_position
	_hrr = lerpf(_hrr, maxf(hrr, 0.0), 1.0 - exp(-delta / 0.4))
	_glow = lerpf(_glow, clampf(glow, 0.0, 1.5), 1.0 - exp(-delta / 1.0))
	_species_t -= delta
	if _species_t <= 0.0:
		_species_t = 1.0
		_pop_k = _species_pop()
	_cap = minf(_cap + delta * 14.0, 6.0)

	# sound bed: the volume follows the square root of the power (like the flame)
	var k := clampf(sqrt(_hrr / 18.0), 0.0, 1.4)
	var beds := _has("loop_calm") or _has("loop_lively")
	if beds:
		_update_beds(k, delta)
	else:
		_roar.global_position = _centroid
		_flutter.global_position = _centroid + Vector3(0.0, 0.12, 0.0)
		_roar.volume_db = volume_db + (linear_to_db(0.06 + 0.94 * k) - 3.0 if _hrr > 0.05 else -80.0)
		_roar.pitch_scale = 0.88 + 0.16 * minf(k, 1.0)
		_flutter.volume_db = volume_db + (linear_to_db(0.03 + 0.97 * pow(minf(k, 1.2), 1.4)) - 9.0 if _hrr > 0.2 else -80.0)
	_hiss_env *= exp(-delta / 1.1)
	_hiss.volume_db = volume_db + (linear_to_db(clampf(_hiss_env, 0.0, 1.0)) + HISS_DB if _hiss_env > 0.01 else -80.0)

	# background crackle: small crackles, Poisson, denser with the lively
	# fire. The recorded beds already crackle: fewer are needed here.
	var rate := 0.0
	if _hrr > 0.1:
		rate = ((0.08 + 1.3 * minf(k, 1.3)) if beds else (0.15 + 3.2 * minf(k, 1.3))) * _pop_k
	if _rng.randf() < rate * delta:
		var p := _centroid + Vector3(_rng.randf_range(-0.18, 0.18), _rng.randf_range(-0.1, 0.05), _rng.randf_range(-0.08, 0.08))
		var cdb := (-16.0 + 7.0 * minf(k, 1.0)) if _has("crackle") else (-14.0 + 8.0 * minf(k, 1.0))
		_voice("crackle", p, cdb + _rng.randf_range(-5.0, 2.0), 0.06 if _has("crackle") else 0.15)
	# cooling embers: sparse ticks when the flames die down
	var tick_rate := 0.9 * _glow * clampf(1.0 - k, 0.0, 1.0)
	if _rng.randf() < tick_rate * delta:
		var p2 := _centroid + Vector3(_rng.randf_range(-0.2, 0.2), -0.12, _rng.randf_range(-0.1, 0.1))
		_voice("embers", p2, -20.0 + _rng.randf_range(-4.0, 2.0), 0.06 if _has("embers") else 0.2)


# The two recorded beds: the calm one comes in at once and yields a bit when the fire
# gets lively, the lively one grows with the power. Smoothed linear gains (no
# clicks), at zero when there is no flame: the embers alone only make ticks.
func _update_beds(k: float, delta: float) -> void:
	var live_ok := _has("loop_lively")
	var calm_ok := _has("loop_calm")
	var on := 1.0 if _hrr > 0.05 else 0.0
	var t_calm := 0.0
	var t_live := 0.0
	if calm_ok and live_ok:
		t_calm = on * (0.12 + 0.88 * smoothstep(0.0, 0.45, k)) * (1.0 - 0.5 * smoothstep(0.6, 1.1, k))
		t_live = on * smoothstep(0.3, 1.0, k) * (1.0 + 0.25 * clampf(k - 1.0, 0.0, 0.4))
	elif calm_ok:
		t_calm = on * (0.12 + 0.88 * smoothstep(0.0, 0.8, k))
	else:
		t_live = on * (0.12 + 0.88 * smoothstep(0.0, 0.8, k))
	_g_calm = lerpf(_g_calm, t_calm, 1.0 - exp(-delta / 0.5))
	_g_live = lerpf(_g_live, t_live, 1.0 - exp(-delta / 0.7))
	_bed_calm.global_position = _centroid
	_bed_live.global_position = _centroid + Vector3(0.0, 0.08, 0.0)
	_bed_calm.volume_db = volume_db + BED_CALM_DB + linear_to_db(maxf(_g_calm, 1e-4))
	_bed_live.volume_db = volume_db + BED_LIVE_DB + linear_to_db(maxf(_g_live, 1e-4))
	# a touch higher in pitch when it draws hard (just a little: it is a recording)
	_bed_live.pitch_scale = 0.97 + 0.05 * minf(k, 1.0)


func _on_event(kind: String, pos: Vector3, strength: float) -> void:
	if not _ready_streams or not pos.is_finite():
		return
	var s := clampf(strength, 0.0, 1.0)
	match kind:
		"pop":
			var pdb := (-14.0 + 9.0 * s) if _has("pop") else (-9.0 + 8.0 * s)
			_voice("pop", pos, pdb, 0.06 if _has("pop") else 0.12)
		"hiss":
			_hiss_env = minf(_hiss_env + 0.35 + 0.5 * s, 1.0)
			_hiss.global_position = pos
			if _rng.randf() < (0.3 if _has("sizzle") else 0.5):
				_voice("sizzle", pos, -16.0 + 6.0 * s, 0.06 if _has("sizzle") else 0.15)
		"collapse":
			if _has("collapse"):
				_voice("collapse", pos, -12.0 + 7.0 * s, 0.06, true)
				_voice("pop", pos + Vector3(0.0, 0.05, 0.0), -16.0 + 6.0 * s, 0.06, true)
			else:
				_voice("collapse", pos, -6.0 + 6.0 * s, 0.1, true)
				_voice_synth("crunch", pos, -8.0 + 6.0 * s, 0.1, true)
		"ignite":
			_voice("puff", pos, -10.0 + 6.0 * s, 0.06 if _has("puff") else 0.1, true)
		"extinguish":
			_voice("sizzle", pos, -20.0 if _has("sizzle") else -18.0, 0.1)
		"stir":
			_voice("poker", pos, -10.0 + 6.0 * s, 0.06 if _has("poker") else 0.15, true)


# A sound of the group (recorded if there is one, otherwise the synthesized fallback).
func _voice(group: String, pos: Vector3, db: float, pitch_var: float, force := false) -> void:
	if _has(group):
		var arr: Array = _files[group]
		# never the same file twice in a row
		var i := _rng.randi() % arr.size()
		if arr.size() > 1 and i == int(_last.get(group, -1)):
			i = (i + 1 + _rng.randi() % (arr.size() - 1)) % arr.size()
		_last[group] = i
		var jit := Vector3(_rng.randf_range(-0.03, 0.03), _rng.randf_range(-0.02, 0.02), _rng.randf_range(-0.03, 0.03))
		_play(arr[i], pos + jit, db + _rng.randf_range(-1.5, 1.0), pitch_var, force)
	elif FALLBACK.has(group):
		_voice_synth(FALLBACK[group], pos, db, pitch_var, force)


func _voice_synth(nm: String, pos: Vector3, db: float, pitch_var: float, force := false) -> void:
	if not _bank.has(nm):
		return
	var v: Variant = _bank[nm]
	var stream: AudioStreamWAV = v[_rng.randi() % v.size()] if v is Array else v
	_play(stream, pos, db, pitch_var, force)


# A free voice. force = ignores the cap of events per second (at 30x time
# the snaps would arrive in bursts) and, if all are busy, steals the
# oldest; without force an extra sound is dropped (stealing makes a click).
func _play(stream: AudioStream, pos: Vector3, db: float, pitch_var: float, force: bool) -> void:
	if not force:
		if _cap < 1.0:
			return
		_cap -= 1.0
	var p: AudioStreamPlayer3D = null
	for i in VOICES:
		var c := _voices[(_next_voice + i) % VOICES]
		if not c.playing:
			p = c
			_next_voice = (_next_voice + i + 1) % VOICES
			break
	if p == null:
		if not force:
			return
		p = _voices[_next_voice]
		_next_voice = (_next_voice + 1) % VOICES
	p.stream = stream
	p.global_position = pos
	p.volume_db = db + volume_db
	p.pitch_scale = 1.0 + _rng.randf_range(-pitch_var, pitch_var)
	if not _no_output:
		p.play()


func _start_loops() -> void:
	_ready_streams = true
	_hiss.stream = _bank["hiss"]
	if _has("sizzle_loop"):
		_hiss.stream = _pick_loop("sizzle_loop")
	var loops: Array[AudioStreamPlayer3D] = [_hiss]
	if _has("loop_calm") or _has("loop_lively"):
		# recorded beds: the synthesized roar and puffing are not needed
		if _has("loop_calm"):
			_bed_calm.stream = _pick_loop("loop_calm")
			loops.append(_bed_calm)
		if _has("loop_lively"):
			_bed_live.stream = _pick_loop("loop_lively")
			loops.append(_bed_live)
	else:
		_roar.stream = _bank["roar"]
		_flutter.stream = _bank["flutter"]
		loops.append_array([_roar, _flutter])
	for p in loops:
		p.volume_db = -80.0
		# random start in the file: two fireplaces never sound the same
		var ln := p.stream.get_length()
		if not _no_output:
			p.play(_rng.randf() * maxf(ln - 0.5, 0.0) if ln > 1.0 else _rng.randf() * 1.5)


# A random file of the group, set to loop.
func _pick_loop(group: String) -> AudioStream:
	var arr: Array = _files[group]
	var s: AudioStream = arr[_rng.randi() % arr.size()]
	_set_loop(s)
	return s


func _set_loop(s: AudioStream) -> void:
	if s is AudioStreamOggVorbis:
		(s as AudioStreamOggVorbis).loop = true
	elif s is AudioStreamMP3:
		(s as AudioStreamMP3).loop = true
	elif s is AudioStreamWAV:
		var w := s as AudioStreamWAV
		# usually it is already in the .import (edit/loop_mode); otherwise, the whole file.
		# Frames from the duration: with QOA compression the length is not in samples.
		if w.loop_mode == AudioStreamWAV.LOOP_DISABLED:
			w.loop_mode = AudioStreamWAV.LOOP_FORWARD
			w.loop_begin = 0
			w.loop_end = roundi(w.get_length() * w.mix_rate)


func _species_pop() -> float:
	if _comb == null:
		return 1.0
	var logs: Variant = _comb.get("logs")
	if not (logs is Array) or (logs as Array).is_empty():
		return 1.0
	var tot := 0.0
	var w := 0.0
	for lg in logs:
		if not is_instance_valid(lg) or not lg.has_method("is_burning") or not lg.call("is_burning"):
			continue
		var par: Variant = lg.get("params")
		var sp := String((par as Dictionary).get("species", "beech")) if par is Dictionary else "beech"
		tot += float(SPECIES_POP.get(sp, 1.0))
		w += 1.0
	return tot / w if w > 0.0 else 1.0


# =================================================================== files
# The recordings are loaded with the ResourceLoader's threaded requests
# (load() inside a WorkerThreadPool task leaves objects hanging at exit).

# Lists the files of the folder and requests their loading in the background.
func _request_files() -> void:
	if not DirAccess.dir_exists_absolute(AUDIO_DIR):
		return
	var sorted: Array = Array(ResourceLoader.list_directory(AUDIO_DIR))
	sorted.sort()
	for nm: String in sorted:
		if nm.ends_with("/") or not AUDIO_EXT.has(nm.get_extension().to_lower()):
			continue
		var group := ""
		for g: Array in FILE_GROUPS:
			if nm.begins_with(String(g[0])):
				group = String(g[1])
				break
		if group == "":
			continue
		var path := AUDIO_DIR.path_join(nm)
		if ResourceLoader.load_threaded_request(path, "AudioStream") == OK:
			_pending.append([group, path])


func _files_done() -> bool:
	for it: Array in _pending:
		if ResourceLoader.load_threaded_get_status(String(it[1])) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			return false
	return true


# Collects the loaded ones (group → Array of AudioStream, in name order).
func _collect_files() -> void:
	for it: Array in _pending:
		var path := String(it[1])
		if ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_FAILED:
			continue
		var s := ResourceLoader.load_threaded_get(path) as AudioStream
		if s == null:
			continue
		var group := String(it[0])
		if not _files.has(group):
			_files[group] = []
		(_files[group] as Array).append(s)
	_pending.clear()


# =================================================================== synthesis
# (runs on a thread: it only uses its own RandomNumberGenerator and writes _bank
# only once at the end)

func _synth_all() -> void:
	var r := RandomNumberGenerator.new()
	r.seed = 12345
	var b := {}
	b["roar"] = _wav(_loop_roar(r, 5.0), BED_RATE, true)
	b["flutter"] = _wav(_loop_flutter(r, 4.0), BED_RATE, true)
	b["hiss"] = _wav(_loop_hiss(r, 3.0), RATE, true)
	var cr: Array = []
	for i in 14:
		cr.append(_wav(_crackle(r, 1 + r.randi() % 3, 0.6 + r.randf() * 0.5), RATE))
	b["crackle"] = cr
	var sn: Array = []
	for i in 8:
		sn.append(_wav(_snap(r), RATE))
	b["snap"] = sn
	var tk: Array = []
	for i in 6:
		tk.append(_wav(_tick(r), RATE))
	b["tick"] = tk
	var sz: Array = []
	for i in 3:
		sz.append(_wav(_sizzle(r, 0.7 + r.randf() * 0.5), RATE))
	b["sizzle"] = sz
	b["thud"] = [_wav(_thud(r, 85.0), RATE), _wav(_thud(r, 110.0), RATE)]
	b["crunch"] = [_wav(_crunch(r, 0.7), RATE), _wav(_crunch(r, 0.9), RATE)]
	b["whoomp"] = _wav(_whoomp(r), RATE)
	_bank = b


# Low breathing of the flames: almost "brown" noise (low-pass ~60-250 Hz)
# with a slow volume wave. Closed into a loop with a crossfade.
func _loop_roar(r: RandomNumberGenerator, dur: float) -> PackedFloat32Array:
	var n := int(dur * BED_RATE)
	var fade := int(0.5 * BED_RATE)
	var out := PackedFloat32Array()
	out.resize(n + fade)
	# two-pole filters (two low-passes in cascade): the roar must stay dull
	var a := 0.0
	var a2 := 0.0
	var b2 := 0.0
	var b3 := 0.0
	var c := 0.0
	var c2 := 0.0
	var ka := _lp_k(80.0, BED_RATE)
	var kb := _lp_k(260.0, BED_RATE)
	var kc := _lp_k(1000.0, BED_RATE)
	var ph := r.randf() * TAU
	for i in n + fade:
		var w := r.randf_range(-1.0, 1.0)
		a += (w - a) * ka
		a2 += (a - a2) * ka
		b2 += (w - b2) * kb
		b3 += (b2 - b3) * kb
		c += (w - c) * kc
		c2 += (c - c2) * kc
		var t := float(i) / BED_RATE
		var mod := 0.8 + 0.12 * sin(TAU * 0.4 * t + ph) + 0.08 * sin(TAU * 1.1 * t + ph * 2.0)
		out[i] = (a2 * 10.0 + b3 * 5.0 + (c2 - b3) * 1.1) * mod
	return _close_loop(out, n, fade)


# The puffing of the flames (puffing ~2-3 Hz): 150-700 Hz band modulated by
# irregular beats.
func _loop_flutter(r: RandomNumberGenerator, dur: float) -> PackedFloat32Array:
	var n := int(dur * BED_RATE)
	var fade := int(0.4 * BED_RATE)
	var out := PackedFloat32Array()
	out.resize(n + fade)
	var lo := 0.0
	var lo2 := 0.0
	var hi := 0.0
	var hi2 := 0.0
	var env := 0.0
	var target := 0.5
	var next := 0
	var k_lo := _lp_k(150.0, BED_RATE)
	var k_hi := _lp_k(700.0, BED_RATE)
	for i in n + fade:
		if i >= next:
			# a "puff" every 0.3-0.5 s with different strength
			next = i + int(r.randf_range(0.28, 0.5) * BED_RATE)
			target = r.randf_range(0.25, 1.0)
		env += (target - env) * 0.0009
		target *= 0.99985
		var w := r.randf_range(-1.0, 1.0)
		hi += (w - hi) * k_hi
		hi2 += (hi - hi2) * k_hi
		lo += (w - lo) * k_lo
		lo2 += (lo - lo2) * k_lo
		out[i] = (hi2 - lo2) * env * 3.0
	return _close_loop(out, n, fade)


# Steam sizzle: high-pitched noise (high-pass) with micro-crackles.
func _loop_hiss(r: RandomNumberGenerator, dur: float) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var fade := int(0.3 * RATE)
	var out := PackedFloat32Array()
	out.resize(n + fade)
	var lp := 0.0
	var lp2 := 0.0
	var sp := 0.0
	var k1 := _lp_k(2500.0, RATE)
	var k2 := _lp_k(9000.0, RATE)
	var flick := 1.0
	for i in n + fade:
		var w := r.randf_range(-1.0, 1.0)
		lp += (w - lp) * k1
		lp2 += (w - lp2) * k2
		if r.randf() < 0.0006:
			sp = r.randf_range(0.5, 1.0)
		sp *= 0.995
		flick += (r.randf_range(0.6, 1.2) - flick) * 0.002
		out[i] = (lp2 - lp) * (0.55 * flick + sp * 0.9)
	return _close_loop(out, n, fade)


# Crackle: 1-3 close micro-bursts, each a flash of noise filtered by
# a resonator (2-6 kHz) that dies out in a few milliseconds.
func _crackle(r: RandomNumberGenerator, clicks: int, amp: float) -> PackedFloat32Array:
	var dur := 0.09
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var t0 := 0
	for c in clicks:
		var f := r.randf_range(1800.0, 6500.0)
		var q := r.randf_range(2.0, 6.0)
		var tau := r.randf_range(0.0006, 0.0025)
		_add_click(out, t0, f, q, tau, amp * r.randf_range(0.5, 1.0), r)
		t0 += int(r.randf_range(0.004, 0.025) * RATE)
		if t0 >= n - 200:
			break
	return _normalize(out, 0.85)


# Snap (pocket of resin or steam that bursts): a sharp hit with a bit of
# low body, followed by a shower of sparks that crackle.
func _snap(r: RandomNumberGenerator) -> PackedFloat32Array:
	var n := int(0.35 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	_add_click(out, 0, r.randf_range(1200.0, 3000.0), 1.5, 0.004, 1.0, r)
	_add_click(out, int(0.001 * RATE), r.randf_range(3500.0, 7000.0), 3.0, 0.0015, 0.8, r)
	var f0 := r.randf_range(160.0, 320.0)
	for i in int(0.04 * RATE):
		var t := float(i) / RATE
		out[i] += sin(TAU * f0 * t) * exp(-t * 90.0) * 0.5
	var t1 := int(0.02 * RATE)
	for k in r.randi_range(3, 9):
		t1 += int(r.randf_range(0.008, 0.035) * RATE)
		if t1 >= n - 300:
			break
		_add_click(out, t1, r.randf_range(3000.0, 8000.0), 4.0, 0.0008, r.randf_range(0.1, 0.35), r)
	return _normalize(out, 0.95)


# Ticking of the embers: a few short, high pings, almost glassy.
func _tick(r: RandomNumberGenerator) -> PackedFloat32Array:
	var n := int(0.05 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	_add_click(out, 0, r.randf_range(4500.0, 8500.0), 12.0, 0.003, 0.6, r)
	if r.randf() < 0.5:
		_add_click(out, int(r.randf_range(0.006, 0.02) * RATE), r.randf_range(5000.0, 9000.0), 10.0, 0.002, 0.35, r)
	return _normalize(out, 0.6)


# Short sizzle (damp wood, embers going out).
func _sizzle(r: RandomNumberGenerator, dur: float) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	var lp2 := 0.0
	var k1 := _lp_k(3000.0, RATE)
	var k2 := _lp_k(10000.0, RATE)
	for i in n:
		var t := float(i) / RATE
		var env := minf(t / 0.04, 1.0) * exp(-t / (dur * 0.45))
		var w := r.randf_range(-1.0, 1.0)
		lp += (w - lp) * k1
		lp2 += (w - lp2) * k2
		out[i] = (lp2 - lp) * env * (0.7 + 0.3 * sin(TAU * 31.0 * t + r.randf() * 0.3))
		if r.randf() < 0.002:
			_add_click(out, i, r.randf_range(3000.0, 7000.0), 3.0, 0.0006, 0.4 * env, r)
	return _normalize(out, 0.7)


# Thud of a collapsing log: a dull hit with the note falling.
func _thud(r: RandomNumberGenerator, f0: float) -> PackedFloat32Array:
	var n := int(0.45 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	var ph := 0.0
	var k := _lp_k(400.0, RATE)
	for i in n:
		var t := float(i) / RATE
		var f := f0 * (1.0 + 0.6 * exp(-t * 30.0))
		ph += TAU * f / RATE
		lp += (r.randf_range(-1.0, 1.0) - lp) * k
		out[i] = sin(ph) * exp(-t * 11.0) * 0.8 + sin(ph * 2.3) * exp(-t * 25.0) * 0.2 + lp * exp(-t * 45.0) * 1.6
	return _normalize(out, 0.95)


# Creak after the collapse: embers settling, many clicks that thin out,
# plus a rustle of ash.
func _crunch(r: RandomNumberGenerator, dur: float) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var t := 0.0
	while t < dur - 0.02:
		var i := int(t * RATE)
		var env := exp(-t / (dur * 0.35))
		_add_click(out, i, r.randf_range(1500.0, 6000.0), r.randf_range(2.0, 5.0), r.randf_range(0.0006, 0.002),
				env * r.randf_range(0.3, 1.0), r)
		t += r.randf_range(0.004, 0.03) / maxf(env, 0.2)
	var lp := 0.0
	var k := _lp_k(1800.0, RATE)
	for i in n:
		var tt := float(i) / RATE
		lp += (r.randf_range(-1.0, 1.0) - lp) * k
		out[i] += lp * exp(-tt / (dur * 0.25)) * 0.5
	return _normalize(out, 0.85)


# "Whoomp" of the ignition: low noise that swells and settles.
func _whoomp(r: RandomNumberGenerator) -> PackedFloat32Array:
	var n := int(0.9 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var a := 0.0
	var a2 := 0.0
	var b2 := 0.0
	var b3 := 0.0
	var ka := _lp_k(120.0, RATE)
	var kb := _lp_k(600.0, RATE)
	for i in n:
		var t := float(i) / RATE
		var env := smoothstep(0.0, 0.12, t) * exp(-maxf(t - 0.12, 0.0) / 0.25)
		var w := r.randf_range(-1.0, 1.0)
		a += (w - a) * ka
		a2 += (a - a2) * ka
		b2 += (w - b2) * kb
		b3 += (b2 - b3) * kb
		out[i] = (a2 * 20.0 + (b3 - a2) * 2.0) * env
	return _normalize(out, 0.9)


# A click: a flash of noise that excites a band-pass resonator (biquad).
func _add_click(out: PackedFloat32Array, at: int, f: float, q: float, tau: float, amp: float,
		r: RandomNumberGenerator) -> void:
	var w0 := TAU * f / RATE
	var alpha := sin(w0) / (2.0 * q)
	var a0 := 1.0 + alpha
	var b0 := alpha / a0
	var a1 := -2.0 * cos(w0) / a0
	var a2 := (1.0 - alpha) / a0
	var x1 := 0.0
	var x2 := 0.0
	var y1 := 0.0
	var y2 := 0.0
	var cnt := mini(int((tau * 9.0 + 0.004) * RATE), out.size() - at)
	for i in cnt:
		var t := float(i) / RATE
		var x := r.randf_range(-1.0, 1.0) * exp(-t / tau)
		var y := b0 * x - b0 * x2 - a1 * y1 - a2 * y2
		x2 = x1
		x1 = x
		y2 = y1
		y1 = y
		out[at + i] += y * amp * 3.0


func _lp_k(fc: float, rate: int) -> float:
	return 1.0 - exp(-TAU * fc / float(rate))


# Closes the loop: the tail (fade samples beyond n) dissolves into the head.
func _close_loop(buf: PackedFloat32Array, n: int, fade: int) -> PackedFloat32Array:
	for i in fade:
		var k := float(i) / fade
		buf[i] = buf[i] * k + buf[n + i] * (1.0 - k)
	buf.resize(n)
	return _normalize(buf, 0.7)


func _normalize(buf: PackedFloat32Array, peak: float) -> PackedFloat32Array:
	var m := 0.0
	for v in buf:
		m = maxf(m, absf(v))
	if m > 1e-6:
		var k := peak / m
		for i in buf.size():
			buf[i] *= k
	return buf


func _wav(buf: PackedFloat32Array, rate: int, loop := false) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(buf.size() * 2)
	for i in buf.size():
		data.encode_s16(i * 2, int(clampf(buf[i], -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.stereo = false
	w.data = data
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = buf.size()
	return w
