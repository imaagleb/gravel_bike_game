extends Control

var elapsed := 0.0
var wordmark := FontVariation.new()

func _ready() -> void:
	wordmark.base_font = ThemeDB.fallback_font
	wordmark.variation_embolden = 1.0

func _process(delta: float) -> void:
	elapsed += delta
	queue_redraw()
	if elapsed >= 2.0:
		_open_menu()

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		get_viewport().set_input_as_handled()
		_open_menu()

func _open_menu() -> void:
	set_process(false)
	get_tree().change_scene_to_file("res://scenes/menu.tscn")

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("101319"))
	var center := size * 0.5
	var s := minf(size.x / 1280.0, size.y / 720.0)
	var points := PackedVector2Array()
	var progress := clampf(elapsed / 0.95, 0.0, 1.0)
	for i in range(161):
		var t := TAU * progress * float(i) / 160.0
		points.append(center + Vector2(88 * sin(t), 35 * sin(2 * t) - 58) * s)
	if progress > 0.0:
		draw_polyline(points, Color("487fff"), maxf(2.0, 8.0 * s), true)
	var alpha := smoothstep(0.35, 0.95, elapsed)
	var pixels := maxi(16, roundi(64 * s))
	var width := wordmark.get_string_size("graveloop.", HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
	var start := center + Vector2(-width * 0.5, 56 * s)
	draw_string(wordmark, start, "graveloop", HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, Color(0.96, 0.97, 0.99, alpha))
	var dx := wordmark.get_string_size("graveloop", HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
	draw_string(wordmark, start + Vector2(dx, 0), ".", HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, Color(0.282, 0.498, 1.0, alpha))
