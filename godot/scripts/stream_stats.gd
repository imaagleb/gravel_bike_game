extends CanvasLayer

var world: WorldGenerator
var _panel := PanelContainer.new()
var _text := Label.new()
var _last := 0
var _elapsed := 0
var _frames := 0
var _worst := 0
var _stream_peak := 0

func _ready() -> void:
	layer = 50
	_panel.position = Vector2(18, 106)
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color("101319ec")
	style.set_content_margin_all(12.)
	style.set_corner_radius_all(5)
	_panel.add_theme_stylebox_override("panel", style)
	_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_text.add_theme_font_size_override("font_size", 16)
	_text.add_theme_color_override("font_color", Color("e4f6ff"))
	_panel.add_child(_text)
	add_child(_panel)
	hide()
	set_process(false)

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.keycode == KEY_F3 and event.pressed and not event.echo:
		visible = not visible
		_last = Time.get_ticks_usec()
		_elapsed = 0
		_frames = 0
		_worst = 0
		_stream_peak = 0
		set_process(visible)
		get_viewport().set_input_as_handled()

func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	var frame := now - _last
	_last = now
	_elapsed += frame
	_frames += 1
	_worst = maxi(_worst, frame)
	_stream_peak = maxi(_stream_peak, world.last_update_us)
	if _elapsed < 250000:
		return
	var distant := world._fallback.size()
	for tile: Node3D in world._horizon.values():
		if tile.visible:
			distant += 1
	_text.text = ("F3   ORIGINAL ISLAND     %.1f FPS\n" +
		"Кадр   %.2f мс   ·   пик %.2f мс\n" +
		"Чанки   %d ближних   ·   %d дальних\n" +
		"В очереди   %d + %d   ·   в работе %d\n" +
		"Draw calls   %d   ·   примитивы %d\n" +
		"CPU ближний / дальний   %.2f / %.2f мс\n" +
		"Подгрузка за кадр   пик %.2f мс") % [
		_frames * 1e6 / _elapsed, _elapsed * .001 / _frames, _worst * .001,
		world._chunks.size(), distant, world._pending_chunks.size(),
		world._pending_horizon.size(), int(world._building),
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
		world.last_chunk_us * .001, world.last_horizon_us * .001, _stream_peak * .001]
	_elapsed = 0
	_frames = 0
	_worst = 0
	_stream_peak = 0
