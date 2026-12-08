extends Control

const RIDE_SCENE := "res://scenes/main.tscn"
const TERRAIN := preload("res://scripts/terrain.gd")
const BRIDGE_EXE := "bridge.exe"
const CMD_PORT := 5006

const BACKGROUND := Color("#101714")
const PANEL := Color("#19251f")
const BORDER := Color("#35483d")
const TEXT := Color("#f1f6ef")
const MUTED := Color("#aabbaf")
const ACCENT := Color("#c5fb70")
const OK_GREEN := Color("#4ade80")
const ERR_RED := Color("#f87171")

const PROFILE_SAMPLES := 120

var _play: Button
var _btn_trainer: Button
var _btn_cadence: Button
var _lbl_trainer: Label
var _lbl_cadence: Label
var _lbl_hint: Label
var _profile := PackedFloat32Array()

var _udp: PacketPeerUDP
var _bridge_pid := -1


func _ready() -> void:
	var terrain := TERRAIN.new()
	var length := terrain.total_length()
	for i in range(PROFILE_SAMPLES + 1):
		_profile.append(terrain.road_height(length * i / PROFILE_SAMPLES))
	terrain.free()

	var center := CenterContainer.new()
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var content := VBoxContainer.new()
	content.custom_minimum_size.x = 620
	content.add_theme_constant_override("separation", 18)
	center.add_child(content)

	content.add_child(_label("CYCLE / ВЕЛОСИМУЛЯТОР", 18, ACCENT))

	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", _style(PANEL, BORDER, 24, 28))
	content.add_child(card)
	var route := VBoxContainer.new()
	route.add_theme_constant_override("separation", 10)
	card.add_child(route)
	route.add_child(_label("Лесные тропы", 46, TEXT))
	route.add_child(_label("Открытый мир  ·  Грунт и трава", 19, MUTED))
	route.add_child(_label("Профиль высот у старта", 15, MUTED))
	var chart := Control.new()
	chart.custom_minimum_size.y = 130
	chart.draw.connect(_draw_profile.bind(chart))
	chart.resized.connect(chart.queue_redraw)
	route.add_child(chart)

	# --- Блок подключения оборудования ---
	var conn_card := PanelContainer.new()
	conn_card.add_theme_stylebox_override("panel", _style(PANEL, BORDER, 20, 16))
	content.add_child(conn_card)
	var conn := HBoxContainer.new()
	conn.add_theme_constant_override("separation", 14)
	conn_card.add_child(conn)

	var left_col := VBoxContainer.new()
	left_col.add_theme_constant_override("separation", 6)
	conn.add_child(left_col)

	_btn_trainer = Button.new()
	_btn_trainer.text = "Подключить станок"
	_btn_trainer.custom_minimum_size.y = 44
	_btn_trainer.add_theme_font_size_override("font_size", 18)
	_btn_trainer.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_btn_trainer.pressed.connect(_on_trainer_pressed)
	left_col.add_child(_btn_trainer)

	_lbl_trainer = _label("Станок: не подключён", 13, MUTED)
	_lbl_trainer.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	left_col.add_child(_lbl_trainer)

	var right_col := VBoxContainer.new()
	right_col.add_theme_constant_override("separation", 6)
	conn.add_child(right_col)

	_btn_cadence = Button.new()
	_btn_cadence.text = "Подключить каденс"
	_btn_cadence.custom_minimum_size.y = 44
	_btn_cadence.add_theme_font_size_override("font_size", 18)
	_btn_cadence.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_btn_cadence.pressed.connect(_on_cadence_pressed)
	right_col.add_child(_btn_cadence)

	_lbl_cadence = _label("Каденс: не подключён", 13, MUTED)
	_lbl_cadence.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	right_col.add_child(_lbl_cadence)

	_play = Button.new()
	_play.name = "Play"
	_play.text = "Играть  →"
	_play.custom_minimum_size.y = 64
	_play.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_play.add_theme_font_size_override("font_size", 26)
	for state in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color"]:
		_play.add_theme_color_override(state, BACKGROUND)
	_play.add_theme_stylebox_override("normal", _style(ACCENT, ACCENT, 16))
	_play.add_theme_stylebox_override("hover", _style(Color("#dcffa3"), ACCENT, 16))
	_play.add_theme_stylebox_override("pressed", _style(Color("#a4d952"), ACCENT, 16))
	_play.add_theme_stylebox_override("focus", _style(Color.TRANSPARENT, TEXT, 16))
	_play.pressed.connect(_start_ride)
	content.add_child(_play)
	_play.grab_focus()

	_lbl_hint = _label("A / D — поворот     ·     Пробел — прыжок", 15, MUTED)
	_lbl_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.add_child(_lbl_hint)

	# --- UDP сокет для команд мосту ---
	_udp = PacketPeerUDP.new()
	var bind_err := _udp.bind(CMD_PORT, "127.0.0.1")
	if bind_err != OK:
		push_warning("Menu UDP bind failed on port %d: %d" % [CMD_PORT, bind_err])
	_udp.connect_to_host("127.0.0.1", CMD_PORT)


# --- Поиск bridge.exe: рядом с игрой, и в папке проекта (редактор) ---
func _find_bridge_exe() -> String:
	var exe_path := OS.get_executable_path().get_base_dir().path_join(BRIDGE_EXE)
	if FileAccess.file_exists(exe_path):
		return exe_path
	var res_path := "res://" + BRIDGE_EXE
	if FileAccess.file_exists(res_path):
		return ProjectSettings.globalize_path(res_path)
	return ""


func _on_trainer_pressed() -> void:
	if _bridge_pid == -1:
		var exe_path := _find_bridge_exe()
		if exe_path == "":
			_set_status(_lbl_trainer, "Ошибка: %s не найден!" % BRIDGE_EXE, ERR_RED)
			_btn_trainer.text = "Подключить станок"
			return

		_bridge_pid = OS.create_process(exe_path, [])
		if _bridge_pid < 0:
			_set_status(_lbl_trainer, "Не удалось запустить мост", ERR_RED)
			_bridge_pid = -1
			return

		_btn_trainer.text = "Подключение..."
		_set_status(_lbl_trainer, "Запуск моста…", MUTED)

		var timer := get_tree().create_timer(1.5)
		timer.timeout.connect(_on_trainer_connect_timeout)
	else:
		_udp.put_packet("DISCONNECT".to_utf8_buffer())
		if _bridge_pid != -1:
			OS.kill(_bridge_pid)
			_bridge_pid = -1
		_btn_trainer.text = "Подключить станок"
		_set_status(_lbl_trainer, "Станок: отключён", MUTED)


func _on_trainer_connect_timeout() -> void:
	_udp.put_packet("CONNECT".to_utf8_buffer())


# --- Каденс ---------------------------------------------------------------
func _on_cadence_pressed() -> void:
	if _bridge_pid == -1:
		var exe_path := _find_bridge_exe()
		if exe_path == "":
			_set_status(_lbl_cadence, "Ошибка: %s не найден!" % BRIDGE_EXE, ERR_RED)
			return

		_bridge_pid = OS.create_process(exe_path, [])
		if _bridge_pid < 0:
			_set_status(_lbl_cadence, "Не удалось запустить мост", ERR_RED)
			_bridge_pid = -1
			return

		var timer := get_tree().create_timer(1.5)
		timer.timeout.connect(_on_cadence_connect_timeout)
	else:
		_udp.put_packet("CADENCE_DISCONNECT".to_utf8_buffer())
		_btn_cadence.text = "Подключить каденс"
		_set_status(_lbl_cadence, "Каденс: отключён", MUTED)


func _on_cadence_connect_timeout() -> void:
	_udp.put_packet("CADENCE_CONNECT".to_utf8_buffer())


# --- Ответы от моста ------------------------------------------------------
func _process(delta: float) -> void:
	while _udp.get_available_packet_count() > 0:
		var packet := _udp.get_packet().get_string_from_utf8()
		if packet == "CONNECTED":
			_btn_trainer.text = "Отключить станок"
			_set_status(_lbl_trainer, "Станок подключён! Можно ехать.", OK_GREEN)
		elif packet == "FAILED":
			_btn_trainer.text = "Подключить станок"
			_set_status(_lbl_trainer, "Станок не найден. Проверьте питание.", ERR_RED)
			if _bridge_pid != -1:
				OS.kill(_bridge_pid)
				_bridge_pid = -1
		elif packet == "DISCONNECTED":
			_btn_trainer.text = "Подключить станок"
			_set_status(_lbl_trainer, "Станок: отключён", MUTED)
		elif packet == "CADENCE_CONNECTED":
			_btn_cadence.text = "Отключить каденс"
			_set_status(_lbl_cadence, "Каденс подключён", OK_GREEN)
		elif packet == "CADENCE_FAILED":
			_btn_cadence.text = "Подключить каденс"
			_set_status(_lbl_cadence, "Датчик каденса не найден", ERR_RED)
			if _bridge_pid != -1:
				OS.kill(_bridge_pid)
				_bridge_pid = -1
		elif packet == "CADENCE_DISCONNECTED":
			_btn_cadence.text = "Подключить каденс"
			_set_status(_lbl_cadence, "Каденс: отключён", MUTED)


func _set_status(lbl: Label, text: String, color: Color) -> void:
	lbl.text = text
	lbl.add_theme_color_override("font_color", color)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BACKGROUND)


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()
	elif what == NOTIFICATION_WM_CLOSE_REQUEST:
		if _bridge_pid != -1:
			OS.kill(_bridge_pid)
			_bridge_pid = -1
		get_tree().quit()


func _draw_profile(chart: Control) -> void:
	var area := Rect2(4, 5, chart.size.x - 8, chart.size.y - 12)
	for i in range(5):
		var y := area.position.y + area.size.y * i / 4.0
		chart.draw_line(Vector2(area.position.x, y), Vector2(area.end.x, y), BORDER)

	var low: float = _profile[0]
	var high: float = low
	for height in _profile:
		low = minf(low, height)
		high = maxf(high, height)
	var line := PackedVector2Array()
	for i in range(_profile.size()):
		var x := area.position.x + area.size.x * i / PROFILE_SAMPLES
		var y := area.end.y - area.size.y * 0.85 * inverse_lerp(low - 1.0, high + 1.0, _profile[i])
		line.append(Vector2(x, y))
	var fill := line.duplicate()
	fill.append(Vector2(area.end.x, area.end.y))
	fill.append(Vector2(area.position.x, area.end.y))
	chart.draw_colored_polygon(fill, Color(ACCENT, 0.16))
	chart.draw_polyline(line, ACCENT, 2.5, true)


func _start_ride() -> void:
	var error := get_tree().change_scene_to_file(RIDE_SCENE)
	if error != OK:
		_lbl_hint.text = "Не удалось загрузить трассу. Попробуйте ещё раз."
		push_error("Could not start ride: %s" % error_string(error))


func _label(value: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label


func _style(fill: Color, border: Color, radius: int, padding: int = 0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(radius)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		style.set_content_margin(side, padding)
	return style
