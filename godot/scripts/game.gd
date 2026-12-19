extends Node3D

# Build the world, select trainer or manual speed and send road data over UDP.

const BikeScript := preload("res://scripts/bike.gd")
const TerrainScript := preload("res://scripts/terrain.gd")
const Birds := preload("res://scripts/birds.gd")
var _birds: Birds
const RideMap := preload("res://scripts/ride_map.gd")
const HudScript := preload("res://scripts/hud.gd")

const UDP_HOST := "127.0.0.1"
const UDP_PORT := 5005
const SEND_INTERVAL := 0.2       # 5 Hz -> gentle on the trainer's BLE link

const MAX_SPEED := 18.0          # m/s
const ACCELERATION := 4.2        # m/s² at full stick deflection
const BRAKING := 8.5

const SURFACE_NAMES := ["Асфальт", "Гравий", "Трава", "Песок"]
const CAMERA_CLEARANCE := 0.8    # keep the camera this far above the terrain (m)

# Procedural blue sky: gradient + drifting noise clouds + a sun. Godot does not
# draw a sun disc for a DirectionalLight3D by itself, so we render it here from
# the LIGHT0_* built-ins (it follows the scene's sun automatically).
const SKY_SHADER := """
shader_type sky;

uniform sampler2D cloud_noise : repeat_enable, filter_linear_mipmap;
uniform vec3 top_color : source_color = vec3(0.06, 0.48, 0.83);
uniform vec3 horizon_color : source_color = vec3(.58, .77, .87);
uniform vec3 cloud_color : source_color = vec3(1.0, 1.0, 1.0);
uniform vec3 cloud_shadow_color : source_color = vec3(0.66, 0.72, 0.83);
uniform float cloud_scale : hint_range(0.05, 1.0) = 0.35;
uniform float cloud_speed : hint_range(0.0, 0.05) = 0.0025;
uniform float cloud_coverage : hint_range(0.0, 1.0) = 0.46;
uniform float cloud_softness : hint_range(0.01, 1.0) = 0.25;
uniform float sun_disc_size : hint_range(0.0, 0.1) = 0.02;
uniform float night_amount = 0.0;
uniform float sun_glow : hint_range(0.0, 2.0) = 0.8;

void sky() {
	// Sky gradient: bright near the horizon, deep blue at the zenith.
	float up = clamp(EYEDIR.y, -1.0, 1.0);
	float t = pow(clamp(up, 0.0, 1.0), 0.5);
	vec3 base = mix(horizon_color, top_color, t);

	// Project the view direction onto a cloud plane and scroll slowly.
	// textureLod keeps the noise crisp (no automatic mip blur).
	vec2 uv = EYEDIR.xz / max(up, 0.12);
	vec2 wind = vec2(1.0, 0.38) * TIME * cloud_speed;
	uv = uv * cloud_scale + wind;

	// Layered noise -> puffy cloud shapes.
	float n = textureLod(cloud_noise, uv * 0.5, 0.0).r * 0.55
		+ textureLod(cloud_noise, uv + wind * 0.14, 0.0).r * 0.30
		+ textureLod(cloud_noise, uv * 2.1 + wind * 0.55, 0.0).r * 0.15;

	float detail = textureLod(cloud_noise, uv * 4.3, 0.0).r;
	n += (detail - .5) * .075;
	float clouds = smoothstep(cloud_coverage, cloud_coverage + .085, n);
	clouds *= smoothstep(.13, .32, up);   // only fade right at the horizon
	vec3 cloud_col = mix(cloud_shadow_color, cloud_color,
		clamp((n - cloud_coverage) / cloud_softness, 0.0, 1.0));
	float edge_light = max(0.0, n - textureLod(cloud_noise, uv * .5 + LIGHT0_DIRECTION.xz * .045, 0.0).r);
	cloud_col += LIGHT0_COLOR * edge_light * .22;

	// Sun: bright disc + glow, driven by the scene's DirectionalLight3D.
	vec3 sun_dir = LIGHT0_DIRECTION;                        // points toward the sun
	float d = max(dot(EYEDIR, sun_dir), 0.0);
	float disc = smoothstep(cos(sun_disc_size), cos(sun_disc_size * 0.25), d);
	float glow = pow(d, 32.0) * sun_glow + pow(d, 256.0) * 0.6;
	float sun_on = LIGHT0_ENABLED ? 1.0 : 0.0;
	vec3 sun_tint = LIGHT0_COLOR * LIGHT0_ENERGY * sun_on;
	float occl = mix(1.0, 0.30, clouds);                    // clouds dim the sun

	vec3 cell = floor(EYEDIR * 420.0);
	float star = step(.9985, fract(sin(dot(cell, vec3(12.9898, 78.233, 37.719))) * 43758.5453));
	base += vec3(star * night_amount * smoothstep(.05, .25, up) * .65);
	COLOR = mix(base, cloud_col, clouds) + (disc + glow) * sun_tint * occl;
}
"""

# Untyped on purpose: these are script instances exposing custom methods,
# so dynamic access keeps the static analyser quiet.
var terrain
var bike
var cam: Camera3D
var hud
var audio: AudioManager
var _trainer_ride := false
var udp := PacketPeerUDP.new()
var _send_timer := 0.0
var _just_jumped := false

# --- Orbit camera state ----------------------------------------------------
const VIEWS := ["Сзади", "Вблизи", "От руля", "Сбоку", "Сверху"]
const DISTANCES := [6.3, 3.65, 0., 4.7, 11.]
const PITCHES := [.35, .48, 0., .35, 1.18]
const COCKPIT := 2
var _view := 0
var _camera_heading := 0.
var _resume: Button
var _cam_yaw := 0.0        # horizontal angle around the bike
var _cam_pitch := 0.35     # vertical angle (positive = looking from above)

# --- Pause state -----------------------------------------------------------
var _paused := false
var _pause_menu: CanvasLayer
var _pause_buttons: Control
var _pause_settings: Control
var _map_panel: Control
var _profile_pending := false
var _map_button: Button
var _map: RideMap
var _mini: RideMap
var open_map_on_start := false
var _route_button: Button
var _navigate_button: Button
var _beacons: Array[Node3D] = []
var _blocked_start := -1
var _courses: GridContainer
var _levels: HBoxContainer
var _level_buttons: Array[Button] = []
var _course_buttons: Array[Button] = []
var _pause_title: Label
var _finish_pending := false


func _ready() -> void:
	_setup_input_map()
	_setup_world()

	audio = AudioManager.new()
	add_child(audio)

	terrain = TerrainScript.new()
	audio.terrain = terrain
	add_child(terrain)
	var stats := preload("res://scripts/stream_stats.gd").new()
	stats.world = terrain
	add_child(stats)

	bike = BikeScript.new()
	bike.position = terrain.visual_pilot_spawn() if not open_map_on_start else Vector3(0, terrain.height_at(0.0, 0.0) + 2.0, 0.0)
	# Передаём байку функцию высоты рельефа (страховка от проваливания)
	bike.ground_height = terrain.riding_height
	bike.route = terrain.coast
	bike.ramp_launch = terrain.jump_speed
	bike.shore_limit = terrain.limit_to_shore
	add_child(bike)
	bike.jumped.connect(func(): _just_jumped = true)
	terrain.update_chunks(bike.global_position)

	terrain.coast.prepare_starts()
	for index in terrain.coast.starts.size():
		var beacon := preload("res://scripts/route_beacon.gd").new()
		beacon.setup(terrain, index)
		beacon.visible = false
		add_child(beacon)
		_beacons.append(beacon)
	_birds = Birds.new()
	add_child(_birds)
	_birds.advance(0., bike.global_position, bike.forward_dir(), terrain)
	_setup_camera()

	hud = HudScript.new()
	_map = RideMap.new()
	_mini = RideMap.new()
	add_child(hud)
	bike.trick_landed.connect(hud.show_trick)
	hud.add_child(_mini)
	_mini.setup(terrain, bike, false)

	_setup_pause_menu()
	_select_view(0)

	_setup_udp()
	_trainer_ride = Trainer.active
	bike.manual_drive = not _trainer_ride
	bike.speed = 0.
	if _trainer_ride:
		bike.speed = Trainer.speed_mps()
		bike.cadence = Trainer.pedal_rpm()
	if open_map_on_start:
		_toggle_pause()
		_show_map(true)


func _process(delta: float) -> void:
	if _paused:
		if _profile_pending and _map_panel.visible and not terrain.coast.active:
			_update_profile()
		return
	_update_udp(delta)
	_check_reset()
	terrain.update_chunks(bike.global_position)
	_birds.advance(delta, bike.global_position, bike.forward_dir(), terrain)
	var alpine_view := smoothstep(850.,1230.,bike.global_position.x)
	_weather.advance(delta, bike.global_position, lerpf(102.,245.,alpine_view))
	_weather.aim(bike.forward_dir())
	_update_street_lights(delta)
	hud.update_meter(bike)
	var brake := Input.get_action_strength("brake")
	if not _trainer_ride and (terrain.coast.active or not Input.is_action_pressed("balance_mode")):
		brake = maxf(0., -Input.get_axis("brake", "accelerate") - Input.get_axis("stick_back", "stick_forward"))
	var rpm: float = bike.cadence
	# Explicit zero power is useful when FTMS supplies speed without cadence.
	if _trainer_ride and not Trainer.cadence_active and Trainer.rpm < 0. and Trainer.watts == 0.:
		rpm = 0.
	audio.update(delta, bike.global_position, bike.speed, bike.airborne, _just_jumped,
		rpm, bike.velocity.y, brake, _weather, bike.forward_dir())
	_just_jumped = false


func _physics_process(delta: float) -> void:
	# The camera follows in the physics tick so it stays in lock-step with the
	# bike's motion (also updated in _physics_process). Combined with physics
	# interpolation, the renderer smooths both between ticks, so the camera no
	# longer trembles when the bike is viewed from the side.
	if _paused:
		return
	if _finish_pending and not terrain.coast.active:
		_finish_pending = false
		_toggle_pause()
		_pause_title.text = "Финиш · %s · %d мин · %.2f км" % [terrain.coast.title, terrain.coast.duration / 60., terrain.coast.distance / 1000.]
		_pause_title.add_theme_font_size_override("font_size", 25)
		_resume.text = "Свободный заезд"
		return
	_update_speed(delta)
	if not terrain.coast.active:
		_check_starts()
	if Trainer.cadence_active:
		bike.cadence = Trainer.pedal_rpm()
	_update_camera(delta)


# --- Input (created at runtime so the project loads without editor setup) ----
func _setup_input_map() -> void:
	# InputMap survives scene changes, so remove bindings from the previous ride.
	for action in ["steer_left", "steer_right", "stick_forward", "stick_back",
			"balance_mode", "accelerate", "brake", "lean_forward", "lean_back", "jump"]:
		_ensure_action(action)
		InputMap.action_erase_events(action)
	_add_joy_button("ui_accept", JOY_BUTTON_A)
	_add_joy_button("ui_cancel", JOY_BUTTON_B)
	_add_joy_button("ui_up", JOY_BUTTON_DPAD_UP)
	_add_joy_button("ui_down", JOY_BUTTON_DPAD_DOWN)
	_add_joy_button("ui_left", JOY_BUTTON_DPAD_LEFT)
	_add_joy_button("ui_right", JOY_BUTTON_DPAD_RIGHT)
	if RideControls.mode == RideControls.Mode.GAMEPAD:
		_add_joy_motion("steer_left", JOY_AXIS_RIGHT_X, -1.0)
		_add_joy_motion("steer_right", JOY_AXIS_RIGHT_X, 1.0)
		_add_joy_motion("stick_forward", JOY_AXIS_LEFT_Y, -1.0)
		_add_joy_motion("stick_back", JOY_AXIS_LEFT_Y, 1.0)
		_add_joy_button("balance_mode", JOY_BUTTON_LEFT_SHOULDER)
		_add_joy_button("jump", JOY_BUTTON_X)
		_add_joy_button("brake", JOY_BUTTON_B)
	else:
		if RideControls.mode == RideControls.Mode.KEYBOARD:
			_add_key("steer_left", KEY_A)
			_add_key("steer_right", KEY_D)
		_add_key("accelerate", KEY_UP)
		_add_key("brake", KEY_DOWN)
		_add_key("lean_forward", KEY_W)
		_add_key("lean_back", KEY_S)
		_add_key("jump", KEY_SPACE)
	_add_joy_motion("map_left", JOY_AXIS_LEFT_X, -1.)
	_add_joy_motion("map_right", JOY_AXIS_LEFT_X, 1.)
	_add_joy_motion("map_up", JOY_AXIS_LEFT_Y, -1.)
	_add_joy_motion("map_down", JOY_AXIS_LEFT_Y, 1.)
	_add_joy_button("next_camera", JOY_BUTTON_Y)
	_add_joy_button("pause_ride", JOY_BUTTON_START)
	_add_key("moto_whip", KEY_Z)
	_add_key("x_up", KEY_V)
	_add_key("no_hand", KEY_N)
	_add_key("can_can", KEY_J)
	_add_key("no_foot", KEY_K)
	_add_key("crankflip", KEY_L)
	_add_joy_button("no_foot", JOY_BUTTON_DPAD_DOWN)
	_add_joy_button("can_can", JOY_BUTTON_LEFT_STICK)
	_add_joy_button("crankflip", JOY_BUTTON_BACK)
	_add_joy_button("no_hand", JOY_BUTTON_DPAD_UP)
	_add_joy_button("moto_whip", JOY_BUTTON_DPAD_LEFT)
	_add_joy_button("x_up", JOY_BUTTON_DPAD_RIGHT)
	_add_key("next_camera", KEY_C)
	_add_key("pause_ride", KEY_ESCAPE)
	_add_key("previous_course", KEY_Q)
	_add_key("route_waypoint", KEY_F)
	_add_joy_button("route_waypoint", JOY_BUTTON_RIGHT_STICK)
	_add_key("next_course", KEY_E)
	_add_joy_button("previous_course", JOY_BUTTON_LEFT_SHOULDER)
	_add_joy_button("next_course", JOY_BUTTON_RIGHT_SHOULDER)
	for i in VIEWS.size():
		_add_key("camera_%d" % i, KEY_1 + i)


func _ensure_action(name: String) -> void:
	if not InputMap.has_action(name):
		InputMap.add_action(name, 0.2)


func _add_joy_motion(name: String, axis: int, value: float, device := -1) -> void:
	_ensure_action(name)
	var e := InputEventJoypadMotion.new()
	e.device = device
	e.axis = axis
	e.axis_value = value
	if not InputMap.action_has_event(name, e):
		InputMap.action_add_event(name, e)


func _add_joy_button(name: String, button: int, device := -1) -> void:
	_ensure_action(name)
	var e := InputEventJoypadButton.new()
	e.device = device
	e.button_index = button
	if not InputMap.action_has_event(name, e):
		InputMap.action_add_event(name, e)


func _add_key(name: String, keycode: int) -> void:
	_ensure_action(name)
	var e := InputEventKey.new()
	e.physical_keycode = keycode
	if not InputMap.action_has_event(name, e):
		InputMap.action_add_event(name, e)


# --- World ------------------------------------------------------------------
var _ride_env: Environment
var _weather: Node

func _setup_world() -> void:
	var env := Environment.new()
	_ride_env = env
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky.sky_material = _make_cloud_sky()
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("e0e9f2")
	env.ambient_light_energy = .48
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = Color(.58, .77, .87)
	env.fog_depth_begin = 150.0
	env.fog_depth_end = 470.0
	env.fog_depth_curve = 1.0
	# Keep the haze on the distant terrain but off the sky dome: with the default
	# 1.0 the sky background is painted solid fog colour and the sun + clouds
	# vanish. 0.0 leaves the procedural sky fully visible.
	env.fog_sky_affect = 0.0

	var we := WorldEnvironment.new()
	we.environment = env
	we.add_to_group("graphics_environment")
	Graphics.configure_environment(env)
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-45), deg_to_rad(-40), 0)
	sun.add_to_group("graphics_sun")
	Graphics.configure_sun(sun)
	sun.light_angular_distance = .65
	sun.light_energy = 1.65
	sun.light_color = Color(1.0, 0.97, 0.90)
	add_child(sun)
	_weather = preload("res://scripts/dynamic_weather.gd").new()
	add_child(_weather)
	_weather.setup(env, sun, sky.sky_material)


# Builds a procedural sky material: blue gradient + drifting noise clouds + sun.
func _make_cloud_sky() -> ShaderMaterial:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.010
	noise.fractal_octaves = 2
	noise.fractal_gain = 0.5

	var tex := NoiseTexture2D.new()
	tex.noise = noise
	tex.width = 512
	tex.height = 512
	tex.seamless = true
	tex.generate_mipmaps = true

	var shader := Shader.new()
	shader.code = SKY_SHADER

	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("cloud_noise", tex)
	return mat


func _setup_camera() -> void:
	cam = Camera3D.new()
	add_child(cam)
	cam.current = true
	# Обзор с зажатой правой кнопкой мыши.
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if _paused and is_instance_valid(_pause_settings) and _pause_settings.visible:
		if event.is_action_pressed("pause_ride") or event.is_action_pressed("ui_cancel"):
			_show_pause_settings(false)
		return
	if _paused and _map_panel.visible:
		if event.is_action_pressed("pause_ride") or event.is_action_pressed("ui_cancel"):
			_show_map(false)
		elif event.is_action_pressed("ui_accept"):
			_toggle_route()
		elif not terrain.coast.active and event.is_action_pressed("route_waypoint"):
			_navigate_to_start()
		elif not terrain.coast.active and event.is_action_pressed("previous_course"):
			_step_course(-1)
		elif not terrain.coast.active and event.is_action_pressed("next_course"):
			_step_course(1)
		elif event is InputEventJoypadButton and event.pressed:
			match event.button_index:
				JOY_BUTTON_LEFT_SHOULDER: _map.change_zoom(-1)
				JOY_BUTTON_RIGHT_SHOULDER: _map.change_zoom(1)
				JOY_BUTTON_X: _map.focus_player()
				JOY_BUTTON_Y: _map.overview()
		return
	if event.is_action_pressed("pause_ride"):
		_toggle_pause()
		return
	if _paused:
		return
	if event.is_action_pressed("next_camera"):
		_select_view((_view + 1) % VIEWS.size())
	elif event is InputEventKey and event.pressed and not event.echo:
		for i in VIEWS.size():
			if event.is_action_pressed("camera_%d" % i):
				_select_view(i)
	elif event is InputEventMouseMotion and _view != COCKPIT and event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
		# X (горизонталь) инвертирована по запросу; Y (вертикаль) — как есть.
		_cam_yaw -= event.relative.x * 0.004
		_cam_pitch += event.relative.y * 0.004
		_cam_pitch = clampf(_cam_pitch, -0.2, 1.3)


func _setup_udp() -> void:
	var err := udp.connect_to_host(UDP_HOST, UDP_PORT)
	if err != OK:
		push_warning("UDP connect_to_host failed: %d" % err)


# --- Pause menu -------------------------------------------------------------
func _setup_pause_menu() -> void:
	_pause_menu = CanvasLayer.new()
	_pause_menu.layer = 10
	_pause_menu.visible = false
	add_child(_pause_menu)

	var dim := ColorRect.new()
	dim.color = Color(0.04, 0.05, 0.08, 0.36)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_pause_menu.add_child(dim)

	var panel := PanelContainer.new()
	_pause_buttons = panel
	panel.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	panel.offset_right = 400
	panel.add_theme_stylebox_override("panel", _pause_style(Color(0.063,0.075,0.098,0.94),Color("#344153"),0))
	_pause_menu.add_child(panel)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 12)
	scroll.add_child(box)
	var brand := Label.new()
	brand.text = "graveloop."
	brand.add_theme_font_size_override("font_size", 32)
	brand.add_theme_color_override("font_color",Color("#487fff"))
	box.add_child(brand)
	var eyebrow := Label.new()
	eyebrow.text = "01 / RIDE SESSION"
	eyebrow.add_theme_color_override("font_color",Color("#a4b5cc"))
	box.add_child(eyebrow)
	var title := Label.new()
	_pause_title = title
	title.text = "Пауза"
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.add_theme_font_size_override("font_size", 42)
	box.add_child(title)
	_resume = _pause_button("01   Продолжить")
	_resume.pressed.connect(_toggle_pause)
	box.add_child(_resume)
	_map_button = _pause_button("02   Карта и маршруты")
	_map_button.pressed.connect(_show_map.bind(true))
	box.add_child(_map_button)
	var settings := _pause_button("03   Настройки")
	settings.pressed.connect(_show_pause_settings.bind(true))
	box.add_child(settings)
	var to_menu := _pause_button("04   В главное меню")
	to_menu.pressed.connect(_quit_to_menu)
	box.add_child(to_menu)
	var quit_btn := _pause_button("05   Выйти из игры", false)
	quit_btn.pressed.connect(_quit_game)
	box.add_child(quit_btn)
	_setup_pause_settings()
	_setup_map()

func _pause_style(bg: Color, edge: Color, radius: int = 4) -> StyleBoxFlat:
	var st := StyleBoxFlat.new()
	st.bg_color = bg
	st.border_color = edge
	st.set_border_width_all(1)
	st.set_corner_radius_all(radius)
	st.content_margin_left = 20
	st.content_margin_right = 20
	st.content_margin_top = 12
	st.content_margin_bottom = 12
	return st

func _show_pause_settings(open: bool) -> void:
	_pause_settings.visible = open
	_pause_buttons.visible = not open
	if not open:
		_resume.grab_focus()

func _pause_option(box: VBoxContainer, title: String, labels: Array, selected: int, action: Callable) -> void:
	var row := HBoxContainer.new()
	box.add_child(row)
	var label := Label.new()
	label.text = title
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	var option := OptionButton.new()
	option.custom_minimum_size = Vector2(150,38)
	for item in labels:
		option.add_item(item)
	option.select(selected)
	option.item_selected.connect(action)
	row.add_child(option)

func _setup_pause_settings() -> void:
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pause_menu.add_child(center)
	_pause_settings = center
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(550,0)
	panel.add_theme_stylebox_override("panel",_pause_style(Color("#101319"),Color("#487fff")))
	center.add_child(panel)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation",10)
	scroll.add_child(box)
	var title := Label.new()
	title.text = "03 / SETTINGS"
	title.add_theme_font_size_override("font_size",28)
	title.add_theme_color_override("font_color",Color("#487fff"))
	box.add_child(title)
	var tabs := TabContainer.new()
	tabs.custom_minimum_size.y = 380
	box.add_child(tabs)
	var graphics := VBoxContainer.new()
	graphics.name = "Графика"
	tabs.add_child(graphics)
	var scales := [.5,.67,.75,.85,1.]
	var nearest := 0
	for i in scales.size():
		if absf(scales[i]-Graphics.scale_3d)<absf(scales[nearest]-Graphics.scale_3d):
			nearest = i
	_pause_option(graphics,"Масштаб 3D",["50%","67%","75%","85%","100%"],nearest,func(i):
		Graphics.scale_3d = scales[i]
		Graphics.save())
	_pause_option(graphics,"Апскейлинг",["Билинейный","FSR"],Graphics.upscale,func(i):
		Graphics.upscale = i
		Graphics.save())
	_pause_option(graphics,"Тени",["Выкл.","Средние","Высокие"],Graphics.shadows,func(i):
		Graphics.shadows = i
		Graphics.save())
	_pause_option(graphics,"Растительность (новый заезд)",["Низкая","Средняя","Высокая"],Graphics.foliage,func(i):
		Graphics.foliage = i
		Graphics.save())
	_pause_option(graphics,"Дальность прорисовки",["Низкая","Средняя","Высокая"],Graphics.draw_distance,func(i):
		Graphics.draw_distance = i
		Graphics.save())
	_pause_option(graphics,"VSync",["Выкл.","Вкл."],int(Graphics.vsync),func(i):
		Graphics.vsync = bool(i)
		Graphics.save())
	var limits := [30,60,90,120,0]
	_pause_option(graphics,"Лимит FPS",["30","60","90","120","Без лимита"],maxi(0,limits.find(Graphics.fps_limit)),func(i):
		Graphics.fps_limit = limits[i]
		Graphics.save())
	_pause_option(graphics,"Счётчик FPS",["Выкл.","Вкл."],int(Graphics.show_fps),func(i):
		Graphics.show_fps = bool(i)
		Graphics.save())
	var ride := VBoxContainer.new()
	ride.name = "Тренажёр"
	tabs.add_child(ride)
	_add_speed_setting(ride)
	tabs.add_child(AudioMix.controls())
	var back := _pause_button("Назад")
	back.pressed.connect(_show_pause_settings.bind(false))
	box.add_child(back)
	var fit := func():
		var size := get_viewport().get_visible_rect().size
		panel.custom_minimum_size = Vector2(minf(550.,size.x-32.),minf(530.,size.y-24.))
	get_viewport().size_changed.connect(fit)
	fit.call()
	center.hide()


func _add_speed_setting(box: VBoxContainer) -> void:
	var group := VBoxContainer.new()
	box.add_child(group)
	var heading := Label.new()
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	heading.add_theme_color_override("font_color", Color("487fff"))
	heading.add_theme_font_size_override("font_size", 18)
	group.add_child(heading)
	var slider := HSlider.new()
	slider.name = "TrainerSpeed"
	slider.min_value = Trainer.MIN_FACTOR
	slider.max_value = Trainer.MAX_FACTOR
	slider.step = .1
	slider.value = Trainer.speed_factor
	slider.custom_minimum_size.y = 28
	slider.tick_count = 5
	slider.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	group.add_child(slider)
	var example := Label.new()
	example.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	example.add_theme_font_size_override("font_size", 15)
	group.add_child(example)
	var update_label := func(factor: float) -> void:
		heading.text = "Скорость от T110   ×%.1f" % factor
		example.text = "20 км/ч на станке  →  %.0f км/ч в игре" % (20. * factor)
	update_label.call(slider.value)
	slider.value_changed.connect(func(value: float) -> void:
		Trainer.speed_factor = value
		update_label.call(value)
		if Trainer.save_factor() != OK:
			example.text = "Настройка действует до выхода из игры"
	)


func _setup_map() -> void:
	_map_panel = ColorRect.new()
	_map_panel.color = Color("09232c")
	_pause_menu.add_child(_map_panel)
	_map_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_map_panel.hide()
	var layout := VBoxContainer.new()
	_map_panel.add_child(layout)
	layout.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 12)
	layout.add_theme_constant_override("separation", 8)
	var toolbar := HBoxContainer.new()
	layout.add_child(toolbar)
	var title := Label.new()
	title.text = "Остров  ·  4 км"
	title.add_theme_font_size_override("font_size", 20)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	toolbar.add_child(title)
	_map_action(toolbar, "Весь остров", _map.overview)
	_map_action(toolbar, "К себе", _map.focus_player)
	_map_action(toolbar, "−", _map.change_zoom.bind(-1))
	_map_action(toolbar, "+", _map.change_zoom.bind(1))
	_map_action(toolbar, "Назад", _show_map.bind(false))
	_levels = HBoxContainer.new()
	layout.add_child(_levels)
	var level_group := ButtonGroup.new()
	for i in terrain.coast.GROUPS.size():
		var tab := Button.new()
		tab.text = "%s  ·  %d" % [terrain.coast.LEVELS[i], terrain.coast.GROUPS[i].size()]
		tab.toggle_mode = true
		tab.button_group = level_group
		tab.focus_mode = Control.FOCUS_NONE
		tab.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab.custom_minimum_size.y = 36
		var tint: Color = terrain.coast.COLORS[i]
		for state in ["pressed", "hover_pressed"]:
			tab.add_theme_color_override("font_" + state + "_color", tint)
			var style := StyleBoxFlat.new()
			style.bg_color = Color(tint, .13)
			style.set_corner_radius_all(7)
			style.border_width_bottom = 2
			style.border_color = tint
			tab.add_theme_stylebox_override(state, style)
		tab.pressed.connect(_select_course.bind(terrain.coast.GROUPS[i][0]))
		_level_buttons.append(tab)
		_levels.add_child(tab)
	_courses = GridContainer.new()
	layout.add_child(_courses)
	_courses.add_theme_constant_override("h_separation", 6)
	var group := ButtonGroup.new()
	for i in terrain.coast.COURSES.size():
		var course: Array = terrain.coast.COURSES[i]
		var choice := Button.new()
		choice.text = "%s\n%d мин" % [course[0], course[1]]
		choice.toggle_mode = true
		choice.button_group = group
		choice.focus_mode = Control.FOCUS_NONE
		choice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		choice.custom_minimum_size.y = 56
		choice.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		choice.add_theme_font_size_override("font_size", 15)
		var selected := StyleBoxFlat.new()
		selected.bg_color = Color("d3ff52")
		selected.set_corner_radius_all(8)
		for state in ["pressed", "hover_pressed"]:
			choice.add_theme_stylebox_override(state, selected)
			choice.add_theme_color_override("font_" + state + "_color", Color("09232c"))
		choice.pressed.connect(_select_course.bind(i))
		_courses.add_child(choice)
		_course_buttons.append(choice)
	layout.resized.connect(_fit_course_columns)
	var frame := AspectRatioContainer.new()
	frame.ratio = 1.48
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(frame)
	frame.add_child(_map)
	_map.setup(terrain, bike, true)
	_map.start_picked.connect(_select_course)
	_map.trace = _mini.trace
	var actions := HBoxContainer.new()
	layout.add_child(actions)
	_route_button = Button.new()
	_route_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_route_button.clip_text = true
	_route_button.focus_mode = Control.FOCUS_NONE
	_route_button.custom_minimum_size.y = 42
	_route_button.add_theme_color_override("font_color", Color("d3ff52"))
	_route_button.pressed.connect(_toggle_route)
	actions.add_child(_route_button)
	_navigate_button = Button.new()
	_navigate_button.focus_mode = Control.FOCUS_NONE
	_navigate_button.custom_minimum_size.x = 190
	_navigate_button.pressed.connect(_navigate_to_start)
	actions.add_child(_navigate_button)
	var legend := RichTextLabel.new()
	legend.bbcode_enabled = true
	legend.fit_content = true
	legend.scroll_active = false
	legend.text = "[center][color=#d3ff52]▲ Вы[/color]    [color=#55e4cb]● Лёгкие[/color]    [color=#ffca74]● Средние[/color]    [color=#ff9078]● Сложные[/color]    ·    Въезд в круг запускает заезд[/center]"
	layout.add_child(legend)
	var help := Label.new()
	help.text = "Q / E или LB / RB — маршрут    ·    F / R3 — метка старта    ·    Колесо — масштаб    ·    B / Esc — назад"
	help.add_theme_font_size_override("font_size", 13)
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	layout.add_child(help)


func _map_action(toolbar: Control, title: String, action: Callable) -> void:
	var btn := Button.new()
	btn.text = title
	btn.custom_minimum_size = Vector2(44, 38)
	btn.focus_mode = Control.FOCUS_NONE
	btn.pressed.connect(action)
	toolbar.add_child(btn)


func _fit_course_columns() -> void:
	var course = terrain.coast
	var count: int = course.GROUPS[course.level()].size()
	_courses.columns = count if _courses.get_parent().size.x >= 160 * count else 3


func _step_course(step: int) -> void:
	var course = terrain.coast
	var order: Array = []
	for group in course.GROUPS:
		order.append_array(group)
	_select_course(order[wrapi(order.find(course.selected) + step, 0, order.size())])


func _select_course(index: int) -> void:
	var course = terrain.coast
	if course.active:
		return
	course.select(wrapi(index, 0, course.COURSES.size()))
	var level: int = course.level()
	_navigate_button.text = "Убрать метку" if course.waypoint == course.selected else "Ехать к старту"
	_level_buttons[level].button_pressed = true
	for i in _course_buttons.size():
		_course_buttons[i].visible = i in course.GROUPS[level]
	_fit_course_columns()
	_course_buttons[course.selected].button_pressed = true
	_profile_pending = true
	_route_button.text = "▶ Старт · %d мин · Круг %.2f км · Расчёт профиля… · A / Enter" % [
		course.duration / 60., course.length / 1000.]
	_map.overview()
	if course.tracks.has(course.selected):
		_map.center = course.tracks[course.selected].center
		_map.zoom = 2
	elif course.selected != 0:
		_map.zoom = 1


func _update_profile() -> void:
	var course = terrain.coast
	var stats: Vector2 = course.profile()
	if stats.is_finite():
		_profile_pending = false
		_route_button.text = "▶ Старт · %d мин · Круг %.2f км · Набор %.0f м · Уклон до %.1f %% · A / Enter" % [
			course.duration / 60., course.length / 1000., stats.x, stats.y]


func _show_map(open: bool) -> void:
	_pause_buttons.visible = not open
	_map_panel.visible = open
	if open:
		_courses.visible = not terrain.coast.active
		_navigate_button.visible = not terrain.coast.active
		_levels.visible = not terrain.coast.active
		if terrain.coast.active:
			_route_button.text = "Завершить маршрут · " + terrain.coast.progress_text()
			_map.focus_player()
		else:
			_select_course(terrain.coast.selected)
	else:
		_map_button.grab_focus()


func _navigate_to_start() -> void:
	var course = terrain.coast
	course.waypoint = -1 if course.waypoint == course.selected else course.selected
	_mini.queue_redraw()
	_show_map(false)
	_toggle_pause()


func _check_starts() -> void:
	var course = terrain.coast
	var here := Vector2(bike.global_position.x, bike.global_position.z)
	for i in _beacons.size():
		var dist := here.distance_to(course.starts[i])
		if dist > 8. and _blocked_start == i:
			_blocked_start = -1
		var enabled: bool = _blocked_start != i and (course.waypoint < 0 or course.waypoint == i)
		_beacons[i].visible = enabled and dist < 95.
		if enabled and dist <= course.START_RADIUS and not bike.airborne and bike.speed > .05:
			course.select(i)
			_begin_route(true)
			return


func _begin_route(rolling: bool) -> void:
	var course = terrain.coast
	if rolling:
		var f: Vector3 = bike.forward_dir()
		var p := Vector2(bike.global_position.x, bike.global_position.z)
		course.start(Vector2(f.x, f.z), p - course.points[0])
	else:
		course.start()
	_finish_pending = true
	_blocked_start = course.selected
	for beacon in _beacons:
		beacon.visible = false
	_mini.trace.clear()
	bike.reset_balance()
	bike.at_shore = false
	bike.airborne = false
	bike.velocity = Vector3.ZERO
	if not rolling:
		bike.speed = 0.
	bike.rotation = Vector3.ZERO
	bike.follow_route(0., rolling)
	bike.reset_physics_interpolation()
	terrain.update_chunks(bike.global_position)
	_select_view(_view)
	_mini.queue_redraw()
	if rolling:
		hud.show_trick("Старт · " + course.title)


func _toggle_route() -> void:
	if terrain.coast.active:
		terrain.coast.active = false
		_finish_pending = false
	else:
		_begin_route(false)
	_mini.queue_redraw()
	_show_map(false)
	_toggle_pause()


func _pause_button(text: String, sound := true) -> Button:
	var b := Button.new()
	if sound:
		b.pressed.connect(AudioMix.click)
	b.text = text
	b.custom_minimum_size = Vector2(0, 48)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_stylebox_override("normal",_pause_style(Color("#202631"),Color("#344153")))
	b.add_theme_stylebox_override("hover",_pause_style(Color("#284d91"),Color("#487fff")))
	b.add_theme_stylebox_override("pressed",_pause_style(Color("#487fff"),Color("#487fff")))
	b.add_theme_stylebox_override("focus",_pause_style(Color.TRANSPARENT,Color("#487fff")))
	b.add_theme_font_size_override("font_size", 22)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	return b


func _toggle_pause() -> void:
	_paused = not _paused
	audio.set_paused(_paused)
	_pause_menu.visible = _paused
	hud.visible = not _paused
	bike.set_physics_process(not _paused)
	if _paused:
		_resume.grab_focus()
		_clear_grade()
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	else:
		_pause_title.text = "Пауза"
		_pause_title.add_theme_font_size_override("font_size", 30 if get_viewport().get_visible_rect().size.y < 460. else 52)
		_resume.text = "01   Продолжить"
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _quit_to_menu() -> void:
	_paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().change_scene_to_file("res://scenes/menu.tscn")


func _quit_game() -> void:
	audio.stop_playback()
	AudioMix.quit_game()


# --- Per-frame logic --------------------------------------------------------
static func _coast_deceleration(speed: float, crr: float, grade: float) -> float:
	return .12 + 9.81 * crr + .005 * speed * speed + clampf(9.81 * grade, -3., 3.)


func _update_speed(delta: float) -> void:
	var front_only: bool = bike.on_front_wheel()
	var trainer_drive := _trainer_ride and not front_only
	if trainer_drive:
		bike.cadence = Trainer.pedal_rpm()
		if Trainer.status != "connected" or not Trainer.has_speed():
			bike.speed = 0.
			return
		if Trainer.speed_mps() >= bike.speed:
			bike.speed = Trainer.speed_mps()
			return
	if bike.airborne:
		return
	var drive := Input.get_axis("brake", "accelerate")
	if not _trainer_ride and (terrain.coast.active or not Input.is_action_pressed("balance_mode")):
		drive += Input.get_axis("stick_back", "stick_forward")
	drive = clampf(drive, -1., 0. if front_only else 1.)
	if not trainer_drive:
		bike.cadence = 0.
	if bike.speed <= 0. and drive <= 0.:
		return
	var fwd: Vector3 = bike.forward_dir()
	var x: float = bike.global_position.x
	var z: float = bike.global_position.z
	var grad: float = terrain.gradient_along(x, z, fwd.x, fwd.z)
	var sid: int = terrain.surface_at(x, z)
	var crr: float = terrain.rolling_resistance(sid)
	var deceleration := _coast_deceleration(bike.speed, crr, grad)
	if trainer_drive:
		# The flywheel may spin down much faster than a bike on the road.
		# Brake can shed the extra virtual speed down to the trainer speed.
		var loss := maxf(.04, deceleration) + BRAKING * Input.get_action_strength("brake")
		bike.speed = maxf(Trainer.speed_mps(), bike.speed - loss * delta)
		return

	# Stick travel sets the desired speed. Below that speed apply pedal force;
	# releasing the stick allows freewheeling, pulling back adds braking.
	var target := MAX_SPEED * maxf(drive, 0.)
	var effort := clampf((target - bike.speed) * 1.6, 0., ACCELERATION)
	var acceleration := effort + BRAKING * minf(drive, 0.) - deceleration
	if front_only:
		acceleration = minf(acceleration, 0.)
	bike.speed = clampf(bike.speed + acceleration * delta, 0., MAX_SPEED)
	if drive > 0. and bike.speed > 0.:
		bike.cadence = minf(105., bike.speed * 12.)


func _select_view(index: int) -> void:
	_view = index
	_cam_yaw = PI * .5 if index == 3 else 0.
	_cam_pitch = PITCHES[index]
	cam.fov = 85. if index == COCKPIT else 64.
	cam.near = .035 if index == COCKPIT else .05
	bike._model.set_cockpit(index == COCKPIT)
	_update_camera(1.)
	cam.reset_physics_interpolation()


func _update_camera(delta: float) -> void:
	if _view == COCKPIT:
		cam.global_position = bike._model.to_global(Vector3(0, 1.49, .16))
		# Follow the actual stunt transform, including full spins and flips.
		# Use the model's up vector so inverted tricks do not singularly flip look_at.
		if bike.airborne and bike.trick != BikeScript.Trick.NONE:
			var stunt_basis: Basis = bike._model.global_basis.orthonormalized()
			var gaze := stunt_basis * Vector3(0, -sin(.40), cos(.40))
			cam.look_at(cam.global_position + gaze, stunt_basis.y)
		else:
			cam.global_position -= bike.global_basis.x * (.09 * sin(-bike.rotation.z))
			var direction: Vector3 = bike.forward_dir()
			direction.y = -tan(clampf(bike.rotation.x + .40 + bike.balance_pitch * .45, -.52, .94))
			cam.look_at(cam.global_position + direction, Vector3.UP)
		return
	_camera_heading = lerp_angle(_camera_heading, bike.heading, minf(delta * 10., 1.))
	var cam_angle: float = _camera_heading + _cam_yaw
	var dist: float = DISTANCES[_view]
	var pitch := _cam_pitch
	var y := sin(pitch) * dist
	var horiz := cos(pitch) * dist
	# Behind the bike = opposite of its forward direction.
	var offset := Vector3(-sin(cam_angle) * horiz, y, -cos(cam_angle) * horiz)
	var desired: Vector3 = bike.global_position + offset
	# Keep the camera above the ground so tilting the view down can't push it
	# through the terrain surface.
	desired.y = maxf(desired.y, terrain.riding_height(desired.x, desired.z) + CAMERA_CLEARANCE)
	cam.global_position = cam.global_position.lerp(desired, clampf(delta * 6.0, 0.0, 1.0))
	cam.global_position.y = maxf(cam.global_position.y, terrain.height_at(cam.global_position.x, cam.global_position.z) + CAMERA_CLEARANCE)
	# A steep bank can obscure the rider even when the camera itself is clear.
	var focus: Vector3 = bike.global_position + Vector3.UP * 1.05
	focus = focus.lerp(bike._model.to_global(Vector3(0, .93, .10)), .55 * absf(bike.balance_pitch))
	for i in range(1, 8):
		var t := i / 8.0
		var point := focus.lerp(cam.global_position, t)
		var clearance: float = terrain.riding_height(point.x, point.z) + .42
		if point.y < clearance:
			cam.global_position.y += (clearance - point.y) / t
	cam.look_at(focus, Vector3.UP)


func _exit_tree() -> void:
	_clear_grade()


func _clear_grade() -> void:
	if udp.is_socket_connected():
		var flat := PackedByteArray()
		flat.resize(12)
		flat.fill(0)
		udp.put_packet(flat)


func _update_udp(delta: float) -> void:
	_send_timer += delta
	if _send_timer < SEND_INTERVAL:
		return
	_send_timer = 0.0

	var fwd: Vector3 = bike.forward_dir()
	var x: float = bike.global_position.x
	var z: float = bike.global_position.z
	var grad_pct: float = terrain.gradient_along(x, z, fwd.x, fwd.z) * 100.0
	var kmh: float = bike.speed * 3.6
	var sid: int = terrain.surface_at(x, z)

	# 12-byte packet: float32 grade%, float32 speed km/h, uint32 surface id
	# (little-endian). Must match bridge/bridge.py.
	var buf := PackedByteArray()
	buf.resize(12)
	buf.encode_float(0, grad_pct)
	buf.encode_float(4, Trainer.measured_kmh() if _trainer_ride else kmh)
	buf.encode_u32(8, terrain.SURFACE_GRASS if sid == terrain.SURFACE_SAND else sid)
	udp.put_packet(buf)

	var load_status := ""
	if _trainer_ride:
		load_status = "T110 · %.1f км/ч ×%.1f\n%s" % [Trainer.measured_kmh(), Trainer.speed_factor, Trainer.resistance_status()]
	if Trainer.cadence_active and not Trainer.external_cadence:
		load_status = "BK6LC · %s\n%s" % [Trainer.cadence_description(), load_status]
	if RideControls.mode == RideControls.Mode.ESP32:
		load_status += "\nРуль · " + Handlebar.description()
	if terrain.coast.active:
		load_status += "\n" + terrain.coast.progress_text()
		if _trainer_ride and bike.speed <= 0.:
			load_status += "\nТаймер остановлен · Крутите педали"
	elif terrain.coast.waypoint >= 0:
		var target: int = terrain.coast.waypoint
		var metres := Vector2(x, z).distance_to(terrain.coast.starts[target])
		load_status += "\n%s · До старта %.0f м" % [terrain.coast.COURSES[target][0], metres]
	if not _trainer_ride and bike.speed == 0. and not bike.airborne and not bike.at_shore:
		load_status += "\nРазгон · Левый стик ↑" if RideControls.mode == RideControls.Mode.GAMEPAD else "\nРазгон · Клавиша ↑"
	if bike.at_shore:
		load_status += "\nБерег · Поверните к суше или найдите мост"
	if terrain.near_big_jump(Vector2(x, z)) and bike.trick == BikeScript.Trick.NONE:
		load_status += "\nБэкфлип · Удерживайте левый стик ↓ в воздухе" if RideControls.mode == RideControls.Mode.GAMEPAD else "\nБэкфлип · Удерживайте S в воздухе"
	hud.refresh(kmh, grad_pct, sid, bike.global_position.y - terrain.SEA_LEVEL, SURFACE_NAMES, load_status)


func _check_reset() -> void:
	if bike.global_position.y < -60.0:
		bike.global_position = Vector3(0, terrain.height_at(0.0, 0.0) + 2.0, 0.0)
		bike.velocity = Vector3.ZERO
		bike.speed = 0.0
		bike.airborne = false
		bike.reset_balance()
		bike.reset_physics_interpolation()


var _lamp_timer := 0.0
func _update_street_lights(delta: float) -> void:
	_lamp_timer -= delta
	if _lamp_timer > 0.:
		return
	_lamp_timer = .25
	var hour: float = _weather.hour
	var darkness := 1. - smoothstep(-.10,.12,sin((hour-6.)*TAU/24.))
	var nearby: Array[Node3D] = []
	for lamp in get_tree().get_nodes_in_group("street_lamps"):
		var light: OmniLight3D = lamp.get_meta("lamp_light")
		var mat: StandardMaterial3D = lamp.get_meta("lamp_material")
		mat.emission_energy_multiplier = darkness * 2.
		light.visible = false
		if darkness > .02 and lamp.global_position.distance_squared_to(bike.global_position) < 6400.:
			nearby.append(lamp)
	nearby.sort_custom(func(a: Node3D,b: Node3D): return a.global_position.distance_squared_to(bike.global_position) < b.global_position.distance_squared_to(bike.global_position))
	for i in mini(12,nearby.size()):
		var light: OmniLight3D = nearby[i].get_meta("lamp_light")
		light.light_energy = darkness * 1.7
		light.visible = true
