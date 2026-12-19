extends Node3D
# Independent Alpine Coast map; Original Island remains unchanged.
const MAP_LENGTH := 1200.0
var snow_udp := PacketPeerUDP.new()
var snow_timer := 0.0
var load_grade := 0.0
const Bike = preload("res://scripts/bike.gd")
var rng := RandomNumberGenerator.new()
var bike
var cockpit := false
var _trainer_ride := false
const MENU_SCENE := "res://scenes/menu.tscn"
var camera: Camera3D
var speed := 0.0
var mats := {}
var hud: Label
var loading := true
var world_progress := 0.0
var _audio := AudioManager.new()

func center(z: float) -> float:
	return 12.0 * sin(z * 0.025) + 5.0 * sin(z * 0.051)

func height_at(x: float, z: float) -> float:
	var d := x - center(z)
	return 9.0 + 1.6 * sin(z * 0.024) - 13.0 * smoothstep(5.0, 40.0, d) + 9.0 * smoothstep(5.0, 65.0, -d) + sin(z * 0.13) * sin(x * 0.17) * smoothstep(4.0, 12.0, absf(d))

func material(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.95
	return m

func mesh_at(mesh: Mesh, p: Vector3, mat: Material) -> MeshInstance3D:
	var n := MeshInstance3D.new()
	n.mesh = mesh
	n.material_override = mat
	add_child(n)
	n.position = p
	return n

func cone(p: Vector3, radius: float, h: float, mat: Material, sides: int = 7) -> MeshInstance3D:
	var m := CylinderMesh.new()
	m.top_radius = 0.0
	m.bottom_radius = radius
	m.height = h
	m.radial_segments = sides
	m.rings = 0
	return mesh_at(m, p, mat)

func box_at(p: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var m := BoxMesh.new()
	m.size = size
	return mesh_at(m, p, mat)

func _ready() -> void:
	_setup_input_map()
	camera = Camera3D.new()
	add_child(camera)
	camera.current = true
	camera.fov = 72
	var layer := CanvasLayer.new()
	add_child(layer)
	hud = Label.new()
	layer.add_child(hud)
	hud.position = Vector2(24,24)
	hud.add_theme_font_size_override("font_size",20)
	camera.position = Vector3(0,14,-8)
	camera.look_at(Vector3(0,9,10))
	hud.text = "Loading Frostland..."
	await get_tree().process_frame
	_trainer_ride = Trainer.active
	rng.seed = 7201
	snow_udp.connect_to_host("127.0.0.1",5005)
	mats = {"grass":material(Color("#e2edf4")), "wood":material(Color("#795339")), "pine":material(Color("#304b50")), "pine_light":material(Color("#b8d0d8")), "stone":material(Color("#87909a")), "flower":material(Color("#e8f3fa"))}
	var env := Environment.new()
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color("#3278c4")
	sky_mat.sky_horizon_color = Color("#b4d9f3")
	sky.sky_material = sky_mat
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.65
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.fog_enabled = true
	env.fog_light_color = Color("#a8c9e6")
	env.fog_density = 0.0015
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_sky_affect = 0.0
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	var world := WorldEnvironment.new()
	world.environment = env
	add_child(world)
	var sun := DirectionalLight3D.new()
	add_child(sun)
	sun.rotation_degrees = Vector3(-48, -38, 0)
	sun.light_color = Color("#fff0d6")
	sun.light_energy = 1.4
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 110
	_ride_env = env
	_weather = preload("res://scripts/dynamic_weather.gd").new()
	add_child(_weather)
	# Fixed winter daylight; snow particles replace rain.
	env.ambient_light_color = Color("#b9d1e6")
	env.ambient_light_energy = .65
	env.fog_depth_begin = 25.
	env.fog_depth_end = 145.
	_setup_snow()
	await build_ground()
	var water := material(Color("#a5c9db"))
	water.roughness = 0.28
	box_at(Vector3(290,-0.5,600),Vector3(550,1,1500),water)
	for i in range(26):
		var z := float(i) * 55.0 - 100.0
		var h := rng.randf_range(45,105)
		var x := rng.randf_range(-220,-130)
		cone(Vector3(x,h*0.5,z),rng.randf_range(45,85),h,mats.stone,6)
		cone(Vector3(x,h*0.86,z),18,h*0.28,material(Color("#edf2fa")),6)
	for i in range(520):
		if i % 40 == 0:
			world_progress = 0.55 + 0.25 * i / 520.0
			await get_tree().process_frame
		var z := rng.randf_range(-25,MAP_LENGTH+40.)
		var x := center(z) + rng.randf_range(-65,-7)
		tree(x,z,rng.randf_range(0.65,1.5))
	for i in range(150):
		var z := rng.randf_range(-15,MAP_LENGTH+25.)
		var x := center(z) + rng.randf_range(7,22)
		tree(x,z,rng.randf_range(0.5,1.1))
	for i in range(400):
		if i % 40 == 0:
			world_progress = 0.8 + 0.15 * i / 400.0
			await get_tree().process_frame
		var z := rng.randf_range(0,MAP_LENGTH)
		var x := center(z) + rng.randf_range(3.2,9.0) * (-1.0 if i%2 == 0 else 1.0)
		var r := rng.randf_range(0.12,0.65)
		var rock := SphereMesh.new()
		rock.radius = r
		rock.height = r*1.3
		rock.radial_segments = 5
		rock.rings = 2
		mesh_at(rock,Vector3(x,height_at(x,z),z),mats.stone)
	for i in range(400):
		var z := float(i)*3.0
		var x := center(z)+4.2
		var p := Vector3(x,height_at(x,z)+0.55,z)
		box_at(p,Vector3(0.16,1.1,0.16),mats.wood)
		if i < 399:
			var nz := z+3.0
			var nx := center(nz)+4.2
			var q := Vector3(nx,height_at(nx,nz)+0.8,nz)
			var a := p+Vector3.UP*0.25
			var rail := box_at((a+q)*0.5,Vector3(0.13,0.18,a.distance_to(q)),mats.wood)
			rail.look_at(q)
	build_verge()
	bike = Bike.new()
	bike.alpine_style = true
	bike.winter_style = true
	bike.ground_height = height_at
	bike.manual_drive = not _trainer_ride
	add_child(bike)
	reset_ride()
	add_child(_audio)
	loading = false

func build_ground() -> void:
	var road := ShaderMaterial.new()
	road.shader = preload("res://visual_benchmark/snow.gdshader")
	for band in range(3):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var left: float = [-100.0,-3.0,3.0][band]
		var right: float = [-3.0,3.0,65.0][band]
		var cols := 6 if band == 1 else 30
		for j in range(640):
			if j % 64 == 0:
				world_progress = 0.55 * (band + j / 640.0) / 3.0
				await get_tree().process_frame
			var z := -40.0 + j*2.0
			for i in range(cols):
				var a := lerpf(left,right,float(i)/cols)
				var b := lerpf(left,right,float(i+1)/cols)
				for v in [Vector2(a,z),Vector2(b,z+2),Vector2(b,z),Vector2(a,z),Vector2(a,z+2),Vector2(b,z+2)]:
					var x: float = center(v.y)+v.x
					st.set_uv(Vector2(x,v.y))
					st.add_vertex(Vector3(x,height_at(x,v.y),v.y))
		st.generate_normals()
		var mesh := st.commit()
		var n := mesh_at(mesh,Vector3.ZERO,road if band==1 else mats.grass)
		n.create_trimesh_collision()

func tree(x: float,z: float,s: float) -> void:
	var y := height_at(x,z)
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.13*s
	trunk.bottom_radius = 0.24*s
	trunk.height = 5.5*s
	trunk.radial_segments = 6
	mesh_at(trunk,Vector3(x,y+2.75*s,z),mats.wood)
	for k in range(3):
		var n := cone(Vector3(x,y+(3.0+k*1.5)*s,z),(2.0-k*0.48)*s,3.0*s,mats.pine if k%2==0 else mats.pine_light)
		n.rotation.y = rng.randf_range(0,TAU)

func build_verge() -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var blade := PrismMesh.new()
	blade.size = Vector3(0.13,0.38,0.13)
	mm.mesh = blade
	mm.instance_count = 10000
	for i in range(mm.instance_count):
		var z := rng.randf_range(-10,MAP_LENGTH+15.)
		var x := center(z)+rng.randf_range(3.05,8.0)*(-1.0 if i%2==0 else 1.0)
		var s := rng.randf_range(0.5,1.4)
		mm.set_instance_transform(i,Transform3D(Basis(Vector3.UP,rng.randf_range(0,TAU)).scaled(Vector3.ONE*s),Vector3(x,height_at(x,z)+0.15*s,z)))
	var n := MultiMeshInstance3D.new()
	n.multimesh = mm
	n.material_override = material(Color("#dce9f0"))
	add_child(n)
	for i in range(100):
		var z := rng.randf_range(0,MAP_LENGTH)
		var x := center(z)+rng.randf_range(3.4,6.0)*(-1.0 if i%2==0 else 1.0)
		cone(Vector3(x,height_at(x,z)+0.23,z),0.09,0.12,mats.flower,5)

func reset_ride() -> void:
	bike.position = Vector3(center(0),height_at(center(0),0)+0.05,0)
	bike.heading = atan2(center(1)-center(0),1)
	bike.rotation = Vector3(0,bike.heading,0)
	bike.velocity = Vector3.ZERO
	bike.airborne = false
	speed = 0.0
	bike.speed = 0.0

func _physics_process(delta: float) -> void:
	if loading or not is_instance_valid(bike):
		return
	var drive := Input.get_axis("brake", "accelerate")
	if not Input.is_action_pressed("balance_mode"):
		drive = clampf(drive + Input.get_axis("stick_back", "stick_forward"), -1., 1.)
	if _trainer_ride:
		bike.cadence = Trainer.pedal_rpm()
		if not bike.airborne:
			bike.speed = Trainer.speed_mps() * .72 if Trainer.status == "connected" and Trainer.has_speed() else 0.
	elif not bike.airborne:
		bike.speed = clampf(bike.speed + delta * (drive * 2.2 - .65), 0., 18.)
		bike.cadence = minf(105., bike.speed * 12.) if drive > 0. else 0.
	speed = bike.speed
	if Input.is_physical_key_pressed(KEY_R) or bike.position.z > MAP_LENGTH+25. or bike.position.z < -30 or absf(bike.position.x-center(bike.position.z)) > 30:
		reset_ride()
	var fwd: Vector3 = bike.forward_dir()
	_update_snow_load(delta, fwd)
	_audio.update_mountain(delta, bike, bike.position.x - center(bike.position.z), maxf(0., -drive), _weather, true)
	var target: Vector3 = bike.position-fwd*5.2+Vector3.UP*2.7
	if cockpit:
		camera.global_position = bike._model.to_global(Vector3(0,1.49,.16))
		var basis: Basis = bike._model.global_basis.orthonormalized()
		camera.look_at(camera.global_position + basis * Vector3(0,-.39,.92), basis.y)
	else:
		camera.position = camera.position.lerp(target,1.0-exp(-8.0*delta))
		camera.look_at(bike.position+fwd*7.0+Vector3.UP*1.2)
	snow.global_position = bike.global_position + Vector3.UP * 8.
	hud.text = "FROSTLAND / 1.2 KM\n%02d KM/H  |  C CAMERA  R RESET  ESC MENU" % roundi(speed*3.6)

const VIEWS := ["Chase", "Cockpit"]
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

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause_ride"):
		get_tree().change_scene_to_file(MENU_SCENE)
	elif not loading and event.is_action_pressed("next_camera"):
		cockpit = not cockpit
		bike._model.set_cockpit(cockpit)
		camera.near = .035 if cockpit else .05
		camera.fov = 85. if cockpit else 72.


var snow: GPUParticles3D
func _setup_snow() -> void:
	snow = GPUParticles3D.new()
	snow.amount = 900
	snow.lifetime = 5.
	snow.local_coords = false
	snow.visibility_aabb = AABB(Vector3(-25,-20,-25),Vector3(50,40,50))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(12,.5,12)
	pm.direction = Vector3(.3,-1,0)
	pm.spread = 20.
	pm.initial_velocity_min = .7
	pm.initial_velocity_max = 1.8
	pm.gravity = Vector3(0,-.3,0)
	snow.process_material = pm
	var flake := SphereMesh.new()
	flake.radius = .025
	flake.height = .05
	flake.radial_segments = 4
	flake.rings = 2
	flake.material = material(Color.WHITE)
	snow.draw_pass_1 = flake
	add_child(snow)

func _update_snow_load(delta: float, fwd: Vector3) -> void:
	if not _trainer_ride:
		return
	var p: Vector3 = bike.global_position
	var grade := (height_at(p.x+fwd.x*2.,p.z+fwd.z*2.)-height_at(p.x-fwd.x*2.,p.z-fwd.z*2.))*25.
	var target := clampf(grade + 4.5, 0., 8.) if Trainer.status == "connected" and bike.speed > .2 else 0.
	load_grade = move_toward(load_grade,target,delta*1.5)
	snow_timer += delta
	if snow_timer >= .2:
		snow_timer = 0.
		_send_snow_grade(load_grade)

func _send_snow_grade(grade: float) -> void:
	var packet := PackedByteArray()
	packet.resize(12)
	packet.encode_float(0,grade)
	packet.encode_float(4,Trainer.measured_kmh())
	packet.encode_u32(8,2)
	snow_udp.put_packet(packet)

func _exit_tree() -> void:
	if _trainer_ride:
		_send_snow_grade(0.)
	snow_udp.close()
