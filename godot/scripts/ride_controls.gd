extends Node

enum Mode { KEYBOARD, GAMEPAD, ESP32 }
const LABELS := ["Клавиатура", "Геймпад", "ESP32"]
const SETTINGS := "user://controls.cfg"
var mode := Mode.KEYBOARD


func _ready() -> void:
	var config := ConfigFile.new()
	if config.load(SETTINGS) == OK:
		var saved = config.get_value("ride", "mode", Mode.KEYBOARD)
		if saved is int and saved in Mode.values():
			mode = saved


func select_mode(value: int) -> void:
	if value not in Mode.values():
		return
	mode = value
	var config := ConfigFile.new()
	config.set_value("ride", "mode", mode)
	if config.save(SETTINGS) != OK:
		push_warning("Не удалось сохранить выбор управления")


func steering() -> float:
	if mode == Mode.ESP32:
		return Handlebar.steering()
	return Input.get_axis("steer_left", "steer_right")
