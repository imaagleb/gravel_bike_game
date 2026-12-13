extends RefCounted

const DURATION := 1800.
const SAMPLES := 4096
const INSET := 34.
var points := PackedVector2Array()
var lengths := PackedFloat64Array()
var length := 0.
var active := false
var elapsed := 0.
var distance := 0.


func _init(world: Node3D) -> void:
	# Precompute arc length so speed is independent of bends in the coastline.
	for i in SAMPLES + 1:
		var angle := TAU * i / SAMPLES
		var p: Vector2 = Vector2.from_angle(angle) * (world.coast_radius(angle) - INSET)
		if i > 0:
			length += points[-1].distance_to(p)
		points.append(p)
		lengths.append(length)


func at(metres: float) -> Vector2:
	var d := fposmod(metres, length)
	var i := clampi(lengths.bsearch(d), 1, SAMPLES)
	return points[i-1].lerp(points[i], inverse_lerp(lengths[i-1], lengths[i], d))


func start() -> void:
	elapsed = 0.
	distance = 0.
	active = true


func advance(speed: float, delta: float) -> void:
	if not active or speed <= 0.:
		return
	var dt := minf(delta, DURATION - elapsed)
	distance += speed * dt
	elapsed += dt
	if elapsed >= DURATION - .000001:
		elapsed = DURATION
		active = false


func progress_text() -> String:
	var seconds := ceili(DURATION - elapsed)
	return "Вдоль моря · %02d:%02d · %.2f км" % [seconds / 60, seconds % 60, distance / 1000.]
