class_name UIManager
extends CanvasLayer
# UIManager — all UI built in code (no fragile hand-written .tscn):
# main menu, HUD (objective, time/weather/coins, speedometer,
# context prompt, toasts, minimap-lite), pause menu, settings screen,
# touch controls (virtual joystick + pedals + action buttons).
# FIX-15: the compass strip was removed — the minimap + objective
# diamond already show direction.

const MinimapScript := preload("res://scripts/ui/minimap.gd")
const TouchControlsScript := preload("res://scripts/ui/touch_controls.gd")

const TEAL := Color(0.05, 0.58, 0.53)
const GOLD := Color(0.85, 0.47, 0.02)
const PAPER := Color(0.97, 0.96, 0.94)
const INK := Color(0.12, 0.16, 0.23)
const NIGHT_PANEL := Color(0.06, 0.09, 0.16, 0.85)

var main_ref: AuroraMain
var menu: Control
var hud: Control
var pause_menu: Control
var settings_screen: Control
var touch_ui: Control
var _continue_btn: Button
var _new_btn: Button
var _objective_label: Label
var _clock_label: Label
var _coins_label: Label
var _speed_label: Label
var _prompt_label: Label
var _toast_box: VBoxContainer
var _minimap: Minimap
var _hud_timer: float = 0.0
var _settings_from_pause: bool = false
var _joystick_base: Control
var _joystick_knob: Control
# FIX-20: the touch system is now one centralized node
# (TouchControls) — fixed joystick, camera look area, independent
# multi-touch tracking by touch index. The old per-Control gui_input
# joystick zone is gone. Untyped var + preload on purpose: the
# TouchControls class_name is registered in the editor's global class
# cache, which a headless/CI run may not have rebuilt yet.
var _touch_controls = null
var _pause_btn: Button
# FIX-17: the touch buttons, re-laid-out per state (driving vs on foot).
var _gas_btn: Button
var _brake_btn: Button
var _rev_btn: Button
var _light_btn: Button
var _act_btn: Button
var _jump_btn: Button
var _run_btn: Button
var _crouch_btn: Button
var _recenter_btn: Button
var _steer_l_btn: Button
var _steer_r_btn: Button
var _touch_driving: bool = false
var _touch_steering: int = -1
var _touch_side: int = -1
var _last_vp_size: Vector2 = Vector2.ZERO

func setup(main_node: AuroraMain) -> void:
	main_ref = main_node
	_build_menu()
	_build_hud()
	_build_pause()
	_build_settings()
	_build_touch()
	_build_hud_edit_bar()
	Game.coins_changed.connect(_on_coins_changed)
	Game.toast_requested.connect(_on_toast)
	Game.state_changed.connect(_on_state_changed)
	_update_menu_buttons()

func _style_button(b: Button, primary: bool = true, accent: Color = TEAL) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = accent if primary else PAPER
	normal.corner_radius_top_left = 12
	normal.corner_radius_top_right = 12
	normal.corner_radius_bottom_left = 12
	normal.corner_radius_bottom_right = 12
	normal.content_margin_left = 20
	normal.content_margin_right = 20
	normal.content_margin_top = 10
	normal.content_margin_bottom = 10
	if not primary:
		normal.border_color = Color(0.39, 0.45, 0.55)
		normal.set_border_width_all(1)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = (accent if primary else PAPER).lightened(0.12)
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = (accent if primary else PAPER).darkened(0.12)
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", pressed)
	b.add_theme_stylebox_override("disabled", normal.duplicate() as StyleBoxFlat)
	b.add_theme_color_override("font_color", Color.WHITE if primary else INK)
	b.add_theme_color_override("font_hover_color", Color.WHITE if primary else INK)
	b.add_theme_color_override("font_disabled_color", Color(1, 1, 1, 0.4))
	b.add_theme_font_size_override("font_size", 18)

func _make_button(text: String, primary: bool = true) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(240, 48)
	_style_button(b, primary)
	b.pressed.connect(func() -> void: AudioManager.play_click())
	return b

func _panel_style() -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = NIGHT_PANEL
	s.corner_radius_top_left = 16
	s.corner_radius_top_right = 16
	s.corner_radius_bottom_left = 16
	s.corner_radius_bottom_right = 16
	s.content_margin_left = 24
	s.content_margin_right = 24
	s.content_margin_top = 20
	s.content_margin_bottom = 20
	return s

# FIX-15: slim pill style for the top-row HUD pills (objective, top-right).
func _pill_style() -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = NIGHT_PANEL
	s.corner_radius_top_left = 12
	s.corner_radius_top_right = 12
	s.corner_radius_bottom_left = 12
	s.corner_radius_bottom_right = 12
	s.content_margin_left = 16
	s.content_margin_right = 16
	s.content_margin_top = 8
	s.content_margin_bottom = 8
	return s

func _title_label(text: String, size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", Color(0.95, 0.96, 0.98))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l

# ---------------- Main menu ----------------

func _build_menu() -> void:
	menu = Control.new()
	menu.set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.06, 0.10, 0.45)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	menu.add_child(bg)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	menu.add_child(center)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	center.add_child(vb)
	# The game's own sign: logo mark above the title (FIX-12). The texture
	# is downloaded by CI into assets/logo/; if it is missing the menu
	# still works with the text title alone.
	var mark_tex := load("res://assets/logo/aurora-vale-mark.png") as Texture2D
	if mark_tex != null:
		var mark := TextureRect.new()
		mark.texture = mark_tex
		mark.custom_minimum_size = Vector2(300, 159)
		mark.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		mark.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		vb.add_child(mark)
	var title := _title_label("AURORA VALE", 64)
	vb.add_child(title)
	var sub := _title_label("The valley went dark. You drive the light back.", 18)
	sub.add_theme_color_override("font_color", Color(1.0, 0.8, 0.45))
	vb.add_child(sub)
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 24)
	vb.add_child(spacer)
	_continue_btn = _make_button("Continue")
	_continue_btn.pressed.connect(func() -> void: main_ref.continue_game())
	vb.add_child(_continue_btn)
	_new_btn = _make_button("New Game")
	_new_btn.pressed.connect(func() -> void: main_ref.start_new_game())
	vb.add_child(_new_btn)
	var settings_btn := _make_button("Settings", false)
	settings_btn.pressed.connect(func() -> void: _show_settings(false))
	vb.add_child(settings_btn)
	var quit_btn := _make_button("Quit", false)
	quit_btn.pressed.connect(func() -> void: main_ref.quit_game())
	vb.add_child(quit_btn)
	var foot := _title_label("v0.2.0-m2  ·  Offline  ·  No account needed", 13)
	foot.add_theme_color_override("font_color", Color(0.75, 0.78, 0.85))
	vb.add_child(foot)
	add_child(menu)

func _update_menu_buttons() -> void:
	_continue_btn.disabled = not SaveSystem.has_save()
	_continue_btn.text = "Continue" if SaveSystem.has_save() else "Continue (no save yet)"

# ---------------- HUD ----------------

func _build_hud() -> void:
	hud = Control.new()
	hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# FIX-15 (Sample C Minimal): one clean top row — circular minimap
	# top-left, objective pill top-centre, coins+clock+pause one pill
	# top-right. The compass strip is gone (the minimap + objective
	# diamond already show direction; the strip made it feel scattered).
	# Objective pill (top-centre, fixed width so it stays centred).
	var obj_panel := PanelContainer.new()
	obj_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	obj_panel.position = Vector2(-300, 14)
	obj_panel.size = Vector2(600, 40)
	obj_panel.add_theme_stylebox_override("panel", _pill_style())
	_objective_label = Label.new()
	_objective_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_objective_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_objective_label.add_theme_font_size_override("font_size", 16)
	_objective_label.add_theme_color_override("font_color", Color.WHITE)
	_objective_label.text = "Welcome to Aurora Vale"
	obj_panel.add_child(_objective_label)
	hud.add_child(obj_panel)
	# Coins + clock + pause, one pill (top-right).
	var info := HBoxContainer.new()
	info.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	info.position = Vector2(-260, 14)
	info.add_theme_constant_override("separation", 6)
	_coins_label = _chip_label("◆ 200")
	info.add_child(_coins_label)
	_clock_label = _chip_label("☀ 17:30")
	info.add_child(_clock_label)
	var pause_b := Button.new()
	pause_b.text = "II"
	pause_b.custom_minimum_size = Vector2(40, 32)
	_pause_btn = pause_b
	var pb := StyleBoxFlat.new()
	pb.bg_color = NIGHT_PANEL
	pb.corner_radius_top_left = 10
	pb.corner_radius_top_right = 10
	pb.corner_radius_bottom_left = 10
	pb.corner_radius_bottom_right = 10
	pause_b.add_theme_stylebox_override("normal", pb)
	pause_b.add_theme_stylebox_override("hover", pb)
	pause_b.add_theme_stylebox_override("pressed", pb)
	pause_b.add_theme_color_override("font_color", Color.WHITE)
	pause_b.add_theme_font_size_override("font_size", 16)
	pause_b.pressed.connect(func() -> void:
		if Game.state == Game.State.PLAYING:
			main_ref.pause_game())
	info.add_child(pause_b)
	hud.add_child(info)
	# Toasts (below the objective pill).
	_toast_box = VBoxContainer.new()
	_toast_box.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_toast_box.position = Vector2(-300, 66)
	_toast_box.size = Vector2(600, 120)
	_toast_box.add_theme_constant_override("separation", 6)
	hud.add_child(_toast_box)
	# Minimap (top-left; circular — see minimap.gd).
	_minimap = MinimapScript.new()
	_minimap.main_ref = main_ref
	_minimap.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_minimap.position = Vector2(16, 14)
	_minimap.size = Vector2(150, 150)
	hud.add_child(_minimap)
	# Speedometer (bottom-right, above the pedal cluster; driving only).
	# FIX-21: moved up with a real right margin (the old rect ended
	# at -20 px and the text clipped at the screen edge in the
	# driving screenshot) and a smaller font.
	_speed_label = Label.new()
	_speed_label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_speed_label.position = Vector2(-312, -340)
	_speed_label.size = Vector2(280, 44)
	_speed_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_speed_label.add_theme_font_size_override("font_size", 28)
	_speed_label.add_theme_color_override("font_color", Color.WHITE)
	_speed_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	_speed_label.add_theme_constant_override("shadow_offset_x", 2)
	_speed_label.add_theme_constant_override("shadow_offset_y", 2)
	hud.add_child(_speed_label)
	# Context prompt (bottom-centre).
	_prompt_label = Label.new()
	_prompt_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_prompt_label.position = Vector2(-200, -64)
	_prompt_label.size = Vector2(400, 30)
	_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_label.add_theme_font_size_override("font_size", 18)
	_prompt_label.add_theme_color_override("font_color", Color(1.0, 0.9, 0.5))
	hud.add_child(_prompt_label)
	hud.visible = false
	add_child(hud)

func _chip_label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 16)
	l.add_theme_color_override("font_color", Color.WHITE)
	var bg := StyleBoxFlat.new()
	bg.bg_color = NIGHT_PANEL
	bg.corner_radius_top_left = 10
	bg.corner_radius_top_right = 10
	bg.corner_radius_bottom_left = 10
	bg.corner_radius_bottom_right = 10
	bg.content_margin_left = 10
	bg.content_margin_right = 10
	bg.content_margin_top = 4
	bg.content_margin_bottom = 4
	l.add_theme_stylebox_override("normal", bg)
	return l

func _on_coins_changed(value: int) -> void:
	_coins_label.text = "◆ %d" % value

func _on_toast(text: String, kind: String) -> void:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 16)
	l.add_theme_color_override("font_color", Color.WHITE)
	var bg := StyleBoxFlat.new()
	bg.bg_color = GOLD if kind == "reward" else (TEAL if kind == "mission" else NIGHT_PANEL)
	bg.corner_radius_top_left = 10
	bg.corner_radius_top_right = 10
	bg.corner_radius_bottom_left = 10
	bg.corner_radius_bottom_right = 10
	bg.content_margin_left = 14
	bg.content_margin_right = 14
	bg.content_margin_top = 6
	bg.content_margin_bottom = 6
	l.add_theme_stylebox_override("normal", bg)
	_toast_box.add_child(l)
	# NOTE: remove_child() first — queue_free() alone does NOT drop the
	# child count until end of frame, so a while-loop over get_child_count()
	# with only queue_free() spins forever (found by headless self-test).
	while _toast_box.get_child_count() > 3:
		var old := _toast_box.get_child(0)
		_toast_box.remove_child(old)
		old.queue_free()
	# FIX-22: the self-destruct timer is a child of the label, not a
	# SceneTreeTimer with a lambda capturing it. The old lambda
	# captured `l`, but the >3-toast cleanup above queue_frees the
	# oldest label early — when its 5 s timer then fired, the capture
	# was already freed and the engine logged "Lambda capture at
	# index 0 was freed" on every toast burst. A child Timer dies
	# with its label, so it can never fire on a freed node.
	var timer := Timer.new()
	timer.wait_time = 5.0
	timer.one_shot = true
	timer.timeout.connect(l.queue_free)
	l.add_child(timer)
	timer.start()

func _on_state_changed(new_state: int) -> void:
	menu.visible = new_state == Game.State.MENU
	hud.visible = new_state == Game.State.PLAYING
	pause_menu.visible = new_state == Game.State.PAUSED
	touch_ui.visible = new_state == Game.State.PLAYING and (Game.show_touch or _touch_forced())
	if new_state == Game.State.MENU:
		_update_menu_buttons()
		# Keyboard users need a focused button: arrows move, Enter/Space activate.
		if _continue_btn.disabled:
			_new_btn.grab_focus()
		else:
			_continue_btn.grab_focus()

func _touch_forced() -> bool:
	return false

# ---------------- Pause ----------------

func _build_pause() -> void:
	pause_menu = Control.new()
	pause_menu.set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.04, 0.05, 0.09, 0.65)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_menu.add_child(bg)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _panel_style())
	var pcenter := CenterContainer.new()
	pcenter.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_menu.add_child(pcenter)
	pcenter.add_child(panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	panel.add_child(vb)
	vb.add_child(_title_label("PAUSED", 32))
	var info := _title_label("", 15)
	info.name = "InfoLabel"
	vb.add_child(info)
	var resume_btn := _make_button("Resume")
	resume_btn.pressed.connect(func() -> void: main_ref.resume_game())
	vb.add_child(resume_btn)
	# FIX-22: manual Save is back — the pause-menu SAVE button calls
	# main.manual_save() (guarded against duplicate saves; works
	# while paused because the UI layer is process_mode ALWAYS).
	# FIX-12 removed the old Save button; autosave still covers
	# mission-complete and quit-to-menu.
	var save_btn := _make_button("Save", false)
	save_btn.pressed.connect(func() -> void: main_ref.manual_save())
	vb.add_child(save_btn)
	var settings_btn := _make_button("Settings", false)
	settings_btn.pressed.connect(func() -> void: _show_settings(true))
	vb.add_child(settings_btn)
	var quit_btn := _make_button("Quit to Main Menu", false)
	quit_btn.pressed.connect(func() -> void:
		get_tree().paused = false
		main_ref.quit_to_menu())
	vb.add_child(quit_btn)
	pause_menu.visible = false
	add_child(pause_menu)

# ---------------- Settings ----------------

func _build_settings() -> void:
	settings_screen = Control.new()
	settings_screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.04, 0.05, 0.09, 0.8)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	settings_screen.add_child(bg)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _panel_style())
	var scenter := CenterContainer.new()
	scenter.set_anchors_preset(Control.PRESET_FULL_RECT)
	settings_screen.add_child(scenter)
	scenter.add_child(panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	panel.add_child(vb)
	vb.add_child(_title_label("SETTINGS", 28))
	var q_row := HBoxContainer.new()
	var q_label := Label.new()
	q_label.text = "Quality"
	q_label.add_theme_color_override("font_color", Color.WHITE)
	q_row.add_child(q_label)
	var q_opt := OptionButton.new()
	q_opt.add_item("Auto", 0)
	q_opt.add_item("Low", 1)
	q_opt.add_item("Medium", 2)
	q_opt.add_item("High", 3)
	q_opt.selected = Settings.quality
	q_opt.item_selected.connect(func(idx: int) -> void:
		Settings.quality = idx
		Settings.save_settings()
		Settings.apply_quality())
	q_row.add_child(q_opt)
	vb.add_child(q_row)
	var speed_row := HBoxContainer.new()
	var speed_label := Label.new()
	speed_label.text = "Gaadi top speed"
	speed_label.add_theme_color_override("font_color", Color.WHITE)
	speed_row.add_child(speed_label)
	var speed_opt := OptionButton.new()
	speed_opt.add_item("40 km/h", 40)
	speed_opt.add_item("70 km/h", 70)
	speed_opt.add_item("108 km/h", 108)
	speed_opt.selected = speed_opt.get_item_index(Settings.top_speed_kmh)
	speed_opt.item_selected.connect(func(idx: int) -> void:
		Settings.top_speed_kmh = speed_opt.get_item_id(idx)
		Settings.save_settings())
	speed_row.add_child(speed_opt)
	vb.add_child(speed_row)
	# FIX-17 touch-control settings: steering method, controls side
	# (Left = India/UK/Japan, Right = USA/Europe — the layout mirrors,
	# like LHD vs RHD cars), and joystick size. All persist in
	# settings.cfg and apply live.
	var steer_row := HBoxContainer.new()
	var steer_label := Label.new()
	steer_label.text = "Steering"
	steer_label.add_theme_color_override("font_color", Color.WHITE)
	steer_row.add_child(steer_label)
	var steer_opt := OptionButton.new()
	steer_opt.add_item("Buttons ◀ ▶", 0)
	steer_opt.add_item("Joystick", 1)
	steer_opt.add_item("Wheel", 2)
	steer_opt.selected = Settings.steering_mode
	steer_opt.item_selected.connect(func(idx: int) -> void:
		Settings.steering_mode = idx
		Settings.save_settings()
		_apply_controls_side()
		_layout_touch())
	steer_row.add_child(steer_opt)
	vb.add_child(steer_row)
	var side_row := HBoxContainer.new()
	var side_label := Label.new()
	side_label.text = "Controls side"
	side_label.add_theme_color_override("font_color", Color.WHITE)
	side_row.add_child(side_label)
	var side_opt := OptionButton.new()
	side_opt.add_item("Left (India / UK / Japan)", 0)
	side_opt.add_item("Right (USA / Europe)", 1)
	side_opt.selected = Settings.controls_side
	side_opt.item_selected.connect(func(idx: int) -> void:
		Settings.controls_side = idx
		Settings.save_settings()
		_apply_controls_side()
		_layout_touch())
	side_row.add_child(side_opt)
	vb.add_child(side_row)
	var joy_row := HBoxContainer.new()
	var joy_label := Label.new()
	joy_label.text = "Joystick size"
	joy_label.add_theme_color_override("font_color", Color.WHITE)
	joy_row.add_child(joy_label)
	var joy_opt := OptionButton.new()
	joy_opt.add_item("Small", 0)
	joy_opt.add_item("Medium", 1)
	joy_opt.add_item("Large", 2)
	joy_opt.selected = Settings.joystick_size
	joy_opt.item_selected.connect(func(idx: int) -> void:
		Settings.joystick_size = idx
		Settings.save_settings()
		_apply_joystick_size())
	joy_row.add_child(joy_opt)
	vb.add_child(joy_row)
	_add_slider_row(vb, "Music volume", Settings.music_volume, func(v: float) -> void:
		Settings.music_volume = v
		Settings.save_settings()
		AudioManager.set_volumes())
	_add_slider_row(vb, "SFX volume", Settings.sfx_volume, func(v: float) -> void:
		Settings.sfx_volume = v
		Settings.save_settings())
	var inv := CheckButton.new()
	inv.text = "Invert camera Y"
	inv.button_pressed = Settings.invert_y
	inv.toggled.connect(func(on: bool) -> void:
		Settings.invert_y = on
		Settings.save_settings())
	vb.add_child(inv)
	# FIX-20: camera sensitivity (spec §1, §8) — the setting existed
	# but there was no UI to change it.
	_add_slider_row(vb, "Camera sensitivity", (Settings.camera_sensitivity - 0.5) / 1.5, func(v: float) -> void:
		Settings.camera_sensitivity = 0.5 + v * 1.5
		Settings.save_settings())
	# FIX-21: camera follow distance (4.0-6.5 m, default 5.0) and
	# crouch behaviour (toggle default, hold optional).
	_add_slider_row(vb, "Camera distance", (Settings.camera_distance - 4.0) / 2.5, func(v: float) -> void:
		Settings.camera_distance = 4.0 + v * 2.5
		Settings.save_settings())
	var crouch_row := HBoxContainer.new()
	var crouch_label := Label.new()
	crouch_label.text = "Crouch"
	crouch_label.add_theme_color_override("font_color", Color.WHITE)
	crouch_row.add_child(crouch_label)
	var crouch_opt := OptionButton.new()
	crouch_opt.add_item("Toggle (press once)", 0)
	crouch_opt.add_item("Hold", 1)
	crouch_opt.selected = Settings.crouch_mode
	crouch_opt.item_selected.connect(func(idx: int) -> void:
		Settings.crouch_mode = idx
		Settings.save_settings())
	crouch_row.add_child(crouch_opt)
	vb.add_child(crouch_row)
	# FIX-22 sprint mode (hold default, toggle optional — the player
	# clears a toggle the moment the player stops, crouches or
	# leaves the on-foot modes).
	var sprint_row := HBoxContainer.new()
	var sprint_label := Label.new()
	sprint_label.text = "Sprint"
	sprint_label.add_theme_color_override("font_color", Color.WHITE)
	sprint_row.add_child(sprint_label)
	var sprint_opt := OptionButton.new()
	sprint_opt.add_item("Hold (press and hold)", 0)
	sprint_opt.add_item("Toggle (press once)", 1)
	sprint_opt.selected = Settings.sprint_mode
	sprint_opt.item_selected.connect(func(idx: int) -> void:
		Settings.sprint_mode = idx
		Settings.save_settings())
	sprint_row.add_child(sprint_opt)
	vb.add_child(sprint_row)
	# FIX-22 steering sensitivity (0.5-2.0, default 1.0) — scales
	# the steering input before the Mule's speed-sensitive steering.
	_add_slider_row(vb, "Steering sensitivity", (Settings.steering_sensitivity - 0.5) / 1.5, func(v: float) -> void:
		Settings.steering_sensitivity = 0.5 + v * 1.5
		Settings.save_settings())
	# FIX-22 HUD customization: button size + opacity apply live;
	# positions are edited by dragging in the Customize screen
	# (DONE saves, RESET restores defaults).
	_add_slider_row(vb, "HUD button size", (Settings.hud_scale - 0.8) / 0.5, func(v: float) -> void:
		Settings.hud_scale = 0.8 + v * 0.5
		Settings.save_settings()
		_apply_controls_side()
		_layout_touch())
	_add_slider_row(vb, "HUD opacity", (Settings.hud_opacity - 0.4) / 0.6, func(v: float) -> void:
		Settings.hud_opacity = 0.4 + v * 0.6
		Settings.save_settings()
		_apply_hud_style())
	var hud_btn := _make_button("Customize HUD layout", false)
	hud_btn.pressed.connect(func() -> void: enter_hud_edit())
	vb.add_child(hud_btn)
	var rm := CheckButton.new()
	rm.text = "Reduce motion (no FOV kick / shake)"
	rm.button_pressed = Game.reduce_motion
	rm.toggled.connect(func(on: bool) -> void:
		Game.reduce_motion = on)
	vb.add_child(rm)
	var touch := CheckButton.new()
	touch.text = "Show touch controls"
	touch.button_pressed = Game.show_touch
	touch.toggled.connect(func(on: bool) -> void:
		Game.show_touch = on
		touch_ui.visible = on and Game.state == Game.State.PLAYING)
	vb.add_child(touch)
	var credit := Label.new()
	credit.text = "Music: \"Heroic Age\" — Kevin MacLeod (CC-BY 3.0)"
	credit.add_theme_color_override("font_color", Color(0.7, 0.72, 0.78))
	credit.add_theme_font_size_override("font_size", 13)
	vb.add_child(credit)
	var back_btn := _make_button("Back")
	back_btn.pressed.connect(func() -> void: _hide_settings())
	vb.add_child(back_btn)
	settings_screen.visible = false
	add_child(settings_screen)

func _add_slider_row(vb: VBoxContainer, label_text: String, value: float, on_change: Callable) -> void:
	var row := HBoxContainer.new()
	var l := Label.new()
	l.text = label_text
	l.add_theme_color_override("font_color", Color.WHITE)
	row.add_child(l)
	var s := HSlider.new()
	s.min_value = 0.0
	s.max_value = 1.0
	s.step = 0.05
	s.value = value
	s.custom_minimum_size = Vector2(200, 20)
	s.value_changed.connect(on_change)
	row.add_child(s)
	vb.add_child(row)

func _show_settings(from_pause: bool) -> void:
	_settings_from_pause = from_pause
	settings_screen.visible = true
	menu.visible = false
	pause_menu.visible = false

func _hide_settings() -> void:
	settings_screen.visible = false
	if _settings_from_pause:
		pause_menu.visible = true
	else:
		menu.visible = true

# ---------------- Touch controls ----------------

func _build_touch() -> void:
	touch_ui = Control.new()
	touch_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	touch_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# FIX-20: one centralized touch node (TouchControls) owns the
	# fixed joystick + camera look area + multi-touch tracking. It is
	# added FIRST so the buttons (added later) sit on top of it. The
	# old FIX-17 floating joystick zone is gone — the base is FIXED
	# now (spec §1), and the capture region is the whole bottom of
	# the move side, so a thumb landing anywhere there starts a drag.
	_touch_controls = TouchControlsScript.new()
	_touch_controls.setup(main_ref, main_ref.rig)
	_touch_controls.set_ui_ref(self)
	touch_ui.add_child(_touch_controls)
	# FIX-17 steer buttons (driving, Buttons mode): hold to steer.
	# FIX-21: bigger and visibly separate — the old 90x80 pair had
	# only a 10 px gap and sat on the joystick square, which the
	# user's driving screenshot shows clearly. Now 110x100 with a
	# 24 px gap, bottom corner of the move side.
	_steer_l_btn = _touch_button("◀", Vector2(26, -160), Vector2(110, 100), true, TEAL, "steer_l")
	_steer_l_btn.add_theme_font_size_override("font_size", 32)
	_steer_l_btn.button_down.connect(func() -> void: Game.touch_steer = -1.0)
	_steer_l_btn.button_up.connect(func() -> void: Game.touch_steer = 0.0)
	touch_ui.add_child(_steer_l_btn)
	_steer_r_btn = _touch_button("▶", Vector2(160, -160), Vector2(110, 100), true, TEAL, "steer_r")
	_steer_r_btn.add_theme_font_size_override("font_size", 32)
	_steer_r_btn.button_down.connect(func() -> void: Game.touch_steer = 1.0)
	_steer_r_btn.button_up.connect(func() -> void: Game.touch_steer = 0.0)
	touch_ui.add_child(_steer_r_btn)
	# FIX-20 thumb-zone layout (spec §1, §5). Action cluster on the
	# action side (right by default): JUMP is the big primary thumb
	# target bottom-right, RUN sits left of it, Interact (E) above
	# it. Driving: big gold GAS bottom-right, BRAKE + REV left of
	# it, LIGHT small and out of the way, EXIT above GAS — big and
	# easy to tap. JUMP is hidden while driving (no vehicle jump).
	# FIX-21: wider gaps between the pedals, and every button sized
	# to fit its real minimum width — the stylebox adds 20 px content
	# margin per side, so "BRAKE"/"LIGHT"/"CROUCH" need ~97/97/108 px
	# and anything narrower silently expands (the FIX-21 run caught
	# BRAKE at 97 px, not 90). Pedal row (action side, right):
	# GAS -140..-30, BRAKE -280..-170, REV -400..-310, LIGHT
	# -520..-420 — 30/30/20 px gaps.
	_gas_btn = _touch_button("GAS", Vector2(-140, -150), Vector2(110, 110), false, GOLD, "gas")
	_gas_btn.add_theme_font_size_override("font_size", 24)
	_gas_btn.button_down.connect(func() -> void: Game.touch_throttle = 1.0)
	_gas_btn.button_up.connect(func() -> void: Game.touch_throttle = 0.0)
	touch_ui.add_child(_gas_btn)
	# FIX-16: the button in the brake's spot IS the reverse (REV).
	# Hold it to go back at full speed (same top speed as forward);
	# it also brakes forward motion. FIX-19 adds a real BRAKE button
	# back beside it (the spec asks for both).
	_rev_btn = _touch_button("REV", Vector2(-400, -140), Vector2(90, 80), false, TEAL, "rev")
	_rev_btn.button_down.connect(func() -> void: Game.touch_reverse = 1.0)
	_rev_btn.button_up.connect(func() -> void: Game.touch_reverse = 0.0)
	touch_ui.add_child(_rev_btn)
	_brake_btn = _touch_button("BRAKE", Vector2(-280, -140), Vector2(110, 80), false, TEAL, "brake")
	_brake_btn.button_down.connect(func() -> void: Game.touch_brake = 1.0)
	_brake_btn.button_up.connect(func() -> void: Game.touch_brake = 0.0)
	touch_ui.add_child(_brake_btn)
	# LIGHT: toggles the Mule's headlights (SpotLight3D beams, range
	# 28 m). Keyboard L does the same; the button is the touch route.
	_light_btn = _touch_button("LIGHT", Vector2(-520, -130), Vector2(100, 60), false, TEAL, "light")
	_light_btn.pressed.connect(func() -> void:
		main_ref.vehicle.set_headlights(not main_ref.vehicle.headlights_on))
	touch_ui.add_child(_light_btn)
	# FIX-21 CROUCH: C on keyboard, this button on touch. The button
	# sets both the toggle pulse and the held state — the player
	# reads whichever its crouch mode uses.
	_crouch_btn = _touch_button("CROUCH", Vector2(-250, -260), Vector2(110, 80), false, TEAL, "crouch")
	_crouch_btn.button_down.connect(func() -> void:
		Game.touch_crouch_toggle = true
		Game.touch_crouch_held = true)
	_crouch_btn.button_up.connect(func() -> void: Game.touch_crouch_held = false)
	touch_ui.add_child(_crouch_btn)
	# FIX-21 RECENTER: returns the camera behind the character /
	# vehicle (V on keyboard). One button for both modes; the layout
	# re-positions it per mode below.
	_recenter_btn = _touch_button("CAM", Vector2(-360, -250), Vector2(80, 60), false, TEAL, "recenter")
	_recenter_btn.button_down.connect(func() -> void: Game.touch_recenter = true)
	touch_ui.add_child(_recenter_btn)
	# FIX-20: Interact/Exit fires on button_down (press), not on
	# release — the old `pressed` made EXIT feel dead when the
	# vehicle was still rolling or the tap was quick.
	_act_btn = _touch_button("E", Vector2(-130, -270), Vector2(90, 90), false, TEAL, "act")
	_act_btn.add_theme_font_size_override("font_size", 28)
	_act_btn.button_down.connect(func() -> void: Game.touch_interact = true)
	touch_ui.add_child(_act_btn)
	_jump_btn = _touch_button("JUMP", Vector2(-130, -150), Vector2(100, 100), false, TEAL, "jump")
	_jump_btn.button_down.connect(func() -> void: Game.touch_jump = true)
	touch_ui.add_child(_jump_btn)
	_run_btn = _touch_button("RUN", Vector2(-250, -160), Vector2(80, 80), false, TEAL, "run")
	# FIX-22 sprint modes: HOLD (default) sets touch_run while the
	# button is held; TOGGLE flips it on each tap (the player clears
	# it when the player stops, crouches or leaves the on-foot modes).
	_run_btn.button_down.connect(func() -> void:
		if Settings.sprint_mode == Settings.SprintMode.TOGGLE:
			Game.touch_run = not Game.touch_run
		else:
			Game.touch_run = true)
	_run_btn.button_up.connect(func() -> void:
		if Settings.sprint_mode == Settings.SprintMode.HOLD:
			Game.touch_run = false)
	touch_ui.add_child(_run_btn)
	# The touch system must not claim a touch that starts on a
	# button, the HUD pause button, or the minimap — those keep
	# their own input. Everything else is joystick / camera.
	_touch_controls.set_blocking_controls([_steer_l_btn, _steer_r_btn, _gas_btn, _rev_btn, _brake_btn, _light_btn, _act_btn, _jump_btn, _run_btn, _crouch_btn, _recenter_btn, _pause_btn, _minimap])
	add_child(touch_ui)
	_apply_controls_side()
	_layout_touch()
	touch_ui.visible = false

# FIX-17: every touch button's canonical rect (pos/size + which cluster
# it belongs to) is recorded here, so _apply_controls_side can re-place
# all of them when the user flips the controls side in Settings.
# FIX-22: _touch_ids maps each button to its HUD-customization id
# (used by the drag editor and the per-control saved offset).
var _touch_rects: Dictionary = {}
var _touch_ids: Dictionary = {}

func _touch_button(text: String, pos: Vector2, size: Vector2, on_move_side: bool = false, accent: Color = TEAL, hud_id: String = "") -> Button:
	var b := Button.new()
	b.text = text
	_touch_rects[b] = [pos, size, on_move_side]
	_touch_ids[b] = hud_id
	_place_touch(b, pos, size, on_move_side)
	_style_button(b, true, accent)
	return b

# Places a touch button by its CANONICAL rect: action buttons are
# defined from BOTTOM_RIGHT, move-cluster buttons from BOTTOM_LEFT.
# When Controls side = Right the whole layout mirrors (the rect is
# flipped to the opposite corner), like LHD vs RHD cars.
# FIX-22: the HUD scale setting scales the button, and the saved
# per-control offset (screen space, applied after mirroring) moves it.
func _place_touch(b: Control, pos: Vector2, size: Vector2, on_move_side: bool) -> void:
	var anchor := Control.PRESET_BOTTOM_RIGHT
	var p := pos
	var s := size * Settings.hud_scale
	if on_move_side:
		anchor = Control.PRESET_BOTTOM_LEFT if Settings.controls_side == Settings.ControlsSide.LEFT else Control.PRESET_BOTTOM_RIGHT
	else:
		anchor = Control.PRESET_BOTTOM_RIGHT if Settings.controls_side == Settings.ControlsSide.LEFT else Control.PRESET_BOTTOM_LEFT
	if Settings.controls_side == Settings.ControlsSide.RIGHT:
		p = Vector2(-pos.x - s.x, pos.y)
	var id := String(_touch_ids.get(b, ""))
	p += Settings.hud_offset(id)
	b.set_anchors_preset(anchor)
	b.offset_left = p.x
	b.offset_top = p.y
	b.offset_right = p.x + s.x
	b.offset_bottom = p.y + s.y

# FIX-20: the joystick metrics live in TouchControls now (it owns
# the fixed base). This just forwards the size change so the base
# re-lays-out when the user picks a new size in Settings.
func _apply_joystick_size() -> void:
	if _touch_controls != null:
		_touch_controls.apply_layout()

# FIX-15: one button set, two layouts. Driving shows the pedals,
# REV, BRAKE and LIGHT and the big EXIT; on foot hides them, shows
# JUMP + RUN and the contextual E. FIX-20: JUMP is hidden while
# driving (the Mule has no jump mechanic) and EXIT is big.
# NOTE: repositioning uses explicit offsets (_set_touch_rect), NOT
# .position. Setting .position on a Control already in the tree stores
# an ABSOLUTE position (Godot resolves the anchor at set time), so the
# first _layout_touch put E/JUMP off-screen at negative coords.
func _set_touch_rect(b: Button, pos: Vector2, size: Vector2) -> void:
	_touch_rects[b] = [pos, size, false]
	_place_touch(b, pos, size, false)

# FIX-17: mirrors the whole touch layout for the chosen controls side
# and (re)applies the joystick size. Called at build, from the Settings
# rows, and from _process as a safety net if a setting changed.
func _apply_controls_side() -> void:
	for b in _touch_rects.keys():
		var r: Array = _touch_rects[b]
		_place_touch(b, r[0], r[1], r[2])
	_apply_joystick_size()
	_touch_side = Settings.controls_side
	_touch_steering = Settings.steering_mode

func _layout_touch() -> void:
	var d := Game.driving
	_gas_btn.visible = d
	_rev_btn.visible = d
	_brake_btn.visible = d
	_light_btn.visible = d
	_run_btn.visible = not d
	_jump_btn.visible = not d
	_crouch_btn.visible = not d
	# FIX-21: RECENTER is live in both modes (camera reset behind
	# the character / vehicle). The joystick visual shows on foot,
	# or while driving only in joystick-steering mode — in FIX-20
	# the grey MOVE square sat behind the steer buttons.
	_recenter_btn.visible = true
	# FIX-19: while seated the action button is the exit — label it
	# EXIT so nobody has to guess; on foot it is the interact key.
	_act_btn.text = "EXIT" if d else "E"
	# FIX-17: driving shows the steer buttons OR the joystick, never
	# both; on foot the joystick is always the move control.
	# FIX-22: wheel mode shows the steering wheel instead of the
	# steer buttons (and instead of the joystick).
	var joy_mode := Settings.steering_mode == Settings.Steering.JOYSTICK
	var wheel_mode := Settings.steering_mode == Settings.Steering.WHEEL
	_steer_l_btn.visible = d and not joy_mode and not wheel_mode
	_steer_r_btn.visible = d and not joy_mode and not wheel_mode
	if _touch_controls != null:
		_touch_controls.set_joystick_visible(not d or joy_mode)
		_touch_controls.set_wheel_visible(d and wheel_mode)
	_apply_hud_style()
	if d:
		_set_touch_rect(_act_btn, Vector2(-140, -280), Vector2(100, 70))
		_act_btn.add_theme_font_size_override("font_size", 20)
		_set_touch_rect(_recenter_btn, Vector2(-270, -250), Vector2(90, 60))
	else:
		_set_touch_rect(_act_btn, Vector2(-130, -270), Vector2(90, 90))
		_act_btn.add_theme_font_size_override("font_size", 28)
		_set_touch_rect(_jump_btn, Vector2(-130, -150), Vector2(100, 100))
		_set_touch_rect(_run_btn, Vector2(-250, -160), Vector2(80, 80))
		_set_touch_rect(_crouch_btn, Vector2(-250, -260), Vector2(110, 80))
		_set_touch_rect(_recenter_btn, Vector2(-360, -250), Vector2(80, 60))
	_touch_driving = d

# ---------------- HUD customization (FIX-22) ----------------

var hud_editing: bool = false
var _hud_edit_bar: Control = null

func _apply_hud_style() -> void:
	if touch_ui != null:
		touch_ui.modulate.a = Settings.hud_opacity

func _build_hud_edit_bar() -> void:
	_hud_edit_bar = PanelContainer.new()
	_hud_edit_bar.add_theme_stylebox_override("panel", _panel_style())
	_hud_edit_bar.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_hud_edit_bar.offset_top = 16.0
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 12)
	_hud_edit_bar.add_child(hb)
	var hint := Label.new()
	hint.text = "Drag a control to move it"
	hint.add_theme_color_override("font_color", Color.WHITE)
	hb.add_child(hint)
	var done_btn := _make_button("DONE")
	done_btn.pressed.connect(func() -> void: exit_hud_edit())
	hb.add_child(done_btn)
	var reset_btn := _make_button("RESET", false)
	reset_btn.pressed.connect(func() -> void: reset_hud_layout())
	hb.add_child(reset_btn)
	_hud_edit_bar.visible = false
	add_child(_hud_edit_bar)

# Which draggable control (by HUD id) sits under a screen point.
# The joystick and the steering wheel share the "joystick" id (same
# home). Buttons are checked in reverse add order so the topmost
# one wins when two overlap.
func hud_control_at(pos: Vector2) -> String:
	if _touch_controls != null:
		if _touch_controls.wheel_rect().has_point(pos):
			return "joystick"
		if _touch_controls.joystick_rect().has_point(pos):
			return "joystick"
	var keys := _touch_ids.keys()
	keys.reverse()
	for b in keys:
		var c := b as Control
		if c != null and c.visible and c.get_global_rect().has_point(pos):
			return String(_touch_ids[b])
	return ""

func hud_control_rect(id: String) -> Rect2:
	if id == "joystick":
		if _touch_controls != null:
			# NOTE: _touch_controls is untyped (var = null), so the
			# result must be explicitly typed — `:=` fails to parse.
			var r: Rect2 = _touch_controls.joystick_rect()
			if not r.has_area():
				r = _touch_controls.wheel_rect()
			return r
		return Rect2()
	for b in _touch_ids.keys():
		if String(_touch_ids[b]) == id:
			return (b as Control).get_global_rect()
	return Rect2()

func _hud_all_ids() -> Array:
	var ids: Array = ["joystick"]
	for b in _touch_ids.keys():
		ids.append(String(_touch_ids[b]))
	return ids

# Moves a control so its centre lands at new_center. The saved
# offset is the DELTA from the control's current position, so the
# edit is independent of the driving/on-foot layout. Returns false
# (and leaves the control where it was) when the new spot would
# overlap another visible control; the position is clamped to the
# screen so a control can never be dragged outside it.
func hud_move_control(id: String, new_center: Vector2) -> bool:
	var rect := hud_control_rect(id)
	if not rect.has_area():
		return false
	var vp := get_viewport().get_visible_rect().size
	var half := rect.size * 0.5
	var clamped := Vector2(
		clampf(new_center.x, half.x + 8.0, vp.x - half.x - 8.0),
		clampf(new_center.y, half.y + 8.0, vp.y - half.y - 8.0))
	var new_rect := Rect2(clamped - half, rect.size)
	for other_id in _hud_all_ids():
		if String(other_id) == id:
			continue
		var orect := hud_control_rect(String(other_id))
		if not orect.has_area():
			continue
		if new_rect.grow(-4.0).intersects(orect.grow(-4.0)):
			Game.toast("Controls can't overlap — pick another spot.", "warning")
			return false
	var delta := clamped - rect.get_center()
	Settings.hud_offsets[id] = Settings.hud_offset(id) + delta
	_reapply_hud_control(id)
	return true

func _reapply_hud_control(id: String) -> void:
	if id == "joystick":
		if _touch_controls != null:
			_touch_controls.apply_layout()
		return
	for b in _touch_ids.keys():
		if String(_touch_ids[b]) == id:
			var r: Array = _touch_rects[b]
			_place_touch(b, r[0], r[1], r[2])
			return

func hud_drag_end(_id: String) -> void:
	Settings.save_settings()

func enter_hud_edit() -> void:
	if hud_editing:
		return
	hud_editing = true
	settings_screen.visible = false
	_hud_edit_bar.visible = true
	# Force the touch controls visible for the current mode so the
	# user can drag them. The layout matches the mode the game was
	# paused in — pause on foot to move the on-foot controls, pause
	# while driving to move the driving controls.
	touch_ui.visible = true
	_layout_touch()
	Game.toast("Drag a control to move it. DONE saves, RESET restores defaults.", "info")

func exit_hud_edit() -> void:
	if not hud_editing:
		return
	hud_editing = false
	_hud_edit_bar.visible = false
	Settings.save_settings()
	settings_screen.visible = true
	touch_ui.visible = Game.show_touch and Game.state == Game.State.PLAYING
	_layout_touch()

func reset_hud_layout() -> void:
	Settings.hud_offsets.clear()
	Settings.hud_scale = 1.0
	Settings.hud_opacity = 1.0
	Settings.save_settings()
	_apply_controls_side()
	_layout_touch()
	if _touch_controls != null:
		_touch_controls.apply_layout()
	_apply_hud_style()
	Game.toast("HUD layout reset to defaults.", "info")

# ---------------- HUD update (10 Hz) ----------------

# FIX-20: the UI CanvasLayer runs with process_mode ALWAYS (set in
# Main), so this _input still fires while the tree is paused — that
# is how ESC / P resumes from the pause menu, since Main itself is
# paused and never sees _unhandled_input then.
func _input(event: InputEvent) -> void:
	if Game.state == Game.State.PAUSED and event.is_action_pressed("pause"):
		main_ref.resume_game()

func _process(delta: float) -> void:
	# FIX-21 responsive layout: the joystick home is an absolute
	# position (viewport-derived), unlike the anchor-based buttons —
	# so a viewport resize (orientation change, split-screen, window
	# resize) must re-lay it out, or the joystick stays stranded at
	# the old screen size.
	var vp := get_viewport().get_visible_rect().size
	if vp != _last_vp_size:
		_last_vp_size = vp
		if _touch_controls != null:
			_touch_controls.apply_layout()
	if Game.state != Game.State.PLAYING or main_ref == null:
		return
	# FIX-15: re-layout the touch buttons the moment the driving state
	# flips. FIX-19: the E button is gated on Main's entry state — it
	# only appears on foot at the driver door (entry_allowed), and
	# while driving it is the exit button.
	# FIX-17: also re-apply if the steering mode or controls side
	# changed (Settings rows already call this live; this is the
	# safety net for any other path).
	if Game.driving != _touch_driving:
		_layout_touch()
	if Settings.steering_mode != _touch_steering or Settings.controls_side != _touch_side:
		_apply_controls_side()
		_layout_touch()
	# FIX-20: the E button is the interact/exit key — it only appears
	# when an interaction is actually available (vehicle driver door,
	# or a building door in range) or while seated (exit). Near the
	# vehicle on the wrong side it stays hidden; the prompt explains why.
	_act_btn.visible = Game.control_mode == Game.ControlMode.IN_VEHICLE or main_ref.interaction_available
	_light_btn.modulate = Color(1.0, 0.9, 0.4) if main_ref.vehicle.headlights_on else Color(1, 1, 1, 0.7)
	# FIX-21: the CROUCH button glows while crouched (toggle feedback).
	_crouch_btn.modulate = Color(1.0, 0.9, 0.4) if main_ref.player.crouched else Color(1, 1, 1, 1)
	# FIX-22: the RUN button glows while sprint is toggled on.
	_run_btn.modulate = Color(1.0, 0.9, 0.4) if Game.touch_run else Color(1, 1, 1, 1)
	_hud_timer += delta
	if _hud_timer < 0.1:
		return
	_hud_timer = 0.0
	_clock_label.text = "%s %s" % [TimeWeather.weather_icon(), TimeWeather.time_string()]
	_objective_label.text = main_ref.mission.objective_label
	if main_ref.mission.state == "pickup" or main_ref.mission.state == "deliver":
		_objective_label.text += "  ·  %d m" % int(main_ref.mission.objective_distance())
	if Game.driving:
		_speed_label.text = "%d km/h" % int(main_ref.vehicle.speed_kmh)
		_speed_label.visible = true
	else:
		_speed_label.visible = false
	# FIX-20: the prompt comes from Main's unified interaction state
	# machine — ENTER VEHICLE only at the driver door, MOVE TO DRIVER
	# SIDE from the wrong side, OPEN/CLOSE DOOR at a building door,
	# nothing when far away.
	if Game.control_mode == Game.ControlMode.IN_VEHICLE:
		_prompt_label.text = "E — Exit vehicle"
	elif Game.control_mode == Game.ControlMode.ENTERING_VEHICLE:
		_prompt_label.text = "Getting in…"
	elif Game.control_mode == Game.ControlMode.EXITING_VEHICLE:
		_prompt_label.text = "Getting out…"
	elif Game.control_mode == Game.ControlMode.INTERACTING:
		_prompt_label.text = "Opening…"
	elif main_ref.interaction_prompt != "":
		_prompt_label.text = main_ref.interaction_prompt
	elif main_ref.player != null and main_ref.player.vault_available:
		# FIX-22: the vault prompt — JUMP (Space / JUMP button)
		# vaults over the low obstacle ahead instead of jumping.
		_prompt_label.text = "VAULT  (JUMP)"
	else:
		_prompt_label.text = "Walk to the Mule — then press E to drive"
	_minimap.queue_redraw()

