class_name Sfx
extends Node
## Steel scraping while blades are bound, a ring when they meet, a thud on a cut.
## Everything is synthesised at startup, so there are no audio files.

const RATE := 22050

var _scrape := AudioStreamPlayer.new()
var _ring := AudioStreamPlayer.new()
var _thud := AudioStreamPlayer.new()
var _gain := 0.0


func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	var scrape := PackedFloat32Array()
	var ring := PackedFloat32Array()
	var thud := PackedFloat32Array()
	var prev := 0.0
	var low := 0.0
	for i in RATE:
		var x := rng.randf_range(-1.0, 1.0)
		var time := float(i) / RATE
		scrape.append((x - prev) * 0.5) # differencing keeps the hiss, drops the rumble
		prev = x
		low += (x - low) * 0.05
		if time < 0.4:
			thud.append(low * 3.0 * exp(-time * 12.0))
		if time < 0.3:
			ring.append((sin(TAU * 1900.0 * time) + sin(TAU * 2870.0 * time)) * 0.4 * exp(-time * 22.0))
	_scrape.stream = _wav(scrape, true)
	_ring.stream = _wav(ring)
	_thud.stream = _wav(thud)
	_scrape.volume_db = -80.0
	for p in [_scrape, _ring, _thud]:
		add_child(p)
	_scrape.play()


## Call every frame with the contact force (0 when the blades are apart) and how
## fast the contact is sliding along the blade. A slide rasps higher.
func bind(force: float, slide: float, delta: float) -> void:
	_scrape.pitch_scale = lerpf(_scrape.pitch_scale, 0.8 + clampf(slide / 2.0, 0.0, 1.0), minf(1.0, delta * 20.0))
	_gain = lerpf(_gain, clampf(force / 6000.0, 0.0, 0.18), minf(1.0, delta * 30.0))
	_scrape.volume_db = linear_to_db(maxf(_gain, 0.0001))


func ring(volume: float) -> void:
	_ring.volume_db = linear_to_db(volume)
	_ring.play()


func thud() -> void:
	_thud.play()


func _wav(samples: PackedFloat32Array, loop := false) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		bytes.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.data = bytes
	if loop:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_end = samples.size()
	return wav
