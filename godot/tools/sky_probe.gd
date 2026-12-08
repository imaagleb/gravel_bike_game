extends Node

# Diagnostic: loads the real game scene, aims the chase camera up toward the sun,
# then screenshots the sky twice - once with the environment's fog ON (as the
# game ships it) and once with fog OFF - so we can tell whether fog is washing
# the sky out. Run with:
#   Godot_v4.7.2-stable_win64_console.exe --path godot res://tools/sky_probe.tscn

func _ready() -> void:
	var main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().create_timer(2.0).timeout
	main._cam_pitch = -0.18
	main._cam_yaw = -0.70
	await get_tree().create_timer(1.0).timeout

	var we: WorldEnvironment = null
	for child in main.get_children():
		if child is WorldEnvironment:
			we = child

	var env: Environment = we.environment
	var report: Array[String] = []
	report.append("we_found=%s" % (we != null))
	report.append("has_fog_sky_affect=%s" % ("fog_sky_affect" in env))
	if "fog_sky_affect" in env:
		report.append("fog_sky_affect=%s" % env.get("fog_sky_affect"))

	# 1) As shipped: fog on, default sky affect.
	await _shot("user://probe_fog.png")

	# 2) Fog on, but stop it from covering the sky background.
	if "fog_sky_affect" in env:
		env.set("fog_sky_affect", 0.0)
		await get_tree().create_timer(0.4).timeout
		await _shot("user://probe_skyaffect0.png")

	# 3) Reference: fog completely off.
	env.fog_enabled = false
	await get_tree().create_timer(0.4).timeout
	await _shot("user://probe_nofog.png")

	var f := FileAccess.open("user://probe_result.txt", FileAccess.WRITE)
	f.store_string("\n".join(report))
	f.close()
	get_tree().quit()


func _shot(path: String) -> void:
	for i in range(6):
		await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	img.save_png(path)
