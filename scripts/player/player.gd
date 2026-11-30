class_name Player
extends CharacterBody3D
# Third-person on-foot character. Procedural stylized rig: torso, head, hair,
# backpack, and bone-pivot arm/leg limbs swung in code (walk/run cycle).
# SCALE (see Scale_and_Dimensions.md): the character is 1.8 m tall and
# 0.7 m wide (capsule r=0.35, h=1.8); the visual rig is built at 2.0 m
# and scaled 0.9x. Walk 4 m/s, run 7 m/s (Shift / RUN button),
# jump 7.5 m/s with gravity 22 -> jump height 1.28 m, which just clears
# the 1.25 m window sill.

const WALK_SPEED := 4.0
const RUN_SPEED := 7.0
const JUMP_VELOCITY := 7.5
const GRAVITY := 22.0

var yaw: float = 0.0
var walk_phase: float = 0.0
var is_moving: bool = false
var is_running: bool = false

var _arm_l: Node3D
var _arm_r: Node3D
var _leg_l: Node3D
var _leg_r: Node3D
var _body: Node3D
var _camera_yaw: float = 0.0

func _ready() -> void:
	_build_body()

func _build_body() -> void:
	_body = Node3D.new()
	_body.name = "Rig"
	# FIX-15 scale: the rig is modelled at 2.0 m; scale it to the
	# canonical 1.8 m character height (capsule below matches: 1.8 m).
	_body.scale = Vector3.ONE * 0.9
	add_child(_body)
	var jacket := StandardMaterial3D.new()
	jacket.albedo_color = Color(0.10, 0.55, 0.52)
	jacket.roughness = 0.85
	var skin := StandardMaterial3D.new()
	skin.albedo_color = Color(0.85, 0.62, 0.45)
	skin.roughness = 0.7
	var pants := StandardMaterial3D.new()
	pants.albedo_color = Color(0.20, 0.24, 0.32)
	pants.roughness = 0.9
	var hair_m := StandardMaterial3D.new()
	hair_m.albedo_color = Color(0.16, 0.10, 0.08)
	hair_m.roughness = 0.9
	var pack_m := StandardMaterial3D.new()
	pack_m.albedo_color = Color(0.72, 0.45, 0.15)
	pack_m.roughness = 0.9
	# Collision capsule: 1.8 m tall, 0.7 m wide — matches the 1.8 m
	# character (see Scale_and_Dimensions.md). Spans y 0..1.8.
	var col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.8
	col.shape = cap
	col.position.y = 0.9
	add_child(col)
	# Torso.
	_add_box(_body, Vector3(0.62, 0.62, 0.36), Vector3(0, 1.15, 0), jacket)
	# Head + hair.
	_add_sphere(_body, 0.26, Vector3(0, 1.72, 0), skin)
	_add_box(_body, Vector3(0.5, 0.16, 0.5), Vector3(0, 1.92, -0.02), hair_m)
	# Backpack.
	_add_box(_body, Vector3(0.42, 0.5, 0.2), Vector3(0, 1.2, -0.28), pack_m)
	# Limbs on pivots at shoulder/hip height.
	_arm_l = _make_limb(_body, Vector3(-0.38, 1.42, 0), Vector3(0.16, 0.62, 0.16), Vector3(0, -0.28, 0), jacket)
	_arm_r = _make_limb(_body, Vector3(0.38, 1.42, 0), Vector3(0.16, 0.62, 0.16), Vector3(0, -0.28, 0), jacket)
	_leg_l = _make_limb(_body, Vector3(-0.16, 0.86, 0), Vector3(0.2, 0.8, 0.2), Vector3(0, -0.38, 0), pants)
	_leg_r = _make_limb(_body, Vector3(0.16, 0.86, 0), Vector3(0.2, 0.8, 0.2), Vector3(0, -0.38, 0), pants)

func _add_box(parent: Node, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi

func _add_sphere(parent: Node, radius: float, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = radius * 2.0
	mi.mesh = sm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi

func _make_limb(parent: Node, pivot_pos: Vector3, size: Vector3, mesh_offset: Vector3, mat: Material) -> Node3D:
	var pivot := Node3D.new()
	pivot.position = pivot_pos
	_add_box(pivot, size, mesh_offset, mat)
	parent.add_child(pivot)
	return pivot

func set_camera_yaw(y: float) -> void:
	_camera_yaw = y

func _physics_process(delta: float) -> void:
	# FIX-19: movement only in ON_FOOT. While entering/exiting the
	# vehicle Main moves the player directly (smooth transition), and
	# while driving the player is hidden and seated — so skip
	# move_and_slide here or it would fight the transition.
	if Game.state != Game.State.PLAYING or Game.control_mode != Game.ControlMode.ON_FOOT:
		velocity = Vector3.ZERO
		_animate_idle(delta)
		return
	var input_dir := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if Game.touch_move.length() > 0.05:
		input_dir = Game.touch_move
	var cam_basis := Basis(Vector3.UP, _camera_yaw)
	var dir: Vector3 = (cam_basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()
	is_running = Input.is_action_pressed("sprint") or Game.touch_run or Game.touch_move.length() > 0.92
	var speed := RUN_SPEED if is_running else WALK_SPEED
	var input_active := dir.length() > 0.1
	# FIX-19: smooth acceleration and deceleration (was an instant
	# velocity set, which felt twitchy and stopped dead).
	var target_vx := dir.x * speed if input_active else 0.0
	var target_vz := dir.z * speed if input_active else 0.0
	var accel := 30.0 if input_active else 40.0
	velocity.x = move_toward(velocity.x, target_vx, accel * delta)
	velocity.z = move_toward(velocity.z, target_vz, accel * delta)
	if input_active:
		yaw = lerp_angle(yaw, atan2(dir.x, dir.z), 1.0 - exp(-12.0 * delta))
	# Walk animation follows the real speed, so the cycle keeps
	# playing through the deceleration instead of freezing mid-step.
	is_moving = Vector2(velocity.x, velocity.z).length() > 0.5
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	elif Input.is_action_just_pressed("jump") or Game.touch_jump:
		velocity.y = JUMP_VELOCITY
		Game.touch_jump = false
	rotation.y = yaw
	move_and_slide()
	_animate(delta)

func _animate(delta: float) -> void:
	if is_moving and is_on_floor():
		walk_phase += delta * (9.0 if is_running else 6.0)
		var swing: float = 0.65 if is_running else 0.45
		var s := sin(walk_phase)
		_leg_l.rotation.x = s * swing
		_leg_r.rotation.x = -s * swing
		_arm_l.rotation.x = -s * swing * 0.8
		_arm_r.rotation.x = s * swing * 0.8
		_body.position.y = absf(cos(walk_phase)) * 0.05
	elif not is_on_floor():
		_leg_l.rotation.x = 0.4
		_leg_r.rotation.x = -0.3
		_arm_l.rotation.x = -0.6
		_arm_r.rotation.x = -0.6
	else:
		_animate_idle(delta)

func _animate_idle(delta: float) -> void:
	var t := walk_phase
	_leg_l.rotation.x = lerpf(_leg_l.rotation.x, 0.0, 1.0 - exp(-8.0 * delta))
	_leg_r.rotation.x = lerpf(_leg_r.rotation.x, 0.0, 1.0 - exp(-8.0 * delta))
	_arm_l.rotation.x = lerpf(_arm_l.rotation.x, sin(t * 0.5) * 0.05, 1.0 - exp(-8.0 * delta))
	_arm_r.rotation.x = lerpf(_arm_r.rotation.x, -sin(t * 0.5) * 0.05, 1.0 - exp(-8.0 * delta))
	_body.position.y = lerpf(_body.position.y, 0.0, 1.0 - exp(-8.0 * delta))
