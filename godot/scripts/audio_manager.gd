class_name AudioManager
extends Node

const SOUNDS := {
	"forest": preload("res://audio/forest.ogg"),
	"birds": preload("res://audio/birds.ogg"),
	"water": preload("res://audio/water.ogg"),
	"wind": preload("res://audio/wind.ogg"),
	"jump": preload("res://audio/jump.ogg"),
	"land": preload("res://audio/land.ogg"),
}
var terrain: WorldGenerator
var players: Dictionary[String, AudioStreamPlayer] = {}
var forest_volume := .22
var birds_volume := .07
var water_volume := .31
var jump_volume := .38
var jump_enabled := true
var _in_air := false
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	for key in SOUNDS:
		var player := AudioStreamPlayer.new()
		var stream: AudioStreamOggVorbis = SOUNDS[key]
		stream.loop = key in ["forest", "birds", "water", "wind"]
		player.stream = stream
		player.volume_db = -80.
		add_child(player)
		players[key] = player
		if stream.loop and key != "water":
			player.play(_rng.randf() * stream.get_length())

func set_paused(paused: bool) -> void:
	for player in players.values():
		player.stream_paused = paused

func _fade(key: String, gain: float, weight: float) -> void:
	var player := players[key]
	player.volume_linear = maxf(.0001, lerpf(player.volume_linear, gain, weight))

func _play(key: String, gain: float) -> void:
	var player := players[key]
	player.volume_linear = gain
	player.pitch_scale = _rng.randf_range(.89, 1.12)
	player.play()

func update(delta: float, bike_pos: Vector3, speed: float, airborne: bool, just_jumped: bool) -> void:
	var p := Vector2(bike_pos.x, bike_pos.z)
	var shore := minf(terrain.inland(p), terrain.water_distance(p))
	var blend := 1. - exp(-delta * 3.)
	_fade("forest", forest_volume, blend)
	_fade("birds", birds_volume, blend)
	var water := players["water"]
	if shore >= 18. or water_volume <= 0.:
		if water.playing:
			water.stop()
	else:
		if not water.playing:
			water.volume_db = -80.
			water.play(_rng.randf() * water.stream.get_length())
		_fade("water", water_volume * (1. - smoothstep(3., 18., shore)), blend)
	_fade("wind", .36 * smoothstep(1., 15., speed), blend)
	if jump_enabled:
		if just_jumped or (airborne and not _in_air):
			_play("jump", jump_volume)
		if _in_air and not airborne:
			_play("land", jump_volume)
	_in_air = airborne

func set_forest_volume(v: float) -> void:
	forest_volume = clampf(v, 0., 1.)

func set_water_volume(v: float) -> void:
	water_volume = clampf(v, 0., 1.)

func set_birds_volume(v: float) -> void:
	birds_volume = clampf(v, 0., 1.)

func set_jump_volume(v: float) -> void:
	jump_volume = clampf(v, 0., 1.)

func enable_jump(enabled: bool) -> void:
	jump_enabled = enabled
