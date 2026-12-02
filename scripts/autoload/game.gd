extends Node
# Game — global state machine + InputMap setup + shared session state.
# Autoloaded first; sets up all input actions at runtime so project.godot
# never needs hand-written serialized InputEvent objects.

enum State { MENU, PLAYING, PAUSED }

# FIX-19: the vehicle interaction state machine. ON_FOOT and IN_VEHICLE
# are the stable states; ENTERING/EXITING are the smooth transitions
# between them (inputs are gated while a transition runs). `driving`
# stays as a synced bool for the existing readers (vehicle, UI,
# missions) — it is true only while IN_VEHICLE. Always change mode
# through set_control_mode(), never by assigning `driving` directly.
# FIX-20: INTERACTING is the brief state while a world interaction
# (a building door) is animating. The player can still move during it
# (player.gd allows ON_FOOT or INTERACTING); vehicle entry is blocked
# until it settles back to ON_FOOT. PAUSED is NOT a ControlMode — it
# lives in Game.State (MENU/PLAYING/PAUSED) and pauses the whole tree.
enum ControlMode { ON_FOOT, ENTERING_VEHICLE, IN_VEHICLE, EXITING_VEHICLE, INTERACTING }

var control_mode: int = ControlMode.ON_FOOT

var state: int = State.MENU
var coins: int = 200
var playtime_sec: float = 0.0
var driving: bool = false
var reduce_motion: bool = false
var show_touch: bool = false
var mission_state: String = "idle"  # idle | pickup | deliver | done
var shards_collected: int = 0
# FIX-22: per-shard persistent IDs. shards_collected is the count;
# collected_shard_ids is the source of truth (which exact shards).
# mark_shard_collected() returns false when the id is already
# collected, so a duplicate pickup can never grant a second reward.
var collected_shard_ids: Array = []

func mark_shard_collected(shard_id: String) -> bool:
	if collected_shard_ids.has(shard_id):
		return false
	collected_shard_ids.append(shard_id)
	shards_collected = collected_shard_ids.size()
	return true

func reset_shards() -> void:
	collected_shard_ids.clear()
	shards_collected = 0

# Touch input state, written by the touch UI, read by player/vehicle.
var touch_move: Vector2 = Vector2.ZERO
var touch_throttle: float = 0.0
var touch_steer: float = 0.0
var touch_reverse: float = 0.0
var touch_brake: float = 0.0
var touch_jump: bool = false
var touch_interact: bool = false
var touch_run: bool = false
# FIX-21: crouch (toggle pulse / hold state) + camera recenter pulse.
var touch_crouch_toggle: bool = false
var touch_crouch_held: bool = false
var touch_recenter: bool = false

# FIX-22: release every touch input at once. Called when the game
# pauses — a finger lifted while paused never reaches
# TouchControls._input (it ignores events while PAUSED), so without
# this the joystick/throttle would stay held after resume (stuck
# input, spec §14). Buttons re-assert their own state on the next
# press; the safe default on pause is "released".
func clear_touch_inputs() -> void:
	touch_move = Vector2.ZERO
	touch_throttle = 0.0
	touch_steer = 0.0
	touch_reverse = 0.0
	touch_brake = 0.0
	touch_jump = false
	touch_interact = false
	touch_run = false
	touch_crouch_toggle = false
	touch_crouch_held = false
	touch_recenter = false

signal coins_changed(value: int)
signal state_changed(new_state: int)
signal toast_requested(text: String, kind: String)
signal mission_changed(new_state: String)
signal control_mode_changed(new_mode: int)

func set_control_mode(m: int) -> void:
	if control_mode == m:
		return
	control_mode = m
	driving = (m == ControlMode.IN_VEHICLE)
	control_mode_changed.emit(m)

func _ready() -> void:
	_setup_input()
	# Touch controls appear automatically on touch devices.
	show_touch = DisplayServer.is_touchscreen_available()

func _setup_input() -> void:
	_add_key_action("move_forward", [KEY_W, KEY_UP])
	_add_key_action("move_back", [KEY_S, KEY_DOWN])
	_add_key_action("move_left", [KEY_A, KEY_LEFT])
	_add_key_action("move_right", [KEY_D, KEY_RIGHT])
	_add_key_action("jump", [KEY_SPACE])
	_add_key_action("sprint", [KEY_SHIFT])
	_add_key_action("interact", [KEY_E])
	# FIX-21: crouch (C) and camera recenter (V).
	_add_key_action("crouch", [KEY_C])
	_add_key_action("camera_recenter", [KEY_V])
	_add_key_action("handbrake", [KEY_SPACE])
	_add_key_action("headlights", [KEY_L])
	_add_key_action("horn", [KEY_H])
	_add_key_action("pause", [KEY_ESCAPE, KEY_P])
	_add_key_action("save_game", [KEY_F5])
	_add_joypad_action("jump", JOY_BUTTON_A)
	_add_joypad_action("interact", JOY_BUTTON_X)
	_add_joypad_action("crouch", JOY_BUTTON_B)
	_add_joypad_action("handbrake", JOY_BUTTON_A)
	_add_joypad_action("pause", JOY_BUTTON_START)
	_add_joypad_action("horn", JOY_BUTTON_DPAD_DOWN)
	_add_joypad_action("headlights", JOY_BUTTON_DPAD_UP)
	# Left stick drives the move actions.
	_add_joypad_motion("move_forward", JOY_AXIS_LEFT_Y, -1.0)
	_add_joypad_motion("move_back", JOY_AXIS_LEFT_Y, 1.0)
	_add_joypad_motion("move_left", JOY_AXIS_LEFT_X, -1.0)
	_add_joypad_motion("move_right", JOY_AXIS_LEFT_X, 1.0)
	# Right trigger = throttle, left trigger = brake (vehicle reads these too).
	_add_joypad_motion("move_forward", JOY_AXIS_TRIGGER_RIGHT, 1.0)
	_add_joypad_motion("move_back", JOY_AXIS_TRIGGER_LEFT, 1.0)

func _add_key_action(action: StringName, keys: Array) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	for k in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		if not InputMap.action_has_event(action, ev):
			InputMap.action_add_event(action, ev)

func _add_joypad_action(action: StringName, button: JoyButton) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var ev := InputEventJoypadButton.new()
	ev.button_index = button
	if not InputMap.action_has_event(action, ev):
		InputMap.action_add_event(action, ev)

func _add_joypad_motion(action: StringName, axis: JoyAxis, value: float) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var ev := InputEventJoypadMotion.new()
	ev.axis = axis
	ev.axis_value = value
	if not InputMap.action_has_event(action, ev):
		InputMap.action_add_event(action, ev)

func set_state(s: int) -> void:
	state = s
	state_changed.emit(s)

func add_coins(amount: int) -> void:
	coins += amount
	coins_changed.emit(coins)

func toast(text: String, kind: String = "info") -> void:
	toast_requested.emit(text, kind)

func set_mission(s: String) -> void:
	mission_state = s
	mission_changed.emit(s)

func _process(delta: float) -> void:
	if state == State.PLAYING:
		playtime_sec += delta
