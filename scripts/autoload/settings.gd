extends Node
# Settings — quality tiers (Low / Medium / High / Auto) + audio + accessibility.
# Persists to user://settings.cfg. Quality changes apply live where possible.

enum Quality { LOW, MEDIUM, HIGH, AUTO }
enum Steering { BUTTONS, JOYSTICK, WHEEL }
enum ControlsSide { LEFT, RIGHT }
enum JoySize { SMALL, MEDIUM, LARGE }
enum CrouchMode { TOGGLE, HOLD }
enum SprintMode { HOLD, TOGGLE }

const SETTINGS_PATH := "user://settings.cfg"

var quality: int = Quality.AUTO
var music_volume: float = 0.7
var sfx_volume: float = 0.8
var ui_volume: float = 0.8
var invert_y: bool = false
var camera_sensitivity: float = 1.0
var top_speed_kmh: int = 108
var font_scale: float = 1.0
var subtitles: bool = true
# FIX-17 touch controls: steering mode (steer buttons vs joystick),
# controls side (Left = India/UK/Japan, Right = USA/Europe — the
# layout mirrors, like LHD vs RHD cars), joystick size.
var steering_mode: int = Steering.BUTTONS
var controls_side: int = ControlsSide.LEFT
var joystick_size: int = JoySize.MEDIUM
# FIX-21: on-foot follow distance (4.0-6.5 m, default 5.0 — the
# camera overhaul's framing) and crouch behaviour (toggle default,
# hold optional).
var camera_distance: float = 5.0
var crouch_mode: int = CrouchMode.TOGGLE
# FIX-22: sprint behaviour (hold default, toggle optional) and
# steering sensitivity (0.5-2.0, default 1.0 — multiplies the
# steering input before the Mule's speed-sensitive steering).
var sprint_mode: int = SprintMode.HOLD
var steering_sensitivity: float = 1.0
# FIX-22: HUD customization. hud_offsets maps a control id
# ("joystick", "jump", "run", "crouch", "act", "gas", "brake",
# "rev", "light", "recenter", "steer_l", "steer_r") to its offset
# in screen pixels from the default layout. hud_scale scales all
# touch controls (0.8-1.3), hud_opacity their opacity (0.4-1.0).
var hud_offsets: Dictionary = {}
var hud_scale: float = 1.0
var hud_opacity: float = 1.0

func hud_offset(id: String) -> Vector2:
	var v = hud_offsets.get(id, Vector2.ZERO)
	return v if v is Vector2 else Vector2.ZERO

var _applied_quality: int = Quality.MEDIUM

func _ready() -> void:
	load_settings()
	apply_quality()

func quality_name() -> String:
	match quality:
		Quality.LOW:
			return "Low"
		Quality.MEDIUM:
			return "Medium"
		Quality.HIGH:
			return "High"
		_:
			return "Auto"

func resolved_quality() -> int:
	if quality != Quality.AUTO:
		return quality
	# Auto-detect: unknown / headless hardware defaults to Medium, never High.
	if OS.has_feature("mobile"):
		return Quality.MEDIUM
	var mem_mb: int = OS.get_static_memory_usage() / 1048576
	# Static memory usage is not total RAM; use CPU count as a weak proxy.
	if OS.get_processor_count() >= 8:
		return Quality.HIGH
	return Quality.MEDIUM

func apply_quality() -> void:
	var q := resolved_quality()
	_applied_quality = q
	var viewport := get_viewport()
	if viewport == null:
		return
	# Renderer-level settings (Compatibility renderer: these are the live knobs).
	# Shadow distance is applied per-light by Main.apply_quality_to_world().
	match q:
		Quality.LOW:
			viewport.msaa_3d = Viewport.MSAA_DISABLED
		Quality.MEDIUM:
			viewport.msaa_3d = Viewport.MSAA_2X
		Quality.HIGH:
			viewport.msaa_3d = Viewport.MSAA_4X
	# Directional shadow size via project setting is static; per-tier shadow
	# on/off is applied by Main to the sun light node.
	var sun = get_tree().current_scene
	if sun != null and sun.has_method("apply_quality_to_world"):
		sun.call("apply_quality_to_world", q)

func applied_quality() -> int:
	return _applied_quality

func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("graphics", "quality", quality)
	cfg.set_value("audio", "music_volume", music_volume)
	cfg.set_value("audio", "sfx_volume", sfx_volume)
	cfg.set_value("audio", "ui_volume", ui_volume)
	cfg.set_value("controls", "invert_y", invert_y)
	cfg.set_value("controls", "camera_sensitivity", camera_sensitivity)
	cfg.set_value("controls", "top_speed_kmh", top_speed_kmh)
	cfg.set_value("controls", "steering_mode", steering_mode)
	cfg.set_value("controls", "controls_side", controls_side)
	cfg.set_value("controls", "joystick_size", joystick_size)
	cfg.set_value("controls", "camera_distance", camera_distance)
	cfg.set_value("controls", "crouch_mode", crouch_mode)
	cfg.set_value("controls", "sprint_mode", sprint_mode)
	cfg.set_value("controls", "steering_sensitivity", steering_sensitivity)
	cfg.set_value("hud", "offsets", hud_offsets)
	cfg.set_value("hud", "scale", hud_scale)
	cfg.set_value("hud", "opacity", hud_opacity)
	cfg.set_value("accessibility", "font_scale", font_scale)
	cfg.set_value("accessibility", "subtitles", subtitles)
	cfg.save(SETTINGS_PATH)

func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return
	quality = int(cfg.get_value("graphics", "quality", Quality.AUTO))
	music_volume = float(cfg.get_value("audio", "music_volume", 0.7))
	sfx_volume = float(cfg.get_value("audio", "sfx_volume", 0.8))
	ui_volume = float(cfg.get_value("audio", "ui_volume", 0.8))
	invert_y = bool(cfg.get_value("controls", "invert_y", false))
	camera_sensitivity = float(cfg.get_value("controls", "camera_sensitivity", 1.0))
	top_speed_kmh = int(cfg.get_value("controls", "top_speed_kmh", 108))
	steering_mode = int(cfg.get_value("controls", "steering_mode", Steering.BUTTONS))
	controls_side = int(cfg.get_value("controls", "controls_side", ControlsSide.LEFT))
	joystick_size = int(cfg.get_value("controls", "joystick_size", JoySize.MEDIUM))
	camera_distance = clampf(float(cfg.get_value("controls", "camera_distance", 5.0)), 4.0, 6.5)
	crouch_mode = int(cfg.get_value("controls", "crouch_mode", CrouchMode.TOGGLE))
	sprint_mode = int(cfg.get_value("controls", "sprint_mode", SprintMode.HOLD))
	steering_sensitivity = clampf(float(cfg.get_value("controls", "steering_sensitivity", 1.0)), 0.5, 2.0)
	var offs = cfg.get_value("hud", "offsets", {})
	hud_offsets = offs if offs is Dictionary else {}
	hud_scale = clampf(float(cfg.get_value("hud", "scale", 1.0)), 0.8, 1.3)
	hud_opacity = clampf(float(cfg.get_value("hud", "opacity", 1.0)), 0.4, 1.0)
	font_scale = float(cfg.get_value("accessibility", "font_scale", 1.0))
	subtitles = bool(cfg.get_value("accessibility", "subtitles", true))
