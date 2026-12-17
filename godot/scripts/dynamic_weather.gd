extends Node3D
# Local visual weather; no changes to bike physics.
const DAY_SECONDS := 3600.0
const WEATHER_NAMES := ["Clear", "Cloudy", "Fog", "Rain"]
var hour := 9.0
var winter := false
var weather := 0
var remaining := 150.0
var wet := 0.0
var wind_strength := .35
var wind_angle := .42
var target_wind_angle := .42
var cloud := 0.0
var mist := 0.0
var env: Environment
var sun: DirectionalLight3D
var sky: Material
var rain: GPUParticles3D
var lamp: SpotLight3D
var rng := RandomNumberGenerator.new()

func setup(e: Environment, s: DirectionalLight3D, material: Material) -> void:
	env = e
	sun = s
	sky = material
	rng.randomize()
	rain = GPUParticles3D.new()
	rain.amount = 1400
	rain.lifetime = 3. if winter else .65
	rain.local_coords = false
	rain.visibility_aabb = AABB(Vector3(-20,-15,-20), Vector3(40,30,40))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(9, .3, 9)
	pm.direction = Vector3(.18,-1,0)
	pm.spread = 4.
	pm.initial_velocity_min = 1.5 if winter else 13.
	pm.initial_velocity_max = 3. if winter else 17.
	pm.gravity = Vector3(0,-.5 if winter else -5.,0)
	rain.process_material = pm
	var drop := BoxMesh.new()
	drop.size = Vector3(.045,.045,.045) if winter else Vector3(.012,.22,.012)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(.72,.83,.94,.40)
	drop.material = mat
	if winter:
		rain.draw_pass_1 = drop
	else:
		var streak := QuadMesh.new()
		streak.size = Vector2(.022,.32)
		var streak_mat := ShaderMaterial.new()
		streak_mat.shader = preload("res://scripts/rain_streak.gdshader")
		streak.material = streak_mat
		rain.draw_pass_1 = streak
		rain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rain.emitting = false
	add_child(rain)
	lamp = SpotLight3D.new()
	lamp.spot_range = 28.
	lamp.spot_angle = 38.
	lamp.light_color = Color(.86,.91,1.)
	lamp.light_energy = 0.
	add_child(lamp)

func advance(delta: float, pos: Vector3, normal_visibility: float) -> void:
	hour = fposmod(hour + delta * 24. / DAY_SECONDS, 24.)
	remaining -= delta
	if remaining <= 0.:
		weather = (weather + rng.randi_range(1,3)) % WEATHER_NAMES.size()
		remaining = rng.randf_range(100.,240.)
		target_wind_angle = rng.randf_range(-PI,PI)
	var blend := 1. - exp(-delta / 12.)
	cloud = lerpf(cloud, [0.,.85,.65,1.][weather], blend)
	mist = lerpf(mist, [0.,.12,1.,.55][weather], blend)
	wet = lerpf(wet, 1. if weather == 3 else 0., blend)
	wind_strength = lerpf(wind_strength, [.35,.85,.18,1.8][weather], blend)
	wind_angle = lerp_angle(wind_angle,target_wind_angle,blend)
	var direction := Vector3(cos(wind_angle),0.,sin(wind_angle))
	RenderingServer.global_shader_parameter_set("weather_wind",Vector3(direction.x,wind_strength,direction.z))
	RenderingServer.global_shader_parameter_set("weather_wet",0. if winter else wet)
	var particles := rain.process_material as ParticleProcessMaterial
	particles.direction = (Vector3.DOWN + direction * wind_strength * .24).normalized()
	var elevation := sin((hour - 6.) * TAU / 24.)
	var day := smoothstep(-.14,.20,elevation)
	var twilight := (1. - smoothstep(.04,.40,absf(elevation))) * smoothstep(-.22,-.03,elevation)
	sun.rotation = Vector3(-asin(clampf(elevation,-1.,1.)), (hour - 12.) * .16 - .7, 0)
	sun.light_energy = 1.65 * day * (1. - .68 * cloud) * smoothstep(-.02,.12,elevation)
	sun.light_color = Color(1.,.97,.90).lerp(Color(1.,.48,.24),twilight)
	var top := Color("#071226").lerp(Color(.06,.48,.83),day).lerp(Color("#596879"),cloud * day * .8)
	var horizon := Color("#18243b").lerp(Color(.58,.77,.87),day).lerp(Color("#ed9362"),twilight * (1. - cloud))
	horizon = horizon.lerp(Color("#77838e"),cloud * day * .65)
	if sky is ShaderMaterial:
		sky.set_shader_parameter("top_color", top)
		sky.set_shader_parameter("horizon_color", horizon)
		sky.set_shader_parameter("cloud_color", Color("#263349").lerp(Color.WHITE,day).lerp(Color("#68717e"),cloud * day))
		sky.set_shader_parameter("cloud_shadow_color", Color("#111c30").lerp(Color("#a9b8d4"),day).lerp(Color("#444d5c"),cloud * day))
		sky.set_shader_parameter("cloud_coverage", lerpf(.55,.24,cloud))
		sky.set_shader_parameter("night_amount", (1. - day) * (1. - cloud))
	elif sky is ProceduralSkyMaterial:
		sky.sky_top_color = top
		sky.sky_horizon_color = horizon
		sky.ground_horizon_color = horizon
		sky.ground_bottom_color = top.darkened(.5)
		sky.sun_angle_max = 18. * day
	env.ambient_light_color = Color("#718bbd").lerp(Color("#e0e9f2"),day)
	env.ambient_light_energy = lerpf(.17,.48,day) * (1. - .25 * cloud)
	env.fog_light_color = horizon
	env.volumetric_fog_density = lerpf(.006,.025,mist)
	env.volumetric_fog_albedo = Color("#dce7ed")
	env.fog_depth_begin = lerpf(150.,8.,mist)
	env.fog_depth_end = lerpf(maxf(normal_visibility,470.),38.,mist)
	rain.global_position = pos + Vector3.UP * 8.
	rain.amount_ratio = wet
	rain.emitting = wet > .015
	lamp.global_position = pos + Vector3.UP * 1.1
	lamp.light_energy = (1. - day) * 2.2

func aim(forward: Vector3) -> void:
	lamp.look_at(lamp.global_position + forward + Vector3.DOWN * .18, Vector3.UP)
