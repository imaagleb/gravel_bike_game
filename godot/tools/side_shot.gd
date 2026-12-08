extends Node

# Temporary side-view screenshot for verifying the bike/wheel fix.
# Run with:
#   Godot_v4.7.2-stable_win64.exe --path godot res://tools/side_shot.tscn


func _ready() -> void:
	var main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	for i in range(120):
		await get_tree().process_frame
	main._cam_yaw = 1.57      # look at the bike from the side
	main._cam_pitch = 0.12
	for i in range(40):
		await get_tree().process_frame
	var img: Image = get_viewport().get_texture().get_image()
	var err := img.save_png("f:/gravel_bike_game/_side.png")
	print("SIDESHOT err=", err)
	get_tree().quit()