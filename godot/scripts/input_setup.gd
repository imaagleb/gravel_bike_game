extends Node

# Создаёт Input-экшены при самом старте игры (autoload), чтобы меню-превью и
# другие сцены могли читать геймпад/клавиатуру ещё до загрузки игровой сцены.
# Раньше экшены создавались только в game.gd:_setup_input_map().

func _ready() -> void:
	if InputMap.has_action("steer_left"):
		return
	for action in ["steer_left", "steer_right", "tilt_forward", "tilt_back", "jump"]:
		InputMap.add_action(action, 0.2)
	# Руль ESP32 / левый стик геймпада (ось 0) и правый стик (ось 2).
	_joy("steer_left", JOY_AXIS_LEFT_X, -1.0)
	_joy("steer_right", JOY_AXIS_LEFT_X, 1.0)
	_joy("steer_left", JOY_AXIS_RIGHT_X, -1.0)
	_joy("steer_right", JOY_AXIS_RIGHT_X, 1.0)
	# Наклон вперёд/назад — правый стик (ось 3).
	_joy("tilt_forward", JOY_AXIS_RIGHT_Y, -1.0)
	_joy("tilt_back", JOY_AXIS_RIGHT_Y, 1.0)
	# Прыжок — кнопка A / BOOT (кнопка 0).
	_btn("jump", JOY_BUTTON_A)
	# Клавиатура.
	_key("steer_left", KEY_A)
	_key("steer_right", KEY_D)
	_key("tilt_forward", KEY_W)
	_key("tilt_back", KEY_S)
	_key("tilt_back", KEY_D)
	_key("jump", KEY_SPACE)


func _joy(action: String, axis: int, value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.axis = axis
	event.axis_value = value
	InputMap.action_add_event(action, event)


func _btn(action: String, button: int) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = button
	InputMap.action_add_event(action, event)


func _key(action: String, keycode: int) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = keycode
	InputMap.action_add_event(action, event)
