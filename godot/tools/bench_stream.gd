extends SceneTree
# Automated camera traverse for comparing two builds. Does not save preferences.
func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var settings := root.get_node("Graphics")
	var fsr := "--bench-fsr" in OS.get_cmdline_user_args()
	if "--bench-medium" in OS.get_cmdline_user_args():
		settings.shadows = 1
	settings.scale_3d = .75 if fsr else 1.
	settings.upscale = 1 if fsr else 0
	settings.fps_limit = 0
	settings.vsync = false
	settings.apply()
	print("BENCH ", RenderingServer.get_video_adapter_name(), " ", root.size, " scale ", root.scaling_3d_scale, " foliage ", settings.foliage, " shadows ", settings.shadows)
	var game = load("res://scenes/main.tscn").instantiate()
	var started := Time.get_ticks_usec()
	root.add_child(game)
	print("READY ms ", (Time.get_ticks_usec() - started) / 1000., " spawn ", game.bike.position)
	game.set_process(false)
	game.set_physics_process(false)
	game.bike.set_physics_process(false)
	game._weather.hour = 12.
	var terrain = game.terrain
	var start: Vector3 = game.bike.position
	var frame_times := PackedFloat64Array()
	var stream_times := PackedFloat64Array()
	var calls := 0.
	var primitives := 0.
	var slow := 0
	var last := Time.get_ticks_usec()
	for i in range(-90, 960):
		await process_frame
		var now := Time.get_ticks_usec()
		var elapsed := (now - last) * .001
		last = now
		var p := start + Vector3(0., 0., maxf(i, 0.) * .25)
		p.y = terrain.riding_height(p.x, p.z) + .05
		game.bike.position = p
		game._update_camera(1./60.)
		game._weather.advance(1./60., p, 102.)
		var t := Time.get_ticks_usec()
		terrain.update_chunks(p)
		var cost := (Time.get_ticks_usec() - t) * .001
		if i >= 0:
			frame_times.append(elapsed)
			stream_times.append(cost)
			calls += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
			primitives += Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
			if elapsed > 25.:
				slow += 1
			if i % 240 == 0:
				print("STEP ", i, " chunks ", terrain._chunks.size(), " horizon ", terrain._horizon.size(), " queue ", terrain._pending_chunks.size(), "/", terrain._pending_horizon.size())
	var count := float(frame_times.size())
	var total := 0.
	for ms in frame_times:
		total += ms
	print("BENCH fps ", count * 1000. / total, " over25 ", slow, " calls ", calls / count, " primitives ", primitives / count)
	report("FRAME", frame_times)
	report("STREAM", stream_times)
	game.audio.stop_playback()
	await create_timer(.35).timeout
	quit()

func report(label: String, data: PackedFloat64Array) -> void:
	data.sort()
	var total := 0.
	for ms in data:
		total += ms
	print(label, " mean ", total / data.size(), " p95 ", data[int(.95 * data.size())], " p99 ", data[int(.99 * data.size())], " max ", data[-1])
