extends Control

var panel: VBoxContainer
var status: Label
var login_field: LineEdit
var password: LineEdit
var rider: LineEdit
var busy := false

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var bg := ColorRect.new()
	bg.color = Color("101319")
	add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel = VBoxContainer.new()
	panel.custom_minimum_size = Vector2(400,0)
	panel.add_theme_constant_override("separation",14)
	center.add_child(panel)
	render()

func label(value: String, pixels: int = 16) -> Label:
	var n := Label.new()
	n.text = value
	n.add_theme_font_size_override("font_size",pixels)
	n.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	panel.add_child(n)
	return n

func field(hint: String) -> LineEdit:
	var n := LineEdit.new()
	n.placeholder_text = hint
	n.custom_minimum_size.y = 48
	panel.add_child(n)
	return n

func button(value: String, action: Callable) -> void:
	var n := Button.new()
	n.text = value
	n.custom_minimum_size.y = 48
	var style := StyleBoxFlat.new()
	style.bg_color = Color("202631")
	n.add_theme_stylebox_override("normal",style)
	var hover := style.duplicate() as StyleBoxFlat
	hover.bg_color = Color("487fff")
	n.add_theme_stylebox_override("hover",hover)
	n.pressed.connect(action)
	panel.add_child(n)

func render() -> void:
	for child in panel.get_children():
		panel.remove_child(child)
		child.queue_free()
	label("graveloop.",40).add_theme_color_override("font_color",Color("487fff"))
	label("01 / RIDER ACCOUNT",18)
	if Account.token.is_empty():
		login_field = field("Имя пользователя или почта")
		password = field("Пароль")
		password.secret = true
		button("Войти", sign_in)
		button("Регистрация на сайте",func(): OS.shell_open(Account.base_url))
	else:
		label("@" + str(Account.profile.get("username","")))
		rider = field("Имя велосипедиста")
		rider.text = str(Account.profile.get("display_name",""))
		button("Сохранить профиль",save_profile)
		button("Выйти из аккаунта",sign_out)
	status = label("")
	button("Назад в меню",back)

func back() -> void:
	if not busy:
		get_tree().change_scene_to_file("res://scenes/menu.tscn")

func sign_in() -> void:
	if busy:
		return
	busy = true
	status.text = "Подключение..."
	var result := await Account.login(login_field.text,password.text)
	password.clear()
	busy = false
	if result.get("ok",false):
		render()
	else:
		status.text = str(result.get("error","Ошибка"))

func save_profile() -> void:
	if busy:
		return
	busy = true
	var result := await Account.save_name(rider.text)
	busy = false
	status.text = "Профиль сохранён" if result.get("ok",false) else str(result.get("error","Ошибка"))

func sign_out() -> void:
	if busy:
		return
	busy = true
	var result := await Account.logout()
	busy = false
	if result.get("ok",false):
		render()
	else:
		status.text = str(result.get("error","Ошибка"))
