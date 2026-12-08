extends CharacterBody3D

# The player bike + rider, built procedurally in a Zwift-inspired cartoon style.
# Everything is made from primitives (no external assets required).

const GRAVITY := 24.0
const JUMP_VELOCITY := 7.5
const TURN_RATE := 1.7         # steering speed (rad/s)

# Animation tuning
const PEDAL_RPM_PER_KMH := 9.0        # how fast legs spin per km/h
const WHEEL_RADIUS := 0.34

# Ground alignment: the body pitches with the road grade and rolls with the
# cross-slope so the bike visibly hugs the terrain surface.
const SLOPE_PROBE := 0.7          # fore/aft + side sample distance (m)
const SLOPE_MAX_TILT := 0.60      # rad (~34 deg) safety clamp
const SLOPE_ALIGN_SPEED := 6.0    # how fast the body settles onto the ground tilt
const LEAN_INTO_TURN := 0.25      # roll added while steering (matches old feel)

const GROUND_OFFSET := 0.05       # ride height kept above the terrain surface (m)

var speed := 5.0               # forward speed in m/s (set by game.gd)
var heading := 0.0             # facing angle (radians, 0 = +Z)
var steer := 0.0
var airborne := false          # true while a jump is off the ground

# --- Animation state ---------------------------------------------------------
var _pedal_angle := 0.0

# --- Ground height callback (set by game.gd) ----------------------------------
# Returns terrain height at (x, z). Used as a safety net so the bike never
# sinks through the terrain mesh.
var ground_height: Callable = func(_x: float, _z: float) -> float: return 0.0

# --- Node references ---------------------------------------------------------
var _wheel_front: Node3D
var _wheel_rear: Node3D
var _crank_left: MeshInstance3D
var _crank_right: MeshInstance3D
var _leg_left_thigh: MeshInstance3D
var _leg_left_shin: MeshInstance3D
var _leg_right_thigh: MeshInstance3D
var _leg_right_shin: MeshInstance3D
var _torso: MeshInstance3D
var _rider: Node3D


func _ready() -> void:
	floor_max_angle = deg_to_rad(55.0)
	_build_visuals()


# World-space forward direction of the bike (0 rad = +Z).
func forward_dir() -> Vector3:
	return Vector3(sin(heading), 0.0, cos(heading))


# --- Visuals -----------------------------------------------------------------
func _build_visuals() -> void:
	# --- Materials -----------------------------------------------------------
	var frame_mat := StandardMaterial3D.new()
	frame_mat.albedo_color = Color(0.95, 0.10, 0.10)   # bright Zwift-red frame

	var rider_mat := StandardMaterial3D.new()
	rider_mat.albedo_color = Color(0.20, 0.60, 0.90)   # Zwift-blue kit

	var skin_mat := StandardMaterial3D.new()
	skin_mat.albedo_color = Color(0.95, 0.78, 0.65)

	var helmet_mat := StandardMaterial3D.new()
	helmet_mat.albedo_color = Color(0.12, 0.12, 0.14)

	var shoe_mat := StandardMaterial3D.new()
	shoe_mat.albedo_color = Color(0.10, 0.10, 0.12)

	var crank_mat := StandardMaterial3D.new()
	crank_mat.albedo_color = Color(0.90, 0.70, 0.20)   # gold crank

	var tyre_mat := StandardMaterial3D.new()
	tyre_mat.albedo_color = Color(0.06, 0.06, 0.07)

	var rim_mat := StandardMaterial3D.new()
	rim_mat.albedo_color = Color(0.30, 0.30, 0.32)

	# --- Bike frame ----------------------------------------------------------
	var frame := Node3D.new()
	add_child(frame)

	var add_tube := func(pos: Vector3, rot: Vector3, h: float, r: float) -> MeshInstance3D:
		var m := MeshInstance3D.new()
		var c := CylinderMesh.new()
		c.height = h
		c.top_radius = r
		c.bottom_radius = r
		c.radial_segments = 8
		m.mesh = c
		m.material_override = frame_mat
		m.rotation = rot
		m.position = pos
		frame.add_child(m)
		return m

	add_tube.call(Vector3(0, 0.98, 0.35), Vector3(deg_to_rad(90), 0, 0), 1.0, 0.03)   # top tube
	add_tube.call(Vector3(0, 0.72, 0.15), Vector3(deg_to_rad(70), 0, 0), 1.15, 0.035)  # down tube
	add_tube.call(Vector3(0, 1.02, -0.25), Vector3(deg_to_rad(80), 0, 0), 0.5, 0.03)   # seat tube
	add_tube.call(Vector3(0, 0.48, -0.55), Vector3(deg_to_rad(100), 0, 0), 0.55, 0.025) # chain stay
	# --- Wheels --------------------------------------------------------------
	var wheel_width := 0.06

	var make_wheel := func(parent: Node3D, z: float) -> Node3D:
		var hub := Node3D.new()
		hub.position = Vector3(0, WHEEL_RADIUS, z)
		parent.add_child(hub)

		var tyre := MeshInstance3D.new()
		tyre.mesh = CylinderMesh.new()
		(tyre.mesh as CylinderMesh).height = wheel_width
		(tyre.mesh as CylinderMesh).top_radius = WHEEL_RADIUS
		(tyre.mesh as CylinderMesh).bottom_radius = WHEEL_RADIUS
		(tyre.mesh as CylinderMesh).radial_segments = 16
		tyre.material_override = tyre_mat
		tyre.rotation = Vector3(0, 0, deg_to_rad(90))
		hub.add_child(tyre)

		var rim := MeshInstance3D.new()
		rim.mesh = CylinderMesh.new()
		(rim.mesh as CylinderMesh).height = wheel_width + 0.01
		(rim.mesh as CylinderMesh).top_radius = WHEEL_RADIUS - 0.02
		(rim.mesh as CylinderMesh).bottom_radius = WHEEL_RADIUS - 0.02
		(rim.mesh as CylinderMesh).radial_segments = 16
		rim.material_override = rim_mat
		rim.rotation = Vector3(0, 0, deg_to_rad(90))
		hub.add_child(rim)

		# Return the hub (not the rim): the rim carries its own 90° roll, so
		# spinning it about its local X wobbled the wheel. The hub has an
		# identity basis, so rotating it about local X rolls the whole wheel
		# (tyre + rim) around its axle.
		return hub

	var rear: Node3D = make_wheel.call(frame, -0.7)
	_wheel_rear = rear

	var front: Node3D = make_wheel.call(frame, 0.7)
	_wheel_front = front

	# --- Handlebars ----------------------------------------------------------
	var bar := MeshInstance3D.new()
	bar.mesh = CylinderMesh.new()
	(bar.mesh as CylinderMesh).height = 0.55
	(bar.mesh as CylinderMesh).top_radius = 0.015
	(bar.mesh as CylinderMesh).bottom_radius = 0.015
	(bar.mesh as CylinderMesh).radial_segments = 8
	bar.material_override = frame_mat
	bar.rotation = Vector3(0, 0, deg_to_rad(90))
	bar.position = Vector3(0, 1.12, 0.78)
	frame.add_child(bar)

	# --- Seat ----------------------------------------------------------------
	var seat := MeshInstance3D.new()
	seat.mesh = CylinderMesh.new()
	(seat.mesh as CylinderMesh).height = 0.04
	(seat.mesh as CylinderMesh).top_radius = 0.13
	(seat.mesh as CylinderMesh).bottom_radius = 0.13
	(seat.mesh as CylinderMesh).radial_segments = 8
	seat.material_override = frame_mat
	seat.rotation = Vector3(deg_to_rad(12), 0, 0)
	seat.position = Vector3(0, 1.26, -0.38)
	frame.add_child(seat)
	# --- Crankset / pedals ---------------------------------------------------
	var crank_node := Node3D.new()
	crank_node.position = Vector3(0, 0.58, 0.0)
	frame.add_child(crank_node)

	var crank_len := 0.175

	var make_crank := func(z: float) -> MeshInstance3D:
		var c := MeshInstance3D.new()
		c.mesh = CylinderMesh.new()
		(c.mesh as CylinderMesh).height = crank_len
		(c.mesh as CylinderMesh).top_radius = 0.012
		(c.mesh as CylinderMesh).bottom_radius = 0.012
		(c.mesh as CylinderMesh).radial_segments = 8
		c.material_override = crank_mat
		c.rotation = Vector3(deg_to_rad(90), 0, 0)
		c.position = Vector3(0, 0, z)
		crank_node.add_child(c)
		return c

	_crank_left = make_crank.call(-crank_len / 2.0)
	_crank_right = make_crank.call(crank_len / 2.0)

	var pedal_mat := StandardMaterial3D.new()
	pedal_mat.albedo_color = Color(0.42, 0.42, 0.46)

	var make_pedal := func(z: float) -> MeshInstance3D:
		var p := MeshInstance3D.new()
		p.mesh = BoxMesh.new()
		(p.mesh as BoxMesh).size = Vector3(0.08, 0.02, 0.04)
		p.material_override = pedal_mat
		p.position = Vector3(0, 0, z)
		crank_node.add_child(p)
		return p

	make_pedal.call(-crank_len)
	make_pedal.call(crank_len)
	# --- Rider ---------------------------------------------------------------
	_rider = Node3D.new()
	add_child(_rider)
	_rider.position = Vector3(0, 0.0, 0.0)

	var add_sphere := func(parent: Node3D, pos: Vector3, radius: float, mat: StandardMaterial3D, sides: int = 12) -> MeshInstance3D:
		var m := MeshInstance3D.new()
		m.mesh = SphereMesh.new()
		(m.mesh as SphereMesh).radius = radius
		(m.mesh as SphereMesh).radial_segments = sides
		(m.mesh as SphereMesh).rings = 8
		m.material_override = mat
		m.position = pos
		parent.add_child(m)
		return m

	# Head
	var head: MeshInstance3D = add_sphere.call(_rider, Vector3(0, 1.80, 0.12), 0.115, skin_mat)
	var helmet: MeshInstance3D = add_sphere.call(_rider, Vector3(0, 1.835, 0.12), 0.132, helmet_mat)

	# Torso
	var torso := MeshInstance3D.new()
	torso.mesh = CapsuleMesh.new()
	(torso.mesh as CapsuleMesh).radius = 0.16
	(torso.mesh as CapsuleMesh).height = 0.55
	torso.material_override = rider_mat
	torso.rotation = Vector3(deg_to_rad(15), 0, 0)
	torso.position = Vector3(0, 1.60, 0.10)
	_rider.add_child(torso)
	_torso = torso

	# Arms
	var arm_mat := StandardMaterial3D.new()
	arm_mat.albedo_color = rider_mat.albedo_color

	var add_arm := func(x: float, rot_y: float, rot_z: float) -> MeshInstance3D:
		var a := MeshInstance3D.new()
		a.mesh = CylinderMesh.new()
		(a.mesh as CylinderMesh).height = 0.38
		(a.mesh as CylinderMesh).top_radius = 0.04
		(a.mesh as CylinderMesh).bottom_radius = 0.04
		(a.mesh as CylinderMesh).radial_segments = 8
		a.material_override = arm_mat
		a.rotation = Vector3(0, deg_to_rad(rot_y), deg_to_rad(rot_z))
		a.position = Vector3(x, 1.66, 0.14)
		_rider.add_child(a)
		return a

	add_arm.call(-0.18, 25, 12)
	add_arm.call(0.18, -25, -12)

	# Legs
	var leg_mat := StandardMaterial3D.new()
	leg_mat.albedo_color = Color(0.14, 0.14, 0.18)

	var add_leg_part := func(mesh: Mesh, pos: Vector3, mat: StandardMaterial3D) -> MeshInstance3D:
		var m := MeshInstance3D.new()
		m.mesh = mesh
		m.material_override = mat
		m.position = pos
		_rider.add_child(m)
		return m

	var thigh_mesh := CylinderMesh.new()
	thigh_mesh.height = 0.42
	thigh_mesh.top_radius = 0.06
	thigh_mesh.bottom_radius = 0.06
	thigh_mesh.radial_segments = 8

	var shin_mesh := CylinderMesh.new()
	shin_mesh.height = 0.42
	shin_mesh.top_radius = 0.05
	shin_mesh.bottom_radius = 0.05
	shin_mesh.radial_segments = 8

	var shoe_mesh := BoxMesh.new()
	shoe_mesh.size = Vector3(0.09, 0.03, 0.06)

	_leg_left_thigh = add_leg_part.call(thigh_mesh, Vector3(-0.09, 1.32, 0.06), leg_mat)
	_leg_left_shin = add_leg_part.call(shin_mesh, Vector3(-0.09, 1.04, 0.06), leg_mat)
	add_leg_part.call(shoe_mesh, Vector3(-0.09, 0.88, 0.10), shoe_mat)

	_leg_right_thigh = add_leg_part.call(thigh_mesh, Vector3(0.09, 1.32, 0.06), leg_mat)
	_leg_right_shin = add_leg_part.call(shin_mesh, Vector3(0.09, 1.04, 0.06), leg_mat)
	add_leg_part.call(shoe_mesh, Vector3(0.09, 0.88, 0.10), shoe_mat)
	# --- Collision -----------------------------------------------------------
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	# Увеличим радиус и высоту, чтобы лучше пересекался с рельефом местности
	cap.radius = 0.55
	cap.height = 2.0
	# Поднимем капсулу чуть выше, чтобы底部 был на уровне y=0.5
	cs.shape = cap
	cs.position = Vector3(0, 1.0, 0)
	add_child(cs)


# --- Physics -----------------------------------------------------------------
func _physics_process(delta: float) -> void:
	steer = Input.get_axis("steer_left", "steer_right")

	# Steering: A turns left, D turns right (heading drives facing + motion).
	# The chase camera looks along +Z, so screen-right = world -X, hence the
	# minus sign: increasing `steer` (D) steers the bike to the right.
	heading -= steer * TURN_RATE * delta
	rotation.y = heading
	var fwd := forward_dir()

	# --- Vertical motion -----------------------------------------------------
	# The only thing that takes the bike off the surface is a jump. Otherwise it
	# follows the terrain height every frame, so descents stay smooth. The old
	# code disabled gravity inside a 0.35 m band and then hard-snapped the bike
	# down, which made it "hover then jump" down every slope.
	if airborne:
		velocity.y -= GRAVITY * delta
	elif Input.is_action_just_pressed("jump"):
		airborne = true
		velocity.y = JUMP_VELOCITY
	else:
		velocity.y = 0.0

	# Ride forward along the current heading.
	velocity.x = fwd.x * speed
	velocity.z = fwd.z * speed

	move_and_slide()

	# Surface height under the bike after the move (+ a small ride height).
	var ground_y: float = ground_height.call(global_position.x, global_position.z) + GROUND_OFFSET
	if airborne:
		# Touch down on the way back down.
		if velocity.y <= 0.0 and global_position.y <= ground_y:
			global_position.y = ground_y
			velocity.y = 0.0
			airborne = false
	else:
		# Follow the terrain surface exactly.
		global_position.y = ground_y

	# Align the bike with the terrain (pitch with the grade, roll with the
	# cross-slope) and keep leaning into the turn.
	_update_slope_alignment(delta, fwd)

	# --- Animation -----------------------------------------------------------
	var kmh := speed * 3.6

	# Wheel rotation (roll forward)
	var wheel_circ := 2.0 * PI * WHEEL_RADIUS
	var wheel_delta := (speed * delta) / wheel_circ * TAU
	_wheel_front.rotate_object_local(Vector3(1, 0, 0), wheel_delta)
	_wheel_rear.rotate_object_local(Vector3(1, 0, 0), wheel_delta)

	# Pedal / leg cycle
	_pedal_angle += kmh * PEDAL_RPM_PER_KMH * delta * (TAU / 60.0)

	var left_phase := _pedal_angle
	var right_phase := _pedal_angle + PI

	_leg_left_thigh.rotation = Vector3(sin(left_phase) * 0.9, 0, 0)
	_leg_left_shin.rotation = Vector3(sin(left_phase + 1.1) * 1.3, 0, 0)
	_leg_right_thigh.rotation = Vector3(sin(right_phase) * 0.9, 0, 0)
	_leg_right_shin.rotation = Vector3(sin(right_phase + 1.1) * 1.3, 0, 0)

	_crank_left.rotation = Vector3(deg_to_rad(90), _pedal_angle, 0)
	_crank_right.rotation = Vector3(deg_to_rad(90), _pedal_angle + PI, 0)

	# Subtle body sway side-to-side
	var sway := sin(_pedal_angle) * 0.035
	_rider.position = Vector3(sway, 0.0, 0.0)


# Tilts the body so it hugs the terrain surface: pitches the nose up on a climb
# and down on a descent (from the grade along the forward direction) and rolls
# with the left/right cross-slope. A small steering lean is blended into the
# roll so the original cornering feel is preserved.
func _update_slope_alignment(delta: float, fwd: Vector3) -> void:
	# Local +X (the rider's right) expressed in world space for the current yaw.
	var right := Vector3(fwd.z, 0.0, -fwd.x)
	var px := global_position.x
	var pz := global_position.z

	var h_front: float = ground_height.call(px + fwd.x * SLOPE_PROBE, pz + fwd.z * SLOPE_PROBE)
	var h_back: float = ground_height.call(px - fwd.x * SLOPE_PROBE, pz - fwd.z * SLOPE_PROBE)
	var h_right: float = ground_height.call(px + right.x * SLOPE_PROBE, pz + right.z * SLOPE_PROBE)
	var h_left: float = ground_height.call(px - right.x * SLOPE_PROBE, pz - right.z * SLOPE_PROBE)

	# Slope as rise / run along each axis; atan() turns it into a tilt angle.
	var pitch_slope := (h_front - h_back) / (2.0 * SLOPE_PROBE)
	var roll_slope := (h_right - h_left) / (2.0 * SLOPE_PROBE)

	# Godot's default YXZ Euler order: +rotation.x tips the nose *down*, so a
	# positive grade (climb) becomes a negative pitch.
	var target_pitch := clampf(-atan(pitch_slope), -SLOPE_MAX_TILT, SLOPE_MAX_TILT)
	# +rotation.z lifts the local +X (right) side, matching a higher right slope.
	var target_roll := clampf(atan(roll_slope), -SLOPE_MAX_TILT, SLOPE_MAX_TILT) + steer * LEAN_INTO_TURN

	var t := clampf(delta * SLOPE_ALIGN_SPEED, 0.0, 1.0)
	rotation.x = lerpf(rotation.x, target_pitch, t)
	rotation.z = lerpf(rotation.z, target_roll, t)
