extends SceneTree
# Rebuild after editing trail or training loop geometry.
const Grid := preload("res://scripts/mountain_surface.gd")
const W := Grid.WIDTH
const H := Grid.HEIGHT
const N := W * H
# Keep centre lines and coastal crossings fixed, let the shoulders settle.
const LOCKED := 3
var paths := PackedFloat32Array()
var interior := PackedInt32Array()
var fixed := PackedByteArray()
var heights := PackedFloat32Array()
var slope := PackedFloat32Array()

func _initialize() -> void:
	_bake.call_deferred()

func _bake() -> void:
	var world = load("res://scripts/terrain.gd").new()
	var floor_h := PackedFloat32Array()
	var ceiling := PackedFloat32Array()
	for z in H:
		for x in W:
			var p := Grid.ORIGIN + Vector2(x,z) * Grid.STEP
			var shore: float = world.inland(p)
			var bank: float = world.water_distance(p)
			var road: Vector2 = world.coast.road_sample(p)
			var h: float = road.y if road.x <= 8. else world._ungraded_height(p, road)
			var path: float = minf(world._road_distance(p), world._gravel(p,bank,shore))
			var anchor := road.x <= 8. or shore <= 39. or bank <= 8.
			fixed.append(LOCKED if road.x <= 4. or (shore <= 39. and bank >= 8.) else int(road.x <= 8.))
			paths.append(path)
			if shore > 44. and bank > 10. and x > 4 and x < W-1 and z > 0 and z < H-1 and road.x > 8. and path > .52:
				interior.append(heights.size())
			heights.append(h)
			floor_h.append(h if anchor else -1000.)
			ceiling.append(h if anchor else 1000.)
			var limit := lerpf(.098,.85,smoothstep(.32,.63,path))
			if shore < 37. or bank < 6.:
				limit = .85
			slope.append(limit * Grid.STEP)
	world.free()
	# Propagate reachable upper and lower heights from fixed crossings and crests.
	for i in 8:
		_sweep(floor_h, ceiling)
	var low := heights.duplicate()
	var high := heights.duplicate()
	for i in 6:
		_sweep(low, high)
	for i in N:
		if fixed[i] != 0:
			continue
		var target := .5 * (low[i] + high[i])
		heights[i] = clampf(target, ceiling[i], floor_h[i]) if ceiling[i] < floor_h[i] else clampf(target, floor_h[i], ceiling[i])
	# Relax excess crossfall where constraints from adjacent bends overlap.
	var pending := {}
	for i in N:
		if i % W > 0 and absf(heights[i]-heights[i-1]) > minf(slope[i],slope[i-1]) + .001:
			pending[i] = true
		if i >= W and absf(heights[i]-heights[i-W]) > minf(slope[i],slope[i-W]) + .001:
			pending[i] = true
	for iteration in 1400:
		if pending.is_empty():
			break
		var next := {}
		for i: int in pending:
			for j: int in [i-1,i+1,i-W,i+W]:
				if j < 0 or j >= N or absi(i%W - j%W) > 1:
					continue
				var bound := minf(slope[i],slope[j])
				var diff := heights[i]-heights[j]
				var error := diff - clampf(diff,-bound,bound)
				if absf(error) < .001:
					continue
				if fixed[i] != LOCKED:
					heights[i] -= error * (1. if fixed[j] == LOCKED else .5)
					next[i] = true
				if fixed[j] != LOCKED:
					heights[j] += error * (1. if fixed[i] == LOCKED else .5)
					next[j] = true
		pending = next
	# Diffuse elevation across both sides of the road after enforcing
	# grades. This rounds off the directional edges of the envelope sweeps.
	var flanks := PackedInt32Array()
	for i in interior:
		var near := false
		for j: int in [i-1,i+1,i-W,i+W,i-W-1,i-W+1,i+W-1,i+W+1]:
			# Keep one grid cell around narrow bends and trail endpoints.
			if paths[j] <= .30:
				near = true
				break
		if not near:
			flanks.append(i)
	for iteration in 152:
		var src := heights.duplicate()
		for i in flanks:
			heights[i] = .2*(src[i] + src[i-1] + src[i+1] + src[i-W] + src[i+W])
	var image := Image.create_from_data(W,H,false,Image.FORMAT_RF,heights.to_byte_array())
	quit(ResourceSaver.save(image, Grid.PATH, ResourceSaver.FLAG_COMPRESS))

func _sweep(lower: PackedFloat32Array, upper: PackedFloat32Array) -> void:
	for direction: int in [1,-1]:
		var i := 0 if direction > 0 else N - 1
		for k in N:
			if i % W != (0 if direction > 0 else W-1):
				var j := i - direction
				var cost := minf(slope[i], slope[j])
				lower[i] = maxf(lower[i], lower[j] - cost)
				upper[i] = minf(upper[i], upper[j] + cost)
			if k >= W:
				var j := i - W * direction
				var cost := minf(slope[i], slope[j])
				lower[i] = maxf(lower[i], lower[j] - cost)
				upper[i] = minf(upper[i], upper[j] + cost)
			i += direction
