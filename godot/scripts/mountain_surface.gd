extends RefCounted

# Four-metre grading lattice. Runtime interpolation is identical for the
# rendered ground, collision sampling, the trainer and the two audit tools.
const ORIGIN := Vector2(832., -2208.)
const STEP := 4
const WIDTH := 369
const HEIGHT := 1105
const PATH := "res://mountain_surface.res"
var data := PackedFloat32Array()

func _init() -> void:
	if ResourceLoader.exists(PATH):
		var image := load(PATH) as Image
		if image and image.get_width() == WIDTH and image.get_height() == HEIGHT:
			data = image.get_data().to_float32_array()

func height(world, p: Vector2, road: Vector2) -> float:
	var q := (p - ORIGIN) / STEP
	var x := floori(q.x)
	var z := floori(q.y)
	if data.is_empty() or x < 0 or x >= WIDTH - 1 or z < 0 or z >= HEIGHT - 1:
		return world._ungraded_height(p, road)
	var weight := smoothstep(ORIGIN.x, 956., p.x) * smoothstep(3., 6., road.x)
	var bank: float = world.water_distance(p)
	if bank < 10.:
		var approach := 1. - smoothstep(3., 10., world.bridge_offset(p).x)
		weight *= smoothstep(4. + approach, 9. + approach, bank)
	weight *= smoothstep(35.5, 39., world.inland(p))
	if weight <= 0.:
		return world._ungraded_height(p, road)
	var i := z * WIDTH + x
	var u := q.x - x
	var v := q.y - z
	var target := lerpf(lerpf(data[i], data[i+1], u), lerpf(data[i+WIDTH], data[i+WIDTH+1], u), v)
	if weight >= 1.:
		return target
	return lerpf(world._ungraded_height(p, road), target, weight)
