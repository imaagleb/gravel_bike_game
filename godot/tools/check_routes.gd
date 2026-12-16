extends SceneTree


func _initialize() -> void:
	var world := WorldGenerator.new()
	var route := world.coast
	route.prepare_starts()
	assert(route.starts.size() == route.COURSES.size())
	for index in route.COURSES.size():
		route.select(index)
		assert(route.starts[index] == route.points[0])
		for other in index:
			assert(route.starts[index].distance_to(route.starts[other]) > 8.)
		assert(route.duration >= 1200. and route.duration <= 1800.)
		assert(route.points[0] == route.points[-1])
		var peak := 0.
		for d in range(0, ceili(route.length), 2):
			var p := route.at(d)
			var tangent := (route.at(d + 2.) - route.at(d - 2.)).normalized()
			peak = maxf(peak, absf(world.gradient_along(p.x, p.y, tangent.x, tangent.y)))
			for offset in [-2., 0., 2.]:
				assert(world.can_ride(p + tangent.orthogonal() * offset), route.title)
		var level := route.level()
		assert(index in route.GROUPS[level])
		assert(peak <= [.03, .063, .125][level], route.title)
		if level == 2:
			assert(peak >= .08, route.title)
		var stats := route.profile()
		assert(absf(stats.y - 100. * peak) < .1, route.title)
		route.start()
		route.advance(0., 10.)
		assert(route.elapsed == 0.)
		route.advance(7., route.duration - .01)
		assert(route.active)
		route.advance(7., 1.)
		assert(not route.active and is_equal_approx(route.distance, route.duration * 7.))
		var approach := route.at(-2.) - route.at(2.)
		var before := route.at(-10.)
		route.waypoint = index
		route.start(approach)
		assert(route.waypoint == -1 and route.at(10.).is_equal_approx(before))
		route.active = false
		print("%s · %.2f km · %.0f m · %.2f%%" % [route.title, route.length / 1000., stats.x, peak * 100.])
	world.free()
	quit()
