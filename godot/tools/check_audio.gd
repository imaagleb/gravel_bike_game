extends SceneTree
# Run with godot --headless --path godot -s res://tools/check_audio.gd
var errors := 0
var audio
var weather := preload("res://scripts/dynamic_weather.gd").new()
var world

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok:
		printerr("FAIL ", message)
		errors += 1

func settle(speed: float, rpm: float, brake := 0.) -> void:
	for i in 120:
		audio._mix(1. / 60., speed, false, false, rpm, 0., brake, weather, false)

func gain(key: String) -> float:
	return audio.players[key].volume_linear

func run() -> void:
	world = load("res://scripts/terrain.gd").new()
	audio = load("res://scripts/audio_manager.gd").new()
	var mixer := root.get_node("AudioMix")
	# Save in a private temporary file, leaving real player preferences untouched.
	var temp := FileAccess.create_temp(FileAccess.READ_WRITE, "graveloop-audio", "cfg")
	mixer.config_path = temp.get_path_absolute()
	mixer._load_settings()
	var controls: VBoxContainer = mixer.controls()
	root.add_child(controls)
	check(controls.get_child_count() == 5, "five sliders")
	var slider := controls.get_child(1).get_node("Bicycle") as HSlider
	slider.value = 0.
	mixer._process(.05)
	var index := AudioServer.get_bus_index("Bicycle")
	check(not AudioServer.is_bus_mute(index) and AudioServer.get_bus_volume_db(index) < 0., "smooth bus ramp")
	mixer._process(.4)
	check(AudioServer.is_bus_mute(index), "mute")
	slider.value = 43.
	mixer._process(.4)
	mixer._levels.clear()
	mixer._load_settings()
	check(is_equal_approx(mixer._levels["Bicycle"], .43) and mixer._levels["Master"] == 1., "saved channel level")
	slider.value = 100.
	mixer._process(.4)
	controls.free()
	for bus in ["Master", "Bicycle", "Environment", "Weather", "UI"]:
		check(AudioServer.get_bus_index(bus) >= 0, "missing bus " + bus)
	var camera := Camera3D.new()
	root.add_child(camera)
	audio.terrain = world
	root.add_child(audio)
	var p := Vector3(world.coast_radius(0.) - 6., world.SEA_LEVEL, 0.)
	camera.position = p + Vector3(0., 2., 4.)
	for i in 120:
		audio.update(1. / 60., p, 0., false, false, 0., 0., 0., weather)
	await process_frame
	await process_frame
	check(audio.water.playing and audio.water.volume_linear > .05, "audible coast")
	check(audio.water.global_position.x > p.x and absf(audio.water.global_position.y - world.SEA_LEVEL) < .1, "coast position")
	var playback: AudioStreamPlayback = audio.water.get_stream_playback()
	var calm: float = audio.water.volume_linear
	weather.wet = 1.
	weather.wind_strength = 1.8
	settle(0., 0.)
	check(audio.water.volume_linear > calm and gain("rain") > .25, "storm")
	var rain := gain("rain")
	weather.wet = .35
	settle(0., 0.)
	check(gain("rain") > .05 and gain("rain") < rain, "light rain")
	weather.wet = 0.
	weather.wind_strength = .35
	audio._canopy = 1.
	audio._meadow = 1.
	weather.hour = 12.
	settle(0., 0.)
	check(gain("birds") > .05 and gain("leaves") > .015, "daytime forest")
	var idle_wind := gain("wind")
	weather.hour = 1.
	settle(0., 0.)
	check(gain("birds") < .001 and gain("night") > .03, "night")
	for key in ["hub", "chain", "pedal", "brake", "gravel"]:
		check(gain(key) < .001, "idle " + key)
	for i in audio.TYRES.size():
		audio._surface = i
		settle(10., 0.)
		for j in audio.TYRES.size():
			var key: String = audio.TYRES[j]
			check(gain(key) > .05 if i == j else gain(key) < .001, "contact " + key)
	check(gain("wind") > idle_wind and gain("hub") > .1 and gain("chain") < .001, "coasting")
	audio._surface = 1
	audio._update_bike(1. / 60., 10., false, 0., 0.)
	check(gain("gravel") > .01 and gain("snow") > .01, "crossfade")
	settle(10., 45.)
	var low_pitch: float = audio.players["chain"].pitch_scale
	var low_gain := gain("chain")
	settle(15., 95., 1.)
	check(gain("brake") > .15 and gain("chain") > low_gain and gain("hub") < .001, "pedal and brake")
	check(audio.players["chain"].pitch_scale > low_pitch, "cadence pitch")
	for i in 60:
		audio._mix(1. / 60., 10., true, i == 0, 0., -7., 1., weather, false)
	check(audio.players["jump"].playing and gain("brake") < .001 and gain("gravel") < .001, "airborne")
	audio._mix(.016, 10., false, false, 0., 0., 0., weather, false)
	check(audio.players["land"].playing and gain("land") > .25, "landing")
	for i in 120:
		audio.update(1. / 60., Vector3.ZERO, 10., false, false, 85.)
	check(audio.water.volume_linear < .002 and playback == audio.water.get_stream_playback(), "continuous water loop")
	audio.set_paused(true)
	audio._process(.12)
	var song: AudioStreamPlayer = audio._music

	check(song.playing and song.stream.loop and song.volume_linear < .03, "music fades in")
	audio._process(1.2)
	check(song.volume_linear > .3 and not song.stream_paused, "pause music audible")
	song.seek(song.stream.get_length() - .1)
	var voice := song.get_stream_playback()
	await create_timer(.7).timeout
	check(song.playing and voice.get_loop_count() > 0, "music wraps at end")
	audio.set_paused(false)
	audio._process(.2)
	check(song.volume_linear > .01 and song.volume_linear < .3, "music fades out")
	audio.set_paused(true)
	audio._process(.2)
	check(song.get_stream_playback() == voice, "rapid pause preserves music")
	check(audio.water.stream_paused and audio.players["chain"].stream_paused, "pause")
	audio.set_paused(false)
	audio._process(.5)
	check(song.stream_paused and song.volume_linear < .001, "music silent during ride")
	audio.set_paused(true)
	check(not song.stream_paused and song.get_stream_playback() == voice, "resume music")
	audio.set_paused(false)
	check(not audio.water.stream_paused and not audio.players["chain"].stream_paused, "resume")
	var captures := {}
	for bus: String in mixer.LABELS:
		var capture := AudioEffectCapture.new()
		capture.buffer_length = 1.
		AudioServer.add_bus_effect(AudioServer.get_bus_index(bus), capture)
		captures[bus] = capture
	weather.wet = 1.
	weather.wind_strength = 1.8
	audio._canopy = 1.
	audio._shore = 4.
	settle(16., 100., 1.)
	mixer.click()
	await create_timer(.35).timeout
	for bus: String in captures:
		var capture: AudioEffectCapture = captures[bus]
		var frames := capture.get_buffer(capture.get_frames_available())
		var peak := 0.
		var energy := 0.
		for frame in frames:
			peak = maxf(peak, maxf(absf(frame.x), absf(frame.y)))
			energy += frame.length_squared()
		print(bus, " samples ", frames.size(), " peak ", peak, " RMS ", sqrt(energy / maxi(1, frames.size() * 2)))
		check(peak > .0001 and peak < 1., bus + " output")
		var channel := AudioServer.get_bus_index(bus)
		AudioServer.remove_bus_effect(channel, AudioServer.get_bus_effect_count(channel) - 1)
	world.free()
	weather.free()
	audio.stop_playback()
	await create_timer(.2).timeout
	print("Audio checks failed: ", errors)
	quit(1 if errors else 0)
