extends Control

# Экран входа в игру. Проверяет учётную запись на сайте (единый аккаунт
# с site/app.py): имя пользователя или почта + пароль. После успешного входа
# открывается главное меню с режимами «Одиночный» / «Онлайн».

const SITE_URL := "http://127.0.0.1:5000"

var http_request: HTTPRequest


func _ready() -> void:
	http_request = HTTPRequest.new()
	add_child(http_request)
	http_request.request_completed.connect(_on_request_completed)
	$VBoxContainer/LoginButton.pressed.connect(_on_login_pressed)
	$VBoxContainer/RegisterButton.pressed.connect(_on_register_pressed)


func _on_login_pressed() -> void:
	var username_or_email: String = $VBoxContainer/UsernameEdit.text.strip_edges()
	var password: String = $VBoxContainer/PasswordEdit.text
	if username_or_email.is_empty() or password.is_empty():
		_show_error("Введите имя пользователя и пароль")
		return
	var btn := $VBoxContainer/LoginButton
	btn.disabled = true
	btn.text = "Входим…"
	$VBoxContainer/ErrorLabel.hide()
	var body: String = JSON.stringify({"username_or_email": username_or_email, "password": password})
	var headers := PackedStringArray(["Content-Type: application/json"])
	var err := http_request.request(SITE_URL + "/api/login", headers, HTTPClient.METHOD_POST, body)
	if err != OK:
		_show_error("Не удалось отправить запрос на сервер")
		btn.disabled = false
		btn.text = "Войти"


func _on_request_completed(result: int, response_code: int, headers: PackedStringArray, body: PackedByteArray) -> void:
	var btn := $VBoxContainer/LoginButton
	btn.disabled = false
	btn.text = "Войти"
	if result != 0 or response_code != 200:
		_show_error("Ошибка сервера (код %d). Сайт запущен?" % response_code)
		return
	var text: String = body.get_string_from_utf8()
	var json: Variant = JSON.parse_string(text)
	if not json or typeof(json) != TYPE_DICTIONARY:
		_show_error("Некорректный ответ сервера")
		return
	if json.has("ok") and json.ok:
		var player: PlayerState = PlayerState
		player.login(json.get("username", ""), json.get("email", ""))
		get_tree().change_scene_to_file("res://scenes/menu.tscn")
	else:
		_show_error(json.get("error", "Ошибка входа"))


func _show_error(message: String) -> void:
	var lbl := $VBoxContainer/ErrorLabel
	lbl.text = message
	lbl.show()


func _on_register_pressed() -> void:
	OS.shell_open(SITE_URL)
