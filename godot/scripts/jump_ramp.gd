extends RefCounted

# Symmetric jump. Both the mesh and the wheel contact use this profile.
const LENGTH := 3.6 # half-length
const WIDTH := 1.65 # half-width including the sloped shoulders
const DECK := 1.13
const HEIGHT := 1.05
var big: bool
var length := LENGTH
var width_scale := 1.
var height := HEIGHT
var center: Vector2
var along: Vector2
var across: Vector2


func _init(point: Vector2, axis: Vector2, high := false) -> void:
	big = high
	if big:
		length = 6.
		width_scale = 1.65
		height = 2.3
	center = point
	along = axis.normalized()
	across = Vector2(along.y, -along.x)


func lift(point: Vector2) -> float:
	var offset := point - center
	var distance := absf(offset.dot(along))
	var lateral := absf(offset.dot(across)) / width_scale
	if distance >= length or lateral >= WIDTH:
		return 0.
	var t := 1. - distance / length
	return height * t * t * (1. - smoothstep(DECK, WIDTH, lateral))


func launch_velocity(before: Vector2, after: Vector2, delta: float) -> float:
	var a := (before - center).dot(along)
	var b := (after - center).dot(along)
	if a * b > 0. or is_zero_approx(a):
		return 0.
	var speed := absf(b - a) / delta
	var crossing := before.lerp(after, a / (a - b))
	if speed < 1.4 or absf((crossing - center).dot(across)) > DECK * width_scale:
		return 0.
	if big:
		return 14.5 + minf(speed * .12, 1.5)
	# A small pop keeps the jump visible even on slow uphill approaches.
	return minf(8., 3.8 + speed * .42)


func build(origin: Vector2, ground: Callable) -> MeshInstance3D:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_smooth_group(-1)
	var rows := 32
	var columns := [-1.65, -1.52, -1.39, -1.26, -1.13, -.99, -.5, 0., .5, .99, 1.13, 1.26, 1.39, 1.52, 1.65]
	var previous := PackedVector3Array()
	for i in rows + 1:
		var row := PackedVector3Array()
		var z := length * (2. * i / rows - 1.)
		for x in columns:
			var p: Vector2 = center + along * z + across * x * width_scale
			var y: float = ground.call(p.x, p.y) + lift(p) + .018
			row.append(Vector3(p.x - origin.x, y, p.y - origin.y))
		if i > 0:
			for j in columns.size() - 1:
				var color := Color("bd7441") if i % 2 else Color("da9051")
				if j < 4 or j >= 10:
					color = Color("75452e")
				elif j == 4 or j == 9:
					color = Color("d3ff52") if i % 4 < 2 else Color("113a41")
				elif i in [15, 16, 17, 18]:
					color = Color("138980")
				if big:
					if j in [4, 9] or i in [8, 9, 15, 16, 17, 18, 24, 25]:
						color = Color("ff4788")
					elif j in [5, 6, 7, 8]:
						color = Color("24475b") if i % 2 else Color("30576a")
				surface.set_color(color)
				for v in [previous[j], previous[j+1], row[j], previous[j+1], row[j+1], row[j]]:
					surface.add_vertex(v)
		previous = row
	surface.generate_normals()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = .95
	surface.set_material(mat)
	var node := MeshInstance3D.new()
	node.name = "JumpRamp"
	node.mesh = surface.commit()
	return node
