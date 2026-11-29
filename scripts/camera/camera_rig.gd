class_name CameraRig
extends Node3D
# Smooth follow rig: SpringArm3D for collision, damped position + yaw/pitch,
# speed-based FOV kick (70 -> 82), mouse orbit, no snapping. One rig serves
# both on-foot (close) and driving (far) modes with a damped blend.

var target: Node3D = null
var yaw: float = 0.0
var pitch: float = -0.32
var driving: bool = false
var menu_orbit: bool = false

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
	pitch = clampf(pitch - delta_pitch, -1.2, 0.6)
	_time_since_look = 0.0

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
	var desired_len := 9.5 if driving else 6.5
	var desired_height := 3.2 if driving else 2.2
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
	var focus: Vector3 = target.global_position + Vector3(0, desired_height, 0)
	global_position = global_position.lerp(focus, k)
	rotation.y = lerp_angle(rotation.y, yaw, k)
	rotation.x = lerpf(rotation.x, 0.0, k)
	_spring.spring_length = lerpf(_spring.spring_length, desired_len, 1.0 - exp(-4.0 * delta))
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
	global_position = target.global_position + Vector3(0, 3.0, 0)
	rotation.y = yaw
	_spring.spring_length = 9.5 if driving else 6.5
