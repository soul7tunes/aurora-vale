class_name UIManager
extends CanvasLayer
# UIManager — all UI built in code (no fragile hand-written .tscn):
# main menu, HUD (objective, compass strip, time/weather/coins, speedometer,
# context prompt, toasts, minimap-lite), pause menu, settings screen,
# touch controls (virtual joystick + pedals + action buttons).

const MinimapScript := preload("res://scripts/ui/minimap.gd")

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
var _joy_zone: Control
var _joy_active: bool = false
var _joy_touch_index: int = -1
var _joy_home: Vector2 = Vector2(110, 352)
# FIX-17: the touch buttons, re-laid-out per state (driving vs on foot).
var _gas_btn: Button
var _brake_btn: Button
var _rev_btn: Button
var _light_btn: Button
var _act_btn: Button
var _jump_btn: Button
var _run_btn: Button
var _steer_l_btn: Button
var _steer_r_btn: Button
var _touch_driving: bool = false
var _touch_steering: int = -1
var _touch_side: int = -1

func setup(main_node: AuroraMain) -> void:
	main_ref = main_node
	_build_menu()
	_build_hud()
	_build_pause()
	_build_settings()
	_build_touch()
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
	quit_btn.pressed.connect(func() -> void: get_tree().quit())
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
	_speed_label = Label.new()
	_speed_label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_speed_label.position = Vector2(-260, -296)
	_speed_label.size = Vector2(240, 48)
	_speed_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_speed_label.add_theme_font_size_override("font_size", 32)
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
	var timer := get_tree().create_timer(5.0)
	timer.timeout.connect(func() -> void:
		if is_instance_valid(l):
			l.queue_free())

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
	# FIX-12: no separate Save button — quitting auto-saves (main.gd
	# quit_to_menu calls save_now), and missions auto-save on complete.
	# The pause menu is now just Resume / Settings / Quit.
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
	# FIX-17 move zone: the invisible area where the FLOATING joystick
	# lives (like PUBG/GTA). Added FIRST so the buttons (added later)
	# sit on top of it. The base appears where the thumb lands, so
	# every direction is reachable — the old fixed base only registered
	# touches that started ON its 160px circle, which is why on a real
	# phone it felt like it "only goes forward".
	_joy_zone = Control.new()
	_joy_zone.size = Vector2(576, 432)
	_joy_zone.mouse_filter = Control.MOUSE_FILTER_STOP
	_joy_zone.gui_input.connect(_on_joystick_input)
	touch_ui.add_child(_joy_zone)
	# Floating joystick visual: the circle that appears at the thumb.
	_joystick_base = Control.new()
	_joystick_base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var base_draw := ColorRect.new()
	# Dark base: reads on pale day ground AND on dark night ground
	# (a white base vanished against the pale valley floor).
	# FIX-12: children MUST ignore the mouse, or they swallow every
	# touch themselves and the zone's gui_input never fires.
	base_draw.color = Color(0, 0, 0, 0.35)
	base_draw.mouse_filter = Control.MOUSE_FILTER_IGNORE
	base_draw.set_anchors_preset(Control.PRESET_FULL_RECT)
	_joystick_base.add_child(base_draw)
	_joystick_knob = ColorRect.new()
	_joystick_knob.color = Color(1, 1, 1, 0.75)
	_joystick_knob.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_joystick_base.add_child(_joystick_knob)
	var move_label := Label.new()
	move_label.text = "MOVE"
	move_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	move_label.add_theme_font_size_override("font_size", 14)
	move_label.add_theme_color_override("font_color", Color(1, 1, 1, 0.9))
	move_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	# FIX-12: with a CENTER_BOTTOM anchor the label's left edge sits at
	# the parent's centre, so offset by -half the width to truly centre it
	# (it used to render half-clipped off the right edge of the base).
	move_label.position = Vector2(-80, -24)
	move_label.size = Vector2(160, 20)
	move_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_joystick_base.add_child(move_label)
	_joy_zone.add_child(_joystick_base)
	# FIX-17 steer buttons (driving, Buttons mode): hold to steer.
	# Thumb-zone position: bottom corner of the move side, big targets.
	_steer_l_btn = _touch_button("◀", Vector2(26, -140), Vector2(90, 80), true)
	_steer_l_btn.add_theme_font_size_override("font_size", 28)
	_steer_l_btn.button_down.connect(func() -> void: Game.touch_steer = -1.0)
	_steer_l_btn.button_up.connect(func() -> void: Game.touch_steer = 0.0)
	touch_ui.add_child(_steer_l_btn)
	_steer_r_btn = _touch_button("▶", Vector2(126, -140), Vector2(90, 80), true)
	_steer_r_btn.add_theme_font_size_override("font_size", 28)
	_steer_r_btn.button_down.connect(func() -> void: Game.touch_steer = 1.0)
	_steer_r_btn.button_up.connect(func() -> void: Game.touch_steer = 0.0)
	touch_ui.add_child(_steer_r_btn)
	# FIX-15 (Sample C Minimal): two button sets, one per state.
	# Driving: big gold GAS, REV (back, full speed), LIGHT, E, JUMP.
	# On foot: big E, JUMP, RUN (sprint). E + JUMP are the same buttons,
	# repositioned when the state changes (see _layout_touch).
	# FIX-17: the ◀ ▶ steer buttons are back for driving (default
	# Steering = Buttons); the joystick replaces them when the user
	# picks Steering = Joystick in Settings. Pause sits in the
	# top-right pill in the HUD.
	_gas_btn = _touch_button("GAS", Vector2(-130, -140), Vector2(110, 110), false, GOLD)
	_gas_btn.add_theme_font_size_override("font_size", 24)
	_gas_btn.button_down.connect(func() -> void: Game.touch_throttle = 1.0)
	_gas_btn.button_up.connect(func() -> void: Game.touch_throttle = 0.0)
	touch_ui.add_child(_gas_btn)
	# FIX-16: the button in the brake's spot IS the reverse (REV).
	# Hold it to go back at full speed (same top speed as forward);
	# it also brakes forward motion. FIX-19 adds a real BRAKE button
	# back beside it (the spec asks for both).
	_rev_btn = _touch_button("REV", Vector2(-230, -130), Vector2(80, 70))
	_rev_btn.button_down.connect(func() -> void: Game.touch_reverse = 1.0)
	_rev_btn.button_up.connect(func() -> void: Game.touch_reverse = 0.0)
	touch_ui.add_child(_rev_btn)
	_brake_btn = _touch_button("BRAKE", Vector2(-320, -130), Vector2(80, 70))
	_brake_btn.button_down.connect(func() -> void: Game.touch_brake = 1.0)
	_brake_btn.button_up.connect(func() -> void: Game.touch_brake = 0.0)
	touch_ui.add_child(_brake_btn)
	# LIGHT: toggles the Mule's headlights (SpotLight3D beams, range
	# 28 m). Keyboard L does the same; the button is the touch route.
	_light_btn = _touch_button("LIGHT", Vector2(-410, -120), Vector2(70, 60))
	_light_btn.pressed.connect(func() -> void:
		main_ref.vehicle.set_headlights(not main_ref.vehicle.headlights_on))
	touch_ui.add_child(_light_btn)
	_act_btn = _touch_button("E", Vector2(-130, -160), Vector2(100, 100))
	_act_btn.add_theme_font_size_override("font_size", 28)
	_act_btn.pressed.connect(func() -> void: Game.touch_interact = true)
	touch_ui.add_child(_act_btn)
	_jump_btn = _touch_button("JUMP", Vector2(-225, -230), Vector2(70, 70))
	_jump_btn.pressed.connect(func() -> void: Game.touch_jump = true)
	touch_ui.add_child(_jump_btn)
	_run_btn = _touch_button("RUN", Vector2(-225, -140), Vector2(70, 70))
	_run_btn.button_down.connect(func() -> void: Game.touch_run = true)
	_run_btn.button_up.connect(func() -> void: Game.touch_run = false)
	touch_ui.add_child(_run_btn)
	_apply_controls_side()
	_layout_touch()
	touch_ui.visible = false
	add_child(touch_ui)

# FIX-17: every touch button's canonical rect (pos/size + which cluster
# it belongs to) is recorded here, so _apply_controls_side can re-place
# all of them when the user flips the controls side in Settings.
var _touch_rects: Dictionary = {}

func _touch_button(text: String, pos: Vector2, size: Vector2, on_move_side: bool = false, accent: Color = TEAL) -> Button:
	var b := Button.new()
	b.text = text
	_touch_rects[b] = [pos, size, on_move_side]
	_place_touch(b, pos, size, on_move_side)
	_style_button(b, true, accent)
	return b

# Places a touch button by its CANONICAL rect: action buttons are
# defined from BOTTOM_RIGHT, move-cluster buttons from BOTTOM_LEFT.
# When Controls side = Right the whole layout mirrors (the rect is
# flipped to the opposite corner), like LHD vs RHD cars.
func _place_touch(b: Control, pos: Vector2, size: Vector2, on_move_side: bool) -> void:
	var anchor := Control.PRESET_BOTTOM_RIGHT
	var p := pos
	if on_move_side:
		anchor = Control.PRESET_BOTTOM_LEFT if Settings.controls_side == Settings.ControlsSide.LEFT else Control.PRESET_BOTTOM_RIGHT
	else:
		anchor = Control.PRESET_BOTTOM_RIGHT if Settings.controls_side == Settings.ControlsSide.LEFT else Control.PRESET_BOTTOM_LEFT
	if Settings.controls_side == Settings.ControlsSide.RIGHT:
		p = Vector2(-pos.x - size.x, pos.y)
	b.set_anchors_preset(anchor)
	b.offset_left = p.x
	b.offset_top = p.y
	b.offset_right = p.x + size.x
	b.offset_bottom = p.y + size.y

# FIX-17 joystick metrics by size setting: [base px, radius, knob px].
func _joy_metrics() -> Array:
	match Settings.joystick_size:
		Settings.JoySize.SMALL:
			return [140.0, 48.0, 56.0]
		Settings.JoySize.LARGE:
			return [190.0, 68.0, 76.0]
		_:
			return [160.0, 56.0, 64.0]

func _joy_home_centre() -> Vector2:
	# Home spot of the joystick base inside the zone (zone is 576x432).
	if Settings.controls_side == Settings.ControlsSide.RIGHT:
		return Vector2(576.0 - 110.0, 352.0)
	return Vector2(110.0, 352.0)

func _apply_joystick_size() -> void:
	var m := _joy_metrics()
	var base_px: float = m[0]
	var knob_px: float = m[2]
	_joystick_base.size = Vector2(base_px, base_px)
	_joystick_knob.size = Vector2(knob_px, knob_px)
	_joy_home = _joy_home_centre()
	_joystick_base.position = _joy_home - Vector2(base_px, base_px) * 0.5
	_joystick_knob.position = Vector2(base_px - knob_px, base_px - knob_px) * 0.5

# FIX-15: one button set, two layouts. Driving shows the pedals,
# REV, BRAKE and LIGHT and shrinks E/JUMP; on foot hides them, grows
# E, and shows RUN. FIX-19: the E button is gated on Main's entry
# state (see _process) — it only appears on foot at the driver door.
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
	if Settings.controls_side == Settings.ControlsSide.RIGHT:
		_joy_zone.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
		_joy_zone.offset_left = -576
		_joy_zone.offset_top = -432
		_joy_zone.offset_right = 0
		_joy_zone.offset_bottom = 0
	else:
		_joy_zone.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
		_joy_zone.offset_left = 0
		_joy_zone.offset_top = -432
		_joy_zone.offset_right = 576
		_joy_zone.offset_bottom = 0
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
	# FIX-19: while seated the action button is the exit — label it
	# EXIT so nobody has to guess; on foot it is the interact key.
	_act_btn.text = "EXIT" if d else "E"
	# FIX-17: driving shows the steer buttons OR the joystick, never
	# both; on foot the joystick is always the move control.
	var joy_mode := Settings.steering_mode == Settings.Steering.JOYSTICK
	_steer_l_btn.visible = d and not joy_mode
	_steer_r_btn.visible = d and not joy_mode
	_joy_zone.visible = not d or joy_mode
	if d:
		_set_touch_rect(_act_btn, Vector2(-90, -220), Vector2(70, 60))
		_act_btn.add_theme_font_size_override("font_size", 18)
		_set_touch_rect(_jump_btn, Vector2(-220, -220), Vector2(70, 60))
	else:
		_set_touch_rect(_act_btn, Vector2(-130, -160), Vector2(100, 100))
		_act_btn.add_theme_font_size_override("font_size", 28)
		_set_touch_rect(_jump_btn, Vector2(-225, -230), Vector2(70, 70))
	_touch_driving = d

# FIX-17: the input now comes from the move ZONE, not the base. On
# press the base jumps to where the thumb landed (floating joystick),
# so a touch anywhere in the zone starts a drag in any direction.
func _on_joystick_input(event: InputEvent) -> void:
	var m := _joy_metrics()
	var base_px: float = m[0]
	var radius: float = m[1]
	var knob_px: float = m[2]
	var knob_home := Vector2(base_px - knob_px, base_px - knob_px) * 0.5
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			# Base appears at the thumb, clamped so the whole circle
			# stays inside the zone (and therefore on screen).
			var local: Vector2 = _joy_zone.get_global_transform_with_canvas().affine_inverse() * st.position
			var centre := Vector2(
				clampf(local.x, base_px * 0.5, 576.0 - base_px * 0.5),
				clampf(local.y, base_px * 0.5, 432.0 - base_px * 0.5))
			_joystick_base.position = centre - Vector2(base_px, base_px) * 0.5
			_joy_active = true
			_joy_touch_index = st.index
		elif st.index == _joy_touch_index:
			_joy_active = false
			_joy_touch_index = -1
			Game.touch_move = Vector2.ZERO
			Game.touch_steer = 0.0
			_joystick_knob.position = knob_home
			_apply_joystick_size()
	elif event is InputEventScreenDrag and _joy_active:
		var sd := event as InputEventScreenDrag
		if sd.index != _joy_touch_index:
			return
		# FIX-12: use the drag event's own position. get_local_mouse_position()
		# follows the mouse, which a touch-only phone never moves, so the
		# knob math was reading a stale (0,0) on real devices.
		var local: Vector2 = _joy_zone.get_global_transform_with_canvas().affine_inverse() * sd.position
		var centre: Vector2 = _joystick_base.position + Vector2(base_px, base_px) * 0.5
		var clamped := (local - centre).limit_length(radius)
		_joystick_knob.position = knob_home + clamped
		var v := clamped / radius
		Game.touch_move = Vector2(v.x, v.y)
		Game.touch_steer = v.x
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				var local: Vector2 = _joy_zone.get_global_transform_with_canvas().affine_inverse() * mb.position
				var centre := Vector2(
					clampf(local.x, base_px * 0.5, 576.0 - base_px * 0.5),
					clampf(local.y, base_px * 0.5, 432.0 - base_px * 0.5))
				_joystick_base.position = centre - Vector2(base_px, base_px) * 0.5
			_joy_active = mb.pressed
			if not mb.pressed:
				Game.touch_move = Vector2.ZERO
				Game.touch_steer = 0.0
				_joystick_knob.position = knob_home
				_apply_joystick_size()
	elif event is InputEventMouseMotion and _joy_active:
		var local2: Vector2 = _joy_zone.get_local_mouse_position()
		var centre2: Vector2 = _joystick_base.position + Vector2(base_px, base_px) * 0.5
		var clamped2 := (local2 - centre2).limit_length(radius)
		_joystick_knob.position = knob_home + clamped2
		var v2 := clamped2 / radius
		Game.touch_move = Vector2(v2.x, v2.y)
		Game.touch_steer = v2.x

# ---------------- HUD update (10 Hz) ----------------

func _process(delta: float) -> void:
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
	# FIX-19: the E button is the interact/exit key — it only appears
	# when entry is actually allowed (at the driver door, vehicle
	# stopped) or while seated (exit). Near the vehicle on the wrong
	# side it stays hidden; the prompt explains why.
	_act_btn.visible = Game.control_mode == Game.ControlMode.IN_VEHICLE or main_ref.entry_allowed
	_light_btn.modulate = Color(1.0, 0.9, 0.4) if main_ref.vehicle.headlights_on else Color(1, 1, 1, 0.7)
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
	# FIX-19: the prompt comes from Main's entry state machine —
	# ENTER VEHICLE only at the driver door, MOVE TO DRIVER SIDE from
	# the wrong side, nothing when far away.
	if Game.control_mode == Game.ControlMode.IN_VEHICLE:
		_prompt_label.text = "E — Exit vehicle"
	elif Game.control_mode == Game.ControlMode.ENTERING_VEHICLE:
		_prompt_label.text = "Getting in…"
	elif Game.control_mode == Game.ControlMode.EXITING_VEHICLE:
		_prompt_label.text = "Getting out…"
	elif main_ref.entry_prompt != "":
		_prompt_label.text = main_ref.entry_prompt
	else:
		_prompt_label.text = "Walk to the Mule — then press E to drive"
	_minimap.queue_redraw()

