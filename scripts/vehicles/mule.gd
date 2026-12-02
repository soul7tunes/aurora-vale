class_name Mule
extends VehicleBody3D
# The Mule — starter pickup. VehicleBody3D + 4 VehicleWheel3D, arcade tuned:
# gravity 2x (engine gravity scale), low centre of mass, speed-sensitive
# steering, engine force with a top speed, handbrake drift. No separate
# brake (FIX-16: the BRAKE button became REV) — reverse is the brake:
# it first stops forward motion, then drives back at full speed.
# Procedural body: teal pickup with bed, parcel crate, headlights, tail lights.

const ENGINE_FORCE := 2600.0
const BRAKE_FORCE := 60.0
const STEER_MAX_LOW := 0.55
const STEER_MAX_HIGH := 0.14

# FIX-19 driver-side entry (RHD — India: the driver sits on the
# vehicle's RIGHT side). The Mule's forward is +Z local, so facing
# +Z its right side is local -X. The door marker is beside the cab
# (cab centre z=+0.55); the seat is inside the cab on that side.
const DRIVER_DOOR_LOCAL := Vector3(-1.35, 0.0, 0.55)
const SEAT_LOCAL := Vector3(-0.45, 1.05, 0.55)
const EXIT_LOCAL := Vector3(-2.3, 0.0, 0.55)
const ENTRY_RANGE := 2.4
const PROMPT_RANGE := 8.0

var speed_kmh: float = 0.0
var headlights_on: bool = false
var _wheels: Array[VehicleWheel3D] = []
var _steer: float = 0.0
var _brake_light_mat: StandardMaterial3D
var _headlight_l: SpotLight3D
var _headlight_r: SpotLight3D
var _engine_started: bool = false
var _door_marker: Node3D
var _door_beam_mat: StandardMaterial3D

func _ready() -> void:
	mass = 1400.0
	center_of_mass_mode = CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0, -0.35, 0.1)
	gravity_scale = 2.0
	_build_body()
	_build_wheels()
	_build_door_marker()

func _build_body() -> void:
	var teal := StandardMaterial3D.new()
	teal.albedo_color = Color(0.08, 0.45, 0.45)
	teal.roughness = 0.45
	teal.metallic = 0.35
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.12, 0.12, 0.14)
	dark.roughness = 0.6
	dark.metallic = 0.4
	var bed_m := StandardMaterial3D.new()
	bed_m.albedo_color = Color(0.20, 0.20, 0.22)
	bed_m.roughness = 0.8
	# Chassis.
	_add_box(Vector3(1.9, 0.5, 4.6), Vector3(0, 0.75, 0), teal)
	# Cab.
	_add_box(Vector3(1.8, 0.85, 1.7), Vector3(0, 1.4, 0.55), teal)
	# Windshield (dark, slanted look via thin box).
	_add_box(Vector3(1.7, 0.7, 0.08), Vector3(0, 1.45, 1.42), dark)
	# Bed walls + floor.
	_add_box(Vector3(1.9, 0.5, 2.0), Vector3(0, 1.15, -1.25), bed_m)
	_add_box(Vector3(0.1, 0.45, 2.0), Vector3(-0.9, 1.2, -1.25), teal)
	_add_box(Vector3(0.1, 0.45, 2.0), Vector3(0.9, 1.2, -1.25), teal)
	_add_box(Vector3(1.9, 0.45, 0.1), Vector3(0, 1.2, -2.25), teal)
	# Parcel crate in the bed.
	var crate := _add_box(Vector3(0.9, 0.9, 0.9), Vector3(0, 1.85, -1.25), _wood())
	crate.rotation.y = 0.3
	# Bumpers.
	_add_box(Vector3(2.0, 0.22, 0.25), Vector3(0, 0.55, 2.35), dark)
	_add_box(Vector3(2.0, 0.22, 0.25), Vector3(0, 0.55, -2.35), dark)
	# Headlight lenses (emissive).
	var lens_m := StandardMaterial3D.new()
	lens_m.albedo_color = Color(1.0, 0.95, 0.75)
	lens_m.emission_enabled = true
	lens_m.emission = Color(1.0, 0.9, 0.6)
	lens_m.emission_energy_multiplier = 0.6
	for hx in [-0.65, 0.65]:
		_add_box(Vector3(0.32, 0.18, 0.06), Vector3(hx, 0.85, 2.32), lens_m)
	# Tail lights.
	_brake_light_mat = StandardMaterial3D.new()
	_brake_light_mat.albedo_color = Color(0.7, 0.08, 0.08)
	_brake_light_mat.emission_enabled = true
	_brake_light_mat.emission = Color(0.9, 0.05, 0.05)
	_brake_light_mat.emission_energy_multiplier = 0.4
	for hx in [-0.8, 0.8]:
		_add_box(Vector3(0.25, 0.16, 0.06), Vector3(hx, 0.85, -2.32), _brake_light_mat)
	# Headlight beams.
	_headlight_l = _make_headlight(Vector3(-0.65, 0.85, 2.3))
	_headlight_r = _make_headlight(Vector3(0.65, 0.85, 2.3))
	# Body collision.
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.9, 1.1, 4.6)
	col.shape = shape
	col.position.y = 1.0
	add_child(col)

func _wood() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.72, 0.52, 0.28)
	m.roughness = 0.9
	return m

func _make_headlight(pos: Vector3) -> SpotLight3D:
	var s := SpotLight3D.new()
	s.position = pos
	s.rotation_degrees = Vector3(-8, 0, 0)
	s.light_color = Color(1.0, 0.92, 0.7)
	s.light_energy = 0.0
	s.spot_range = 28.0
	s.spot_angle = 32.0
	add_child(s)
	return s

func _add_box(size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	add_child(mi)
	return mi

func _build_wheels() -> void:
	var positions: Array[Vector3] = [
		Vector3(-0.95, 0.45, 1.55), Vector3(0.95, 0.45, 1.55),
		Vector3(-0.95, 0.45, -1.55), Vector3(0.95, 0.45, -1.55),
	]
	for i in range(4):
		var wheel := VehicleWheel3D.new()
		wheel.position = positions[i]
		wheel.wheel_radius = 0.45
		wheel.wheel_rest_length = 0.35
		wheel.suspension_travel = 0.25
		wheel.suspension_stiffness = 55.0
		wheel.suspension_max_force = 6000.0
		wheel.damping_compression = 4.5
		wheel.damping_relaxation = 4.5
		wheel.wheel_friction_slip = 2.2
		wheel.wheel_roll_influence = 0.12
		wheel.use_as_steering = i < 2
		wheel.use_as_traction = true
		# Visual tyre + hubcap (child mesh of the wheel node spins with it).
		var tyre := MeshInstance3D.new()
		var tm := CylinderMesh.new()
		tm.top_radius = 0.45
		tm.bottom_radius = 0.45
		tm.height = 0.35
		tyre.mesh = tm
		tyre.rotation.z = PI / 2.0
		var tmat := StandardMaterial3D.new()
		tmat.albedo_color = Color(0.08, 0.08, 0.09)
		tmat.roughness = 0.95
		tyre.material_override = tmat
		wheel.add_child(tyre)
		var hub := MeshInstance3D.new()
		var hm := CylinderMesh.new()
		hm.top_radius = 0.2
		hm.bottom_radius = 0.2
		hm.height = 0.37
		hub.mesh = hm
		hub.rotation.z = PI / 2.0
		var hmat := StandardMaterial3D.new()
		hmat.albedo_color = Color(0.75, 0.75, 0.78)
		hmat.roughness = 0.35
		hmat.metallic = 0.7
		hub.material_override = hmat
		wheel.add_child(hub)
		add_child(wheel)
		_wheels.append(wheel)

func set_headlights(on: bool) -> void:
	headlights_on = on
	var e := 3.0 if on else 0.0
	_headlight_l.light_energy = e
	_headlight_r.light_energy = e

# FIX-19: driver-side entry points (global space) and the visible
# door marker. The marker is a child of the vehicle so it follows it.
func driver_door_global() -> Vector3:
	return to_global(DRIVER_DOOR_LOCAL)

func seat_global() -> Vector3:
	return to_global(SEAT_LOCAL)

func exit_global() -> Vector3:
	return to_global(EXIT_LOCAL)

func is_moving() -> bool:
	return linear_velocity.length() > 0.5

func is_seat_occupied() -> bool:
	return Game.control_mode == Game.ControlMode.IN_VEHICLE

# True only when the player is on the driver side AND close to the
# door. The side check (local x < -0.9, outside the body on the
# driver side) stops entry through the vehicle from the passenger
# side or the front/back, which a bare distance check would allow.
func can_enter_at(pos: Vector3) -> bool:
	var local := to_local(pos)
	if local.x > -0.9:
		return false
	return pos.distance_to(driver_door_global()) <= ENTRY_RANGE

func set_door_marker_visible(v: bool) -> void:
	if _door_marker != null:
		_door_marker.visible = v

func _build_door_marker() -> void:
	_door_marker = Node3D.new()
	_door_marker.name = "DoorMarker"
	_door_marker.position = DRIVER_DOOR_LOCAL
	# Ground ring at the door (local y -0.55 puts it on the terrain,
	# since the vehicle origin sits ~0.6 m above ground).
	var ring_mat := StandardMaterial3D.new()
	ring_mat.albedo_color = Color(1.0, 0.8, 0.3)
	ring_mat.emission_enabled = true
	ring_mat.emission = Color(1.0, 0.75, 0.2)
	ring_mat.emission_energy_multiplier = 1.6
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.55
	torus.outer_radius = 0.75
	ring.mesh = torus
	ring.material_override = ring_mat
	ring.rotation.x = PI / 2.0
	ring.position.y = -0.55
	_door_marker.add_child(ring)
	# Vertical beam so the door is visible from a distance.
	_door_beam_mat = StandardMaterial3D.new()
	_door_beam_mat.albedo_color = Color(1.0, 0.8, 0.3, 0.55)
	_door_beam_mat.emission_enabled = true
	_door_beam_mat.emission = Color(1.0, 0.75, 0.2)
	_door_beam_mat.emission_energy_multiplier = 1.2
	_door_beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var beam := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.12, 2.0, 0.12)
	beam.mesh = bm
	beam.material_override = _door_beam_mat
	beam.position.y = 0.45
	_door_marker.add_child(beam)
	_door_marker.visible = false
	add_child(_door_marker)

func _process(_delta: float) -> void:
	# Gentle pulse so the door marker reads as an interaction point.
	if _door_marker != null and _door_marker.visible:
		var p := 0.75 + 0.25 * sin(Time.get_ticks_msec() / 350.0)
		_door_beam_mat.emission_energy_multiplier = 1.2 * p

func _physics_process(delta: float) -> void:
	if Game.state != Game.State.PLAYING or Game.control_mode != Game.ControlMode.IN_VEHICLE:
		engine_force = 0.0
		brake = 0.0
		speed_kmh = absf(linear_velocity.length()) * 3.6
		return
	var steer_input := Input.get_axis("move_left", "move_right")
	if absf(Game.touch_steer) > 0.05:
		steer_input = Game.touch_steer
	# FIX-22: steering sensitivity (Settings, 0.5-2.0, default 1.0)
	# scales the steering input before the speed-sensitive steering.
	steer_input = clampf(steer_input * Settings.steering_sensitivity, -1.0, 1.0)
	var throttle := Input.get_action_strength("move_forward")
	var reverse_in := Input.get_action_strength("move_back")
	if Game.touch_throttle > 0.05:
		throttle = Game.touch_throttle
	if Game.touch_reverse > 0.05:
		reverse_in = Game.touch_reverse
	# FIX-16: the joystick's Y axis drives the vehicle too — push UP to
	# go forward, push DOWN to reverse. Before, only touch_steer (X) was
	# read, so the joystick could steer but never reverse the vehicle.
	var joy_forward := clampf(-Game.touch_move.y, 0.0, 1.0)
	var joy_reverse := clampf(Game.touch_move.y, 0.0, 1.0)
	throttle = maxf(throttle, joy_forward)
	reverse_in = maxf(reverse_in, joy_reverse)
	var speed_ms := linear_velocity.length()
	speed_kmh = speed_ms * 3.6
	# Top speed comes from Settings (FIX-12): 40 / 70 / 108 km/h.
	var max_speed_ms: float = float(Settings.top_speed_kmh) / 3.6
	# Speed-sensitive steering: full lock parked, tight at speed.
	var steer_max := lerpf(STEER_MAX_LOW, STEER_MAX_HIGH, clampf(speed_ms / max_speed_ms, 0.0, 1.0))
	var target_steer := steer_input * steer_max
	_steer = move_toward(_steer, target_steer, 3.0 * delta)
	steering = _steer
	# FIX-19 BRAKE: S brakes while moving forward and only reverses
	# from a stop; the BRAKE touch button always brakes. REV and the
	# joystick-down keep the FIX-16 behaviour (reverse first stops
	# forward motion, then drives back at full speed).
	var fwd_speed := linear_velocity.dot(global_transform.basis.z)
	var brake_in := 0.0
	if Input.is_action_pressed("move_back") and fwd_speed > 1.0:
		brake_in = 1.0
	if Game.touch_brake > 0.05:
		brake_in = Game.touch_brake
	# Engine: force falls off near top speed, the SAME both ways
	# (FIX-16: reverse tops at the same speed as forward — the old
	# 20 km/h cap and the 0.45 force factor are gone). Reverse also
	# brakes forward motion: the negative force first stops the
	# vehicle, then drives it back. FIX-19 brings a real BRAKE back:
	# S while moving forward, or the BRAKE touch button. Space =
	# handbrake is still the emergency brake.
	var falloff := clampf(1.0 - speed_ms / max_speed_ms, 0.0, 1.0)
	if brake_in > 0.1:
		engine_force = 0.0
		brake = BRAKE_FORCE * 2.0
	elif reverse_in > 0.1 and throttle < 0.1:
		engine_force = -ENGINE_FORCE * reverse_in * (0.35 + 0.65 * falloff)
		brake = 0.0
	else:
		engine_force = ENGINE_FORCE * throttle * (0.35 + 0.65 * falloff)
		brake = 0.0
	if Input.is_action_pressed("handbrake"):
		brake = BRAKE_FORCE * 1.5
		for w in _wheels:
			w.wheel_friction_slip = 0.9
	else:
		for w in _wheels:
			w.wheel_friction_slip = 2.2
	_brake_light_mat.emission_energy_multiplier = 2.5 if reverse_in > 0.1 or brake > 0.0 else 0.4
	if not _engine_started and (throttle > 0.1 or speed_ms > 1.0):
		_engine_started = true
		AudioManager.start_engine()
	if _engine_started:
		AudioManager.set_engine_speed(speed_ms, max_speed_ms)
	if Input.is_action_just_pressed("headlights"):
		set_headlights(not headlights_on)
	if Input.is_action_just_pressed("horn"):
		AudioManager.play_click()
