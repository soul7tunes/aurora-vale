extends Node
# AudioManager — synthesized SFX + engine loop (generated in code at boot),
# plus a real licensed music track. Music: "Heroic Age" by Kevin MacLeod
# (incompetech.com), CC-BY 3.0 — attribution is in the settings screen.
# The track is downloaded by CI into res://audio/music_main.ogg; if it is
# missing (e.g. a local checkout without the release assets) the old
# synthesized pad loop is used as a fallback. Buses: Master/Music/SFX/UI.

var _sfx_player: AudioStreamPlayer
var _ui_player: AudioStreamPlayer
var _engine_player: AudioStreamPlayer
var _music_player: AudioStreamPlayer
var _click_stream: AudioStreamWAV
var _coin_stream: AudioStreamWAV
var _chime_stream: AudioStreamWAV
var _engine_stream: AudioStreamWAV
var _music_stream: AudioStream

func _ready() -> void:
	_sfx_player = AudioStreamPlayer.new()
	_sfx_player.bus = "Master"
	add_child(_sfx_player)
	_ui_player = AudioStreamPlayer.new()
	_ui_player.bus = "Master"
	add_child(_ui_player)
	_engine_player = AudioStreamPlayer.new()
	_engine_player.bus = "Master"
	add_child(_engine_player)
	_music_player = AudioStreamPlayer.new()
	_music_player.bus = "Master"
	add_child(_music_player)
	_click_stream = _make_tone([880.0], 0.07, 0.35, 0.0)
	_coin_stream = _make_tone([1318.5, 1760.0], 0.22, 0.4, 0.09)
	_chime_stream = _make_tone([523.25, 659.25, 783.99, 1046.5], 0.7, 0.4, 0.11)
	_engine_stream = _make_engine_loop()
	# Real music track (CC-BY, see header). Loop it; fall back to the
	# synthesized pad if the release asset was not downloaded.
	var track := load("res://audio/music_main.ogg") as AudioStreamOggVorbis
	if track != null:
		track.loop = true
		_music_stream = track
	else:
		_music_stream = _make_pad_loop()
	_engine_player.stream = _engine_stream
	_engine_player.volume_db = -18.0
	_music_player.stream = _music_stream
	_music_player.volume_db = -20.0

func _make_tone(freqs: Array, duration: float, volume: float, gap: float) -> AudioStreamWAV:
	var rate := 22050
	var total := int(rate * duration)
	var data := PackedByteArray()
	data.resize(total * 2)
	var per: float = duration / maxf(1.0, float(freqs.size()))
	for i in range(total):
		var t: float = float(i) / rate
		var idx: int = mini(int(t / per), freqs.size() - 1)
		var f: float = freqs[idx]
		var local_t: float = t - float(idx) * per
		var env: float = 1.0 - (local_t / per)
		env = env * env
		var s: float = sin(TAU * f * t) * volume * env
		var v: int = int(clampf(s, -1.0, 1.0) * 32767.0)
		data.encode_s16(i * 2, v)
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.data = data
	return wav

func _make_engine_loop() -> AudioStreamWAV:
	# 1 s loop: fundamental + 2nd harmonic, gentle amplitude wobble.
	var rate := 22050
	var total := rate
	var data := PackedByteArray()
	data.resize(total * 2)
	for i in range(total):
		var t: float = float(i) / rate
		var wobble: float = 0.75 + 0.25 * sin(TAU * 11.0 * t)
		var s: float = (sin(TAU * 55.0 * t) * 0.5 + sin(TAU * 110.0 * t) * 0.3
			+ sin(TAU * 165.0 * t) * 0.15) * 0.5 * wobble
		# Crossfade the loop ends so it loops cleanly.
		var edge: float = minf(1.0, minf(float(i), float(total - i)) / 1000.0)
		data.encode_s16(i * 2, int(clampf(s * edge, -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = total
	wav.data = data
	return wav

func _make_pad_loop() -> AudioStreamWAV:
	# 8 s soft pad: C major add9 chord, slow attack, loopable crossfade.
	var rate := 22050
	var dur := 8.0
	var total := int(rate * dur)
	var data := PackedByteArray()
	data.resize(total * 2)
	var freqs: Array[float] = [130.81, 196.0, 246.94, 293.66, 329.63]
	for i in range(total):
		var t: float = float(i) / rate
		var s := 0.0
		for f in freqs:
			s += sin(TAU * f * t) * 0.18
		s += sin(TAU * 65.41 * t) * 0.22
		var edge: float = minf(1.0, minf(float(i), float(total - i)) / 8000.0)
		data.encode_s16(i * 2, int(clampf(s * edge, -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = total
	wav.data = data
	return wav

func _exit_tree() -> void:
	# Stop every player and drop stream refs before the audio server shuts
	# down. This releases the project's own synthesized streams cleanly
	# (verified: no leak when the OGG music never plays). The OGG music
	# playback itself is released asynchronously by the audio thread, so
	# at engine quit there may be no tick left to process the stop —
	# see the export.yml smoke-test comment for the root-cause note.
	# Real user exits go through Main.quit_game(), which stops the
	# music a frame before quitting so the release is processed.
	for p in [_sfx_player, _ui_player, _engine_player, _music_player]:
		if p:
			p.stop()
			p.stream = null
	_click_stream = null
	_coin_stream = null
	_chime_stream = null
	_engine_stream = null
	_music_stream = null

func play_click() -> void:
	_ui_player.stream = _click_stream
	_ui_player.volume_db = -12.0 + 20.0 * log(maxf(Settings.ui_volume, 0.001)) / log(10.0)
	_ui_player.play()

func play_coin() -> void:
	_sfx_player.stream = _coin_stream
	_sfx_player.volume_db = -10.0
	_sfx_player.play()

func play_chime() -> void:
	_sfx_player.stream = _chime_stream
	_sfx_player.volume_db = -8.0
	_sfx_player.play()

func start_engine() -> void:
	if not _engine_player.playing:
		_engine_player.play()

func stop_engine() -> void:
	_engine_player.stop()

func set_engine_speed(speed_ms: float, max_speed_ms: float) -> void:
	if not _engine_player.playing:
		return
	var f: float = clampf(speed_ms / maxf(max_speed_ms, 1.0), 0.0, 1.0)
	_engine_player.pitch_scale = 0.7 + f * 1.1
	_engine_player.volume_db = -22.0 + f * 8.0

func start_music() -> void:
	if not _music_player.playing:
		_music_player.play()

func stop_music() -> void:
	_music_player.stop()

func set_volumes() -> void:
	_music_player.volume_db = -20.0 + 20.0 * log(maxf(Settings.music_volume, 0.001)) / log(10.0)
