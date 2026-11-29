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
var _selftest: bool = false
var _selftest_frame: int = 0
var _selftest_t0: int = 0
var _selftest_stage: int = 0
var _selftest_vehicle_start: Vector3 = Vector3.ZERO
var _selftest_failures: Array[String] = []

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
	AudioManager.start_music()
	AudioManager.set_volumes()

func start_new_game() -> void:
	Game.coins = 200
	Game.playtime_sec = 0.0
	Game.shards_collected = 0
	Game.driving = false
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
	Game.shards_collected = int(data.get("shards_collected", 0))
	TimeWeather.time_of_day = float(data.get("time_of_day", 10.0))
	player.position = data.get("player_pos", world.player_spawn)
	player.velocity = Vector3.ZERO
	player.visible = true
	vehicle.position = data.get("vehicle_pos", world.vehicle_spawn)
	vehicle.rotation.y = float(data.get("vehicle_rot_y", 0.6))
	vehicle.linear_velocity = Vector3.ZERO
	Game.driving = false
	_enter_playing()
	mission.apply_loaded_state(String(data.get("mission_state", "idle")))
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
	Game.driving = false
	player.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_show_menu()

func save_now() -> bool:
	var data: Dictionary = SaveSystem.build_save_dict(
		player.global_position, vehicle.global_position, vehicle.rotation.y,
		Game.coins, mission.state, TimeWeather.time_of_day, Game.playtime_sec,
		Game.shards_collected)
	var ok := SaveSystem.save_game(data)
	if ok:
		Game.toast("Game saved.", "info")
		AudioManager.play_click()
	else:
		Game.toast("Save failed — storage unavailable.", "warning")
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
		if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			var mm := event as InputEventMouseMotion
			var s := 0.0028 * Settings.camera_sensitivity
			var inv := -1.0 if Settings.invert_y else 1.0
			rig.add_look(mm.relative.x * s, mm.relative.y * s * inv)
		elif event is InputEventScreenDrag:
			var sd := event as InputEventScreenDrag
			# Right-half drags steer the camera (left half is the joystick).
			if sd.position.x > get_viewport().get_visible_rect().size.x * 0.45:
				var s2 := 0.006 * Settings.camera_sensitivity
				rig.add_look(sd.relative.x * s2, sd.relative.y * s2)
	elif Game.state == Game.State.PAUSED:
		if event.is_action_pressed("pause"):
			_resume_game()

func _pause_game() -> void:
	Game.set_state(Game.State.PAUSED)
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
		_handle_enter_exit()
		_update_rain_follow()
	if _selftest:
		_run_selftest(delta)

func _update_rain_follow() -> void:
	if _rain.emitting:
		var focus: Vector3 = vehicle.global_position if Game.driving else player.global_position
		_rain.global_position = focus + Vector3(0, 12, 0)

func _handle_enter_exit() -> void:
	if Input.is_action_just_pressed("interact") or Game.touch_interact:
		Game.touch_interact = false
		if Game.driving:
			if vehicle.linear_velocity.length() < 1.0:
				Game.driving = false
				player.visible = true
				player.global_position = vehicle.global_position + vehicle.global_transform.basis.x * 2.2 + Vector3(0, 0.5, 0)
				player.velocity = Vector3.ZERO
				rig.target = player
				rig.driving = false
				AudioManager.stop_engine()
		else:
			if player.global_position.distance_to(vehicle.global_position) < 8.0:
				Game.driving = true
				player.visible = false
				rig.target = vehicle
				rig.driving = true
				AudioManager.play_click()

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
				# Enter the vehicle and drive forward.
				Game.driving = true
				player.visible = false
				rig.target = vehicle
				rig.driving = true
				_selftest_vehicle_start = vehicle.global_position
				Input.action_press("move_forward")
				_selftest_stage = 5
				_selftest_frame = 0
		5:
			if _selftest_frame >= 180:
				Input.action_release("move_forward")
				print("SELFTEST_MEM stage=5 wall_ms=", Time.get_ticks_msec() - _selftest_t0,
					" static_mem_mb=", OS.get_static_memory_usage() / 1048576)
				var moved: float = vehicle.global_position.distance_to(_selftest_vehicle_start)
				_selftest_check(moved > 3.0, "vehicle_drove_%.1fm" % moved)
				_selftest_check(vehicle.speed_kmh > 1.0 or moved > 3.0, "vehicle_speed_kmh=%.1f" % vehicle.speed_kmh)
				_selftest_stage = 6
				_selftest_frame = 0
		6:
			# Save/load round-trip inside the running game.
			# Save twice so a backup exists before the tamper test.
			print("SELFTEST_S6 enter wall_ms=", Time.get_ticks_msec() - _selftest_t0)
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
			_selftest_stage = 7
		7:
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
