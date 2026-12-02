extends RigidBody3D
## Fireplace log: rigid body with a coarse SDF shape, surface patches
## with their thermal state, erosion and breaking while it burns.
##
## Frames:
## - "original frame": that of the freshly made log, with the origin on its
##   initial centre of mass. The pith runs along X and passes through pith_yz. It
##   never changes, not even in the pieces after a break: the material maps the
##   state texture onto it (s along X, angle around the pith).
## - body: the origin is always on the current centre of mass. frame_offset is the
##   position of the body's origin in the original frame, so
##   original = local + frame_offset.
##
## Patches: NS segments along X (~4 cm) × NA = 8 sectors around the pith,
## index i = segment * NA + sector. Position, normal and area of every patch
## come from the real mesh (patches without surface have area 0), so
## they follow the erosion and also work for halves, quarters and broken pieces.
##
## The combustion (combustion.gd) calls thermal_step() at 10 Hz with the heat
## fluxes per segment; here the balance of every patch is done: water that
## evaporates at ~100 °C, pyrolysis with the advancing char front (the char
## layer insulates: the flames decrease by themselves), piloted ignition (~330 °C) or
## spontaneous (~520 °C), flame that stays only above a minimum gas flux,
## ember that oxidises the char, ash that covers it.

signal split(pieces: Array)
signal crumbled(pos: Vector3, volume: float, temp: float)
signal popped(pos: Vector3, strength: float)

const SurfaceNets := preload("res://scripts/wood/surface_nets.gd")
const BURN_SHADER := "res://shaders/fire/burning_wood.gdshader"
const BarkTextures := preload("res://scripts/fire/bark_textures.gd")

const NA := 8
const SEG_LEN := 0.04
const T_AMB := 20.0
const SIG := 5.670e-8

# ---- thermal (SI units, "physical" time: the combustion speeds up by PACE) ----
const EPS := 0.88
const H_CONV := 12.0          # W/m²K
const LV := 2.6e6             # J/kg: heating the water + evaporating it
const C_WOOD := 1500.0        # J/kgK
const D_EFF := 0.004          # m: surface layer that heats up
const D_MOIST := 0.005        # m: layer of water to dry before ignition
const R0_FRONT := 0.015       # m²K/W between surface and pyrolysis front (zero char)
const R0_CORE := 0.08         # m²K/W between surface and the segment core
const K_CHAR := 0.22          # W/mK char (cracked, with radiation in the pores)
const T_PYRO := 300.0         # °C: the char front sits on this isotherm
const H_PYRO := 3.0e5         # J/kg of pyrolysis heat
const CHAR_YIELD := 0.2
const RHO_CHAR_F := 0.22      # char density / wood density
const DHC_VOL := 13.0e6       # J/kg of the pyrolysis gases that burn in flame
const DHC_CHAR := 30.0e6      # J/kg of char
# hysteresis in the stable direction: a lit flame goes out under a lower
# flux than the one needed to light it (its own flame heats and keeps
# the gas above threshold). With the thresholds inverted a patch at the limit lit up and
# went out on alternate steps (bursts of pops and sizzles).
const M_IGN := 0.0032         # kg/m²s: minimum gas for the flame to catch
const M_EXT := 0.0026         # below this the flame goes out (Emberley/Bartlett ~2.5-3)
const M_FULL := 0.010
const T_PILOT := 330.0
const T_AUTO := 520.0
const Q_SELF := 16000.0       # W/m² that its own flame gives back to the patch
const Q_WRAP := 8000.0       # flames of the segment wrapping the patches above
const Q_ADJ := 8000.0        # from nearby patches in flame (propagation)
const E_FLAME := 35000.0      # emissive power added by a segment in flame
const T_OX0 := 300.0          # below, the char does not oxidise appreciably
const T_OX_FULL := 650.0      # above, oxidation is limited by oxygen diffusion
const OX_E := 110.0           # °C: "Arrhenius" slope of the curve (kinetics below T_OX_FULL)
const OX_MAX := 6.7e-6        # m/s of char oxidised at full ember (~0.4 mm/min)
const OX_SURF := 0.6          # part of the ember's heat that stays at the surface
const SPALL_K := 7.0e-4       # 1/s: thick char cracks and falls off (keeps the layer at ~1 cm, as in real fires)
const SPALL_C0 := 0.003       # m: below this thickness the char stays attached
const CHAR_SHRINK := 0.25     # the char shrinks: visible shrinkage per m of char
const ASH_REF := 0.0015       # m of oxidised char for a full film of ash

## Per-segment terms that the combustion writes (stride SEGW per segment):
## 0 A radiation from the other segments (W/m²), 1-3 B directional part,
## 4 Fs sum of view factors, 5-7 Fv directional part, 8 flames/plume
## from below (W/m²), 9 embers (W/m², downward-facing surface), 10 view of the
## embers, 11 fire starter (W/m²), 12 pilot flame present (0/1),
## 13 T⁴ of the environment (K⁴).
const SEGW := 14

const MIN_PIECE := 20.0e-6    # m³: below, the piece crumbles into the embers
const REMESH_MIN_DT := 0.4    # game s between two remeshes
const COL_MIN_DT := 1.5
const ROLL_DAMP := 4.0         # damping of the rotation when still, resting

static var _shader: Shader
static var _shader_checked := false
static var _jobs_running := 0
const MAX_JOBS := 2
# remesh results applied per combustion tick (a new piece
# = 1): nodes, meshes and collision shapes cost on the main thread, and more
# breaks in the same tick caused hitches of 15-60 ms. The others wait.
const APPLY_BUDGET := 3
static var _apply_used := 0
static var _apply_tick := -1.0
var _apply_wait := 0          # ticks already waited (after 2 it applies anyway: no endless waits)
var _job_joined := false      # job finished and already removed from the count of those running
var _start_wait := 0          # times it found no room for a remesh

var params := {}
var ns := 8
var log_x0 := -0.14
var log_length := 0.28
var log_radius := 0.05
var pith_yz := Vector2.ZERO
var frame_offset := Vector3.ZERO

# ---- per-patch state (contract) ----
var temp := PackedFloat32Array()
var moisture := PackedFloat32Array()
var volatiles := PackedFloat32Array()
var char_depth := PackedFloat32Array()
var ash := PackedFloat32Array()
var flaming := PackedFloat32Array()
# ---- per-patch state (internal) ----
var flame_int := PackedFloat32Array()   # 0..1 flame strength
var recess := PackedFloat32Array()      # m of char consumed (oxidised or fallen)
var rec_base := PackedFloat32Array()    # erosion already "baked" into the base shape
var mflux := PackedFloat32Array()       # kg/m²s of pyrolysis gas
var tmax := PackedFloat32Array()        # maximum temperature seen (scorched)
var hrr_p := PackedFloat32Array()       # W
var w0 := PackedFloat32Array()          # kg/m² of water in the surface layer
var cs0 := PackedFloat32Array()         # J/m²K thermal mass of the layer
var ign_off := PackedFloat32Array()     # °C of ignition offset (birch bark)
var bark_fuel := PackedFloat32Array()
# ---- patch geometry (local body) ----
var patch_pos := PackedVector3Array()
var patch_nrm := PackedVector3Array()
var p_area := PackedFloat32Array()
var active := PackedInt32Array()
# ---- per segment ----
var core_temp := PackedFloat32Array()
var seg_xs0 := PackedFloat32Array()     # initial section (m²)
var seg_xs := PackedFloat32Array()
var seg_depth0 := PackedFloat32Array()  # maximum depth from the surface, initial
var seg_depth := PackedFloat32Array()
var seg_r := PackedFloat32Array()       # current equivalent radius
var seg_center := PackedVector3Array()  # centre (local body)
var seg_area := PackedFloat32Array()    # surface of its patches
var seg_E := PackedFloat32Array()       # W/m² seen by the others (surface + flames)
var seg_flame := PackedFloat32Array()   # 0..1
var seg_hrr := PackedFloat32Array()     # W
var seg_glow := PackedFloat32Array()    # area (m²) weighted by incandescence
var seg_fdir := PackedVector3Array()    # mean flame direction (world, weighted by W)
# ---- world (updated only if the log has moved) ----
var wpos := PackedVector3Array()
var nwx := PackedFloat32Array()
var nwy := PackedFloat32Array()
var nwz := PackedFloat32Array()
var seg_wc := PackedVector3Array()
var axis_dir := Vector3.RIGHT
var world_version := 0
var _last_xf := Transform3D()

# ---- outputs of the last thermal step ----
var hrr_w := 0.0
var flame_area := 0.0
var glow_area := 0.0
var evap_kgps := 0.0
var smoke_kgps := 0.0
var pop_area := 0.0
var max_temp := T_AMB
var shed_m3 := 0.0              # fallen char to pass to the ember bed
var ignited_now := false
var flaming_count := 0
var dormant := true
var _cold_ticks := 0
static var _nan_warned := false
var debug_patch := -1           # for tests: the patches of this segment write their fluxes into debug_info
var debug_info := {}

# ---- shape ----
var base_sdf := PackedFloat32Array()
var dims := Vector3i.ZERO
var voxel := 0.006
var g0 := Vector3.ZERO           # grid corner (original frame)
var _volume := 0.0
var _volume0 := 0.0
var _rho := 600.0
var _mc := 0.15
var _sp := {}
var _e_meshed := PackedFloat32Array()   # absolute erosion of the last mesh
var _cuts := PackedFloat32Array()
var _break_at := PackedFloat32Array()   # game time of the scheduled break per segment (-1 = no)
var _job: RemeshJob = null
var _job_id := -1
var _last_mesh_t := -10.0
var _last_col_t := -10.0
var _col_volume := 0.0
var _now := 0.0
var _last_check_t := -10.0
var pending_dt := 0.0          # physical s accumulated waiting for the next step (turn-based)
var _dead := false
var _shrink_hull := 1.0
var _bbox := AABB()

var mesh_instance: MeshInstance3D
var collision: CollisionShape3D
var material: Material
var _img: Image
var state_tex: ImageTexture
var _tex_bytes := PackedByteArray()
var _hover := false
var _held := false


# =========================================================== construction

## The work done by the first mesh of a new log (in the shape frame,
## centred on the centre of mass). It touches no nodes: it can run in the background.
static func first_mesh_job(p: Dictionary, field: Dictionary) -> RemeshJob:
	var L := float(p.get("length", 0.28))
	var nseg := clampi(roundi(L / SEG_LEN), 4, 12)
	var dm: Vector3i = field.dims
	var j := RemeshJob.new()
	j.base = field.sdf
	j.nx = dm.x
	j.ny = dm.y
	j.nz = dm.z
	j.voxel = float(field.voxel)
	j.g0 = field.g0
	j.ns = nseg
	j.na = NA
	j.log_x0 = -L * 0.5
	j.log_len = L
	j.pith = Vector2.ZERO
	j.force_recenter = true
	j.rec = PackedFloat32Array()
	j.rec.resize(nseg * NA)
	j.rec_abs = j.rec.duplicate()
	return j


## Called by LogFactory.make(): field = {sdf, dims, voxel, g0} in the shape
## frame; prebuilt = first_mesh_job() already run (optional).
func setup(p: Dictionary, field: Dictionary, prebuilt: RemeshJob = null) -> void:
	params = p.duplicate()
	_sp = p.get("sp", {})
	if _sp.is_empty():
		_sp = _species_fallback(String(p.get("species", "beech")))
	_rho = float(p.get("density", 600.0))
	_mc = float(p.get("moisture", 0.15))
	voxel = float(field.voxel)
	dims = field.dims
	log_length = float(p.get("length", 0.28))
	log_radius = float(p.get("radius", 0.05))
	ns = clampi(roundi(log_length / SEG_LEN), 4, 12)
	var gs: Vector3 = field.g0
	_alloc_state()
	base_sdf = field.sdf
	frame_offset = Vector3.ZERO
	# first mesh: already ready (made in the background by the sack) or right away, synchronous
	var job: RemeshJob = prebuilt
	if job == null:
		job = first_mesh_job(p, field)
		job.run()
	var com := Vector3.ZERO
	if not job.pieces.is_empty():
		com = job.pieces[0].offset
		job.pieces[0].offset = Vector3.ZERO
	# original frame = shape frame moved onto the centre of mass
	g0 = gs - com
	pith_yz = Vector2(-com.y, -com.z)
	log_x0 = -log_length * 0.5 - com.x
	_after_first_mesh(job)


func _alloc_state() -> void:
	var np := ns * NA
	for a in ["temp", "moisture", "volatiles", "char_depth", "ash", "flaming", "flame_int", "recess",
			"rec_base", "mflux", "tmax", "hrr_p", "w0", "cs0", "ign_off", "bark_fuel", "p_area",
			"nwx", "nwy", "nwz", "_e_meshed"]:
		var arr := PackedFloat32Array()
		arr.resize(np)
		arr.fill(0.0)
		set(a, arr)
	temp.fill(T_AMB)
	tmax.fill(T_AMB)
	moisture.fill(1.0)
	volatiles.fill(1.0)
	nwy.fill(0.0)
	patch_pos.resize(np)
	patch_nrm.resize(np)
	wpos.resize(np)
	for a in ["core_temp", "seg_xs0", "seg_xs", "seg_depth0", "seg_depth", "seg_r", "seg_area", "seg_E",
			"seg_flame", "seg_hrr", "seg_glow", "_break_at"]:
		var sarr := PackedFloat32Array()
		sarr.resize(ns)
		sarr.fill(0.0)
		set(a, sarr)
	core_temp.fill(T_AMB)
	_break_at.fill(-1.0)
	seg_center.resize(ns)
	seg_fdir.resize(ns)
	seg_wc.resize(ns)


func _after_first_mesh(job: RemeshJob) -> void:
	name = "Log"
	add_to_group("firewood")
	collision_layer = 16
	collision_mask = 1 | 2 | 16
	continuous_cd = false
	contact_monitor = true
	max_contacts_reported = 4
	linear_damp = 0.05
	angular_damp = 0.8
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3.ZERO
	var pm := PhysicsMaterial.new()
	pm.friction = 0.75
	pm.bounce = 0.05
	physics_material_override = pm
	mesh_instance = MeshInstance3D.new()
	mesh_instance.name = "Mesh"
	add_child(mesh_instance)
	collision = CollisionShape3D.new()
	collision.name = "Shape"
	add_child(collision)
	_make_material()
	if job.pieces.is_empty():
		push_warning("firewood: empty shape")
		return
	var pc: Dictionary = job.pieces[0]
	_apply_piece_geometry(pc, true)
	_volume0 = _volume
	seg_xs0 = seg_xs.duplicate()
	seg_depth0 = seg_depth.duplicate()
	for s in ns:
		seg_depth0[s] = maxf(seg_depth0[s], voxel)
	_init_patch_props()
	_e_meshed = job.rec_abs.duplicate()
	_update_collision(true)
	_write_state_tex()


# fixed patch properties: water, thermal mass, bark
func _init_patch_props() -> void:
	var bf := float(_sp.get("bark_fuel", 0.0))
	var ig := float(_sp.get("ign", 0.0))
	var bark := float(params.get("bark", 0.0))
	for s in ns:
		var d0 := seg_depth0[s]
		var deff := minf(D_EFF, 0.33 * d0)
		var dm := minf(D_MOIST, 0.4 * d0)
		for k in NA:
			var i := s * NA + k
			w0[i] = maxf(_mc * _rho * dm, 1e-4)
			cs0[i] = _rho * C_WOOD * deff
			ign_off[i] = ig
			# bark patches: as far from the pith as the outer radius
			if bark > 0.0 and p_area[i] > 0.0:
				var pq := patch_pos[i] + frame_offset
				var rr := Vector2(pq.y, pq.z).distance_to(pith_yz)
				if rr > log_radius * 0.82:
					bark_fuel[i] = bf
					ign_off[i] = ig - 40.0 * bf


static func _species_fallback(sp: String) -> Dictionary:
	return {"density": 600.0, "style": 0, "pop": 0.6, "ign": 0.0, "ox": 1.0, "bark_fuel": 0.0}


func _make_material() -> void:
	if not _shader_checked:
		_shader_checked = true
		if ResourceLoader.exists(BURN_SHADER):
			_shader = load(BURN_SHADER) as Shader
	_tex_bytes.resize(NA * ns * 4)
	_img = Image.create_empty(NA, ns, false, Image.FORMAT_RGBA8)
	state_tex = ImageTexture.create_from_image(_img)
	if _shader != null:
		var m := ShaderMaterial.new()
		m.shader = _shader
		m.set_shader_parameter("state_tex", state_tex)
		m.set_shader_parameter("log_x0", log_x0)
		m.set_shader_parameter("log_length", log_length)
		m.set_shader_parameter("pith_yz", pith_yz)
		var kindling := String(params.get("kind", "")) == "kindling"
		# kindling: no bark (an "infinite" radius)
		m.set_shader_parameter("log_radius", 1.0 if kindling else log_radius)
		m.set_shader_parameter("bark_thickness", 0.0 if kindling else float(params.get("bark", 0.004)))
		m.set_shader_parameter("frame_offset", frame_offset)
		m.set_shader_parameter("seed", float(int(params.get("seed", 0)) % 997) * 0.37)
		m.set_shader_parameter("bark_style", int(_sp.get("style", 0)))
		if _sp.has("early"):
			m.set_shader_parameter("early_color", _sp.early)
			m.set_shader_parameter("late_color", _sp.late)
			m.set_shader_parameter("sap_color", _sp.sap)
			m.set_shader_parameter("bark_color", _sp.bark_color)
			m.set_shader_parameter("bark_dark", _sp.bark_dark)
		if _sp.has("rings"):
			m.set_shader_parameter("ring_density", float(_sp.rings))
		# every log a different tree (rings, sapwood, tint) and photographic bark
		BarkTextures.vary_interior(m, _sp, int(params.get("seed", 0)))
		BarkTextures.apply(m, String(params.get("species", "beech")), kindling)
		# damp wood: no seasoning checks
		m.set_shader_parameter("check_amount", clampf(1.0 - (_mc - 0.15) / 0.2, 0.0, 1.0))
		material = m
	else:
		var sm := StandardMaterial3D.new()
		sm.albedo_color = _sp.get("early", Color(0.75, 0.6, 0.45))
		sm.roughness = 0.8
		sm.emission_enabled = true
		sm.emission = Color(0, 0, 0)
		material = sm
	mesh_instance.material_override = material


## Reapplies the photographic bark (F6 style change or F4 quality change).
func refresh_bark() -> void:
	if material is ShaderMaterial:
		BarkTextures.apply(material as ShaderMaterial, String(params.get("species", "beech")),
				String(params.get("kind", "")) == "kindling")


# =========================================================== public API

func patch_count() -> int:
	return ns * NA


func patch_world_pos(i: int) -> Vector3:
	return global_transform * patch_pos[i]


func patch_world_normal(i: int) -> Vector3:
	return (global_transform.basis * patch_nrm[i]).normalized()


func patch_area(i: int) -> float:
	return p_area[i]


## Ends of the log's axis (world), along local X through the centre of the section.
func axis_world() -> Array:
	var c := _bbox.get_center()
	var a := Vector3(_bbox.position.x, c.y, c.z)
	var b := Vector3(_bbox.end.x, c.y, c.z)
	return [global_transform * a, global_transform * b]


## Radius of the cylinder with the same volume and the same length.
func radius_avg() -> float:
	return sqrt(_volume / (PI * maxf(_bbox.size.x, 0.02)))


func volume() -> float:
	return _volume


func length_now() -> float:
	return _bbox.size.x


func heat_release_kw() -> float:
	return hrr_w * 0.001


func is_burning() -> bool:
	return flaming_count > 0 or glow_area > 1e-4


func is_flaming() -> bool:
	return flaming_count > 0


func set_highlight(on: bool) -> void:
	_hover = on
	_apply_highlight()


func set_held(on: bool) -> void:
	_held = on
	_apply_highlight()


## Makes the ash fall (log moved, poked): the ember comes out underneath.
func knock_ash(amount := 0.6) -> void:
	for i in ash.size():
		ash[i] *= 1.0 - amount


## Mean surface temperature (°C, area-weighted).
func mean_temp() -> float:
	var s := 0.0
	var a := 0.0
	for i in active:
		s += temp[i] * p_area[i]
		a += p_area[i]
	return s / maxf(a, 1e-9)


## Short text for the tests.
func state_summary() -> String:
	var a := 0.0
	var ch := 0.0
	var vo := 0.0
	var mo := 0.0
	var fl := 0.0
	var tt := 0.0
	var ash_m := 0.0
	for i in active:
		var ar := p_area[i]
		a += ar
		ch += (char_depth[i] + recess[i]) * ar
		vo += volatiles[i] * ar
		mo += moisture[i] * ar
		fl += flaming[i] * ar
		tt += temp[i] * ar
		ash_m += ash[i] * ar
	a = maxf(a, 1e-9)
	return "T%4.0f fl%3.0f%% ch%4.1fmm vo%3.0f%% mo%3.0f%% as%3.0f%% V%4.0fcc %4.2fkW" % [
		tt / a, fl / a * 100.0, ch / a * 1000.0, vo / a * 100.0, mo / a * 100.0, ash_m / a * 100.0,
		_volume * 1e6, hrr_w * 0.001]


func _apply_highlight() -> void:
	if material is ShaderMaterial:
		(material as ShaderMaterial).set_shader_parameter("hover", 1.0 if _hover else 0.0)
		(material as ShaderMaterial).set_shader_parameter("held", 1.0 if _held else 0.0)
	elif material is StandardMaterial3D:
		_update_fallback_material()


# =========================================================== world

## Recomputes the patch positions/normals in the world, only if the log has moved.
func refresh_world(force := false) -> bool:
	var xf := global_transform if is_inside_tree() else transform
	if not force and xf.is_equal_approx(_last_xf):
		return false
	_last_xf = xf
	world_version += 1
	var b := xf.basis.orthonormalized()
	axis_dir = b.x
	for i in active:
		wpos[i] = xf * patch_pos[i]
		var n := b * patch_nrm[i]
		nwx[i] = n.x
		nwy[i] = n.y
		nwz[i] = n.z
	for s in ns:
		seg_wc[s] = xf * seg_center[s]
	return true


# =========================================================== thermal balance

## One step of the balance of all the patches. dt in physical seconds; sg = terms
## per segment (see SEGW), segment s of this log sits at (sbase + s) * SEGW.
func thermal_step(dt: float, sg: PackedFloat32Array, sbase: int, vigor: float) -> void:
	var T := temp
	var M := moisture
	var V := volatiles
	var CD := char_depth
	var AS := ash
	var FL := flaming
	var FI := flame_int
	var RC := recess
	var MF := mflux
	var TM := tmax
	var HR := hrr_p
	var PA := p_area
	var NX := nwx
	var NY := nwy
	var NZ := nwz
	var W0 := w0
	var CS := cs0
	var IG := ign_off
	var BF := bark_fuel
	var rho := _rho
	var mvf := rho * (1.0 - CHAR_YIELD)
	var ox_max := OX_MAX * float(_sp.get("ox", 1.0))
	var q_self := Q_SELF * vigor
	var q_adj := Q_ADJ * vigor * 0.25
	var inv_k_char := 1.0 / K_CHAR
	var inv_ox_e := 1.0 / OX_E
	var ox_heat := rho * RHO_CHAR_F * DHC_CHAR
	var ox_surf := ox_heat * OX_SURF
	var inv_dt := 1.0 / dt
	var seglen := log_length / ns
	var t_amb := T_AMB
	var o_hrr := 0.0
	var o_flame_a := 0.0
	var o_glow_a := 0.0
	var o_evap := 0.0
	var o_smoke := 0.0
	var o_pop := 0.0
	var o_tmax := T_AMB
	var o_shed := 0.0
	var o_nfl := 0
	var was_flaming := flaming_count > 0
	var any_hot := false
	var last := ns - 1
	for s in ns:
		var row := s * NA
		if seg_area[s] <= 0.0:
			seg_flame[s] = 0.0
			seg_E[s] = 0.0
			seg_hrr[s] = 0.0
			seg_glow[s] = 0.0
			for k in NA:
				FL[row + k] = 0.0
				FI[row + k] = 0.0
			continue
		var sb := (sbase + s) * SEGW
		var A := sg[sb]
		var Bx := sg[sb + 1]
		var By := sg[sb + 2]
		var Bz := sg[sb + 3]
		var Fs := sg[sb + 4]
		var Fvx := sg[sb + 5]
		var Fvy := sg[sb + 6]
		var Fvz := sg[sb + 7]
		var q_up0 := sg[sb + 8] + sg[sb + 11]
		var bedq := sg[sb + 9]
		var bedv := sg[sb + 10]
		var pil_flag := sg[sb + 12] > 0.5
		var env_rad := SIG * sg[sb + 13]
		# gas temperature around the segment (the same as the radiant environment:
		# room, or halfway between room and walls inside the firebox)
		var t_gas := pow(maxf(sg[sb + 13], 1.0), 0.25) - 273.15
		if t_gas < t_amb:
			t_gas = t_amb
		var inv_d0 := 1.0 / seg_depth0[s]
		var tcore := core_temp[s]
		# enthalpy per kg of wood at the front: heating it up to 300 °C, pyrolysis,
		# and the water still inside
		var dtp := T_PYRO - tcore
		if dtp < 30.0:
			dtp = 30.0
		var inv_rhoh := 1.0 / (rho * (C_WOOD * dtp + H_PYRO + _mc * LV))
		var wrap := Q_WRAP * vigor * seg_flame[s]
		var wrap_pilot := wrap > 1500.0
		var g_sum := 0.0
		var gt_sum := 0.0
		var sE := 0.0
		var sA := 0.0
		var sFl := 0.0
		var sH := 0.0
		var fdx := 0.0
		var fdy := 0.0
		var fdz := 0.0
		var sGl := 0.0
		var prow := row - NA
		var nrow := row + NA
		for k in NA:
			var i := row + k
			var area := PA[i]
			if area <= 0.0:
				# patch without surface (consumed, or belonging to another part after a
				# break): no "ghost" flame that heats the neighbours
				FL[i] = 0.0
				FI[i] = 0.0
				continue
			var t := T[i]
			var nx := NX[i]
			var ny := NY[i]
			var nz := NZ[i]
			# ---- incoming fluxes ----
			var qrad := A + nx * Bx + ny * By + nz * Bz
			if qrad < 0.0:
				qrad = 0.0
			var flog := Fs + nx * Fvx + ny * Fvy + nz * Fvz
			if flog < 0.0:
				flog = 0.0
			elif flog > 0.85:
				flog = 0.85
			var wdown := 0.5 - 0.5 * ny
			var fenv := 1.0 - flog - bedv * wdown
			if fenv < 0.05:
				fenv = 0.05
			var a_sh := AS[i]
			var eps := EPS - 0.25 * a_sh
			var kp := i + 1 if k < NA - 1 else row
			var km := i - 1 if k > 0 else row + NA - 1
			var nb := FL[kp] + FL[km]
			if s > 0:
				nb += FL[prow + k]
			if s < last:
				nb += FL[nrow + k]
			var q_up := q_up0 * (0.7 - 0.3 * ny)
			var q_in := eps * (qrad + bedq * wdown + env_rad * fenv) + FL[i] * (0.6 + 0.4 * FI[i]) * q_self * (0.7 + 0.3 * ny) \
					+ wrap * (0.5 + 0.5 * ny) + q_adj * nb + q_up
			# ember: the char oxidises and heats the surface
			var c := CD[i]
			var rox := 0.0
			if c > 0.0002 and t > T_OX0:
				# kinetics (exponential) up to ~650 °C, then limited by the oxygen
				# that arrives: a surface at 500-650 °C already does 25-100% of the maximum
				var x := 1.0 if t >= T_OX_FULL else exp((t - T_OX_FULL) * inv_ox_e)
				# under the flame the oxygen is partly consumed by the flame
				rox = ox_max * x * (1.0 - 0.5 * a_sh) * (1.0 - 0.5 * FL[i])
				if rox > 2.0 * c * inv_dt:
					rox = 2.0 * c * inv_dt
				q_in += rox * ox_surf
			# ---- losses, linearised around t (implicit step: stable even with large dt) ----
			var tk := t + 273.15
			var tk2 := tk * tk
			var em := eps * SIG * tk2 * tk2
			var cr := c * inv_k_char
			var gc := 1.0 / (R0_CORE + cr)
			var rfront := R0_FRONT + cr
			var vol := V[i]
			var m := M[i]
			# convection toward the gas that is really there: in the firebox the air is already
			# hot (walls), and inside its own flame heat is not lost by
			# convection (the flame's return, Q_SELF, already contains it)
			var hcv := H_CONV * (1.0 - FL[i] * (0.6 + 0.4 * FI[i]))
			var loss := em + hcv * (t - t_gas) + gc * (t - tcore)
			var dloss := 4.0 * em / tk + hcv + gc
			if t > T_PYRO and vol > 0.0 and m <= 0.0:
				var gf := 1.0 / rfront
				loss += (t - T_PYRO) * gf
				dloss += gf
			var cfrac := c * (1.0 / D_EFF)
			if cfrac > 1.0:
				cfrac = 1.0
			var den := CS[i] * (1.0 - 0.6 * cfrac) * inv_dt + dloss
			var tn := t + (q_in - loss) / den
			# ---- water: above ~100 °C the extra heat makes it evaporate ----
			if m > 0.0:
				var tcap := 115.0 - 15.0 * m
				if tn > tcap:
					var wl := W0[i]
					var dm := (tn - tcap) * den * dt / (LV * wl)
					if dm >= m:
						tn = tcap + (dm - m) * LV * wl / (den * dt)
						o_evap += m * wl * area * inv_dt
						m = 0.0
					else:
						m -= dm
						tn = tcap
						o_evap += dm * wl * area * inv_dt
					M[i] = m
			if not is_finite(tn):
				if not _nan_warned:
					_nan_warned = true
					push_warning("firewood: non-finite T (t=%s qin=%s loss=%s den=%s A=%s up=%s bed=%s)" % [t, q_in, loss, den, A, q_up0, bedq])
				tn = t if is_finite(t) else t_amb
			if tn < t_amb - 5.0:
				tn = t_amb - 5.0
			T[i] = tn
			if tn > TM[i]:
				TM[i] = tn
			if tn > o_tmax:
				o_tmax = tn
			g_sum += gc * area
			gt_sum += gc * area * tn
			# ---- pyrolysis: the char front advances with the heat reaching it ----
			var mf := 0.0
			if m <= 0.0 and vol > 0.0 and tn > T_PYRO:
				var vt := vol * 8.0
				if vt > 1.0:
					vt = 1.0
				var rate := (tn - T_PYRO) / rfront * inv_rhoh * vt
				c += rate * dt
				mf = mvf * rate
				# birch bark: burns like paper at the start
				var bfu := BF[i]
				if bfu > 0.0 and RC[i] + c < 0.004:
					mf += 0.004 * bfu
			MF[i] = mf
			# ---- char that goes away: oxidised (ember) or flaked off (falls into the bed) ----
			var rc := RC[i]
			if c > 0.0:
				var rsp := 0.0
				if c > SPALL_C0 and tn > 400.0:
					var hs := (tn - 400.0) * (1.0 / 300.0)
					if hs > 1.0:
						hs = 1.0
					rsp = SPALL_K * (c - SPALL_C0) * hs
				var rtot := rox + rsp
				if rtot > 0.0:
					var dcons := rtot * dt
					if dcons > c:
						dcons = c
					c -= dcons
					rc += dcons
					RC[i] = rc
					o_shed += dcons * rsp / rtot * area
				CD[i] = c
			vol = 1.0 - (c + rc) * inv_d0
			if vol < 0.0:
				vol = 0.0
			V[i] = vol
			# ---- flame: lights with a pilot (or by itself if very hot), goes out under the threshold ----
			var fnow := 0.0
			if FL[i] > 0.5:
				if mf < M_EXT:
					FL[i] = 0.0
				else:
					fnow = (mf - M_EXT) * (1.0 / (M_FULL - M_EXT))
					if fnow < 0.15:
						fnow = 0.15
					elif fnow > 1.0:
						fnow = 1.0
			elif mf > M_IGN:
				if tn >= T_AUTO or (tn >= T_PILOT + IG[i] and (pil_flag or nb > 0.5 or wrap_pilot or q_up > 4000.0)):
					FL[i] = 1.0
					fnow = 0.25
			FI[i] = fnow
			# ---- ash: the ember produces it, the flame and the motion carry it away ----
			if rox > 0.0 or a_sh > 0.0:
				a_sh += rox * dt * (1.0 / ASH_REF)
				# the flame (gas leaving fast) carries it away: ash
				# accumulates mostly when the char smoulders without flame
				var blow := (0.0006 + 0.03 * fnow) * dt
				if blow > 0.9:
					blow = 0.9
				a_sh -= a_sh * blow
				if a_sh > 1.0:
					a_sh = 1.0
				AS[i] = a_sh
			if s == debug_patch:
				debug_info[k] = {"T": tn, "rad": eps * qrad, "bed": eps * bedq * wdown, "env": eps * env_rad * fenv,
						"self": FL[i] * (0.6 + 0.4 * FI[i]) * q_self * (0.7 + 0.3 * ny), "wrap": wrap * (0.5 + 0.5 * ny),
						"adj": q_adj * nb, "up": q_up, "ox": rox * ox_surf, "em": em, "conv": hcv * (t - t_gas),
						"core": gc * (t - tcore), "mf": mf * 1000.0, "c": c * 1000.0, "m": m, "fl": FL[i], "ny": ny, "tcore": tcore}
			# ---- heat released ----
			var h := rox * ox_heat * area
			if fnow > 0.0:
				var hf := mf * DHC_VOL * area
				h += hf
				o_flame_a += area
				o_nfl += 1
				sFl += (0.6 + 0.4 * fnow) * area
				fdx += nx * hf
				fdy += ny * hf
				fdz += nz * hf
			else:
				o_smoke += mf * area
			HR[i] = h
			sH += h
			if tn > 480.0 and c + rc > 0.0005:
				var gl := (tn - 480.0) * (1.0 / 300.0)
				if gl > 1.0:
					gl = 1.0
				gl *= area
				o_glow_a += gl
				sGl += gl
			if tn > 100.0 and tn < 420.0 and vol > 0.4:
				o_pop += area
			if tn > 35.0:
				any_hot = true
			var tk3 := tn + 273.15
			tk3 *= tk3
			sE += eps * SIG * tk3 * tk3 * area
			sA += area
		# segment core (implicit)
		var vseg := seg_xs[s] * seglen
		if vseg < 1e-7:
			vseg = 1e-7
		var ccore := rho * C_WOOD * vseg * inv_dt
		core_temp[s] = (ccore * tcore + gt_sum) / (ccore + g_sum)
		var ff := sFl / sA if sA > 0.0 else 0.0
		seg_flame[s] = ff
		seg_E[s] = (sE / sA if sA > 0.0 else 0.0) + ff * E_FLAME * vigor
		seg_hrr[s] = sH
		seg_fdir[s] = Vector3(fdx, fdy, fdz)
		seg_glow[s] = sGl
		o_hrr += sH
	temp = T
	moisture = M
	volatiles = V
	char_depth = CD
	ash = AS
	flaming = FL
	flame_int = FI
	recess = RC
	mflux = MF
	tmax = TM
	hrr_p = HR
	hrr_w = o_hrr
	flame_area = o_flame_a
	glow_area = o_glow_a
	evap_kgps = o_evap
	smoke_kgps = o_smoke
	pop_area = o_pop
	max_temp = o_tmax
	shed_m3 += o_shed
	flaming_count = o_nfl
	ignited_now = o_nfl > 0 and not was_flaming
	if not any_hot:
		_cold_ticks += 1
	else:
		_cold_ticks = 0
	dormant = _cold_ticks > 3


## Cools a log far from everything without doing the whole balance.
func is_cold_and_idle() -> bool:
	return dormant and flaming_count == 0


# =========================================================== state texture

func _write_state_tex() -> void:
	var b := _tex_bytes
	var wet_k := _mc * 4.0
	var CH := char_depth
	var RC := recess
	var TM := tmax
	var T := temp
	var AS := ash
	var M := moisture
	for i in ns * NA:
		# the texture has the sectors along u and the segments along v: same order as the patches
		var o := i * 4
		var ch := CH[i] + RC[i]
		# 0..0.45 scorched (from the maximum temperature seen), then char that thickens
		var r := 0.0
		if ch > 0.0002:
			r = 0.45 + 137.5 * ch
			if r > 1.0:
				r = 1.0
		else:
			var x := (TM[i] - 170.0) * (1.0 / 130.0)
			if x > 0.0:
				if x > 1.0:
					x = 1.0
				r = 0.45 * x * x * (3.0 - 2.0 * x)
		var t := T[i]
		var g := (t - 450.0) * (1.0 / 450.0)
		var wet := wet_k * M[i] - 0.72
		b[o] = int(r * 255.0)
		b[o + 1] = 0 if g <= 0.0 else (255 if g >= 1.0 else int(g * 255.0))
		b[o + 2] = int(AS[i] * 255.0)
		b[o + 3] = 0 if wet <= 0.0 else (255 if wet >= 1.0 else int(wet * 255.0))
	_img.set_data(NA, ns, false, Image.FORMAT_RGBA8, b)
	state_tex.update(_img)
	if material is StandardMaterial3D:
		_update_fallback_material()


func update_state_texture() -> void:
	_write_state_tex()


func _update_fallback_material() -> void:
	var sm := material as StandardMaterial3D
	var a := 0.0
	var ch := 0.0
	var inc := 0.0
	var as_ := 0.0
	for i in active:
		var ar := p_area[i]
		a += ar
		ch += minf((char_depth[i] + recess[i]) / 0.003, 1.0) * ar
		inc += clampf((temp[i] - 450.0) / 450.0, 0.0, 1.0) * ar
		as_ += ash[i] * ar
	a = maxf(a, 1e-9)
	ch /= a
	inc /= a
	as_ /= a
	var wood: Color = _sp.get("early", Color(0.75, 0.6, 0.45))
	var col := wood.lerp(Color(0.03, 0.025, 0.02), ch)
	col = col.lerp(Color(0.55, 0.54, 0.52), as_ * 0.7)
	sm.albedo_color = col
	sm.emission = Color(1.0, 0.35, 0.08) * inc * (1.0 - 0.6 * as_) * 3.0
	if _hover or _held:
		sm.emission += Color(0.25, 0.15, 0.05)


# =========================================================== erosion and breaks

func _erosion_abs(i: int) -> float:
	return recess[i] + CHAR_SHRINK * char_depth[i]


func _make_job(check_split: bool, recenter: bool) -> RemeshJob:
	var j := RemeshJob.new()
	j.base = base_sdf
	j.nx = dims.x
	j.ny = dims.y
	j.nz = dims.z
	j.voxel = voxel
	j.g0 = g0
	j.ns = ns
	j.na = NA
	j.log_x0 = log_x0
	j.log_len = log_length
	j.pith = pith_yz
	j.cuts = _cuts.duplicate()
	j.cut_seed = float(int(params.get("seed", 0)) % 101)
	j.check_split = check_split or not _cuts.is_empty()
	j.min_piece = MIN_PIECE
	j.frame_offset = frame_offset
	j.recenter = recenter
	var np := ns * NA
	j.rec = PackedFloat32Array()
	j.rec.resize(np)
	j.rec_abs = PackedFloat32Array()
	j.rec_abs.resize(np)
	var mx := 0.0
	for i in np:
		var e := _erosion_abs(i)
		j.rec_abs[i] = e
		var er := maxf(e - rec_base[i], 0.0)
		j.rec[i] = er
		mx = maxf(mx, er)
	j.max_rec = mx
	return j


## Maintenance at 10 Hz (called by the combustion): scheduled breaks,
## remeshing in the background, collisions, pieces that crumble.
func maintain(now: float, time_scale: float) -> void:
	_now = now
	if _dead:
		return
	# rolling friction: charred, cracked and slightly flattened wood
	# at the contact does not roll away like a perfect cylinder (Jolt does not have it).
	# Not when the player is holding it (gravity off).
	if not sleeping and is_inside_tree():
		var rest := get_contact_count() > 0 and linear_velocity.length_squared() < 0.06 and gravity_scale > 0.5
		var ad := ROLL_DAMP if rest else 0.8
		if angular_damp != ad:
			angular_damp = ad
	if _job != null:
		# (after wait_for_task_completion the id is no longer valid: it is not requested again)
		if _job_joined or WorkerThreadPool.is_task_completed(_job_id):
			if not _job_joined:
				# the job is done: its place in the thread pool is freed right away,
				# even if the result waits its turn to be applied
				_job_joined = true
				WorkerThreadPool.wait_for_task_completion(_job_id)
				_jobs_running -= 1
			if _apply_tick != now:
				_apply_tick = now
				_apply_used = 0
			var cost := maxi(1, _job.pieces.size())
			if _apply_used > 0 and _apply_used + cost > APPLY_BUDGET and _apply_wait < 2:
				_apply_wait += 1
				return # on the next tick
			_apply_wait = 0
			_apply_used += cost
			_job_joined = false
			var j := _job
			_job = null
			_job_id = -1
			_apply_job(j)
		return
	if _dead or now - _last_check_t < 1.0:
		return
	_last_check_t = now
	if _should_crumble():
		_crumble_all()
		return
	# breaks: a segment almost entirely char no longer holds
	var want_split := false
	# only a segment with at least two whole segments on each side breaks (pieces
	# of ~8 cm and up): shorter pieces end up crumbled into the embers
	var left := PackedInt32Array()
	left.resize(ns)
	var cnt := 0
	for s in ns:
		left[s] = cnt
		if seg_area[s] > 0.0:
			cnt += 1
	for s in range(2, ns - 2):
		if seg_area[s] <= 0.0 or left[s] < 2 or cnt - left[s] - 1 < 2:
			continue
		var ch := 0.0
		var a := 0.0
		for k in NA:
			var i := s * NA + k
			ch += char_depth[i] * p_area[i]
			a += p_area[i]
		ch /= maxf(a, 1e-9)
		var strength := (seg_depth[s] - ch) / seg_depth0[s]
		if _break_at[s] < 0.0 and strength < 0.25:
			var delay := randf_range(5.0, 20.0) / maxf(time_scale, 0.25)
			if strength < 0.1:
				delay = 0.0
			_break_at[s] = now + delay
		if _break_at[s] >= 0.0 and now >= _break_at[s] and _cuts.is_empty():
			var xc := log_x0 + (s + 0.5) * log_length / ns + randf_range(-0.3, 0.3) * log_length / ns
			_cuts.append(xc)
			want_split = true
	# how much has the erosion changed since the last mesh?
	var dmax := 0.0
	var emax := 0.0
	for i in active:
		var e := _erosion_abs(i)
		dmax = maxf(dmax, absf(e - _e_meshed[i]))
		emax = maxf(emax, e - rec_base[i])
	var due := now - _last_mesh_t >= REMESH_MIN_DT
	if not due:
		return
	if not want_split and dmax < 0.45 * voxel:
		return
	# limited places (the bench uses the same pool): but whoever has waited a while goes
	# through anyway, otherwise the logs at the end of the list would never be remade
	if _jobs_running >= MAX_JOBS and _start_wait < 4:
		_start_wait += 1
		return
	_start_wait = 0
	var min_d0 := 1.0
	for s in ns:
		if seg_area[s] > 0.0:
			min_d0 = minf(min_d0, seg_depth0[s])
	var check := want_split or emax > 0.3 * min_d0
	var col_due := now - _last_col_t >= COL_MIN_DT
	_job = _make_job(check, col_due)
	_job_id = WorkerThreadPool.add_task(_job.run, false, "firewood remesh")
	_jobs_running += 1
	_last_mesh_t = now


func _apply_job(j: RemeshJob) -> void:
	if not is_inside_tree():
		return
	var xf := global_transform
	var tm := mean_temp()
	for cr in j.crumbs:
		var cp: Vector3 = cr.pos
		crumbled.emit(xf * (cp - frame_offset), float(cr.volume), tm)
	if j.pieces.is_empty():
		_crumble_all()
		return
	if j.pieces.size() == 1:
		var pc: Dictionary = j.pieces[0]
		if bool(pc.rebased):
			base_sdf = pc.field
			dims = pc.dims
			g0 = pc.g0
			rec_base = j.rec_abs.duplicate()
		_e_meshed = j.rec_abs.duplicate()
		_apply_piece_geometry(pc, false)
		if not _cuts.is_empty():
			# the cut separated nothing (it was already detached): forget it
			_cuts.clear()
			_break_at.fill(-1.0)
		if _should_crumble():
			_crumble_all()
			return
		var vch := absf(_volume - _col_volume) / maxf(_col_volume, 1e-9)
		if j.recenter and (vch > 0.05 or bool(pc.recentered) or _now - _last_col_t > 6.0):
			_update_collision(false)
		return
	# ---- break into several pieces ----
	var pieces: Array = []
	var parent := get_parent()
	var lv := linear_velocity
	var av := angular_velocity
	for pc in j.pieces:
		var piece = get_script().new()
		piece._init_piece_from(self, pc, j)
		parent.add_child(piece)
		var com_local: Vector3 = pc.offset - frame_offset
		var pxf := Transform3D(xf.basis, xf * com_local)
		piece.global_transform = pxf
		piece.linear_velocity = lv + av.cross(xf.basis * com_local)
		piece.angular_velocity = av
		piece._last_xf = Transform3D()
		piece.refresh_world(true)
		pieces.append(piece)
	_dead = true
	split.emit(pieces)
	queue_free()


## Piece that is now all char and glowing: it crumbles into embers on the bed.
func _should_crumble() -> bool:
	if _volume > 250.0e-6:
		return false
	if _volume < MIN_PIECE:
		return true
	var mv := _mean_volatiles()
	if mv > 0.2:
		return false
	var tm := mean_temp()
	return tm > 300.0 and (_volume < 80.0e-6 or (mv < 0.06 and _volume < 250.0e-6))


func _mean_volatiles() -> float:
	var s := 0.0
	var a := 0.0
	for i in active:
		s += volatiles[i] * p_area[i]
		a += p_area[i]
	return s / maxf(a, 1e-9)


func _crumble_all() -> void:
	if _dead:
		return
	_dead = true
	crumbled.emit(global_position, _volume, mean_temp())
	queue_free()


## New piece born from a break: state copied patch by patch (same
## coordinates as the original log), base shape = eroded field of the piece.
func _init_piece_from(src, pc: Dictionary, j: RemeshJob) -> void:
	params = src.params.duplicate()
	params["piece"] = true
	_sp = src._sp
	_rho = src._rho
	_mc = src._mc
	voxel = src.voxel
	ns = src.ns
	log_x0 = src.log_x0
	log_length = src.log_length
	log_radius = src.log_radius
	pith_yz = src.pith_yz
	base_sdf = pc.field
	dims = pc.dims
	g0 = pc.g0
	frame_offset = pc.offset
	for a in ["temp", "moisture", "volatiles", "char_depth", "ash", "flaming", "flame_int", "recess",
			"mflux", "tmax", "hrr_p", "w0", "cs0", "ign_off", "bark_fuel", "core_temp", "seg_xs0",
			"seg_depth0", "seg_E", "seg_flame", "seg_hrr"]:
		set(a, (src.get(a) as PackedFloat32Array).duplicate())
	rec_base = j.rec_abs.duplicate()
	_e_meshed = j.rec_abs.duplicate()
	var np := ns * NA
	for a in ["p_area", "nwx", "nwy", "nwz"]:
		var arr := PackedFloat32Array()
		arr.resize(np)
		set(a, arr)
	patch_pos.resize(np)
	patch_nrm.resize(np)
	wpos.resize(np)
	for a in ["seg_xs", "seg_depth", "seg_r", "seg_area", "seg_glow", "_break_at"]:
		var sarr := PackedFloat32Array()
		sarr.resize(ns)
		set(a, sarr)
	_break_at.fill(-1.0)
	seg_center.resize(ns)
	seg_fdir.resize(ns)
	seg_wc.resize(ns)
	_volume0 = src._volume0
	_shrink_hull = 0.96
	_after_piece_setup(pc, j)
	_recount_outputs()


## Outputs of the balance (flames, heat, embers) recounted on the patches the
## piece really has: a piece born from a break is already burning, it must not
## restart "off" until its first step (HRR drop and fake ignitions).
func _recount_outputs() -> void:
	var nfl := 0
	var h := 0.0
	var fa := 0.0
	var ga := 0.0
	var tmx := T_AMB
	for i in active:
		var area := p_area[i]
		if area <= 0.0:
			continue
		if flaming[i] > 0.5:
			nfl += 1
			fa += area
		h += hrr_p[i]
		var t := temp[i]
		tmx = maxf(tmx, t)
		if t > 480.0 and char_depth[i] + recess[i] > 0.0005:
			ga += minf((t - 480.0) / 300.0, 1.0) * area
	flaming_count = nfl
	hrr_w = h
	flame_area = fa
	glow_area = ga
	max_temp = tmx
	_cold_ticks = 0
	dormant = false


func _after_piece_setup(pc: Dictionary, j: RemeshJob) -> void:
	name = "Piece"
	add_to_group("firewood")
	collision_layer = 16
	collision_mask = 1 | 2 | 16
	contact_monitor = true
	max_contacts_reported = 4
	linear_damp = 0.05
	angular_damp = 0.8
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3.ZERO
	var pm := PhysicsMaterial.new()
	pm.friction = 0.75
	pm.bounce = 0.05
	physics_material_override = pm
	mesh_instance = MeshInstance3D.new()
	mesh_instance.name = "Mesh"
	add_child(mesh_instance)
	collision = CollisionShape3D.new()
	collision.name = "Shape"
	add_child(collision)
	_make_material()
	_apply_piece_geometry(pc, true)
	# the break face shows the already glowing core; the ash falls
	for xc in j.cuts:
		var s := clampi(int((xc - log_x0) / log_length * ns), 0, ns - 1)
		for ds in [-1, 0, 1]:
			var ss: int = s + ds
			if ss < 0 or ss >= ns:
				continue
			for k in NA:
				var i := ss * NA + k
				temp[i] = maxf(temp[i], core_temp[ss] + 60.0)
				ash[i] = 0.0
	for i in ash.size():
		ash[i] *= 0.4
	_update_collision(true)
	_shrink_hull = 1.0
	_write_state_tex()


# Applies mesh, patches and segment statistics of a background job result.
func _apply_piece_geometry(pc: Dictionary, first: bool) -> void:
	var new_off: Vector3 = pc.offset
	var delta := new_off - frame_offset
	if delta.length_squared() > 0.0 and not first and is_inside_tree():
		# the centre of mass has moved: I move the body's origin, not the drawing
		var xf := global_transform
		global_transform = Transform3D(xf.basis, xf * delta)
		_last_xf = Transform3D()
	frame_offset = new_off
	if material is ShaderMaterial:
		(material as ShaderMaterial).set_shader_parameter("frame_offset", frame_offset)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = pc.verts
	arrays[Mesh.ARRAY_NORMAL] = pc.normals
	arrays[Mesh.ARRAY_INDEX] = pc.indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh_instance.mesh = mesh
	_bbox = mesh.get_aabb()
	_hull_pts = pc.hull
	var pa: PackedFloat32Array = pc.patch_area
	var pp: PackedVector3Array = pc.patch_pos
	var pn: PackedVector3Array = pc.patch_nrm
	p_area = pa
	patch_pos = pp
	patch_nrm = pn
	var act := PackedInt32Array()
	for i in pa.size():
		if pa[i] > 0.0:
			act.append(i)
	active = act
	seg_xs = pc.seg_xs
	seg_depth = pc.seg_depth
	_volume = float(pc.volume)
	for s in ns:
		var a := 0.0
		var c := Vector3.ZERO
		for k in NA:
			var i := s * NA + k
			a += pa[i]
			c += pp[i] * pa[i]
		seg_area[s] = a
		seg_center[s] = c / a if a > 0.0 else Vector3(log_x0 + (s + 0.5) * log_length / ns, pith_yz.x, pith_yz.y) - frame_offset
		seg_r[s] = sqrt(maxf(seg_xs[s], 0.0) / PI)
	refresh_world(true)


var _hull_pts := PackedVector3Array()


func _update_collision(first: bool) -> void:
	var pts := _hull_pts
	if pts.size() < 4:
		return
	if _shrink_hull < 1.0:
		var sp := PackedVector3Array()
		sp.resize(pts.size())
		for i in pts.size():
			sp[i] = pts[i] * _shrink_hull
		pts = sp
	var shape := ConvexPolygonShape3D.new()
	shape.points = pts
	collision.shape = shape
	# mass: the char weighs ~a fifth of the wood
	var charf := 1.0 - _mean_volatiles()
	mass = maxf(_volume * _rho * (1.0 - 0.75 * charf), 0.004)
	_col_volume = _volume
	_last_col_t = _now
	if not first:
		sleeping = false
		for b in get_colliding_bodies():
			if b is RigidBody3D:
				(b as RigidBody3D).sleeping = false


func _exit_tree() -> void:
	if _job != null and _job_id >= 0:
		if not _job_joined:
			WorkerThreadPool.wait_for_task_completion(_job_id)
			_jobs_running -= 1
		_job_joined = false
		_job = null
		_job_id = -1


# =========================================================== background job

## Redoes the eroded field, the mesh, the patches; if requested looks for detached pieces.
## It touches nothing outside itself: it runs on WorkerThreadPool.
class RemeshJob extends RefCounted:
	var base: PackedFloat32Array
	var nx := 0
	var ny := 0
	var nz := 0
	var voxel := 0.006
	var g0 := Vector3.ZERO
	var ns := 8
	var na := 8
	var log_x0 := 0.0
	var log_len := 0.3
	var pith := Vector2.ZERO
	var cuts := PackedFloat32Array()
	var cut_seed := 0.0
	var check_split := false
	var min_piece := 20.0e-6
	var frame_offset := Vector3.ZERO
	var recenter := false
	var force_recenter := false
	var rec: PackedFloat32Array        # erosion to apply to the base (per patch)
	var rec_abs: PackedFloat32Array    # absolute erosion (to rebase the pieces)
	var max_rec := 0.0
	# results
	var pieces: Array = []
	var crumbs: Array = []

	@warning_ignore("integer_division")
	func run() -> void:
		var v := voxel
		var n := nx * ny * nz
		if max_rec <= 0.0 and cuts.is_empty() and not check_split:
			# no erosion: the base shape is fine as it is
			var pc0 := _mesh_piece(base, nx, ny, nz, g0, false)
			if not pc0.is_empty():
				pieces.append(pc0)
			return
		var field := PackedFloat32Array()
		field.resize(n)
		var n2 := ny * nz
		# angle around the pith of each column (y, z), to read the erosion
		var tq_i := PackedInt32Array()
		tq_i.resize(n2)
		var tq_f := PackedFloat32Array()
		tq_f.resize(n2)
		var tq_a := PackedFloat32Array()
		tq_a.resize(n2)
		for iz in nz:
			var z := g0.z + iz * v - pith.y
			for iy in ny:
				var y := g0.y + iy * v - pith.x
				var a := atan2(z, y)
				var ft := (a / TAU + 0.5) * na - 0.5
				var i0 := int(floor(ft))
				var j := iy + ny * iz
				tq_f[j] = ft - i0
				tq_i[j] = posmod(i0, na)
				tq_a[j] = a
		var sq_i := PackedInt32Array()
		sq_i.resize(nx)
		var sq_f := PackedFloat32Array()
		sq_f.resize(nx)
		for ix in nx:
			var sf := (g0.x + ix * v - log_x0) / log_len * ns - 0.5
			if sf <= 0.0:
				sq_i[ix] = 0
				sq_f[ix] = 0.0
			elif sf >= ns - 1:
				sq_i[ix] = ns - 2
				sq_f[ix] = 1.0
			else:
				sq_i[ix] = int(sf)
				sq_f[ix] = sf - int(sf)
		var band := 2.0 * v
		var deep := -(max_rec + 3.0 * v)
		var gap := 0.85 * v
		var ncut := cuts.size()
		for iz in nz:
			for iy in ny:
				var j := iy + ny * iz
				var t0 := tq_i[j]
				var t1 := (t0 + 1) % na
				var tf := tq_f[j]
				var row := nx * j
				var jag := 0.0
				if ncut > 0:
					var a := tq_a[j]
					jag = 0.006 * sin(a * 2.0 + cut_seed) + 0.003 * sin(a * 5.0 + cut_seed * 2.3)
				for ix in nx:
					var i := row + ix
					var b := base[i]
					if b > band:
						field[i] = b
						continue
					var e := max_rec
					if b > deep:
						var r0 := sq_i[ix] * na
						var r1 := r0 + na
						var sf := sq_f[ix]
						var ea := rec[r0 + t0] + (rec[r0 + t1] - rec[r0 + t0]) * tf
						var eb := rec[r1 + t0] + (rec[r1 + t1] - rec[r1 + t0]) * tf
						e = ea + (eb - ea) * sf
					var f := b + e
					if ncut > 0:
						var x := g0.x + ix * v
						for c in cuts:
							f = maxf(f, gap - absf(x - c - jag))
					field[i] = f

		if not check_split:
			pieces.append(_mesh_piece(field, nx, ny, nz, g0, false))
			if (pieces[0] as Dictionary).is_empty():
				pieces.clear()
			return

		# ---- connected components (6-connectivity) of the wood ----
		var labels := PackedInt32Array()
		labels.resize(n)
		labels.fill(-1)
		var stack := PackedInt32Array()
		stack.resize(n)
		var comps: Array = []
		var nxy := nx * ny
		var inv := 1.0 / v
		for start in n:
			if labels[start] != -1 or field[start] >= 0.0:
				continue
			var lab := comps.size()
			var sp := 0
			stack[sp] = start
			sp += 1
			labels[start] = lab
			var vol := 0.0
			var com := Vector3.ZERO
			var mn := Vector3i(nx, ny, nz)
			var mx := Vector3i(-1, -1, -1)
			while sp > 0:
				sp -= 1
				var i := stack[sp]
				var iz := i / nxy
				var rem := i - iz * nxy
				var iy := rem / nx
				var ix := rem - iy * nx
				var w := clampf(0.5 - field[i] * inv, 0.0, 1.0)
				vol += w
				com += Vector3(ix, iy, iz) * w
				mn = Vector3i(mini(mn.x, ix), mini(mn.y, iy), mini(mn.z, iz))
				mx = Vector3i(maxi(mx.x, ix), maxi(mx.y, iy), maxi(mx.z, iz))
				if ix > 0 and labels[i - 1] == -1 and field[i - 1] < 0.0:
					labels[i - 1] = lab
					stack[sp] = i - 1
					sp += 1
				if ix < nx - 1 and labels[i + 1] == -1 and field[i + 1] < 0.0:
					labels[i + 1] = lab
					stack[sp] = i + 1
					sp += 1
				if iy > 0 and labels[i - nx] == -1 and field[i - nx] < 0.0:
					labels[i - nx] = lab
					stack[sp] = i - nx
					sp += 1
				if iy < ny - 1 and labels[i + nx] == -1 and field[i + nx] < 0.0:
					labels[i + nx] = lab
					stack[sp] = i + nx
					sp += 1
				if iz > 0 and labels[i - nxy] == -1 and field[i - nxy] < 0.0:
					labels[i - nxy] = lab
					stack[sp] = i - nxy
					sp += 1
				if iz < nz - 1 and labels[i + nxy] == -1 and field[i + nxy] < 0.0:
					labels[i + nxy] = lab
					stack[sp] = i + nxy
					sp += 1
			comps.append({"vol": vol * v * v * v, "com": g0 + com / maxf(vol, 1e-9) * v, "mn": mn, "mx": mx})
		var big: Array[int] = []
		for c in comps.size():
			if float(comps[c].vol) >= min_piece:
				big.append(c)
			else:
				crumbs.append({"pos": comps[c].com, "volume": comps[c].vol})
		if comps.size() == 1:
			var pc := _mesh_piece(field, nx, ny, nz, g0, false)
			if not pc.is_empty():
				pieces.append(pc)
			return
		for c in big:
			var mn: Vector3i = comps[c].mn
			var mx: Vector3i = comps[c].mx
			var b0 := Vector3i(maxi(mn.x - 2, 0), maxi(mn.y - 2, 0), maxi(mn.z - 2, 0))
			var b1 := Vector3i(mini(mx.x + 2, nx - 1), mini(mx.y + 2, ny - 1), mini(mx.z + 2, nz - 1))
			var sx := b1.x - b0.x + 1
			var sy := b1.y - b0.y + 1
			var sz := b1.z - b0.z + 1
			var sub := PackedFloat32Array()
			sub.resize(sx * sy * sz)
			for z in sz:
				for y in sy:
					var srow := sx * (y + sy * z)
					var grow := (b0.x) + nx * ((y + b0.y) + ny * (z + b0.z))
					for x in sx:
						var gi := grow + x
						var f := field[gi]
						if f < 0.0 and labels[gi] != c:
							f = v
						sub[srow + x] = f
			var pc := _mesh_piece(sub, sx, sy, sz, g0 + Vector3(b0) * v, true)
			if not pc.is_empty():
				pieces.append(pc)

	# Mesh, patches, segment statistics and points for the convex hull.
	@warning_ignore("integer_division")
	func _mesh_piece(f: PackedFloat32Array, px: int, py: int, pz: int, pg0: Vector3, rebased: bool) -> Dictionary:
		var v := voxel
		var inv := 1.0 / v
		var seg_of := PackedInt32Array()
		seg_of.resize(px)
		var slabs := PackedInt32Array()
		slabs.resize(ns)
		for ix in px:
			var s := clampi(int((pg0.x + ix * v - log_x0) / log_len * ns), 0, ns - 1)
			seg_of[ix] = s
			slabs[s] += 1
		var seg_w := PackedFloat32Array()
		seg_w.resize(ns)
		var seg_d := PackedFloat32Array()
		seg_d.resize(ns)
		var vol := 0.0
		var cx := 0.0
		var cy := 0.0
		var cz := 0.0
		for iz in pz:
			for iy in py:
				var row := px * (iy + py * iz)
				for ix in px:
					var val := f[row + ix]
					if val >= 0.5 * v:
						continue
					var w := 0.5 - val * inv
					if w > 1.0:
						w = 1.0
					vol += w
					cx += ix * w
					cy += iy * w
					cz += iz * w
					var s := seg_of[ix]
					seg_w[s] += w
					if -val > seg_d[s]:
						seg_d[s] = -val
		if vol <= 0.0:
			return {}
		var com := pg0 + Vector3(cx, cy, cz) / vol * v
		var off := frame_offset
		var recentered := false
		if rebased or force_recenter or (recenter and com.distance_to(frame_offset) > 0.002):
			off = com
			recentered = true
		var mesh := SurfaceNets.build_chunk(f, px, py, pz, 0, 0, 0, maxi(px, maxi(py, pz)), v, pg0 - off)
		if mesh.is_empty():
			return {}
		var verts: PackedVector3Array = mesh[0]
		var nrms: PackedVector3Array = mesh[1]
		var idx: PackedInt32Array = mesh[2]
		var np := ns * na
		var pa := PackedFloat32Array()
		pa.resize(np)
		var pp := PackedVector3Array()
		pp.resize(np)
		var pn := PackedVector3Array()
		pn.resize(np)
		var inv_len := ns / log_len
		# patch of each vertex (a triangle goes with its first vertex)
		var vpatch := PackedInt32Array()
		vpatch.resize(verts.size())
		for vi in verts.size():
			var o := verts[vi] + off
			var s := clampi(int((o.x - log_x0) * inv_len), 0, ns - 1)
			var k := int((atan2(o.z - pith.y, o.y - pith.x) / TAU + 0.5) * na)
			if k >= na:
				k = 0
			vpatch[vi] = s * na + k
		for t in range(0, idx.size(), 3):
			var ia := idx[t]
			var a := verts[ia]
			var b := verts[idx[t + 1]]
			var c := verts[idx[t + 2]]
			var ar := (b - a).cross(c - a).length() * 0.5
			if ar <= 0.0:
				continue
			var cen := (a + b + c) / 3.0
			var pi := vpatch[ia]
			pa[pi] += ar
			pp[pi] += cen * ar
			pn[pi] += (nrms[idx[t]] + nrms[idx[t + 1]] + nrms[idx[t + 2]]) * ar
		for pi in np:
			if pa[pi] > 0.0:
				pp[pi] /= pa[pi]
				pn[pi] = pn[pi].normalized()
		# tiny patches (a few mm²): better to ignore them, they make no sensible physics
		for pi in np:
			if pa[pi] > 0.0 and pa[pi] < 2.0e-5:
				pa[pi] = 0.0
		var seg_xs := PackedFloat32Array()
		seg_xs.resize(ns)
		for s in ns:
			if slabs[s] > 0:
				seg_xs[s] = seg_w[s] * v * v / slabs[s]
		var hull := PackedVector3Array()
		var stride := maxi(1, verts.size() / 150)
		for i in range(0, verts.size(), stride):
			hull.append(verts[i])
		return {
			"verts": verts, "normals": nrms, "indices": idx, "offset": off, "recentered": recentered,
			"rebased": rebased, "field": f, "dims": Vector3i(px, py, pz), "g0": pg0,
			"volume": vol * v * v * v, "patch_area": pa, "patch_pos": pp, "patch_nrm": pn,
			"seg_xs": seg_xs, "seg_depth": seg_d, "hull": hull,
		}
