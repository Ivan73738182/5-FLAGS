extends Node
## Procedural sound effects (autoload "Sfx"). No audio files are needed:
## every sound is synthesised once at start-up and played from a small pool.

const RATE := 22050
const POOL_SIZE := 8

var _sounds: Dictionary = {}
var _pool: Array[AudioStreamPlayer] = []
var _next := 0
var _ambient: AudioStreamPlayer


func _ready() -> void:
	for i in POOL_SIZE:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_pool.append(p)
	_sounds["shot"] = _wav(_synth(0.18, 180.0, 60.0, 0.8, 0.7))
	_sounds["hit"] = _wav(_synth(0.12, 420.0, 220.0, 0.6, 0.2))
	_sounds["jump"] = _wav(_synth(0.18, 260.0, 520.0, 0.35, 0.0))
	_sounds["land"] = _wav(_synth(0.16, 120.0, 60.0, 0.6, 0.4))
	_sounds["step"] = _wav(_synth(0.08, 90.0, 70.0, 0.25, 0.6))
	_sounds["capture"] = _wav(_synth(0.35, 660.0, 990.0, 0.4, 0.0))
	_sounds["state"] = _wav(_synth(0.20, 520.0, 400.0, 0.35, 0.0))
	_sounds["win"] = _wav(_synth(0.90, 440.0, 880.0, 0.45, 0.0))
	_sounds["lose"] = _wav(_synth(0.90, 330.0, 110.0, 0.45, 0.0))
	_sounds["reload"] = _wav(_synth(0.25, 1200.0, 900.0, 0.2, 0.5))
	_ambient = AudioStreamPlayer.new()
	add_child(_ambient)
	_ambient.stream = _ambient_loop()
	_ambient.volume_db = -22.0
	Events.settings_changed.connect(_apply_volume)
	_apply_volume()


func play(sound: String, pitch: float = 1.0) -> void:
	if not _sounds.has(sound) or GameSettings.sfx_volume <= 0.001:
		return
	var p: AudioStreamPlayer = _pool[_next]
	_next = (_next + 1) % POOL_SIZE
	p.stream = _sounds[sound]
	p.pitch_scale = pitch
	p.volume_db = linear_to_db(GameSettings.sfx_volume)
	p.play()


func start_ambient() -> void:
	if not _ambient.playing:
		_ambient.play()


func stop_ambient() -> void:
	_ambient.stop()


func _apply_volume() -> void:
	var v := GameSettings.sfx_volume
	_ambient.volume_db = -60.0 if v <= 0.001 else linear_to_db(v) - 22.0


func _synth(dur: float, f0: float, f1: float, vol: float, noise_mix: float) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var phase := 0.0
	for i in n:
		var t := float(i) / float(n)
		phase += TAU * lerpf(f0, f1, t) / RATE
		var tone := sin(phase)
		var noise := rng.randf() * 2.0 - 1.0
		var attack := minf(1.0, float(i) / (0.004 * RATE))
		var env := attack * pow(1.0 - t, 2.0)
		out[i] = (tone * (1.0 - noise_mix) + noise * noise_mix) * env * vol
	return out


func _ambient_loop() -> AudioStreamWAV:
	var n := RATE * 4
	var out := PackedFloat32Array()
	out.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var lp := 0.0
	for i in n:
		lp = lerpf(lp, rng.randf() * 2.0 - 1.0, 0.02)  # low-pass noise = wind
		out[i] = lp * 0.5
	var wav := _wav(out)
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_end = n
	return wav


func _wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		var v := clampi(int(samples[i] * 32767.0), -32768, 32767)
		bytes.encode_s16(i * 2, v)
	wav.data = bytes
	return wav
