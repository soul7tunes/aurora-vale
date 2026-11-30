class_name TouchControls
extends Control
# TouchControls — FIX-20, Phase A. One centralized touch system for
# the whole game, replacing the old per-Control gui_input joystick.
# Free Fire-style, adapted to AURORA VALE:
#
# * FIXED joystick: the base never moves. It sits at a fixed home in
#   the bottom safe area of the move side (left by default, mirrored
#   by the Controls side setting). The touch CAPTURE region is the
#   whole bottom of the move side, so a thumb landing anywhere there
#   starts a drag — the old fixed base only registered touches that
#   started ON its 160 px circle, which is why on a real phone it
#   felt like it "only goes forward". The knob follows the finger
#   direction from the fixed centre, clamped to the ring radius, and
#   returns smoothly to centre on release. Input strength is the
#   knob offset / radius (0..1), not binary ON/OFF.
# * CAMERA look area: the opposite half of the screen. A drag there
#   rotates the camera (yaw + pitch, sensitivity + invert from
#   Settings). It works simultaneously with the joystick because
#   touches are tracked independently by their touch index — releasing
#   one finger never cancels the other.
# * BUTTONS: touch buttons are normal Button Controls sitting on top
#   of this node. A touch that starts on a button is left alone
#   (the button gets it); a touch anywhere else in the move/camera
#   regions is claimed here and never reaches a button or the camera
#   twice. Camera drags never start from a button press.
#
# This node handles _input directly (not gui_input): gui_input only
# fires for touches that start ON the control, and a full-screen
# control with mouse_filter STOP would swallow the buttons. _input
# sees every touch first, so the index tracking is exact.

var main_ref: AuroraMain
var rig: CameraRig

var _joy_touch_index: int = -1
var _cam_touch_index: int = -1
var _cam_last_pos: Vector2 = Vector2.ZERO
var _mouse_joy_active: bool = false
var _joystick_base: Control
var _joystick_knob: Control
var _move_label: Label
var _joy_home: Vector2 = Vector2(150, 570)
var _joy_radius: float = 56.0
var _joy_knob_home: Vector2 = Vector2.ZERO
var _knob_returning: bool = false
var _blocking: Array = []

func setup(main_node: AuroraMain, camera_rig: CameraRig) -> void:
	main_ref = main_node
	rig = camera_rig
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_joystick_visual()

func _build_joystick_visual() -> void:
	_joystick_base = Control.new()
	_joystick_base.name = "JoystickBase"
	_joystick_base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# FIX-21: the joystick is CIRCULAR now. FIX-20 drew it with
	# ColorRects — literal squares (grey box + white box, as the
	# user's screenshots show). A Panel with a StyleBoxFlat whose
	# corner radius is half the size renders as a true circle; the
	# ring is a border-only circle, the knob a solid one. Radii are
	# re-applied in apply_layout() when the size setting changes.
	var ring := Panel.new()
	ring.name = "Ring"
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ring_style := StyleBoxFlat.new()
	ring_style.bg_color = Color(0, 0, 0, 0.35)
	ring_style.border_color = Color(1, 1, 1, 0.55)
	ring_style.set_border_width_all(3)
	ring_style.set_corner_radius_all(70)
	ring.add_theme_stylebox_override("panel", ring_style)
	ring.set_anchors_preset(Control.PRESET_FULL_RECT)
	_joystick_base.add_child(ring)
	_joystick_knob = Panel.new()
	_joystick_knob.name = "Knob"
	_joystick_knob.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var knob_style := StyleBoxFlat.new()
	knob_style.bg_color = Color(1, 1, 1, 0.75)
	knob_style.set_corner_radius_all(32)
	_joystick_knob.add_theme_stylebox_override("panel", knob_style)
	_joystick_base.add_child(_joystick_knob)
	var move_label := Label.new()
	move_label.text = "MOVE"
	move_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	move_label.add_theme_font_size_override("font_size", 14)
	move_label.add_theme_color_override("font_color", Color(1, 1, 1, 0.9))
	move_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	move_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_move_label = move_label
	_joystick_base.add_child(move_label)
	add_child(_joystick_base)

# FIX-21: the joystick visual is hidden while driving (unless the
# joystick steering mode is on) — in FIX-20 the grey MOVE square
# sat behind the steer buttons in the driving HUD.
func set_joystick_visible(v: bool) -> void:
	if _joystick_base != null:
		_joystick_base.visible = v

# The controls UIManager must NOT steal: touch buttons, the HUD pause
# button and the minimap. Anything else (labels, panels) is inert —
# a camera drag starting on one is fine. Untyped Array on purpose:
# a caller passing a plain Array literal to an Array[Control]
# parameter is a runtime type error in GDScript 4.
func set_blocking_controls(controls: Array) -> void:
	_blocking = controls

func _point_on_blocking_control(pos: Vector2) -> bool:
	for c in _blocking:
		if c is Control and c.visible and (c as Control).get_global_rect().has_point(pos):
			return true
	return false

# FIX-21 joystick metrics by size setting: [base px, radius, knob px].
# Spec §5 starting point: ~120-150 logical-px visible diameter.
func _joy_metrics() -> Array:
	match Settings.joystick_size:
		Settings.JoySize.SMALL:
			return [120.0, 44.0, 48.0]
		Settings.JoySize.LARGE:
			return [160.0, 60.0, 64.0]
		_:
			return [140.0, 52.0, 56.0]

# The FIXED home of the joystick base, from the viewport size so it
# stays in the safe area on any aspect ratio or resolution. Falls
# back to the 1280x720 design size if the node is not in the tree
# yet (layout runs before add_child in _build_touch).
func joystick_home() -> Vector2:
	var vp := _viewport_size()
	var m := _joy_metrics()
	var half: float = m[0] * 0.5
	var margin := 28.0
	var y := vp.y - half - margin
	if Settings.controls_side == Settings.ControlsSide.RIGHT:
		return Vector2(vp.x - half - margin, y)
	return Vector2(half + margin, y)

func apply_layout() -> void:
	var m := _joy_metrics()
	var base_px: float = m[0]
	var knob_px: float = m[2]
	_joy_radius = m[1]
	_joy_home = joystick_home()
	_joystick_base.size = Vector2(base_px, base_px)
	_joystick_base.position = _joy_home - Vector2(base_px, base_px) * 0.5
	_joystick_knob.size = Vector2(knob_px, knob_px)
	_joy_knob_home = Vector2(base_px - knob_px, base_px - knob_px) * 0.5
	_joystick_knob.position = _joy_knob_home
	# Keep the circles circular at every size: corner radius is half
	# the control's size (a square Panel with radius = half renders
	# as a circle).
	var ring := _joystick_base.get_node_or_null("Ring") as Panel
	if ring != null:
		var rs := ring.get_theme_stylebox("panel") as StyleBoxFlat
		if rs != null:
			rs.set_corner_radius_all(int(base_px * 0.5))
	var knob := _joystick_knob as Panel
	if knob != null:
		var ks := knob.get_theme_stylebox("panel") as StyleBoxFlat
		if ks != null:
			ks.set_corner_radius_all(int(knob_px * 0.5))
	# MOVE label sits just below the ring, centred, sized to the base.
	if _move_label != null:
		_move_label.position = Vector2(-base_px * 0.5, 6)
		_move_label.size = Vector2(base_px, 20)

func _viewport_size() -> Vector2:
	var viewport := get_viewport()
	if viewport == null:
		return Vector2(1280, 720)
	return viewport.get_visible_rect().size

# Move side = the half the joystick lives on. The joystick capture
# region is the bottom 65% of that half (the top holds the minimap /
# objective, which must never start a move). The camera region is the
# other half, full height.
func _in_joystick_region(pos: Vector2) -> bool:
	var vp := _viewport_size()
	if pos.y < vp.y * 0.35:
		return false
	if Settings.controls_side == Settings.ControlsSide.RIGHT:
		return pos.x > vp.x * 0.5
	return pos.x < vp.x * 0.5

func _in_camera_region(pos: Vector2) -> bool:
	var vp := _viewport_size()
	if Settings.controls_side == Settings.ControlsSide.RIGHT:
		return pos.x < vp.x * 0.5
	return pos.x > vp.x * 0.5

func _joystick_active() -> bool:
	return _joy_touch_index >= 0 or _mouse_joy_active

func _start_joystick_touch(index: int) -> void:
	_joy_touch_index = index
	_knob_returning = false

func _release_joystick() -> void:
	_joy_touch_index = -1
	_mouse_joy_active = false
	_knob_returning = true
	Game.touch_move = Vector2.ZERO
	Game.touch_steer = 0.0

func _update_joystick_knob(pos: Vector2) -> void:
	var offset := (pos - _joy_home).limit_length(_joy_radius)
	_joystick_knob.position = _joy_knob_home + offset
	var v := offset / _joy_radius
	Game.touch_move = Vector2(v.x, v.y)
	Game.touch_steer = v.x

func _input(event: InputEvent) -> void:
	if Game.state != Game.State.PLAYING or main_ref == null:
		return
	# FIX-21: the camera look area is live on foot AND while driving
	# (any steering mode) — looking around must never steer the
	# vehicle. In FIX-20 the gate below returned early while driving
	# unless steering was Joystick mode, so the camera drag was dead
	# in the default Buttons configuration. The JOYSTICK is live on
	# foot / while interacting, and while driving only in
	# joystick-steering mode. During enter/exit transitions both
	# stay dead.
	var driving := Game.control_mode == Game.ControlMode.IN_VEHICLE
	var on_foot := Game.control_mode == Game.ControlMode.ON_FOOT or Game.control_mode == Game.ControlMode.INTERACTING
	var joy_live := on_foot or (driving and Settings.steering_mode == Settings.Steering.JOYSTICK)
	var cam_live := on_foot or driving
	if not joy_live and not cam_live:
		return
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			if _point_on_blocking_control(st.position):
				return
			if joy_live and _joy_touch_index < 0 and _in_joystick_region(st.position):
				_start_joystick_touch(st.index)
				_update_joystick_knob(st.position)
				accept_event()
			elif cam_live and _cam_touch_index < 0 and _in_camera_region(st.position):
				_cam_touch_index = st.index
				_cam_last_pos = st.position
				accept_event()
		else:
			if st.index == _joy_touch_index:
				_release_joystick()
				accept_event()
			elif st.index == _cam_touch_index:
				_cam_touch_index = -1
				accept_event()
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if sd.index == _joy_touch_index:
			_update_joystick_knob(sd.position)
			accept_event()
		elif sd.index == _cam_touch_index:
			var s := 0.006 * Settings.camera_sensitivity
			var inv := -1.0 if Settings.invert_y else 1.0
			rig.add_look(sd.relative.x * s, sd.relative.y * s * inv)
			_cam_last_pos = sd.position
			accept_event()
	elif event is InputEventMouseButton:
		# Desktop / editor testing: left-drag in the joystick region
		# drives the joystick; the captured mouse still orbits the
		# camera via Main._unhandled_input.
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if mb.pressed:
			if _point_on_blocking_control(mb.position):
				return
			if joy_live and _in_joystick_region(mb.position):
				_mouse_joy_active = true
				_knob_returning = false
				_update_joystick_knob(mb.position)
				accept_event()
		else:
			if _mouse_joy_active:
				_release_joystick()
				accept_event()
	elif event is InputEventMouseMotion and _mouse_joy_active:
		var mm := event as InputEventMouseMotion
		_update_joystick_knob(mm.position)
		accept_event()

func _process(delta: float) -> void:
	# Smooth return of the knob to centre after release (spec §1).
	if _knob_returning and _joystick_knob != null:
		_joystick_knob.position = _joystick_knob.position.lerp(_joy_knob_home, 1.0 - exp(-12.0 * delta))
		if _joystick_knob.position.distance_to(_joy_knob_home) < 0.5:
			_joystick_knob.position = _joy_knob_home
			_knob_returning = false
