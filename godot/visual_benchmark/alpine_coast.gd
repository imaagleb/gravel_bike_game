extends Node3D
# Standalone art benchmark. No changes to the production island.
const Bike = preload("res://scripts/bike.gd")
var rng := RandomNumberGenerator.new()
var bike: CharacterBody3D
var camera: Camera3D
var speed := 0.0
var mats := {}
var hud: Label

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
	rng.seed = 4201
	mats = {"grass":material(Color("#78954b")), "wood":material(Color("#795339")), "pine":material(Color("#31563b")), "pine_light":material(Color("#477447")), "stone":material(Color("#87909a")), "flower":material(Color("#f4cf58"))}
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
	build_ground()
	var water := material(Color("#216db2"))
	water.roughness = 0.28
	box_at(Vector3(290,-0.5,150),Vector3(550,1,1000),water)
	for i in range(14):
		var z := float(i) * 55.0 - 100.0
		var h := rng.randf_range(45,105)
		var x := rng.randf_range(-220,-130)
		cone(Vector3(x,h*0.5,z),rng.randf_range(45,85),h,mats.stone,6)
		cone(Vector3(x,h*0.86,z),18,h*0.28,material(Color("#edf2fa")),6)
	for i in range(220):
		var z := rng.randf_range(-25,340)
		var x := center(z) + rng.randf_range(-65,-7)
		tree(x,z,rng.randf_range(0.65,1.5))
	for i in range(65):
		var z := rng.randf_range(-15,325)
		var x := center(z) + rng.randf_range(7,22)
		tree(x,z,rng.randf_range(0.5,1.1))
	for i in range(150):
		var z := rng.randf_range(0,300)
		var x := center(z) + rng.randf_range(3.2,9.0) * (-1.0 if i%2 == 0 else 1.0)
		var r := rng.randf_range(0.12,0.65)
		var rock := SphereMesh.new()
		rock.radius = r
		rock.height = r*1.3
		rock.radial_segments = 5
		rock.rings = 2
		mesh_at(rock,Vector3(x,height_at(x,z),z),mats.stone)
	for i in range(100):
		var z := float(i)*3.0
		var x := center(z)+4.2
		var p := Vector3(x,height_at(x,z)+0.55,z)
		box_at(p,Vector3(0.16,1.1,0.16),mats.wood)
		if i < 99:
			var nz := z+3.0
			var nx := center(nz)+4.2
			var q := Vector3(nx,height_at(nx,nz)+0.8,nz)
			var a := p+Vector3.UP*0.25
			var rail := box_at((a+q)*0.5,Vector3(0.13,0.18,a.distance_to(q)),mats.wood)
			rail.look_at(q)
	build_verge()
	bike = Bike.new()
	bike.ground_height = height_at
	bike.manual_drive = true
	add_child(bike)
	reset_ride()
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

func build_ground() -> void:
	var road := ShaderMaterial.new()
	road.shader = preload("res://visual_benchmark/gravel.gdshader")
	for band in range(3):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var left: float = [-100.0,-3.0,3.0][band]
		var right: float = [-3.0,3.0,65.0][band]
		var cols := 6 if band == 1 else 30
		for j in range(190):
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
	mm.instance_count = 3600
	for i in range(mm.instance_count):
		var z := rng.randf_range(-10,315)
		var x := center(z)+rng.randf_range(3.05,8.0)*(-1.0 if i%2==0 else 1.0)
		var s := rng.randf_range(0.5,1.4)
		mm.set_instance_transform(i,Transform3D(Basis(Vector3.UP,rng.randf_range(0,TAU)).scaled(Vector3.ONE*s),Vector3(x,height_at(x,z)+0.15*s,z)))
	var n := MultiMeshInstance3D.new()
	n.multimesh = mm
	n.material_override = material(Color("#91aa4b"))
	add_child(n)
	for i in range(100):
		var z := rng.randf_range(0,300)
		var x := center(z)+rng.randf_range(3.4,6.0)*(-1.0 if i%2==0 else 1.0)
		cone(Vector3(x,height_at(x,z)+0.23,z),0.09,0.12,mats.flower,5)

func reset_ride() -> void:
	bike.position = Vector3(center(0),height_at(center(0),0)+0.05,0)
	bike.heading = atan2(center(1)-center(0),1)
	bike.rotation = Vector3(0,bike.heading,0)
	bike.velocity = Vector3.ZERO
	bike.airborne = false
	speed = 0.0

func _physics_process(delta: float) -> void:
	if not is_instance_valid(bike):
		return
	var throttle := Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP)
	var brake := Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN)
	speed = move_toward(speed, 0.0 if brake else (10.0 if throttle else 0.0),delta*(8.0 if brake else 2.0))
	bike.speed = speed
	if Input.is_physical_key_pressed(KEY_R) or bike.position.z > 300 or bike.position.z < -30 or absf(bike.position.x-center(bike.position.z)) > 30:
		reset_ride()
	var fwd: Vector3 = bike.forward_dir()
	var target: Vector3 = bike.position-fwd*5.2+Vector3.UP*2.7
	camera.position = camera.position.lerp(target,1.0-exp(-8.0*delta))
	camera.look_at(bike.position+fwd*7.0+Vector3.UP*1.2)
	hud.text = "ALPINE COAST / VISUAL BENCHMARK 01\n%02d KM/H  |  W/S DRIVE  A/D STEER  R RESET" % roundi(speed*3.6)
