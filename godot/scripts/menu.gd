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
var _graphics_panel := Panel.new()
var _audio_panel := Panel.new()
var _graphics_controls: Array[OptionButton] = []


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	add_child(preview)
	var display := SystemFont.new()
	display.multichannel_signed_distance_field = false
	(mono as SystemFont).multichannel_signed_distance_field = false
	display.font_names = PackedStringArray(["Space Grotesk", "Segoe UI", "Arial"])
	bold.base_font = display
	(mono as SystemFont).font_names = PackedStringArray(["IBM Plex Mono", "Consolas", "DejaVu Sans Mono"])
	bold.variation_embolden = .25
	add_child(ui)
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.draw.connect(_art)
	_panel(header, Vector2(1280, 88))
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_theme_stylebox_override("panel", _style(Color("101319d9"), Color("ffffff30"), 0))
	var logo := TextureRect.new()
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(logo)
	logo.texture = preload("res://menu_mark.svg")
	logo.position = Vector2(48, 30)
	logo.size = Vector2(40, 26)
	_text(header, "graveloop.", 100, 25, 28, TEXT, true)
	_button(header, "Графика", Rect2(315, 20, 145, 48), _toggle_graphics)
	_hardware_toggle = _button(header, "Устройства", Rect2(475, 20, 180, 48), _toggle_hardware)
	_button(header, "Звук", Rect2(670, 20, 120, 48), _toggle_audio)
	hardware_title = _text(ui, "Подключение устройств", 0, 0, 16, TEXT)
	view_title = _text(ui, "Камера", 0, 0, 14, TEXT)
	_text(ui, "Выбор карты", 64, 158, 42, TEXT, true)
	_play = _button(ui, "Original Island", Rect2(64, 240, 410, 64), _start_ride, true)
	_routes = _button(ui, "Маршруты · 16", Rect2(64, 314, 410, 48), _start_ride.bind(true))
	_button(ui, "Alpine Coast", Rect2(64, 382, 410, 60), _start_alpine)
	_button(ui, "Frostland", Rect2(64, 462, 410, 60), _start_frostland)
	_button(ui, "Art Lab 001", Rect2(64, 542, 410, 60), _open_map.bind("res://art_lab/art_lab.tscn"))
	_play.name = "Play"
	_exit = _button(ui, "Выйти из игры", Rect2(0, 0, 200, 46), _quit_game)
	_exit.name = "Exit"
	_account = _button(ui, "Аккаунт", Rect2(0, 0, 200, 46), _open_account)
	_account.text = str(Account.profile.get("display_name", "Аккаунт")).left(22)
	_lbl_hint = _text(ui, "", 65, 607, 14, MUTED)
	_controls = _text(ui, "", 65, 645, 14, TEXT)
	_controls.hide()
	_lbl_hint.hide()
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
	_views.hide()
	view_title.hide()
	_set_hardware_visibility()
	_build_graphics()
	_panel(_audio_panel, Vector2(580, 446))
	_text(_audio_panel, "Звук", 24, 24, 30, TEXT, true)
	var sliders := AudioMix.controls()
	_audio_panel.add_child(sliders)
	sliders.position = Vector2(24, 82)
	sliders.size.x = 532
	_button(_audio_panel, "Готово", Rect2(24, 374, 532, 48), _toggle_audio, true)
	_audio_panel.hide()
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
	_graphics_panel.position = (ui.size - _graphics_panel.size) * .5
	_audio_panel.position = (ui.size - _audio_panel.size) * .5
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
	var radius := 6
	for state in ["normal", "hover", "pressed", "disabled"]:
		var c := fill
		if state == "hover": c = fill.lightened(.18)
		if state == "pressed": c = fill.darkened(.15)
		if state == "disabled": c = Color("343c49")
		btn.add_theme_stylebox_override(state, _style(c, c, radius))
	btn.add_theme_stylebox_override("focus", _style(Color.TRANSPARENT, Color("ffffff88"), radius))
	if action != _quit_game:
		btn.pressed.connect(AudioMix.click)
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
	AudioMix.quit_game()


func _start_ride(routes := false) -> void:
	var ride = load(RIDE_SCENE).instantiate()
	ride.open_map_on_start = routes
	var error := get_tree().change_scene_to_node(ride)
	if error != OK:
		_lbl_hint.show()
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
	_audio_panel.hide()
	_graphics_panel.hide()
	_hardware_open = not _hardware_open
	_set_hardware_visibility()

func _set_hardware_visibility() -> void:
	for node in [_device, _cadence_panel, _bar_panel, _control_panel, hardware_title]:
		node.visible = _hardware_open
	_hardware_toggle.text = "Закрыть" if _hardware_open else "Устройства"

func _start_alpine() -> void:
	_open_map("res://visual_benchmark/alpine_coast.tscn")

func _start_frostland() -> void:
	_open_map("res://visual_benchmark/frostland.tscn")


func _open_map(path: String) -> void:
	var error := get_tree().change_scene_to_file(path)
	if error != OK:
		_lbl_hint.show()
		_lbl_hint.text = "Ошибка загрузки карты: " + error_string(error)

func _toggle_audio() -> void:
	_graphics_panel.hide()
	_hardware_open = false
	_set_hardware_visibility()
	_audio_panel.visible = not _audio_panel.visible
	if _audio_panel.visible:
		ui.move_child(_audio_panel, -1)

func _toggle_graphics() -> void:
	_audio_panel.hide()
	_hardware_open = false
	_set_hardware_visibility()
	_graphics_panel.visible = not _graphics_panel.visible
	if _graphics_panel.visible:
		ui.move_child(_graphics_panel, -1)

func _graphics_option(title: String, labels: Array, selected: int, y: int, action: Callable) -> void:
	_text(_graphics_panel,title,24,y+8,17,TEXT)
	var option := OptionButton.new()
	option.position = Vector2(310,y)
	option.size = Vector2(245,40)
	option.add_theme_font_size_override("font_size",17)
	for label in labels:
		option.add_item(label)
	option.select(selected)
	option.item_selected.connect(action)
	_graphics_panel.add_child(option)
	_graphics_controls.append(option)

func _build_graphics() -> void:
	_panel(_graphics_panel,Vector2(580,540))
	_graphics_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_text(_graphics_panel,"Настройки графики",24,28,30,TEXT,true)
	var scales := [.5,.67,.75,.85,1.]
	var nearest := 0
	for i in scales.size():
		if absf(scales[i]-Graphics.scale_3d)<absf(scales[nearest]-Graphics.scale_3d):
			nearest = i
	_graphics_option("Масштаб 3D",["50%","67%","75%","85%","100%"],nearest,76,func(i):
		Graphics.scale_3d=scales[i]
		Graphics.save())
	_graphics_option("Апскейлинг",["Билинейный","FSR 1.0"],Graphics.upscale,124,func(i):
		Graphics.upscale=i
		Graphics.save())
	_graphics_option("Тени",["Выкл.","Средние","Высокие"],Graphics.shadows,172,func(i):
		Graphics.shadows=i
		Graphics.save())
	_graphics_option("Растительность (новый заезд)",["Низкая","Средняя","Высокая"],Graphics.foliage,220,func(i):
		Graphics.foliage=i
		Graphics.save())
	_graphics_option("Дальность прорисовки",["Низкая","Средняя","Высокая"],Graphics.draw_distance,268,func(i):
		Graphics.draw_distance = i
		Graphics.save())
	_graphics_option("VSync",["Выкл.","Вкл."],int(Graphics.vsync),316,func(i):
		Graphics.vsync=bool(i)
		Graphics.save())
	var limits := [30,60,90,120,0]
	_graphics_option("Лимит FPS",["30","60","90","120","Без лимита"],maxi(0,limits.find(Graphics.fps_limit)),364,func(i):
		Graphics.fps_limit=limits[i]
		Graphics.save())
	_graphics_option("Счётчик FPS",["Выкл.","Вкл."],int(Graphics.show_fps),412,func(i):
		Graphics.show_fps=bool(i)
		Graphics.save())
	_button(_graphics_panel,"Готово",Rect2(24,466,532,48),_toggle_graphics,true)
	_graphics_panel.hide()
