extends Node

var token := ""
var profile: Dictionary = {}
var base_url := "http://127.0.0.1:5000"

func _ready() -> void:
	var configured := OS.get_environment("GRAVELOOP_API_URL").strip_edges().trim_suffix("/")
	if configured.begins_with("https://") or configured == "http://127.0.0.1:5000":
		base_url = configured

func call_api(path: String, method: int, data: Dictionary = {}) -> Dictionary:
	var http := HTTPRequest.new()
	add_child(http)
	http.timeout = 12.0
	var headers := PackedStringArray(["Content-Type: application/json"])
	if not token.is_empty():
		headers.append("Authorization: Bearer " + token)
	var body := "" if method == HTTPClient.METHOD_GET else JSON.stringify(data)
	var err := http.request(base_url + path, headers, method, body)
	if err != OK:
		http.queue_free()
		return {"ok": false, "error": "Нет связи с сервером"}
	var response: Array = await http.request_completed
	http.queue_free()
	if response[0] != HTTPRequest.RESULT_SUCCESS:
		return {"ok": false, "error": "Нет связи с сервером"}
	var bytes: PackedByteArray = response[3]
	var parsed = JSON.parse_string(bytes.get_string_from_utf8())
	if parsed is Dictionary:
		return parsed
	return {"ok": false, "error": "Ошибка сервера"}

func login(user: String, password: String) -> Dictionary:
	var result := await call_api("/api/game/login", HTTPClient.METHOD_POST, {"login":user,"password":password})
	if result.get("ok",false):
		token = result["token"]
		profile = result["profile"]
	return result

func save_name(value: String) -> Dictionary:
	var result := await call_api("/api/game/profile", HTTPClient.METHOD_PATCH, {"display_name":value})
	if result.get("ok",false):
		profile = result["profile"]
	return result

func logout() -> Dictionary:
	var result := await call_api("/api/game/logout", HTTPClient.METHOD_POST)
	if result.get("ok",false):
		token = ""
		profile = {}
	return result
