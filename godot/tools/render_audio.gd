extends SceneTree
# Offline, deterministic mono PCM. Run from godot/ with --headless -s tools/render_audio.gd.
const RATE := 24000
const DIR := "res://audio/synth/"
var rng := RandomNumberGenerator.new()
var samples := PackedFloat32Array()

func _initialize() -> void:
	rng.seed = 71023
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	for key in ["asphalt", "grass", "sand", "snow", "hub", "chain", "brake", "leaves", "rain", "night", "click"]:
		var seconds: float = {"hub": 1., "chain": 1.6, "night": 9., "rain": 6., "click": .09}.get(key, 3.)
		samples.resize(roundi(RATE * seconds))
		samples.fill(0.)
		match key:
			"asphalt":
				_noise(.012, .075, .83)
				_noise(.12, .5, .15)
				_tone(117., .028, 3.)
			"grass":
				_noise(.02, .13, .52)
				_grains(240, .045, 800., 3600., .26, .95)
			"sand":
				_noise(.006, .09, .65)
				_grains(2800, .006, 2500., 7900., .16, .86)
			"snow":
				_noise(.01, .06, .48)
				_grains(460, .032, 400., 1900., .32, .62)
			"hub":
				# 18 pawl strikes per turn at 4 turns/s.
				for i in 72:
					var t := i / 72.
					var amp := rng.randf_range(.66, 1.) * (1. if i % 3 == 0 else .7)
					_ping(t, .009, 2430., amp, .38)
					_ping(t + .0013, .011, 4710., amp * .53, .16)
			"chain":
				# Two revolutions of a 42-tooth ring at 75 RPM.
				for i in 84:
					var amp := (.64 + .25 * cos(TAU * i / 21.)) * rng.randf_range(.7, 1.)
					_ping(i / 52.5, .018, 780., amp, .45)
					_ping(i / 52.5 + .003, .009, 3270., amp * .58, .36)
			"brake":
				_noise(.18, .77, .44)
				_tone(1282., .055, 13.)
				_tone(2571., .025, 9.)
			"leaves":
				_noise(.07, .46, .22)
				_grains(380, .12, 1600., 4900., .23, .95)
			"rain":
				_noise(.025, .81, .21)
				_grains(2400, .023, 550., 5600., .42, .69)
			"night":
				for t in [.17, .54, 2.8, 3.2, 4.65, 6.1, 7.7]:
					var freq := rng.randf_range(3290., 3540.)
					for i in 5:
						_ping(t + .036 * i, .032, freq, .4, .012)
			"click":
				_ping(0., .04, 740., .42, .04)
				_ping(.007, .071, 1110., .3, 0.)
		if not _save(key):
			quit(1)
			return
	quit()

func _noise(slow: float, fast: float, gain: float) -> void:
	var a := 0.
	var b := 0.
	# Warm up both filters with the tail for continuity at loop boundaries.
	var noise := PackedFloat32Array()
	noise.resize(samples.size())
	for i in noise.size():
		noise[i] = rng.randf_range(-1., 1.)
	for i in range(-2000, noise.size()):
		a += slow * (noise[i] - a)
		b += fast * (noise[i] - b)
		if i >= 0:
			samples[i] += (b - a) * gain * (.78 + .13 * sin(TAU * i / noise.size()) + .09 * cos(8. * TAU * i / noise.size()))

func _tone(hz: float, gain: float, cycles: float) -> void:
	for i in samples.size():
		samples[i] += gain * sin(TAU * hz * i / RATE + 2. * sin(TAU * cycles * i / samples.size()))

func _grains(count: int, duration: float, low: float, high: float, gain: float, noise: float) -> void:
	for i in count:
		_ping(rng.randf() * samples.size() / RATE, duration * rng.randf_range(.45, 1.4),
			rng.randf_range(low, high), gain * rng.randf_range(.2, 1.), noise)

func _ping(start: float, duration: float, hz: float, gain: float, noise: float) -> void:
	var offset := roundi(start * RATE)
	var n := roundi(duration * RATE)
	for i in n:
		var t := float(i) / n
		var envelope := minf(1., t * 32.) * exp(-5. * t) * (1. - t)
		var wave := lerpf(sin(TAU * hz * i / RATE), rng.randf_range(-1., 1.), noise)
		samples[(offset + i) % samples.size()] += gain * envelope * wave

func _save(key: String) -> bool:
	var peak := 0.
	var energy := 0.
	for value in samples:
		peak = maxf(peak, absf(value))
		energy += value * value
	var scale := minf(.85 / peak, .135 / sqrt(energy / samples.size()))
	var pcm := PackedByteArray()
	pcm.resize(samples.size() * 2)
	for i in samples.size():
		pcm.encode_s16(i * 2, roundi(samples[i] * scale * 32767.))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.data = pcm
	if key != "click":
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_end = samples.size()
	return ResourceSaver.save(stream, DIR + key + ".res") == OK
