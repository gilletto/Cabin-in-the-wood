extends Node3D
## The axe in hand (first person), in the style of I Cut Trees: you see the tool
## coming in, with the handle towards you and the head on the aimed point.
##  - the side is chosen automatically: aiming at the left part of the trunk the axe
##    comes from the left, aiming at the right from the right (in the middle the last
##    one stays); the blade enters sideways, towards the centre of the trunk;
##  - wheel = blade tilt (steps of 15°, 0-60°); right click =
##    straight <-> 45° (the notch: straight hits below, tilted ones above);
##  - left button held + mouse pulled back (towards you) = raise the axe
##    along the arc: the higher it goes, the stronger the hit (sweet spot just before
##    the maximum); releasing the button the axe swings forward along the arc and sinks in;
##  - a thin line on the trunk marks where the edge enters (white = fine,
##    red = too far / too high or too low).
## It attaches to the player's camera.

const AXE_SCENE := "res://assets/nature/tools/wooden_axe_02/wooden_axe_02.gltf"
const FellingTree := preload("res://scripts/felling/felling_tree.gd")
const REACH := 2.0 ## metres from the eyes to the hit point
const PULL := 230.0 ## mouse pixels to raise the axe all the way
const STRIKE_TIME := 0.14
const STUCK_TIME := 0.25
const BACK_TIME := 0.35
const SOUND_DIR := "res://assets/audio/forest/"
const TILT_MAX := 60.0
## Model (wooden_axe_02): handle along +Y, grip at the bottom, head at the top,
## blade edge towards +Z. Points in the model's frame:
const EDGE_POINT := Vector3(0.0, 0.36, 0.17) ## at the middle of the edge
const GRIP_POINT := Vector3(0.0, -0.22, 0.0) ## where the hands hold it
## The hands (shoulder) sit to the side of the eyes: the handle starts from here.
const SHOULDER := 0.32
## Arc: how far back the axe is when "ready" and fully raised (degrees).
const READY_BACK := 14.0
const RAISED_BACK := 58.0
## How far the "ready" blade stays off the wood (metres, backwards along the strike).
const HOVER := 0.07

signal message(text: String)
signal report_ready(report: Dictionary)
signal shake(strength: float)

var forest: Node = null ## forest.gd (trees to fell)
var enabled := false
var tilt_deg := 0.0 ## blade tilt: 0 straight, 60 strongly tilted
var side := 1.0 ## +1 hit from the right, -1 from the left (in between: it is moving)
var state := "idle" ## idle, charging, strike, stuck, return
var power := 0.0

var _axe: Node3D
var _marker: MeshInstance3D
var _marker_mat: StandardMaterial3D
var _ui: Control
var _cam: Camera3D
var _pull := 0.0
var _t := 0.0
var _target_ok := false
var _target_point := Vector3.ZERO
var _target_tree: FellingTree = null
var _target_msg := ""
var _locked_point := Vector3.ZERO
var _locked_swing := Vector3.FORWARD
var _locked_tree: FellingTree = null
var _locked_tilt := 0.0
var _locked_side := 1.0
var _locked_handle := Vector3.FORWARD
var _hit := false
var _from_back := 0.0 ## arc angle the current movement starts from
var _back := READY_BACK ## current arc angle (0 = blade on the aimed point)
var _side_shown := 1.0 ## side shown (follows side with a bit of smoothing)
var _tilt_shown := 0.0
var _rmb := false
var _target_axis := Vector3.ZERO
var _chips: CPUParticles3D
var _chip_mat: StandardMaterial3D
var _leaves: CPUParticles3D
var _audio: AudioStreamPlayer3D
var _sounds := {}
var _creak_cool := 0.0
var _leaf_mat: StandardMaterial3D
var _dust: CPUParticles3D
var _forest_hooked := false
# a felled trunk lying on the ground (tree_piece.gd): cut across from above (bucking)
var _target_piece: Node3D = null
var _locked_piece: Node3D = null
var _buck := {} ## tree_piece.gd buck_aim(): entry point, blade travel t, edge e, chip side n
var _locked_buck := {}
const LEAF_COLORS := {"beech": Color(0.82, 0.45, 0.14), "oak": Color(0.62, 0.45, 0.17),
	"birch": Color(0.94, 0.78, 0.24), "spruce": Color(0.22, 0.28, 0.13)}


## Leaves slightly different from each other (variation in lightness).
func _leaf_ramp() -> Gradient:
	var g := Gradient.new()
	g.set_color(0, Color(0.75, 0.72, 0.7))
	g.set_color(1, Color(1.1, 1.05, 1.0))
	return g


func _ready() -> void:
	_cam = get_parent() as Camera3D
	var ps := load(AXE_SCENE) as PackedScene
	if ps != null:
		_axe = ps.instantiate() as Node3D
	else:
		_axe = Node3D.new()
	add_child(_axe)
	for mi: GeometryInstance3D in _axe.find_children("*", "GeometryInstance3D", true, false):
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_axe.transform = _hold_pose()
	_make_marker()
	_make_particles()
	_make_ui()
	_load_sounds()
	set_enabled(false)


func set_enabled(on: bool) -> void:
	enabled = on
	visible = on
	_marker.visible = false
	if _ui != null:
		_ui.visible = on
	if not on:
		state = "idle"
		_pull = 0.0
		power = 0.0
		_rmb = false
		_axe.transform = _hold_pose()


func tilt() -> float:
	return tilt_deg


func hint_text() -> String:
	return tr("Axe: hold left + mouse back, then release = strike   ") + \
		tr("Wheel / right click: tilt (%d°)") % int(tilt())


# --- Aiming ---------------------------------------------------------------------------

func _physics_process(_delta: float) -> void:
	if not enabled or state == "charging" or state == "strike" or state == "stuck" or _cam == null:
		return
	_aim()


func _aim() -> void:
	_target_ok = false
	_target_tree = null
	_target_msg = ""
	var from := _cam.global_position
	var fwd := -_cam.global_transform.basis.z
	# layer 64: felled wood only the axe sees (limb bases, thin branches cut off)
	var q := PhysicsRayQueryParameters3D.create(from, from + fwd * (REACH + 1.5), 1 | 64)
	var hit := _cam.get_world_3d().direct_space_state.intersect_ray(q)
	var ft: FellingTree = null
	_target_piece = null
	# a piece of a felled trunk (tree_piece.gd)
	if not hit.is_empty() and (hit["collider"] as Object).has_meta("tree_piece"):
		_aim_piece((hit["collider"] as Object).get_meta("tree_piece") as Node3D, from, fwd)
		return
	# the trunk still sliding off the stump (felling_tree.gd _trunk_body): nothing to aim at yet
	if not hit.is_empty() and (hit["collider"] as Object).has_meta("felling_tree"):
		_marker.visible = false
		return
	if not hit.is_empty() and forest != null and forest.has_method("tree_from_hit"):
		var idx: int = forest.call("tree_from_hit", hit["collider"], int(hit.get("shape", -1)))
		if idx >= 0:
			ft = forest.call("activate_tree", idx) as FellingTree
	if ft == null and forest != null and forest.has_method("felling_near"):
		ft = forest.call("felling_near", from + fwd * 1.2, 2.5) as FellingTree
	if ft == null:
		_marker.visible = false
		return
	_target_tree = ft
	if not ft.is_ready() or ft.state == "falling" or ft.state == "fallen":
		_marker.visible = false
		return
	var p: Variant = ft.raycast(from, fwd, REACH + 1.2)
	if p == null:
		_marker.visible = false
		return
	var point: Vector3 = p
	var axis := ft.axis_world(ft.local_height(point))
	_target_axis = axis
	# the side is chosen automatically: where you aim relative to the trunk axis
	var right := _cam.global_transform.basis.x
	right.y = 0.0
	right = right.normalized()
	var lat := (point - axis).dot(right)
	var rr := ft.radius_at(ft.local_height(point))
	if lat > rr * 0.22:
		side = 1.0
	elif lat < -rr * 0.22:
		side = -1.0
	var sw := _swing_for(point, axis, side)
	var entry: Variant = ft.blade_entry(point, sw, tilt())
	if entry != null:
		point = entry
	_target_point = point
	var dist := from.distance_to(point)
	var h := ft.local_height(point)
	if dist > REACH:
		_target_msg = "Get closer"
	elif h > FellingTree.CUT_MAX:
		_target_msg = "Lower"
	elif h < FellingTree.CUT_MIN:
		_target_msg = "Higher"
	else:
		_target_ok = true
	_place_marker(point, sw, tilt(), _target_ok)


## Aiming at a felled trunk lying on the ground: strokes from above, free as when felling (where
## you aim; wheel / right click lean the blade along the trunk, towards the cut you are making).
## The marker lies along the edge where the blade will enter; the piece says why not, if it can't.
func _aim_piece(piece: Node3D, from: Vector3, fwd: Vector3) -> void:
	var p: Variant = piece.call("raycast", from, fwd, REACH + 1.2)
	if p == null:
		_marker.visible = false
		return
	var info: Dictionary = piece.call("buck_aim", p, from, tilt())
	_target_piece = piece
	_buck = info
	if info.get("ok", false):
		# the side the hit comes from, on screen: against where the leaning blade travels
		var rt := _cam.global_transform.basis.x
		rt.y = 0.0
		var lean := (info["t"] as Vector3).dot(rt.normalized())
		if absf(lean) > 0.05:
			side = -signf(lean)
	var point: Vector3 = info["point"]
	_target_point = point
	_target_axis = point
	_target_msg = str(info.get("msg", ""))
	if not info.get("ok", false):
		_place_marker_buck(p, info, false)
		return
	if from.distance_to(point) > REACH + 0.3:
		_target_msg = "Get closer"
	else:
		_target_ok = true
	_place_marker_buck(point, info, _target_ok)


## The marker for a cut across a lying trunk: along the edge, as wide as the cut.
func _place_marker_buck(point: Vector3, info: Dictionary, ok: bool) -> void:
	var e: Vector3 = info.get("e", Vector3.RIGHT)
	var t: Vector3 = info.get("t", Vector3.DOWN)
	var n := t.cross(e).normalized()
	var b := Basis(e, n, e.cross(n).normalized()).scaled_local(Vector3(float(info.get("half_w", 0.065)) * 2.0 / 0.13, 1.0, 1.0))
	_marker.global_transform = Transform3D(b, point - t * 0.004)
	_marker.visible = true
	_marker_mat.albedo_color = Color(1.0, 0.97, 0.88, 0.75) if ok else Color(1.0, 0.35, 0.25, 0.7)


## Handle for a chop from above: from the hands (in front of the chest, a little to the side of
## the hit) to the head on the point.
func _buck_handle(point: Vector3, from_side: float) -> Vector3:
	var right := _cam.global_transform.basis.x
	right.y = 0.0
	right = right.normalized()
	var hands := _cam.global_position + right * 0.12 * from_side + Vector3.DOWN * 0.55
	var h := point - hands
	return h.normalized() if h.length() > 0.05 else -_cam.global_transform.basis.z


## Pose of the axe for the current target (locked: the hit in progress) along the arc.
func _target_pose(locked: bool, back: float, hover: float) -> Transform3D:
	if locked:
		if _locked_piece != null:
			return _arc_pose_t(_locked_point, _locked_buck["t"], _buck_handle(_locked_point, _locked_side), back, hover)
		return _arc_pose(_locked_point, _locked_swing, _locked_tilt, _locked_handle, back, hover)
	if _target_piece != null:
		return _arc_pose_t(_target_point, _buck.get("t", Vector3.DOWN), _buck_handle(_target_point, _side_shown), back, hover)
	return _arc_pose(_target_point, _swing_for(_target_point, _target_axis, _side_shown), _tilt_shown, _handle_for(_target_point, _side_shown), back, hover)


## Handle: from the hands (beside the eyes, on the side of the hit) to the head on the point.
func _handle_for(point: Vector3, from_side: float) -> Vector3:
	var right := _cam.global_transform.basis.x
	right.y = 0.0
	right = right.normalized()
	var shoulder := _cam.global_position + right * SHOULDER * from_side
	var h := point - shoulder
	h.y = 0.0
	if h.length() < 0.01:
		h = -_cam.global_transform.basis.z
		h.y = 0.0
	return h.normalized()


## Direction the blade travels (horizontal): perpendicular to the handle (the
## edge is parallel to the handle) and towards the centre of the trunk.
func _swing_for(point: Vector3, axis: Vector3, from_side: float) -> Vector3:
	var h := _handle_for(point, from_side)
	var s := Vector3.UP.cross(h).normalized()
	var inward := axis - point
	inward.y = 0.0
	if s.dot(inward) < 0.0:
		s = -s
	return s


# --- Input -----------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if not enabled or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	var mb := event as InputEventMouseButton
	if mb != null:
		match mb.button_index:
			MOUSE_BUTTON_LEFT:
				if mb.pressed and state == "idle" and not _rmb:
					_begin_charge()
				elif not mb.pressed and state == "charging":
					_release()
				get_viewport().set_input_as_handled()
			MOUSE_BUTTON_RIGHT:
				if mb.pressed:
					tilt_deg = 45.0 if tilt_deg < 22.5 else 0.0
					_tilt_changed()
				get_viewport().set_input_as_handled()
			MOUSE_BUTTON_WHEEL_UP:
				if mb.pressed:
					tilt_deg = minf(snappedf(tilt_deg + 15.0, 15.0), TILT_MAX)
					_tilt_changed()
				get_viewport().set_input_as_handled()
			MOUSE_BUTTON_WHEEL_DOWN:
				if mb.pressed:
					tilt_deg = maxf(snappedf(tilt_deg - 15.0, 15.0), 0.0)
					_tilt_changed()
				get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		var rel := (event as InputEventMouseMotion).relative
		if state == "charging":
			# raise the axe: mouse towards you (down on the screen)
			_pull = clampf(_pull + rel.y, 0.0, PULL * 1.15)
			power = clampf(_pull / PULL, 0.0, 1.0)
			get_viewport().set_input_as_handled()


func _tilt_changed() -> void:
	message.emit(tr("Blade: %s") % (tr("straight") if tilt() < 1.0 else tr("tilted %d°") % int(round(tilt()))))


func _begin_charge() -> void:
	state = "charging"
	_pull = 0.0
	power = 0.0
	_locked_side = 1.0 if side >= 0.0 else -1.0
	_locked_tilt = tilt()
	_locked_tree = _target_tree if _target_ok and _target_piece == null else null
	_locked_piece = _target_piece if _target_ok else null
	_locked_buck = _buck.duplicate()
	_locked_point = _target_point
	_locked_handle = _handle_for(_target_point, _locked_side)
	_locked_swing = _swing_for(_target_point, _target_axis, _locked_side) if _target_ok else -_cam.global_transform.basis.z
	_from_back = _back


func _release() -> void:
	_from_back = _back
	_t = 0.0
	if power < 0.12:
		state = "return"
		return
	state = "strike"
	_hit = false


# --- Animation ------------------------------------------------------------------------

func _process(delta: float) -> void:
	if not _forest_hooked and forest != null and forest.has_signal("tree_hit"):
		_forest_hooked = true
		forest.connect("tree_hit", _on_tree_hit)
	if not enabled:
		return
	_creak_cool = maxf(_creak_cool - delta, 0.0)
	var k := 1.0 - exp(-delta * 14.0)
	_side_shown = lerpf(_side_shown, side, k)
	_tilt_shown = lerpf(_tilt_shown, tilt_deg, k)
	var aiming := _target_ok and (_target_tree != null or _target_piece != null)
	var locked_any := _locked_tree != null or _locked_piece != null
	match state:
		"idle":
			if aiming:
				_back = lerpf(_back, READY_BACK, k)
				_set_world(_target_pose(false, _back, HOVER), k)
			else:
				_back = READY_BACK
				var bob := sin(Time.get_ticks_msec() * 0.0021) * 0.004
				_axe.transform = _axe.transform.interpolate_with(_hold_pose().translated_local(Vector3(0, bob, 0)), k)
		"charging":
			var goal := lerpf(READY_BACK, RAISED_BACK, power)
			_back = lerpf(_back, goal, 1.0 - exp(-delta * 18.0))
			if locked_any:
				_set_world(_target_pose(true, _back, HOVER), 1.0)
			else:
				_axe.transform = _axe.transform.interpolate_with(_hold_pose().rotated_local(Vector3.RIGHT, deg_to_rad(-60.0 * power)), k)
		"strike":
			_t += delta / STRIKE_TIME
			var e := _ease_in(minf(_t, 1.0))
			_back = lerpf(_from_back, 0.0, e)
			if locked_any:
				_set_world(_target_pose(true, _back, HOVER * (1.0 - e)), 1.0)
			else:
				_axe.transform = _axe.transform.interpolate_with(_hold_pose().rotated_local(Vector3.RIGHT, deg_to_rad(40.0)), e)
			if _t >= 1.0:
				_impact()
				state = "stuck" if _hit else "return"
				_t = 0.0
				_from_back = _back
		"stuck":
			_t += delta / STUCK_TIME
			var shake_k := (1.0 - _t) * 1.5
			_set_world(_target_pose(true, sin(_t * 50.0) * shake_k, 0.0), 1.0)
			if _t >= 1.0:
				state = "return"
				_t = 0.0
				_from_back = 0.0
		"return":
			_t += delta / BACK_TIME
			_back = lerpf(_from_back, READY_BACK, _ease_out(minf(_t, 1.0)))
			if locked_any and aiming:
				_set_world(_target_pose(false, _back, HOVER * _ease_out(minf(_t, 1.0))), k)
			else:
				_axe.transform = _axe.transform.interpolate_with(_hold_pose(), _ease_out(minf(_t, 1.0)))
			if _t >= 1.0:
				state = "idle"
	if _ui != null:
		_ui.queue_redraw()


static func _ease_in(x: float) -> float:
	return x * x * x


static func _ease_out(x: float) -> float:
	return 1.0 - pow(1.0 - x, 3.0)


## Rest pose (nothing to hit): axe held at the side, head up.
func _hold_pose() -> Transform3D:
	var hands := Vector3(0.3, -0.44, -0.4)
	var head := Vector3(-0.22, 0.82, -0.52)
	var edge := Vector3(-0.35, 0.0, -1.0)
	var y := head.normalized()
	var z := (edge - y * edge.dot(y)).normalized()
	var b := Basis(y.cross(z).normalized(), y, z)
	return Transform3D(b, hands - b * GRIP_POINT)


## Pose of the axe in the world along the strike arc.
##  point: where the edge touches the wood; swing: direction the blade travels
##  (horizontal); tilt: tilt in degrees; handle: handle direction
##  (horizontal, from the hands to the head); back: arc degrees backwards (0 = blade
##  in the wood); hover: how far the blade stays off the wood.
## When the hit lands the handle goes from the hands to the head (towards the wood), the
## edge is parallel to the handle and the blade faces the travel direction, bent down
## by tilt. Backwards along the arc it rotates around the normal of the strike plane,
## with the pivot near the hands.
func _arc_pose(point: Vector3, swing: Vector3, tilt_d: float, handle: Vector3, back: float, hover := 0.0) -> Transform3D:
	var s := Vector3(swing.x, 0.0, swing.z).normalized()
	var a := deg_to_rad(tilt_d)
	var t := (s * cos(a) - Vector3.UP * sin(a)).normalized() # blade travel
	return _arc_pose_t(point, t, Vector3(handle.x, 0.0, handle.z), back, hover)


## The same with any blade travel t and handle direction (a chop from above, a lying trunk).
func _arc_pose_t(point: Vector3, t: Vector3, handle: Vector3, back: float, hover := 0.0) -> Transform3D:
	t = t.normalized()
	var y := handle.normalized()
	var z := (t - y * t.dot(y)).normalized()
	var x := y.cross(z).normalized()
	var b := Basis(x, y, z)
	point -= t * hover
	var hit_xf := Transform3D(b, point - b * EDGE_POINT)
	# arc pivot: a bit beyond the hands, along the handle
	var pivot := point - y * 0.95
	var n := t.cross(y).normalized() # normal of the arc plane
	# the direction: going back the head must move away from the wood (against t)
	var probe := (point - pivot).rotated(n, 0.1) + pivot
	if (probe - point).dot(t) > 0.0:
		n = -n
	var rot := Transform3D(Basis(n, deg_to_rad(back)), Vector3.ZERO)
	var to_pivot := Transform3D(Basis(), pivot)
	return to_pivot * rot * to_pivot.affine_inverse() * hit_xf


## Puts the axe (child of the camera) in the given pose in the world.
func _set_world(world: Transform3D, k: float) -> void:
	var local := _cam.global_transform.affine_inverse() * world
	_axe.transform = _axe.transform.interpolate_with(local, k)


# --- The hit lands ----------------------------------------------------------------------

func _impact() -> void:
	if _locked_piece != null:
		_impact_piece()
		return
	var ft := _locked_tree
	if ft == null or not is_instance_valid(ft):
		_play("axe_swish", _cam.global_position + -_cam.global_transform.basis.z, -12.0)
		return
	var ok := ft.chop(_locked_point, _locked_swing, _locked_tilt, power)
	if not ok:
		return
	_hit = true
	var light := power < 0.4
	_play("axe_hit_light" if light else "axe_hit", _locked_point, -2.0 if not light else -6.0)
	_burst_chips(_locked_point, _locked_swing, power, ft.species)
	ft.add_litter(_locked_point, _locked_swing, power)
	shake.emit(0.25 + power * 0.5)
	hook_tree(ft)


## Listens to a tree being felled (sounds, messages, effects); once per tree.
func hook_tree(ft: FellingTree) -> void:
	if not ft.hit_done.is_connected(_on_hit_done):
		ft.hit_done.connect(_on_hit_done.bind(ft))
		ft.creaking.connect(_on_creak.bind(ft))
		ft.fell.connect(_on_fell.bind(ft))
		ft.fall_started.connect(_on_fall_started.bind(ft))
		ft.branch_broke.connect(_on_branch_broke.bind(ft))
		ft.landed.connect(_on_landed.bind(ft))
		ft.chips_at.connect(func(pt: Vector3) -> void: _burst_chips(pt, Vector3.DOWN, 0.6, ft.species))


## A hit on a lying trunk: the cut across it (tree_piece.gd chop).
func _impact_piece() -> void:
	var piece := _locked_piece
	if not is_instance_valid(piece):
		return
	var ok: bool = piece.call("chop", _locked_buck, power)
	if not ok:
		_play("axe_swish", _cam.global_position + -_cam.global_transform.basis.z, -12.0)
		return
	_hit = true
	var light := power < 0.4
	var sp := str(piece.get("species"))
	var t: Vector3 = _locked_buck.get("t", Vector3.DOWN)
	_play("axe_hit_light" if light else "axe_hit", _locked_point, -2.0 if not light else -6.0)
	_burst_chips(_locked_point, t, power, sp)
	var ft: Node3D = piece.get("tree")
	if is_instance_valid(ft):
		ft.call("add_litter", _locked_point, -_cam.global_transform.basis.z, power)
	shake.emit(0.2 + power * 0.4)
	_hook_piece(piece, sp)


## The sounds and effects of a piece of felled wood (trunk piece or branch), connected once.
func _hook_piece(p: Node, sp: String) -> void:
	if not is_instance_valid(p) or p.is_connected("split_done", _on_piece_split):
		return
	p.connect("split_done", _on_piece_split.bind(sp))
	p.connect("chips_at", func(pt: Vector3) -> void: _burst_chips(pt, Vector3.DOWN, 0.6, sp))
	if p.has_signal("limb_off"):
		p.connect("limb_off", _on_limb_off.bind(sp))
	if p.has_signal("twigs_off"):
		p.connect("twigs_off", _on_twigs_off.bind(sp))


## A limb came off the trunk: a dry crack, the thud of the branch landing, leaves.
func _on_limb_off(point: Vector3, radius: float, piece: Node, sp: String) -> void:
	_play_snap(point, -2.0 + clampf(radius / 0.06, 0.3, 2.0) * 3.0)
	get_tree().create_timer(0.35).timeout.connect(func() -> void:
		_play("tree_thud", point, -10.0 + clampf(radius / 0.06, 0.3, 2.0) * 3.0, 12.0)
		_play("leaves_rustle", point, -4.0, 20.0))
	_burst_chips(point, Vector3.DOWN, 0.8, sp)
	_leaf_burst(point + Vector3.UP * 0.3, int(30 + radius * 600.0), 1.0)
	shake.emit(0.3)
	_hook_piece(piece, sp)


## Twigs struck off: a rustle and a few leaves.
func _on_twigs_off(point: Vector3, count: int, _sp: String) -> void:
	if count <= 0:
		return
	_play("leaves_rustle", point, -6.0 + minf(count, 4) * 1.5, 15.0)
	_play_snap(point, -10.0)
	_leaf_burst(point + Vector3.UP * 0.2, 20 + 15 * count, 0.8)


## A handful of the tree's leaves shaken loose at a point.
func _leaf_burst(at: Vector3, amount: int, radius: float) -> void:
	var l := _leaves.duplicate() as CPUParticles3D
	add_child(l)
	l.global_position = at
	l.emission_sphere_radius = radius
	l.amount = maxi(amount, 8)
	l.emitting = true
	l.finished.connect(l.queue_free)


## The trunk parted under the axe: a dry crack and a thud, chips.
func _on_piece_split(point: Vector3, pieces: Array, sp: String) -> void:
	_play_snap(point, 2.0)
	_play("tree_thud", point, -6.0, 10.0)
	_burst_chips(point, Vector3.DOWN, 1.0, sp)
	shake.emit(0.5)
	for p: Node in pieces:
		_hook_piece(p, sp)


func _on_hit_done(_info: Dictionary, _ft: FellingTree) -> void:
	pass

## moves, not under the strokes; it starts with the last stroke, see _on_fell).
## The last strokes before the fall: only the message (owner, 2026-12-08: the wood groans while it
## moves, not under the strokes; see _fall_creak).
func _on_creak(level: float, _ft: FellingTree) -> void:
	if _creak_cool <= 0.0:
		_creak_cool = 2.5 - level
		message.emit(tr("The tree creaks…") if level < 0.6 else tr("It's about to fall!"))


## The last stroke: the report, and at once the hinge tearing (owner, 2026-12-18: with the
## message you hear the creak, then the fall, blended). The clip of the fall is chosen now, so
## the creak can be its own lead-in: tree_creak_03 + tree_fall_01 and tree_creak_02 +
## tree_fall_02 are consecutive cuts of the same recording (assets/audio/forest/README.md).
func _on_fell(report: Dictionary, ft: FellingTree) -> void:
	message.emit(tr("Timber!"))
	report_ready.emit(report)
	var fall := _choose_fall(ft.fall_estimate)
	var plan := {"fall": fall, "t0": Time.get_ticks_msec(), "lead": null, "lead_len": 0.0}
	_fall_plans[ft.get_instance_id()] = plan
	_creak_waiting(plan, _sound_named("tree_creak", FALL_LEAD.get(_clip_name(fall), "")),
		ft.global_position + Vector3.UP * 1.2)


## A creak while the trunk is still held (the split is being computed): if it ends before the
## trunk moves, the deep groan follows, so there is never a silence after the report.
func _creak_waiting(plan: Dictionary, st: AudioStream, at: Vector3) -> void:
	if st == null:
		return
	var p := _play_stream(st, at, CREAK_DB, 15.0, 0.0)
	if p == null:
		return
	p.pitch_scale = 1.0 # the fall clip keeps its timing: no pitch on the pair
	plan["lead"] = p
	plan["lead_len"] = st.get_length()
	p.finished.connect(func() -> void:
		if _fall_plans.values().has(plan) and plan["lead"] == p \
				and Time.get_ticks_msec() - int(plan["t0"]) < 12000: # never forever
			_creak_waiting(plan, _sound_named("tree_creak", "tree_creak_01"), at))


## Where the crash is in each recording of the fall (seconds): the clip is started so that its
## crash comes when the trunk hits the ground (assets/audio/forest/README.md).
const FALL_CRASH_AT := {"tree_fall_01": 3.3, "tree_fall_02": 1.4, "tree_fall_03": 2.4}
## The creak heard with the report, before each fall clip: the same recording where there is one.
const FALL_LEAD := {"tree_fall_01": "tree_creak_03", "tree_fall_02": "tree_creak_02",
	"tree_fall_03": "tree_creak_03"}
const CREAK_DB := 4.0 ## hinge creak and groan
const FALL_DB := 4.0 ## the fall clip (rustle and crash)
const DUCK_DB := -8.0 ## the creak under the rustle of the fall clip
var _fall_plans := {} ## FellingTree instance id -> {fall, t0, lead, lead_len}


## A fall clip whose crash fits in the expected fall (a random one of those), otherwise the
## one with the shortest lead-in.
func _choose_fall(t_fall: float) -> AudioStream:
	var fits: Array = []
	var best: AudioStream = null
	for st: AudioStream in _sounds.get("tree_fall", []):
		var at: float = FALL_CRASH_AT.get(_clip_name(st), 2.0)
		if at <= t_fall:
			fits.append(st)
		if best == null or at < float(FALL_CRASH_AT.get(_clip_name(best), 2.0)):
			best = st
	return (fits.pick_random() as AudioStream) if not fits.is_empty() else best


func _clip_name(st: AudioStream) -> String:
	return st.resource_path.get_file().get_basename() if st != null else ""


func _sound_named(group: String, clip: String) -> AudioStream:
	for st: AudioStream in _sounds.get(group, []):
		if _clip_name(st) == clip:
			return st
	return null


## The trunk starts moving (the split is ready): t_land seconds to the ground.
##  - the fall clip starts so that its crash lands with the trunk;
##  - if the creak of the report ends before the fall clip, the deep groan (tree_creak_01)
##    fills the gap;
##  - from when the fall clip comes in, creak and groan go down under its rustle and fade out
##    just before the crash.
func _on_fall_started(t_land: float, ft: FellingTree) -> void:
	var base := ft.global_position + Vector3.UP * 1.2
	_play("leaves_rustle", ft.global_position + Vector3.UP * ft.tree_height * 0.6, 0.0, 30.0)
	var id := ft.get_instance_id()
	var plan: Dictionary = _fall_plans.get(id, {})
	_fall_plans.erase(id)
	if plan.is_empty():
		plan = {"fall": _choose_fall(t_land), "t0": Time.get_ticks_msec(), "lead": null, "lead_len": 0.0}
	var fall: AudioStream = plan["fall"]
	var crash_at: float = FALL_CRASH_AT.get(_clip_name(fall), 2.0)
	var fall_in := t_land - crash_at # from now, when the fall clip starts
	var stop_at := maxf(t_land - 0.15, 0.3) # creak and groan gone just before the crash
	print("FELL SOUND: creak %s (%.2f s in), fall %s from %.2f s, crash at %.2f s" % [
		_clip_name((plan["lead"] as AudioStreamPlayer3D).stream) if is_instance_valid(plan["lead"]) else "-",
		(Time.get_ticks_msec() - int(plan["t0"])) / 1000.0, _clip_name(fall), fall_in, t_land])
	# the creak of the report: down under the fall clip, out before the crash
	var lead_v: Variant = plan["lead"] # freed if it already ended (long split)
	var lead_left := 0.0
	if is_instance_valid(lead_v) and (lead_v as AudioStreamPlayer3D).playing:
		var lead := lead_v as AudioStreamPlayer3D
		lead_left = float(plan["lead_len"]) - lead.get_playback_position()
		_creak_envelope(lead, CREAK_DB, fall_in, stop_at)
	# the groan from the end of that creak (a little overlap) to the crash
	var groan := _sound_named("tree_creak", "tree_creak_01")
	if groan != null:
		var start := maxf(lead_left - 0.4, 0.0)
		while start < stop_at - 0.3:
			get_tree().create_timer(start, false).timeout.connect(
				_groan_segment.bind(groan, base, fall_in - start, stop_at - start, start == 0.0 and lead_left <= 0.0))
			start += maxf(groan.get_length() - 0.4, 0.5)
	if fall == null:
		return
	if fall_in < 0.0:
		# shorter fall than the clip's lead-in: start into the clip, faded in
		var p := _play_stream(fall, base + Vector3.UP * 4.0, FALL_DB, 40.0, -fall_in)
		if p != null:
			p.pitch_scale = 1.0
			p.volume_db = FALL_DB - 24.0
			p.create_tween().tween_property(p, "volume_db", FALL_DB, 0.3)
	else:
		get_tree().create_timer(fall_in, false).timeout.connect(func() -> void:
			if is_instance_valid(ft):
				var p := _play_stream(fall, ft.impact_point if ft.impact_point != Vector3.ZERO else base, FALL_DB, 40.0, 0.0)
				if p != null:
					p.pitch_scale = 1.0)


## One clip of the fall groan; duck_in and until are counted from its start.
func _groan_segment(st: AudioStream, at: Vector3, duck_in: float, until: float, fade_in: bool) -> void:
	var p := _play_stream(st, at, CREAK_DB, 12.0, 0.0)
	if p != null:
		_creak_envelope(p, CREAK_DB, duck_in, until, fade_in)


## Volume of a creak or groan: optional short fade in, down by DUCK_DB (over 0.6 s) when the
## fall clip comes in `duck_in` seconds from now, faded out at `until`.
func _creak_envelope(p: AudioStreamPlayer3D, db: float, duck_in: float, until: float, fade_in := false) -> void:
	var tw := p.create_tween()
	var t := 0.0
	var vol := db
	if duck_in <= 0.0:
		vol = db + DUCK_DB
	if fade_in:
		p.volume_db = vol - 20.0
		tw.tween_property(p, "volume_db", vol, 0.25)
		t = 0.25
	else:
		p.volume_db = vol
	if duck_in > t and duck_in < until - 0.25:
		tw.tween_interval(duck_in - t)
		tw.tween_property(p, "volume_db", db + DUCK_DB, 0.6)
		t = duck_in + 0.6
	var end := maxf(until - 0.25, t)
	if end < float(p.stream.get_length()) - p.get_playback_position():
		if end > t:
			tw.tween_interval(end - t)
		tw.tween_property(p, "volume_db", -40.0, 0.25)
		tw.tween_callback(p.queue_free)
	elif t == 0.0: # nothing to animate
		tw.kill()


## A branch the tree came down on snapped: a dry crack and a few leaves.
func _on_branch_broke(point: Vector3, radius: float, _ft: FellingTree) -> void:
	_play_snap(point, -4.0 + clampf(radius / 0.1, 0.2, 1.5) * 6.0)
	var l := _leaves.duplicate() as CPUParticles3D
	add_child(l)
	l.global_position = point + Vector3.UP * 0.5
	l.emission_sphere_radius = 1.2
	l.amount = int(40 + radius * 400.0)
	l.emitting = true
	l.finished.connect(l.queue_free)


## A short dry crack: half a second of the snapping recording, faded out.
func _play_snap(at: Vector3, db: float) -> void:
	var list: Array = _sounds.get("tree_creak", [])
	if list.is_empty():
		return
	var st: AudioStream = list[mini(1, list.size() - 1)] # tree_creak_02: dry snaps
	var p := _play_stream(st, at, db, 25.0, randf_range(0.0, 2.2))
	if p != null:
		var tw := p.create_tween()
		tw.tween_interval(0.35)
		tw.tween_property(p, "volume_db", db - 40.0, 0.25)
		tw.tween_callback(p.queue_free)


## The crash: deep thud, breaking branches, leaves and dust; the view
## shakes more the closer you are.
func _on_landed(strength: float, ft: FellingTree) -> void:
	var at := ft.impact_point
	var dist := _cam.global_position.distance_to(at)
	var near_k := clampf(1.3 - dist / 30.0, 0.35, 1.3)
	# a bigger tree: louder, longer, more cracks and more leaves (k ~ 1 for an adult beech of
	# ~600 kg of trunk; the biggest oaks and spruces ~1.5-2)
	var k := clampf(ft.mass_kg / 600.0, 0.3, 2.5)
	var kdb := linear_to_db(k) * 0.8
	_play("tree_thud", at, 7.0 + kdb, 40.0 + 10.0 * k)
	_play("leaves_rustle", at, 4.0 + kdb * 0.5, 30.0)
	_flat_thump(near_k * strength * sqrt(k))
	shake.emit((0.8 + strength * 0.9) * near_k * clampf(sqrt(k), 0.6, 1.4))
	# branches cracking under the crown, spread over the next second
	var cracks := int(round(2.0 + 3.0 * k))
	for i in cracks:
		var pt := at + Vector3(randf_range(-1.0, 1.0), 0.3, randf_range(-1.0, 1.0)) * ft.crown_radius * 0.6
		get_tree().create_timer(randf_range(0.02, 0.9)).timeout.connect(_play_snap.bind(pt, -2.0 + kdb))
	_leaf_mat.albedo_color = LEAF_COLORS.get(ft.species, Color(0.82, 0.45, 0.14))
	_leaves.emission_sphere_radius = ft.crown_radius * 0.7
	_leaves.global_position = at + Vector3.UP * 1.5
	_leaves.amount = int(160 + 220 * k)
	_leaves.restart()
	# a second wave: leaves shaken loose drift down from higher up a moment later
	var l2 := _leaves.duplicate() as CPUParticles3D
	add_child(l2)
	l2.global_position = at + Vector3.UP * (2.5 + ft.crown_radius * 0.3)
	l2.emission_sphere_radius = ft.crown_radius * 0.8
	l2.amount = int(80 + 140 * k)
	l2.initial_velocity_max = 1.0
	get_tree().create_timer(0.6).timeout.connect(func() -> void:
		if is_instance_valid(l2):
			l2.emitting = true)
	l2.finished.connect(l2.queue_free)
	_dust.global_position = at
	_dust.emission_sphere_radius = 1.5 + 1.2 * k
	_dust.amount = int(30 + 30 * k)
	_dust.restart()
	var cols: Array = FellingTree.WOOD_COLORS.get(ft.species, FellingTree.WOOD_COLORS["beech"])
	_burst_chips(at, Vector3.DOWN, 1.0, ft.species)
	if cols.is_empty():
		return


## A tree hit squarely by the falling trunk: snapping branches and leaves.
func _on_tree_hit(point: Vector3, strength: float) -> void:
	_play("tree_creak", point, -2.0 + strength * 4.0, 30.0)
	_play("leaves_rustle", point, -2.0, 25.0)
	var l := _leaves.duplicate() as CPUParticles3D
	add_child(l)
	l.global_position = point
	l.amount = int(60 * strength) + 20
	l.emitting = true
	l.finished.connect(l.queue_free)


## The thud "in the chest": a non-positional part, so the impact is heard even
## if the point is far away or covered (volume based on distance).
func _flat_thump(k: float) -> void:
	if not _sounds.has("tree_thud"):
		return
	var list: Array = _sounds["tree_thud"]
	var pl := AudioStreamPlayer.new()
	pl.stream = list[randi() % list.size()]
	pl.volume_db = linear_to_db(clampf(k, 0.05, 1.3)) - 2.0
	pl.pitch_scale = 0.85
	add_child(pl)
	pl.play()
	pl.finished.connect(pl.queue_free)


# --- Effects --------------------------------------------------------------------------

func _make_marker() -> void:
	_marker = MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.13, 0.0035, 0.0035)
	_marker.mesh = bm
	_marker_mat = StandardMaterial3D.new()
	_marker_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_marker_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_marker_mat.albedo_color = Color(1.0, 0.97, 0.88, 0.75)
	_marker_mat.no_depth_test = false
	_marker.material_override = _marker_mat
	_marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_marker.top_level = true
	add_child(_marker)


func _place_marker(point: Vector3, swing: Vector3, tilt_deg: float, ok: bool) -> void:
	var e := Vector3.UP.cross(swing).normalized()
	var t := (swing * cos(deg_to_rad(tilt_deg)) - Vector3.UP * sin(deg_to_rad(tilt_deg))).normalized()
	var n := t.cross(e).normalized()
	if n.y < 0.0:
		n = -n
	_marker.global_transform = Transform3D(Basis(e, n, e.cross(n)), point - swing * 0.004)
	_marker.visible = true
	_marker_mat.albedo_color = Color(1.0, 0.97, 0.88, 0.75) if ok else Color(1.0, 0.35, 0.25, 0.7)


func _make_particles() -> void:
	_chips = CPUParticles3D.new()
	_chips.top_level = true
	_chips.emitting = false
	_chips.one_shot = true
	_chips.amount = 14
	_chips.lifetime = 1.4
	_chips.explosiveness = 0.95
	var cm := BoxMesh.new()
	cm.size = Vector3(0.028, 0.004, 0.016)
	_chip_mat = StandardMaterial3D.new()
	_chip_mat.albedo_color = Color(0.88, 0.76, 0.6)
	_chip_mat.roughness = 0.8
	cm.material = _chip_mat
	_chips.mesh = cm
	_chips.spread = 38.0
	_chips.initial_velocity_min = 1.4
	_chips.initial_velocity_max = 3.6
	_chips.gravity = Vector3(0, -9.8, 0)
	_chips.angular_velocity_min = -720.0
	_chips.angular_velocity_max = 720.0
	_chips.particle_flag_rotate_y = true
	_chips.scale_amount_min = 0.5
	_chips.scale_amount_max = 1.4
	add_child(_chips)
	_leaves = CPUParticles3D.new()
	_leaves.top_level = true
	_leaves.emitting = false
	_leaves.one_shot = true
	_leaves.amount = 90
	_leaves.lifetime = 5.0
	_leaves.explosiveness = 0.8
	_leaves.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	_leaves.emission_sphere_radius = 4.0
	var lm := QuadMesh.new()
	lm.size = Vector2(0.06, 0.05)
	var lmat := StandardMaterial3D.new()
	_leaf_mat = lmat
	lmat.albedo_color = Color(0.82, 0.45, 0.14)
	lmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	lm.material = lmat
	_leaves.mesh = lm
	_leaves.direction = Vector3.UP
	_leaves.spread = 80.0
	_leaves.initial_velocity_min = 0.5
	_leaves.initial_velocity_max = 2.5
	_leaves.gravity = Vector3(0.3, -1.2, 0.2)
	_leaves.damping_min = 0.6
	_leaves.damping_max = 1.4
	_leaves.angular_velocity_min = -200.0
	_leaves.angular_velocity_max = 200.0
	_leaves.color = Color(1, 1, 1)
	_leaves.color_initial_ramp = _leaf_ramp()
	add_child(_leaves)
	# dust and crumbs of dry leaves raised by the impact
	_dust = CPUParticles3D.new()
	_dust.top_level = true
	_dust.emitting = false
	_dust.one_shot = true
	_dust.amount = 40
	_dust.lifetime = 2.6
	_dust.explosiveness = 0.9
	_dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	_dust.emission_sphere_radius = 2.5
	var dm := QuadMesh.new()
	dm.size = Vector2(0.9, 0.9)
	var dmat := StandardMaterial3D.new()
	dmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dmat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	dmat.vertex_color_use_as_albedo = true
	dm.material = dmat
	_dust.mesh = dm
	_dust.direction = Vector3.UP
	_dust.spread = 70.0
	_dust.initial_velocity_min = 0.4
	_dust.initial_velocity_max = 1.6
	_dust.gravity = Vector3(0.0, 0.15, 0.0)
	_dust.damping_min = 0.8
	_dust.damping_max = 1.6
	_dust.scale_amount_min = 0.8
	_dust.scale_amount_max = 2.2
	var g := Gradient.new()
	g.set_color(0, Color(0.42, 0.33, 0.24, 0.35))
	g.set_color(1, Color(0.42, 0.33, 0.24, 0.0))
	_dust.color_ramp = g
	add_child(_dust)


func _burst_chips(point: Vector3, swing: Vector3, pw: float, sp: String) -> void:
	var cols: Array = FellingTree.WOOD_COLORS.get(sp, FellingTree.WOOD_COLORS["beech"])
	_chip_mat.albedo_color = cols[0]
	_chips.global_position = point - swing * 0.02
	_chips.direction = (-swing + Vector3.UP * 0.5).normalized()
	_chips.amount = int(lerpf(5.0, 16.0, pw))
	_chips.restart()


func _load_sounds() -> void:
	if not DirAccess.dir_exists_absolute(SOUND_DIR):
		return
	for f in DirAccess.get_files_at(SOUND_DIR):
		var name := f.trim_suffix(".import")
		if not name.ends_with(".wav") and not name.ends_with(".ogg"):
			continue
		var key := name.get_basename()
		# axe_hit_03 -> axe_hit
		var parts := key.rsplit("_", true, 1)
		if parts.size() == 2 and parts[1].is_valid_int():
			key = parts[0]
		if not _sounds.has(key):
			_sounds[key] = []
		var st: AudioStream = load(SOUND_DIR + name)
		if st != null and not (_sounds[key] as Array).has(st):
			_sounds[key].append(st)
	_audio = AudioStreamPlayer3D.new()
	_audio.top_level = true
	_audio.max_polyphony = 4
	_audio.unit_size = 6.0
	add_child(_audio)


func _play(key: String, at: Vector3, db: float, unit := 8.0) -> void:
	if _audio == null or not _sounds.has(key):
		return
	var list: Array = _sounds[key]
	if list.is_empty():
		return
	_play_stream(list[randi() % list.size()], at, db, unit, 0.0)


func _play_stream(st: AudioStream, at: Vector3, db: float, unit: float, from: float) -> AudioStreamPlayer3D:
	if _audio == null or st == null:
		return null
	var p := AudioStreamPlayer3D.new()
	p.stream = st
	p.volume_db = db
	p.pitch_scale = randf_range(0.94, 1.06)
	p.unit_size = unit
	p.top_level = true
	add_child(p)
	p.global_position = at
	p.play(from)
	p.finished.connect(p.queue_free)
	return p


# --- Interface: strike power and tilt -------------------------------------------

func _make_ui() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	_ui = Control.new()
	_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.draw.connect(_draw_ui)
	layer.add_child(_ui)


func _draw_ui() -> void:
	var sz := _ui.size
	var c := sz * 0.5
	var font := ThemeDB.fallback_font
	# side of the hit and blade tilt: a small dash that turns (the blade seen
	# edge-on) with a little arrow on the side the hit comes from
	var a := deg_to_rad(_tilt_shown) * (1.0 if _side_shown >= 0.0 else -1.0)
	var d := Vector2(cos(a), sin(a)) * 14.0
	var lc := Color(1, 1, 1, 0.55 if not _rmb else 0.9)
	var o := c + Vector2(0, 30)
	_ui.draw_line(o - d, o + d, lc, 2.0, true)
	var sx := 24.0 * signf(_side_shown if _side_shown != 0.0 else 1.0)
	_ui.draw_line(o + Vector2(sx, 0), o + Vector2(sx * 0.55, 0), lc, 2.0, true)
	_ui.draw_line(o + Vector2(sx * 0.55, 0), o + Vector2(sx * 0.75, -5), lc, 2.0, true)
	_ui.draw_line(o + Vector2(sx * 0.55, 0), o + Vector2(sx * 0.75, 5), lc, 2.0, true)
	if _target_msg != "" and state == "idle":
		_ui.draw_string(font, c + Vector2(22, -14), tr(_target_msg), HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1, 1, 1, 0.8))
	if state == "charging":
		# power bar: fills as the axe is raised, green in the sweet spot
		var w := 110.0
		var r := Rect2(c + Vector2(-w * 0.5, 46), Vector2(w, 6))
		_ui.draw_rect(r, Color(0, 0, 0, 0.35))
		_ui.draw_rect(Rect2(r.position + Vector2(w * 0.72, 0), Vector2(w * 0.23, 6)), Color(0.5, 0.8, 0.4, 0.35))
		var col := Color(0.55, 0.85, 0.45, 0.9) if power > 0.72 and power < 0.95 else Color(1, 0.95, 0.85, 0.85)
		_ui.draw_rect(Rect2(r.position, Vector2(w * power, 6)), col)
