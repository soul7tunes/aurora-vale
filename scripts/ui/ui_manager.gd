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
var _compass_label: Label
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
var _joy_active: bool = false
var _joy_touch_index: int = -1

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

func _style_button(b: Button, primary: bool = true) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = TEAL if primary else PAPER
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
	hover.bg_color = (TEAL if primary else PAPER).lightened(0.12)
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = (TEAL if primary else PAPER).darkened(0.12)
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
	# Objective (top-left).
	var obj_panel := PanelContainer.new()
	obj_panel.position = Vector2(16, 14)
	obj_panel.add_theme_stylebox_override("panel", _panel_style())
	_objective_label = Label.new()
	_objective_label.add_theme_font_size_override("font_size", 16)
	_objective_label.add_theme_color_override("font_color", Color.WHITE)
	_objective_label.text = "Welcome to Aurora Vale"
	obj_panel.add_child(_objective_label)
	hud.add_child(obj_panel)
	# Compass strip (top-centre).
	_compass_label = Label.new()
	_compass_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_compass_label.position = Vector2(-260, 14)
	_compass_label.size = Vector2(520, 28)
	_compass_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_compass_label.add_theme_font_size_override("font_size", 16)
	_compass_label.add_theme_color_override("font_color", Color.WHITE)
	_compass_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	_compass_label.add_theme_constant_override("shadow_offset_x", 1)
	_compass_label.add_theme_constant_override("shadow_offset_y", 1)
	hud.add_child(_compass_label)
	# Clock + coins (top-right).
	var info := HBoxContainer.new()
	info.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	info.position = Vector2(-330, 14)
	info.add_theme_constant_override("separation", 8)
	_clock_label = _chip_label("☀ 17:30")
	info.add_child(_clock_label)
	_coins_label = _chip_label("◆ 200")
	info.add_child(_coins_label)
	hud.add_child(info)
	# Toasts (below compass).
	_toast_box = VBoxContainer.new()
	_toast_box.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_toast_box.position = Vector2(-300, 52)
	_toast_box.size = Vector2(600, 120)
	_toast_box.add_theme_constant_override("separation", 6)
	hud.add_child(_toast_box)
	# Minimap (bottom-left).
	_minimap = MinimapScript.new()
	_minimap.main_ref = main_ref
	_minimap.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_minimap.position = Vector2(16, -166)
	_minimap.size = Vector2(150, 150)
	hud.add_child(_minimap)
	# Speedometer (bottom-right).
	_speed_label = Label.new()
	_speed_label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_speed_label.position = Vector2(-220, -96)
	_speed_label.size = Vector2(200, 64)
	_speed_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_speed_label.add_theme_font_size_override("font_size", 36)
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
	# Virtual joystick (left edge, ABOVE the minimap so they never overlap).
	_joystick_base = Control.new()
	_joystick_base.position = Vector2(30, -400)
	_joystick_base.size = Vector2(160, 160)
	_joystick_base.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_joystick_base.mouse_filter = Control.MOUSE_FILTER_STOP
	var base_draw := ColorRect.new()
	# Dark base: reads on pale day ground AND on dark night ground
	# (a white base vanished against the pale valley floor).
	# FIX-12: children MUST ignore the mouse, or they swallow every
	# touch themselves and the base's gui_input never fires — the
	# joystick was completely dead (knob + base both default to STOP).
	base_draw.color = Color(0, 0, 0, 0.35)
	base_draw.mouse_filter = Control.MOUSE_FILTER_IGNORE
	base_draw.set_anchors_preset(Control.PRESET_FULL_RECT)
	_joystick_base.add_child(base_draw)
	_joystick_knob = ColorRect.new()
	_joystick_knob.color = Color(1, 1, 1, 0.75)
	_joystick_knob.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_joystick_knob.size = Vector2(64, 64)
	_joystick_knob.position = Vector2(48, 48)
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
	_joystick_base.gui_input.connect(_on_joystick_input)
	touch_ui.add_child(_joystick_base)
	# Pedals + actions (bottom-right).
	var gas := _touch_button("GAS", Vector2(-190, -230), Vector2(90, 90))
	gas.button_down.connect(func() -> void: Game.touch_throttle = 1.0)
	gas.button_up.connect(func() -> void: Game.touch_throttle = 0.0)
	touch_ui.add_child(gas)
	var brake_b := _touch_button("BRAKE", Vector2(-290, -210), Vector2(80, 70))
	brake_b.button_down.connect(func() -> void: Game.touch_brake = 1.0)
	brake_b.button_up.connect(func() -> void: Game.touch_brake = 0.0)
	touch_ui.add_child(brake_b)
	var jump_b := _touch_button("JUMP", Vector2(-190, -330), Vector2(80, 60))
	jump_b.pressed.connect(func() -> void: Game.touch_jump = true)
	touch_ui.add_child(jump_b)
	var act_b := _touch_button("E", Vector2(-290, -300), Vector2(70, 60))
	act_b.pressed.connect(func() -> void: Game.touch_interact = true)
	touch_ui.add_child(act_b)
	# Steering buttons (bottom-centre): hold to steer left / right while
	# driving. The joystick's X axis steers too; these make it obvious.
	var steer_l := _touch_button("◀", Vector2(-85, -140), Vector2(70, 70), Control.PRESET_CENTER_BOTTOM)
	steer_l.button_down.connect(func() -> void: Game.touch_steer = -1.0)
	steer_l.button_up.connect(func() -> void: Game.touch_steer = 0.0)
	touch_ui.add_child(steer_l)
	var steer_r := _touch_button("▶", Vector2(15, -140), Vector2(70, 70), Control.PRESET_CENTER_BOTTOM)
	steer_r.button_down.connect(func() -> void: Game.touch_steer = 1.0)
	steer_r.button_up.connect(func() -> void: Game.touch_steer = 0.0)
	touch_ui.add_child(steer_r)
	# Reverse (bottom-right, next to BRAKE): hold to back up. Reverse
	# speed is auto-limited to ~20 km/h by the vehicle.
	var rev_b := _touch_button("REV", Vector2(-380, -210), Vector2(80, 70))
	rev_b.button_down.connect(func() -> void: Game.touch_reverse = 1.0)
	rev_b.button_up.connect(func() -> void: Game.touch_reverse = 0.0)
	touch_ui.add_child(rev_b)
	# FIX-12: the pause button was anchored BOTTOM_RIGHT with a positive
	# y offset, so it sat BELOW the bottom edge — invisible and untappable
	# on every phone. It now sits top-right, just under the clock/coins.
	var pause_b := _touch_button("II", Vector2(-70, 58), Vector2(56, 44), Control.PRESET_TOP_RIGHT)
	pause_b.pressed.connect(func() -> void:
		if Game.state == Game.State.PLAYING:
			main_ref.pause_game())
	touch_ui.add_child(pause_b)
	touch_ui.visible = false
	add_child(touch_ui)

func _touch_button(text: String, pos: Vector2, size: Vector2, anchor: int = Control.PRESET_BOTTOM_RIGHT) -> Button:
	var b := Button.new()
	b.text = text
	b.set_anchors_preset(anchor)
	b.position = pos
	b.size = size
	_style_button(b, true)
	return b

func _on_joystick_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			_joy_active = true
			_joy_touch_index = st.index
		elif st.index == _joy_touch_index:
			_joy_active = false
			_joy_touch_index = -1
			Game.touch_move = Vector2.ZERO
			Game.touch_steer = 0.0
			_joystick_knob.position = Vector2(48, 48)
	elif event is InputEventScreenDrag and _joy_active:
		var sd := event as InputEventScreenDrag
		if sd.index != _joy_touch_index:
			return
		# FIX-12: use the drag event's own position. get_local_mouse_position()
		# follows the mouse, which a touch-only phone never moves, so the
		# knob math was reading a stale (0,0) on real devices.
		var local: Vector2 = _joystick_base.get_global_transform_with_canvas().affine_inverse() * sd.position - Vector2(80, 80)
		var clamped := local.limit_length(56.0)
		_joystick_knob.position = Vector2(48, 48) + clamped
		var v := clamped / 56.0
		Game.touch_move = Vector2(v.x, v.y)
		Game.touch_steer = v.x
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_joy_active = mb.pressed
			if not mb.pressed:
				Game.touch_move = Vector2.ZERO
				Game.touch_steer = 0.0
				_joystick_knob.position = Vector2(48, 48)
	elif event is InputEventMouseMotion and _joy_active:
		var local2: Vector2 = _joystick_base.get_local_mouse_position() - Vector2(80, 80)
		var clamped2 := local2.limit_length(56.0)
		_joystick_knob.position = Vector2(48, 48) + clamped2
		var v2 := clamped2 / 56.0
		Game.touch_move = Vector2(v2.x, v2.y)
		Game.touch_steer = v2.x

# ---------------- HUD update (10 Hz) ----------------

func _process(delta: float) -> void:
	if Game.state != Game.State.PLAYING or main_ref == null:
		return
	_hud_timer += delta
	if _hud_timer < 0.1:
		return
	_hud_timer = 0.0
	_clock_label.text = "%s %s" % [TimeWeather.weather_icon(), TimeWeather.time_string()]
	_objective_label.text = main_ref.mission.objective_label
	if main_ref.mission.state == "pickup" or main_ref.mission.state == "deliver":
		_objective_label.text += "  ·  %d m" % int(main_ref.mission.objective_distance())
	_compass_label.text = _compass_text()
	if Game.driving:
		_speed_label.text = "%d km/h" % int(main_ref.vehicle.speed_kmh)
		_speed_label.visible = true
	else:
		_speed_label.visible = false
	if Game.driving:
		_prompt_label.text = "E — Exit vehicle"
	elif main_ref.player.global_position.distance_to(main_ref.vehicle.global_position) < 8.0:
		_prompt_label.text = "E — Enter the Mule"
	else:
		_prompt_label.text = "Walk to the Mule — then press E to drive"
	_minimap.queue_redraw()

func _compass_text() -> String:
	var yaw: float = main_ref.rig.yaw
	# Camera yaw 0 faces -Z (north). Heading in degrees.
	var heading := fmod(-yaw * 180.0 / PI, 360.0)
	if heading < 0.0:
		heading += 360.0
	var dirs := ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
	var idx := int(round(heading / 45.0)) % 8
	var marker := ""
	if main_ref.mission.state == "pickup" or main_ref.mission.state == "deliver":
		var to_obj: Vector3 = main_ref.mission.objective_pos - main_ref.player.global_position
		var obj_angle := atan2(to_obj.x, -to_obj.z) * 180.0 / PI
		var rel := fmod(obj_angle - heading + 540.0, 360.0) - 180.0
		marker = "   ◆ %s %d°" % ["◀" if rel < -15.0 else ("▶" if rel > 15.0 else "▲"), int(absf(rel))]
	return "N — E — S — W    ·    %s %d°%s" % [dirs[idx], int(heading), marker]
