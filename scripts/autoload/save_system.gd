extends Node
# SaveSystem — binary FileAccess.store_var saves, atomic write (temp + rename),
# FNV-1a checksum, version field, autosave fallback.
# Save file: user://savegame.dat ; backup: user://savegame.bak

const SAVE_VERSION := 3
const SAVE_PATH := "user://savegame.dat"
const TEMP_PATH := "user://savegame.tmp"
const BACKUP_PATH := "user://savegame.bak"

func _fnv1a(data: PackedByteArray) -> int:
	var h: int = 2166136261
	for b in data:
		h = (h ^ b) & 0xFFFFFFFF
		h = (h * 16777619) & 0xFFFFFFFF
	return h

func build_save_dict(player_pos: Vector3, vehicle_pos: Vector3, vehicle_rot_y: float,
		coins: int, mission_state: String, time_of_day: float, playtime_sec: float,
		shards: int, shard_ids: Array) -> Dictionary:
	return {
		"save_version": SAVE_VERSION,
		"player_pos": player_pos,
		"vehicle_pos": vehicle_pos,
		"vehicle_rot_y": vehicle_rot_y,
		"coins": coins,
		"mission_state": mission_state,
		"time_of_day": time_of_day,
		"playtime_sec": playtime_sec,
		"shards_collected": shards,
		# FIX-22: which exact shards were collected (persistent ids).
		# The count alone cannot restore them without respawning.
		"shards_collected_ids": shard_ids,
	}

func save_game(data: Dictionary) -> bool:
	# File format: [u32 FNV-1a checksum][var_to_bytes(data)].
	# The checksum is verified BEFORE any Variant decode, so a tampered or
	# truncated file fails cleanly with no engine decode errors.
	var payload: PackedByteArray = var_to_bytes(data)
	var f := FileAccess.open(TEMP_PATH, FileAccess.WRITE)
	if f == null:
		push_error("SaveSystem: cannot open temp save file")
		return false
	f.store_32(_fnv1a(payload))
	f.store_buffer(payload)
	f.close()
	# Atomic-ish: keep previous good save as backup, then rename temp over live.
	if FileAccess.file_exists(SAVE_PATH):
		var old := FileAccess.open(SAVE_PATH, FileAccess.READ)
		if old != null:
			var old_bytes: PackedByteArray = old.get_buffer(old.get_length())
			old.close()
			var bf := FileAccess.open(BACKUP_PATH, FileAccess.WRITE)
			if bf != null:
				bf.store_buffer(old_bytes)
				bf.close()
	var dir := DirAccess.open("user://")
	if dir == null:
		return false
	var err := dir.rename(TEMP_PATH, SAVE_PATH)
	if err != OK:
		push_error("SaveSystem: rename failed: %s" % err)
		return false
	return true

func load_game() -> Dictionary:
	for path in [SAVE_PATH, BACKUP_PATH]:
		var d := _load_one(path)
		if not d.is_empty():
			return d
	return {}

func _load_one(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var raw: PackedByteArray = f.get_buffer(f.get_length())
	f.close()
	if raw.size() < 5:
		push_warning("SaveSystem: save file too short: %s" % path)
		return {}
	var stored: int = raw.decode_u32(0)
	var payload: PackedByteArray = raw.slice(4)
	if _fnv1a(payload) != stored:
		push_warning("SaveSystem: checksum mismatch in %s, trying backup" % path)
		return {}
	var data = bytes_to_var(payload)
	if typeof(data) != TYPE_DICTIONARY:
		return {}
	var ver: int = int(data.get("save_version", 0))
	if ver == SAVE_VERSION:
		return data
	if ver == 2:
		# FIX-22 migration: v2 saves recorded only the shard COUNT, not
		# which shards. Map the count to the FIRST N shard ids. This
		# preserves the coin total and prevents duplicate rewards; it
		# cannot know which exact shards a v2 player collected, so the
		# first N is the documented approximation.
		var n: int = mini(int(data.get("shards_collected", 0)), 3)
		var ids: Array = []
		for i in range(n):
			ids.append("shard_%d" % i)
		data["shards_collected_ids"] = ids
		data["save_version"] = SAVE_VERSION
		return data
	push_warning("SaveSystem: save version %s != %s" % [ver, SAVE_VERSION])
	return {}

func has_save() -> bool:
	return FileAccess.file_exists(SAVE_PATH)

func delete_save() -> void:
	var dir := DirAccess.open("user://")
	if dir != null:
		if FileAccess.file_exists(SAVE_PATH):
			dir.remove(SAVE_PATH)
		if FileAccess.file_exists(BACKUP_PATH):
			dir.remove(BACKUP_PATH)
