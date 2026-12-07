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

# Untyped on purpose: these are script instances exposing custom methods,
# so dynamic access keeps the static analyser quiet.
var terrain
var bike
var cam: Camera3D
var hud
var udp := PacketPeerUDP.new()
var _send_timer := 0.0


func _ready() -> void:
	_setup_input_map()
	_setup_world()

	terrain = TerrainScript.new()
	add_child(terrain)

	bike = BikeScript.new()
	bike.road_half = terrain.road_half_width()
	bike.position = Vector3(0, terrain.height_at(0.0, 4.0) + 2.0, 4.0)
	add_child(bike)

	_setup_camera()

	hud = HudScript.new()
	add_child(hud)

	_setup_udp()


func _process(delta: float) -> void:
	_update_speed(delta)
	_update_camera(delta)
	_update_udp(delta)
	_check_reset()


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
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.35, 0.55, 0.85)
	sky_mat.sky_horizon_color = Color(0.75, 0.82, 0.90)
	sky_mat.ground_bottom_color = Color(0.20, 0.25, 0.20)
	sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.fog_enabled = true
	env.fog_light_color = Color(0.75, 0.82, 0.90)
	env.fog_density = 0.004

	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-55), deg_to_rad(-35), 0)
	sun.shadow_enabled = true
	sun.light_energy = 1.3
	add_child(sun)


func _setup_camera() -> void:
	cam = Camera3D.new()
	cam.position = bike.position + Vector3(0, 3.4, -8.5)
	add_child(cam)
	cam.current = true


func _setup_udp() -> void:
	var err := udp.connect_to_host(UDP_HOST, UDP_PORT)
	if err != OK:
		push_warning("UDP connect_to_host failed: %d" % err)


# --- Per-frame logic --------------------------------------------------------
func _update_speed(delta: float) -> void:
	var z: float = bike.global_position.z
	var grad: float = terrain.gradient_at(z)
	var sid: int = terrain.surface_at(z)
	var crr: float = terrain.rolling_resistance(sid)

	# Power balance: P = m * g * (grade + Crr) * v  ->  v = P / (m*g*(grade+Crr))
	var denom := RIDER_MASS * 9.81 * maxf(0.02, grad + crr)
	var target := clampf(RIDER_POWER / denom, MIN_SPEED, MAX_SPEED)
	bike.speed = lerpf(bike.speed, target, clampf(delta * 0.9, 0.0, 1.0))


func _update_camera(delta: float) -> void:
	var focus: Vector3 = bike.global_position + Vector3(0, 1.2, 0)
	var desired: Vector3 = bike.global_position + Vector3(0, 3.4, -8.5)
	cam.global_position = cam.global_position.lerp(desired, clampf(delta * 5.0, 0.0, 1.0))
	cam.look_at(focus, Vector3.UP)


func _update_udp(delta: float) -> void:
	_send_timer += delta
	if _send_timer < SEND_INTERVAL:
		return
	_send_timer = 0.0

	var z: float = bike.global_position.z
	var grad_pct: float = terrain.gradient_at(z) * 100.0
	var kmh: float = bike.speed * 3.6
	var sid: int = terrain.surface_at(z)

	# 12-byte packet: float32 grade%, float32 speed km/h, uint32 surface id
	# (little-endian). Must match bridge/bridge.py.
	var buf := PackedByteArray()
	buf.resize(12)
	buf.encode_float(0, grad_pct)
	buf.encode_float(4, kmh)
	buf.encode_u32(8, sid)
	udp.put_packet(buf)

	hud.refresh(kmh, grad_pct, sid, bike.global_position.y, SURFACE_NAMES)


func _check_reset() -> void:
	if bike.global_position.z > terrain.total_length() - 40.0 or bike.global_position.y < -25.0:
		bike.global_position = Vector3(0, terrain.height_at(0.0, 4.0) + 2.0, 4.0)
		bike.velocity = Vector3.ZERO
		bike.speed = 4.0
