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


func _init(origin: Vector2, size: Vector2, bends: int, waves: int, grade: float, base: float) -> void:
	center = origin
	radii = size
	var distances := PackedFloat64Array()
	var length := 0.
	for i in COUNT:
		var a := TAU * i / COUNT
		var radius := 1. + .105 * sin(bends * a) + .048 * sin((bends + 2) * a + waves)
		var p := center + radii * Vector2.from_angle(a) * radius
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


# Project radial separation onto the local normal. Y is the road elevation.
func sample(p: Vector2) -> Vector2:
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
