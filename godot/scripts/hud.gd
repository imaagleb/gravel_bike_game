extends CanvasLayer

var _label: Label
var _panel := Panel.new()
var _values: Array[Label] = []
var _last_rpm := -2.
const PANEL_SIZE := Vector2(760, 66)
var _trick: Label
var _feedback: Tween
var _meter := Control.new()
var _rider
var _climb := preload("res://scripts/climb_profile.gd").new()


func _ready() -> void:
	_setup_panel()
	add_child(_climb)
	_label = Label.new()
	_label.position = Vector2(20, 94)
	_label.add_theme_font_size_override("font_size", 17)
	_label.add_theme_color_override("font_color", Color(1, 1, 1))
	_label.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_label.add_theme_constant_override("outline_size", 4)
	add_child(_label)
	_trick = _label.duplicate()
	add_child(_trick)
	_trick.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_trick.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_trick.add_theme_color_override("font_color", Color("487fff"))
	_trick.add_theme_font_size_override("font_size", 32)
	_trick.offset_left = -280
	_trick.offset_right = 280
	_trick.offset_top = 88
	add_child(_meter)
	_meter.set_anchors_preset(Control.PRESET_CENTER)
	_meter.offset_left = 100
	_meter.offset_right = 236
	_meter.offset_top = -126
	_meter.offset_bottom = 144
	_meter.z_index = 5
	_meter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_meter.draw.connect(_draw_meter)
	_meter.hide()


func _setup_panel() -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = Color("101319e8")
	box.set_corner_radius_all(20)
	box.set_border_width_all(1)
	box.border_color = Color("344153")
	box.shadow_size = 5
	box.shadow_offset = Vector2(0, 3)
	box.shadow_color = Color("00000035")
	_panel.add_theme_stylebox_override("panel", box)
	_panel.size = PANEL_SIZE
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_panel)
	var titles := ["СКОРОСТЬ", "КАДЕНС", "МОЩНОСТЬ", "УКЛОН", "ПОКРЫТИЕ", "ВЫСОТА"]
	var edges := [0, 138, 282, 406, 512, 632, 760]
	for i in titles.size():
		var x: int = edges[i]
		var width: int = edges[i+1] - x
		if i > 0:
			var line := ColorRect.new()
			line.color = Color("ffffff30")
			line.position = Vector2(x, 14)
			line.size = Vector2(1, 38)
			_panel.add_child(line)
		var caption := _readout(x, 8, width, 12, Color("a4b5cc"))
		caption.text = titles[i]
		_values.append(_readout(x, 24, width, 23 if i < 3 else 20,
			Color("487fff") if i < 3 else Color.WHITE))
	get_viewport().size_changed.connect(_layout_panel)
	_layout_panel()


func _readout(x: int, y: int, width: int, font_size: int, tint: Color) -> Label:
	var label := Label.new()
	label.position = Vector2(x, y)
	label.size = Vector2(width, 34 if y == 24 else 17)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", tint)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(label)
	return label


func _layout_panel() -> void:
	var viewport := get_viewport().get_visible_rect().size
	var margin := clampf(viewport.y * .265, 116., 224.) + 30.
	var factor := clampf((viewport.x - margin * 2.) / PANEL_SIZE.x, .68, 1.)
	_panel.scale = Vector2.ONE * factor
	_panel.position = Vector2(roundf((viewport.x - PANEL_SIZE.x * factor) / 2.), 16.)


func show_trick(title: String) -> void:
	if _feedback:
		_feedback.kill()
	_trick.text = title
	_trick.modulate.a = 1.
	_feedback = create_tween()
	_feedback.tween_interval(1.)
	_feedback.tween_property(_trick, "modulate:a", 0., .4)


func refresh(kmh: float, grad_pct: float, surface_id: int, elevation: float, names: Array, load_status := "") -> void:
	var surface := "?"
	if surface_id >= 0 and surface_id < names.size():
		surface = names[surface_id]

	_values[0].text = "%.1f км/ч" % kmh
	_update_cadence()
	_values[2].text = "%.0f Вт" % Trainer.watts if is_finite(Trainer.watts) else "— Вт"
	_values[3].text = "%+.1f %%" % grad_pct
	_values[4].text = surface
	_values[5].text = "%.1f м" % elevation
	_label.text = load_status.strip_edges()


func _process(_delta: float) -> void:
	# Cadence updates independently of the 5 Hz terrain packets.
	_update_cadence()


func _update_cadence() -> void:
	if Trainer.rpm != _last_rpm:
		_last_rpm = Trainer.rpm
		_values[1].text = "%.0f об/мин" % _last_rpm if _last_rpm >= 0. else "— об/мин"


func update_meter(rider) -> void:
	_rider = rider
	_climb.refresh(rider.route)
	var balancing: bool = rider.balance_side != 0.
	var rotating: bool = rider.airborne and not rider.rotation_text().is_empty()
	_meter.visible = not rider.route.active and (balancing or rotating)
	if _meter.visible:
		_meter.queue_redraw()


func _draw_meter() -> void:
	if not _rider:
		return
	var font := ThemeDB.fallback_font
	var ink := Color("101319",.91)
	var lime := Color("487fff")
	if _rider.airborne:
		var angles: String = _rider.rotation_text()
		if angles.is_empty():
			return
		var width := font.get_string_size(angles,HORIZONTAL_ALIGNMENT_LEFT,-1,18).x
		_meter.draw_rect(Rect2(-112-width/2,-36,width+24,34),ink)
		_meter.draw_string(font,Vector2(-100-width/2,-12),angles,HORIZONTAL_ALIGNMENT_LEFT,-1,18,lime)
		return
	var active: bool = _rider.balance_side != 0.
	if not active:
		return
	var label := "Баланс"
	var pad := RideControls.mode == RideControls.Mode.GAMEPAD
	var hint := ("LB + ↕" if _rider.manual_drive else "Стик ↕") if pad else "W / S"
	if active:
		label = "Переднее" if _rider.balance_side > 0. else "Заднее"
		hint = "%.1f с" % _rider.balance_time
	elif _rider._lock_balance:
		hint = "Стик в центр" if pad else "Отпустите W / S"
	elif _rider.speed < 1.:
		hint = "Разгонитесь"
	var y: float = 109. - _rider.balance_input * 94.
	var dot := Color.WHITE
	_rounded_meter(Rect2(51,3,34,212),ink,16)
	_meter.draw_line(Vector2(54,109),Vector2(82,109),Color.WHITE,1.)
	if active:
		var goal: float = 109. - _rider.balance_target * 94.
		var half: float = _rider.balance_width * 94.
		_meter.draw_rect(Rect2(55,goal-half,26,half*2),lime)
		if absf(y-goal) > half:
			dot = Color("ff835c")
	else:
		for side in [-1,1]:
			_meter.draw_rect(Rect2(55,93+side*58,26,32),Color("4265a8"))
	_meter.draw_circle(Vector2(68,y),10,ink)
	_meter.draw_circle(Vector2(68,y),6,dot)
	_rounded_meter(Rect2(0,218,136,52),ink,12)
	_meter.draw_string(font,Vector2(0,239),label,HORIZONTAL_ALIGNMENT_CENTER,136,16)
	_meter.draw_string(font,Vector2(0,261),hint,HORIZONTAL_ALIGNMENT_CENTER,136,16,lime)

func _rounded_meter(rect: Rect2, tint: Color, radius: int) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = tint
	style.set_corner_radius_all(radius)
	_meter.draw_style_box(style,rect)
