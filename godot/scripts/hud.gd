extends CanvasLayer

var _label: Label


func _ready() -> void:
	_label = Label.new()
	_label.position = Vector2(20, 16)
	_label.add_theme_font_size_override("font_size", 22)
	_label.add_theme_color_override("font_color", Color(1, 1, 1))
	_label.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_label.add_theme_constant_override("outline_size", 4)
	add_child(_label)


func refresh(kmh: float, grad_pct: float, surface_id: int, elevation: float, names: Array, load_status := "") -> void:
	var surface := "?"
	if surface_id >= 0 and surface_id < names.size():
		surface = names[surface_id]

	var arrow := "flat"
	if grad_pct > 0.3:
		arrow = "up"
	elif grad_pct < -0.3:
		arrow = "down"

	_label.text = "Speed:   %5.1f km/h\nGrade:   %+5.1f %%  (%s)\nSurface: %s\nElevation: %6.1f m\n\nSteer: A / D  or  handlebar tilt    Jump: Space / BOOT" % [
		kmh, grad_pct, arrow, surface, elevation,
	]
	if not load_status.is_empty():
		_label.text += "\nT110 · " + load_status
