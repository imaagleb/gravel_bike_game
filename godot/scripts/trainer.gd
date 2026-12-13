extends Node

const SETTINGS := "user://trainer.cfg"
const MIN_FACTOR := 1.0
const MAX_FACTOR := 3.0
const DEFAULT_FACTOR := 1.5
var speed_factor := DEFAULT_FACTOR

var active := false
var status := "idle"
var _udp := PacketPeerUDP.new()
var _session := ""
var _pid := -1
var _next_poll := 0
var _last_reply := 0
var control := ""
var sent_grade := 0.0
var rpm := -1.0
var _kmh := -1.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	load_factor()


func load_factor(path := SETTINGS) -> void:
	var config := ConfigFile.new()
	if config.load(path) == OK:
		var value = config.get_value("ride", "speed_factor", DEFAULT_FACTOR)
		if (value is float or value is int) and is_finite(value):
			speed_factor = clampf(snappedf(value, .1), MIN_FACTOR, MAX_FACTOR)


func save_factor(path := SETTINGS) -> Error:
	var config := ConfigFile.new()
	config.set_value("ride", "speed_factor", speed_factor)
	return config.save(path)


func start(path: String) -> void:
	if path.is_empty() or _udp.set_dest_address("127.0.0.1", 5005) != OK:
		status = "failed"
		return
	_session = str(Time.get_ticks_usec())
	_pid = OS.create_process(path, ["--game", _session])
	active = _pid > 0
	status = "searching" if active else "failed"
	_last_reply = Time.get_ticks_msec()


func stop() -> void:
	if active:
		_udp.put_packet(("STOP" + _session).to_utf8_buffer())
	_udp.close()
	active = false
	status = "idle"
	rpm = -1.0
	_kmh = -1.0


func _exit_tree() -> void:
	stop()


func _process(_delta: float) -> void:
	if not active:
		return
	var now := Time.get_ticks_msec()
	if now >= _next_poll:
		_next_poll = now + 200
		_udp.put_packet(("T110?" + _session).to_utf8_buffer())
	while _udp.get_available_packet_count() > 0:
		var packet := _udp.get_packet()
		if _udp.get_packet_ip() != "127.0.0.1" or _udp.get_packet_port() != 5005:
			continue
		var reply = JSON.parse_string(packet.get_string_from_utf8())
		if reply is Dictionary and reply.get("status") is String:
			_last_reply = now
			status = reply.status
			control = reply.get("control", "")
			sent_grade = float(reply.get("grade", 0.0))
			rpm = float(reply.rpm) if reply.get("rpm") != null else -1.0
			_kmh = float(reply.kmh) if reply.get("kmh") != null else -1.0
	if now - _last_reply > 1500:
		rpm = -1.0
		_kmh = -1.0
		if status == "connected":
			status = "reconnecting"
		if not OS.is_process_running(_pid) or now - _last_reply > 15000:
			stop()
			status = "failed"


func measured_kmh() -> float:
	return maxf(0.0, _kmh)


func speed_mps() -> float:
	return measured_kmh() * speed_factor / 3.6


func pedal_rpm() -> float:
	# When cadence is absent, estimate from the unscaled wheel speed.
	return rpm if rpm >= 0. else minf(105., measured_kmh() / 3.6 * 12.)


func description() -> String:
	match status:
		"searching": return "Поиск T110 по Bluetooth…"
		"connecting": return "Станок найден · Связь…"
		"subscribing": return "Запрос данных FTMS…"
		"notify_failed": return "Ошибка подписки FTMS"
		"notify_timeout": return "FTMS не ответил за 12 с"
		"link_lost": return "Потеряна связь Bluetooth"
		"link_failed": return "Нет связи · Повтор…"
		"connected":
			return "T110 · %.1f км/ч" % _kmh if _kmh >= 0 else "T110 подключён · Крутите педали"
		"missing": return "T110 не найден · Повторяю поиск"
		"reconnecting": return "Связь потеряна · Повторяю поиск"
		"error": return "Проверьте Bluetooth · Повторяю поиск"
		"failed": return "Мост недоступен · Проверьте bridge.exe и порт 5005"
	return "Станок не подключён"


func resistance_status() -> String:
	if status != "connected":
		return description()
	match control:
		"confirmed": return "Уклон принят  %+.1f %%" % sent_grade
		"unconfirmed": return "Отправлено  %+.1f %% · Нет подтверждения" % sent_grade
		"denied": return "Нет управления · Закройте другие велоприложения"
		"rejected": return "Станок отклонил команду уклона"
		"unavailable": return "Управление нагрузкой недоступно"
	return "Запрос управления…"
