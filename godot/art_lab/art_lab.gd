extends "res://visual_benchmark/alpine_coast.gd"

func center(z: float) -> float:
	return 12.0 * sin(z * 0.035)

func height_at(x: float, z: float) -> float:
	return 2.0 + 1.4 * sin(z * 0.025) + 2.0 * sin(x * 0.035) - 5.0 * smoothstep(25.0, 55.0, x)

func _ready() -> void:
	_setup_input_map()
	rng.seed = 1901
	_trainer_ride = Trainer.active
	var env := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color("#267fc3")
	sm.sky_horizon_color = Color("#b4d9f3")
	sky.sky_material = sm
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.65
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	var world := WorldEnvironment.new()
	world.environment = env
	add_child(world)
	var sun := DirectionalLight3D.new()
	add_child(sun)
	sun.rotation_degrees = Vector3(-48,-38,0)
	sun.light_energy = 1.3
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 100
	var grass := material(Color("#83b54a"))
	var gravel := ShaderMaterial.new()
	gravel.shader = preload("res://visual_benchmark/gravel.gdshader")
	for band in range(3):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var left: float = [-125.0,-2.5,2.5][band]
		var right: float = [-2.5,2.5,125.0][band]
		var cols := 2 if band == 1 else 60
		for j in range(125):
			var z := float(j)*2.0
			for i in range(cols):
				var a := lerpf(left,right,float(i)/cols)
				var b := lerpf(left,right,float(i+1)/cols)
				for v in [Vector2(a,z),Vector2(b,z),Vector2(b,z+2),Vector2(a,z),Vector2(b,z+2),Vector2(a,z+2)]:
					var x: float = center(v.y)+v.x
					st.set_uv(Vector2(x,v.y))
					st.add_vertex(Vector3(x,height_at(x,v.y),v.y))
		st.generate_normals()
		var ground := mesh_at(st.commit(),Vector3.ZERO,gravel if band == 1 else grass)
		ground.create_trimesh_collision()
	var river := PlaneMesh.new()
	river.size = Vector2(90,250)
	var water := material(Color("#145d98"))
	water.roughness = 0.12
	mesh_at(river,Vector3(85,0,125),water)
	build_vegetation()
	var layer := CanvasLayer.new()
	add_child(layer)
	hud = Label.new()
	layer.add_child(hud)
	hud.position = Vector2(24,24)
	hud.add_theme_font_size_override("font_size",20)
	camera = Camera3D.new()
	add_child(camera)
	camera.current = true
	camera.fov = 72
	bike = Bike.new()
	bike.ground_height = height_at
	bike.manual_drive = not _trainer_ride
	add_child(bike)
	reset_ride()
	loading = false

func reset_ride() -> void:
	bike.position = Vector3(center(15),height_at(center(15),15)+0.05,15)
	bike.heading = 0.0
	bike.rotation = Vector3.ZERO
	bike.velocity = Vector3.ZERO
	bike.airborne = false
	bike.speed = 0.0

func _physics_process(delta: float) -> void:
	if loading or not is_instance_valid(bike):
		return
	var drive := Input.get_axis("brake","accelerate")
	if not Input.is_action_pressed("balance_mode"):
		drive = clampf(drive + Input.get_axis("stick_back","stick_forward"),-1.,1.)
	if _trainer_ride:
		bike.cadence = Trainer.pedal_rpm()
		if not bike.airborne:
			bike.speed = Trainer.speed_mps() if Trainer.status == "connected" and Trainer.has_speed() else 0.
	elif not bike.airborne:
		bike.speed = clampf(bike.speed + delta*(drive*3.-0.18),0.,18.)
		bike.cadence = minf(105.,bike.speed*12.) if drive > 0 else 0.
	if Input.is_physical_key_pressed(KEY_R) or bike.position.z < 0 or bike.position.z > 250 or absf(bike.position.x-center(bike.position.z)) > 120 or bike.position.x > 45:
		reset_ride()
	var fwd: Vector3 = bike.forward_dir()
	if cockpit:
		camera.global_position = bike._model.to_global(Vector3(0,1.49,.16))
		var basis: Basis = bike._model.global_basis.orthonormalized()
		camera.look_at(camera.global_position + basis * Vector3(0,-.39,.92),basis.y)
	else:
		camera.position = camera.position.lerp(bike.position-fwd*5.2+Vector3.UP*2.7,1.-exp(-8.*delta))
		camera.look_at(bike.position+fwd*7.+Vector3.UP*1.2)
	hud.text = "ART LAB 001 / PROTOTYPE\n%02d KM/H  |  C CAMERA  R RESET  ESC MENU" % roundi(bike.speed*3.6)

func build_vegetation() -> void:
	var blade := QuadMesh.new()
	blade.size = Vector2(0.13,0.42)
	var grass_mat := material(Color("#95c953"))
	grass_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = blade
	mm.instance_count = 18000
	for i in range(mm.instance_count):
		var z := rng.randf_range(1,249)
		var x := center(z) + rng.randf_range(3.0,17.0) * (-1.0 if i%2 == 0 else 1.0)
		var scale_factor := rng.randf_range(0.55,1.35)
		mm.set_instance_transform(i,Transform3D(Basis(Vector3.UP,rng.randf_range(0,TAU)).scaled(Vector3.ONE*scale_factor),Vector3(x,height_at(x,z)+0.21*scale_factor,z)))
		mm.set_instance_color(i,Color.WHITE.lerp(Color("#779b50"),rng.randf()))
	var patch := MultiMeshInstance3D.new()
	patch.multimesh = mm
	patch.material_override = grass_mat
	patch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(patch)
	var bark := material(Color("#dedbd0"))
	var foliage := material(Color("#75a847"))
	for i in range(55):
		var z := clampf(65.0+rng.randfn(0,19) if i<30 else 185.0+rng.randfn(0,18),8,242)
		var x := center(z)-rng.randf_range(18,45)
		var y := height_at(x,z)
		var h := rng.randf_range(4.5,8.5)
		var trunk := CylinderMesh.new()
		trunk.height = h
		trunk.top_radius = 0.06
		trunk.bottom_radius = 0.15
		mesh_at(trunk,Vector3(x,y+h*0.5,z),bark)
		for j in range(5):
			var crown := SphereMesh.new()
			crown.radius = rng.randf_range(0.9,1.6)
			crown.height = crown.radius*2.6
			crown.radial_segments = 12
			crown.rings = 8
			var offset := Vector3(rng.randf_range(-1,1),h*0.65+j*0.42,rng.randf_range(-1,1))
			mesh_at(crown,Vector3(x,y,z)+offset,foliage)
