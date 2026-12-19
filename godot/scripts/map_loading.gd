extends CanvasLayer

signal failed(error: Error)

var bar := ProgressBar.new()

func _ready() -> void:
	layer = 120
	var backdrop := ColorRect.new()
	backdrop.color = Color("101319")
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	backdrop.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var column := VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation", 12)
	center.add_child(column)
	var logo := TextureRect.new()
	logo.texture = preload("res://menu_mark.svg")
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.custom_minimum_size.y = 64
	column.add_child(logo)
	for caption in ["graveloop.", "Загрузка карты"]:
		var label := Label.new()
		label.text = caption
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.add_theme_font_size_override("font_size", 44 if caption == "graveloop." else 20)
		column.add_child(label)
	bar.custom_minimum_size = Vector2(280, 28)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color("487fff")
	bar.add_theme_stylebox_override("fill", fill)
	column.add_child(bar)

func _input(_event: InputEvent) -> void:
	get_viewport().set_input_as_handled()

func load_map(path: String, routes: bool) -> void:
	var tree := get_tree()
	await tree.process_frame
	await tree.process_frame
	var error := ResourceLoader.load_threaded_request(path, "PackedScene")
	if error != OK:
		_fail(error)
		return
	var progress := []
	while true:
		var status := ResourceLoader.load_threaded_get_status(path, progress)
		if status == ResourceLoader.THREAD_LOAD_LOADED:
			break
		if status != ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			_fail(ERR_CANT_OPEN)
			return
		bar.value = maxf(bar.value, progress[0] * 60.0)
		await tree.process_frame
	bar.value = 60
	await tree.process_frame
	var packed: PackedScene = ResourceLoader.load_threaded_get(path)
	var world := packed.instantiate()
	if routes:
		world.set("open_map_on_start", true)
	error = tree.change_scene_to_node(world)
	if error != OK:
		world.free()
		_fail(error)
		return
	await tree.scene_changed
	if "world_progress" in world:
		while world.loading:
			bar.value = 60.0 + 39.0 * world.world_progress
			await tree.process_frame
	bar.value = 100
	await tree.process_frame
	await tree.process_frame
	queue_free()

func _fail(error: Error) -> void:
	failed.emit(error)
	queue_free()
