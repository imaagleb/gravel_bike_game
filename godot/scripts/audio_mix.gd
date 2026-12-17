extends Node

var config_path := "user://audio.cfg"
const LABELS := {
	"Master": "Общая громкость",
	"Bicycle": "Велосипед",
	"Environment": "Окружение",
	"Weather": "Погода и ветер",
	"UI": "Интерфейс",
}
var _levels := {}
var _current := {}
var _save_delay := 0.
var _click := AudioStreamPlayer.new()

func _ready() -> void:
	for bus: String in LABELS:
		var index := AudioServer.get_bus_index(bus)
		if index < 0:
			index = AudioServer.bus_count
			AudioServer.add_bus()
			AudioServer.set_bus_name(index, bus)
			AudioServer.set_bus_send(index, "Master")
	_load_settings()
	var limiter := AudioEffectHardLimiter.new()
	limiter.ceiling_db = -1.
	AudioServer.add_bus_effect(0, limiter)
	_click.bus = "UI"
	_click.stream = preload("res://audio/synth/click.res")
	_click.volume_db = -13.
	_click.max_polyphony = 3
	add_child(_click)
	set_process(false)

func click() -> void:
	_click.play()

func quit_game() -> void:
	# Let the audio server release stopped voices before tearing down the tree.
	_click.stop()
	await get_tree().create_timer(.2, true, false, true).timeout
	get_tree().quit()

func _load_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.load(config_path)
	for bus: String in LABELS:
		var value := clampf(float(cfg.get_value("volume", bus, 1.)), 0., 1.)
		_levels[bus] = value
		_current[bus] = value
		_apply(AudioServer.get_bus_index(bus), value)

func _apply(index: int, value: float) -> void:
	AudioServer.set_bus_volume_db(index, linear_to_db(maxf(.00001, value * value)))
	AudioServer.set_bus_mute(index, value == 0.)

func _process(delta: float) -> void:
	var moving := false
	for bus: String in LABELS:
		if _current[bus] == _levels[bus]:
			continue
		var value := move_toward(float(_current[bus]), float(_levels[bus]), delta * 6.)
		_current[bus] = value
		_apply(AudioServer.get_bus_index(bus), value)
		moving = true
	if _save_delay > 0.:
		_save_delay -= delta
		if _save_delay <= 0.:
			_save()
	elif not moving:
		set_process(false)

func _save() -> void:
	var cfg := ConfigFile.new()
	for bus in LABELS:
		cfg.set_value("volume", bus, _levels[bus])
	if cfg.save(config_path) != OK:
		push_warning("Could not save audio settings")

func _exit_tree() -> void:
	if _save_delay > 0.:
		_save()

func controls() -> VBoxContainer:
	var box := VBoxContainer.new()
	box.name = "Звук"
	box.add_theme_constant_override("separation", 10)
	for bus: String in LABELS:
		var row := HBoxContainer.new()
		row.custom_minimum_size.y = 46.
		var title := Label.new()
		title.text = LABELS[bus]
		title.custom_minimum_size.x = 178.
		row.add_child(title)
		var slider := HSlider.new()
		slider.name = bus
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		slider.value = roundf(_levels[bus] * 100.)
		slider.step = 1.
		row.add_child(slider)
		var readout := Label.new()
		readout.custom_minimum_size.x = 62.
		readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		readout.text = "%d %%" % slider.value
		row.add_child(readout)
		slider.value_changed.connect(func(value: float):
			readout.text = "%d %%" % value
			_levels[bus] = value * .01
			_save_delay = .35
			set_process(true))
		slider.drag_ended.connect(func(changed: bool):
			if changed:
				click())
		box.add_child(row)
	return box
