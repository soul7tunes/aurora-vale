class_name Player
extends CharacterBody3D
# Third-person on-foot character. Procedural stylized rig: torso, head, hair,
# backpack, and bone-pivot arm/leg limbs swung in code (walk/run cycle).
# SCALE (see Scale_and_Dimensions.md): the character is 1.8 m tall and
# 0.7 m wide (capsule r=0.35, h=1.8); the visual rig is built at 2.0 m
# and scaled 0.9x. Walk 4 m/s, run 7 m/s (Shift / RUN button),
# jump 7.5 m/s with gravity 22 -> jump height 1.28 m, which just clears
# the 1.25 m window sill.

const WALK_SPEED := 2.5
const JOG_SPEED := 4.5
const SPRINT_SPEED := 7.0
const CROUCH_SPEED := 1.6
const JUMP_VELOCITY := 7.5
const GRAVITY := 22.0
const STAND_HEIGHT := 1.8
const CROUCH_HEIGHT := 1.2

# FIX-20 animation state machine (spec §3). The character is still a
# procedural placeholder rig (no real animation assets yet), so these
# states drive the code-swung limbs below — they are NOT finished
# character animation. When real assets arrive, plug an
# AnimationPlayer into _play_anim_state(): the state names and the
# transitions are the integration point, and nothing else in the
# controller needs to change to use them.
enum AnimState { IDLE, WALK, JOG, SPRINT, JUMP_START, FALLING, LANDING, ENTER_VEHICLE, EXIT_VEHICLE, INTERACT, CROUCH_IDLE, CROUCH_WALK, STAND_UP, VAULT }

var yaw: float = 0.0
var walk_phase: float = 0.0
var is_moving: bool = false
var is_running: bool = false
var anim_state: int = AnimState.IDLE
var speed_band: float = 0.0
# FIX-21 crouch: toggle (default) or hold (Settings.crouch_mode).
# The capsule shrinks to 1.2 m, speed drops to CROUCH_SPEED, the
# camera focus drops with it (the rig reads `crouched`). Standing up
# is blocked when something is overhead (_can_stand).
var crouched: bool = false
var _stand_timer: float = 0.0
# FIX-22: sprint toggle state (Settings.sprint_mode == TOGGLE).
# Flipped by Shift / the RUN button; cleared the moment the player
# stops, crouches, enters the vehicle or the game leaves PLAYING.
var _sprint_toggle: bool = false
# FIX-22 vault: contextual, over low obstacles only (<= 1.3 m).
# vault_available is recomputed every physics frame while moving;
# the JUMP action vaults when it is true, jumps otherwise. The
# vault is a smooth 0.45 s arc (never a teleport); the procedural
# pose is a placeholder until real animation assets exist.
const VAULT_HEIGHT_MAX := 1.3
const VAULT_DUR := 0.45
const VAULT_FORWARD := 1.8
var vault_available: bool = false
var vault_target: Vector3 = Vector3.ZERO
var _vaulting: bool = false
var _vault_t: float = 0.0
var _vault_from: Vector3 = Vector3.ZERO
var _vault_to: Vector3 = Vector3.ZERO
var _vault_arc: float = 1.0
var _vault_obstacle_h: float = 0.0
var _col: CollisionShape3D
var _cap: CapsuleShape3D

var _arm_l: Node3D
var _arm_r: Node3D
var _leg_l: Node3D
var _leg_r: Node3D
var _body: Node3D
var _camera_yaw: float = 0.0
var _was_airborne: bool = false
var _land_timer: float = 0.0

func anim_state_name() -> String:
	return AnimState.keys()[anim_state]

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
	# FIX-21: keep refs — crouching shrinks the capsule to 1.2 m.
	var col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = STAND_HEIGHT
	col.shape = cap
	col.position.y = STAND_HEIGHT * 0.5
	_col = col
	_cap = cap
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
	# FIX-19: movement only in ON_FOOT (and FIX-20 INTERACTING — the
	# player keeps walking while a door swings open). While
	# entering/exiting the vehicle Main moves the player directly
	# (smooth transition), and while driving the player is hidden and
	# seated — so skip move_and_slide here or it would fight the
	# transition.
	if Game.state != Game.State.PLAYING or (Game.control_mode != Game.ControlMode.ON_FOOT and Game.control_mode != Game.ControlMode.INTERACTING):
		velocity = Vector3.ZERO
		# A crouch tap outside the on-foot modes must not fire later
		# when the player exits the vehicle. Same for a sprint toggle
		# left on when the player entered the vehicle or paused.
		Game.touch_crouch_toggle = false
		_sprint_toggle = false
		if Settings.sprint_mode == Settings.SprintMode.TOGGLE:
			Game.touch_run = false
		_update_anim_state(delta)
		_animate(delta)
		return
	# FIX-22 vault: while vaulting the player follows the arc
	# directly (no move_and_slide — the capsule must pass OVER the
	# obstacle, not be stopped by it). The landing spot was verified
	# clear before the vault started, so the player never lands
	# inside geometry. Pausing freezes the vault; resuming continues it.
	if _vaulting:
		_vault_t += delta / VAULT_DUR
		var t := clampf(_vault_t, 0.0, 1.0)
		var pos := _vault_from.lerp(_vault_to, t)
		pos.y = lerpf(_vault_from.y, _vault_to.y, t) + sin(t * PI) * _vault_arc
		global_position = pos
		velocity = Vector3.ZERO
		if t >= 1.0:
			_vaulting = false
			global_position = _vault_to
			velocity = Vector3.ZERO
		_update_anim_state(delta)
		_animate(delta)
		return
	# FIX-21 crouch (spec §10). Toggle (default): C / CROUCH button
	# flips the state. Hold: C / CROUCH held keeps the player down,
	# releasing stands up. Only on the floor; standing up is refused
	# when something is overhead (low ceiling), with a toast.
	if is_on_floor():
		if Settings.crouch_mode == Settings.CrouchMode.HOLD:
			var held := Input.is_action_pressed("crouch") or Game.touch_crouch_held
			if held and not crouched:
				set_crouched(true)
			elif not held and crouched:
				_try_stand_up()
		else:
			if Input.is_action_just_pressed("crouch") or Game.touch_crouch_toggle:
				Game.touch_crouch_toggle = false
				if crouched:
					_try_stand_up()
				else:
					set_crouched(true)
	# FIX-20 movement model (spec §2): a normalized input vector,
	# converted to a camera-relative world direction on the ground
	# plane. Input.get_vector() already normalizes diagonals, and the
	# touch joystick clamps its output to length 1, so diagonal
	# movement is never faster than straight movement.
	#   move_dir = camera_right * input.x + camera_forward * input.y
	var input_dir := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var joy_mag := 0.0
	if Game.touch_move.length() > 0.05:
		input_dir = Game.touch_move
		joy_mag = Game.touch_move.length()
	var cam_basis := Basis(Vector3.UP, _camera_yaw)
	var dir: Vector3 = (cam_basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()
	# FIX-20 three speeds with variable input strength. A gentle
	# joystick push walks (2.5), a medium push jogs (4.5), a full push
	# sprints (7.0). The RUN button / Shift always sprints. Keyboard
	# W is a jog; Shift is a sprint. FIX-21: crouched movement is
	# always the slow crouch speed, whatever the input strength.
	# FIX-22 sprint modes. HOLD (default): Shift / RUN held sprints.
	# TOGGLE: Shift or the RUN button flips sprint on/off; it ends
	# the moment the player stops moving, crouches, or leaves the
	# on-foot modes (cleared above and below).
	var sprint_held: bool
	if Settings.sprint_mode == Settings.SprintMode.TOGGLE:
		if Input.is_action_just_pressed("sprint"):
			_sprint_toggle = not _sprint_toggle
		sprint_held = _sprint_toggle or Game.touch_run
	else:
		sprint_held = Input.is_action_pressed("sprint") or Game.touch_run
	var speed := 0.0
	if crouched:
		speed = CROUCH_SPEED
	elif joy_mag > 0.05:
		if sprint_held or joy_mag >= 0.9:
			speed = SPRINT_SPEED
		elif joy_mag >= 0.4:
			speed = JOG_SPEED
		else:
			speed = WALK_SPEED
	elif input_dir.length() > 0.05:
		speed = SPRINT_SPEED if sprint_held else JOG_SPEED
	is_running = speed >= SPRINT_SPEED
	speed_band = speed
	var input_active := dir.length() > 0.1
	if Settings.sprint_mode == Settings.SprintMode.TOGGLE and not input_active:
		# Sprint ends when the player stops (spec §3.2).
		_sprint_toggle = false
		Game.touch_run = false
	# FIX-22 vault availability: recomputed every physics frame
	# while moving on foot. The prompt (ui_manager) reads this flag.
	vault_available = false
	if is_on_floor() and not crouched and input_active and Game.control_mode == Game.ControlMode.ON_FOOT:
		vault_available = _check_vault(dir)
	# Acceleration and deceleration instead of an instant velocity
	# set (spec §2): velocity moves toward the target at accel*delta.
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
	elif (Input.is_action_just_pressed("jump") or Game.touch_jump) and not crouched:
		# FIX-22: the JUMP action vaults when a vault is available,
		# jumps otherwise — one action, same on keyboard and touch.
		if vault_available:
			_start_vault()
		else:
			velocity.y = JUMP_VELOCITY
		Game.touch_jump = false
	elif crouched:
		# A jump tapped while crouched must not fire on stand-up.
		Game.touch_jump = false
	rotation.y = yaw
	move_and_slide()
	_update_anim_state(delta)
	_animate(delta)

func set_crouched(v: bool) -> void:
	if crouched == v:
		return
	crouched = v
	if v:
		# Sprint never survives crouching (spec §3.2/§3.3).
		_sprint_toggle = false
		if Settings.sprint_mode == Settings.SprintMode.TOGGLE:
			Game.touch_run = false
	if _cap != null:
		_cap.height = CROUCH_HEIGHT if v else STAND_HEIGHT
	if _col != null:
		_col.position.y = (CROUCH_HEIGHT if v else STAND_HEIGHT) * 0.5

func _try_stand_up() -> void:
	if _can_stand():
		set_crouched(false)
		_stand_timer = 0.3
	else:
		Game.toast("No room to stand up.", "warning")

# FIX-22 vault detection. Three checks, all with physics queries:
# (1) something solid at chest height ~0.9 m ahead; (2) the top of
# that obstacle, sampled at 0.9/1.2/1.5 m ahead, is between 0.4 and
# 1.3 m above the player's feet (higher = a wall, never vaultable);
# (3) the landing spot 1.8 m ahead is clear at body height and its
# ground is within 0.6 m of the player's ground. A wide obstacle
# fails (3) — the landing is still on it — so the vault cancels
# safely instead of dropping the player into geometry.
func _check_vault(dir: Vector3) -> bool:
	if not is_on_floor() or crouched or _vaulting:
		return false
	var space := get_world_3d().direct_space_state
	var fwd := Vector3(dir.x, 0, dir.z)
	if fwd.length() < 0.1:
		return false
	fwd = fwd.normalized()
	var feet := global_position
	var probe := PhysicsShapeQueryParameters3D.new()
	var sph := SphereShape3D.new()
	sph.radius = 0.3
	probe.shape = sph
	probe.transform = Transform3D(Basis(), feet + fwd * 0.9 + Vector3(0, 1.0, 0))
	probe.collision_mask = 1
	probe.exclude = [get_rid()]
	if space.intersect_shape(probe, 1).is_empty():
		return false
	var top_h := 0.0
	# NOTE: the sample list must be typed (Array[float]) — iterating
	# an untyped literal makes `d` a Variant and `from` uninferred.
	var samples: Array[float] = [0.9, 1.2, 1.5]
	for d in samples:
		var from := feet + fwd * d + Vector3(0, 2.5, 0)
		var q := PhysicsRayQueryParameters3D.create(from, feet + fwd * d + Vector3(0, -1.0, 0))
		q.collision_mask = 1
		q.exclude = [get_rid()]
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			continue
		top_h = maxf(top_h, (hit["position"] as Vector3).y - feet.y)
	if top_h < 0.4 or top_h > VAULT_HEIGHT_MAX:
		return false
	var land := feet + fwd * VAULT_FORWARD
	var land_probe := PhysicsShapeQueryParameters3D.new()
	var lsph := SphereShape3D.new()
	lsph.radius = 0.4
	land_probe.shape = lsph
	land_probe.transform = Transform3D(Basis(), land + Vector3(0, 0.9, 0))
	land_probe.collision_mask = 1
	land_probe.exclude = [get_rid()]
	if not space.intersect_shape(land_probe, 1).is_empty():
		return false
	var gq := PhysicsRayQueryParameters3D.create(land + Vector3(0, 3.0, 0), land + Vector3(0, -3.0, 0))
	gq.collision_mask = 1
	gq.exclude = [get_rid()]
	var g_hit := space.intersect_ray(gq)
	if g_hit.is_empty():
		return false
	var ground_y := (g_hit["position"] as Vector3).y
	if absf(ground_y - feet.y) > 0.6:
		return false
	_vault_obstacle_h = top_h
	vault_target = Vector3(land.x, ground_y, land.z)
	return true

func _start_vault() -> void:
	if not vault_available or _vaulting:
		return
	_vaulting = true
	_vault_t = 0.0
	_vault_from = global_position
	_vault_to = vault_target
	# Arc clears the obstacle top by 0.4 m.
	_vault_arc = _vault_obstacle_h + 0.4
	vault_available = false
	velocity = Vector3.ZERO

# Would the full standing capsule fit here? A sphere/capsule query
# above the player — a low ceiling, a vehicle roof or a branch
# overhead blocks standing up.
func _can_stand() -> bool:
	var space := get_world_3d().direct_space_state
	var shape := CapsuleShape3D.new()
	shape.radius = 0.35
	shape.height = STAND_HEIGHT
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.transform = Transform3D(Basis(), global_position + Vector3(0, STAND_HEIGHT * 0.5, 0))
	query.collision_mask = 1
	query.exclude = [get_rid()]
	return space.intersect_shape(query, 4).is_empty()

# FIX-20: the animation state follows the real speed and state, so
# the state machine and the movement never disagree. Landing is a
# short timed state after touching down from a fall.
func _update_anim_state(delta: float) -> void:
	# FIX-22: the vault has its own state (procedural tucked pose
	# until real animation assets exist).
	if _vaulting:
		anim_state = AnimState.VAULT
		return
	if Game.control_mode == Game.ControlMode.ENTERING_VEHICLE:
		anim_state = AnimState.ENTER_VEHICLE
		return
	if Game.control_mode == Game.ControlMode.EXITING_VEHICLE:
		anim_state = AnimState.EXIT_VEHICLE
		return
	if Game.control_mode == Game.ControlMode.INTERACTING:
		anim_state = AnimState.INTERACT
		return
	var airborne := not is_on_floor()
	if airborne:
		_was_airborne = true
		anim_state = AnimState.JUMP_START if velocity.y > 0.5 else AnimState.FALLING
		return
	if _was_airborne:
		_was_airborne = false
		_land_timer = 0.25
	if _land_timer > 0.0:
		_land_timer -= delta
		anim_state = AnimState.LANDING
		return
	# FIX-21 crouch states (spec §10): STAND_UP is a short timed
	# state after standing, like LANDING after a fall.
	if _stand_timer > 0.0:
		_stand_timer -= delta
		anim_state = AnimState.STAND_UP
		return
	var sp := Vector2(velocity.x, velocity.z).length()
	if crouched:
		anim_state = AnimState.CROUCH_WALK if sp >= 0.5 else AnimState.CROUCH_IDLE
		return
	if sp < 0.5:
		anim_state = AnimState.IDLE
	elif sp < 3.2:
		anim_state = AnimState.WALK
	elif sp < 5.8:
		anim_state = AnimState.JOG
	else:
		anim_state = AnimState.SPRINT

func _animate(delta: float) -> void:
	# The procedural rig is driven by anim_state; a real
	# AnimationPlayer would switch clips on the same states.
	match anim_state:
		AnimState.WALK:
			_swing_cycle(delta, 6.0, 0.45)
		AnimState.JOG:
			_swing_cycle(delta, 8.0, 0.55)
		AnimState.SPRINT:
			_swing_cycle(delta, 10.0, 0.7)
		AnimState.CROUCH_WALK:
			# Slow, low crouch shuffle — body dropped 0.3 m. The
			# swing cycle's bob is absolute, so re-apply the drop
			# after it (otherwise the bob would pop the body back up).
			_swing_cycle(delta, 4.0, 0.3)
			_body.position.y = -0.3 + absf(cos(walk_phase)) * 0.03
		AnimState.CROUCH_IDLE:
			_body.position.y = lerpf(_body.position.y, -0.3, 1.0 - exp(-10.0 * delta))
			_leg_l.rotation.x = lerpf(_leg_l.rotation.x, 0.5, 1.0 - exp(-8.0 * delta))
			_leg_r.rotation.x = lerpf(_leg_r.rotation.x, -0.5, 1.0 - exp(-8.0 * delta))
			_arm_l.rotation.x = lerpf(_arm_l.rotation.x, 0.2, 1.0 - exp(-8.0 * delta))
			_arm_r.rotation.x = lerpf(_arm_r.rotation.x, 0.2, 1.0 - exp(-8.0 * delta))
		AnimState.STAND_UP:
			# Rise back to full height over the timed state.
			_body.position.y = lerpf(_body.position.y, 0.0, 1.0 - exp(-10.0 * delta))
			_animate_idle(delta)
		AnimState.JUMP_START, AnimState.FALLING:
			_leg_l.rotation.x = 0.4
			_leg_r.rotation.x = -0.3
			_arm_l.rotation.x = -0.6
			_arm_r.rotation.x = -0.6
		AnimState.VAULT:
			# FIX-22: procedural vault pose (placeholder) — legs
			# tucked, arms reaching forward, body low over the
			# obstacle. The pose is driven by the vault state, not
			# by a real animation asset.
			_leg_l.rotation.x = lerpf(_leg_l.rotation.x, 1.0, 1.0 - exp(-10.0 * delta))
			_leg_r.rotation.x = lerpf(_leg_r.rotation.x, 0.6, 1.0 - exp(-10.0 * delta))
			_arm_l.rotation.x = lerpf(_arm_l.rotation.x, -1.2, 1.0 - exp(-10.0 * delta))
			_arm_r.rotation.x = lerpf(_arm_r.rotation.x, -1.2, 1.0 - exp(-10.0 * delta))
			_body.position.y = lerpf(_body.position.y, 0.05, 1.0 - exp(-10.0 * delta))
		AnimState.LANDING:
			_leg_l.rotation.x = lerpf(_leg_l.rotation.x, 0.5, 1.0 - exp(-10.0 * delta))
			_leg_r.rotation.x = lerpf(_leg_r.rotation.x, -0.5, 1.0 - exp(-10.0 * delta))
			_arm_l.rotation.x = lerpf(_arm_l.rotation.x, 0.3, 1.0 - exp(-10.0 * delta))
			_arm_r.rotation.x = lerpf(_arm_r.rotation.x, 0.3, 1.0 - exp(-10.0 * delta))
			_body.position.y = lerpf(_body.position.y, -0.08, 1.0 - exp(-10.0 * delta))
		AnimState.ENTER_VEHICLE, AnimState.EXIT_VEHICLE, AnimState.INTERACT:
			# Transitions are driven by Main; hold a neutral pose.
			_animate_idle(delta)
		_:
			_animate_idle(delta)

func _swing_cycle(delta: float, rate: float, swing: float) -> void:
	walk_phase += delta * rate
	var s := sin(walk_phase)
	_leg_l.rotation.x = s * swing
	_leg_r.rotation.x = -s * swing
	_arm_l.rotation.x = -s * swing * 0.8
	_arm_r.rotation.x = s * swing * 0.8
	_body.position.y = absf(cos(walk_phase)) * 0.05

func _animate_idle(delta: float) -> void:
	var t := walk_phase
	_leg_l.rotation.x = lerpf(_leg_l.rotation.x, 0.0, 1.0 - exp(-8.0 * delta))
	_leg_r.rotation.x = lerpf(_leg_r.rotation.x, 0.0, 1.0 - exp(-8.0 * delta))
	_arm_l.rotation.x = lerpf(_arm_l.rotation.x, sin(t * 0.5) * 0.05, 1.0 - exp(-8.0 * delta))
	_arm_r.rotation.x = lerpf(_arm_r.rotation.x, -sin(t * 0.5) * 0.05, 1.0 - exp(-8.0 * delta))
	_body.position.y = lerpf(_body.position.y, 0.0, 1.0 - exp(-8.0 * delta))
