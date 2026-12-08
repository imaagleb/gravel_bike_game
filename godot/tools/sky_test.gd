extends Node3D

# Standalone sky check. Loads the sky shader from game.gd, adds a sun
# (DirectionalLight3D) exactly like the game does, renders a few frames,
# saves a screenshot + a status file, then quits. Run with:
#   Godot_v4.7.2-stable_win64.exe --path godot res://tools/sky_test.tscn

var _sun: DirectionalLight3D
var _cam: Camera3D


func _ready() -> void:
	var game_gd := load("res://scripts/game.gd")
	var code: String = game_gd.get_script_constant_map()["SKY_SHADER"]

	var shader := Shader.new()
	shader.code = code
	var mat := ShaderMaterial.new()
	mat.shader = shader

	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.010
	noise.fractal_octaves = 6
	noise.fractal_gain = 0.5

	var tex := NoiseTexture2D.new()
	tex.noise = noise
	tex.width = 512
	tex.height = 512
	tex.seamless = true
	tex.generate_mipmaps = true
	mat.set_shader_parameter("cloud_noise", tex)

	var sky := Sky.new()
	sky.sky_material = mat

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES

	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	_sun = DirectionalLight3D.new()
	_sun.rotation = Vector3(deg_to_rad(-45), deg_to_rad(-40), 0)
	_sun.light_energy = 1.35
	_sun.light_color = Color(1.0, 0.97, 0.90)
	add_child(_sun)

	_cam = Camera3D.new()
	_cam.current = true
	_cam.fov = 70.0
	add_child(_cam)

	await _capture()


func _capture() -> void:
	# Render the sky looking in several directions to locate the sun.
	var basis_z: Vector3 = _sun.global_transform.basis.z.normalized()
	var views := {
		"posZ": basis_z,
		"negZ": -basis_z,
		"up": Vector3(0, 1, 0.001),
	}
	var results: Array[String] = []
	for key in views:
		var dir: Vector3 = views[key]
		_cam.global_position = Vector3.ZERO
		var up := Vector3.UP if absf(dir.normalized().dot(Vector3.UP)) < 0.99 else Vector3.FORWARD
		_cam.look_at(dir * 50.0, up)
		for i in range(8):
			await RenderingServer.frame_post_draw
		var img: Image = get_viewport().get_texture().get_image()
		var err := img.save_png("user://sky_%s.png" % key)
		results.append("%s(err=%d)" % [key, err])
	var f := FileAccess.open("user://sky_test_result.txt", FileAccess.WRITE)
	f.store_string(", ".join(results))
	f.close()
	get_tree().quit()

