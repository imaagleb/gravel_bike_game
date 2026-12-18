extends RefCounted

# Closed gravel tracks. The same sampled centreline drives the map,
# terrain, vegetation clearance and bicycle guidance.
const COUNT := 1024
const SHOULDER := 40.
var center: Vector2
var radii: Vector2
var points := PackedVector2Array()
var _scale := PackedFloat32Array()
var _height := PackedFloat32Array()
var _segments := {}
const CELL := 16.
const STRIDE := 4


func _init(origin: Vector2, size: Vector2, bends: int, waves: int, grade: float, base: float, passes := false) -> void:
	center = origin
	radii = size
	var distances := PackedFloat64Array()
	var length := 0.
	for i in COUNT:
		var a := TAU * i / COUNT
		var radius := 1. + .105 * sin(bends * a) + .048 * sin((bends + 2) * a + waves)
		var angle := a
		if passes:
			# Two staggered traverses per rising half-wave. Ease into the
			# original approach and crest without moving the start gate.
			var climb := sin(a * waves)
			var envelope := smoothstep(.0, .72, climb)
			var turn := a * waves * 4. + bends * .6
			radius += .118 * envelope * sin(turn)
			angle -= .056 * envelope * sin(2. * turn)
		var p := center + radii * Vector2.from_angle(angle) * radius
		if i > 0:
			length += points[-1].distance_to(p)
		points.append(p)
		distances.append(length)
	length += points[-1].distance_to(points[0])
	# Use metres along the path for the vertical profile, so tight
	# corners do not inadvertently turn into steep climbs.
	var amplitude := grade * length / (TAU * waves)
	for i in COUNT:
		var phase := TAU * waves * distances[i] / length
		_height.append(base + amplitude * (1. - cos(phase)))
		var tangent := (points[(i+1) % COUNT] - points[i-1]).normalized()
		var radial := points[i] - center
		_scale.append(absf(tangent.cross(radial.normalized())))
	if passes:
		_index_passes()


func _index_passes() -> void:
	# A switchback may cross a radial ray more than once. Index short chords
	# instead of relying on the polar projection used on the lowland loops.
	for i in range(0, COUNT, STRIDE):
		var a := points[i]
		var b := points[(i + STRIDE) % COUNT]
		var low := Vector2i(((a.min(b) - Vector2.ONE * SHOULDER) / CELL).floor())
		var high := Vector2i(((a.max(b) + Vector2.ONE * SHOULDER) / CELL).floor())
		for x in range(low.x, high.x + 1):
			for y in range(low.y, high.y + 1):
				var key := Vector2i(x, y)
				if not _segments.has(key):
					_segments[key] = []
				_segments[key].append(i)


func _sample_pass(p: Vector2) -> Vector2:
	var candidates = _segments.get(Vector2i((p / CELL).floor()))
	if candidates == null:
		return Vector2(1000., 0.)
	var nearest := INF
	var best := 0
	for i: int in candidates:
		var q := Geometry2D.get_closest_point_to_segment(p, points[i], points[(i + STRIDE) % COUNT])
		var d := q.distance_squared_to(p)
		if d < nearest:
			best = i
			nearest = d
	var height := 0.
	nearest = INF
	for k in range(best - 1, best + STRIDE + 1):
		var i := posmod(k, COUNT)
		var j := (i + 1) % COUNT
		var segment := points[j] - points[i]
		var t := clampf((p - points[i]).dot(segment) / segment.length_squared(), 0., 1.)
		var d := p.distance_squared_to(points[i] + segment * t)
		if d < nearest:
			nearest = d
			height = lerpf(_height[i], _height[j], t)
	return Vector2(sqrt(nearest), height)


# Project radial separation onto the local normal. Y is the road elevation.
func sample(p: Vector2) -> Vector2:
	if not _segments.is_empty():
		return _sample_pass(p)
	var offset := p - center
	var q := offset / radii
	if q.length_squared() < .08:
		return Vector2(1000., 0.)
	var f := fposmod(q.angle(), TAU) * COUNT / TAU
	var i := floori(f) % COUNT
	var j := (i + 1) % COUNT
	var t := f - floorf(f)
	var road := points[i].lerp(points[j], t)
	var distance := p.distance_to(road) * lerpf(_scale[i], _scale[j], t)
	return Vector2(distance, lerpf(_height[i], _height[j], t))
