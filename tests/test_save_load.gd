extends SceneTree
# Standalone save/load + terrain sanity test. Run:
#   godot --headless --path . --script res://tests/test_save_load.gd
# Does not need the main scene or autoloads; loads SaveSystem directly.

func _init() -> void:
	var failures: Array[String] = []
	var SaveScript := load("res://scripts/autoload/save_system.gd")
	var saver = SaveScript.new()
	# Build a save dict and round-trip it.
	var data: Dictionary = saver.build_save_dict(
		Vector3(10, 3.5, -20), Vector3(-52, 3.4, -28), 0.6,
		350, "deliver", 19.25, 1234.5, 2)
	var ok: bool = saver.save_game(data)
	if not ok:
		failures.append("save_game returned false")
	var loaded: Dictionary = saver.load_game()
	if loaded.is_empty():
		failures.append("load_game returned empty")
	else:
		if int(loaded.get("coins", -1)) != 350:
			failures.append("coins mismatch")
		if String(loaded.get("mission_state", "")) != "deliver":
			failures.append("mission mismatch")
		if absf(float(loaded.get("time_of_day", 0.0)) - 19.25) > 0.001:
			failures.append("time mismatch")
		var pp: Vector3 = loaded.get("player_pos", Vector3.ZERO)
		if pp.distance_to(Vector3(10, 3.5, -20)) > 0.001:
			failures.append("player_pos mismatch")
		if int(loaded.get("shards_collected", -1)) != 2:
			failures.append("shards mismatch")
	# Tamper: flip a byte in the live file; backup must rescue the load.
	saver.save_game(data)  # second save -> backup now exists
	var f := FileAccess.open("user://savegame.dat", FileAccess.READ)
	if f == null:
		failures.append("cannot reopen save for tamper test")
	else:
		var raw: PackedByteArray = f.get_buffer(f.get_length())
		f.close()
		raw[24] = raw[24] ^ 0xFF
		var tf := FileAccess.open("user://savegame.dat", FileAccess.WRITE)
		tf.store_buffer(raw)
		tf.close()
		var rescued: Dictionary = saver.load_game()
		if rescued.is_empty():
			failures.append("tampered save did not fall back to backup")
		elif int(rescued.get("coins", -1)) != 350:
			failures.append("backup coins mismatch after tamper")
		saver.save_game(data)  # restore a good save
	# Terrain sanity (pure function, no scene needed).
	var Terrain := load("res://scripts/world/terrain_data.gd")
	var h_village: float = Terrain.height_at(-70, -30)
	if absf(h_village - 3.2) > 0.6:
		failures.append("village pad not flat: %.2f" % h_village)
	var h_lake: float = Terrain.height_at(0, 220)
	if h_lake > 0.0:
		failures.append("lake basin not below water: %.2f" % h_lake)
	var h_rim: float = Terrain.height_at(250, 0)
	if h_rim < 20.0:
		failures.append("rim not mountainous: %.2f" % h_rim)
	if failures.is_empty():
		print("SAVELOAD_TEST_PASS")
	else:
		print("SAVELOAD_TEST_FAIL: ", failures)
		quit(1)
		return
	quit(0)
