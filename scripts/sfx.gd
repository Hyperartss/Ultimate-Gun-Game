## Sound playback. Uses a weapon's AudioStream if set, else procedural crunchy 8-bit 11kHz fallbacks.
class_name Sfx
extends RefCounted

const RATE := 11025
static var _cache := {}
## How many sounds have been started this session (shown in the autotest summary, handy when the
## machine's audio output is the thing that's silent rather than the game).
static var plays := 0

## Recorded sounds (res://audio/game/<kind>.ogg) win over the procedural ones of the same name.
const AUDIO_DIR := "res://audio/game/"

static func get_stream(kind: String) -> AudioStream:
	if _cache.has(kind):
		return _cache[kind]
	var path := AUDIO_DIR + kind + ".ogg"
	if ResourceLoader.exists(path):
		_cache[kind] = load(path)
		return _cache[kind]
	var s := _generate(kind)
	_cache[kind] = s
	return s

static func play(parent: Node, kind: String, pos: Vector3, pitch: float = 1.0, flat: bool = false, volume_db: float = 0.0) -> void:
	play_stream(parent, get_stream(kind), pos, pitch, flat, volume_db)

static func play_stream(parent: Node, stream: AudioStream, pos: Vector3, pitch: float = 1.0, flat: bool = false, volume_db: float = 0.0) -> void:
	if parent == null or not parent.is_inside_tree() or stream == null:
		return
	plays += 1
	if flat:
		var a := AudioStreamPlayer.new()
		a.stream = stream
		a.pitch_scale = pitch * randf_range(0.95, 1.05)
		a.volume_db = volume_db
		a.finished.connect(a.queue_free)
		parent.add_child(a)
		a.play()
	else:
		var a3 := AudioStreamPlayer3D.new()
		a3.stream = stream
		a3.pitch_scale = pitch * randf_range(0.95, 1.05)
		a3.volume_db = volume_db
		# Loud enough to read as a firefight across the map instead of a whisper at 5 m.
		a3.unit_size = 11.0
		a3.max_distance = 220.0
		a3.finished.connect(a3.queue_free)
		parent.add_child(a3)
		a3.global_position = pos
		a3.play()

## A sound that repeats until the node goes (hums, the gravity gun's hold, portals).
static func loop_player(parent: Node, volume_db: float, unit := 4.0, max_dist := 40.0) -> AudioStreamPlayer3D:
	var a := AudioStreamPlayer3D.new()
	a.volume_db = volume_db
	a.unit_size = unit
	a.max_distance = max_dist
	a.finished.connect(func() -> void:
		if a.stream:
			a.play())
	parent.add_child(a)
	return a

## A recorded sound by file name (no fallback); null when missing.
static func file(kind: String) -> AudioStream:
	var path := AUDIO_DIR + kind + ".ogg"
	return load(path) if ResourceLoader.exists(path) else null

## One footstep on `surface` (concrete, metal, sand, grass, gravel, stone, wood, snow).
static func step(parent: Node, surface: String, pos: Vector3, flat: bool, volume_db: float = -8.0) -> void:
	var st := get_stream("step_%s_%d" % [surface, randi_range(1, 2)])
	if st is AudioStreamWAV:
		st = get_stream("step_concrete_%d" % randi_range(1, 2))
	play_stream(parent, st, pos, randf_range(0.92, 1.08), flat, volume_db)

## Menu click / hover / back. UI sounds always play flat.
static func ui(parent: Node, kind: String) -> void:
	play(parent, "ui_" + kind, Vector3.ZERO, 1.0, true, -6.0)

static func _generate(kind: String) -> AudioStreamWAV:
	var dur := 0.3
	match kind:
		"shot": dur = 0.25
		"heavy": dur = 0.5
		"laser": dur = 0.3
		"rail": dur = 0.7
		"boom": dur = 1.0
		"swing": dur = 0.22
		"hit": dur = 0.05
		"reload": dur = 0.3
		"hurt": dur = 0.15
		"kill": dur = 0.25
		"saw": dur = 0.6
		"buster": dur = 0.12
		"charge": dur = 0.5
		"fireball": dur = 0.18
		"bow": dur = 0.3
		"portal": dur = 0.45
		"bfg": dur = 1.2
		"saber": dur = 0.4
		"levelup": dur = 0.45
		"click": dur = 0.04
	var n := int(dur * RATE)
	var data := PackedByteArray()
	data.resize(n)
	var lp := 0.0
	var lp2 := 0.0
	var phase := 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(kind)
	for i in n:
		var t := float(i) / RATE
		var noise := rng.randf_range(-1.0, 1.0)
		var v := 0.0
		match kind:
			"shot":
				lp = lerp(lp, noise, 0.6)
				v = lp * exp(-t * 20.0) + sin(TAU * 110.0 * t) * exp(-t * 30.0) * 0.8
			"heavy":
				lp = lerp(lp, noise, 0.35)
				v = lp * exp(-t * 9.0) * 1.2 + sin(TAU * 70.0 * t) * exp(-t * 14.0)
			"laser":
				var f := 1800.0 * exp(-t * 9.0) + 250.0
				phase += TAU * f / RATE
				v = (1.0 if sin(phase) > 0.0 else -1.0) * exp(-t * 10.0) * 0.6 + noise * exp(-t * 40.0) * 0.4
			"rail":
				var f2 := 200.0 + 2200.0 * t
				phase += TAU * f2 / RATE
				lp = lerp(lp, noise, 0.5)
				v = sin(phase) * exp(-t * 4.0) * 0.6 + lp * exp(-t * 12.0) * 0.8
			"boom":
				lp = lerp(lp, noise, 0.15)
				lp2 = lerp(lp2, lp, 0.3)
				v = lp2 * 3.0 * exp(-t * 3.5) + sin(TAU * 45.0 * t) * exp(-t * 6.0) * 0.7
			"swing":
				lp = lerp(lp, noise, 0.2 + 0.6 * sin(PI * t / dur))
				v = lp * sin(PI * t / dur) * 0.9
			"hit":
				v = (1.0 if sin(TAU * 1400.0 * t) > 0.0 else -1.0) * (1.0 - t / dur) * 0.5
			"reload":
				var c := fmod(t, 0.15)
				lp = lerp(lp, noise, 0.8)
				v = lp * exp(-c * 80.0) * 0.8
			"hurt":
				v = sin(TAU * (180.0 - 400.0 * t) * t) * (1.0 - t / dur) * 0.6 + noise * 0.15 * (1.0 - t / dur)
			"kill":
				var f3 := 600.0 if t < 0.1 else 900.0
				v = (1.0 if sin(TAU * f3 * t) > 0.0 else -1.0) * 0.35 * (1.0 - t / dur)
			"saw":
				# two-stroke engine: a buzzy square at ~60 Hz with chain rattle
				phase += TAU * (55.0 + 25.0 * sin(TAU * 7.0 * t)) / RATE
				lp = lerp(lp, noise, 0.7)
				v = ((1.0 if sin(phase) > 0.0 else -1.0) * 0.5 + lp * 0.35) * minf(1.0, t * 30.0) * (1.0 - t / dur * 0.5)
			"buster":
				var fb := 1200.0 if t < 0.04 else 1600.0
				v = (1.0 if sin(TAU * fb * t) > 0.0 else -1.0) * 0.4 * (1.0 - t / dur)
			"charge":
				phase += TAU * (300.0 + 1600.0 * t / dur) / RATE
				v = (1.0 if sin(phase) > 0.0 else -1.0) * 0.25
			"fireball":
				phase += TAU * (900.0 - 3000.0 * t) / RATE
				v = (1.0 if sin(phase) > 0.0 else -1.0) * 0.35 * (1.0 - t / dur)
			"bow":
				lp = lerp(lp, noise, 0.3)
				v = (sin(TAU * 140.0 * t) * 0.6 + lp * 0.5) * exp(-t * 14.0)
			"portal":
				phase += TAU * (500.0 + 300.0 * sin(TAU * 9.0 * t)) / RATE
				lp = lerp(lp, noise, 0.1)
				v = (sin(phase) * 0.4 + lp * 1.5) * sin(PI * t / dur)
			"bfg":
				phase += TAU * (40.0 + 500.0 * t * t) / RATE
				lp = lerp(lp, noise, 0.2)
				v = (sin(phase) * 0.7 + lp * 0.8) * minf(1.0, t * 3.0) * (1.0 - t / dur)
			"saber":
				phase += TAU * (95.0 + 60.0 * sin(PI * t / dur)) / RATE
				v = (sin(phase) * 0.6 + sin(phase * 2.01) * 0.3) * sin(PI * t / dur)
			"click":
				v = (noise * 0.6 + (1.0 if sin(TAU * 2600.0 * t) > 0.0 else -1.0) * 0.4) * exp(-t * 140.0)
			"levelup":
				var notes := [523.0, 659.0, 784.0, 1047.0]
				var fn: float = notes[mini(3, int(t / 0.09))]
				v = (1.0 if sin(TAU * fn * t) > 0.0 else -1.0) * 0.3 * (1.0 - t / dur * 0.6)
		var b := int(clampf(v, -1.0, 1.0) * 127.0)
		data[i] = b & 0xFF
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_8_BITS
	s.mix_rate = RATE
	s.stereo = false
	s.data = data
	return s
