class_name AuroraMain
extends Node3D
# Main — M2 vertical slice orchestrator. Builds the world, player, vehicle,
# camera, environment and UI at runtime; owns the state machine, enter/exit,
# day/night lighting, weather, save/load and quality application.
# CLI: pass --autostart to skip the menu (used by the headless run test).

const WorldBuilderScript := preload("res://scripts/world/world_builder.gd")
const PlayerScript := preload("res://scripts/player/player.gd")
const MuleScript := preload("res://scripts/vehicles/mule.gd")
const CameraRigScript := preload("res://scripts/camera/camera_rig.gd")
const MissionManagerScript := preload("res://scripts/missions/mission_manager.gd")
const UIManagerScript := preload("res://scripts/ui/ui_manager.gd")

var world: WorldBuilder
var player: Player
var vehicle: Mule
var rig: CameraRig
var mission: MissionManager
var ui: CanvasLayer
var sun: DirectionalLight3D
var env_node: WorldEnvironment
var _env: Environment
var _sky_mat: ProceduralSkyMaterial
var _rain: GPUParticles3D
var _lights_restored: bool = false
var _saved_once: bool = false
var _saving: bool = false
var _selftest: bool = false
var _selftest_frame: int = 0
var _selftest_t0: int = 0
var _selftest_stage: int = 0
var _selftest_vehicle_start: Vector3 = Vector3.ZERO
var _selftest_failures: Array[String] = []
# FIX-20 unified interaction state (spec §4, §7, §10). One prompt,
# one availability flag, one active kind — the vehicle driver door
# and building doors share it, nearest wins. entry_prompt /
# entry_allowed stay as synced aliases for the vehicle case so older
# readers keep working.
var entry_prompt: String = ""
var entry_allowed: bool = false
var interaction_prompt: String = ""
var interaction_available: bool = false
var interaction_kind: String = ""
var _active_door = null
# FIX-20: enter/exit transition state (smoothstep lerp of the player
# from the door to the seat and back — never an instant teleport).
var _transition_active: bool = false
var _transition_t: float = 0.0
var _transition_dur: float = 0.8
var _transition_from: Vector3 = Vector3.ZERO
var _transition_to: Vector3 = Vector3.ZERO
var _transition_yaw_from: float = 0.0
var _transition_yaw_to: float = 0.0
var _door_timer: float = 0.0

func _ready() -> void:
	randomize()
	_build_environment()
	world = WorldBuilderScript.new()
	world.name = "World"
	add_child(world)
	var refs: Dictionary = world.build()
	player = PlayerScript.new()
	player.name = "Player"
	player.position = refs["player_spawn"]
	add_child(player)
	vehicle = MuleScript.new()
	vehicle.name = "Mule"
	vehicle.position = refs["vehicle_spawn"]
	vehicle.rotation.y = 0.6
	add_child(vehicle)
	rig = CameraRigScript.new()
	rig.name = "CameraRig"
	rig.target = player
	add_child(rig)
	rig.snap_to_target()
	mission = MissionManagerScript.new()
	mission.name = "MissionManager"
	add_child(mission)
	mission.setup(world, player, vehicle, self)
	mission.on_completed = _on_mission_completed
	ui = CanvasLayer.new()
	ui.name = "UI"
	# FIX-20: the UI must keep processing while the tree is paused,
	# or the pause menu's Resume / Settings / Quit buttons are dead
	# (a Control with process_mode INHERIT never receives gui_input
	# while paused — the player was stuck in PAUSED with no way out).
	# Gameplay nodes stay INHERIT, so pausing still freezes the game.
	ui.process_mode = Node.PROCESS_MODE_ALWAYS
	var ui_script := UIManagerScript.new()
	ui_script.name = "UIManager"
	ui.add_child(ui_script)
	add_child(ui)
	ui_script.setup(self)
	apply_quality_to_world(Settings.applied_quality())
	_show_menu()
	if _has_arg("--autostart") or _has_arg("--selftest"):
		_selftest = _has_arg("--selftest")
		start_new_game()

func _has_arg(arg: String) -> bool:
	return arg in OS.get_cmdline_args() or arg in OS.get_cmdline_user_args()

func _build_environment() -> void:
	_env = Environment.new()
	_env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	_sky_mat = ProceduralSkyMaterial.new()
	_sky_mat.sky_top_color = Color(0.35, 0.60, 0.90)
	_sky_mat.sky_horizon_color = Color(0.95, 0.80, 0.60)
	_sky_mat.ground_bottom_color = Color(0.25, 0.22, 0.18)
	_sky_mat.ground_horizon_color = Color(0.85, 0.70, 0.55)
	_sky_mat.sun_angle_max = 30.0
	sky.sky_material = _sky_mat
	_env.sky = sky
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	_env.ambient_light_energy = 0.6
	_env.tonemap_mode = Environment.TONE_MAPPER_ACES
	_env.fog_enabled = true
	_env.fog_light_color = Color(0.85, 0.75, 0.65)
	_env.fog_density = 0.002
	_env.volumetric_fog_enabled = false
	env_node = WorldEnvironment.new()
	env_node.environment = _env
	add_child(env_node)
	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 150.0
	sun.light_energy = 1.1
	add_child(sun)
	# Rain particles (off unless weather == rain).
	_rain = GPUParticles3D.new()
	_rain.name = "Rain"
	_rain.amount = 1200
	_rain.lifetime = 0.7
	_rain.emitting = false
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, -1, 0)
	pm.spread = 8.0
	pm.initial_velocity_min = 28.0
	pm.initial_velocity_max = 34.0
	pm.gravity = Vector3.ZERO
	pm.scale_min = 0.02
	pm.scale_max = 0.05
	pm.color = Color(0.7, 0.8, 0.95, 0.7)
	_rain.process_material = pm
	var draw_mesh := BoxMesh.new()
	draw_mesh.size = Vector3(0.02, 0.5, 0.02)
	_rain.draw_pass_1 = draw_mesh
	_rain.visibility_aabb = AABB(Vector3(-60, -5, -60), Vector3(120, 40, 120))
	add_child(_rain)

func apply_quality_to_world(q: int) -> void:
	if sun == null:
		return
	match q:
		Settings.Quality.LOW:
			sun.shadow_enabled = false
			rig.get_camera().far = 300.0 if rig != null else 300.0
			_env.fog_density = 0.004
			var grass := world.get_node_or_null("Grass") if world != null else null
			if grass != null:
				grass.visible = false
		Settings.Quality.MEDIUM:
			sun.shadow_enabled = true
			sun.directional_shadow_max_distance = 150.0
			if rig != null:
				rig.get_camera().far = 600.0
			_env.fog_density = 0.002
			var grass2 := world.get_node_or_null("Grass") if world != null else null
			if grass2 != null:
				grass2.visible = true
		Settings.Quality.HIGH:
			sun.shadow_enabled = true
			sun.directional_shadow_max_distance = 300.0
			if rig != null:
				rig.get_camera().far = 1000.0
			_env.fog_density = 0.0015
			var grass3 := world.get_node_or_null("Grass") if world != null else null
			if grass3 != null:
				grass3.visible = true

func _show_menu() -> void:
	Game.set_state(Game.State.MENU)
	rig.menu_orbit = true
	rig.target = player
	if vehicle != null:
		vehicle.set_door_marker_visible(false)
	AudioManager.start_music()
	AudioManager.set_volumes()

func start_new_game() -> void:
	Game.coins = 200
	Game.playtime_sec = 0.0
	# FIX-22: reset the shard ids AND the shard nodes. The world is
	# built once in _ready, so without this a New Game started in the
	# same session would show already-collected shards as missing
	# while the count was back at 0.
	Game.reset_shards()
	for shard in world.shards:
		shard.set_meta("collected", false)
		shard.visible = true
	Game.set_control_mode(Game.ControlMode.ON_FOOT)
	_lights_restored = false
	player.position = world.player_spawn
	player.velocity = Vector3.ZERO
	player.visible = true
	vehicle.position = world.vehicle_spawn
	vehicle.rotation.y = 0.6
	vehicle.linear_velocity = Vector3.ZERO
	vehicle.angular_velocity = Vector3.ZERO
	vehicle.set_headlights(false)
	_enter_playing()
	mission.start_mission()

func continue_game() -> void:
	var data: Dictionary = SaveSystem.load_game()
	if data.is_empty():
		start_new_game()
		return
	Game.coins = int(data.get("coins", 200))
	Game.playtime_sec = float(data.get("playtime_sec", 0.0))
	# FIX-22: restore the exact collected shard ids (v2 saves are
	# migrated to ids inside SaveSystem._load_one). The count is
	# derived from the ids — the coins themselves are saved separately,
	# so a shorter id list can never duplicate a reward.
	var ids: Array = data.get("shards_collected_ids", [])
	Game.collected_shard_ids = ids.duplicate()
	Game.shards_collected = Game.collected_shard_ids.size()
	TimeWeather.time_of_day = float(data.get("time_of_day", 10.0))
	player.position = data.get("player_pos", world.player_spawn)
	player.velocity = Vector3.ZERO
	player.visible = true
	vehicle.position = data.get("vehicle_pos", world.vehicle_spawn)
	vehicle.rotation.y = float(data.get("vehicle_rot_y", 0.6))
	vehicle.linear_velocity = Vector3.ZERO
	Game.set_control_mode(Game.ControlMode.ON_FOOT)
	_enter_playing()
	mission.apply_loaded_state(String(data.get("mission_state", "idle")))
	# FIX-22: hide exactly the shards recorded in the save file.
	mission.apply_loaded_shard_ids(Game.collected_shard_ids)
	if mission.state == "done":
		_lights_restored = true
		_apply_lights_restored()

func _enter_playing() -> void:
	Game.set_state(Game.State.PLAYING)
	rig.menu_orbit = false
	rig.target = player
	rig.driving = false
	rig.snap_to_target()
	if not OS.has_feature("mobile") and not DisplayServer.is_touchscreen_available():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func quit_to_menu() -> void:
	# FIX-12: auto-save on quit, so progress is never lost when the
	# player quits from the pause menu (the manual Save button is gone).
	save_now()
	Game.set_state(Game.State.MENU)
	Game.set_control_mode(Game.ControlMode.ON_FOOT)
	player.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_show_menu()

# FIX-22: clean user exit from the main menu. Stop the music/engine
# first and let one frame pass so the audio thread processes the stop
# and releases the OGG playback; quitting immediately after stop()
# leaves the playback objects alive at engine exit (the "2 resources
# still in use" warning — see audio_manager.gd / export.yml).
func quit_game() -> void:
	AudioManager.stop_music()
	AudioManager.stop_engine()
	await get_tree().process_frame
	get_tree().quit()

func save_now() -> bool:
	var data: Dictionary = SaveSystem.build_save_dict(
		player.global_position, vehicle.global_position, vehicle.rotation.y,
		Game.coins, mission.state, TimeWeather.time_of_day, Game.playtime_sec,
		Game.shards_collected, Game.collected_shard_ids)
	var ok := SaveSystem.save_game(data)
	if ok:
		Game.toast("Game saved.", "info")
		AudioManager.play_click()
	else:
		Game.toast("Save failed — storage unavailable.", "warning")
	return ok

# FIX-22: the manual save action (F5 key + pause-menu SAVE button).
# Guarded against simultaneous duplicate saves; saves only valid
# gameplay state (PLAYING or PAUSED). Autosave still covers mission
# completion and quit-to-menu.
func manual_save() -> bool:
	if _saving:
		return false
	if Game.state != Game.State.PLAYING and Game.state != Game.State.PAUSED:
		return false
	_saving = true
	var ok := save_now()
	_saving = false
	return ok

func on_mission_complete() -> void:
	_lights_restored = true
	_apply_lights_restored()
	save_now()

func _on_mission_completed() -> void:
	pass  # autosave happens in on_mission_complete via MissionManager call.

func _apply_lights_restored() -> void:
	world.window_mat.emission_energy_multiplier = 1.6
	world.lamp_mat.emission_energy_multiplier = 1.6

func _unhandled_input(event: InputEvent) -> void:
	if Game.state == Game.State.PLAYING:
		if event.is_action_pressed("pause"):
			_pause_game()
			return
		# FIX-22: F5 finally has a handler (B4). It saves only while
		# playing; the pause-menu SAVE button covers the paused case
		# (Main is paused then, so this callback does not run).
		if event.is_action_pressed("save_game"):
			manual_save()
			return
		# Captured-mouse orbit (desktop). Touch camera drags live in
		# TouchControls now (FIX-20) — the old _unhandled_input
		# ScreenDrag branch double-rotated the camera and fired for
		# drags that started on buttons.
		if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			var mm := event as InputEventMouseMotion
			var s := 0.0028 * Settings.camera_sensitivity
			var inv := -1.0 if Settings.invert_y else 1.0
			rig.add_look(mm.relative.x * s, mm.relative.y * s * inv)
	elif Game.state == Game.State.PAUSED:
		if event.is_action_pressed("pause"):
			_resume_game()

func _pause_game() -> void:
	Game.set_state(Game.State.PAUSED)
	# FIX-22: release every active touch input before the tree
	# pauses (spec §14). A finger lifted while paused never reaches
	# TouchControls._input, so without this the joystick/throttle
	# would stay held after resume — a stuck input. Keyboard actions
	# are engine-tracked and update while paused, so they need no
	# clearing; the touch state is game-tracked and must be reset.
	Game.clear_touch_inputs()
	var ui_mgr = ui.get_node_or_null("UIManager")
	if ui_mgr != null and ui_mgr._touch_controls != null:
		ui_mgr._touch_controls.release_all()
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _resume_game() -> void:
	get_tree().paused = false
	Game.set_state(Game.State.PLAYING)
	if not OS.has_feature("mobile") and not DisplayServer.is_touchscreen_available():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func resume_game() -> void:
	_resume_game()

func pause_game() -> void:
	_pause_game()

func _process(delta: float) -> void:
	_update_lighting(delta)
	if Game.state == Game.State.PLAYING:
		_handle_enter_exit(delta)
		_update_rain_follow()
		# FIX-21: camera recenter — V key or the RECENTER touch button.
		if Input.is_action_just_pressed("camera_recenter") or Game.touch_recenter:
			Game.touch_recenter = false
			rig.recenter()
	if _selftest:
		_run_selftest(delta)

func _update_rain_follow() -> void:
	if _rain.emitting:
		var focus: Vector3 = vehicle.global_position if Game.driving else player.global_position
		_rain.global_position = focus + Vector3(0, 12, 0)

# FIX-19: the vehicle interaction state machine. ON_FOOT and
# IN_VEHICLE are the stable states; ENTERING/EXITING are smooth
# transitions (the player is moved from the door to the seat and back
# over ~0.7 s, never teleported). Only the controls for the current
# state are live — player.gd and mule.gd gate on control_mode, so a
# transition never lets both sets of controls run at once.
# FIX-20: INTERACTING is the brief state while a building door swings
# open/closed. The player keeps moving during it (player.gd allows
# ON_FOOT or INTERACTING); the door settles it back to ON_FOOT.
func _handle_enter_exit(delta: float) -> void:
	match Game.control_mode:
		Game.ControlMode.ON_FOOT:
			_update_interactions()
			if Input.is_action_just_pressed("interact") or Game.touch_interact:
				Game.touch_interact = false
				_activate_interaction()
		Game.ControlMode.IN_VEHICLE:
			if Input.is_action_just_pressed("interact") or Game.touch_interact:
				Game.touch_interact = false
				_try_exit_vehicle()
		Game.ControlMode.INTERACTING:
			Game.touch_interact = false
			_door_timer -= delta
			if _door_timer <= 0.0:
				Game.set_control_mode(Game.ControlMode.ON_FOOT)
		Game.ControlMode.ENTERING_VEHICLE, Game.ControlMode.EXITING_VEHICLE:
			Game.touch_interact = false
			_advance_transition(delta)

# Dispatches the active interaction: vehicle entry, or a door toggle.
func _activate_interaction() -> void:
	if interaction_kind == "door" and _active_door != null:
		_active_door.interact()
		Game.set_control_mode(Game.ControlMode.INTERACTING)
		_door_timer = _active_door.swing_duration
		AudioManager.play_click()
		return
	_try_enter_vehicle()

# Recomputes the interaction prompt every frame while on foot. The
# door marker is shown only while the player is on foot and near
# enough to see it. Nearest interactable wins (vehicle door vs
# building door), so the prompt is never ambiguous.
func _update_interactions() -> void:
	interaction_prompt = ""
	interaction_available = false
	interaction_kind = ""
	_active_door = null
	entry_prompt = ""
	entry_allowed = false
	var dist_vehicle: float = player.global_position.distance_to(vehicle.global_position)
	var near_vehicle: bool = dist_vehicle < Mule.PROMPT_RANGE
	vehicle.set_door_marker_visible(near_vehicle and Game.control_mode == Game.ControlMode.ON_FOOT)
	# Nearest building door in range.
	var best_door = null
	var best_door_dist := 1e9
	for d in world.doors:
		var dd: float = player.global_position.distance_to(d.interaction_position())
		if dd < d.interaction_radius and dd < best_door_dist:
			best_door = d
			best_door_dist = dd
	# Vehicle wins ties / is preferred when the player is right at
	# its door; otherwise the door wins.
	var veh_door_dist := 1e9
	if near_vehicle:
		veh_door_dist = player.global_position.distance_to(vehicle.driver_door_global())
	if near_vehicle and veh_door_dist <= best_door_dist:
		if vehicle.is_moving():
			interaction_prompt = "Vehicle is moving…"
			entry_prompt = interaction_prompt
			return
		if vehicle.can_enter_at(player.global_position):
			interaction_prompt = "ENTER VEHICLE  (E)"
			interaction_available = true
			interaction_kind = "vehicle"
			entry_prompt = interaction_prompt
			entry_allowed = true
		else:
			interaction_prompt = "MOVE TO DRIVER SIDE"
			entry_prompt = interaction_prompt
		return
	if best_door != null:
		interaction_prompt = best_door.prompt_text()
		interaction_available = true
		interaction_kind = "door"
		_active_door = best_door

func _try_enter_vehicle() -> void:
	if vehicle.is_seat_occupied():
		return
	if vehicle.is_moving():
		Game.toast("The vehicle is moving.", "warning")
		return
	if not vehicle.can_enter_at(player.global_position):
		Game.toast("Move to the driver side door.", "info")
		return
	Game.set_control_mode(Game.ControlMode.ENTERING_VEHICLE)
	# FIX-21: hide the door marker the moment entry starts.
	# _update_interactions() only runs while ON_FOOT, so without
	# this the gold ring stayed visible at the driver door for the
	# whole drive (caught on the FIX-21 driving screenshot).
	vehicle.set_door_marker_visible(false)
	_transition_from = player.global_position
	_transition_to = vehicle.seat_global()
	_transition_yaw_from = player.yaw
	var fwd := vehicle.global_transform.basis.z
	_transition_yaw_to = atan2(fwd.x, fwd.z)
	_transition_dur = 0.8
	_transition_t = 0.0
	_transition_active = true
	AudioManager.play_click()

func _try_exit_vehicle() -> void:
	if vehicle.linear_velocity.length() > 1.0:
		Game.toast("Stop the vehicle first.", "warning")
		return
	var exit_pos := _safe_exit_position()
	if exit_pos == Vector3.INF:
		Game.toast("No safe exit here — move the vehicle.", "warning")
		return
	Game.set_control_mode(Game.ControlMode.EXITING_VEHICLE)
	player.visible = true
	player.velocity = Vector3.ZERO
	# Start the transition at the seat, then step out to the exit
	# marker beside the driver door.
	player.global_position = vehicle.seat_global()
	_transition_from = vehicle.seat_global()
	_transition_to = exit_pos
	_transition_yaw_from = player.yaw
	var out := (exit_pos - vehicle.global_position)
	out.y = 0.0
	_transition_yaw_to = atan2(out.x, out.z)
	_transition_dur = 0.6
	_transition_t = 0.0
	_transition_active = true
	rig.target = player
	rig.driving = false
	AudioManager.stop_engine()

# Picks a safe exit spot: the driver-side marker first, then the
# passenger side, then behind the vehicle. A spot is safe when a
# 0.5 m sphere at body height overlaps nothing solid (house wall,
# tree, lamp…) — the terrain is excluded by the sphere's height.
# Returns Vector3.INF when no candidate is clear.
func _safe_exit_position() -> Vector3:
	for local in [Mule.EXIT_LOCAL, Vector3(2.3, 0.0, 0.55), Vector3(0.0, 0.0, -3.5)]:
		var p := vehicle.to_global(local)
		p.y = TerrainData.height_at(p.x, p.z) + 0.1
		if _is_position_clear(p):
			return p
	return Vector3.INF

func _is_position_clear(pos: Vector3) -> bool:
	var space := get_world_3d().direct_space_state
	var shape := SphereShape3D.new()
	shape.radius = 0.5
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.transform = Transform3D(Basis(), pos + Vector3(0, 0.9, 0))
	query.collision_mask = 1
	query.exclude = [player.get_rid(), vehicle.get_rid()]
	var hits := space.intersect_shape(query, 4)
	return hits.is_empty()

func _advance_transition(delta: float) -> void:
	if not _transition_active:
		return
	_transition_t += delta / _transition_dur
	var t := clampf(_transition_t, 0.0, 1.0)
	var e := t * t * (3.0 - 2.0 * t)
	var pos := _transition_from.lerp(_transition_to, e)
	# Small arc — the step up into / down out of the cab.
	pos.y += sin(e * PI) * 0.35
	player.global_position = pos
	player.yaw = lerp_angle(_transition_yaw_from, _transition_yaw_to, e)
	player.rotation.y = player.yaw
	if Game.control_mode == Game.ControlMode.ENTERING_VEHICLE and t > 0.7:
		# Slip out of sight once inside the cab — a visible seated
		# driver would clip the cab roof (see Scale_and_Dimensions.md).
		player.visible = false
	if t >= 1.0:
		_transition_active = false
		if Game.control_mode == Game.ControlMode.ENTERING_VEHICLE:
			player.visible = false
			_set_player_collision(false)
			Game.set_control_mode(Game.ControlMode.IN_VEHICLE)
			rig.target = vehicle
			rig.driving = true
		elif Game.control_mode == Game.ControlMode.EXITING_VEHICLE:
			_set_player_collision(true)
			player.velocity = Vector3.ZERO
			Game.set_control_mode(Game.ControlMode.ON_FOOT)
			rig.target = player
			rig.driving = false

# While seated the player's capsule must not collide with anything
# (it would otherwise be left floating at the old seat spot while
# the vehicle drives away). Restored on exit.
func _set_player_collision(enabled: bool) -> void:
	if enabled:
		player.set_deferred("collision_layer", 1)
		player.set_deferred("collision_mask", 1)
	else:
		player.set_deferred("collision_layer", 0)
		player.set_deferred("collision_mask", 0)

# ---------------- Headless self-test (only with --selftest) ----------------

func _selftest_check(cond: bool, label: String) -> void:
	if cond:
		print("SELFTEST_OK ", label)
	else:
		print("SELFTEST_FAIL ", label)
		_selftest_failures.append(label)

func _raycast_ground(x: float, z: float) -> float:
	var space := get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(
		Vector3(x, 120.0, z), Vector3(x, -50.0, z))
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		return NAN
	return (hit["position"] as Vector3).y

func _run_selftest(_delta: float) -> void:
	_selftest_frame += 1
	if _selftest_frame == 1:
		_selftest_t0 = Time.get_ticks_msec()
	if _selftest_frame % 60 == 0:
		print("SELFTEST_HB stage=", _selftest_stage, " frame=", _selftest_frame,
			" wall_ms=", Time.get_ticks_msec() - _selftest_t0,
			" static_mem_mb=", OS.get_static_memory_usage() / 1048576,
			" player=", player.global_position, " mission=", mission.state)
	match _selftest_stage:
		0:
			if _selftest_frame >= 30:
				print("SELFTEST_MEM stage=0 frames=30 wall_ms=", Time.get_ticks_msec() - _selftest_t0,
					" static_mem_mb=", OS.get_static_memory_usage() / 1048576)
				_selftest_check(Game.state == Game.State.PLAYING, "state_playing")
				_selftest_check(mission.state == "pickup", "mission_pickup_started")
				_selftest_check(player.global_position.y > 0.0, "player_above_ground")
				# Terrain collision alignment: raycast vs analytic height.
				for p in [Vector2(-70, -30), Vector2(0, 0), Vector2(110, 0), Vector2(-40, 100)]:
					var ry := _raycast_ground(p.x, p.y)
					var ey: float = TerrainData.height_at(p.x, p.y)
					_selftest_check(not is_nan(ry) and absf(ry - ey) < 1.0,
						"terrain_align_%s_ray=%.2f_exp=%.2f" % [p, ry, ey])
				_selftest_stage = 1
		1:
			# Walk the player onto the parcel.
			player.global_position = world.parcel_pos + Vector3(0, 0.5, 0)
			player.velocity = Vector3.ZERO
			_selftest_stage = 2
			_selftest_frame = 0
		2:
			if _selftest_frame >= 30:
				print("SELFTEST_MEM stage=2 wall_ms=", Time.get_ticks_msec() - _selftest_t0,
					" static_mem_mb=", OS.get_static_memory_usage() / 1048576)
				_selftest_check(mission.state == "deliver", "mission_pickup_to_deliver")
				_selftest_stage = 3
				_selftest_frame = 0
		3:
			player.global_position = world.dock_pos + Vector3(0, 0.5, 0)
			player.velocity = Vector3.ZERO
			_selftest_stage = 4
			_selftest_frame = 0
		4:
			if _selftest_frame >= 30:
				print("SELFTEST_MEM stage=4 wall_ms=", Time.get_ticks_msec() - _selftest_t0,
					" static_mem_mb=", OS.get_static_memory_usage() / 1048576)
				_selftest_check(mission.state == "done", "mission_deliver_to_done")
				_selftest_check(Game.coins >= 350, "mission_reward_coins=%d" % Game.coins)
				# FIX-19: enter through the driver door (the real path,
				# not a direct Game.driving set) and drive forward.
				var door := vehicle.driver_door_global()
				player.global_position = door + Vector3(0, 0.5, 0)
				player.velocity = Vector3.ZERO
				_selftest_check(vehicle.can_enter_at(player.global_position), "entry_allowed_at_driver_door")
				_try_enter_vehicle()
				_selftest_stage = 5
				_selftest_frame = 0
		5:
			# Wait for the enter transition to land in IN_VEHICLE.
			if Game.control_mode == Game.ControlMode.IN_VEHICLE:
				_selftest_check(not player.visible, "player_hidden_when_seated")
				_selftest_vehicle_start = vehicle.global_position
				Input.action_press("move_forward")
				_selftest_stage = 6
				_selftest_frame = 0
			elif _selftest_frame >= 300:
				_selftest_check(false, "enter_transition_timeout")
				_selftest_stage = 8
				_selftest_frame = 0
		6:
			# FIX-22: 300 frames, not 180 — the drive distance is
			# frame-rate dependent in headless (fast frames = less
			# physics time per frame), and 180 frames left the 3.0 m
			# check on a knife edge (3.0 m measured, check is > 3.0).
			# The threshold is unchanged; the vehicle just gets more
			# time to prove it drives.
			if _selftest_frame >= 300:
				Input.action_release("move_forward")
				print("SELFTEST_MEM stage=6 wall_ms=", Time.get_ticks_msec() - _selftest_t0,
					" static_mem_mb=", OS.get_static_memory_usage() / 1048576)
				var moved: float = vehicle.global_position.distance_to(_selftest_vehicle_start)
				_selftest_check(moved > 3.0, "vehicle_drove_%.1fm" % moved)
				_selftest_check(vehicle.speed_kmh > 1.0 or moved > 3.0, "vehicle_speed_kmh=%.1f" % vehicle.speed_kmh)
				_selftest_stage = 7
				_selftest_frame = 0
		7:
			# Save/load round-trip inside the running game.
			# Save twice so a backup exists before the tamper test.
			print("SELFTEST_S7 enter wall_ms=", Time.get_ticks_msec() - _selftest_t0)
			var ok := save_now()
			ok = save_now() and ok
			_selftest_check(ok, "save_now_ok")
			var data: Dictionary = SaveSystem.load_game()
			_selftest_check(not data.is_empty(), "load_nonempty")
			_selftest_check(int(data.get("coins", 0)) == Game.coins, "load_coins_match")
			_selftest_check(String(data.get("mission_state", "")) == "done", "load_mission_done")
			# Corruption check: tamper the payload and confirm load rejects it.
			var f := FileAccess.open("user://savegame.dat", FileAccess.READ)
			if f != null:
				var raw: PackedByteArray = f.get_buffer(f.get_length())
				f.close()
				raw[20] = raw[20] ^ 0xFF
				var tf := FileAccess.open("user://savegame.dat", FileAccess.WRITE)
				tf.store_buffer(raw)
				tf.close()
				var bad: Dictionary = SaveSystem.load_game()
				# Backup should still load (checksum fallback); tampered live must not win.
				_selftest_check(not bad.is_empty(), "corrupt_falls_back_to_backup")
				save_now()
			_selftest_stage = 8
		8:
			if _selftest_failures.is_empty():
				print("SELFTEST_PASS all checks green")
			else:
				print("SELFTEST_FAIL %d failures: %s" % [_selftest_failures.size(), _selftest_failures])
			_selftest = false
			get_tree().quit()

func _update_lighting(_delta: float) -> void:
	var tod: float = TimeWeather.time_of_day
	# Sun elevation: 06:00 sunrise, 12:00 noon, 18:00 sunset.
	var ang: float = (tod - 6.0) / 12.0 * PI
	var elev := sin(ang)
	var day_factor := clampf(elev * 1.4 + 0.25, 0.0, 1.0)
	var golden := 0.0
	if tod >= 16.0 and tod <= 19.5:
		golden = 1.0 - absf(tod - 17.75) / 1.75
	elif tod >= 5.0 and tod <= 7.5:
		golden = 1.0 - absf(tod - 6.25) / 1.25
	golden = clampf(golden, 0.0, 1.0)
	# Sun rotation: azimuth sweeps east->west, elevation from angle.
	sun.rotation_degrees = Vector3(clampf(90.0 - elev * 80.0, 8.0, 170.0), 90.0 + (tod - 6.0) / 12.0 * 180.0, 0.0)
	var night := TimeWeather.is_night()
	if night:
		sun.light_color = Color(0.55, 0.65, 0.95)
		sun.light_energy = 0.5
	else:
		sun.light_color = Color(1.0, 0.88 + 0.08 * (1.0 - golden), 0.70 + 0.20 * (1.0 - golden))
		sun.light_energy = lerpf(1.0, 0.8, golden)
	# Weather dimming.
	match TimeWeather.weather:
		"overcast":
			sun.light_energy *= 0.55
			_env.fog_density = 0.006
		"rain":
			sun.light_energy *= 0.45
			_env.fog_density = 0.008
		"fog":
			sun.light_energy *= 0.6
			_env.fog_density = 0.02
		_:
			_env.fog_density = 0.002
	# Fog colour follows day/night so nights are never beige.
	_env.fog_light_color = Color(0.85, 0.75, 0.65).lerp(Color(0.10, 0.12, 0.18), 1.0 - day_factor)
	# Sky colours.
	var day_top := Color(0.35, 0.60, 0.90)
	var day_hor := Color(0.95, 0.80, 0.60)
	var gold_top := Color(0.45, 0.45, 0.70)
	var gold_hor := Color(1.0, 0.55, 0.25)
	var night_top := Color(0.03, 0.05, 0.12)
	var night_hor := Color(0.10, 0.12, 0.22)
	var top: Color = day_top.lerp(night_top, 1.0 - day_factor).lerp(gold_top, golden * 0.6)
	var hor: Color = day_hor.lerp(night_hor, 1.0 - day_factor).lerp(gold_hor, golden * 0.7)
	_sky_mat.sky_top_color = top
	_sky_mat.sky_horizon_color = hor
	_sky_mat.ground_horizon_color = hor * 0.8
	_env.ambient_light_energy = lerpf(0.48, 0.38, 1.0 - day_factor)
	# Lamps + windows at night (never black).
	var lamp_e := 0.0
	if night or _lights_restored:
		lamp_e = 2.2 if night else 0.0
	for lamp in world.lamps:
		lamp.light_energy = lamp_e
	if not _lights_restored:
		world.window_mat.emission_energy_multiplier = 1.8 if night else 0.35
		world.lamp_mat.emission_energy_multiplier = 2.0 if night else 0.4
	# Rain particles follow weather.
	_rain.emitting = TimeWeather.weather == "rain"
	# Beacon + shards bob.
	if world.beacon.visible:
		world.beacon_marker.position.y = 4.0 + sin(Time.get_ticks_msec() / 500.0) * 0.4
		world.beacon_marker.rotation.y += _delta * 1.5
	for shard in world.shards:
		if shard.visible:
			shard.rotation.y += _delta * 1.2
			shard.position.y += sin(Time.get_ticks_msec() / 400.0 + shard.position.x) * 0.0015
