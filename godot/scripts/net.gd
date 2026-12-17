extends Node

## Сетевой слой игры: «хост» и «клиент» поверх встроенного ENet.
## Одиночный режим — это Mode.OFFLINE (по умолчанию).
##
## Топология: клиент-сервер. Каждый игрок управляет своим байком, а позиции
## раздаются всем остальным через сервер (релей в game.gd). Токен велосипеда
## (Magene T110) остаётся локальным для каждого игрока.

enum Mode { OFFLINE, HOST, CLIENT }

const DEFAULT_PORT := 4355
const MAX_PLAYERS := 8

var mode: int = Mode.OFFLINE
var player_name := "Гонщик"
var port := DEFAULT_PORT
var host_ip := "127.0.0.1"
var last_error := ""

signal mode_changed(new_mode: int)
signal peer_joined(id: int)
signal peer_left(id: int)

var _peer: ENetMultiplayerPeer


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	_autostart_from_args()


# Удобно для запуска: `game -- --host 4355` или `game -- --client 192.168.1.5:4355`.
func _autostart_from_args() -> void:
	var args := OS.get_cmdline_user_args()
	var host_idx := args.find("--host")
	if host_idx >= 0:
		var port := int(args[host_idx + 1]) if host_idx + 1 < args.size() and args[host_idx + 1].is_valid_int() else DEFAULT_PORT
		host(port)
		return
	var client_idx := args.find("--client")
	if client_idx >= 0:
		var addr := "127.0.0.1"
		var port := DEFAULT_PORT
		if client_idx + 1 < args.size():
			var value := args[client_idx + 1]
			if value.contains(":"):
				var parts := value.split(":")
				addr = parts[0]
				port = int(parts[1]) if parts[1].is_valid_int() else DEFAULT_PORT
			else:
				addr = value
		join(addr, port)


func host(p: int = DEFAULT_PORT) -> Error:
	leave()
	_peer = ENetMultiplayerPeer.new()
	var err := _peer.create_server(p, MAX_PLAYERS)
	if err != OK:
		last_error = "Не удалось создать комнату (порт занят?)"
		return err
	multiplayer.multiplayer_peer = _peer
	port = p
	mode = Mode.HOST
	last_error = ""
	mode_changed.emit(mode)
	return OK


func join(ip: String, p: int = DEFAULT_PORT) -> Error:
	leave()
	_peer = ENetMultiplayerPeer.new()
	var err := _peer.create_client(ip, p)
	if err != OK:
		last_error = "Некорректный адрес сервера"
		return err
	multiplayer.multiplayer_peer = _peer
	host_ip = ip
	port = p
	mode = Mode.CLIENT
	last_error = ""
	mode_changed.emit(mode)
	return OK


func leave() -> void:
	if _peer:
		multiplayer.multiplayer_peer = null
		_peer = null
	if mode != Mode.OFFLINE:
		mode = Mode.OFFLINE
		mode_changed.emit(mode)


func is_online() -> bool:
	return mode == Mode.HOST or mode == Mode.CLIENT


func my_id() -> int:
	return multiplayer.get_unique_id()


func connected_peers() -> Array[int]:
	var ids: Array[int] = []
	for id in multiplayer.get_peers():
		ids.append(id)
	return ids


func _on_peer_connected(id: int) -> void:
	peer_joined.emit(id)


func _on_peer_disconnected(id: int) -> void:
	peer_left.emit(id)


func _on_connected() -> void:
	last_error = ""


func _on_connection_failed() -> void:
	last_error = "Не удалось подключиться к хосту"
	leave()


func _on_server_disconnected() -> void:
	last_error = "Хост отключился"
	leave()
