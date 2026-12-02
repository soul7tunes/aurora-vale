class_name MissionManager
extends Node
# M2 mission: "First Light Delivery" — pick up the parcel at the depot, drive
# it to the lakeside dock. Completing it lights the village ("the valley
# lights back") and autosaves. Plus 3 collectible Aurora Shards (+25 coins).

const REWARD_COINS := 150
const SHARD_COINS := 25

var state: String = "idle"
var objective_pos := Vector3.ZERO
var objective_label := ""
var on_completed: Callable

var _world: WorldBuilder
var _player: Player
var _vehicle: Mule
var _main: Node

func setup(world: WorldBuilder, player: Player, vehicle: Mule, main: Node) -> void:
	_world = world
	_player = player
	_vehicle = vehicle
	_main = main

func start_mission() -> void:
	if state != "idle":
		return
	state = "pickup"
	objective_pos = _world.parcel_pos
	objective_label = "Pick up the parcel at the depot"
	Game.set_mission(state)
	_update_beacon()
	Game.toast("New mission: First Light Delivery — collect the parcel at the depot.", "mission")

func _update_beacon() -> void:
	_world.beacon.visible = state == "pickup" or state == "deliver"
	if state == "pickup":
		_world.beacon.position = _world.parcel_pos
	elif state == "deliver":
		_world.beacon.position = _world.dock_pos

func _process(_delta: float) -> void:
	if Game.state != Game.State.PLAYING:
		return
	var actor_pos: Vector3 = _vehicle.global_position if Game.driving else _player.global_position
	if state == "pickup" and actor_pos.distance_to(_world.parcel_pos) < 3.5:
		state = "deliver"
		objective_pos = _world.dock_pos
		objective_label = "Deliver the parcel to the lakeside dock"
		Game.set_mission(state)
		_update_beacon()
		Game.toast("Parcel collected! Deliver it to the lakeside dock.", "mission")
		AudioManager.play_coin()
	elif state == "deliver" and actor_pos.distance_to(_world.dock_pos) < 4.5:
		_complete()
	# Shard pickups.
	# FIX-22: the reward is granted only when Game.mark_shard_collected()
	# accepts the shard's persistent id. A shard that is already in the
	# collected-ids list (e.g. visible again after a bad load) is hidden
	# but grants nothing — duplicate rewards are impossible.
	for shard in _world.shards:
		if bool(shard.get_meta("collected")):
			continue
		if actor_pos.distance_to(shard.global_position) < 2.5:
			var sid: String = String(shard.get_meta("shard_id", ""))
			shard.set_meta("collected", true)
			shard.visible = false
			if sid == "" or not Game.mark_shard_collected(sid):
				continue
			Game.add_coins(SHARD_COINS)
			Game.toast("Aurora Shard found! +%d coins (%d/3)" % [SHARD_COINS, Game.shards_collected], "reward")
			AudioManager.play_coin()

func apply_loaded_shard_ids(ids: Array) -> void:
	# FIX-22: restore exactly the shards recorded in the save file.
	# Collected shards stay hidden (and uncollectable); the rest stay.
	for shard in _world.shards:
		var sid: String = String(shard.get_meta("shard_id", ""))
		var done: bool = ids.has(sid)
		shard.set_meta("collected", done)
		shard.visible = not done

func _complete() -> void:
	state = "done"
	objective_label = "Mission complete — free roam. The valley lights are back!"
	Game.set_mission(state)
	_update_beacon()
	Game.add_coins(REWARD_COINS)
	Game.toast("Delivery complete! +%d coins. The village lights are back on." % REWARD_COINS, "reward")
	AudioManager.play_chime()
	if _main != null and _main.has_method("on_mission_complete"):
		_main.call("on_mission_complete")
	if on_completed.is_valid():
		on_completed.call()

func objective_distance() -> float:
	var actor_pos: Vector3 = _vehicle.global_position if Game.driving else _player.global_position
	return actor_pos.distance_to(objective_pos)

func apply_loaded_state(loaded_state: String) -> void:
	state = loaded_state
	match state:
		"pickup":
			objective_pos = _world.parcel_pos
			objective_label = "Pick up the parcel at the depot"
		"deliver":
			objective_pos = _world.dock_pos
			objective_label = "Deliver the parcel to the lakeside dock"
		"done":
			objective_label = "Mission complete — free roam. The valley lights are back!"
		_:
			objective_label = ""
	Game.set_mission(state)
	_update_beacon()
