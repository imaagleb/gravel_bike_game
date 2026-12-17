extends Node

# Состояние вошедшего игрока (единый аккаунт с сайтом cycle_app).
# Хранится в автолоаде, поэтому доступно из любой сцены после входа.

var player_name: String = ""
var player_email: String = ""
var is_logged_in: bool = false


func login(name: String, email: String) -> void:
	player_name = name
	player_email = email
	is_logged_in = true


func logout() -> void:
	player_name = ""
	player_email = ""
	is_logged_in = false
