extends "res://scripts/game.gd"

# Share the ride's scenery and lighting without starting physics, HUD or UDP.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	set_process_unhandled_input(false)
	_setup_world()
	terrain = TerrainScript.new()
	add_child(terrain)
	terrain.update_chunks(Vector3.ZERO)
	bike = BikeScript.new()
	bike.ground_height = terrain.height_at
	bike.position.y = terrain.height_at(0, 0)
	add_child(bike)
	bike.set_physics_process(false)
	bike._update_slope_alignment(1.0, Vector3.BACK)
	bike._model.pose(.95)
	cam = Camera3D.new()
	add_child(cam)
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	cam.current = true


func frame_rider(angle: float, aspect: float) -> void:
	var distance := 3.52 * maxf(1., 1.62 / aspect)
	cam.fov = 46.
	var target: Vector3 = bike.position + Vector3.UP * (.975 - .12 * smoothstep(1.7, 2.56, angle))
	cam.position = target + Vector3(-sin(angle), .158, -cos(angle)) * distance
	cam.look_at(target)
	cam.h_offset = -.18 * aspect * 2. * distance * tan(deg_to_rad(cam.fov * .5))
