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
var ui_ref: UIManager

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
# FIX-22 steering wheel (Mode B). Same home as the joystick (the
# left safe area) — while driving in wheel mode the joystick is
# hidden, so the wheel takes its place. Angle 0 = centred; the
# marker dot at the top of the wheel shows the rotation.
var _wheel_base: Control
var _wheel_marker: Control
var _wheel_touch_index: int = -1
var _mouse_wheel_active: bool = false
var _wheel_angle: float = 0.0
var _wheel_grab_angle: float = 0.0
var _wheel_angle_at_grab: float = 0.0
var _wheel_returning: bool = false
const WHEEL_LIMIT := 2.35  # ~135 degrees of visual rotation = full lock
const WHEEL_RETURN_SPEED := 3.5  # rad/s back to centre on release
# FIX-22 HUD edit mode: dragging a touch control to reposition it.
var _edit_touch_index: int = -1
var _edit_mouse_active: bool = false
var _edit_id: String = ""
var _edit_grab_offset: Vector2 = Vector2.ZERO

func setup(main_node: AuroraMain, camera_rig: CameraRig) -> void:
	main_ref = main_node
	rig = camera_rig
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_joystick_visual()
	_build_wheel_visual()

func set_ui_ref(ui: UIManager) -> void:
	ui_ref = ui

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

# FIX-22: the steering wheel visual — a ring with a marker dot at
# the top that rotates with the steering angle, plus a centre hub.
# Same construction as the joystick (Panel + StyleBoxFlat circles),
# so it renders as true circles, not squares.
func _build_wheel_visual() -> void:
	_wheel_base = Control.new()
	_wheel_base.name = "WheelBase"
	_wheel_base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ring := Panel.new()
	ring.name = "Ring"
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ring_style := StyleBoxFlat.new()
	ring_style.bg_color = Color(0, 0, 0, 0.35)
	ring_style.border_color = Color(1, 1, 1, 0.55)
	ring_style.set_border_width_all(3)
	ring_style.set_corner_radius_all(75)
	ring.add_theme_stylebox_override("panel", ring_style)
	ring.set_anchors_preset(Control.PRESET_FULL_RECT)
	_wheel_base.add_child(ring)
	# Spokes: two thin bars through the hub so the rotation reads
	# even without the marker dot.
	for rot_deg in [0.0, 90.0]:
		var spoke := Panel.new()
		spoke.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var ss := StyleBoxFlat.new()
		ss.bg_color = Color(1, 1, 1, 0.35)
		spoke.add_theme_stylebox_override("panel", ss)
		spoke.set_anchors_preset(Control.PRESET_CENTER)
		spoke.rotation = deg_to_rad(rot_deg)
		spoke.name = "Spoke%d" % int(rot_deg)
		_wheel_base.add_child(spoke)
	_wheel_marker = Panel.new()
	_wheel_marker.name = "Marker"
	_wheel_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ms := StyleBoxFlat.new()
	ms.bg_color = Color(1.0, 0.8, 0.2, 0.95)
	ms.set_corner_radius_all(12)
	_wheel_marker.add_theme_stylebox_override("panel", ms)
	_wheel_base.add_child(_wheel_marker)
	var hub := Panel.new()
	hub.name = "Hub"
	hub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var hs := StyleBoxFlat.new()
	hs.bg_color = Color(1, 1, 1, 0.6)
	hs.set_corner_radius_all(14)
	hub.add_theme_stylebox_override("panel", hs)
	hub.set_anchors_preset(Control.PRESET_CENTER)
	_wheel_base.add_child(hub)
	_wheel_base.visible = false
	add_child(_wheel_base)

func set_wheel_visible(v: bool) -> void:
	if _wheel_base != null:
		_wheel_base.visible = v

# FIX-21: the joystick visual is hidden while driving (unless the
# joystick steering mode is on) — in FIX-20 the grey MOVE square
# sat behind the steer buttons in the driving HUD.
func set_joystick_visible(v: bool) -> void:
	if _joystick_base != null:
		_joystick_base.visible = v

func joystick_rect() -> Rect2:
	if _joystick_base == null or not _joystick_base.visible:
		return Rect2()
	return _joystick_base.get_global_rect()

func wheel_rect() -> Rect2:
	if _wheel_base == null or not _wheel_base.visible:
		return Rect2()
	return _wheel_base.get_global_rect()

# FIX-22 wheel metrics [base px, orbit px, marker px] — scaled by
# the HUD scale setting, like the joystick metrics below.
func _wheel_metrics() -> Array:
	var s := Settings.hud_scale
	return [150.0 * s, 55.0 * s, 24.0 * s]

func _update_wheel_visual() -> void:
	if _wheel_base == null:
		return
	var m := _wheel_metrics()
	var base_px: float = m[0]
	var orbit_px: float = m[1]
	var marker_px: float = m[2]
	# Marker at the top of the wheel when centred; rotates with the
	# steering angle (clockwise = steer right = positive steer).
	var dir := Vector2(sin(_wheel_angle), -cos(_wheel_angle))
	_wheel_marker.size = Vector2(marker_px, marker_px)
	_wheel_marker.position = Vector2(base_px, base_px) * 0.5 + dir * orbit_px - Vector2(marker_px, marker_px) * 0.5
	# Spokes rotate with the wheel so the whole wheel reads as turning.
	for deg in [0.0, 90.0]:
		var spoke := _wheel_base.get_node_or_null("Spoke%d" % int(deg)) as Panel
		if spoke != null:
			spoke.size = Vector2(base_px * 0.78, 6.0)
			spoke.position = Vector2(base_px * 0.11, base_px * 0.5 - 3.0)
			spoke.rotation = deg_to_rad(deg) + _wheel_angle
	var hub := _wheel_base.get_node_or_null("Hub") as Panel
	if hub != null:
		hub.size = Vector2(28.0, 28.0)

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
# FIX-22: multiplied by the HUD scale setting.
func _joy_metrics() -> Array:
	var s := Settings.hud_scale
	match Settings.joystick_size:
		Settings.JoySize.SMALL:
			return [120.0 * s, 44.0 * s, 48.0 * s]
		Settings.JoySize.LARGE:
			return [160.0 * s, 60.0 * s, 64.0 * s]
		_:
			return [140.0 * s, 52.0 * s, 56.0 * s]

# The FIXED home of the joystick base, from the viewport size so it
# stays in the safe area on any aspect ratio or resolution. Falls
# back to the 1280x720 design size if the node is not in the tree
# yet (layout runs before add_child in _build_touch).
# FIX-22: the HUD customization offset moves it, clamped so the base
# never leaves the screen.
func joystick_home() -> Vector2:
	var vp := _viewport_size()
	var m := _joy_metrics()
	var half: float = m[0] * 0.5
	var margin := 28.0
	var y := vp.y - half - margin
	var home: Vector2
	if Settings.controls_side == Settings.ControlsSide.RIGHT:
		home = Vector2(vp.x - half - margin, y)
	else:
		home = Vector2(half + margin, y)
	home += Settings.hud_offset("joystick")
	home.x = clampf(home.x, half + 8.0, vp.x - half - 8.0)
	home.y = clampf(home.y, half + 8.0, vp.y - half - 8.0)
	return home

# The steering wheel shares the joystick's home (same left safe
# area) — while driving in wheel mode the joystick is hidden, so the
# wheel takes its place. The HUD offset moves both together.
func wheel_home() -> Vector2:
	return joystick_home()

func _in_wheel_region(pos: Vector2) -> bool:
	return pos.distance_to(wheel_home()) <= _wheel_metrics()[0] * 0.5 + 25.0

func _start_wheel_touch(index: int, pos: Vector2) -> void:
	_wheel_touch_index = index
	_wheel_returning = false
	_wheel_grab_angle = atan2(pos.y - wheel_home().y, pos.x - wheel_home().x)
	_wheel_angle_at_grab = _wheel_angle

func _update_wheel(pos: Vector2) -> void:
	var c := wheel_home()
	var a := atan2(pos.y - c.y, pos.x - c.x)
	# Delta from the grab angle (wrapped) — the wheel never jumps
	# to the finger's absolute angle when the touch begins.
	var delta := wrapf(a - _wheel_grab_angle, -PI, PI)
	_wheel_angle = clampf(_wheel_angle_at_grab + delta, -WHEEL_LIMIT, WHEEL_LIMIT)
	Game.touch_steer = _wheel_angle / WHEEL_LIMIT
	_update_wheel_visual()

func _release_wheel() -> void:
	_wheel_touch_index = -1
	_mouse_wheel_active = false
	_wheel_returning = true

# FIX-22: release every tracked touch at once (pause safety, spec
# §14). A touch that began before the pause and ends during it never
# reaches _input (it ignores events while PAUSED), so the tracked
# indices would stay set and the joystick/wheel would look held
# after resume. Called from Main._pause_game().
func release_all() -> void:
	_joy_touch_index = -1
	_cam_touch_index = -1
	_wheel_touch_index = -1
	_mouse_joy_active = false
	_mouse_wheel_active = false
	_wheel_returning = false
	_wheel_angle = 0.0
	_knob_returning = false
	if _joystick_knob != null:
		_joystick_knob.position = _joy_knob_home
	Game.clear_touch_inputs()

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
	# FIX-22: the steering wheel sits at the same home as the
	# joystick (it replaces it while driving in wheel mode).
	if _wheel_base != null:
		var wm := _wheel_metrics()
		_wheel_base.size = Vector2(wm[0], wm[0])
		_wheel_base.position = wheel_home() - Vector2(wm[0], wm[0]) * 0.5
		var wring := _wheel_base.get_node_or_null("Ring") as Panel
		if wring != null:
			var ws := wring.get_theme_stylebox("panel") as StyleBoxFlat
			if ws != null:
				ws.set_corner_radius_all(int(wm[0] * 0.5))
		_update_wheel_visual()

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
	# FIX-22 HUD edit mode: drags reposition touch controls. This
	# runs before the PLAYING gate (editing happens while paused)
	# and consumes every touch that starts on a draggable control,
	# so the buttons never fire their gameplay actions mid-drag.
	if ui_ref != null and ui_ref.hud_editing:
		_handle_edit_input(event)
		return
	if Game.state != Game.State.PLAYING or main_ref == null:
		return
	# FIX-21: the camera look area is live on foot AND while driving
	# (any steering mode) — looking around must never steer the
	# vehicle. In FIX-20 the gate below returned early while driving
	# unless steering was Joystick mode, so the camera drag was dead
	# in the default Buttons configuration. The JOYSTICK is live on
	# foot / while interacting, and while driving only in
	# joystick-steering mode. During enter/exit transitions both
	# stay dead. FIX-22: the WHEEL is live only while driving in
	# wheel-steering mode (it replaces the steer buttons there).
	var driving := Game.control_mode == Game.ControlMode.IN_VEHICLE
	var on_foot := Game.control_mode == Game.ControlMode.ON_FOOT or Game.control_mode == Game.ControlMode.INTERACTING
	var joy_live := on_foot or (driving and Settings.steering_mode == Settings.Steering.JOYSTICK)
	var wheel_live := driving and Settings.steering_mode == Settings.Steering.WHEEL
	var cam_live := on_foot or driving
	if not joy_live and not cam_live and not wheel_live:
		return
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			if _point_on_blocking_control(st.position):
				return
			if wheel_live and _wheel_touch_index < 0 and _in_wheel_region(st.position):
				_start_wheel_touch(st.index, st.position)
				_update_wheel(st.position)
				accept_event()
			elif joy_live and _joy_touch_index < 0 and _in_joystick_region(st.position):
				_start_joystick_touch(st.index)
				_update_joystick_knob(st.position)
				accept_event()
			elif cam_live and _cam_touch_index < 0 and _in_camera_region(st.position):
				_cam_touch_index = st.index
				_cam_last_pos = st.position
				accept_event()
		else:
			if st.index == _wheel_touch_index:
				_release_wheel()
				accept_event()
			elif st.index == _joy_touch_index:
				_release_joystick()
				accept_event()
			elif st.index == _cam_touch_index:
				_cam_touch_index = -1
				accept_event()
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if sd.index == _wheel_touch_index:
			_update_wheel(sd.position)
			accept_event()
		elif sd.index == _joy_touch_index:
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
			if wheel_live and _in_wheel_region(mb.position):
				_mouse_wheel_active = true
				_wheel_returning = false
				_start_wheel_touch(-1, mb.position)
				_update_wheel(mb.position)
				accept_event()
			elif joy_live and _in_joystick_region(mb.position):
				_mouse_joy_active = true
				_knob_returning = false
				_update_joystick_knob(mb.position)
				accept_event()
		else:
			if _mouse_wheel_active:
				_release_wheel()
				accept_event()
			elif _mouse_joy_active:
				_release_joystick()
				accept_event()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _mouse_wheel_active:
			_update_wheel(mm.position)
			accept_event()
		elif _mouse_joy_active:
			_update_joystick_knob(mm.position)
			accept_event()

func _process(delta: float) -> void:
	# Smooth return of the knob to centre after release (spec §1).
	if _knob_returning and _joystick_knob != null:
		_joystick_knob.position = _joystick_knob.position.lerp(_joy_knob_home, 1.0 - exp(-12.0 * delta))
		if _joystick_knob.position.distance_to(_joy_knob_home) < 0.5:
			_joystick_knob.position = _joy_knob_home
			_knob_returning = false
	# FIX-22: the steering wheel returns smoothly to centre after
	# release, and the Mule's steering follows Game.touch_steer.
	if _wheel_returning:
		_wheel_angle = move_toward(_wheel_angle, 0.0, WHEEL_RETURN_SPEED * delta)
		Game.touch_steer = _wheel_angle / WHEEL_LIMIT
		_update_wheel_visual()
		if absf(_wheel_angle) < 0.01:
			_wheel_angle = 0.0
			Game.touch_steer = 0.0
			_wheel_returning = false

# FIX-22 HUD edit mode: drag a touch control to reposition it.
# The UIManager owns the ids/rects/overlap rules; this side only
# tracks the drag and forwards positions. Returns nothing — the
# event is accepted when a draggable control is grabbed, so the
# button underneath never fires its gameplay action.
func _handle_edit_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			if _edit_touch_index >= 0:
				return
			var id := ui_ref.hud_control_at(st.position)
			if id == "":
				return
			_edit_touch_index = st.index
			_edit_id = id
			_edit_grab_offset = st.position - ui_ref.hud_control_rect(id).get_center()
			accept_event()
		else:
			if st.index == _edit_touch_index:
				ui_ref.hud_drag_end(_edit_id)
				_edit_touch_index = -1
				_edit_id = ""
				accept_event()
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if sd.index == _edit_touch_index and _edit_id != "":
			ui_ref.hud_move_control(_edit_id, sd.position - _edit_grab_offset)
			accept_event()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if mb.pressed:
			if _edit_mouse_active:
				return
			var id := ui_ref.hud_control_at(mb.position)
			if id == "":
				return
			_edit_mouse_active = true
			_edit_id = id
			_edit_grab_offset = mb.position - ui_ref.hud_control_rect(id).get_center()
			accept_event()
		else:
			if _edit_mouse_active:
				ui_ref.hud_drag_end(_edit_id)
				_edit_mouse_active = false
				_edit_id = ""
				accept_event()
	elif event is InputEventMouseMotion and _edit_mouse_active and _edit_id != "":
		var mm := event as InputEventMouseMotion
		ui_ref.hud_move_control(_edit_id, mm.position - _edit_grab_offset)
		accept_event()
