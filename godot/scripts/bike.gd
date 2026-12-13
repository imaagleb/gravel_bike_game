extends CharacterBody3D

const Cyclist := preload("res://scripts/cyclist.gd")

const GRAVITY := 24.0
const JUMP_VELOCITY := 7.5
const TURN_RATE := 1.7         # steering speed (rad/s)

# Animation tuning
var cadence := -1.0  # Negative when FTMS cadence is unavailable.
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
var _model: Cyclist


func _ready() -> void:
	floor_max_angle = deg_to_rad(55.0)
	_build_visuals()


# World-space forward direction of the bike (0 rad = +Z).
func forward_dir() -> Vector3:
	return Vector3(sin(heading), 0.0, cos(heading))


# --- Visuals -----------------------------------------------------------------
func _build_visuals() -> void:
	_model = Cyclist.new()
	add_child(_model)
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
	_model.roll(speed * delta / WHEEL_RADIUS)
	var rpm := cadence if cadence >= 0.0 else minf(105.0, speed * 12.0)
	if rpm > 0.0:
		_pedal_angle = fposmod(_pedal_angle + rpm * delta * TAU / 60.0, TAU)
		_model.pose(_pedal_angle)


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
