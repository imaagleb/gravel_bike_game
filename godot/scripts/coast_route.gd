extends RefCounted

const COURSES := [
	# Name, moving minutes, road sequence, start fraction on first road.
	["Вдоль моря", 30, [], 0.],
	["Фермерский круг", 20, [1, 2], .47],
	["Южные виражи", 22, [0, 1], .3],
	["Два моста", 25, [0, 2], .88],
	["Восьмёрка", 27, [0, 1, 2, 1], .52],
	["Большой тур", 30, [2, 0, 1, 2, 0, 1], .75],
	# Name, minutes, centre, radii, bends, climbs, peak grade, base height.
	["Тихая заводь", 20, Vector2(360,1180), Vector2(310,213), 3, 1, .014, 1.],
	["Берёзовый мыс", 22, Vector2(-619,1130), Vector2(235,245), 4, 2, .018, 2.],
	["Лесная поляна", 24, Vector2(-1250,1120), Vector2(255,168), 5, 2, .021, 1.],
	["Южное озеро", 27, Vector2(-245,-1250), Vector2(292,245), 3, 2, .024, 1.],
	["Песчаная дуга", 30, Vector2(-1220,-398), Vector2(375,165), 4, 3, .027, 1.],
	["Дюны запада", 20, Vector2(-975,-1110), Vector2(290,199), 4, 2, .082, 2.],
	["Три вершины", 22, Vector2(375,-1240), Vector2(192,285), 5, 3, .092, 2.],
	["Каменный лог", 25, Vector2(960,-1016), Vector2(238,172), 4, 2, .085, 1.],
	["Северный склон", 28, Vector2(1326,706), Vector2(306,180), 3, 2, .095, -6.5],
	["Восточный пик", 30, Vector2(1358,-414), Vector2(301,318), 5, 2, .105, -5.],
]
const GROUPS := [[0, 6, 7, 8, 9, 10], [1, 2, 3, 4, 5], [11, 12, 13, 14, 15]]
const LEVELS := ["Лёгкие", "Средние", "Сложные"]
const COLORS := [Color("55e4cb"), Color("ffca74"), Color("ff9078")]
const START_RADIUS := 2.8
var starts := PackedVector2Array()
var waypoint := -1
var _direction := 1.
var _entry := 0.
const TrainingLoop := preload("res://scripts/training_loop.gd")
var tracks := {}
var _cells := {}
var _profiles := {}
var _profile_index := -1
var _sample_index := 1
var _gain := 0.
var _peak := 0.
var _last_height := 0.
var selected := 0
var duration := 1800.
var title := "Вдоль моря"
var _world: Node3D
const SAMPLES := 4096
const INSET := 34.
var points := PackedVector2Array()
var lengths := PackedFloat64Array()
var length := 0.
var active := false
var elapsed := 0.
var distance := 0.


func _init(world: Node3D) -> void:
	_world = world
	for i in range(6, COURSES.size()):
		var spec: Array = COURSES[i]
		var track := TrainingLoop.new(spec[2], spec[3], spec[4], spec[5], spec[6], spec[7], i >= 13)
		tracks[i] = track
		# Index nearby loops once, including the shoulders. The map can
		# read this index from its tile worker without mutating it.
		for p in track.points:
			var cell := Vector2i((p / 64.).floor())
			for x in range(-1, 2):
				for y in range(-1, 2):
					var key := cell + Vector2i(x, y)
					if not _cells.has(key):
						_cells[key] = []
					if not _cells[key].has(track):
						_cells[key].append(track)
	select(0)


func road_sample(p: Vector2) -> Vector2:
	var result := Vector2(1000., 0.)
	var nearby = _cells.get(Vector2i((p / 64.).floor()))
	if nearby != null:
		for track: TrainingLoop in nearby:
			var sample := track.sample(p)
			if sample.x < result.x:
				result = sample
	return result


func prepare_starts() -> void:
	if not starts.is_empty():
		return
	var current := selected
	for index in COURSES.size():
		select(index)
		starts.append(points[0])
	select(current)


func level(index := -1) -> int:
	for i in GROUPS.size():
		if (selected if index < 0 else index) in GROUPS[i]:
			return i
	return 0


func profile() -> Vector2:
	if _profiles.has(selected):
		return _profiles[selected]
	# Keep the original two-metre sampling interval, spread across frames.
	var deadline := Time.get_ticks_usec() + 2000
	if _profile_index != selected:
		_profile_index = selected
		_sample_index = 1
		_gain = 0.
		_peak = 0.
		_last_height = _world.riding_height(points[0].x, points[0].y)
	while _sample_index <= ceili(length / 2.):
		if Time.get_ticks_usec() >= deadline:
			return Vector2.INF
		var d := minf(2. * _sample_index, length)
		var p := at(d)
		var h: float = _world.riding_height(p.x, p.y)
		_gain += maxf(0., h - _last_height)
		_last_height = h
		var f := (at(d+2.) - at(d-2.)).normalized()
		_peak = maxf(_peak, absf(_world.gradient_along(p.x, p.y, f.x, f.y)))
		_sample_index += 1
	_profiles[selected] = Vector2(_gain, _peak * 100.)
	return _profiles[selected]


func select(index: int) -> void:
	if active or index < 0 or index >= COURSES.size():
		return
	selected = index
	_direction = 1.
	_entry = 0.
	title = COURSES[index][0]
	duration = COURSES[index][1] * 60.
	points.clear()
	lengths.clear()
	length = 0.
	if index == 0:
		for i in SAMPLES:
			var angle := TAU * i / SAMPLES
			points.append(Vector2.from_angle(angle) * (_world.coast_radius(angle) - INSET))
	elif tracks.has(index):
		points = tracks[index].points.duplicate()
	else:
		_build_circuit(COURSES[index][2])
	points.append(points[0])
	for i in points.size():
		if i > 0:
			length += points[i-1].distance_to(points[i])
		lengths.append(length)


# The three roads share junctions at (-600, 90) and (600, 90).
# Build both approaches from the same centre lines used by the road mesh.
func _approach(side: float, row: float) -> PackedVector2Array:
	var path := PackedVector2Array()
	var radius: float = _world.corner_radius(side, row)
	var end_z := row - signf(row) * radius
	for i in int(absf(end_z - 90.)):
		var z := 90. + signf(row) * i
		path.append(Vector2(_world.highway_x(z, side), z))
	for i in ceili(PI * radius * .5):
		var a := i * PI * .5 / ceili(PI * radius * .5)
		path.append(Vector2(side * (600. - radius + radius * cos(a)), end_z + signf(row) * radius * sin(a)))
	return path


func _road(id: int) -> PackedVector2Array:
	var row: float = _world.CROSSINGS[id]
	var path := _approach(-1., row)
	var east := _approach(1., row)
	var x0 := -600 + int(_world.corner_radius(-1., row))
	var x1 := 600 - int(_world.corner_radius(1., row))
	for x in range(x0, x1 + 1):
		path.append(Vector2(x, _world.highway_z(x, row)))
	east.reverse()
	path.append_array(east)
	return path


func _build_circuit(ids: Array) -> void:
	var legs: Array[PackedVector2Array] = []
	for i in ids.size():
		var leg := _road(ids[i])
		if i % 2:
			leg.reverse()
		legs.append(leg)
	# Round each junction inside the pavement, including the loop seam.
	const TRIM := 8
	for i in legs.size():
		var leg := legs[i]
		var next := legs[(i + 1) % legs.size()]
		points.append_array(leg.slice(TRIM, leg.size() - TRIM - 1))
		var a := leg[-TRIM-1]
		var b := leg[-1]
		var c := next[TRIM]
		for j in 16:
			var t := j / 16.
			points.append(a.lerp(b, t).lerp(b.lerp(c, t), t))
	var start := roundi(legs[0].size() * float(COURSES[selected][3]))
	points = points.slice(start) + points.slice(0, start)


func at(metres: float) -> Vector2:
	var d := fposmod(_entry + metres * _direction, length)
	var i := clampi(lengths.bsearch(d), 1, lengths.size() - 1)
	return points[i-1].lerp(points[i], inverse_lerp(lengths[i-1], lengths[i], d))


func elevation_at(metres: float) -> float:
	var p := at(metres)
	return _world.riding_height(p.x, p.y)


func start(heading := Vector2.ZERO, offset := Vector2.ZERO) -> void:
	_direction = 1.
	_entry = 0.
	var tangent := (at(2.) - at(-2.)).normalized()
	if heading.dot(tangent) < 0.:
		_direction = -1.
	_entry = clampf(offset.dot(tangent), -START_RADIUS, START_RADIUS)
	waypoint = -1
	elapsed = 0.
	distance = 0.
	active = true


func advance(speed: float, delta: float) -> void:
	if not active or speed <= 0.:
		return
	var dt := minf(delta, duration - elapsed)
	distance += speed * dt
	elapsed += dt
	if elapsed >= duration - .000001:
		elapsed = duration
		active = false


func progress_text() -> String:
	var seconds := ceili(duration - elapsed)
	return "%s · %02d:%02d · %.2f км" % [title, seconds / 60, seconds % 60, distance / 1000.]
