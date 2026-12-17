extends Control

const Preview := preload("res://scripts/menu_preview.gd")
const RIDE_SCENE := "res://scenes/main.tscn"
const BRIDGE_EXE := "bridge.exe"
const INK := Color("101319")
const TEXT := Color("f4f6fa")
const MUTED := Color("a4b5cc")
const LIME := Color("487fff")
const MINT := Color("a4b5cc")
const VIEWS := [.68, 1.65, 2.56, .12]

var preview := Preview.new()
var ui := Control.new()
var _play: Button
var _routes: Button
var _exit: Button
var _account: Button
var _btn_trainer: Button
var _btn_cadence: Button
var _lbl_cadence: Label
var _cadence_panel := Panel.new()
var _lbl_trainer: Label
var _lbl_hint: Label
var _device := Panel.new()
var _views := Panel.new()
var _profile := PackedFloat32Array()
var _gain := 0.
var _controls: Label
var _control_panel := Panel.new()
var _mode_buttons: Array[Button] = []
var _bar_panel := Panel.new()
var _lbl_bar: Label
var _btn_bar: Button
var _bar_status := ""
var _view := 0
var _angle: float = VIEWS[0]
var _target: float = VIEWS[0]
var _last_status := ""
var bold := FontVariation.new()
var mono: Font = SystemFont.new()
var header := Panel.new()
var hardware_title: Label
var view_title: Label
var _hardware_toggle: Button
var _hardware_open := false


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	add_child(preview)
	var display := SystemFont.new()
	display.font_names = PackedStringArray(["Space Grotesk", "Segoe UI", "Arial"])
	bold.base_font = display
	(mono as SystemFont).font_names = PackedStringArray(["IBM Plex Mono", "Consolas", "DejaVu Sans Mono"])
	bold.variation_embolden = .75
	for i in 101:
		var y: float = preview.terrain.height_at(0, i * 2.)
		if i > 0:
			_gain += maxf(0, y - _profile[-1])
		_profile.append(y)
	add_child(ui)
	ui.draw.connect(_art)
	_panel(header, Vector2(1280, 88))
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_theme_stylebox_override("panel", _style(Color("101319d9"), Color("ffffff30"), 0))
	var logo := TextureRect.new()
	logo.texture = preload("res://graveloop.svg")
	logo.position = Vector2(46, 22)
	logo.size = Vector2(44, 44)
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	header.add_child(logo)
	_text(header, "graveloop.", 102, 24, 28, TEXT, true)
	_technical(header, "01 / RIDE", 330, 34, 15, LIME)
	_hardware_toggle = _button(header, "02 / HARDWARE", Rect2(475, 20, 180, 48), _toggle_hardware)
	_hardware_toggle.add_theme_font_override("font", mono)
	hardware_title = _technical(ui, "02 / ПОДКЛЮЧЕНИЕ УСТРОЙСТВ", 0, 0, 13, TEXT)
	view_title = _technical(ui, "CAMERA / VIEW", 0, 0, 12, TEXT)
	_technical(ui, "01 / FREE RIDE", 64, 154, 15, LIME)
	_text(ui, "ЛЕСНЫЕ", 58, 181, 66, TEXT, true)
	_text(ui, "ТРОПЫ.", 58, 248, 66, TEXT, true)
	_text(ui, "Открытый мир   /   Гравий и трава", 65, 326, 18, MUTED)
	_text(ui, "Профиль старта", 65, 374, 16, TEXT, true)
	_text(ui, "Набор  +%d м" % roundi(_gain), 351, 374, 14, MINT, true)
	_text(ui, "0 м", 65, 492, 12, MUTED)
	_text(ui, "100 м", 243, 492, 12, MUTED)
	_text(ui, "200 м", 416, 492, 12, MUTED)
	_play = _button(ui, "Начать заезд", Rect2(64, 535, 230, 58), _start_ride, true)
	_routes = _button(ui, "Маршруты · 16", Rect2(304, 535, 170, 58), _start_ride.bind(true))
	_play.name = "Play"
	_exit = _button(ui, "Выйти из игры", Rect2(0, 0, 200, 46), _quit_game)
	_exit.name = "Exit"
	_account = _button(ui, "Аккаунт", Rect2(0, 0, 200, 46), _open_account)
	_account.text = str(Account.profile.get("display_name", "03 / ACCOUNT")).left(22)
	_account.add_theme_font_override("font", mono)
	_lbl_hint = _text(ui, "", 65, 607, 14, MUTED)
	_controls = _text(ui, "", 65, 645, 14, TEXT)
	Input.joy_connection_changed.connect(_update_controls)
	_update_controls()
	_panel(_device, Vector2(411, 80))
	_device.draw.connect(_bluetooth)
	_text(_device, "Magene T110", 62, 12, 19, TEXT, true)
	_lbl_trainer = _text(_device, "", 62, 40, 13, MUTED)
	_lbl_trainer.size = Vector2(197, 37)
	_lbl_trainer.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_btn_trainer = _button(_device, "Подключить", Rect2(265, 17, 132, 46), _on_trainer_pressed)
	_panel(_cadence_panel, Vector2(411, 80))
	_cadence_panel.draw.connect(_draw_cadence)
	_text(_cadence_panel, "Датчик каденса", 62, 12, 19, TEXT, true)
	_lbl_cadence = _text(_cadence_panel, "", 62, 40, 13, MUTED)
	_lbl_cadence.size = Vector2(197, 37)
	_lbl_cadence.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_btn_cadence = _button(_cadence_panel, "Подключить", Rect2(265, 17, 132, 46), _on_cadence_pressed)
	_panel(_bar_panel, Vector2(411, 80))
	_bar_panel.draw.connect(_draw_bar)
	_text(_bar_panel, "Датчик угла руля", 62, 12, 19, TEXT, true)
	_lbl_bar = _text(_bar_panel, "", 62, 40, 13, MUTED)
	_lbl_bar.size = Vector2(197, 37)
	_lbl_bar.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_btn_bar = _button(_bar_panel, "Подключить", Rect2(265, 17, 132, 46), _on_bar_pressed)
	_panel(_control_panel, Vector2(411, 104))
	_text(_control_panel, "Настройки управления", 16, 11, 19, TEXT, true)
	var group := ButtonGroup.new()
	for i in RideControls.LABELS.size():
		var option := _button(_control_panel, RideControls.LABELS[i],
			Rect2(14 + i * 130, 45, 123, 44), _select_mode.bind(i))
		option.toggle_mode = true
		option.button_group = group
		option.add_theme_stylebox_override("pressed", _style(LIME, LIME, 0))
		option.add_theme_stylebox_override("hover_pressed", _style(LIME, LIME, 12))
		option.add_theme_color_override("font_pressed_color", TEXT)
		option.add_theme_color_override("font_hover_pressed_color", TEXT)
		option.button_pressed = RideControls.mode == i
		_mode_buttons.append(option)
	if RideControls.mode == RideControls.Mode.ESP32 and not Handlebar.active:
		_connect_bar()
	_panel(_views, Vector2(200, 52))
	_button(_views, "‹", Rect2(5, 5, 43, 42), _change_view.bind(-1))
	_button(_views, "›", Rect2(152, 5, 43, 42), _change_view.bind(1))
	_views.draw.connect(_dots)
	_set_hardware_visibility()
	_layout()
	resized.connect(_layout)
	_sync_status()
	_play.grab_focus()


func _select_mode(mode: int) -> void:
	RideControls.select_mode(mode)
	_mode_buttons[mode].button_pressed = true
	if mode == RideControls.Mode.ESP32 and not Handlebar.active:
		_connect_bar()
	_update_controls()


func _update_controls(_id := -1, _connected := false) -> void:
	_lbl_hint.text = "Левый стик — разгон · B — тормоз" if RideControls.mode == RideControls.Mode.GAMEPAD else "↑ разгон   ↓ тормоз"
	if Trainer.active:
		_lbl_hint.text = "Скорость ×%.1f · Настройка в паузе" % Trainer.speed_factor if Trainer.status == "connected" else "Ожидание подключения…"
	if RideControls.mode == RideControls.Mode.ESP32:
		_controls.text = "Руль ESP32 · BOOT — выставить центр\nПробел — прыжок     Esc — пауза" if Handlebar.status == "connected" else "Руль ESP32 · " + Handlebar.description()
		return
	if RideControls.mode == RideControls.Mode.KEYBOARD:
		_controls.text = "A / D — поворот     W / S — наклон вперёд / назад\nПробел — прыжок     Esc — пауза"
		return
	for id in Input.get_connected_joypads():
		var device := Input.get_joy_name(id)
		if not Handlebar.matches(id):
			var balance := "Левый стик" if Trainer.active else "LB + левый стик"
			_controls.text = "%s  ·  Правый стик — поворот\n%s — наклон     X — прыжок     Menu — пауза" % [device.left(26), balance]
			return
	_controls.text = "Геймпад не найден · Подключите контроллер"


func _layout() -> void:
	var factor := minf(size.y / 720., size.x / 1280.)
	if factor <= 0.:
		return
	ui.scale = Vector2.ONE * factor
	ui.size = size / factor
	header.size = Vector2(ui.size.x, 88)
	_device.position = Vector2(ui.size.x - 463, 140)
	hardware_title.position = _device.position - Vector2(0, 28)
	_cadence_panel.position = _device.position + Vector2(0, 90)
	_bar_panel.position = _device.position + Vector2(0, 180)
	_control_panel.position = _device.position + Vector2(0, 278)
	_views.position = Vector2(ui.size.x - 252, ui.size.y - 91)
	_exit.position = Vector2(ui.size.x - 252, 21)
	_exit.size = Vector2(200, 46)
	_account.position = Vector2(ui.size.x - 460, 21)
	_account.size = Vector2(200, 46)
	view_title.position = _views.position - Vector2(0, 24)
	ui.queue_redraw()
	preview.frame_rider(_angle, size.aspect())


func _change_view(step: int) -> void:
	_view = wrapi(_view + step, 0, VIEWS.size())
	_target = VIEWS[_view]
	_views.queue_redraw()


func _process(delta: float) -> void:
	if not is_equal_approx(_angle, _target):
		_angle = lerpf(_angle, _target, 1. - exp(-7. * delta))
		preview.frame_rider(_angle, size.aspect())
	_sync_status()


func _sync_status() -> void:
	if _bar_status != Handlebar.status:
		_bar_status = Handlebar.status
		_btn_bar.text = "Отключить" if Handlebar.active else "Подключить"
		var bar_color := MINT if _bar_status == "connected" else MUTED
		if _bar_status in ["missing", "lost", "error", "failed", "sensor_error", "center"]:
			bar_color = Color("ffbe88")
		_lbl_bar.add_theme_color_override("font_color", bar_color)
		_bar_panel.queue_redraw()
		_update_controls()
	_lbl_bar.text = Handlebar.description()
	var status := Trainer.description()
	var cadence := Trainer.cadence_description()
	if status == _last_status and cadence == _lbl_cadence.text:
		return
	_btn_cadence.text = "Отключить" if Trainer.cadence_active else "Подключить"
	_lbl_cadence.text = cadence
	var tint := MUTED
	if Trainer.cadence_status == "connected":
		tint = MINT
	elif Trainer.cadence_status in ["missing", "lost", "error", "notify_failed", "failed"]:
		tint = Color("ffbe88")
	_lbl_cadence.add_theme_color_override("font_color", tint)
	_cadence_panel.queue_redraw()
	_last_status = status
	_btn_trainer.text = "Отключить" if Trainer.active else "Подключить"
	_play.disabled = Trainer.active and Trainer.status != "connected"
	_routes.disabled = _play.disabled
	var color := MUTED
	if Trainer.status == "connected":
		color = MINT
	elif Trainer.status in ["missing", "error", "failed", "link_failed", "link_lost", "notify_failed", "notify_timeout"]:
		color = Color("ffbe88")
	_lbl_trainer.text = status.replace("Станок не подключён", "Не подключён").trim_prefix("T110 · ")
	if Trainer.status == "failed":
		_lbl_trainer.text = "Проверьте bridge.exe и порт 5005"
	_lbl_trainer.add_theme_color_override("font_color", color)
	_device.queue_redraw()
	_update_controls()


func _panel(node: Panel, dimensions: Vector2) -> void:
	ui.add_child(node)
	node.size = dimensions
	node.add_theme_stylebox_override("panel", _style(Color("101319f5"), Color("ffffff36"), 0))


func _text(parent: Control, value: String, x: int, y: int, pixels: int, color: Color, heavy := false) -> Label:
	var label := Label.new()
	label.text = value
	label.position = Vector2(x, y)
	if heavy:
		label.add_theme_font_override("font", bold)
	label.add_theme_font_size_override("font_size", pixels)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	return label


func _button(parent: Control, title: String, rect: Rect2, action: Callable, primary := false) -> Button:
	var btn := Button.new()
	btn.text = title
	btn.position = rect.position
	btn.size = rect.size
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.add_theme_font_override("font", bold)
	btn.add_theme_font_size_override("font_size", 25 if primary or title.length() == 1 else 15)
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		btn.add_theme_color_override(state, INK if primary else TEXT)
	var fill := LIME if primary else Color("202631")
	var radius := 0
	for state in ["normal", "hover", "pressed", "disabled"]:
		var c := fill
		if state == "hover": c = fill.lightened(.18)
		if state == "pressed": c = fill.darkened(.15)
		if state == "disabled": c = Color("343c49")
		btn.add_theme_stylebox_override(state, _style(c, c, radius))
	btn.add_theme_stylebox_override("focus", _style(Color.TRANSPARENT, Color("ffffff88"), radius))
	btn.pressed.connect(action)
	parent.add_child(btn)
	return btn


func _art() -> void:
	var h := ui.size.y
	var w := ui.size.x
	# A dark wash keeps text readable while the camera turns.
	for pair in [[0., .98, 350., .93], [350., .93, 560., .62], [560., .62, 785., 0.]]:
		var a := Color(INK, pair[1])
		var b := Color(INK, pair[3])
		ui.draw_polygon(PackedVector2Array([Vector2(pair[0],0), Vector2(pair[2],0), Vector2(pair[2],h), Vector2(pair[0],h)]), PackedColorArray([a,b,b,a]))
	var shadow := Color(INK,.66)
	var clear := Color(INK,0)
	ui.draw_polygon(PackedVector2Array([Vector2(0,h-140),Vector2(w,h-140),Vector2(w,h),Vector2(0,h)]), PackedColorArray([clear,clear,shadow,shadow]))
	ui.draw_line(Vector2(64,145),Vector2(474,145),Color(TEXT,.25),1)
	var low := _profile[0]
	var high := low
	for y in _profile:
		low = minf(low,y)
		high = maxf(high,y)
	var points := PackedVector2Array()
	for i in _profile.size():
		var p := Vector2(66 + 3.9*i, 472 - 63*inverse_lerp(low-.1,high+.1,_profile[i]))
		points.append(p)
	var area := points.duplicate()
	area.append(Vector2(456,485))
	area.append(Vector2(66,485))
	ui.draw_colored_polygon(area, Color(LIME,.14))
	for x in [66,261,456]:
		ui.draw_dashed_line(Vector2(x,405),Vector2(x,485),Color(TEXT,.3),1,4)
	ui.draw_polyline(points,LIME,2,true)
	ui.draw_circle(points[0],5,LIME,true,-1,true)
	ui.draw_circle(points[-1],4,TEXT,true,-1,true)


func _on_cadence_pressed() -> void:
	Trainer.toggle_cadence(_find_bridge_exe())


func _on_bar_pressed() -> void:
	if Handlebar.active:
		Handlebar.set_active(false)
	else:
		_select_mode(RideControls.Mode.ESP32)


func _connect_bar() -> void:
	var started := Trainer._ensure_bridge(_find_bridge_exe())
	Handlebar.set_active(started, not started)


func _draw_bar() -> void:
	var color := MINT if Handlebar.status == "connected" else TEXT
	_bar_panel.draw_circle(Vector2(32,40),20,Color(MINT,.13))
	_bar_panel.draw_polyline(PackedVector2Array([Vector2(19,35),Vector2(25,35),
		Vector2(29,40),Vector2(35,40),Vector2(39,35),Vector2(45,35)]),color,2,true)
	_bar_panel.draw_line(Vector2(32,40),Vector2(32,50),color,2,true)


func _draw_cadence() -> void:
	var color := MINT if Trainer.cadence_status == "connected" else TEXT
	_cadence_panel.draw_circle(Vector2(32,40),20,Color(MINT,.13))
	_cadence_panel.draw_circle(Vector2(32,40),9,color,false,2,true)
	_cadence_panel.draw_line(Vector2(32,40),Vector2(41,29),color,2,true)
	_cadence_panel.draw_line(Vector2(36,29),Vector2(46,29),color,2,true)


func _bluetooth() -> void:
	var color := MINT if Trainer.status == "connected" else TEXT
	_device.draw_circle(Vector2(32,40),20,Color(MINT,.13))
	_device.draw_polyline(PackedVector2Array([Vector2(25,33),Vector2(39,46),Vector2(32,52),Vector2(32,28),Vector2(39,34),Vector2(25,47)]),color,2,true)


func _dots() -> void:
	for i in VIEWS.size():
		_views.draw_circle(Vector2(73+18*i,26),5 if i == _view else 3,LIME if i == _view else MUTED,true,-1,true)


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
	if Trainer.active:
		Trainer.stop()
	else:
		Trainer.start(_find_bridge_exe())


func _open_account() -> void:
	get_tree().change_scene_to_file("res://scenes/account.tscn")


func _quit_game() -> void:
	get_tree().quit()


func _start_ride(routes := false) -> void:
	var ride = load(RIDE_SCENE).instantiate()
	ride.open_map_on_start = routes
	var error := get_tree().change_scene_to_node(ride)
	if error != OK:
		_lbl_hint.text = "Не удалось загрузить трассу. Попробуйте ещё раз."
		push_error("Could not start ride: %s" % error_string(error))


func _style(fill: Color, border: Color, radius: int, padding: int = 0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(radius)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		style.set_content_margin(side, padding)
	return style


func _technical(parent: Control, value: String, x: int, y: int, pixels: int, color: Color) -> Label:
	var n := _text(parent, value, x, y, pixels, color)
	n.add_theme_font_override("font", mono)
	return n

func _toggle_hardware() -> void:
	_hardware_open = not _hardware_open
	_set_hardware_visibility()

func _set_hardware_visibility() -> void:
	for node in [_device, _cadence_panel, _bar_panel, _control_panel, hardware_title]:
		node.visible = _hardware_open
	_hardware_toggle.text = "02 / CLOSE" if _hardware_open else "02 / HARDWARE"
