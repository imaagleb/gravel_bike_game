extends Node3D

# Root game controller. Builds the world, drives the bike with a simple power
# model (so hills feel hard and flats feel fast) and streams gradient / speed /
# surface to the Python bridge over UDP.

const BikeScript := preload("res://scripts/bike.gd")
const TerrainScript := preload("res://scripts/terrain.gd")
const HudScript := preload("res://scripts/hud.gd")

const UDP_HOST := "127.0.0.1"
const UDP_PORT := 5005
const SEND_INTERVAL := 0.2       # 5 Hz -> gentle on the trainer's BLE link

const RIDER_MASS := 90.0         # rider + bike (kg)
const RIDER_POWER := 230.0       # simulated pedalling power (W)
const MAX_SPEED := 18.0          # m/s
const MIN_SPEED := 1.5           # m/s

const SURFACE_NAMES := ["Asphalt", "Gravel", "Grass"]
const CAMERA_CLEARANCE := 0.8    # keep the camera this far above the terrain (m)

# Procedural blue sky: gradient + drifting noise clouds + a sun. Godot does not
# draw a sun disc for a DirectionalLight3D by itself, so we render it here from
# the LIGHT0_* built-ins (it follows the scene's sun automatically).
const SKY_SHADER := """
shader_type sky;

uniform sampler2D cloud_noise : repeat_enable, filter_linear_mipmap;
uniform vec3 top_color : source_color = vec3(0.06, 0.48, 0.83);
uniform vec3 horizon_color : source_color = vec3(0.80, 0.90, 0.99);
uniform vec3 cloud_color : source_color = vec3(1.0, 1.0, 1.0);
uniform vec3 cloud_shadow_color : source_color = vec3(0.66, 0.72, 0.83);
uniform float cloud_scale : hint_range(0.05, 1.0) = 0.35;
uniform float cloud_speed : hint_range(0.0, 0.05) = 0.006;
uniform float cloud_coverage : hint_range(0.0, 1.0) = 0.46;
uniform float cloud_softness : hint_range(0.01, 1.0) = 0.25;
uniform float sun_disc_size : hint_range(0.0, 0.1) = 0.02;
uniform float sun_glow : hint_range(0.0, 2.0) = 0.8;

float ridge(float x) {
	return abs(fract(x) * 2.0 - 1.0);
}

void sky() {
	// Sky gradient: bright near the horizon, deep blue at the zenith.
	float up = clamp(EYEDIR.y, -1.0, 1.0);
	float t = pow(clamp(up, 0.0, 1.0), 0.5);
	vec3 base = mix(horizon_color, top_color, t);

	// Project the view direction onto a cloud plane and scroll slowly.
	// textureLod keeps the noise crisp (no automatic mip blur).
	vec2 uv = EYEDIR.xz / max(up, 0.12);
	uv = uv * cloud_scale + vec2(TIME * cloud_speed, TIME * cloud_speed * 0.6);

	// Layered noise -> puffy cloud shapes.
	float n = textureLod(cloud_noise, uv * 0.5, 0.0).r * 0.55
		+ textureLod(cloud_noise, uv, 0.0).r * 0.30
		+ textureLod(cloud_noise, uv * 2.1, 0.0).r * 0.15;

	float clouds = smoothstep(cloud_coverage, cloud_coverage + .045, n);
	clouds *= smoothstep(.13, .32, up);   // only fade right at the horizon
	vec3 cloud_col = mix(cloud_shadow_color, cloud_color,
		clamp((n - cloud_coverage) / cloud_softness, 0.0, 1.0));

	// Sun: bright disc + glow, driven by the scene's DirectionalLight3D.
	vec3 sun_dir = LIGHT0_DIRECTION;                        // points toward the sun
	float d = max(dot(EYEDIR, sun_dir), 0.0);
	float disc = smoothstep(cos(sun_disc_size), cos(sun_disc_size * 0.25), d);
	float glow = pow(d, 32.0) * sun_glow + pow(d, 256.0) * 0.6;
	float sun_on = LIGHT0_ENABLED ? 1.0 : 0.0;
	vec3 sun_tint = LIGHT0_COLOR * max(LIGHT0_ENERGY, 1.0) * sun_on;
	float occl = mix(1.0, 0.30, clouds);                    // clouds dim the sun

	COLOR = mix(base, cloud_col, clouds) + (disc + glow) * sun_tint * occl;

	// Angular ridges wrap seamlessly around the horizon.
	float az = atan(EYEDIR.x, EYEDIR.z) / 6.2831853;
	float peak = .072 + .088 * ridge(az * 4. + .09) + .16 * ridge(az * 11. + .18) + .048 * ridge(az * 37.);
	float snow = .227 + .054 * ridge(az * 29. + .4);
	vec3 rock = mix(vec3(.30,.54,.67), vec3(.44,.67,.78), step(.5, fract(az * 11. + .18)));
	vec3 summit = mix(rock, vec3(.88,.96,1.), smoothstep(snow, snow+.003, up));
	COLOR = mix(summit, COLOR, smoothstep(peak, peak+.003, up));
	float foothill = .057 + .088 * ridge(az * 8.) + .03 * ridge(az * 24. + .45);
	COLOR = mix(vec3(.32,.55,.63), COLOR, smoothstep(foothill, foothill+.003, up));
}
"""

# Untyped on purpose: these are script instances exposing custom methods,
# so dynamic access keeps the static analyser quiet.
var terrain
var bike
var cam: Camera3D
var hud
var _trainer_ride := false
var udp := PacketPeerUDP.new()
var _send_timer := 0.0

# --- Orbit camera state ----------------------------------------------------
var _cam_yaw := 0.0        # horizontal angle around the bike
var _cam_pitch := 0.35     # vertical angle (positive = looking from above)

# --- Pause state -----------------------------------------------------------
var _paused := false
var _pause_menu: CanvasLayer


func _ready() -> void:
	_setup_input_map()
	_setup_world()

	terrain = TerrainScript.new()
	add_child(terrain)

	bike = BikeScript.new()
	bike.position = Vector3(0, terrain.height_at(0.0, 0.0) + 2.0, 0.0)
	# Передаём байку функцию высоты рельефа (страховка от проваливания)
	bike.ground_height = func(x: float, z: float) -> float: return terrain.height_at(x, z)
	add_child(bike)
	terrain.update_chunks(bike.global_position)

	_setup_camera()

	hud = HudScript.new()
	add_child(hud)

	_setup_pause_menu()

	_setup_udp()
	_trainer_ride = Trainer.active
	if _trainer_ride:
		bike.speed = Trainer.speed_mps()
		bike.cadence = Trainer.rpm


func _process(delta: float) -> void:
	if _paused:
		return
	_update_speed(delta)
	_update_udp(delta)
	_check_reset()
	terrain.update_chunks(bike.global_position)


func _physics_process(delta: float) -> void:
	# The camera follows in the physics tick so it stays in lock-step with the
	# bike's motion (also updated in _physics_process). Combined with physics
	# interpolation, the renderer smooths both between ticks, so the camera no
	# longer trembles when the bike is viewed from the side.
	if _paused:
		return
	_update_camera(delta)


# --- Input (created at runtime so the project loads without editor setup) ----
func _setup_input_map() -> void:
	_add_joy_motion("steer_left", JOY_AXIS_LEFT_X, -1.0)
	_add_joy_motion("steer_right", JOY_AXIS_LEFT_X, 1.0)
	_add_joy_button("jump", JOY_BUTTON_A)
	_add_key("steer_left", KEY_A)
	_add_key("steer_right", KEY_D)
	_add_key("jump", KEY_SPACE)


func _ensure_action(name: String) -> void:
	if not InputMap.has_action(name):
		InputMap.add_action(name, 0.2)


func _add_joy_motion(name: String, axis: int, value: float) -> void:
	_ensure_action(name)
	var e := InputEventJoypadMotion.new()
	e.axis = axis
	e.axis_value = value
	InputMap.action_add_event(name, e)


func _add_joy_button(name: String, button: int) -> void:
	_ensure_action(name)
	var e := InputEventJoypadButton.new()
	e.button_index = button
	InputMap.action_add_event(name, e)


func _add_key(name: String, keycode: int) -> void:
	_ensure_action(name)
	var e := InputEventKey.new()
	e.physical_keycode = keycode
	InputMap.action_add_event(name, e)


# --- World ------------------------------------------------------------------
func _setup_world() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky.sky_material = _make_cloud_sky()
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("d1ebfa")
	env.ambient_light_energy = .58
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = Color(.58, .77, .87)
	env.fog_depth_begin = 28.0
	env.fog_depth_end = 102.0
	env.fog_depth_curve = 1.0
	# Keep the haze on the distant terrain but off the sky dome: with the default
	# 1.0 the sky background is painted solid fog colour and the sun + clouds
	# vanish. 0.0 leaves the procedural sky fully visible.
	env.fog_sky_affect = 0.0

	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-45), deg_to_rad(-40), 0)
	sun.shadow_enabled = true
	sun.light_angular_distance = 1.0
	sun.light_energy = .72
	sun.light_color = Color(1.0, 0.97, 0.90)
	add_child(sun)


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
	# Захватываем мышь, чтобы вращение работало без кликов
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		if _paused:
			return
		# X (горизонталь) инвертирована по запросу; Y (вертикаль) — как есть.
		_cam_yaw -= event.relative.x * 0.004
		_cam_pitch += event.relative.y * 0.004
		_cam_pitch = clampf(_cam_pitch, -0.2, 1.3)
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		_toggle_pause()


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
	dim.color = Color(0.04, 0.07, 0.06, 0.78)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_pause_menu.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pause_menu.add_child(center)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	center.add_child(box)

	var title := Label.new()
	title.text = "Пауза"
	title.add_theme_font_size_override("font_size", 52)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	var resume := _pause_button("Продолжить")
	resume.pressed.connect(_toggle_pause)
	box.add_child(resume)

	var to_menu := _pause_button("В главное меню")
	to_menu.pressed.connect(_quit_to_menu)
	box.add_child(to_menu)

	var quit_btn := _pause_button("Выйти из игры")
	quit_btn.pressed.connect(_quit_game)
	box.add_child(quit_btn)


func _pause_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(320, 54)
	b.add_theme_font_size_override("font_size", 22)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	return b


func _toggle_pause() -> void:
	_paused = not _paused
	_pause_menu.visible = _paused
	if _paused:
		_clear_grade()
		if bike:
			bike.speed = 0.0
			bike.velocity = Vector3.ZERO
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	else:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _quit_to_menu() -> void:
	_paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().change_scene_to_file("res://scenes/menu.tscn")


func _quit_game() -> void:
	get_tree().quit()


# --- Per-frame logic --------------------------------------------------------
func _update_speed(delta: float) -> void:
	if _trainer_ride:
		bike.speed = Trainer.speed_mps()
		bike.cadence = Trainer.rpm
		return
	var fwd: Vector3 = bike.forward_dir()
	var x: float = bike.global_position.x
	var z: float = bike.global_position.z
	var grad: float = terrain.gradient_along(x, z, fwd.x, fwd.z)
	var sid: int = terrain.surface_at(x, z)
	var crr: float = terrain.rolling_resistance(sid)

	# Power balance: P = m * g * (grade + Crr) * v  ->  v = P / (m*g*(grade+Crr))
	var denom := RIDER_MASS * 9.81 * maxf(0.02, grad + crr)
	var target := clampf(RIDER_POWER / denom, MIN_SPEED, MAX_SPEED)
	bike.speed = lerpf(bike.speed, target, clampf(delta * 0.9, 0.0, 1.0))


func _update_camera(delta: float) -> void:
	# Chase camera: sits behind the bike and orbits with the mouse.
	var cam_angle: float = bike.heading + _cam_yaw
	var dist := 6.3
	var y := sin(_cam_pitch) * dist
	var horiz := cos(_cam_pitch) * dist
	# Behind the bike = opposite of its forward direction.
	var offset := Vector3(-sin(cam_angle) * horiz, y, -cos(cam_angle) * horiz)
	var desired: Vector3 = bike.global_position + offset
	# Keep the camera above the ground so tilting the view down can't push it
	# through the terrain surface.
	desired.y = maxf(desired.y, terrain.height_at(desired.x, desired.z) + CAMERA_CLEARANCE)
	cam.global_position = cam.global_position.lerp(desired, clampf(delta * 6.0, 0.0, 1.0))
	cam.global_position.y = maxf(cam.global_position.y, terrain.height_at(cam.global_position.x, cam.global_position.z) + CAMERA_CLEARANCE)
	# A steep bank can obscure the rider even when the camera itself is clear.
	var focus: Vector3 = bike.global_position + Vector3.UP * 1.2
	for i in range(1, 8):
		var t := i / 8.0
		var point := focus.lerp(cam.global_position, t)
		var clearance: float = terrain.height_at(point.x, point.z) + .42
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
	buf.encode_float(4, kmh)
	buf.encode_u32(8, sid)
	udp.put_packet(buf)

	var load_status := Trainer.resistance_status() if _trainer_ride else ""
	hud.refresh(kmh, grad_pct, sid, bike.global_position.y, SURFACE_NAMES, load_status)


func _check_reset() -> void:
	if bike.global_position.y < -60.0:
		bike.global_position = Vector3(0, terrain.height_at(0.0, 0.0) + 2.0, 0.0)
		bike.velocity = Vector3.ZERO
		bike.speed = 4.0
		bike.airborne = false
		bike.reset_physics_interpolation()
