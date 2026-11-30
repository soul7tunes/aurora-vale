class_name CameraRig
extends Node3D
# Smooth follow rig: SpringArm3D for collision, damped position + yaw/pitch,
# speed-based FOV kick (70 -> 82), mouse orbit, no snapping. One rig serves
# both on-foot (close) and driving (far) modes with a damped blend.
#
# FIX-21 camera overhaul (user screenshots 30 Nov 2026): the old framing
# was almost top-down — on-foot focus was target+2.2 m (ABOVE the 1.8 m
# character's head), distance 6.5 m, pitch -0.32, so the camera sat ~4.2 m
# up and 6.2 m back looking down at head height; driving was worse
# (9.5 m + 3.2 m focus = ~6.2 m up). New framing: on-foot distance 5.0 m
# (Settings.camera_distance, 4.0-6.5), focus at waist/chest height 1.2 m
# (0.9 m crouched), pitch -0.20 — camera ~2.2 m above ground, 5 m back,
# looking nearly level, character in the lower-middle of the frame.
# Driving: 8.0 m + 1.6 m focus. Pitch clamped to a comfortable
# third-person range (-0.85..0.35). Recenter returns the view behind
# the character / vehicle.

var target: Node3D = null
var yaw: float = 0.0
var pitch: float = -0.20
var driving: bool = false
var menu_orbit: bool = false

const DEFAULT_PITCH := -0.20
const PITCH_MIN := -0.85
const PITCH_MAX := 0.35
const ON_FOOT_FOCUS := 1.2
const CROUCH_FOCUS := 0.9
const DRIVING_FOCUS := 1.6
const DRIVING_DIST := 8.0

var _spring: SpringArm3D
var _camera: Camera3D
var _base_fov := 70.0
var _orbit_angle: float = 0.0
var _time_since_look: float = 99.0

func _ready() -> void:
	_spring = SpringArm3D.new()
	_spring.spring_length = 7.0
	_spring.margin = 0.4
	_spring.rotation.x = pitch
	add_child(_spring)
	_camera = Camera3D.new()
	_camera.fov = _base_fov
	_camera.far = 600.0
	_camera.near = 0.1
	_spring.add_child(_camera)
	_camera.position = Vector3.ZERO

func get_camera() -> Camera3D:
	return _camera

func add_look(delta_yaw: float, delta_pitch: float) -> void:
	yaw -= delta_yaw
	pitch = clampf(pitch - delta_pitch, PITCH_MIN, PITCH_MAX)
	_time_since_look = 0.0

# FIX-21: recenter the view behind the current target — behind the
# character's facing on foot, behind the vehicle's forward while
# driving — and back to the default pitch. The yaw/pitch targets are
# eased by the damping in _process, so the view swings smoothly
# instead of snapping.
func recenter() -> void:
	if target == null:
		return
	if driving and target is VehicleBody3D:
		var fwd := (target as VehicleBody3D).global_transform.basis.z
		yaw = atan2(-fwd.x, -fwd.z)
	elif target is Player:
		# Camera behind the character: rig yaw = facing yaw + PI
		# (the spring sits on the rig's +Z, the camera looks along
		# -Z — same +PI convention as the chase follow below).
		yaw = (target as Player).yaw + PI
	pitch = DEFAULT_PITCH
	_time_since_look = 0.0

# FIX-21: the spring's actual length after collision — the harness
# uses it to prove the camera shortens instead of clipping through
# a wall (hit length < desired length when backed against one).
func get_spring_hit_length() -> float:
	return _spring.get_hit_length()

func desired_distance() -> float:
	if driving:
		return DRIVING_DIST
	return clampf(Settings.camera_distance, 4.0, 6.5)

func _process(delta: float) -> void:
	if menu_orbit:
		_orbit_angle += delta * 0.05
		var centre := Vector3(-70.0, 3.0, -30.0)
		var r := 55.0
		global_position = centre + Vector3(cos(_orbit_angle) * r, 26.0, sin(_orbit_angle) * r)
		look_at(centre, Vector3.UP)
		return
	if target == null:
		return
	var k := 1.0 - exp(-6.0 * delta)
	# FIX-12 chase camera: while driving, the view eases around to face
	# the direction the vehicle is actually travelling, so a turn swings
	# the camera behind the truck like a normal driving game. Gentle
	# (1.2/s) so it never fights the player; any manual look (mouse or
	# right-half drag) pauses it for 1.5 s.
	# FIX-17: the same follow applies ON FOOT (slower, 0.8/s) — push
	# the joystick any way and the camera swings behind the character,
	# the "rotate" feel of GTA/PUBG. It only runs while the character
	# is actually moving, so standing still never moves the view.
	_time_since_look += delta
	if _time_since_look > 1.5:
		if driving and target is VehicleBody3D:
			var v := (target as VehicleBody3D).linear_velocity
			if v.length() > 2.0:
				var target_yaw := atan2(-v.x, -v.z)
				yaw = lerp_angle(yaw, target_yaw, 1.0 - exp(-1.2 * delta))
		elif not driving and target is CharacterBody3D:
			var pv := (target as CharacterBody3D).velocity
			if pv.length() > 1.0:
				var ptarget_yaw := atan2(-pv.x, -pv.z)
				yaw = lerp_angle(yaw, ptarget_yaw, 1.0 - exp(-0.8 * delta))
	# Follow position with damping; look direction from yaw/pitch.
	# FIX-21 framing: on-foot focus at waist/chest height (1.2 m,
	# 0.9 m crouched), driving focus at 1.6 m; distances from
	# desired_distance() (5.0 m on foot, 8.0 m driving).
	var focus_height := DRIVING_FOCUS if driving else ON_FOOT_FOCUS
	if not driving and target is Player and (target as Player).crouched:
		focus_height = CROUCH_FOCUS
	var focus: Vector3 = target.global_position + Vector3(0, focus_height, 0)
	global_position = global_position.lerp(focus, k)
	rotation.y = lerp_angle(rotation.y, yaw, k)
	rotation.x = lerpf(rotation.x, 0.0, k)
	_spring.spring_length = lerpf(_spring.spring_length, desired_distance(), 1.0 - exp(-4.0 * delta))
	_spring.rotation.x = lerpf(_spring.rotation.x, pitch, 1.0 - exp(-8.0 * delta))
	# FOV kick with speed (disabled by Reduce Motion).
	var target_fov := _base_fov
	if not Game.reduce_motion:
		var speed := 0.0
		if driving and target is VehicleBody3D:
			speed = (target as VehicleBody3D).linear_velocity.length()
		elif target is CharacterBody3D:
			speed = (target as CharacterBody3D).velocity.length()
		target_fov = _base_fov + clampf(speed / 30.0, 0.0, 1.0) * 12.0
	_camera.fov = lerpf(_camera.fov, target_fov, 1.0 - exp(-3.0 * delta))
	if target is Player:
		(target as Player).set_camera_yaw(yaw)

func snap_to_target() -> void:
	if target == null:
		return
	global_position = target.global_position + Vector3(0, ON_FOOT_FOCUS, 0)
	rotation.y = yaw
	_spring.spring_length = desired_distance()
