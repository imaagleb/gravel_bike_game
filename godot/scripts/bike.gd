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

var speed := 0.0               # forward speed in m/s (set by game.gd)
var manual_drive := false
var route: RefCounted
var heading := 0.0             # facing angle (radians, 0 = +Z)
var steer := 0.0
var _lane_offset := 0.
var airborne := false          # true while a jump is off the ground
var balance_pitch := 0.0       # relative to the terrain; negative lifts the front
var _pitch_rate := 0.0
var _weight_shift := 0.0
const REAR_AXLE := Vector3(0, WHEEL_RADIUS, -.44)
const FRONT_AXLE := Vector3(0, WHEEL_RADIUS, .64)
const AIR_PIVOT := Vector3(0, .81, .02)
enum Trick { NONE, SPIN, FLIP }
signal trick_landed(title: String)
signal jumped
var trick := Trick.NONE
var air_yaw := 0.
var air_pitch := 0.
var _yaw_speed := 0.
var _flip_speed := 0.
var _stick_ready := false
var balance_side := 0.
var balance_input := 0.
var balance_target := 0.
var balance_time := 0.
var balance_width := .16
var _outside_time := 0.
var _lock_balance := false
var _key_lean := 0.
var _stunt := Node3D.new()
var style_kind := ""
var style_time := 0.0
var style_side := 1.0
var style_duration := .65

# --- Animation state ---------------------------------------------------------
var _pedal_angle := 0.0
var _support := Node3D.new()
var _foot_down := false
var _stop_progress := 0.
var _sole := Transform3D.IDENTITY

# --- Ground height callback (set by game.gd) ----------------------------------
# Returns terrain height at (x, z). Used as a safety net so the bike never
# sinks through the terrain mesh.
var shore_limit: Callable
var at_shore := false
var ramp_launch: Callable
var ground_height: Callable = func(_x: float, _z: float) -> float: return 0.0

# --- Node references ---------------------------------------------------------
var _model: Cyclist
var alpine_style := false
var winter_style := false


func _ready() -> void:
	floor_max_angle = deg_to_rad(55.0)
	_build_visuals()


# World-space forward direction of the bike (0 rad = +Z).
func forward_dir() -> Vector3:
	return Vector3(sin(heading), 0.0, cos(heading))


# --- Visuals -----------------------------------------------------------------
func _build_visuals() -> void:
	_model = Cyclist.new()
	_model.alpine_style = alpine_style
	_model.winter_style = winter_style
	add_child(_stunt)
	_stunt.add_child(_support)
	_support.add_child(_model)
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
	if route != null and route.active:
		route.advance(speed, delta)
		follow_route(delta)
		_animate_drive(speed * delta, delta)
		return
	steer = RideControls.steering()

	# Steering: A turns left, D turns right (heading drives facing + motion).
	# The chase camera looks along +Z, so screen-right = world -X, hence the
	# minus sign: increasing `steer` (D) steers the bike to the right.
	# Less steering authority when the front wheel is unloaded or in flight.
	var grip := 1. - .32 * smoothstep(.08, .6, -balance_pitch)
	if not airborne and not Input.is_action_just_pressed("jump"):
		var steering_authority := smoothstep(0., 1.2, speed)
		if at_shore:
			steering_authority = maxf(.8, steering_authority)
		heading -= steer * TURN_RATE * grip * steering_authority * delta
	rotation.y = heading
	var fwd := forward_dir()

	# --- Vertical motion -----------------------------------------------------
	if airborne:
		velocity.y -= GRAVITY * delta
	elif Input.is_action_just_pressed("jump"):
		airborne = true
		velocity.y = JUMP_VELOCITY
		jumped.emit()
	else:
		velocity.y = 0.0

	# Ride forward along the current heading.
	velocity.x = fwd.x * speed
	velocity.z = fwd.z * speed

	var previous := global_position
	move_and_slide()
	if shore_limit.is_valid():
		var limited: Vector3 = shore_limit.call(previous, global_position)
		at_shore = limited != global_position or (at_shore and previous.x == global_position.x and previous.z == global_position.z)
		if at_shore:
			speed = 0.
			cadence = 0.
			velocity.x = 0.
			velocity.z = 0.
		global_position = limited
	if not airborne and ramp_launch.is_valid():
		var impulse: float = ramp_launch.call(previous, global_position, delta)
		if impulse > 0.:
			velocity.y = impulse
			airborne = true


	# Surface height under the bike after the move (+ a small ride height).
	var ground_y: float = ground_height.call(global_position.x, global_position.z) + GROUND_OFFSET
	if airborne:
		# Touch down on the way back down.
		if velocity.y <= 0.0 and global_position.y <= ground_y:
			global_position.y = ground_y
			velocity.y = 0.0
			airborne = false
			_land_rotation()
			_clear_trick()
	else:
		# Follow the terrain surface exactly.
		global_position.y = ground_y

	# Align the bike with the terrain (pitch with the grade, roll with the
	# cross-slope) and keep leaning into the turn.
	if airborne:
		_update_trick(delta)
	_update_slope_alignment(delta, fwd)
	_update_balance(delta, global_position.y - ground_y)

	# --- Animation -----------------------------------------------------------
	_animate_drive(Vector2(global_position.x - previous.x, global_position.z - previous.z).length(), delta)


func follow_route(delta: float, rolling := false) -> void:
	var d: float = route.distance
	var point: Vector2 = route.at(d)
	var tangent: Vector2 = (route.at(d + 2.) - route.at(d - 2.)).normalized()
	var ahead: Vector2 = (route.at(d + 8.) - point).normalized()
	# Follow the coastline while allowing the rider to steer across the road.
	if d == 0.:
		_lane_offset = 0.
		if rolling:
			var offset := Vector2(global_position.x, global_position.z) - point
			_lane_offset = clampf(offset.dot(Vector2(-tangent.y, tangent.x)), -2., 2.)
	var previous := _lane_offset
	steer = RideControls.steering()
	var travel := speed * delta
	_lane_offset = clampf(previous + steer * travel * .35, -2., 2.)
	point += Vector2(-tangent.y, tangent.x) * _lane_offset
	heading = atan2(tangent.x, tangent.y) - atan2(_lane_offset - previous, maxf(travel, .001))
	rotation.y = heading
	steer = clampf(steer + tangent.angle_to(ahead) * speed * .42, -1., 1.)
	global_position = Vector3(point.x, ground_height.call(point.x, point.y) + GROUND_OFFSET, point.y)
	_update_slope_alignment(delta, forward_dir())


func on_front_wheel() -> bool:
	# Ignore the tiny residual pitch as the damped balance settles.
	return not airborne and balance_pitch > .005


func _animate_drive(metres: float, delta: float) -> void:
	_model.roll(metres / WHEEL_RADIUS)
	# Separate thresholds prevent cadence/speed jitter from lifting the foot.
	_foot_down = not airborne and cadence <= 0. and speed < (.38 if _foot_down else .12)
	_stop_progress = move_toward(_stop_progress, 1. if _foot_down else 0.,
		delta / (.43 if _foot_down else .24))
	var support := smoothstep(0., 1., _stop_progress)
	_support.rotation.z = -.16 * support
	var rpm := cadence if cadence >= 0.0 else minf(105.0, speed * 12.0)
	if rpm > 0.0 and not on_front_wheel() and style_kind != "Crankflip":
		_pedal_angle = fposmod(_pedal_angle + rpm * (1. - support) * delta * TAU / 60.0, TAU)
	if support > 0. and not airborne:
		var contact := to_global(Vector3(.41, 0., .08))
		contact.y = ground_height.call(contact.x, contact.z)
		_sole = _model.global_transform.affine_inverse() * Transform3D(global_basis, contact)
	_model.pose(_pedal_angle, _weight_shift, support, _sole)


func reset_balance() -> void:
	_clear_trick()
	balance_pitch = 0.
	balance_side = 0.
	_lock_balance = false
	_key_lean = 0.
	_pitch_rate = 0.
	_weight_shift = 0.
	_model.transform = Transform3D.IDENTITY


func _clear_trick() -> void:
	style_kind = ""
	style_time = 0.0
	_model.set_air_style(0., 0.)
	trick = Trick.NONE
	air_yaw = 0.
	air_pitch = 0.
	_yaw_speed = 0.
	_flip_speed = 0.
	_stick_ready = false
	_stunt.transform = Transform3D.IDENTITY


func _land_rotation() -> void:
	if not style_kind.is_empty():
		if style_time >= style_duration:
			trick_landed.emit(style_kind)
		else:
			speed *= .8
			trick_landed.emit("Незавершённый " + style_kind)
		return
	if trick == Trick.NONE:
		return
	heading = wrapf(heading + air_yaw, -PI, PI)
	rotation.y = heading
	if absf(wrapf(air_pitch,-PI,PI)) > .78:
		speed *= .35
		trick_landed.emit("Жёсткая посадка")
		return
	# Sideways landings scrub speed. Never snap yaw to a complete turn.
	speed *= 1. - .55 * absf(sin(air_yaw))
	if maxf(absf(air_yaw),absf(air_pitch)) > .5:
		trick_landed.emit(rotation_text())


func rotation_text() -> String:
	var parts := PackedStringArray()
	if absf(air_yaw) > .01:
		parts.append("%d°" % roundi(rad_to_deg(absf(air_yaw))))
	if absf(air_pitch) > .01:
		parts.append(("Бэкфлип " if air_pitch < 0. else "Фронтфлип ") + "%d°" % roundi(rad_to_deg(absf(air_pitch))))
	return "  ·  ".join(parts)


func _update_trick(delta: float) -> void:
	if trick == Trick.NONE and style_kind.is_empty():
		if Input.is_action_just_pressed("moto_whip"):
			style_kind = "Moto Whip"
			style_duration = .65
		elif Input.is_action_just_pressed("x_up"):
			style_kind = "X-Up"
			style_duration = .72
		elif Input.is_action_just_pressed("no_hand"):
			style_kind = "No Hander"
			style_duration = .68
		elif Input.is_action_just_pressed("can_can"):
			style_kind = "Can Can"
			style_duration = .70
		elif Input.is_action_just_pressed("no_foot"):
			style_kind = "No Foot"
			style_duration = .64
		elif Input.is_action_just_pressed("crankflip"):
			style_kind = "Crankflip"
			style_duration = .70
		if not style_kind.is_empty():
			style_side = -1. if steer < -.1 else 1.
	if not style_kind.is_empty():
		style_time = minf(style_time + delta, style_duration)
		var amount := sin(PI * style_time / style_duration)
		var phase := style_time / style_duration
		var release := smoothstep(0., .30, phase) * (1. - smoothstep(.60, 1., phase)) if style_kind == "No Hander" else 0.
		var feet := style_kind if style_kind in ["Can Can", "No Foot", "Crankflip"] else ""
		var foot_release := smoothstep(0., .22, phase) * (1. - smoothstep(.78, 1., phase)) if not feet.is_empty() else 0.
		var crank_turn := -TAU * smoothstep(.24, .76, phase) if feet == "Crankflip" else 0.
		_model.set_air_style(style_side * amount * .85 if style_kind == "Moto Whip" else 0., style_side * amount * PI if style_kind == "X-Up" else 0., release, feet, foot_release, style_side, crank_turn)
		return
	var stick := Input.get_axis("stick_back", "stick_forward")
	# A held throttle must not start a frontflip at takeoff.
	if not manual_drive or stick <= .05 or Input.is_action_pressed("balance_mode"):
		_stick_ready = true
	var pitch := Input.get_axis("lean_back","lean_forward")
	if _stick_ready:
		pitch = clampf(pitch + stick,-1.,1.)
	_yaw_speed = move_toward(_yaw_speed, -steer * 11., 95. * delta)
	_flip_speed = move_toward(_flip_speed, pitch * 7., 60. * delta)
	if trick == Trick.NONE and is_zero_approx(_yaw_speed) and is_zero_approx(_flip_speed):
		return
	air_yaw += _yaw_speed * delta
	air_pitch += _flip_speed * delta
	trick = Trick.FLIP if absf(air_pitch) > .01 else Trick.SPIN
	var spin := Basis(Vector3.UP,air_yaw) * Basis(Vector3.RIGHT,air_pitch)
	_stunt.transform = Transform3D(spin, AIR_PIVOT - spin * AIR_PIVOT)


func _balance_lean(delta: float) -> float:
	var key := Input.get_axis("lean_back","lean_forward")
	_key_lean = move_toward(_key_lean,key,1.65*delta)
	var stick := Input.get_axis("stick_back","stick_forward")
	if manual_drive and not Input.is_action_pressed("balance_mode"):
		stick = 0.
	balance_input = clampf(_key_lean + stick,-1.,1.)
	if airborne or speed < 1. or absf(balance_input) < .08:
		balance_side = 0.
		_lock_balance = false
		return 0.
	if _lock_balance:
		return 0.
	if balance_side == 0.:
		if absf(balance_input) < .38:
			return 0.
		balance_side = signf(balance_input)
		balance_time = 0.
		_outside_time = 0.
	balance_time += delta
	var t := balance_time
	balance_width = lerpf(.17,.09,smoothstep(1.,12.,t))
	balance_target = balance_side * (.62 + .15*sin(2.2*t) + .065*sin(4.3*t))
	var error := (balance_input - balance_target) * balance_side
	if absf(error) > balance_width:
		_outside_time += delta
	else:
		_outside_time = maxf(0.,_outside_time - 2.*delta)
	if _outside_time > .34 and t > .65:
		_lock_balance = true
		balance_side = 0.
		trick_landed.emit("Баланс потерян")
		return 0.
	return balance_side * clampf(.77 + error,.15,1.)

func _update_balance(delta: float, clearance: float) -> void:
	var input := _balance_lean(delta)
	_weight_shift = move_toward(_weight_shift, input, 5. * delta)
	# A damped pitch response lets the player modulate the lift with the stick.
	# At walking speed the bike settles back onto both wheels.
	var limit := .38 if input > 0. else .71
	var target := input * limit * smoothstep(.3, 1.5, speed)
	var response := 9.
	if airborne:
		target = input * .98
		response = 12.
	var error := balance_pitch - target
	var rate := _pitch_rate + response * error
	var decay := exp(-response * delta)
	balance_pitch = target + (error + rate * delta) * decay
	_pitch_rate = (_pitch_rate - response * rate * delta) * decay

	# Rotate around the loaded hub on the ground, and around the rider/bike
	# centre of mass once there is room for the lower wheel to swing through.
	var pivot := REAR_AXLE if balance_pitch < 0. else FRONT_AXLE
	pivot = pivot.lerp(AIR_PIVOT, smoothstep(0., .9, clearance))
	var tilt := Basis(Vector3.RIGHT, balance_pitch)
	_model.transform = Transform3D(tilt, pivot - tilt * pivot)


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
	if airborne:
		target_pitch = clampf(-atan2(velocity.y, maxf(speed, 4.)), -.35, .35)
	var lean := steer * LEAN_INTO_TURN * smoothstep(0., 1., speed) if trick == Trick.NONE else 0.
	var target_roll := clampf(atan(roll_slope), -SLOPE_MAX_TILT, SLOPE_MAX_TILT) + lean

	var t := clampf(delta * SLOPE_ALIGN_SPEED, 0.0, 1.0)
	rotation.x = lerpf(rotation.x, target_pitch, t)
	rotation.z = lerpf(rotation.z, target_roll, t)
