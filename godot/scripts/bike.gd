extends CharacterBody3D

# The player bike. It rolls forward automatically (speed is driven by the game's
# power model), the handlebar steers laterally, and the jump button hops.

const GRAVITY := 24.0
const JUMP_VELOCITY := 7.5
const LATERAL_SPEED := 6.5     # sideways speed at full steering (m/s)

var speed := 5.0               # forward speed in m/s (set by game.gd)
var road_half := 6.0           # drivable half-width, set by game.gd
var steer := 0.0


func _ready() -> void:
	floor_max_angle = deg_to_rad(55.0)
	_build_visuals()


func _build_visuals() -> void:
	var frame_mat := StandardMaterial3D.new()
	frame_mat.albedo_color = Color(0.85, 0.15, 0.12)

	var frame := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.35, 0.5, 1.6)
	frame.mesh = box
	frame.material_override = frame_mat
	frame.position = Vector3(0, 0.95, 0)
	add_child(frame)

	var tyre_mat := StandardMaterial3D.new()
	tyre_mat.albedo_color = Color(0.05, 0.05, 0.06)
	for zoff in [-0.7, 0.7]:
		var w := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.height = 0.06
		cyl.top_radius = 0.34
		cyl.bottom_radius = 0.34
		w.mesh = cyl
		w.material_override = tyre_mat
		w.rotation = Vector3(0, 0, deg_to_rad(90))
		w.position = Vector3(0, 0.34, zoff)
		add_child(w)

	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.45
	cap.height = 1.8
	cs.shape = cap
	cs.position = Vector3(0, 0.9, 0)
	add_child(cs)


func _physics_process(delta: float) -> void:
	steer = Input.get_axis("steer_left", "steer_right")

	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	if Input.is_action_just_pressed("jump") and is_on_floor():
		velocity.y = JUMP_VELOCITY

	velocity.z = speed
	velocity.x = steer * LATERAL_SPEED

	move_and_slide()

	# keep the bike on the road
	global_position.x = clampf(global_position.x, -road_half + 0.6, road_half - 0.6)

	# cosmetic lean into the turn
	rotation.z = lerp_angle(rotation.z, -steer * 0.25, clampf(delta * 6.0, 0.0, 1.0))
