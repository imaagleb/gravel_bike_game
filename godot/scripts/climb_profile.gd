extends Control

const Grades := preload("res://scripts/grade_scale.gd")
const STEP := 10.
const COUNT := 60
var _samples := PackedFloat32Array()
var _distance := -INF
var _course := -1
var _card := StyleBoxFlat.new()

func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	visible = false
	size = Vector2(350, 124)
	_card.bg_color = Color("10232be8")
	_card.set_corner_radius_all(14)

func refresh(route) -> void:
	visible = route.active and route.selected >= 11
	if not visible:
		_distance = -INF
		return
	var screen := get_viewport_rect().size
	scale = Vector2.ONE * minf(1., screen.x / 900.)
	position = Vector2(18., screen.y - size.y * scale.y - 18.)
	if route.selected == _course and absf(route.distance - _distance) < 4.:
		return
	_course = route.selected
	_distance = route.distance
	_samples.clear()
	for i in COUNT + 1:
		_samples.append(route.elevation_at(_distance + i * STEP))
	queue_redraw()

func _draw() -> void:
	if _samples.is_empty():
		return
	var low := _samples[0]
	var high := low
	var gain := 0.
	var peak := 0.
	for i in range(1, COUNT + 1):
		low = minf(low, _samples[i])
		high = maxf(high, _samples[i])
		var rise := maxf(0., _samples[i] - _samples[i-1])
		gain += rise
		peak = maxf(peak, rise * 100. / STEP)
	draw_style_box(_card, Rect2(Vector2.ZERO, size))
	var font := ThemeDB.fallback_font
	draw_string(font, Vector2(16,24), "Впереди 600 м", HORIZONTAL_ALIGNMENT_LEFT, -1, 16)
	draw_string(font, Vector2(150,24), "Набор +%.0f м" % gain, HORIZONTAL_ALIGNMENT_RIGHT, 184, 16)
	var previous := Vector2.ZERO
	for i in COUNT + 1:
		var point := Vector2(16. + i * 318. / COUNT, 90. - 52. * (_samples[i] - low) / maxf(5., high - low))
		if i > 0:
			var grade := (_samples[i] - _samples[i-1]) * 100. / STEP
			var color := Color(Grades.COLORS[Grades.band(grade)]) if grade >= 0. else Color("72c9ff")
			draw_line(previous, point, color, 3., true)
		else:
			draw_circle(point, 4., Color.WHITE)
		previous = point
	draw_string(font, Vector2(16,113), "Макс. подъём %.1f%%" % peak, HORIZONTAL_ALIGNMENT_LEFT, -1, 14)
	draw_string(font, Vector2(200,113), "Δ высоты %.0f м" % (high-low), HORIZONTAL_ALIGNMENT_RIGHT, 134, 14)
