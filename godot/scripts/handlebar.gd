extends Node

var active := false
var status := "idle"
var angle := 0.
var _axis := 0.


func set_active(enabled: bool, failed := false) -> void:
	active = enabled
	status = "searching" if enabled else ("failed" if failed else "idle")
	_axis = 0.
	angle = 0.


func receive(reply: Dictionary) -> void:
	if not active:
		return
	status = reply.get("bar_status", "failed")
	if status == "idle":
		status = "searching"
	if status == "connected" and reply.get("angle") != null:
		angle = float(reply.angle)
		_axis = clampf(float(reply.get("steer", 0.)), -1., 1.)
	else:
		_axis = 0.


func steering() -> float:
	return _axis if active and status == "connected" else 0.


func description() -> String:
	match status:
		"searching": return "Поиск ESP32 по Bluetooth…"
		"connecting": return "Найден · Подключение…"
		"subscribing": return "Ожидание угла…"
		"missing": return "Не найден · Повторяю поиск"
		"lost": return "Связь потеряна · Повтор…"
		"error": return "Ошибка Bluetooth · Повтор…"
		"failed": return "Мост недоступен"
		"center": return "Выставьте центр кнопкой BOOT"
		"sensor_error": return "Проверьте MPU6050"
		"connected":
			if is_zero_approx(_axis):
				return "Подключён · Центр 0°"
			return "Подключён · %s %.1f°" % ["Влево" if _axis < 0 else "Вправо", absf(angle)]
	return "Не подключён"


static func matches(id: int) -> bool:
	var device := Input.get_joy_name(id)
	if device.containsn("Cycle Bike Controller"):
		return true
	# Windows reports the TinyUSB interface name instead of the product.
	var info := Input.get_joy_info(id)
	return device.containsn("TinyUSB HID") and int(info.get("vendor_id", 0)) == 0x303a and int(info.get("product_id", 0)) == 0x1001
