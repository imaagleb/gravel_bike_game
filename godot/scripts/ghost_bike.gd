extends Node3D

## «Призрак» удалённого игрока: копия велосипеда + имя над головой.
## Не читает ввод и не участвует в физике — позиция приходит по сети и
## сглаживается интерполяцией.

const Cyclist := preload("res://scripts/cyclist.gd")

var player_id := 1
var player_name := ""

var _model: Cyclist
var _label: Label3D
var _target := Transform3D()
var _t := 1.0


func setup(pid: int, pname: String) -> void:
	player_id = pid
	player_name = pname

	_model = Cyclist.new()
	_model.jersey_number = str(pid)
	add_child(_model)

	_label = Label3D.new()
	_label.text = pname
	_label.font_size = 48
	_label.pixel_size = 0.0022
	_label.outline_size = 8
	_label.outline_modulate = Color(0, 0, 0, 0.85)
	_label.modulate = Color("d3ff52")
	_label.position = Vector3(0, 2.2, 0)
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	add_child(_label)


func apply_state(pos: Vector3, yaw: float, pitch: float, roll: float) -> void:
	# Порядок YXZ как у байка: поворот по вертикали -> наклон вперёд -> крен.
	var basis := Basis(Vector3.UP, yaw)
	basis = basis.rotated(Vector3.RIGHT, pitch)
	basis = basis.rotated(Vector3.FORWARD, roll)
	_target = Transform3D(basis, pos)
	_t = 0.0


func _process(delta: float) -> void:
	_t = minf(_t + delta * 8.0, 1.0)
	global_transform = global_transform.interpolate_with(_target, _t)
	if _model:
		# Лёгкое вращение колёс, чтобы призрак выглядел «живым».
		_model.roll(delta * 1.8)
