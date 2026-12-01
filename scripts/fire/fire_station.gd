extends Node
## Postazione del camino (modalità FUOCO): si maneggiano i ciocchi.
## - Cursore visibile; passandoci sopra un ciocco (o la sacca) si illumina e
##   compare un'etichetta.
## - Clic sulla sacca: esce un ciocco e resta in mano (Maiusc: un legnetto).
## - Clic e trascina un ciocco: lo si prende nel punto toccato (se brucia, con
##   le molle). Clic breve: resta in mano finché non si clicca di nuovo.
## - Il ciocco in mano NON viene teletrasportato: lo si guida con la velocità
##   (controllo proporzionale, gravità spenta), quindi urta e spinge gli altri.
##   Sta sospeso 4 cm sopra il punto dove atterrerebbe: quel punto si trova
##   facendo "cadere" la sua forma di collisione dall'alto (shape cast), e un
##   alone scuro (decal) lo segna sotto.
## - Al rilascio scende piano fino al contatto, poi torna la gravità con
##   velocità quasi nulla: si assesta da solo sugli altri (può rotolare).
## - Rotella = gira di 15°, Maiusc+rotella = inclina, Q/E = gira continuo,
##   R = di nuovo orizzontale di traverso alla bocca. Destro = lascia (o
##   rimetti nella sacca se è vicina), Spazio = lancio leggero.
## - Alt+clic / rotella premuta: attizzatoio (spinta nel punto; sulle braci le
##   smuove). F accende, 1-4 velocità del tempo, H aiuti.

const HearthBuilder := preload("res://scripts/fire/hearth_builder.gd")

enum Hold { NONE, CARRY, SETDOWN }

const RAY_LEN := 4.0
const MASK_BODIES := 1 | 16
const MASK_SOLID := 1 | 2 | 16
const HOVER_CLEAR := 0.04
const K_LIN := 14.0          # 1/s: guadagno di posizione
const V_MAX := 2.2           # m/s
const V_MAX_BOX := 1.2       # m/s dentro il focolare (sbarre e alari sottili)
const PILE_SPEED := 0.35     # m/s del bersaglio mentre il ciocco tocca altra legna
const GRAB_STILL_PX := 8.0   # px: finché il cursore non si muove, il ciocco preso resta dov'è
const GRAB_STILL_T := 0.6    # s: ...o finché non passa questo tempo
const CCD_AFTER := 1.5       # s di collisione continua dopo il rilascio (lancio, caduta)
const K_ROT := 11.0
const W_MAX := 9.0           # rad/s
const TARGET_RATE := 22.0    # 1/s: morbidezza del bersaglio
const SETDOWN_TIME := 0.3
const CLICK_TIME := 0.22
const YAW_STEP := deg_to_rad(15.0)
const QE_SPEED := deg_to_rad(110.0)
const MAX_TILT := deg_to_rad(80.0)
const HELD_LAYER := 1 << 19
const START_HEIGHTS: Array[float] = [0.84, 0.7, 0.58, 0.47, 0.38, 0.3, 0.24]

var fp: Node3D
var cam: Camera3D
var active := false
var hints_visible := true
## costo medio di un passo di presa (µs), per le misure
var carry_us := 0.0

# vista
var _base_xf := Transform3D.IDENTITY
var _look := Vector2.ZERO
var _look_s := Vector2.ZERO
var _zoom := 0.0
var _zoom_target := 0.0
var _rdrag := false

# puntatore (dagli eventi, così anche gli eventi sintetici dei test valgono)
var _pointer := Vector2.ZERO
var _pointer_valid := false

# sotto il cursore
var _hover_log: RigidBody3D
var _hover_bag := false
var _hover_point := Vector3.ZERO

# presa
var _held: RigidBody3D
var _hold := Hold.NONE
var _grab_local := Vector3.ZERO
var _tgt_basis := Basis.IDENTITY
var _tgt_com := Vector3.ZERO
var _land_com := Vector3.ZERO
var _land_ok := false
var _land_age := 0.0
var _land_pt := Vector3.ZERO
var _land_basis := Basis.IDENTITY
var _q := PhysicsShapeQueryParameters3D.new()
var _drag_point := Vector3.ZERO
var _bias := Vector3.ZERO     # scarto orizzontale al momento della presa
var _bias_init := false
var _press_ms := 0
var _sticky := false
var _sd_t := 0.0
var _sd_from := Vector3.ZERO
var _sd_to := Vector3.ZERO
var _saved := {}
var _layers := {}
var _layer_t := 0.0
var _hot := false
var _pending_exc: Array[RigidBody3D] = []
var _grab_still := false      # appena preso: il bersaglio resta fermo (niente salto sopra la catasta)
var _grab_t := 0.0
var _grab_px := Vector2.ZERO
var _ccd := {}                # corpo -> s rimasti di collisione continua dopo il rilascio
var _half_x := 0.1            # mezzo ingombro del ciocco in mano lungo x del camino

# nodi
var _marker: Decal
var _tongs: Node3D
var _poker: Node3D
var _poke_t := 1.0
var _poke_point := Vector3.ZERO
var _poke_dir := Vector3.FORWARD
var _ui: CanvasLayer
var _tip: PanelContainer
var _tip_label: Label
var _overlay: ShaderMaterial
var _iron: StandardMaterial3D
var _shape_pts := {}


func setup(fireplace: Node3D) -> void:
	fp = fireplace
	_iron = StandardMaterial3D.new()
	_iron.albedo_color = Color(0.06, 0.055, 0.05)
	_iron.metallic = 0.65
	_iron.roughness = 0.5
	_make_marker()
	_make_tongs()
	_make_poker()
	_make_ui()
	var sh := Shader.new()
	sh.code = OVERLAY_CODE
	_overlay = ShaderMaterial.new()
	_overlay.shader = sh


# --- ingresso / uscita -------------------------------------------------------

func enter(camera: Camera3D) -> void:
	cam = camera
	active = true
	_base_xf = fp.get_view_transform()
	_look = Vector2.ZERO
	_look_s = Vector2.ZERO
	_zoom = 0.0
	_zoom_target = 0.0
	_rdrag = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var vp := fp.get_viewport()
	_pointer = vp.get_mouse_position()
	_pointer_valid = true
	_ui.visible = true


func exit() -> void:
	if _held:
		# chi esce con un ciocco in mano lo posa dov'è
		if _hold == Hold.CARRY and _land_ok:
			_held.global_position = _land_com + Vector3(0, 0.003, 0)
		_finish_hold("drop")
	_set_hover(null, false)
	active = false
	_rdrag = false
	_ui.visible = false
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)


func held_log() -> RigidBody3D:
	return _held


func get_camera() -> Camera3D:
	return cam


# --- input ---------------------------------------------------------------------

func handle_input(event: InputEvent) -> bool:
	if not active:
		return false
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		_pointer = mm.position
		_pointer_valid = true
		if _held and _hold == Hold.CARRY:
			# muovendo il mouse lo scarto iniziale si riassorbe: poi il ciocco va
			# esattamente dove si indica (a mouse fermo non scivola)
			_bias *= exp(-mm.relative.length() / 70.0)
		if _rdrag:
			_look.x = clampf(_look.x - mm.relative.x * 0.0022, -0.45, 0.45)
			_look.y = clampf(_look.y - mm.relative.y * 0.0022, -0.3, 0.25)
		return true
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		_pointer = mb.position
		_pointer_valid = true
		match mb.button_index:
			MOUSE_BUTTON_LEFT:
				if mb.pressed:
					if mb.alt_pressed:
						_poke_at_pointer()
					else:
						_left_press(mb.shift_pressed)
				else:
					_left_release()
				return true
			MOUSE_BUTTON_MIDDLE:
				if mb.pressed:
					_poke_at_pointer()
				return true
			MOUSE_BUTTON_RIGHT:
				if mb.pressed:
					if _held and _hold == Hold.CARRY:
						_right_click_held()
					else:
						_rdrag = true
				else:
					_rdrag = false
				return true
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				if mb.pressed:
					var d := 1.0 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0
					if mb.factor > 0.0:
						d *= clampf(mb.factor, 0.2, 3.0)
					if _held and _hold == Hold.CARRY:
						if mb.shift_pressed:
							rotate_held(0.0, d * YAW_STEP)
						else:
							rotate_held(d * YAW_STEP, 0.0)
					else:
						_zoom_target = clampf(_zoom_target + d * 0.07, -0.15, 0.45)
				return true
			MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT:
				# alcuni sistemi trasformano Maiusc+rotella in rotella orizzontale
				if mb.pressed and _held and _hold == Hold.CARRY:
					var dh := 1.0 if mb.button_index == MOUSE_BUTTON_WHEEL_LEFT else -1.0
					rotate_held(0.0, dh * YAW_STEP)
				return true
		return false
	if event is InputEventKey:
		var k := event as InputEventKey
		if not k.pressed or k.echo:
			return k.keycode in [KEY_Q, KEY_E, KEY_R, KEY_SPACE, KEY_F, KEY_H, KEY_1, KEY_2, KEY_3, KEY_4]
		match k.keycode:
			KEY_R:
				if _held:
					reset_held_orientation()
				else:
					_look = Vector2.ZERO
					_zoom_target = 0.0
				return true
			KEY_SPACE:
				if _held and _hold == Hold.CARRY:
					_finish_hold("throw")
				return true
			KEY_F:
				fp.ignite()
				return true
			KEY_1, KEY_2, KEY_3, KEY_4:
				fp.set_time_index(k.keycode - KEY_1)
				return true
			KEY_H:
				hints_visible = not hints_visible
				return true
			KEY_Q, KEY_E:
				return true # gestiti a polling (rotazione continua)
	return false


func _left_press(shift: bool) -> void:
	if _held:
		# presa "appiccicosa": questo clic posa il ciocco
		if _hold == Hold.CARRY:
			_begin_setdown()
		return
	_update_hover()
	if _hover_bag:
		var b: RigidBody3D = fp.take_log_from_bag("legnetto" if shift else "")
		begin_hold(b, b.global_position, true)
		_sticky = true
		return
	if _hover_log:
		begin_hold(_hover_log, _hover_point, false)
		_press_ms = Time.get_ticks_msec()
		_sticky = false


func _left_release() -> void:
	if _held == null or _hold != Hold.CARRY or _sticky:
		return
	if Time.get_ticks_msec() - _press_ms < CLICK_TIME * 1000.0:
		_sticky = true # clic breve: il ciocco resta in mano
	else:
		_begin_setdown()


func _right_click_held() -> void:
	var g := _held.global_transform * _grab_local
	if fp.bag.is_near(g, 0.5):
		var b := _held
		cancel_hold()
		fp.return_log_to_bag(b)
	else:
		_finish_hold("drop")


# --- presa ---------------------------------------------------------------------

## Prende un ciocco nel punto grab_world (mondo). from_bag: appena uscito dalla
## sacca, si gira di traverso alla bocca mentre arriva al cursore.
func begin_hold(b: RigidBody3D, grab_world: Vector3, from_bag := false) -> void:
	if _held:
		_finish_hold("drop")
	_set_hover(null, false)
	_held = b
	_hold = Hold.CARRY
	_sticky = false
	_grab_local = b.global_transform.affine_inverse() * grab_world
	_tgt_basis = b.global_basis.orthonormalized()
	_tgt_com = b.global_position
	_drag_point = grab_world
	_bias = Vector3.ZERO
	_bias_init = not from_bag
	_land_ok = false
	# preso nella catasta: l'atterraggio "dall'alto" starebbe sopra la catasta e il
	# bersaglio salterebbe attraverso i ciocchi appoggiati sopra. Resta fermo
	# finché il cursore non si muove davvero (o passa un attimo).
	_grab_still = not from_bag
	_grab_t = 0.0
	_grab_px = _pointer
	_saved = {"gravity": b.gravity_scale, "can_sleep": b.can_sleep, "freeze": b.freeze}
	b.freeze = false
	# in mano va veloce tra sbarre e alari di 1.5-3 cm: collisione continua
	b.continuous_cd = true
	_ccd.erase(b)
	b.gravity_scale = 0.0
	b.can_sleep = false
	b.sleeping = false
	if from_bag:
		b.add_collision_exception_with(fp.bag.body)
		_pending_exc.erase(b)
		_grab_local = Vector3.ZERO
		_tgt_basis = stable_basis(b, _across_basis())
	if b.has_method("knock_ash"):
		b.call("knock_ash") # muovendolo la cenere cade e si scopre la brace
	_hot = fp.is_hot(b)
	_set_layers(b, true)
	_set_log_highlight(b, true)
	if b.has_method("set_held"):
		b.call("set_held", true)
	fp.sfx.play("griglia_tocco" if _hot else "ciocco_urto", -22.0, 0.2)


## Lascia il ciocco senza toccarne la velocità (test, ciocco rimosso...).
func cancel_hold() -> void:
	if _held == null:
		return
	var b := _held
	_restore(b)
	_held = null
	_hold = Hold.NONE
	_marker.visible = false
	_tongs.visible = false


func _restore(b: RigidBody3D) -> void:
	if not is_instance_valid(b):
		return
	# la collisione continua resta per il volo (lancio, caduta) e poi si spegne
	_ccd[b] = CCD_AFTER
	b.gravity_scale = float(_saved.get("gravity", 1.0))
	b.can_sleep = bool(_saved.get("can_sleep", true))
	_set_layers(b, false)
	if b.has_method("set_held"):
		b.call("set_held", false)
	if b != _hover_log:
		_set_log_highlight(b, false)
	if b.get_collision_exceptions().size() > 0 and not _pending_exc.has(b):
		_pending_exc.append(b)


## mode: "gentle" (dopo la discesa), "drop" (lascia cadere), "throw".
func _finish_hold(mode: String) -> void:
	var b := _held
	if b == null:
		return
	_restore(b)
	_held = null
	_hold = Hold.NONE
	_marker.visible = false
	_tongs.visible = false
	if not is_instance_valid(b):
		return
	match mode:
		"gentle":
			b.linear_velocity = b.linear_velocity * 0.12 + Vector3(0, -0.02, 0)
			b.angular_velocity *= 0.1
		"drop":
			b.linear_velocity *= 0.3
			b.angular_velocity *= 0.3
		"throw":
			var f := -cam.global_basis.z if cam else Vector3.FORWARD
			f.y = 0.0
			f = f.normalized()
			b.linear_velocity = f * 1.3 + Vector3(0, 1.1, 0)
			b.angular_velocity = b.global_basis.y * randf_range(-3.0, 3.0)
			fp.sfx.play("sacco_fruscio", -24.0, 0.2)
	b.sleeping = false


func _begin_setdown() -> void:
	if not _land_ok:
		_finish_hold("drop")
		return
	_hold = Hold.SETDOWN
	_sd_t = 0.0
	_sd_from = _tgt_com
	_sd_to = _land_com + Vector3(0, 0.002, 0)


func rotate_held(yaw: float, pitch: float) -> void:
	if _held == null:
		return
	if yaw != 0.0:
		_tgt_basis = (Basis(Vector3.UP, yaw) * _tgt_basis).orthonormalized()
	if pitch != 0.0:
		var ax := _tgt_basis.x
		var flat := Vector3(ax.x, 0.0, ax.z)
		if flat.length() < 0.05:
			flat = cam.global_basis.x if cam else Vector3.RIGHT
			flat.y = 0.0
		var axis := Vector3.UP.cross(flat.normalized()).normalized()
		var nb := (Basis(axis, pitch) * _tgt_basis).orthonormalized()
		if asin(clampf(absf(nb.x.normalized().y), 0.0, 1.0)) <= MAX_TILT:
			_tgt_basis = nb


## R: di nuovo orizzontale e di traverso alla bocca (senza girarlo di 180°).
func reset_held_orientation() -> void:
	if _held == null:
		return
	var across := _across_basis().x
	if _tgt_basis.x.dot(across) < 0.0:
		across = -across
	var y := _tgt_basis.y
	y = y - across * y.dot(across)
	if y.length() < 0.2 or y.normalized().y < 0.0:
		y = Vector3.UP
	y = y.normalized()
	_tgt_basis = Basis(across, y, across.cross(y)).orthonormalized()


func _across_basis() -> Basis:
	var x := fp.global_basis.x.normalized()
	x.y = 0.0
	x = x.normalized()
	return Basis(x, Vector3.UP, x.cross(Vector3.UP))


## Tra le rotazioni attorno all'asse lungo, quella più stabile (baricentro più
## basso): un mezzo ciocco esce dalla sacca con la faccia piatta in giù.
func stable_basis(b: RigidBody3D, base: Basis) -> Basis:
	var pts := _body_points(b)
	if pts.is_empty():
		return base
	var best := base
	var best_h := INF
	for k in 16:
		var cand := base * Basis(Vector3.RIGHT, TAU * k / 16.0)
		var low := INF
		for p in pts:
			low = minf(low, (cand * p).y)
		var h := -low
		if h < best_h - 0.0005:
			best_h = h
			best = cand
	return best


# --- ciclo -----------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	_check_exceptions()
	_update_ccd(delta)
	if _held:
		if not is_instance_valid(_held) or _held.is_queued_for_deletion():
			_held = null
			_hold = Hold.NONE
			_marker.visible = false
			_tongs.visible = false
			return
		if active:
			var spin := 0.0
			if Input.is_key_pressed(KEY_Q):
				spin -= 1.0
			if Input.is_key_pressed(KEY_E):
				spin += 1.0
			if spin != 0.0 and _hold == Hold.CARRY:
				rotate_held(spin * QE_SPEED * delta, 0.0)
		match _hold:
			Hold.CARRY:
				_carry(delta)
			Hold.SETDOWN:
				_setdown(delta)
	elif active and _pointer_valid and cam:
		_update_hover()


func _update_ccd(delta: float) -> void:
	if _ccd.is_empty():
		return
	for b in _ccd.keys():
		if not is_instance_valid(b):
			_ccd.erase(b)
			continue
		var rb := b as RigidBody3D
		var left: float = float(_ccd[b]) - delta
		if rb == _held:
			_ccd.erase(b)
		elif left <= 0.0 or rb.sleeping:
			rb.continuous_cd = false
			_ccd.erase(b)
		else:
			_ccd[b] = left


func _carry(delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	if _grab_still:
		_grab_t += delta
		if _grab_t > GRAB_STILL_T or _pointer.distance_to(_grab_px) > GRAB_STILL_PX:
			_grab_still = false
			_land_ok = false
		else:
			_steer(delta)
			return
	if active and _pointer_valid and cam:
		_drag_from_pointer()
	# l'atterraggio si ricalcola solo se il punto o l'orientamento cambiano (o
	# ogni tanto, perché gli altri ciocchi possono muoversi)
	_land_age += delta
	if not _land_ok or _land_age > 0.15 or _drag_point.distance_squared_to(_land_pt) > 1e-6 \
			or not _tgt_basis.is_equal_approx(_land_basis):
		var land := find_landing(_held, _tgt_basis, _drag_point, _grab_local)
		_land_age = 0.0
		_land_pt = _drag_point
		_land_basis = _tgt_basis
		if land.ok:
			_land_com = land.com
			_land_ok = true
	var hover := (_land_com + Vector3(0, HOVER_CLEAR, 0)) if _land_ok else _tgt_com
	_half_x = _half_extent_x(_held, _tgt_basis)
	var goal := route(_held.global_position, hover)
	var next := _tgt_com.lerp(goal, 1.0 - exp(-delta * TARGET_RATE))
	# a contatto con altra legna il bersaglio avanza piano: il ciocco scivola
	# fuori dalla catasta spingendo i vicini, invece di sbalzarli via
	if _touching_wood(_held):
		next = _tgt_com.move_toward(next, PILE_SPEED * delta)
	_tgt_com = next
	_steer(delta)
	carry_us = lerpf(carry_us, float(Time.get_ticks_usec() - t0), 0.1)


func _setdown(delta: float) -> void:
	_sd_t += delta / SETDOWN_TIME
	var k := smoothstep(0.0, 1.0, minf(_sd_t, 1.0))
	_tgt_com = _sd_from.lerp(_sd_to, k)
	_steer(delta)
	var pos := _held.global_position
	var blocked := _sd_t > 0.5 and pos.y > _tgt_com.y + 0.012
	var arrived := _sd_t >= 1.0 and pos.distance_to(_sd_to) < 0.006
	if blocked or arrived or _sd_t >= 1.35:
		_finish_hold("gentle")
		fp.sfx.play("ciocco_urto", -20.0, 0.2)


func _touching_wood(b: RigidBody3D) -> bool:
	if not b.contact_monitor:
		return false
	for o in b.get_colliding_bodies():
		if o is RigidBody3D and (o as Node).is_in_group("firewood"):
			return true
	return false


## Guida con una forza limitata (niente teletrasporto e niente velocità imposta):
## il ciocco in mano segue il bersaglio ma spinge gli altri con una forza
## finita (~2 volte il suo peso), quindi li sposta senza lanciarli.
func _steer(delta: float) -> void:
	var b := _held
	var err := _tgt_com - b.global_position
	var vmax := V_MAX
	if HearthBuilder.in_firebox(fp.to_local(b.global_position), 0.05) 			or HearthBuilder.in_firebox(fp.to_local(_tgt_com), 0.05):
		vmax = V_MAX_BOX
	var dt := maxf(delta, 1.0 / 240.0)
	var dv := (err * K_LIN).limit_length(vmax) - b.linear_velocity
	var fmax := b.mass * 9.8 * 2.0 + 10.0
	b.apply_central_force((dv * b.mass / dt).limit_length(fmax))
	var q_cur := b.global_basis.orthonormalized().get_rotation_quaternion()
	var q_t := _tgt_basis.get_rotation_quaternion()
	var dq := q_t * q_cur.inverse()
	if dq.w < 0.0:
		dq = -dq
	var ang := 2.0 * acos(clampf(dq.w, -1.0, 1.0))
	var w := Vector3.ZERO
	if ang > 0.0005:
		w = Vector3(dq.x, dq.y, dq.z).normalized() * ang * K_ROT
	w = w.limit_length(W_MAX)
	# coppia per arrivare a w in un passo, con un tetto (una leva di ~15 cm
	# con la stessa forza massima): girando non dà sberle ai vicini
	var st := PhysicsServer3D.body_get_direct_state(b.get_rid())
	if st != null:
		var inv_i := st.inverse_inertia_tensor
		var dw := w - b.angular_velocity
		var torque := Vector3.ZERO
		if absf(inv_i.determinant()) > 1e-12:
			torque = inv_i.inverse() * (dw / dt)
		b.apply_torque(torque.limit_length(fmax * 0.15))
	else:
		b.angular_velocity = w
	b.sleeping = false


## Dove va il ciocco in mano: il punto indicato dal cursore sulla scena
## (griglia, fondo, lastra, altri ciocchi; escluso quello in mano). Il punto
## preso del ciocco va sopra quel punto, a galla 4 cm sopra dove atterrerebbe:
## il cursore indica il posto d'arrivo e l'alone lo conferma. Appena preso,
## il raggio passa dove stava il ciocco e colpirebbe il fondo dietro di lui:
## lo scarto iniziale si conserva (niente salto) e si riassorbe muovendo il mouse.
func _drag_from_pointer() -> void:
	var ro := cam.project_ray_origin(_pointer)
	var rd := cam.project_ray_normal(_pointer)
	var space := _held.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(ro, ro + rd * RAY_LEN, MASK_SOLID)
	q.exclude = [_held.get_rid()]
	var hit := space.intersect_ray(q)
	var p: Vector3
	if hit.is_empty():
		# niente sotto il cursore: stessa distanza di prima lungo il raggio
		p = ro + rd * ro.distance_to(_drag_point)
	else:
		p = hit.position
	if _bias_init:
		_bias_init = false
		_bias = _drag_point - p
		_bias.y = 0.0
	_drag_point = clamp_to_region(p + _bias)


## Percorso del ciocco in mano: in linea retta resterebbe incastrato contro i
## pilastri o il bordo della griglia passando tra dentro e fuori il focolare.
## Allora passa per tappe: fuori nella stanza, davanti alla bocca, sopra il
## punto d'arrivo, e solo lì scende. Ritorna il prossimo bersaglio (mondo).
func route(cur: Vector3, goal: Vector3) -> Vector3:
	var lc := fp.to_local(cur)
	var lg := fp.to_local(goal)
	var in_c := HearthBuilder.in_firebox(lc, 0.0)
	var in_g := HearthBuilder.in_firebox(lg, 0.0)
	var mouth_z := HearthBuilder.FRONT_Z + 0.24
	# conta tutto il ciocco, non solo il centro: le estremità di un ciocco lungo
	# devono passare la bocca senza agganciare alari e stipiti
	var lim := maxf(HearthBuilder.OPEN_HALF - maxf(0.16, _half_x + 0.04), 0.0)
	if in_g and not in_c:
		var y := maxf(lc.y, lg.y + 0.07)
		var beside := absf(lc.x) + _half_x > HearthBuilder.OPEN_HALF + 0.04 and lc.z < HearthBuilder.FRONT_Z + 0.18
		if beside:
			return fp.to_global(Vector3(lc.x, y, mouth_z)) # prima fuori, nella stanza
		var wx := clampf(lg.x, -lim, lim)
		if absf(lc.x - wx) > 0.1 and lc.z > HearthBuilder.FRONT_Z - 0.02:
			return fp.to_global(Vector3(wx, y, maxf(lc.z, mouth_z - 0.1))) # davanti alla bocca
		return fp.to_global(Vector3(lg.x, y, lg.z)) # sopra l'arrivo (oltre il bordo della griglia)
	if in_c and not in_g:
		var y := maxf(maxf(lc.y, lg.y), HearthBuilder.GRATE_TOP + 0.16)
		if lc.y < y - 0.03:
			return fp.to_global(Vector3(lc.x, y, lc.z)) # prima su, sopra gli altri
		if lc.z < HearthBuilder.FRONT_Z + 0.08:
			return fp.to_global(Vector3(clampf(lc.x, -lim, lim), y, mouth_z)) # poi fuori dalla bocca
		return goal
	# fuori -> fuori: se si passa davanti ai pilastri restando troppo vicini, si scosta
	if lc.z < HearthBuilder.FRONT_Z + 0.18 and lg.z < HearthBuilder.FRONT_Z + 0.18 \
			and signf(lc.x) != signf(lg.x) and absf(lc.x) > 0.3:
		return fp.to_global(Vector3(lc.x, maxf(lc.y, lg.y), mouth_z))
	return goal


## Il punto preso resta nella zona del camino: dentro il focolare, sulla
## lastra davanti, o vicino alla sacca.
func clamp_to_region(world: Vector3) -> Vector3:
	var lp := fp.to_local(world)
	var a := lp
	a.z = clampf(a.z, HearthBuilder.BACK_Z + 0.05, HearthBuilder.FRONT_Z)
	var hw := HearthBuilder.half_width_at(a.z) - 0.05
	a.x = clampf(a.x, -hw, hw)
	var b := lp
	b.x = clampf(b.x, -1.35, 1.0)
	b.z = clampf(b.z, HearthBuilder.FRONT_Z + 0.03, 1.5)
	var da := Vector2(a.x - lp.x, a.z - lp.z).length()
	var db := Vector2(b.x - lp.x, b.z - lp.z).length()
	return fp.to_global(a if da <= db else b)


## Dove si fermerebbe il ciocco calato dall'alto con orientamento "basis" e
## punto preso (grab_local) sopra "point": prova partenze libere dall'alto e
## fa scendere la sua forma fino al primo contatto. -> {ok, com}
func find_landing(b: RigidBody3D, basis: Basis, point: Vector3, grab_local: Vector3) -> Dictionary:
	var shapes := _body_shapes(b)
	if shapes.is_empty():
		return {"ok": false}
	var space := b.get_world_3d().direct_space_state
	var com := point - basis * grab_local
	var base_y := fp.global_position.y
	var q := _q
	q.collision_mask = MASK_SOLID
	q.exclude = [b.get_rid()]
	q.margin = 0.0
	for h in START_HEIGHTS:
		var start := Vector3(com.x, base_y + h, com.z)
		var free := true
		for s in shapes:
			q.shape = s[0]
			q.transform = Transform3D(basis, start) * (s[1] as Transform3D)
			q.motion = Vector3.ZERO
			if not space.intersect_shape(q, 1).is_empty():
				free = false
				break
		if not free:
			continue
		var motion := Vector3(0, -(h + 0.3), 0)
		var safe := 1.0
		for s in shapes:
			q.shape = s[0]
			q.transform = Transform3D(basis, start) * (s[1] as Transform3D)
			q.motion = motion
			var r := space.cast_motion(q)
			if r.size() >= 1:
				safe = minf(safe, r[0])
		return {"ok": true, "com": start + motion * safe}
	return {"ok": false}


func _body_shapes(b: RigidBody3D) -> Array:
	var out := []
	for c in b.get_children():
		var cs := c as CollisionShape3D
		if cs and cs.shape and not cs.disabled:
			out.append([cs.shape, cs.transform])
	return out


## Mezzo ingombro del corpo (con orientamento basis) lungo la x del camino.
func _half_extent_x(b: RigidBody3D, basis: Basis) -> float:
	var ax := fp.global_basis.x.normalized()
	var h := 0.0
	for p in _body_points(b):
		h = maxf(h, absf((basis * p).dot(ax)))
	return h if h > 0.0 else 0.1


## Punti della forma di collisione nel sistema del corpo (per gli ingombri).
func _body_points(b: RigidBody3D) -> PackedVector3Array:
	var out := PackedVector3Array()
	for s in _body_shapes(b):
		var shape: Shape3D = s[0]
		var xf: Transform3D = s[1]
		var key := shape.get_instance_id()
		var pts: PackedVector3Array
		if _shape_pts.has(key):
			pts = _shape_pts[key]
		else:
			if shape is ConvexPolygonShape3D:
				pts = (shape as ConvexPolygonShape3D).points
			else:
				var m := shape.get_debug_mesh()
				var aabb := m.get_aabb() if m else AABB(Vector3(-0.1, -0.05, -0.05), Vector3(0.2, 0.1, 0.1))
				for i in 8:
					pts.append(aabb.get_endpoint(i))
			if _shape_pts.size() > 256:
				_shape_pts.clear()
			_shape_pts[key] = pts
		for p in pts:
			out.append(xf * p)
	return out


func _check_exceptions() -> void:
	if _pending_exc.is_empty():
		return
	for i in range(_pending_exc.size() - 1, -1, -1):
		var b := _pending_exc[i]
		if not is_instance_valid(b) or b == _held:
			_pending_exc.remove_at(i)
			continue
		# l'eccezione con la sacca cade appena il ciocco ne è uscito del tutto
		var q := PhysicsShapeQueryParameters3D.new()
		q.collision_mask = 1
		var touching := false
		for s in _body_shapes(b):
			q.shape = s[0]
			q.transform = b.global_transform * (s[1] as Transform3D)
			for hit in b.get_world_3d().direct_space_state.intersect_shape(q, 4):
				if hit.collider == fp.bag.body:
					touching = true
		if not touching:
			for e in b.get_collision_exceptions():
				b.remove_collision_exception_with(e)
			_pending_exc.remove_at(i)


# --- sotto il cursore ------------------------------------------------------------

func _update_hover() -> void:
	if cam == null:
		return
	var space := cam.get_world_3d().direct_space_state
	var ro := cam.project_ray_origin(_pointer)
	var rd := cam.project_ray_normal(_pointer)
	var q := PhysicsRayQueryParameters3D.create(ro, ro + rd * RAY_LEN, MASK_BODIES)
	var hit := space.intersect_ray(q)
	var lg: RigidBody3D = null
	var body_dist := INF
	if not hit.is_empty():
		body_dist = ro.distance_to(hit.position)
		var rb := hit.collider as RigidBody3D
		if rb and rb.is_in_group("firewood"):
			lg = rb
			_hover_point = hit.position
	var on_bag := false
	if lg == null:
		var qa := PhysicsRayQueryParameters3D.create(ro, ro + rd * RAY_LEN, 32)
		qa.collide_with_areas = true
		qa.collide_with_bodies = false
		qa.exclude = [fp.hearth_area.get_rid(), fp.chair_area.get_rid()]
		var ha := space.intersect_ray(qa)
		if not ha.is_empty() and ha.collider == fp.bag.area and ro.distance_to(ha.position) <= body_dist + 0.05:
			on_bag = true
	_set_hover(lg, on_bag)


func _set_hover(lg: RigidBody3D, on_bag: bool) -> void:
	if lg != _hover_log:
		if is_instance_valid(_hover_log) and _hover_log != _held:
			_set_log_highlight(_hover_log, false)
		_hover_log = lg
		if lg:
			_set_log_highlight(lg, true)
	if on_bag != _hover_bag:
		_hover_bag = on_bag
		fp.bag.set_hover(on_bag)


func _set_log_highlight(b: RigidBody3D, on: bool) -> void:
	if not is_instance_valid(b):
		return
	if b.has_method("set_highlight"):
		b.call("set_highlight", on)
		return
	# ripiego per i ciocchi senza shader dedicato: bordo caldo sovrapposto
	for c in b.find_children("*", "GeometryInstance3D", true, false):
		(c as GeometryInstance3D).material_overlay = _overlay if on else null


## Il ciocco in mano esce dal layer visivo 1: l'alone d'atterraggio non lo
## sporca (la decal agisce solo sugli altri).
func _set_layers(b: RigidBody3D, held: bool) -> void:
	for c in b.find_children("*", "VisualInstance3D", true, false):
		var vi := c as VisualInstance3D
		if held:
			if not _layers.has(vi.get_instance_id()):
				_layers[vi.get_instance_id()] = vi.layers
			vi.layers = HELD_LAYER
		else:
			vi.layers = int(_layers.get(vi.get_instance_id(), 1))
			_layers.erase(vi.get_instance_id())
	if not held:
		_layers.clear()


# --- attizzatoio ------------------------------------------------------------------

func _poke_at_pointer() -> void:
	if cam == null or _held:
		return
	var space := cam.get_world_3d().direct_space_state
	var ro := cam.project_ray_origin(_pointer)
	var rd := cam.project_ray_normal(_pointer)
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(ro, ro + rd * RAY_LEN, MASK_BODIES))
	if hit.is_empty():
		return
	poke(hit.position, rd, hit.collider as Node)


## Colpo d'attizzatoio nel punto (mondo) lungo dir. Sui ciocchi un impulso nel
## punto; nel fondo del focolare smuove le braci.
func poke(point: Vector3, dir: Vector3, target: Node = null) -> void:
	_poke_point = point
	_poke_dir = dir.normalized()
	_poke_t = 0.0
	var push := Vector3(dir.x, 0.0, dir.z).normalized() * 0.85 + Vector3(0, 0.35, 0)
	var rb := target as RigidBody3D
	if rb and rb.is_in_group("firewood"):
		rb.sleeping = false
		rb.apply_impulse(push.normalized() * rb.mass * 0.4, point - rb.global_position)
		if rb.has_method("knock_ash"):
			rb.call("knock_ash")
		fp.sfx.play("griglia_tocco", -14.0, 0.2) # ferro dell'attizzatoio sul ciocco
	else:
		fp.sfx.play("griglia_tocco", -16.0, 0.2)
	var lp := fp.to_local(point)
	if HearthBuilder.in_firebox(lp, 0.0) and lp.y < HearthBuilder.FLOOR_Y + 0.25:
		if fp.ember_bed and fp.ember_bed.has_method("stir"):
			var bed_pt := fp.to_global(Vector3(lp.x, HearthBuilder.FLOOR_Y, lp.z))
			fp.ember_bed.call("stir", bed_pt, 0.08)


# --- visivi: vista, alone, molle, attizzatoio, etichetta --------------------------

func _process(delta: float) -> void:
	if active and cam:
		_update_camera(delta)
	_update_marker()
	_update_tongs()
	_update_poker(delta)
	_update_tip()
	if _held:
		_layer_t += delta
		if _layer_t > 0.5:
			_layer_t = 0.0
			_set_layers(_held, true) # mesh rifatte dall'erosione
	if active:
		var shape := Input.CURSOR_ARROW
		if _held:
			shape = Input.CURSOR_DRAG
		elif _hover_log or _hover_bag:
			shape = Input.CURSOR_POINTING_HAND
		Input.set_default_cursor_shape(shape)


func _update_camera(delta: float) -> void:
	# lo sguardo segue un poco il cursore vicino ai bordi dello schermo
	var vs := fp.get_viewport().get_visible_rect().size
	var edge := Vector2.ZERO
	# solo proprio sul bordo, e mai mentre si mira o si tiene qualcosa: la sacca
	# sta a sinistra e la vista non deve scivolare via sotto il cursore
	var aiming := _held != null or _hover_bag or _hover_log != null
	if not aiming and _pointer_valid and vs.x > 0.0 and Rect2(Vector2.ZERO, vs).has_point(_pointer):
		var n := (_pointer / vs) * 2.0 - Vector2.ONE
		edge.x = -signf(n.x) * smoothstep(0.93, 1.0, absf(n.x)) * 0.12
		edge.y = -signf(n.y) * smoothstep(0.93, 1.0, absf(n.y)) * 0.06
	_look_s = _look_s.lerp(_look + edge, 1.0 - exp(-delta * 5.0))
	_zoom = lerpf(_zoom, _zoom_target, 1.0 - exp(-delta * 8.0))
	var basis := Basis(Vector3.UP, _look_s.x) * _base_xf.basis
	basis = basis * Basis(Vector3.RIGHT, _look_s.y)
	var origin := _base_xf.origin - basis.z * _zoom
	cam.global_transform = Transform3D(basis.orthonormalized(), origin)


func _update_marker() -> void:
	if _held == null or _hold != Hold.CARRY or not _land_ok:
		_marker.visible = false
		return
	var pts := _body_points(_held)
	if pts.is_empty():
		_marker.visible = false
		return
	var x := _tgt_basis.x
	x.y = 0.0
	if x.length() < 0.05:
		x = _tgt_basis.y
		x.y = 0.0
	x = x.normalized()
	var mb := Basis(x, Vector3.UP, x.cross(Vector3.UP))
	var inv := mb.inverse()
	var lo := Vector3(INF, INF, INF)
	var hi := -lo
	for p in pts:
		var w := inv * (_tgt_basis * p)
		lo = lo.min(w)
		hi = hi.max(w)
	var c := mb * ((lo + hi) * 0.5)
	var size := hi - lo
	_marker.global_transform = Transform3D(mb, Vector3(_land_com.x + c.x, _land_com.y + lo.y + 0.06, _land_com.z + c.z))
	_marker.size = Vector3(size.x * 1.25 + 0.04, 0.3, size.z * 1.6 + 0.04)
	_marker.visible = true


func _update_tongs() -> void:
	if _held == null or not _hot or cam == null:
		_tongs.visible = false
		return
	var tip := _held.global_transform * _grab_local
	var back := (_hand_point() - tip).normalized()
	var side := Vector3.UP.cross(back).normalized()
	var up := back.cross(side).normalized()
	_tongs.global_transform = Transform3D(Basis(side, up, back), tip)
	_tongs.visible = true


## Dove sta la mano: in basso a destra della vista, un po' avanti.
func _hand_point() -> Vector3:
	if cam == null:
		return _poke_point + Vector3(0, 0.5, 0.5)
	var b := cam.global_basis
	return cam.global_position + b.x * 0.3 - b.y * 0.32 - b.z * 0.15


func _update_poker(delta: float) -> void:
	if _poke_t >= 1.0:
		_poker.visible = false
		return
	_poke_t = minf(_poke_t + delta / 0.42, 1.0)
	# avanti veloce, indietro più piano
	var reach := smoothstep(0.0, 0.3, _poke_t) * (1.0 - smoothstep(0.35, 1.0, _poke_t))
	var back := (_hand_point() - _poke_point).normalized()
	var side := Vector3.UP.cross(back).normalized()
	if side.length() < 0.1:
		side = Vector3.RIGHT
	var up := back.cross(side).normalized()
	var tip := _poke_point + back * (0.22 * (1.0 - reach) + 0.005)
	_poker.global_transform = Transform3D(Basis(side, up, back), tip)
	_poker.visible = true


func _update_tip() -> void:
	if not active:
		_tip.visible = false
		return
	var text := ""
	if _held:
		text = fp.describe_log(_held)
		if _hot:
			text += "\n(con le molle)"
		text += "\nClic: posa · Destro: lascia / nella sacca · Spazio: lancia"
	elif _hover_log:
		text = fp.describe_log(_hover_log) + "\nTrascina per spostarlo · Alt+clic: attizza"
	elif _hover_bag:
		text = "Sacca della legna\nClic: prendi un ciocco · Maiusc+clic: legnetti"
	if text == "":
		_tip.visible = false
		return
	_tip_label.text = text
	_tip.visible = true
	_tip.reset_size()
	var vs := fp.get_viewport().get_visible_rect().size
	var pos := _pointer + Vector2(20, 18)
	pos.x = minf(pos.x, vs.x - _tip.size.x - 8.0)
	pos.y = minf(pos.y, vs.y - _tip.size.y - 8.0)
	_tip.position = pos


func _make_marker() -> void:
	# alone d'atterraggio: un'ombra morbida e un filo di luce calda sul bordo,
	# così si legge anche sul ferro e sulla cenere scuri
	_marker = Decal.new()
	_marker.name = "LandingMarker"
	var g := Gradient.new()
	g.set_color(0, Color(0, 0, 0, 0.7))
	g.set_color(1, Color(0, 0, 0, 0.0))
	g.add_point(0.6, Color(0, 0, 0, 0.45))
	g.add_point(0.82, Color(0, 0, 0, 0.3))
	_marker.texture_albedo = _radial(g)
	var ge := Gradient.new()
	ge.set_color(0, Color(0, 0, 0))
	ge.set_color(1, Color(0, 0, 0))
	ge.add_point(0.62, Color(0, 0, 0))
	ge.add_point(0.8, Color(0.85, 0.7, 0.5))
	ge.add_point(0.94, Color(0, 0, 0))
	_marker.texture_emission = _radial(ge)
	_marker.emission_energy = 0.3
	_marker.modulate = Color(1, 1, 1, 0.9)
	_marker.upper_fade = 0.25
	_marker.lower_fade = 0.35
	_marker.cull_mask = 0xFFFFF & ~HELD_LAYER
	_marker.visible = false
	fp.add_child(_marker)


static func _radial(g: Gradient) -> GradientTexture2D:
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = 128
	tex.height = 128
	return tex


func _make_tongs() -> void:
	# molle da camino: due bracci incernierati, punte che stringono in "origine",
	# manici verso +Z (verso chi guarda)
	_tongs = Node3D.new()
	_tongs.name = "Tongs"
	for s in [-1.0, 1.0]:
		var arm := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.007, 0.012, 0.5)
		arm.mesh = bm
		arm.material_override = _iron
		var spread: float = 0.05 * s
		arm.transform = Transform3D(Basis(Vector3.UP, -spread * 0.5), Vector3(s * 0.016, 0.0, 0.25))
		_tongs.add_child(arm)
		var pad := MeshInstance3D.new()
		var pm := BoxMesh.new()
		pm.size = Vector3(0.006, 0.03, 0.028)
		pad.mesh = pm
		pad.material_override = _iron
		pad.position = Vector3(s * 0.01, 0.0, 0.01)
		_tongs.add_child(pad)
	var pin := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.008
	cm.bottom_radius = 0.008
	cm.height = 0.05
	pin.mesh = cm
	pin.material_override = _iron
	pin.position = Vector3(0, 0, 0.3)
	pin.rotation = Vector3(0, 0, PI * 0.5)
	_tongs.add_child(pin)
	_tongs.visible = false
	fp.add_child(_tongs)
	_tongs.top_level = true


func _make_poker() -> void:
	_poker = Node3D.new()
	_poker.name = "Poker"
	var rod := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.0065
	cm.bottom_radius = 0.0065
	cm.height = 0.7
	cm.radial_segments = 8
	rod.mesh = cm
	rod.material_override = _iron
	rod.transform = Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 0, 0.35))
	_poker.add_child(rod)
	var hook := MeshInstance3D.new()
	var hm := CylinderMesh.new()
	hm.top_radius = 0.005
	hm.bottom_radius = 0.006
	hm.height = 0.07
	hm.radial_segments = 8
	hook.mesh = hm
	hook.material_override = _iron
	hook.transform = Transform3D(Basis(Vector3.RIGHT, 0.5), Vector3(0, 0.028, 0.02))
	_poker.add_child(hook)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.018
	tm.outer_radius = 0.026
	ring.mesh = tm
	ring.material_override = _iron
	ring.transform = Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 0, 0.72))
	_poker.add_child(ring)
	_poker.visible = false
	fp.add_child(_poker)
	_poker.top_level = true


func _make_ui() -> void:
	_ui = CanvasLayer.new()
	_ui.name = "StationUI"
	_ui.layer = 6
	_ui.visible = false
	add_child(_ui)
	_tip = PanelContainer.new()
	_tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.05, 0.04, 0.82)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	sb.border_color = Color(0.85, 0.55, 0.25, 0.35)
	sb.set_border_width_all(1)
	_tip.add_theme_stylebox_override("panel", sb)
	_tip_label = Label.new()
	_tip_label.add_theme_font_size_override("font_size", 15)
	_tip_label.add_theme_color_override("font_color", Color(0.97, 0.92, 0.84))
	_tip_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tip.add_child(_tip_label)
	_tip.visible = false
	_ui.add_child(_tip)


const OVERLAY_CODE := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled;
uniform vec3 color : source_color = vec3(1.0, 0.62, 0.3);
void fragment() {
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.2);
	ALBEDO = color * (0.05 + 0.5 * rim);
}
"""
