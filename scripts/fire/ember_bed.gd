extends Node3D
## Ember bed on the floor of the firebox: a grid of cells (14 × 8) with
## charcoal (volume), temperature and ash.
##
## It fills with the charcoal that falls from the logs and with the pieces that crumble.
## It holds heat for a long time, radiates upward (warms the underside of the logs
## and relights them if you put one on top), slowly consumes the charcoal
## (1-3% per minute at full ember, in "real" time) and covers itself with ash, which
## dims the glow until you move it (stir).
##
## Local frame: rectangle centred on the origin, x in [-sx/2, sx/2],
## z in [-sz/2, sz/2], bed surface at y = 0.
## The simulation advances only when the combustion calls step() (so it follows
## the time speed); the visual part updates by itself at ~4 Hz.

signal stirred(pos: Vector3)

const EMBER_SHADER := "res://shaders/fire/ember.gdshader"

const NX := 14
const NZ := 8
const T_AMB := 20.0
const SIG := 5.670e-8
const EPS := 0.9
const RHO_COAL := 250.0       # kg/m³ apparent density of the ember pile
const C_COAL := 1000.0        # J/kgK
const C_FLOOR := 400.0        # J/m²K: only the film of stone and ash in contact (the rest via H_FLOOR)
const H_FLOOR := 1.5          # W/m²K toward the stone (underneath there is insulating ash)
const H_TOP := 6.0            # W/m²K convection upward (the passing air is already hot)
const LAYER_FULL := 0.012     # m of charcoal to cover the whole cell
const Q_OX_AREA := 55000.0    # W/m² of full ember (air limited by the surface, draft from below)
const PILE := 0.6             # fraction of the radiation that really leaves the pile
const DHC_CHAR := 30.0e6
const OX_KEEP := 0.7          # part of the ember's heat that stays in the bed (the rest: CO burning above)
const ISO_LOSS := 2.2         # an isolated ember radiates from all sides: so it loses more than a pile
const HEAP_COV := 0.4         # average neighbourhood coverage above which the ember counts as a "pile"
const ASH_COAT := 0.0006      # m of burnt charcoal for a full film of ash
const VOL_CHUNK := 3.5e-6     # m³ per drawn ember piece
const MAX_PER_CELL := 6
## Draw layer of the embers: the low ember light (fire_fx) does not
## light them (it sits a few cm away and would bleach them; they shine with their own light).
const COAL_LAYER := 1 << 18

var size := Vector2(0.8, 0.4)
var coal := PackedFloat32Array()      # m³ per cell
var temp := PackedFloat32Array()      # °C
var ash := PackedFloat32Array()       # 0..1 film of ash on the ember
var ash_floor := PackedFloat32Array() # m³ of dead ash deposited
var heat_in := PackedFloat32Array()   # W per cell coming from above (this tick)
var shield := PackedFloat32Array()    # 0..1 how much it is covered by logs
var flux := PackedFloat32Array()      # W/m² upward (for the logs)
var hrr_w := 0.0                      # heat released by the ember (W)
var glow_cached := 0.0                # glow() of the last step
var t_env := T_AMB                    # temperature seen by the bed (firebox walls)

var _cell := Vector2(0.057, 0.05)
var _cell_area := 0.00285
var _inv := Transform3D()
var _vis_t := 0.0
var _mm: MultiMesh
var _mmi: MultiMeshInstance3D
var _ash_mi: MeshInstance3D
var _ash_img: Image
var _ash_tex: ImageTexture
var _ash_bytes := PackedByteArray()
var _dirty_vis := true
var _seed_tab := PackedFloat32Array()


func _ready() -> void:
	if coal.is_empty():
		setup(size)


## Rectangle of the bed (m) in the local frame.
func setup(size_xz: Vector2) -> void:
	size = size_xz
	_cell = Vector2(size.x / NX, size.y / NZ)
	_cell_area = _cell.x * _cell.y
	var n := NX * NZ
	for a in ["coal", "temp", "ash", "ash_floor", "heat_in", "shield", "flux"]:
		var arr := PackedFloat32Array()
		arr.resize(n)
		arr.fill(0.0)
		set(a, arr)
	temp.fill(T_AMB)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	_seed_tab.resize(n * MAX_PER_CELL * 4)
	for i in _seed_tab.size():
		_seed_tab[i] = rng.randf()
	_inv = global_transform.affine_inverse() if is_inside_tree() else transform.affine_inverse()
	_build_visual()
	# setup() called again (after _ready) with another size: the look adapts too
	if _ash_mi != null:
		(_ash_mi.mesh as PlaneMesh).size = size
		_mmi.custom_aabb = AABB(Vector3(-size.x * 0.5 - 0.05, -0.02, -size.y * 0.5 - 0.05), Vector3(size.x + 0.1, 0.12, size.y + 0.1))
	_dirty_vis = true


# ------------------------------------------------------------------ API

## Adds charcoal (m³) at the given temperature, near the point (world).
func add_coals(world_pos: Vector3, volume_m3: float, temp_c: float) -> void:
	if not (volume_m3 > 0.0) or not is_finite(volume_m3) or not is_finite(temp_c) or coal.is_empty():
		return
	var lp := _to_local(world_pos)
	var fx := lp.x / _cell.x + NX * 0.5 - 0.5
	var fz := lp.z / _cell.y + NZ * 0.5 - 0.5
	# outside the bed: rolls toward the nearest edge (the floor is slightly concave)
	fx = clampf(fx, 0.0, NX - 1.0)
	fz = clampf(fz, 0.0, NZ - 1.0)
	var x0 := int(fx)
	var z0 := int(fz)
	var tx := fx - x0
	var tz := fz - z0
	# the pile spreads over 2×2 cells (bilinear weights)
	for dz in 2:
		for dx in 2:
			var cx := mini(x0 + dx, NX - 1)
			var cz := mini(z0 + dz, NZ - 1)
			var w := (tx if dx == 1 else 1.0 - tx) * (tz if dz == 1 else 1.0 - tz)
			if w <= 0.0:
				continue
			var c := cx + cz * NX
			var v := volume_m3 * w
			var c_old := coal[c] * RHO_COAL * C_COAL + C_FLOOR * _cell_area
			var c_new := v * RHO_COAL * C_COAL
			temp[c] = (temp[c] * c_old + temp_c * c_new) / (c_old + c_new)
			coal[c] += v
			# new ember: the ash on top breaks up
			ash[c] *= 1.0 - minf(v / (_cell_area * LAYER_FULL), 1.0) * 0.6
	_dirty_vis = true


## Heat flux (kW/m²) toward a downward-facing surface at that point:
## radiation + hot gases, drops with height above the bed (0-15 cm).
func heat_flux_at(world_pos: Vector3) -> float:
	_inv = global_transform.affine_inverse() if is_inside_tree() else transform.affine_inverse()
	return sample(world_pos).x * 0.001


## (flux W/m², view factor 0..1) at that point.
func sample(world_pos: Vector3) -> Vector2:
	if coal.is_empty():
		return Vector2.ZERO
	var lp := _inv * world_pos
	var fx := lp.x / _cell.x + NX * 0.5 - 0.5
	var fz := lp.z / _cell.y + NZ * 0.5 - 0.5
	# outside the rectangle the bed is seen at a slant: drops quickly
	var out := 0.0
	if fx < 0.0:
		out += -fx * _cell.x
	elif fx > NX - 1.0:
		out += (fx - NX + 1.0) * _cell.x
	if fz < 0.0:
		out += -fz * _cell.y
	elif fz > NZ - 1.0:
		out += (fz - NZ + 1.0) * _cell.y
	fx = clampf(fx, 0.0, NX - 1.001)
	fz = clampf(fz, 0.0, NZ - 1.001)
	var x0 := int(fx)
	var z0 := int(fz)
	var tx := fx - x0
	var tz := fz - z0
	var i00 := x0 + z0 * NX
	var f := lerpf(lerpf(flux[i00], flux[i00 + 1], tx), lerpf(flux[i00 + NX], flux[i00 + NX + 1], tx), tz)
	var cv := lerpf(lerpf(_cov(i00), _cov(i00 + 1), tx), lerpf(_cov(i00 + NX), _cov(i00 + NX + 1), tx), tz)
	var h := maxf(lp.y, 0.0)
	var g := 0.95 / (1.0 + (h / 0.12) * (h / 0.12)) * exp(-out / 0.05)
	return Vector2(f * g, cv * g)


## Like sample() for many points in one call (the combustion uses it per segment).
func sample_many(points: PackedVector3Array) -> PackedVector2Array:
	_inv = global_transform.affine_inverse() if is_inside_tree() else transform.affine_inverse()
	var out := PackedVector2Array()
	out.resize(points.size())
	for i in points.size():
		out[i] = sample(points[i])
	return out


## add_heat + add_shield for all the segments of a log.
func add_log_inputs(points: PackedVector3Array, watts: PackedFloat32Array, radii: PackedFloat32Array) -> void:
	for i in points.size():
		var p := points[i]
		var c := _cell_at(p)
		if c < 0:
			continue
		heat_in[c] += watts[i]
		var ly := (_inv * p).y
		if ly < 0.3:
			var w := clampf(2.0 * radii[i] / _cell.y, 0.0, 1.0) * (1.0 - ly / 0.3)
			shield[c] = minf(shield[c] + w, 1.0)


## Overall glow 0..1 (for lights and audio).
func glow() -> float:
	var s := 0.0
	for c in coal.size():
		var cv := _cov(c)
		if cv <= 0.0:
			continue
		s += cv * clampf((temp[c] - 450.0) / 400.0, 0.0, 1.0) * (1.0 - 0.6 * ash[c])
	return clampf(s / (NX * NZ) * 2.5, 0.0, 1.0)


## Stir: the ash falls, air gets in, the ember revives.
func stir(world_pos: Vector3, radius: float) -> void:
	var lp := _to_local(world_pos)
	var hit := false
	for cz in NZ:
		for cx in NX:
			var c := cx + cz * NX
			var cc := Vector2((cx + 0.5 - NX * 0.5) * _cell.x, (cz + 0.5 - NZ * 0.5) * _cell.y)
			var d := cc.distance_to(Vector2(lp.x, lp.z))
			if d > radius:
				continue
			var w := 1.0 - d / maxf(radius, 1e-3)
			if coal[c] > 0.0:
				hit = true
				ash_floor[c] += ash[c] * w * _cell_area * 0.0004
				ash[c] *= 1.0 - 0.8 * w
				if temp[c] > 300.0:
					temp[c] += 40.0 * w
	# the ember spreads a bit toward the neighbouring cells (flattened piles)
	_smooth_coal(lp, radius)
	_dirty_vis = true
	if hit:
		stirred.emit(world_pos)


func grid_dims() -> Vector2i:
	return Vector2i(NX, NZ)


## Total charcoal (m³) and weighted mean temperature.
func total_coal() -> float:
	var s := 0.0
	for v in coal:
		s += v
	return s


func mean_temp() -> float:
	var s := 0.0
	var w := 0.0
	for c in coal.size():
		s += temp[c] * coal[c]
		w += coal[c]
	return s / w if w > 0.0 else T_AMB


func debug_text() -> String:
	return "embers %.0f cm³ T%.0f°C ash %.0f%% glow %.2f %.1f kW" % [
		total_coal() * 1e6, mean_temp(), _mean_ash() * 100.0, glow(), hrr_w * 0.001]


# ------------------------------------------------------------- simulation

## Zeroes the inputs from above (the combustion adds them back every tick).
func begin_inputs() -> void:
	heat_in.fill(0.0)
	shield.fill(0.0)
	_inv = global_transform.affine_inverse() if is_inside_tree() else transform.affine_inverse()


## Heat (W) arriving from above at that point (flames, glowing logs).
func add_heat(world_pos: Vector3, watts: float) -> void:
	var c := _cell_at(world_pos)
	if c >= 0:
		heat_in[c] += watts


## A log above the cell (radius r) holds back the bed's radiation.
func add_shield(world_pos: Vector3, r: float) -> void:
	var lp := _inv * world_pos
	if lp.y > 0.3:
		return
	var c := _cell_at(world_pos)
	if c < 0:
		return
	var w := clampf(2.0 * r / _cell.y, 0.0, 1.0) * clampf(1.0 - lp.y / 0.3, 0.0, 1.0)
	shield[c] = minf(shield[c] + w, 1.0)


## One step of the ember (dt in physical seconds). A single pass over the cells: the
## exchange between neighbouring cells uses the temperatures from before the step.
@warning_ignore("integer_division")
func step(dt: float) -> void:
	if coal.is_empty():
		return
	var tenv := t_env + 273.15
	var tenv4 := EPS * SIG * tenv * tenv * tenv * tenv
	var a := _cell_area
	var inv_full := 1.0 / (a * LAYER_FULL)
	var o_hrr := 0.0
	var o_glow := 0.0
	var n := NX * NZ
	var old := temp.duplicate()
	var cvs := PackedFloat32Array()
	cvs.resize(n)
	for c in n:
		var v := coal[c] * inv_full
		cvs[c] = v if v < 1.0 else 1.0
	var mix := minf(0.004 * dt, 0.4)
	var T := temp
	var CO := coal
	var AS := ash
	var HI := heat_in
	var SH := shield
	var FX := flux
	for c in n:
		var vol := CO[c]
		var t := old[c]
		var hin := HI[c]
		if vol < 1e-9 and hin <= 0.0 and t < T_AMB + 0.5:
			FX[c] = 0.0
			continue
		var cv := cvs[c]
		var sh := AS[c]
		var tk := t + 273.15
		# ember: air enters from the surface of the pile, so the heat goes with
		# the covered area (not with the volume); the ash smothers it a bit
		# neighbourhood: how much ember is around (the cell and the four neighbours)
		var cx := c % NX
		@warning_ignore("integer_division")
		var cz := c / NX
		var nbc := cv
		if cx > 0:
			nbc += cvs[c - 1]
		if cx < NX - 1:
			nbc += cvs[c + 1]
		if cz > 0:
			nbc += cvs[c - NX]
		if cz < NZ - 1:
			nbc += cvs[c + NX]
		var heap := nbc * 0.2 / HEAP_COV
		if heap > 1.0:
			heap = 1.0
		# the heat goes with the exposed ember area (a partly covered cell
		# burns in proportion, as it loses in proportion)
		var q_ox := 0.0
		if t > 350.0 and vol > 0.0:
			var x := (t - 350.0) * (1.0 / 400.0)
			if x > 1.0:
				x = 1.0
			q_ox = Q_OX_AREA * a * x * (1.0 - 0.5 * sh) * cv
		o_hrr += q_ox
		var tk2 := tk * tk
		var em := EPS * SIG * tk2 * tk2
		# the pile partly sees itself (cavity) and the ash crust insulates;
		# scattered pieces instead radiate from all sides and go out soon
		var keep := PILE * (1.0 - 0.6 * sh) * (1.0 - 0.25 * SH[c]) * lerpf(ISO_LOSS, 1.0, heap)
		var loss := a * (cv * ((em - tenv4) * keep + H_TOP * (t - T_AMB)) + H_FLOOR * (t - T_AMB))
		var dloss := a * (cv * (4.0 * em / tk * keep + H_TOP) + H_FLOOR)
		var cth := vol * RHO_COAL * C_COAL + C_FLOOR * a
		# the heat from above is absorbed by the ember (where there is none it goes into the stone);
		# above ~900 °C the embers under the flames no longer absorb
		var sat := (1050.0 - t) * (1.0 / 200.0)
		if sat < 0.0:
			sat = 0.0
		elif sat > 1.0:
			sat = 1.0
		var tn := t + (hin * cv * sat + q_ox * OX_KEEP - loss) * dt / (cth + dloss * dt)
		# a bit of heat passes from one cell to another (contact between pieces)
		if cv > 0.0 and mix > 0.0:
			var s := 0.0
			var w := 0.0
			if cx > 0:
				var k := minf(cv, cvs[c - 1])
				s += k * old[c - 1]
				w += k
			if cx < NX - 1:
				var k := minf(cv, cvs[c + 1])
				s += k * old[c + 1]
				w += k
			if cz > 0:
				var k := minf(cv, cvs[c - NX])
				s += k * old[c - NX]
				w += k
			if cz < NZ - 1:
				var k := minf(cv, cvs[c + NX])
				s += k * old[c + NX]
				w += k
			if w > 0.0:
				tn += (s / w - t) * mix * minf(w, 1.0)
		if not is_finite(tn):
			tn = T_AMB
		tn = clampf(tn, T_AMB - 2.0, 1400.0)
		T[c] = tn
		var dv := minf(q_ox / (RHO_COAL * DHC_CHAR) * dt, vol)
		var nv := vol - dv
		if nv < 2e-8:
			nv = 0.0
		CO[c] = nv
		# ash forms by burning and partly slips away between the pieces
		# (the draft under the burning logs carries away the fine ash: under the
		# live fire the embers stay uncovered, the crust belongs to embers left alone)
		var draft := hin / (a * 20000.0)
		if draft > 1.0:
			draft = 1.0
		AS[c] = clampf(sh + dv / (a * ASH_COAT) * (1.0 - sh) - sh * minf((0.002 + 0.02 * draft) * dt, 0.6), 0.0, 1.0)
		ash_floor[c] += dv * 0.08
		# upward flux for the logs
		if cv > 0.0:
			var tk3 := tn + 273.15
			tk3 *= tk3
			var e := (EPS * SIG * tk3 * tk3 - tenv4) * (1.0 - 0.5 * AS[c])
			var f := cv * (e + 0.5 * H_TOP * (tn - T_AMB))
			FX[c] = f if f > 0.0 else 0.0
			if tn > 450.0:
				var g := (tn - 450.0) * (1.0 / 400.0)
				o_glow += cv * (g if g < 1.0 else 1.0) * (1.0 - 0.6 * AS[c])
		else:
			FX[c] = 0.0
	hrr_w = o_hrr
	glow_cached = clampf(o_glow / n * 2.5, 0.0, 1.0)
	_dirty_vis = true


func _cov(c: int) -> float:
	return minf(coal[c] / (_cell_area * LAYER_FULL), 1.0)


func _mean_ash() -> float:
	var s := 0.0
	var w := 0.0
	for c in coal.size():
		s += ash[c] * coal[c]
		w += coal[c]
	return s / w if w > 0.0 else 0.0


func _to_local(world_pos: Vector3) -> Vector3:
	if is_inside_tree():
		return global_transform.affine_inverse() * world_pos
	return transform.affine_inverse() * world_pos


func _cell_at(world_pos: Vector3) -> int:
	var lp := _inv * world_pos
	var cx := int(floor(lp.x / _cell.x + NX * 0.5))
	var cz := int(floor(lp.z / _cell.y + NZ * 0.5))
	if cx < 0 or cx >= NX or cz < 0 or cz >= NZ:
		return -1
	return cx + cz * NX


func _smooth_coal(lp: Vector3, radius: float) -> void:
	var nc := coal.duplicate()
	for cz in NZ:
		for cx in NX:
			var c := cx + cz * NX
			var cc := Vector2((cx + 0.5 - NX * 0.5) * _cell.x, (cz + 0.5 - NZ * 0.5) * _cell.y)
			if cc.distance_to(Vector2(lp.x, lp.z)) > radius:
				continue
			var give := coal[c] * 0.25
			var nbs: Array[int] = []
			if cx > 0:
				nbs.append(c - 1)
			if cx < NX - 1:
				nbs.append(c + 1)
			if cz > 0:
				nbs.append(c - NX)
			if cz < NZ - 1:
				nbs.append(c + NX)
			if nbs.is_empty():
				continue
			nc[c] -= give
			for nb in nbs:
				nc[nb] += give / nbs.size()
	coal = nc


# ------------------------------------------------------------------ look

func _process(delta: float) -> void:
	_vis_t += delta
	if _vis_t < 0.25 or not _dirty_vis:
		return
	_vis_t = 0.0
	_dirty_vis = false
	_update_visual()


func _build_visual() -> void:
	if _mmi != null:
		return
	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.use_custom_data = true
	_mm.mesh = _coal_mesh()
	_mm.instance_count = NX * NZ * MAX_PER_CELL
	_mm.visible_instance_count = 0
	_mmi = MultiMeshInstance3D.new()
	_mmi.name = "Coals"
	_mmi.multimesh = _mm
	_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mmi.layers = COAL_LAYER
	if ResourceLoader.exists(EMBER_SHADER):
		var m := ShaderMaterial.new()
		m.shader = load(EMBER_SHADER)
		_mmi.material_override = m
	else:
		var m2 := ShaderMaterial.new()
		var sh := Shader.new()
		sh.code = FALLBACK_COAL_SHADER
		m2.shader = sh
		_mmi.material_override = m2
	add_child(_mmi)
	_mmi.custom_aabb = AABB(Vector3(-size.x * 0.5 - 0.05, -0.02, -size.y * 0.5 - 0.05), Vector3(size.x + 0.1, 0.12, size.y + 0.1))
	# film of ash: a thin plane with the ash per cell in a texture
	_ash_bytes.resize(NX * NZ * 4)
	_ash_img = Image.create_empty(NX, NZ, false, Image.FORMAT_RGBA8)
	_ash_tex = ImageTexture.create_from_image(_ash_img)
	var pm := PlaneMesh.new()
	pm.size = size
	pm.subdivide_width = 13
	pm.subdivide_depth = 7
	_ash_mi = MeshInstance3D.new()
	_ash_mi.name = "Ash"
	_ash_mi.mesh = pm
	_ash_mi.position.y = 0.002
	_ash_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var am := ShaderMaterial.new()
	var ash_sh := Shader.new()
	ash_sh.code = ASH_SHADER
	am.shader = ash_sh
	am.set_shader_parameter("ash_tex", _ash_tex)
	_ash_mi.material_override = am
	add_child(_ash_mi)


@warning_ignore("integer_division")
func _update_visual() -> void:
	if _mm == null:
		return
	var buf := PackedFloat32Array()
	buf.resize(NX * NZ * MAX_PER_CELL * 16)
	var count := 0
	for cz in NZ:
		for cx in NX:
			var c := cx + cz * NX
			var vol := coal[c]
			if vol <= 0.0:
				continue
			var k_n := mini(MAX_PER_CELL, int(ceil(vol / VOL_CHUNK)))
			var per := vol / k_n
			var sc := clampf(pow(per / VOL_CHUNK, 1.0 / 3.0), 0.35, 1.3)
			var heat := clampf((temp[c] - 380.0) / 570.0, 0.0, 1.0)
			for k in k_n:
				var sb := (c * MAX_PER_CELL + k) * 4
				var r0 := _seed_tab[sb]
				var r1 := _seed_tab[sb + 1]
				var r2 := _seed_tab[sb + 2]
				var r3 := _seed_tab[sb + 3]
				var px := (cx + r0 - NX * 0.5) * _cell.x
				var pz := (cz + r1 - NZ * 0.5) * _cell.y
				var s := 0.016 * sc * (0.75 + 0.5 * r2)
				var b := Basis(Vector3(r1 - 0.5, 1.0, r2 - 0.5).normalized(), r3 * TAU)
				b = b.scaled(Vector3(s * 1.3, s * 0.75, s))
				var py := s * 0.3 + 0.004 * (k / 2)
				var o := count * 16
				buf[o] = b.x.x
				buf[o + 1] = b.y.x
				buf[o + 2] = b.z.x
				buf[o + 3] = px
				buf[o + 4] = b.x.y
				buf[o + 5] = b.y.y
				buf[o + 6] = b.z.y
				buf[o + 7] = py
				buf[o + 8] = b.x.z
				buf[o + 9] = b.y.z
				buf[o + 10] = b.z.z
				buf[o + 11] = pz
				# slightly different heat per piece: embers are not all alike
				buf[o + 12] = clampf(heat * (0.8 + 0.4 * r0), 0.0, 1.0)
				buf[o + 13] = ash[c]
				buf[o + 14] = r3
				buf[o + 15] = 0.0
				count += 1
	_mm.buffer = buf
	_mm.visible_instance_count = count
	for c in NX * NZ:
		var o := c * 4
		var af := clampf(ash_floor[c] / (_cell_area * 0.002), 0.0, 1.0)
		var ac := clampf(ash[c] * _cov(c), 0.0, 1.0)
		_ash_bytes[o] = int(maxf(af, ac * 0.5) * 255.0)
		_ash_bytes[o + 1] = int(clampf((temp[c] - 450.0) / 450.0, 0.0, 1.0) * _cov(c) * 255.0)
		_ash_bytes[o + 2] = int(_cov(c) * 255.0)
		_ash_bytes[o + 3] = 255
	_ash_img.set_data(NX, NZ, false, Image.FORMAT_RGBA8, _ash_bytes)
	_ash_tex.update(_ash_img)


# Ember piece: a low deformed sphere, angular.
func _coal_mesh() -> ArrayMesh:
	var sm := SphereMesh.new()
	sm.radius = 0.5
	sm.height = 1.0
	sm.radial_segments = 7
	sm.rings = 4
	var arr := sm.get_mesh_arrays()
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	for i in verts.size():
		var p := verts[i]
		# same displacement for vertices at the same position (seams)
		var h := fposmod(sin(p.x * 127.1 + p.y * 311.7 + p.z * 74.7) * 43758.5453, 1.0)
		verts[i] = p * (0.78 + 0.4 * h)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	for k in idx.size():
		st.add_vertex(verts[idx[k]])
	st.generate_normals()
	return st.commit()


const FALLBACK_COAL_SHADER := """
shader_type spatial;
varying vec3 v_custom;
void vertex() { v_custom = INSTANCE_CUSTOM.rgb; }
void fragment() {
	float heat = v_custom.r;
	float a = v_custom.g;
	ALBEDO = mix(vec3(0.03), vec3(0.55, 0.53, 0.5), a * 0.8);
	ROUGHNESS = 0.9;
	vec3 hot = mix(vec3(0.9, 0.12, 0.02), vec3(1.0, 0.55, 0.15), heat);
	EMISSION = hot * heat * heat * 4.0 * (1.0 - 0.7 * a);
}
"""

const ASH_SHADER := """
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled;
uniform sampler2D ash_tex : filter_linear, repeat_disable;
float h(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float n(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h(i), h(i + vec2(1, 0)), f.x), mix(h(i + vec2(0, 1)), h(i + vec2(1, 1)), f.x), f.y);
}
void fragment() {
	vec4 s = texture(ash_tex, UV);
	float noise = n(UV * vec2(90.0, 50.0)) * 0.6 + n(UV * vec2(300.0, 170.0)) * 0.4;
	float cover = smoothstep(0.05, 0.9, s.r + (noise - 0.5) * 0.5);
	ALBEDO = mix(vec3(0.42, 0.41, 0.39), vec3(0.72, 0.71, 0.68), noise);
	ROUGHNESS = 1.0;
	// a bit of ember shows through between the ash flakes
	EMISSION = vec3(1.0, 0.3, 0.06) * s.g * (1.0 - cover) * 0.6 * noise;
	ALPHA = clamp(cover * 0.9 + s.g * 0.15 * (1.0 - cover), 0.0, 1.0);
}
"""
