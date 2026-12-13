extends Node3D

enum { SWALLOW, GULL, HAWK }
const SPAN := [0.65, 1.55, 2.1]
const RATE := [6.8, 2.7, 1.6]
const ALTITUDE := [5., 10., 19.]
const COUNTS := [5, 3, 1]
const PLUMAGE := [Color("182442"), Color("f5f3e8"), Color("78452a")]
const FEATHERS := [Color("293858"), Color("b7c5cf"), Color("976039")]

class Bird extends Node3D:
	var left := MeshInstance3D.new()
	var right := MeshInstance3D.new()
	var altitude := 0.

var _birds: Array[Bird] = []
var _centers: Array[Vector3] = []
var _time := 0.


func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	for kind in COUNTS.size():
		var body := _mesh(kind, 0)
		var left := _mesh(kind, -1)
		var right := _mesh(kind, 1)
		_centers.append(Vector3.INF)
		for i in COUNTS[kind]:
			var bird := Bird.new()
			var torso := MeshInstance3D.new()
			torso.mesh = body
			bird.left.mesh = left
			bird.right.mesh = right
			for part: MeshInstance3D in [torso, bird.left, bird.right]:
				part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				bird.add_child(part)
			add_child(bird)
			_birds.append(bird)


func advance(delta: float, rider: Vector3, forward: Vector3, terrain: WorldGenerator) -> void:
	_time += delta
	var index := 0
	for kind in COUNTS.size():
		var relocate := rider.distance_squared_to(_centers[kind]) > 85. * 85.
		if relocate:
			_centers[kind] = rider + forward * (26. + 12. * kind)
		for i in COUNTS[kind]:
			var bird := _birds[index]
			index += 1
			var phase := _time * [0.72, -0.41, 0.32][kind] as float
			phase += kind * 2.7 - i * .21
			var radius := 14. + kind * 6. + sin(i * 4.) * 2.5
			var p := _centers[kind] + Vector3(sin(phase), 0., cos(phase) * .75) * radius
			var floor_y := maxf(terrain.height_at(p.x, p.z), WorldGenerator.SEA_LEVEL)
			var target: float = floor_y + ALTITUDE[kind] + i * .48 + sin(phase * 3. + i)
			bird.altitude = target if relocate else lerpf(bird.altitude, target, 1. - exp(-delta * 1.8))
			p.y = maxf(floor_y + 2., bird.altitude)
			var dir := Vector3(cos(phase), 0., -.75 * sin(phase))
			if kind == GULL:
				dir = -dir
			var bank := -.32 if kind != GULL else .32
			bird.position = p
			bird.rotation = Vector3(0., atan2(dir.x, dir.z), bank + .13 * sin(phase * 4.))
			var beat: float = _time * RATE[kind] * TAU + i * 2.4
			var glide := smoothstep(-.35, .1, sin(_time * 1.7 + i) + .75 - kind * .7)
			var angle := .13 + .78 * sin(beat) * glide
			bird.left.rotation.z = -angle
			bird.right.rotation.z = angle
			bird.scale = Vector3.ONE * SPAN[kind] * maxf(.001, 1. - smoothstep(59., 85., p.distance_to(rider)))


# Coordinates are fractions of wingspan, with the beak pointing along +Z.
func _mesh(kind: int, side: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var color: Color = PLUMAGE[kind]
	if side == 0:
		var neck := Vector3(0,.035,.15)
		var tail := Vector3(0,0,-.17)
		var ring := [Vector3(.055,0,0), Vector3(0,.065,0), Vector3(-.055,0,0), Vector3(0,-.055,0)]
		for i in 4:
			var a: Vector3 = ring[i]
			var b: Vector3 = ring[(i+1)%4]
			var tint := color if i < 2 else [Color("ecd6bb"), Color.WHITE, Color("c89663")][kind] as Color
			_face(st, neck, a, b, tint)
			_face(st, tail, b, a, tint)
			_face(st, neck + b * .48, neck + a * .48, Vector3(0,.025,.225), Color("e6a23e"))
		for s in [-1.,1.]:
			var tip := -.36 if kind == SWALLOW else -.27
			_face(st, Vector3(0,0,-.09), Vector3(.085*s,0,tip), Vector3(0,0,-.19 if kind == SWALLOW else tip), color)
	else:
		var front := Vector3(0,.02,.08)
		var back := Vector3(0,.02,-.1)
		var wrist := Vector3(.27*side,.045,.112)
		var elbow := Vector3(.27*side,.03,-.12 if kind == HAWK else -.055)
		var feather: Color = FEATHERS[kind]
		_face(st, front, back, wrist, feather)
		_face(st, back, elbow, wrist, feather)
		var count := 5 if kind == HAWK else 1
		for i in count:
			var a := wrist.lerp(elbow, float(i)/count)
			var b := wrist.lerp(elbow, float(i+1)/count)
			var tip := Vector3(.5*side,0,.1 - .06*i if kind == HAWK else -.16)
			_face(st, a, b, tip, Color("252432") if kind == GULL else color)
	st.generate_normals()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	st.set_material(mat)
	return st.commit()


func _face(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, color: Color) -> void:
	st.set_color(color)
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)

