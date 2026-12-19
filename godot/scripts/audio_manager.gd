class_name AudioManager
extends Node

const SOUNDS := {
	"forest": preload("res://audio/forest.ogg"),
	"birds": preload("res://audio/birds.ogg"),
	"water": preload("res://audio/water.ogg"),
	"wind": preload("res://audio/wind.ogg"),
	"jump": preload("res://audio/jump.ogg"),
	"land": preload("res://audio/land.ogg"),
	"gravel": preload("res://audio/gravel.ogg"),
	"pedal": preload("res://audio/pedal.ogg"),
	"asphalt": preload("res://audio/synth/asphalt.res"),
	"grass": preload("res://audio/synth/grass.res"),
	"sand": preload("res://audio/synth/sand.res"),
	"snow": preload("res://audio/synth/snow.res"),
	"hub": preload("res://audio/synth/hub.res"),
	"chain": preload("res://audio/synth/chain.res"),
	"brake": preload("res://audio/synth/brake.res"),
	"rain": preload("res://audio/synth/rain.res"),
	"night": preload("res://audio/synth/night.res"),
	"leaves": preload("res://audio/synth/leaves.res"),
}
const TYRES := ["asphalt", "gravel", "grass", "sand", "snow"]
const TYRE_GAINS := [.29, .55, .40, .37, .34]
const SNOW := 4
var terrain: WorldGenerator
var players: Dictionary[String, AudioStreamPlayer] = {}
var water := AudioStreamPlayer3D.new()
var forest_volume := .22
var birds_volume := .07
var water_volume := .31
var jump_volume := .38
var jump_enabled := true
var bike_volume := .65
var wind_volume := .36
var _in_air := false
var _last_vertical_speed := 0.
var _paused := false
var _rng := RandomNumberGenerator.new()
var _sample_time := 0.
var _last_probe := Vector2.INF
var _shore := 500.
var _shore_point := Vector3.ZERO
var _canopy := 0.
var _meadow := 0.
var _surface := 0
var _time := 0.
var _ocean := false
var _heading := Vector2.ZERO
var _pause_fade := 0.
var _pause_gains := {}
var _music := AudioStreamPlayer.new()
var _music_fade := 0.

func _ready() -> void:
	set_process(false)
	_music.stream = preload("res://audio/pause_music.res")
	_music.bus = "UI"
	_music.volume_db = -80.
	add_child(_music)
	for key: String in SOUNDS:
		var looped := key not in ["jump", "land"]
		var stream: AudioStream = SOUNDS[key]
		if stream is AudioStreamOggVorbis:
			stream = stream.duplicate()
			stream.loop = looped
		if key == "water":
			water.stream = stream
			water.bus = "Environment"
			# Distance uses the shoreline field, independent of chase-camera zoom.
			water.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
			water.volume_db = -80.
			add_child(water)
			water.play(_rng.randf() * stream.get_length())
			continue
		var player := AudioStreamPlayer.new()
		player.stream = stream
		player.bus = "Bicycle"
		if key in ["forest", "birds", "night", "leaves"]:
			player.bus = "Environment"
		elif key in ["wind", "rain"]:
			player.bus = "Weather"
		player.volume_db = -80.
		add_child(player)
		players[key] = player
		if looped:
			player.play(_rng.randf() * stream.get_length())
		else:
			player.max_polyphony = 3

func set_paused(paused: bool) -> void:
	if _paused == paused:
		return
	_paused = paused
	if paused:
		if _music.stream_paused:
			_music.stream_paused = false
		elif not _music.playing:
			_music.play()
	_pause_gains.clear()
	for player in get_children():
		if player == _music:
			continue
		if paused:
			_pause_gains[player] = player.volume_linear
		else:
			player.stream_paused = false
	_pause_fade = 1.
	set_process(true)

func stop_playback() -> void:
	_paused = true
	set_process(false)
	for player in get_children():
		player.stop()

func _process(delta: float) -> void:
	var target := 1. if _paused else 0.
	_music_fade = move_toward(_music_fade, target, delta / (1.2 if _paused else .45))
	_music.volume_linear = maxf(.0001, .32 * smoothstep(0., 1., _music_fade))
	if not _paused and _music_fade == 0.:
		_music.stream_paused = true
	_pause_fade = maxf(0., _pause_fade - delta / .10)
	for player in _pause_gains:
		player.volume_linear = maxf(.0001, _pause_gains[player] * _pause_fade)
		if _pause_fade == 0.:
			player.stream_paused = true
	if _pause_fade == 0.:
		_pause_gains.clear()
	if _pause_fade == 0. and _music_fade == target:
		set_process(false)

func _fade(key: String, gain: float, weight: float, pitch := 1.) -> void:
	var player := players[key]
	player.volume_linear = maxf(.0001, lerpf(player.volume_linear, gain, weight))
	player.pitch_scale = lerpf(player.pitch_scale, pitch, weight)

func _play(key: String, gain: float) -> void:
	var player := players[key]
	player.volume_linear = maxf(.0001, gain)
	player.pitch_scale = _rng.randf_range(.89, 1.12)
	player.play()

func _distance(p: Vector2) -> float:
	return minf(terrain.inland(p), terrain.water_distance(p))

func _probe(delta: float, pos: Vector3) -> void:
	var p := Vector2(pos.x, pos.z)
	_sample_time -= delta
	if _sample_time > 0. and p.distance_squared_to(_last_probe) < 4.:
		return
	_sample_time = .12
	_last_probe = p
	_canopy = terrain.canopy_at(p)
	_meadow = (1. - terrain.sand_weight(p)) * (1. - terrain.mountain_weight(p))
	var coast := terrain.inland(p)
	var inland_water := terrain.water_distance(p)
	_ocean = coast < inland_water
	_shore = minf(coast, inland_water)
	if _shore > 55.:
		return
	# Negative gradient points towards the nearest lake, river or sea.
	var normal := Vector2(_distance(p - Vector2.RIGHT) - _distance(p + Vector2.RIGHT),
		_distance(p - Vector2.DOWN) - _distance(p + Vector2.DOWN)).normalized()
	var edge := p + normal * maxf(2., _shore)
	_shore_point = Vector3(edge.x, terrain.SEA_LEVEL if _ocean else pos.y - 1., edge.y)

func update(delta: float, bike_pos: Vector3, speed: float, airborne: bool, just_jumped: bool,
		cadence: float = -1., vertical_speed: float = 0., brake := 0., weather: Node = null,
		forward := Vector3.ZERO) -> void:
	if _paused or not is_instance_valid(terrain):
		return
	_heading = Vector2(forward.x, forward.z)
	_surface = terrain.surface_at(bike_pos.x, bike_pos.z)
	_probe(delta, bike_pos)
	_mix(delta, speed, airborne, just_jumped, cadence, vertical_speed, brake, weather, false)

func update_mountain(delta: float, bike: Node3D, offset: float, brake: float, weather: Node, winter: bool) -> void:
	if _paused:
		return
	var forward: Vector3 = bike.forward_dir()
	_heading = Vector2(forward.x, forward.z)
	_surface = SNOW if winter else (WorldGenerator.SURFACE_GRAVEL if absf(offset) <= 3. else WorldGenerator.SURFACE_GRASS)
	_canopy = 1. - smoothstep(-8., 20., offset)
	_meadow = 0. if winter else 1.
	_ocean = not winter
	_shore = 500. if winter else maxf(0., 27. - offset)
	_shore_point = Vector3(bike.global_position.x + _shore, 0., bike.global_position.z)
	_mix(delta, bike.speed, bike.airborne, false, bike.cadence, bike.velocity.y, brake, weather, winter)

func _mix(delta: float, speed: float, airborne: bool, just_jumped: bool, cadence: float,
		vertical_speed: float, brake: float, weather: Node, winter: bool) -> void:
	_time += delta
	var hour: float = weather.hour if weather else 12.
	var wet: float = weather.wet if weather and not winter else 0.
	var breeze: float = weather.wind_strength if weather else .35
	var day := smoothstep(-.14, .20, sin((hour - 6.) * TAU / 24.))
	var gust := .87 + .09 * sin(_time * 1.37) + .04 * sin(_time * 3.17)
	var wind := clampf(breeze * gust / 1.8, 0., 1.)
	var blend := 1. - exp(-delta * 3.)
	var foliage := .65 * _canopy + .35 * _meadow
	_fade("forest", forest_volume * _canopy * (.3 + .7 * day) * (1. - .6 * wet), blend)
	_fade("birds", birds_volume * _canopy * day * (1. - .95 * wet) * (.25 if winter else 1.), blend)
	_fade("night", .055 * (1. - day) * foliage * (1. - wet), blend, .96 + .05 * gust)
	_fade("leaves", .24 * foliage * (.12 + wind) * (.24 if winter else 1.), blend, .78 + .45 * wind)
	_fade("rain", .42 * wet * (.75 + .25 * gust), blend, .83 + .28 * wet)
	var airspeed := speed
	if weather and not _heading.is_zero_approx():
		var airflow := Vector2.from_angle(weather.wind_angle) * wind * 5.
		airspeed = (_heading * speed - airflow).length()
	var rush := smoothstep(.5, 17., airspeed)
	_fade("wind", wind_volume * (.38 * wind + .91 * rush), blend, .75 + .4 * rush + .14 * wind)
	var swell := .84 + .1 * sin(_time * 1.15) + .06 * sin(_time * 1.83)
	var reach := 32. + 20. * wind if _ocean else 25.
	var waves := (.58 + .56 * wind + .3 * wet) * swell if _ocean else .5 + .24 * wind + .16 * wet
	var gain := water_volume * waves * (1. - smoothstep(2., reach, _shore))
	if _shore <= 55.:
		if water.global_position.distance_squared_to(_shore_point) > 3600.:
			water.global_position = _shore_point
		else:
			water.global_position = water.global_position.lerp(_shore_point, 1. - exp(-delta * 10.))
	water.volume_linear = maxf(.0001, lerpf(water.volume_linear, gain, blend))
	water.pitch_scale = lerpf(water.pitch_scale, .84 + .28 * wind + .08 * wet, blend)
	_update_bike(delta, speed, airborne, cadence, brake)
	if jump_enabled:
		if just_jumped or (airborne and not _in_air):
			_play("jump", jump_volume)
		if _in_air and not airborne:
			var impact := smoothstep(1., 9., absf(_last_vertical_speed))
			_play("land", jump_volume * lerpf(.35, 1., impact) * (1. if _surface <= 1 else .73))
	_in_air = airborne
	_last_vertical_speed = vertical_speed

func _update_bike(delta: float, speed: float, airborne: bool, cadence: float, brake: float) -> void:
	var blend := 1. - exp(-delta * 10.)
	var rolling := bike_volume * smoothstep(.12, 2., speed) * (.23 + .77 * smoothstep(1., 12., speed))
	var contact := 0. if airborne else rolling
	var pitch := lerpf(.64, 1.44, smoothstep(0., 17., speed))
	for i in TYRES.size():
		_fade(TYRES[i], contact * TYRE_GAINS[i] if _surface == i else 0., blend, pitch)
	var rpm := cadence if cadence >= 0. else minf(105., speed * 12.)
	var drive := smoothstep(1., 14., rpm)
	var effort := bike_volume * drive * (.26 + .74 * smoothstep(4., 95., rpm))
	var ratio := clampf(rpm / 75., .32, 1.85)
	_fade("pedal", .24 * effort, blend, ratio)
	_fade("chain", .27 * effort, blend, ratio)
	var wheel_rps := speed / (TAU * preload("res://scripts/bike.gd").WHEEL_RADIUS)
	_fade("hub", .32 * rolling * (1. - drive), blend, clampf(wheel_rps / 4., .18, 2.15))
	_fade("brake", .55 * contact * clampf(brake, 0., 1.), 1. - exp(-delta * 16.), .83 + .33 * pitch)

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

func set_bike_volume(value: float) -> void:
	bike_volume = clampf(value, 0., 1.)

func set_wind_volume(value: float) -> void:
	wind_volume = clampf(value, 0., 1.)
