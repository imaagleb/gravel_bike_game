extends Node

const FILE := "user://graphics.cfg"
var scale_3d := .75
var upscale := 1
var shadows := 1
var draw_distance := 1

func horizon_radius() -> int:
	return [4, 6, 8][draw_distance]

var foliage := 1
var vsync := true
var fps_limit := 60
var show_fps := false
var counter: Label

func _ready() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(FILE) == OK:
		scale_3d = clampf(float(cfg.get_value("graphics","scale",.75)),.5,1.)
		upscale = clampi(int(cfg.get_value("graphics","upscale",1)),0,1)
		shadows = clampi(int(cfg.get_value("graphics","shadows",1)),0,2)
		draw_distance = clampi(int(cfg.get_value("graphics","draw_distance",1)),0,2)
		foliage = clampi(int(cfg.get_value("graphics","foliage",1)),0,2)
		vsync = bool(cfg.get_value("graphics","vsync",true))
		fps_limit = clampi(int(cfg.get_value("graphics","fps_limit",60)),0,240)
		show_fps = bool(cfg.get_value("graphics","show_fps",false))
	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child(layer)
	counter = Label.new()
	counter.position = Vector2(16,42)
	counter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	counter.add_theme_font_size_override("font_size",20)
	counter.add_theme_color_override("font_outline_color",Color.BLACK)
	counter.add_theme_constant_override("outline_size",5)
	layer.add_child(counter)
	apply()

func apply() -> void:
	var vp := get_tree().root
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if upscale == 1 else Viewport.SCALING_3D_MODE_BILINEAR
	vp.scaling_3d_scale = scale_3d
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = fps_limit
	counter.visible = show_fps
	for visual in get_tree().get_nodes_in_group("graphics_detail"):
		configure_detail(visual)
	for light in get_tree().get_nodes_in_group("graphics_sun"):
		configure_sun(light)
	for world in get_tree().get_nodes_in_group("graphics_environment"):
		configure_environment(world.environment)

func configure_detail(visual: GeometryInstance3D) -> void:
	var base := float(visual.get_meta(&"base_range"))
	visual.visibility_range_end = base * float([.72, 1., 1.28][draw_distance])

func configure_environment(env: Environment) -> void:
	env.ssr_enabled = shadows == 2
	env.ssr_max_steps = 48
	env.ssao_enabled = shadows > 0
	env.ssao_radius = .65
	env.ssao_intensity = 1.15
	env.volumetric_fog_enabled = shadows == 2
	env.volumetric_fog_density = .008
	env.volumetric_fog_length = 100.
	env.volumetric_fog_anisotropy = .65

func configure_sun(light: DirectionalLight3D) -> void:
	light.shadow_enabled = shadows > 0
	light.light_volumetric_fog_energy = .8 if shadows == 2 else 0.
	light.directional_shadow_max_distance = 65. if shadows == 1 else 140.

func save() -> void:
	var cfg := ConfigFile.new()
	for key in {"scale":scale_3d,"upscale":upscale,"shadows":shadows,"draw_distance":draw_distance,"foliage":foliage,"vsync":vsync,"fps_limit":fps_limit,"show_fps":show_fps}:
		var values := {"scale":scale_3d,"upscale":upscale,"shadows":shadows,"draw_distance":draw_distance,"foliage":foliage,"vsync":vsync,"fps_limit":fps_limit,"show_fps":show_fps}
		cfg.set_value("graphics",key,values[key])
	cfg.save(FILE)
	apply()

func _process(_delta: float) -> void:
	if show_fps:
		counter.text = "%d FPS" % Engine.get_frames_per_second()
