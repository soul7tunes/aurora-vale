extends Node
# TimeWeather — day/night clock + weather. Full cycle = 4 real minutes
# (24 in-game hours). Slice starts at golden hour (17:30) so the first
# view is the game's signature light. Night is never black: moonlight +
# lamps + headlights keep it readable.

signal time_changed(hour: float)
signal weather_changed(weather: String)

const DAY_LENGTH_SEC := 720.0  # one full in-game day per 12 real minutes

var time_of_day: float = 10.0  # hours, 0-24 — start in bright morning
var weather: String = "clear"  # clear | overcast | rain | fog
var weather_timer: float = 0.0

func _ready() -> void:
	weather_timer = 90.0

func _process(delta: float) -> void:
	if Game.state == Game.State.PLAYING or Game.state == Game.State.MENU:
		time_of_day = fmod(time_of_day + delta * (24.0 / DAY_LENGTH_SEC), 24.0)
		time_changed.emit(time_of_day)
	weather_timer -= delta
	if weather_timer <= 0.0:
		weather_timer = randf_range(75.0, 150.0)
		_cycle_weather()

func _cycle_weather() -> void:
	var roll := randf()
	var next := "clear"
	if roll < 0.55:
		next = "clear"
	elif roll < 0.75:
		next = "overcast"
	elif roll < 0.9:
		next = "rain"
	else:
		next = "fog"
	if next != weather:
		weather = next
		weather_changed.emit(weather)

func sun_angle() -> float:
	# 0 = sunrise (06:00), PI = sunset (18:00). Returns elevation-ish angle.
	return (time_of_day - 6.0) / 12.0 * PI

func is_night() -> bool:
	return time_of_day < 5.5 or time_of_day > 19.0

func is_golden_hour() -> bool:
	return (time_of_day >= 16.5 and time_of_day <= 19.0) or (time_of_day >= 5.5 and time_of_day <= 7.5)

func time_string() -> String:
	var h := int(time_of_day)
	var m := int((time_of_day - h) * 60.0)
	return "%02d:%02d" % [h, m]

func weather_icon() -> String:
	match weather:
		"rain":
			return "🌧"
		"fog":
			return "🌫"
		"overcast":
			return "☁"
		_:
			return "☀"
