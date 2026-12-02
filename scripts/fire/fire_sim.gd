extends Node3D
## GPU-simulated fire: a 3D "stable fluids" solver in compute shaders (gaseous fuel,
## temperature, smoke, products) driven by the emitters of the burning logs, with the
## logs as obstacles, and drawn by a raymarch through the volume.
## Visual only: the game physics (heat on the logs) lives in the CPU combustion model;
## nothing is read back from the GPU here.
##
## Node origin = center of the volume base; +Y axis = up (buoyancy),
## +Z = toward the room (fireplace mouth, open edge). The node may only rotate around Y.
## Without a RenderingDevice (Compatibility renderer) it falls back to particle flames,
## with the same interface.

const MAX_EMITTERS := 64
const MAX_OBSTACLES := 24
const EMITTER_STRIDE := 48 ## 3 x vec4
const CAPSULE_STRIDE := 32 ## 2 x vec4
const PC_SIZE := 128 ## push constant: identical in every kernel
const MIN_EMITTER_RADIUS := 0.05 ## m
const QUALITY_NAMES := ["Low", "Medium", "High"]
## Per quality: cell side (m), simulation steps per second, Jacobi iterations (even: the
## result ends up in p0), raymarch step in the fire (in cells; empty space is skipped in
## blocks), maximum samples per ray, MacCormack correction.
## Measured on an Intel Core Ultra 5 iGPU (shared GPU, minimum values; see fire_sim_test.gd --bench):
## simulation ~0.4 / ~0.9-1.2 / ~1.7 ms per step; volume in the fireplace view ~0.2 / ~0.8-1.7 /
## ~1.5-2.8 ms, from the chair ~0.5-1 / ~1 / ~1.5 ms, full screen up close ~3-5 / ~4-8 / 11+ ms.
const TIERS := [
	{"cell": 0.034, "hz": 20.0, "jacobi": 14, "step": 0.9, "steps": 48, "mac": false},
	{"cell": 0.0235, "hz": 30.0, "jacobi": 20, "step": 0.7, "steps": 80, "mac": true},
	{"cell": 0.019, "hz": 30.0, "jacobi": 24, "step": 0.7, "steps": 112, "mac": true},
]
const PASSES := ["obstacles", "curl", "forces", "advect", "mac", "div", "jacobi", "project", "occupancy"]
const VOLUME_SHADER := preload("res://shaders/fire/fire_volume.gdshader")
const LUT_MAX_TEMP := 2.0
## Blue noise 64x64 (void-and-cluster, R8, base64) for the jitter of the raymarch steps:
## the R2 sequence over the pixel grid is a lattice and leaves a fixed diagonal
## hatching on the flame; blue noise does not.
const BLUE_NOISE_B64 := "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"
const LUT_K0 := 300.0 ## kelvin at temperature 0 (ambient)
const LUT_K_PER_UNIT := 1000.0 ## kelvin per simulation temperature unit
## Radiance compression (Y^gamma): higher = lukewarm gas disappears, the cores stand out.
const LUT_GAMMA := 0.55

@export var box_size := Vector3(0.84, 1.0, 0.46)
@export_range(0, 2) var quality := 1
@export var force_fallback := false ## to test the particle flames
@export var debug_timing := false ## measures GPU ms per step (RD timestamps)

@export_group("Physics (meters, seconds)")
@export var buoyancy := 3.5 ## m/s² per temperature unit (1 = 1000 K above ambient)
## eps of the vorticity confinement (dimensionless). Acts only on small curls and in hot
## gas (see sim_forces.glsl): large vortices do not grow until they bend the whole fire.
@export var vorticity := 16.0
@export var turbulence := 2.0 ## m/s² of fine turbulence in hot gas (curl of an evolving noise)
## m, lattice step of the first turbulence octave (the second is half). Never below
## ~2 cells (1.5 for the second): below the grid the noise would be mere jitter.
@export var turbulence_scale := 0.045
@export var burn_rate := 8.0 ## 1/s, gas that burns with enough air and temperature
@export var heat_release := 0.65 ## temperature gained per unit of burned gas
@export var cooling := 0.55 ## coefficient of the T^4 cooling
@export var mixing_cooling := 0.8 ## 1/s, cooling by mixing with the room air
@export var smoke_yield := 0.06 ## soot per unit of burned gas
@export var oxygen_use := 0.5 ## products (exhaust air) per unit of burned gas
@export var products_mix := 3.0 ## 1/s, fresh air flows back into the products
@export var ignition_temp := 0.4 ## the gas ignites above this temperature (~700 °C)
@export var vel_dissipation := 0.3 ## 1/s
@export var smoke_dissipation := 0.7 ## 1/s
@export var fuel_dissipation := 1.2 ## 1/s
@export var smoke_weight := 0.3 ## m/s² per unit of smoke
@export var draft := 0.22 ## m/s, air drawn from the mouth toward the flue
@export var max_speed := 3.5 ## m/s, safety limit
@export var emit_fuel := 40.0 ## pyrolysis gas per second at fuel 1
@export var emit_smoke := 2.5 ## smoke per second at smoke 1
@export var emit_temp := 0.85 ## gas temperature at the surface at heat 1
@export var emit_speed := 0.7 ## m/s of the outgoing gas if the emitter gives no vel
@export var smoothing_time := 0.22 ## s, smoothing between two emitter updates
@export var sleep_delay := 4.0 ## s without emitters before stopping

@export_group("Room air")
## m/s, typical lateral draft (standard deviation) coming in from the mouth: it wanders slowly
## around zero (Ornstein-Uhlenbeck process), so the flame sways without leaning.
@export var room_draft := 0.03
## s, correlation time of the draft: how long on average one "direction" lasts before changing.
@export var room_draft_time := 5.0
## Fraction of the lateral draft that goes forward/backward (added to the updraft, never below 60%).
@export var room_draft_depth := 0.4
## m/s, amplitude of the rare gusts (a door, someone passing by): soft, 1.5-3.5 s.
@export var draft_gust_strength := 0.06
## Gusts per second on average (0.025 = one every ~40 s).
@export var draft_gust_rate := 0.025

@export_group("Flame liveliness")
## 0..1, own pulsation of each emitter (two random rhythms between ~0.4 and ~2.5 Hz).
@export var emitter_pulse := 0.35
## Spontaneous jets per second per emitter at full fuel (gas venting from a crack).
@export var jet_rate := 0.05
## Strength of the jets and puffs (multiplies emitted gas and push for a few tenths of a second).
@export var jet_strength := 1.0

@export_group("Appearance")
@export var emission_strength := 40.0
@export var fire_absorb := 1.5
@export var smoke_absorb := 8.0
@export var detail_amount := 0.25
## With a big fire the emission is compressed a bit (÷ 1 + k·light_hint): the
## core stays yellow-white and the edges orange instead of saturating everything to white.
@export var emission_compress := 0.6

## 0..1, soft estimate of the total emission (for lights and audio).
var light_hint := 0.0

var _tier: Dictionary = TIERS[1]
var _cell := 0.0235
var _grid := Vector3i.ZERO
var _eff_box := Vector3.ONE
var _gpu: Gpu = null
var _tex3d: Texture3DRD = null
var _occ3d: Texture3DRD = null
var _bound := false
var _supported := false
var _mat: ShaderMaterial
var _volume: MeshInstance3D
var _notifier: VisibleOnScreenNotifier3D
var _on_screen := true
var _asleep := true
var _quiet := 0.0
var _accum := 0.0
var _sim_time := 0.0
var _step_index := 0
var _frames_drawn := 0
var _last_submit := -1
var _slots: Array[Slot] = []
var _obstacles: Array = []
var _caps_sent := PackedByteArray()
var _caps_dirty := true
var _fade := 0.0
var _fallback: GPUParticles3D = null
var _fb_timer := 0.0
var _ready_done := false
var _rng := RandomNumberGenerator.new()
## Random phase of the noise time: every game has different shapes.
var _time_phase := 0.0
## Room air at the mouth (m/s, local): x sideways, y forward/backward (added to the updraft).
var _draft_ou := Vector2.ZERO
var _gust := Vector2.ZERO ## direction and amplitude of the gust in progress
var _gust_t := -1.0 ## s since the start of the gust (-1 = none)
var _gust_len := 2.0

static var _spirv := {} ## pass name -> RDShaderSPIRV (loaded once on the main thread)
static var _spirv_ok := false
static var _lut: ImageTexture = null
static var _detail: ImageTexture3D = null
static var _blue: ImageTexture = null


## A smoothed emitter: it follows its target (the latest combustion update)
## so there are no jumps between one update and the next.
class Slot:
	var pos := Vector3.ZERO
	var vel := Vector3.ZERO
	var rad := 0.03
	var fuel := 0.0
	var heat := 0.0
	var smoke := 0.0
	var t_pos := Vector3.ZERO
	var t_vel := Vector3.ZERO
	var t_rad := 0.03
	var t_fuel := 0.0
	var t_heat := 0.0
	var t_smoke := 0.0
	var seed := 0.0
	var claimed := false
	var jet := 0.0 ## jet in progress (0 = none), decays in a few tenths of a second
	var jet_tau := 0.25
	var rate_a := 1.0 ## Hz of the two pulsation rhythms (random, incommensurable)
	var rate_b := 1.0


## Resources on the main RenderingDevice. All *_rt methods must be called with
## RenderingServer.call_on_render_thread(); per-step data arrives by value (bind).
class Gpu:
	extends RefCounted
	var rd: RenderingDevice
	var size := Vector3i.ZERO
	var groups := Vector3i.ZERO
	var occ_groups := Vector3i.ZERO
	var jacobi := 20
	var mac := true
	var shader := {}
	var pipe := {}
	var tex := {}
	var sets := {}
	var sampler := RID()
	var emit_buf := RID()
	var caps_buf := RID()
	var ready := false
	var failed := false
	var ts_name := "fire"
	var gpu_ms := PackedFloat64Array() ## ms per step (latest samples)
	var stats := {}
	var field := PackedByteArray()

	func _tex3d(format: int, sz := Vector3i.ZERO) -> RID:
		if sz == Vector3i.ZERO:
			sz = size
		var tf := RDTextureFormat.new()
		tf.texture_type = RenderingDevice.TEXTURE_TYPE_3D
		tf.width = sz.x
		tf.height = sz.y
		tf.depth = sz.z
		tf.format = format
		tf.usage_bits = (RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
				| RenderingDevice.TEXTURE_USAGE_STORAGE_BIT
				| RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT
				| RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT
				| RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT)
		var t := rd.texture_create(tf, RDTextureView.new(), [])
		if t.is_valid():
			rd.texture_clear(t, Color(0, 0, 0, 0), 0, 1, 0, 1)
		return t

	func _img(binding: int, rid: RID) -> RDUniform:
		var u := RDUniform.new()
		u.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
		u.binding = binding
		u.add_id(rid)
		return u

	func _smp(binding: int, rid: RID) -> RDUniform:
		var u := RDUniform.new()
		u.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
		u.binding = binding
		u.add_id(sampler)
		u.add_id(rid)
		return u

	func _buf(binding: int, rid: RID) -> RDUniform:
		var u := RDUniform.new()
		u.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
		u.binding = binding
		u.add_id(rid)
		return u

	func init_rt(sz: Vector3i, spirv: Dictionary, p_jacobi: int, p_mac: bool) -> void:
		rd = RenderingServer.get_rendering_device()
		if rd == null:
			failed = true
			return
		size = sz
		jacobi = p_jacobi
		mac = p_mac
		groups = Vector3i(ceili(sz.x / 4.0), ceili(sz.y / 4.0), ceili(sz.z / 4.0))
		var coarse := (sz + Vector3i(3, 3, 3)) / 4
		occ_groups = Vector3i(ceili(coarse.x / 4.0), ceili(coarse.y / 4.0), ceili(coarse.z / 4.0))
		for n: String in spirv:
			shader[n] = rd.shader_create_from_spirv(spirv[n], "fire_" + n)
			if not (shader[n] as RID).is_valid():
				failed = true
				return
			pipe[n] = rd.compute_pipeline_create(shader[n])
		var f16 := RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
		for n in ["vel_a", "vel_b", "scal_a", "scal_b", "scal_hat", "curl"]:
			tex[n] = _tex3d(f16)
		tex["obs"] = _tex3d(RenderingDevice.DATA_FORMAT_R16G16_SFLOAT)
		tex["occ"] = _tex3d(RenderingDevice.DATA_FORMAT_R16_SFLOAT, (sz + Vector3i(3, 3, 3)) / 4)
		for n in ["p0", "p1", "div"]:
			tex[n] = _tex3d(RenderingDevice.DATA_FORMAT_R32_SFLOAT)
		for n: String in tex:
			if not (tex[n] as RID).is_valid():
				failed = true
				return
		var ss := RDSamplerState.new()
		ss.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
		ss.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
		ss.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
		ss.repeat_v = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
		ss.repeat_w = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
		sampler = rd.sampler_create(ss)
		var zero := PackedByteArray()
		zero.resize(MAX_EMITTERS * EMITTER_STRIDE)
		emit_buf = rd.storage_buffer_create(zero.size(), zero)
		zero.resize(MAX_OBSTACLES * CAPSULE_STRIDE)
		caps_buf = rd.storage_buffer_create(zero.size(), zero)

		# Sets created ONCE: the ping-pong is fixed (forces A->B, advection B->A).
		sets.obstacles = rd.uniform_set_create([_img(0, tex.obs), _buf(1, caps_buf)], shader.obstacles, 0)
		sets.curl = rd.uniform_set_create([_img(0, tex.vel_a), _img(1, tex.curl)], shader.curl, 0)
		sets.forces = rd.uniform_set_create([_img(0, tex.vel_a), _img(1, tex.scal_a), _img(2, tex.curl),
				_img(3, tex.obs), _img(4, tex.vel_b), _img(5, tex.scal_b), _buf(6, emit_buf)], shader.forces, 0)
		sets.advect = rd.uniform_set_create([_smp(0, tex.vel_b), _smp(1, tex.scal_b), _img(2, tex.obs),
				_img(3, tex.vel_a), _img(4, tex.scal_a)], shader.advect, 0)
		sets.advect_hat = rd.uniform_set_create([_smp(0, tex.vel_b), _smp(1, tex.scal_b), _img(2, tex.obs),
				_img(3, tex.vel_a), _img(4, tex.scal_hat)], shader.advect, 0)
		sets.mac = rd.uniform_set_create([_smp(0, tex.vel_b), _smp(1, tex.scal_hat), _img(2, tex.scal_b),
				_img(3, tex.obs), _img(4, tex.scal_a)], shader.mac, 0)
		sets.div = rd.uniform_set_create([_img(0, tex.vel_a), _img(1, tex.obs), _img(2, tex.div)], shader.div, 0)
		sets.jac_a = rd.uniform_set_create([_img(0, tex.p0), _img(1, tex.div), _img(2, tex.obs), _img(3, tex.p1)],
				shader.jacobi, 0)
		sets.jac_b = rd.uniform_set_create([_img(0, tex.p1), _img(1, tex.div), _img(2, tex.obs), _img(3, tex.p0)],
				shader.jacobi, 0)
		sets.project = rd.uniform_set_create([_img(0, tex.p0), _img(1, tex.obs), _img(2, tex.vel_a)], shader.project, 0)
		sets.occupancy = rd.uniform_set_create([_img(0, tex.scal_a), _img(1, tex.occ)], shader.occupancy, 0)
		for k: String in sets:
			if not (sets[k] as RID).is_valid():
				push_error("FireSim: uniform set %s is not valid" % k)
				failed = true
				return
		ready = true

	func _dispatch(pass_name: String, uset: RID, pcb: PackedByteArray, g := Vector3i.ZERO) -> void:
		# One list per pass: Godot's render graph puts the barriers between lists.
		if g == Vector3i.ZERO:
			g = groups
		var cl := rd.compute_list_begin()
		rd.compute_list_bind_compute_pipeline(cl, pipe[pass_name])
		rd.compute_list_bind_uniform_set(cl, uset, 0)
		rd.compute_list_set_push_constant(cl, pcb, pcb.size())
		rd.compute_list_dispatch(cl, g.x, g.y, g.z)
		rd.compute_list_end()

	func step_rt(pcb: PackedByteArray, emit_bytes: PackedByteArray, caps_bytes: PackedByteArray,
			timing: bool) -> void:
		if not ready:
			return
		# Buffer updates must be done BEFORE opening the lists.
		if emit_bytes.size() > 0:
			rd.buffer_update(emit_buf, 0, emit_bytes.size(), emit_bytes)
		if caps_bytes.size() > 0:
			rd.buffer_update(caps_buf, 0, caps_bytes.size(), caps_bytes)
		if timing:
			rd.capture_timestamp(ts_name + "_b")
		if caps_bytes.size() > 0:
			_dispatch("obstacles", sets.obstacles, pcb)
		_dispatch("curl", sets.curl, pcb)
		_dispatch("forces", sets.forces, pcb)
		if mac:
			_dispatch("advect", sets.advect_hat, pcb)
			_dispatch("mac", sets.mac, pcb)
		else:
			_dispatch("advect", sets.advect, pcb)
		_dispatch("div", sets.div, pcb)
		for i in jacobi:
			_dispatch("jacobi", sets.jac_a if i % 2 == 0 else sets.jac_b, pcb)
		_dispatch("project", sets.project, pcb)
		_dispatch("occupancy", sets.occupancy, pcb, occ_groups)
		if timing:
			rd.capture_timestamp(ts_name + "_e")

	## The timestamps of a frame are read a few frames later; the values are NANOSECONDS.
	func poll_rt() -> void:
		if not ready:
			return
		var b := -1
		for i in rd.get_captured_timestamps_count():
			var nm := rd.get_captured_timestamp_name(i)
			if nm == ts_name + "_b":
				b = rd.get_captured_timestamp_gpu_time(i)
			elif nm == ts_name + "_e" and b >= 0:
				gpu_ms.append(float(rd.get_captured_timestamp_gpu_time(i) - b) / 1.0e6)
				b = -1
		if gpu_ms.size() > 240:
			gpu_ms = gpu_ms.slice(gpu_ms.size() - 240)

	## Clears the fields (when the fire sleeps: on waking it starts clean).
	func clear_rt() -> void:
		if not ready:
			return
		for n in ["vel_a", "vel_b", "scal_a", "scal_b", "scal_hat", "p0", "p1", "div", "curl", "occ"]:
			rd.texture_clear(tex[n], Color(0, 0, 0, 0), 0, 1, 0, 1)

	## Debug only (blocks the GPU): maxima and averages of the fields.
	func stats_rt() -> void:
		if not ready:
			return
		var sb := rd.texture_get_data(tex.scal_a, 0)
		var vb := rd.texture_get_data(tex.vel_a, 0)
		var n := sb.size() / 8
		var mx := [0.0, 0.0, 0.0, 0.0]
		var sm := [0.0, 0.0, 0.0, 0.0]
		var hot := 0
		for i in n:
			for c in 4:
				var v := sb.decode_half(i * 8 + c * 2)
				mx[c] = maxf(mx[c], v)
				sm[c] += v
			if sb.decode_half(i * 8 + 2) > 0.6:
				hot += 1
		var vmax := 0.0
		for i in n:
			var v := Vector3(vb.decode_half(i * 8), vb.decode_half(i * 8 + 2), vb.decode_half(i * 8 + 4))
			vmax = maxf(vmax, v.length())
		stats = {"fuel_max": mx[0], "temp_max": mx[1], "smoke_max": mx[2], "prod_max": mx[3],
				"temp_avg": sm[1] / n, "smoke_avg": sm[2] / n, "hot_cells": hot, "vmax_cells": vmax}

	## Debug only (blocks the GPU): raw copy of the scalars (rgba16f, x fastest).
	func field_rt() -> void:
		if ready:
			field = rd.texture_get_data(tex.scal_a, 0)

	## Order: sets, pipelines, then textures, buffers, samplers and shaders.
	func free_rt() -> void:
		ready = false
		if rd == null:
			return
		for k: String in sets:
			var r: RID = sets[k]
			if r.is_valid() and rd.uniform_set_is_valid(r):
				rd.free_rid(r)
		sets.clear()
		for k: String in pipe:
			var r: RID = pipe[k]
			if r.is_valid() and rd.compute_pipeline_is_valid(r):
				rd.free_rid(r)
		pipe.clear()
		for k: String in tex:
			var r: RID = tex[k]
			if r.is_valid():
				rd.free_rid(r)
		tex.clear()
		for r: RID in [emit_buf, caps_buf, sampler]:
			if r.is_valid():
				rd.free_rid(r)
		emit_buf = RID()
		caps_buf = RID()
		sampler = RID()
		for k: String in shader:
			var r: RID = shader[k]
			if r.is_valid():
				rd.free_rid(r)
		shader.clear()


func _ready() -> void:
	_rng.randomize()
	_time_phase = _rng.randf() * 1000.0
	_supported =not force_fallback and RenderingServer.get_rendering_device() != null and _load_shaders()
	_build_volume()
	_notifier = VisibleOnScreenNotifier3D.new()
	_notifier.name = "OnScreen"
	add_child(_notifier)
	_notifier.screen_entered.connect(func() -> void: _on_screen = true)
	_notifier.screen_exited.connect(func() -> void: _on_screen = false)
	RenderingServer.frame_post_draw.connect(_on_frame_drawn)
	_ready_done = true
	_apply_quality()


func _notification(what: int) -> void:
	if what == NOTIFICATION_ENTER_TREE and _ready_done and _supported and _gpu == null:
		_create_gpu()


func _exit_tree() -> void:
	_destroy_gpu()


func _on_frame_drawn() -> void:
	_frames_drawn += 1


# --- API ----------------------------------------------------------------------

func is_supported() -> bool:
	return _supported


## 0 Low, 1 Medium, 2 High. Recreates the GPU resources (always with a new Texture3DRD).
func set_quality(q: int) -> void:
	q = clampi(q, 0, TIERS.size() - 1)
	if q == quality and (_gpu != null or not _supported):
		return
	quality = q
	if _ready_done:
		_apply_quality()


## Up to 64 emitters {pos: Vector3 world, radius: m, fuel, heat, smoke: 0..1,
## vel: Vector3 world m/s (optional)}. Called ~10 Hz: the simulation chases
## the new values smoothly, matching each emitter to the nearest previous one.
func set_emitters(list: Array) -> void:
	var src: Array = list
	if src.size() > MAX_EMITTERS:
		src = list.duplicate()
		src.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return _strength(a) > _strength(b))
		src.resize(MAX_EMITTERS)
	for s in _slots:
		s.claimed = false
	for e: Dictionary in src:
		var p: Vector3 = e.get("pos", Vector3.ZERO)
		var r := clampf(float(e.get("radius", 0.04)), 0.005, 0.3)
		var best: Slot = null
		var best_d := maxf(0.07, 1.5 * r)
		best_d *= best_d
		for s in _slots:
			if s.claimed:
				continue
			var d2 := s.t_pos.distance_squared_to(p)
			if d2 < best_d:
				best_d = d2
				best = s
		if best == null:
			best = _new_slot(p, r)
			if best == null:
				continue
		best.claimed = true
		best.t_pos = p
		best.t_rad = r
		best.t_fuel = clampf(float(e.get("fuel", 0.0)), 0.0, 1.0)
		best.t_heat = clampf(float(e.get("heat", 0.0)), 0.0, 1.0)
		best.t_smoke = clampf(float(e.get("smoke", 0.0)), 0.0, 1.0)
		var v: Variant = e.get("vel")
		best.t_vel = v if v is Vector3 else Vector3.UP * emit_speed
	for s in _slots:
		if not s.claimed:
			s.t_fuel = 0.0
			s.t_heat = 0.0
			s.t_smoke = 0.0


## Combustion events ("event" signal): a resin burst or venting steam
## give a short jet to the nearest emitter, a collapse a puff to all those around.
func on_fire_event(kind: String, pos: Vector3, strength: float) -> void:
	var st := clampf(strength, 0.0, 1.0)
	match kind:
		"pop":
			_jet_near(pos, 0.1, (0.6 + 0.6 * st) * jet_strength, 0.18, 1)
		"hiss":
			_jet_near(pos, 0.1, 0.4 * st * jet_strength, 0.5, 1)
		"collapse", "stir":
			_jet_near(pos, 0.22, (0.5 + 0.5 * st) * jet_strength, 0.4, MAX_EMITTERS)


## Jet to the max_n nearest emitters within radius (meters, world).
func _jet_near(pos: Vector3, radius: float, amount: float, tau: float, max_n: int) -> void:
	var near: Array = []
	for s in _slots:
		var d := s.pos.distance_to(pos)
		if d < radius + s.rad and s.fuel > 0.02:
			near.append([d, s])
	near.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for k in mini(max_n, near.size()):
		var s: Slot = near[k][1]
		var a := amount * (1.0 - 0.5 * float(near[k][0]) / (radius + s.rad))
		if a > s.jet:
			s.jet = a
			s.jet_tau = tau


## Up to 24 capsules {a: Vector3 world, b: Vector3 world, radius: m} (the logs):
## the gas flows around them. One voxelization per step, and only if they change.
func set_obstacles(list: Array) -> void:
	_obstacles = list.slice(0, MAX_OBSTACLES)
	_caps_dirty = true


func is_sleeping() -> bool:
	return _asleep


func grid_size() -> Vector3i:
	return _grid


func cell_size() -> float:
	return _cell


## Mean of the GPU ms per simulation step (needs debug_timing = true), -1 if unknown.
func gpu_ms_per_step() -> float:
	if _gpu == null or _gpu.gpu_ms.is_empty():
		return -1.0
	var acc := 0.0
	for v in _gpu.gpu_ms:
		acc += v
	return acc / _gpu.gpu_ms.size()


## Median and minimum of the GPU ms per step (the minimum holds better if the GPU is shared).
func gpu_ms_stats() -> Vector2:
	if _gpu == null or _gpu.gpu_ms.is_empty():
		return Vector2(-1.0, -1.0)
	var a := _gpu.gpu_ms.duplicate()
	a.sort()
	return Vector2(a[a.size() / 2], a[0])


func reset_timing() -> void:
	if _gpu:
		_gpu.gpu_ms = PackedFloat64Array()


func sim_rate() -> float:
	return float(_tier.hz)


## Debug only: reads the fields back from the GPU (blocks). Returns the latest result.
func debug_stats() -> Dictionary:
	if _gpu == null or not _gpu.ready:
		return {}
	RenderingServer.call_on_render_thread(_gpu.stats_rt)
	return _gpu.stats


## Debug only: the grid scalars (r fuel, g temperature, b smoke, a products)
## in half precision, cell (x, y, z) at index ((z * ny + y) * nx + x) * 8. Blocks the GPU.
func debug_field() -> PackedByteArray:
	if _gpu == null or not _gpu.ready:
		return PackedByteArray()
	RenderingServer.call_on_render_thread(_gpu.field_rt)
	return _gpu.field


func stats_text() -> String:
	if not _supported:
		return "Fire: particles (no GPU compute)"
	return "GPU fire %s %dx%dx%d · %.0f Hz · %s%s" % [QUALITY_NAMES[quality], _grid.x, _grid.y, _grid.z,
			float(_tier.hz), "asleep" if _asleep else "active", "" if _on_screen else " (off screen)"]


# --- Cycle ----------------------------------------------------------------------

func _process(delta: float) -> void:
	delta = minf(delta, 0.1)
	_update_slots(delta)
	if not _supported:
		_update_fallback(delta)
		return
	if _gpu == null:
		return
	if not _gpu.ready:
		if _gpu.failed:
			_switch_to_fallback()
		return
	if not _bound:
		# The Texture3DRD is connected only AFTER the RD texture exists.
		_tex3d = Texture3DRD.new()
		_tex3d.texture_rd_rid = _gpu.tex.scal_a
		_mat.set_shader_parameter("sim_tex", _tex3d)
		_occ3d = Texture3DRD.new()
		_occ3d.texture_rd_rid = _gpu.tex.occ
		_mat.set_shader_parameter("occ_tex", _occ3d)
		_bound = true
	if debug_timing:
		RenderingServer.call_on_render_thread(_gpu.poll_rt)

	var emitting := _any_emission()
	if emitting:
		_quiet = 0.0
		if _asleep:
			_wake()
	else:
		_quiet += delta
	if _asleep:
		return
	# In the last instants before sleeping the volume fades out, so there is no jump.
	_fade = clampf((sleep_delay - _quiet) / 1.0, 0.0, 1.0)
	_mat.set_shader_parameter("intensity", _fade)
	_mat.set_shader_parameter("smoke_glow", light_hint * 0.6)
	_mat.set_shader_parameter("emission_strength", emission_strength / (1.0 + emission_compress * light_hint))
	if _quiet > sleep_delay:
		_sleep()
		return
	if not _on_screen:
		_accum = 0.0
		return
	# Only after a frame has really been drawn: otherwise lists and timestamps pile up.
	if _frames_drawn == _last_submit:
		return
	var step := 1.0 / float(_tier.hz)
	_accum += delta
	var n := 0
	while _accum >= step and n < 2:
		_accum -= step
		n += 1
		_submit_step(step)
	if _accum > step:
		_accum = 0.0 # no spiral: lost time is let go
	if n > 0:
		_last_submit = _frames_drawn


func _submit_step(dt: float) -> void:
	_sim_time += dt
	_step_index += 1
	_update_draft(dt)
	var emit := _emitter_bytes()
	var caps := PackedByteArray()
	var ncaps := mini(_obstacles.size(), MAX_OBSTACLES)
	if _caps_dirty:
		caps = _capsule_bytes()
		if caps == _caps_sent:
			caps = PackedByteArray()
		else:
			_caps_sent = caps
		_caps_dirty = false
	var pcb := _push_constants(dt, emit.size() / EMITTER_STRIDE, ncaps)
	RenderingServer.call_on_render_thread(_gpu.step_rt.bind(pcb, emit, caps, debug_timing))


func _any_emission() -> bool:
	for s in _slots:
		if s.fuel + s.heat + s.smoke > 0.003 or s.t_fuel + s.t_heat + s.t_smoke > 0.0:
			return true
	return false


func _sleep() -> void:
	_asleep = true
	_volume.visible = false
	if _gpu and _gpu.ready:
		RenderingServer.call_on_render_thread(_gpu.clear_rt)


func _wake() -> void:
	_asleep = false
	_quiet = 0.0
	_accum = 0.0
	_volume.visible = _bound
	_caps_dirty = true
	_caps_sent = PackedByteArray()


# --- Emitters -----------------------------------------------------------------

func _strength(e: Dictionary) -> float:
	var r := float(e.get("radius", 0.04))
	return (float(e.get("fuel", 0.0)) + float(e.get("heat", 0.0)) * 0.5 + float(e.get("smoke", 0.0)) * 0.3) * r * r


func _new_slot(p: Vector3, r: float) -> Slot:
	if _slots.size() >= MAX_EMITTERS:
		# Recycles the weakest slot that is going out; otherwise no room.
		var weakest: Slot = null
		var w := INF
		for s in _slots:
			if s.claimed:
				continue
			var v := s.fuel + s.heat + s.smoke
			if v < w:
				w = v
				weakest = s
		if weakest == null:
			return null
		_slots.erase(weakest)
	var s := Slot.new()
	s.pos = p
	s.t_pos = p
	s.rad = r
	s.t_rad = r
	s.seed = _rng.randf() * 10.0
	s.rate_a = _rng.randf_range(0.35, 0.9)
	s.rate_b = _rng.randf_range(1.2, 2.5)
	_slots.append(s)
	return s


func _update_slots(delta: float) -> void:
	var k := 1.0 - exp(-delta / maxf(smoothing_time, 0.01))
	var kp := 1.0 - exp(-delta / maxf(smoothing_time * 0.5, 0.01)) # the position follows faster
	var total := 0.0
	var i := _slots.size() - 1
	while i >= 0:
		var s := _slots[i]
		s.pos = s.pos.lerp(s.t_pos, kp)
		s.vel = s.vel.lerp(s.t_vel, k)
		s.rad = lerpf(s.rad, s.t_rad, k)
		s.fuel = lerpf(s.fuel, s.t_fuel, k)
		s.heat = lerpf(s.heat, s.t_heat, k)
		s.smoke = lerpf(s.smoke, s.t_smoke, k)
		# Spontaneous jets: pyrolysis gas does not come out steadily, now and then it vents suddenly.
		s.jet *= exp(-delta / maxf(s.jet_tau, 0.05))
		if s.jet < 0.05 and _rng.randf() < jet_rate * s.fuel * s.heat * delta:
			s.jet = _rng.randf_range(0.4, 1.0) * jet_strength
			s.jet_tau = _rng.randf_range(0.12, 0.35)
		if s.t_fuel + s.t_heat + s.t_smoke <= 0.0 and s.fuel + s.heat + s.smoke < 0.003:
			_slots.remove_at(i)
		else:
			total += s.fuel * (0.4 + 0.6 * s.heat) * (s.rad / 0.04) * (s.rad / 0.04)
		i -= 1
	# ~1 with a lively fire (~40 full emitters of 4 cm), ~0.3 with a few small flames.
	var target := clampf(total / 24.0, 0.0, 1.0)
	light_hint = lerpf(light_hint, target, 1.0 - exp(-delta / 0.3))


func _box_min_local() -> Vector3:
	return Vector3(-_eff_box.x * 0.5, 0.0, -_eff_box.z * 0.5)


func _emitter_bytes() -> PackedByteArray:
	var f := PackedFloat32Array()
	var inv := global_transform.affine_inverse()
	var bmin := _box_min_local()
	var inv_h := 1.0 / _cell
	for s in _slots:
		if s.fuel + s.heat + s.smoke < 0.003:
			continue
		var g := (inv * s.pos - bmin) * inv_h
		# At least 5 cm (and 1.8 cells): the emitter sits ~1.5 cells outside the log and its sphere
		# must touch the surface, or the flame stays detached from the wood (solid cells are
		# skipped). In meters, so the fire has the same size at every quality.
		var r := maxf(maxf(s.rad, MIN_EMITTER_RADIUS) * inv_h, 1.8)
		var v := (inv.basis * s.vel) * inv_h
		# Own pulsation: two smooth random rhythms per emitter, never in phase with each other.
		var p := (_vnoise1(_sim_time * s.rate_a + s.seed * 7.3) * 0.6
				+ _vnoise1(_sim_time * s.rate_b + s.seed * 3.1 + 50.0) * 0.4) * 2.0 - 1.0
		var fuel := s.fuel * clampf(1.0 + emitter_pulse * p, 0.0, 2.0)
		f.append_array([g.x, g.y, g.z, r, fuel, s.heat, s.smoke, s.seed, v.x, v.y, v.z, minf(s.jet, 2.0)])
	return f.to_byte_array()


## Smooth 1D value noise in 0..1 (integer hash + quintic interpolation).
static func _vnoise1(x: float) -> float:
	var i := floorf(x)
	var f := x - i
	var u := f * f * f * (f * (f * 6.0 - 15.0) + 10.0)
	return lerpf(_hash1(i), _hash1(i + 1.0), u)


static func _hash1(n: float) -> float:
	var v := sin(fmod(n, 10000.0) * 12.9898 + 4.1414) * 43758.5453
	return v - floorf(v)


## Room air: Ornstein-Uhlenbeck (slow wander around zero) + rare, soft gusts.
func _update_draft(dt: float) -> void:
	var tau := maxf(room_draft_time, 0.5)
	var k := sqrt(2.0 * dt / tau)
	_draft_ou.x += -_draft_ou.x * dt / tau + room_draft * k * _rng.randfn()
	_draft_ou.y += -_draft_ou.y * dt / tau + room_draft * room_draft_depth * k * _rng.randfn()
	if _gust_t < 0.0:
		if _rng.randf() < draft_gust_rate * dt:
			_gust_t = 0.0
			_gust_len = _rng.randf_range(1.5, 3.5)
			_gust = Vector2(_rng.randf_range(-1.0, 1.0), _rng.randf_range(-0.5, 0.5)).normalized() \
					* draft_gust_strength * _rng.randf_range(0.5, 1.0)
	else:
		_gust_t += dt
		if _gust_t > _gust_len:
			_gust_t = -1.0


## Room air at this instant (m/s, local): x sideways, y toward the room (+) or inward (-).
func room_air() -> Vector2:
	var g := Vector2.ZERO
	if _gust_t >= 0.0:
		g = _gust * (0.5 - 0.5 * cos(TAU * _gust_t / _gust_len)) # rises and falls without jumps
	return _draft_ou + g


func _capsule_bytes() -> PackedByteArray:
	var f := PackedFloat32Array()
	var inv := global_transform.affine_inverse()
	var bmin := _box_min_local()
	var inv_h := 1.0 / _cell
	for o: Dictionary in _obstacles.slice(0, MAX_OBSTACLES):
		var a := (inv * (o.get("a", Vector3.ZERO) as Vector3) - bmin) * inv_h
		var b := (inv * (o.get("b", Vector3.ZERO) as Vector3) - bmin) * inv_h
		var r := float(o.get("radius", 0.04)) * inv_h
		f.append_array([a.x, a.y, a.z, r, b.x, b.y, b.z, 0.0])
	if f.is_empty():
		f.append_array([0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]) # non-empty buffer: the pass clears the mask
	return f.to_byte_array()


func _push_constants(dt: float, emitter_count: int, obstacle_count: int) -> PackedByteArray:
	var h := _cell
	var b := PackedByteArray()
	b.resize(PC_SIZE)
	var ints := [_grid.x, _grid.y, _grid.z, emitter_count, obstacle_count, _step_index, 0, 0]
	for i in ints.size():
		b.encode_s32(i * 4, ints[i])
	# Turbulence octaves: never finer than ~2 and 1.5 cells (below that it would be mere jitter).
	var l1 := maxf(turbulence_scale, 2.0 * h)
	var l2 := maxf(turbulence_scale * 0.5, 1.5 * h)
	var air := room_air()
	# info.z and info.w are floats written bit by bit (the shader reads them back with intBitsToFloat).
	b.encode_float(24, h / l2)
	b.encode_float(28, air.x / h)
	# The noise time restarts every ~34 minutes (invisible jump: it is only a force) and has a
	# random phase: float32 stays precise and every game has different shapes.
	var t_noise := fmod(_sim_time + _time_phase, 2048.0)
	# The room air forward/backward is added to the updraft, which always stays at least at 60%.
	var drf := maxf(draft - air.y, draft * 0.6)
	var f := [dt, t_noise, buoyancy / h, vorticity,
			burn_rate, heat_release, cooling, smoke_yield,
			vel_dissipation, smoke_dissipation, smoke_weight / h, fuel_dissipation,
			ignition_temp, products_mix, drf / h, turbulence / h,
			h / l1, max_speed / h, oxygen_use, emit_speed / h,
			emit_fuel, emit_smoke, emit_temp, mixing_cooling]
	for i in f.size():
		b.encode_float(32 + i * 4, f[i])
	return b


# --- Resources ------------------------------------------------------------------------

func _load_shaders() -> bool:
	if _spirv_ok:
		return true
	for n: String in PASSES:
		var path := "res://shaders/fire/sim_%s.glsl" % n
		if not ResourceLoader.exists(path):
			push_warning("FireSim: %s is missing (run --import after editing the .glsl files)" % path)
			return false
		var file := load(path) as RDShaderFile
		if file == null:
			return false
		var spirv := file.get_spirv()
		if spirv == null or spirv.compile_error_compute != "":
			push_error("FireSim: compute shader %s does not compile: %s" % [n, spirv.compile_error_compute if spirv else "?"])
			return false
		_spirv[n] = spirv
	_spirv_ok = true
	return true


func _apply_quality() -> void:
	_tier = TIERS[quality]
	_cell = float(_tier.cell)
	# Cubic cells: the effective volume rounds box_size to a whole number of cells.
	_grid = Vector3i(maxi(8, roundi(box_size.x / _cell)), maxi(8, roundi(box_size.y / _cell)),
			maxi(8, roundi(box_size.z / _cell)))
	_eff_box = Vector3(_grid) * _cell
	_volume.scale = _eff_box
	_volume.position = Vector3(0.0, _eff_box.y * 0.5, 0.0)
	_notifier.aabb = AABB(_box_min_local(), _eff_box)
	_mat.set_shader_parameter("steps", int(_tier.steps))
	_mat.set_shader_parameter("step_cells", float(_tier.step))
	_mat.set_shader_parameter("box_size_m", _eff_box)
	_mat.set_shader_parameter("grid_size", Vector3(_grid))
	_mat.set_shader_parameter("occ_size", Vector3((_grid + Vector3i(3, 3, 3)) / 4))
	if _supported:
		_create_gpu()
	elif _fallback == null:
		_build_fallback()


func _create_gpu() -> void:
	_destroy_gpu()
	_gpu = Gpu.new()
	_gpu.ts_name = "fire%d" % get_instance_id()
	_bound = false
	_caps_dirty = true
	_caps_sent = PackedByteArray()
	_asleep = true # wakes at the first emitter (and meanwhile the volume stays hidden)
	_volume.visible = false
	RenderingServer.call_on_render_thread(_gpu.init_rt.bind(_grid, _spirv, int(_tier.jacobi), bool(_tier.mac)))


func _destroy_gpu() -> void:
	if _gpu == null:
		return
	# First the Texture3DRD is detached (the RenderingServer releases its copy), then it is freed
	# on the rendering thread: the calls stay in order in the RenderingServer queue.
	for t3: Texture3DRD in [_tex3d, _occ3d]:
		if t3:
			t3.texture_rd_rid = RID()
	_tex3d = null
	_occ3d = null
	if _mat:
		_mat.set_shader_parameter("sim_tex", null)
		_mat.set_shader_parameter("occ_tex", null)
	RenderingServer.call_on_render_thread(_gpu.free_rt)
	_gpu = null
	_bound = false


func _build_volume() -> void:
	_mat = ShaderMaterial.new()
	_mat.shader = VOLUME_SHADER
	_mat.set_shader_parameter("bb_lut", _blackbody_lut())
	_mat.set_shader_parameter("detail_tex", _detail_noise())
	_mat.set_shader_parameter("blue_noise", _blue_noise())
	_mat.set_shader_parameter("lut_max_temp", LUT_MAX_TEMP)
	_mat.set_shader_parameter("emission_strength", emission_strength)
	_mat.set_shader_parameter("fire_absorb", fire_absorb)
	_mat.set_shader_parameter("smoke_absorb", smoke_absorb)
	_mat.set_shader_parameter("detail_amount", detail_amount)
	_mat.set_shader_parameter("intensity", 1.0)
	_volume = MeshInstance3D.new()
	_volume.name = "Volume"
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE
	_volume.mesh = bm
	_volume.material_override = _mat
	_volume.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_volume.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_volume.visible = false
	add_child(_volume)


## Updates the material's appearance parameters (after changing the exports).
func apply_look() -> void:
	_mat.set_shader_parameter("emission_strength", emission_strength)
	_mat.set_shader_parameter("fire_absorb", fire_absorb)
	_mat.set_shader_parameter("smoke_absorb", smoke_absorb)
	_mat.set_shader_parameter("detail_amount", detail_amount)


func get_volume_material() -> ShaderMaterial:
	return _mat


## Black-body color from Planck's law integrated over the CIE 1931 curves (fit by
## Wyman-Sloan-Shirley), in linear sRGB. Normalized chromaticity; intensity that rises
## very steeply with temperature (compressed with a power, as the adapted eye does):
## the colder gas is both redder and much darker.
static func _blackbody_lut() -> ImageTexture:
	if _lut:
		return _lut
	var w := 256
	var img := Image.create_empty(w, 1, false, Image.FORMAT_RGBAF)
	var y_ref := _planck_xyz(1500.0).y
	for i in w:
		var t := LUT_MAX_TEMP * float(i) / float(w - 1)
		var k := LUT_K0 + t * LUT_K_PER_UNIT
		var xyz := _planck_xyz(k)
		var rgb := Vector3(3.2406 * xyz.x - 1.5372 * xyz.y - 0.4986 * xyz.z,
				-0.9689 * xyz.x + 1.8758 * xyz.y + 0.0415 * xyz.z,
				0.0557 * xyz.x - 0.2040 * xyz.y + 1.0570 * xyz.z)
		rgb = rgb.max(Vector3.ZERO)
		var m := maxf(rgb.x, maxf(rgb.y, rgb.z))
		var v := Vector3.ZERO
		if m > 0.0 and xyz.y > 0.0:
			var intensity := pow(xyz.y / y_ref, LUT_GAMMA) * smoothstep(0.3, 0.55, t)
			v = rgb / m * intensity
		img.set_pixel(i, 0, Color(v.x, v.y, v.z, 1.0))
	_lut = ImageTexture.create_from_image(img)
	return _lut


static func _planck_xyz(kelvin: float) -> Vector3:
	var xyz := Vector3.ZERO
	var lam := 380.0
	while lam <= 780.0:
		var l := lam * 1e-9
		var x := 1.4388e-2 / (l * kelvin)
		var b := 0.0 if x > 200.0 else 1.0 / (pow(lam / 1000.0, 5.0) * (exp(x) - 1.0))
		xyz += Vector3(_cie_x(lam), _cie_y(lam), _cie_z(lam)) * b
		lam += 5.0
	return xyz


static func _g(x: float, mu: float, s1: float, s2: float) -> float:
	var t := (x - mu) / (s1 if x < mu else s2)
	return exp(-0.5 * t * t)


static func _cie_x(l: float) -> float:
	return 1.056 * _g(l, 599.8, 37.9, 31.0) + 0.362 * _g(l, 442.0, 16.0, 26.7) - 0.065 * _g(l, 501.1, 20.4, 26.2)


static func _cie_y(l: float) -> float:
	return 0.821 * _g(l, 568.8, 46.9, 40.5) + 0.286 * _g(l, 530.9, 16.3, 31.1)


static func _cie_z(l: float) -> float:
	return 1.217 * _g(l, 437.0, 11.8, 36.0) + 0.681 * _g(l, 459.0, 26.0, 13.8)


static func _blue_noise() -> ImageTexture:
	if _blue:
		return _blue
	var data := Marshalls.base64_to_raw(BLUE_NOISE_B64)
	var img := Image.create_from_data(64, 64, false, Image.FORMAT_R8, data)
	_blue = ImageTexture.create_from_image(img)
	return _blue


## Periodic RGBA 3D noise for the sub-cell detail of the raymarch: rgb warp the
## sampling point (no blocky grid shapes), a roughens the edges.
static func _detail_noise() -> ImageTexture3D:
	if _detail:
		return _detail
	var n := 32
	var chans: Array = []
	for c in 4:
		var fn := FastNoiseLite.new()
		fn.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		fn.frequency = 0.08 if c < 3 else 0.13
		fn.fractal_type = FastNoiseLite.FRACTAL_FBM
		fn.fractal_octaves = 2
		fn.seed = 11 + c * 31
		chans.append(fn.get_seamless_image_3d(n, n, n, false, 0.1, true))
	var layers: Array[Image] = []
	for z in n:
		var data := PackedByteArray()
		data.resize(n * n * 4)
		for c in 4:
			var src: PackedByteArray = (chans[c][z] as Image).get_data()
			for i in n * n:
				data[i * 4 + c] = src[i]
		layers.append(Image.create_from_data(n, n, false, Image.FORMAT_RGBA8, data))
	_detail = ImageTexture3D.new()
	_detail.create(Image.FORMAT_RGBA8, n, n, n, false, layers)
	return _detail


# --- Particle fallback ------------------------------------------------------------

func _switch_to_fallback() -> void:
	push_warning("FireSim: GPU compute not available, using particles")
	_destroy_gpu()
	_supported = false
	_volume.visible = false
	if _fallback == null:
		_build_fallback()


func _build_fallback() -> void:
	_fallback = GPUParticles3D.new()
	_fallback.name = "FallbackFlames"
	_fallback.amount = 160
	_fallback.lifetime = 0.9
	_fallback.randomness = 0.4
	_fallback.local_coords = false
	_fallback.emitting = false
	_fallback.visibility_aabb = AABB(_box_min_local(), _eff_box)
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_POINTS
	pm.direction = Vector3.UP
	pm.spread = 12.0
	pm.initial_velocity_min = 0.12
	pm.initial_velocity_max = 0.35
	pm.gravity = Vector3(0, 1.4, 0) # buoyancy instead of gravity
	pm.damping_min = 0.4
	pm.damping_max = 0.9
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.6
	pm.turbulence_noise_scale = 1.6
	pm.turbulence_noise_speed_random = 0.6
	pm.scale_min = 0.7
	pm.scale_max = 1.3
	var sc := Curve.new()
	sc.add_point(Vector2(0.0, 0.55))
	sc.add_point(Vector2(0.25, 1.0))
	sc.add_point(Vector2(1.0, 0.15))
	var sct := CurveTexture.new()
	sct.curve = sc
	pm.scale_curve = sct
	var grad := Gradient.new()
	# Additive: many overlapped -> low values, the white comes from the sum at the base.
	grad.set_color(0, Color(1.5, 1.0, 0.4, 0.3))
	grad.set_color(1, Color(0.3, 0.03, 0.0, 0.0))
	grad.add_point(0.3, Color(1.3, 0.5, 0.1, 0.28))
	grad.add_point(0.65, Color(0.7, 0.15, 0.02, 0.18))
	var gt := GradientTexture1D.new()
	gt.gradient = grad
	gt.use_hdr = true
	pm.color_ramp = gt
	_fallback.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(0.07, 0.12)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	var soft := GradientTexture2D.new()
	soft.fill = GradientTexture2D.FILL_RADIAL
	soft.fill_from = Vector2(0.5, 0.5)
	soft.fill_to = Vector2(0.5, 0.0)
	var sg := Gradient.new()
	sg.set_color(0, Color(1, 1, 1, 1))
	sg.set_color(1, Color(1, 1, 1, 0))
	soft.gradient = sg
	m.albedo_texture = soft
	quad.material = m
	_fallback.draw_pass_1 = quad
	add_child(_fallback)


func _update_fallback(delta: float) -> void:
	if _fallback == null:
		return
	_fb_timer -= delta
	if _fb_timer > 0.0:
		return
	_fb_timer = 0.1
	# Weighted emission points: the stronger emitters appear more times.
	var pts := PackedVector3Array()
	var total := 0.0
	for s in _slots:
		var w := s.fuel * (0.5 + 0.5 * s.heat)
		if w < 0.02:
			continue
		total += w * (s.rad / 0.04)
		for j in clampi(int(w * 4.0 + 0.5), 1, 4):
			pts.append(to_local(s.pos) + Vector3(randf_range(-1, 1), 0.3, randf_range(-1, 1)) * s.rad * 0.6)
	var pm := _fallback.process_material as ParticleProcessMaterial
	if pts.is_empty():
		_fallback.emitting = false
		return
	var img := Image.create_empty(pts.size(), 1, false, Image.FORMAT_RGBF)
	for j in pts.size():
		var p := pts[j]
		img.set_pixel(j, 0, Color(p.x, p.y, p.z))
	pm.emission_point_texture = ImageTexture.create_from_image(img)
	pm.emission_point_count = pts.size()
	_fallback.amount_ratio = clampf(total / 6.0, 0.15, 1.0)
	_fallback.emitting = true
