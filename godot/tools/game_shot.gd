extends Node

# Loads the real game scene, lets it settle, aims the chase camera up toward the
# sun, saves a screenshot (user://game_shot.png) and quits. Run with:
#   Godot_v4.7.2-stable_win64.exe --path godot res://tools/game_shot.tscn

func _ready() -> void:
	var main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().create_timer(2.0).timeout
	# Aim the chase camera up and toward the sun's azimuth (~-40 deg).
	main._cam_pitch = -0.18
	main._cam_yaw = -0.70
	await get_tree().create_timer(1.0).timeout
	var img: Image = get_viewport().get_texture().get_image()
	var err := img.save_png("user://game_shot.png")
	var f := FileAccess.open("user://game_shot_result.txt", FileAccess.WRITE)
	f.store_string("err=%d size=%dx%d" % [err, img.get_width(), img.get_height()])
	f.close()
	get_tree().quit()
