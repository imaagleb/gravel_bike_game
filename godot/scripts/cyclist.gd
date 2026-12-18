extends Node3D

# Bike space: +Z forward, Y up. Lengths in metres.
const BB := Vector3(0, .315, 0)
const INK := "172138"
const RUBBER := "101522"
const ICE := "edf6ed"
const JADE := "009c92"
const DARK := "006371"
const LIME := "d3ff52"
const SKIN := "c9825f"
const ALLOY := "84919e"
const SIDES := [-1, 1]

var rig := Skeleton3D.new()
var wheels: Array[Node3D] = []
var bones := {}
var transforms := {}
var materials := {}
var cockpit := false
var alpine_style := false
var winter_style := false
const ALPINE_PALETTE := {"172138":"222a36","101522":"20242a","edf6ed":"e8edf2","009c92":"487fff","006371":"284d91","d3ff52":"a4c6ff","c9825f":"d5a080","84919e":"a2adb8","183959":"243e60","b68552":"b99a72"}
var frame_root := Node3D.new()
var steering_root := Node3D.new()
const STEER_PIVOT := Vector3(0, .924, .44)
var whip_basis := Basis.IDENTITY
var no_hand_amount := 0.0
var foot_style := ""
var foot_amount := 0.0
var foot_side := 1.0
var crank_offset := 0.0


func _ready() -> void:
	_frame()
	rig.name = "Rider"
	add_child(rig)
	_body()
	for side in SIDES:
		_limbs(side)
	pose(0.0)


func _part(parent: Node3D, mesh: Mesh, color: String, pos: Vector3) -> MeshInstance3D:
	if not materials.has(color):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(ALPINE_PALETTE.get(color,color) if not winter_style else color)
		mat.roughness = .32 if color in [ALLOY, ICE, JADE] else .72
		mat.metallic = .65 if color == ALLOY else 0.0
		if alpine_style:
			mat.roughness = .42 if color == ALLOY else .78
		materials[color] = mat
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = materials[color]
	node.position = pos
	parent.add_child(node)
	return node


func _oval(parent: Node3D, pos: Vector3, radii: Vector3, color: String) -> Node3D:
	var mesh := SphereMesh.new()
	mesh.radial_segments = 20
	mesh.rings = 12
	var node := _part(parent, mesh, color, pos)
	node.scale = radii * 2.0
	return node


func _axis(direction: Vector3) -> Basis:
	var y := direction.normalized()
	var ref := Vector3.RIGHT if absf(y.x) < .95 else Vector3.UP
	var z := ref.cross(y).normalized()
	return Basis(y.cross(z), y, z)


func _tube(parent: Node3D, a: Vector3, b: Vector3, r: float, color: String, end := -1.0) -> Node3D:
	var mesh := CylinderMesh.new()
	mesh.radial_segments = 16
	mesh.height = a.distance_to(b)
	mesh.bottom_radius = r
	mesh.top_radius = r if end < 0 else end
	var node := _part(parent, mesh, color, (a + b) * .5)
	node.basis = _axis(b - a)
	return node


func _band(parent: Node3D, a: float, b: float, r: float, end: float, color: String, depth := 1.0) -> void:
	var node := _tube(parent, Vector3.UP * a, Vector3.UP * b, r, color, end)
	node.scale.z = depth


func _wheel(z: float) -> void:
	var hub := Node3D.new()
	frame_root.add_child(hub)
	hub.position = Vector3(0, .34, z)
	wheels.append(hub)
	for i in 3:
		var ring := TorusMesh.new()
		ring.outer_radius = [.34, .322, .305][i]
		ring.inner_radius = [.295, .297, .279][i]
		ring.rings = 48
		ring.ring_segments = 8
		var tyre := _part(hub, ring, [RUBBER, "b68552", INK][i], Vector3.ZERO)
		tyre.rotation.z = PI / 2
		if winter_style and i == 0:
			tyre.scale.y = 1.65
	_tube(hub, Vector3.LEFT * .06, Vector3.RIGHT * .06, .024, ALLOY)
	# Brake rotor and hub flange rotate with the wheel.
	var rotor := TorusMesh.new()
	rotor.outer_radius = .076
	rotor.inner_radius = .056
	rotor.rings = 32
	rotor.ring_segments = 5
	var disc := _part(hub,rotor,ALLOY,Vector3(-.052,0,0))
	disc.rotation.z = PI/2
	for i in 6:
		var tip := Vector3.UP.rotated(Vector3.RIGHT,TAU*i/6.)*.064
		_tube(hub,Vector3(-.052,0,0),tip+Vector3(-.052,0,0),.003,ALLOY)
	for i in 24:
		var tip := Vector3.UP.rotated(Vector3.RIGHT, TAU * i / 24) * .289
		_tube(hub, Vector3.RIGHT * (.032 if i % 2 else -.032), tip, .0017, ALLOY)


func _frame() -> void:
	add_child(frame_root)
	frame_root.add_child(steering_root)
	_wheel(-.44)
	_wheel(.64)
	wheels[1].reparent(steering_root, false)
	var seat := Vector3(0, .79, -.128)
	var head := Vector3(0, .86, .455)
	_tube(frame_root, BB, seat, .021, JADE)
	_tube(frame_root, seat, head, .019, JADE)
	_tube(frame_root, BB, Vector3(0, .731, .495), .036, DARK, .028)
	_tube(frame_root, Vector3(0, .715, .5), Vector3(0, .924, .44), .028, JADE)
	_tube(frame_root, seat, Vector3(0, .979, -.18), .016, INK)
	_oval(frame_root, Vector3(0, .978, -.161), Vector3(.085, .026, .142), RUBBER)
	_tube(steering_root, Vector3(0, .924, .44), Vector3(0, .94, .535), .018, INK)
	_tube(steering_root, Vector3(-.21, .94, .535), Vector3(.21, .94, .535), .014, INK)
	_tube(frame_root, BB + Vector3.LEFT * .074, BB + Vector3.RIGHT * .074, .019, ALLOY)
	_tube(frame_root, BB + Vector3.LEFT * .059, BB + Vector3.LEFT * .065, .092, INK)
	if not winter_style:
		var bottle := _tube(frame_root,Vector3(0,.47,.12),Vector3(0,.64,.27),.036,ICE)
		_tube(frame_root,Vector3(0,.64,.27),Vector3(0,.67,.297),.025,DARK)
		for side in SIDES:
			_tube(steering_root,Vector3(.21*side,.952,.59),Vector3(.21*side,.865,.64),.012,ALLOY)
	# Rear cassette: concentric sprocket silhouettes on the existing axle.
	for i in range(7):
		var x := -.045 - i*.003
		_tube(frame_root,Vector3(x,.34,-.44),Vector3(x-.002,.34,-.44),.048-i*.0035,ALLOY)
	for side in SIDES:
		var rear := Vector3(.054 * side, .34, -.44)
		_tube(frame_root, rear, BB, .014, DARK)
		_tube(frame_root, rear, seat, .012, JADE)
		_tube(steering_root, Vector3(.048 * side, .34, .64), Vector3(.03 * side, .724, .5), .012, JADE, .024)
		var bar := Vector3(.21 * side, .94, .535)
		for offset in [Vector3(0, .014, .075), Vector3(0, -.065, .1), Vector3(0, -.12, .06), Vector3(0, -.12, -.036)]:
			var next: Vector3 = Vector3(.21 * side, .94, .535) + offset
			_tube(steering_root, bar, next, .017, RUBBER)
			bar = next
		_tube(frame_root, Vector3(-.062, .34 + .027 * side, -.44), Vector3(-.062, .315 + .09 * side, 0), .004, ALLOY)


func _bone(key: String, parent := "") -> Node3D:
	var id := rig.add_bone(key)
	bones[key] = id
	if parent != "":
		rig.set_bone_parent(id, bones[parent])
	var attachment := BoneAttachment3D.new()
	rig.add_child(attachment)
	attachment.bone_idx = id
	return attachment


func _body() -> void:
	var pelvis := _bone("Hips")
	_oval(pelvis, Vector3(0, .002, -.02), Vector3(.164, .108, .141), INK)
	var jersey := _bone("Spine", "Hips")
	_band(jersey, .015, .141, .156, .134, INK, .79)
	_band(jersey, .136, .175, .142, .14, DARK, .82)
	_band(jersey, .175, .39, .14, .184, JADE, .79)
	_band(jersey, .39, .425, .184, .19, LIME, .79)
	_band(jersey, .425, .524, .19, .168, DARK, .79)
	_oval(jersey, Vector3(0, .51, 0), Vector3(.18, .076, .125), DARK)
	_band(jersey, .177, .246, .145, .16, DARK, .8)
	_band(jersey, .246, .254, .16, .161, ICE, .8)
	var bib := BoxMesh.new()
	bib.size = Vector3(.166, .1, .008)
	var panel := _part(jersey, bib, ICE, Vector3(0, .326, -.136))
	panel.rotation.x = -.16
	var number := Label3D.new()
	number.text = "GL"
	number.font_size = 64
	number.pixel_size = .00155
	number.outline_size = 0
	number.modulate = Color(INK)
	number.rotation.y = PI
	number.position.z = -.006
	panel.add_child(number)
	if not winter_style:
		for side in SIDES:
			var pocket := BoxMesh.new()
			pocket.size = Vector3(.075,.085,.018)
			_part(jersey,pocket,DARK,Vector3(.048*side,.19,-.12))
	_tube(jersey, Vector3(0, .51, 0), Vector3(0, .65, -.044), .071, SKIN)
	var head := _bone("Head", "Spine")
	_oval(head, Vector3.ZERO, Vector3(.096, .126, .105), SKIN)
	_oval(head, Vector3(0, -.004, .102), Vector3(.018, .029, .023), SKIN)
	_oval(head, Vector3(0, .022, .064), Vector3(.105, .031, .056), "183959")
	_oval(head, Vector3(0, .018, -.047), Vector3(.102, .09, .086), "372538")
	_oval(head, Vector3(0, .076, -.01), Vector3(.119, .077, .143), INK)
	for i in range(-2, 3):
		_oval(head, Vector3(.046 * i, .117 - .01 * i * i, -.015), Vector3(.027, .046, .142 - .012 * i * i), INK if i else JADE)
	if not winter_style:
		for i in [-1,0,1]:
			_oval(head,Vector3(.052*i,.163-.012*absf(i),.015),Vector3(.012,.009,.048),RUBBER)
	for side in SIDES:
		var buckle := Vector3(.098 * side, -.052, .006)
		_tube(head, Vector3(.115 * side, .065, -.064), buckle, .008, INK)
		_tube(head, buckle, Vector3(.035 * side, -.107, .042), .008, INK)
		_oval(head, Vector3(.092 * side, -.01, -.008), Vector3(.018, .03, .019), SKIN)


func _limbs(side: int) -> void:
	var s := str(side)
	var arm := _bone("Arm" + s, "Spine")
	_oval(arm, Vector3.ZERO, Vector3(.076, .082, .079), DARK)
	_band(arm, 0, .144, .076, .063, DARK)
	_band(arm, .144, .171, .063, .061, LIME)
	_band(arm, .171, .32, .06, .044, SKIN)
	var forearm := _bone("Forearm" + s, "Arm" + s)
	_oval(forearm, Vector3.ZERO, Vector3(.045, .045, .045), SKIN)
	_band(forearm, 0, .07, .044, .049, SKIN)
	_band(forearm, .07, .294, .049, .029, SKIN)
	_oval(forearm, Vector3.UP * .3, Vector3(.038, .052, .043), INK)
	# Glove and thumb wrap around the existing hood contact point.
	_oval(forearm, Vector3(-.027 * side, .306, .018), Vector3(.017, .032, .019), INK)
	_oval(forearm, Vector3(0, .267, 0), Vector3(.031, .017, .031), DARK)
	var thigh := _bone("Thigh" + s, "Hips")
	_band(thigh, 0, .255, .09, .081, INK, 1.15)
	_band(thigh, .255, .277, .081, .079, JADE, 1.15)
	_band(thigh, .277, .303, .079, .077, INK, 1.15)
	_band(thigh, .303, .435, .076, .055, SKIN, 1.1)
	var shin := _bone("Shin" + s, "Thigh" + s)
	_oval(shin, Vector3.ZERO, Vector3(.056, .064, .061), SKIN)
	_band(shin, 0, .126, .054, .061, SKIN)
	_band(shin, .126, .261, .061, .041, SKIN)
	_band(shin, .261, .285, .044, .043, LIME)
	_band(shin, .285, .435, .043, .033, ICE)
	var foot := _bone("Shoe" + s, "Shin" + s)
	_oval(foot, Vector3(0, -.048, .058), Vector3(.047, .044, .124), ICE)
	_oval(foot, Vector3(0, -.085, .058), Vector3(.049, .014, .127), INK)
	_oval(foot, Vector3(0, -.026, .071), Vector3(.052, .037, .017), DARK)
	var crank := _bone("Crank" + s)
	_band(crank, 0, .175, .019, .012, ALLOY)
	var pedal := _bone("Pedal" + s, "Crank" + s)
	_tube(pedal, Vector3.ZERO, Vector3(.078 * side, 0, 0), .012, INK)


# Store bone poses in parent space while solving joint locations in bike space.
func _place(key: String, origin: Vector3, basis := Basis.IDENTITY) -> void:
	var id: int = bones[key]
	var parent := rig.get_bone_parent(id)
	var t := Transform3D(basis, origin)
	transforms[id] = t
	if parent >= 0:
		t = transforms[parent].affine_inverse() * t
	rig.set_bone_pose(id, t)


func _joint(a: Vector3, b: Vector3, pole: Vector3, upper: float, lower: float) -> Vector3:
	var distance := a.distance_to(b)
	if distance < .0001:
		return a + pole.normalized() * upper
	var axis := (b - a) / distance
	var d := clampf(distance, absf(upper - lower) + .0001, upper + lower - .0001)
	var along := (upper * upper - lower * lower + d * d) / (2 * d)
	return a + axis * along + pole.slide(axis).normalized() * sqrt(maxf(0, upper * upper - along * along))


func pose(angle: float, shift := 0., support := 0., sole := Transform3D.IDENTITY) -> void:
	var push := maxf(0., shift)
	var hips := Vector3(.011 * sin(angle), 1.073 + .02 * push, -.184 + .02 * shift + .067 * push)
	var spine := _axis(Vector3(.026 * sin(angle), .36 - .068 * push, .418 + .05 * push))
	# Slide off the nose of the saddle and keep the torso above the frame.
	hips = hips.lerp(Vector3(.025, .925, .045), support)
	spine = spine.slerp(_axis(Vector3(-.085, .48, .27)), support)
	_place("Hips", hips)
	_place("Spine", hips, spine)
	_place("Head", hips + spine * Vector3(0, .706, -.091), Basis(Vector3.RIGHT, -rotation.x * .56))
	for side in SIDES:
		var s := str(side)
		var shoulder := hips + spine * Vector3(.162 * side, .498, 0)
		var grip := frame_root.transform * (steering_root.transform * Vector3(.21 * side, .962, .596))
		if no_hand_amount > 0.0:
			# Open both arms sideways and slightly forward, within anatomical reach.
			var released := shoulder + Vector3(.49 * side, -.12, .23)
			grip = grip.lerp(released, no_hand_amount)
		var pole := Vector3(.32 * side, 0, -1).lerp(Vector3(0, -1, .2), no_hand_amount)
		var elbow := _joint(shoulder, grip, pole, .32, .30)
		_place("Arm" + s, shoulder, _axis(elbow - shoulder))
		_place("Forearm" + s, elbow, _axis(grip - elbow))
		var base_phase := angle + (PI if side < 0 else 0.0)
		var phase := base_phase + crank_offset
		var axle := BB + Vector3(.072 * side, 0, 0)
		var crank := Basis(Vector3.RIGHT, phase)
		var pedal := axle + crank.y * .175
		_place("Crank" + s, frame_root.transform * axle, whip_basis * crank)
		_place("Pedal" + s, frame_root.transform * pedal, whip_basis)
		var shoe := Basis(Vector3.RIGHT, .12 - .12 * cos(phase))
		var ankle := frame_root.transform * (pedal + Vector3(.045 * side, 0, 0) - shoe * Vector3(0, -.111, .093))
		shoe = whip_basis * shoe
		if foot_amount > 0.:
			var target := ankle
			if foot_style == "No Foot":
				target = Vector3(.43 * side, .57, .10)
			elif foot_style == "Can Can" and side == -foot_side:
				target = Vector3(.34 * foot_side, .98, .30)
			elif foot_style == "Crankflip":
				var rest_crank := Basis(Vector3.RIGHT, base_phase)
				var rest_shoe := Basis(Vector3.RIGHT, .12 - .12 * cos(base_phase))
				var rest_ankle := axle + rest_crank.y * .175 + Vector3(.045 * side, 0, 0) - rest_shoe * Vector3(0, -.111, .093)
				target = rest_ankle + Vector3(.13 * side, .19, 0)
				ankle = rest_ankle
				shoe = rest_shoe
			ankle = ankle.lerp(target, foot_amount)
		if side == 1 and support > 0.:
			# The sole is centered 10.2 cm below and 5.8 cm ahead of the ankle.
			var planted := sole * Vector3(0., .102, -.058)
			ankle = ankle.lerp(planted, support)
			ankle += Vector3(.085, .055, 0.) * sin(PI * support)
			shoe = shoe.slerp(sole.basis, support)
		var hip := hips + Vector3(.096 * side, 0, 0)
		var knee := _joint(hip, ankle, Vector3(.045 * side, 0, 1), .435, .435)
		_place("Thigh" + s, hip, _axis(knee - hip))
		_place("Shin" + s, knee, _axis(ankle - knee))
		_place("Shoe" + s, ankle, shoe)


func roll(angle: float) -> void:
	for wheel in wheels:
		wheel.rotate_x(angle)


func set_cockpit(enabled: bool) -> void:
	cockpit = enabled
	for attachment in rig.get_children():
		var bone := rig.get_bone_name(attachment.bone_idx)
		if bone.begins_with("Crank") or bone.begins_with("Pedal"):
			continue
		var is_arm := bone.begins_with("Arm") or bone.begins_with("Forearm")
		var hide_body := enabled and not is_arm
		for part in attachment.get_children():
			if part is MeshInstance3D:
				part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if hide_body else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
				part.transparency = 0.45 if enabled and is_arm else 0.0
			for detail in part.get_children():
				detail.visible = not hide_body


func set_air_style(whip: float, xup: float, no_hand: float = 0.0, feet: String = "", release_feet: float = 0.0, side: float = 1.0, crank_turn: float = 0.0) -> void:
	foot_style = feet
	foot_amount = clampf(release_feet, 0., 1.)
	foot_side = side
	crank_offset = crank_turn
	no_hand_amount = clampf(no_hand, 0., 1.)
	whip_basis = Basis(Vector3.UP, whip) * Basis(Vector3.FORWARD, whip * .28)
	frame_root.transform = Transform3D(whip_basis, STEER_PIVOT - whip_basis * STEER_PIVOT)
	var turn := Basis(Vector3(.0, .94, -.34).normalized(), xup)
	steering_root.transform = Transform3D(turn, STEER_PIVOT - turn * STEER_PIVOT)
