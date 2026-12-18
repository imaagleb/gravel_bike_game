extends SceneTree
const Terrain = preload("res://scripts/terrain.gd")
const LIMIT := 15.0

func _initialize() -> void:
	call_deferred("_audit")

func _audit() -> void:
	var world := Terrain.new()
	var coast = world.coast
	var failures := 0
	for index in coast.COURSES.size():
		coast.select(index)
		var peak := 0.
		var gain := 0.
		var steep := 0.
		var last: Vector2 = coast.at(0.)
		var last_h := world.riding_height(last.x,last.y)
		var count := ceili(coast.length / 2.)
		for i in range(1,count+1):
			var p: Vector2 = coast.at(minf(i*2.,coast.length))
			var h := world.riding_height(p.x,p.y)
			var ds := p.distance_to(last)
			if ds > .01:
				var grade := absf(h-last_h)/ds*100.
				peak = maxf(peak,grade)
				gain += maxf(0.,h-last_h)
				if grade > 12.:
					steep += ds
				if grade > LIMIT:
					failures += 1
					print("FAIL route=%d x=%.1f z=%.1f grade=%.2f%%" % [index,p.x,p.y,grade])
			last = p
			last_h = h
		print("ROUTE %s | length %.0fm | gain %.1fm | peak %.2f%% | above 12%% %.1fm" % [coast.title,coast.length,gain,peak,steep])
	var samples := 0
	var worst := 0.
	for x in range(1024,2200,4):
		for z in range(-2100,2100,4):
			var p := Vector2(x,z)
			if world.inland(p)<60. or world.water_distance(p)<15. or world._road_distance(p)>.10:
				continue
			var axes := world._trail_axes(p)
			var axis := 0 if absf(axes.x)<absf(axes.y) else 1
			var dx := world._trail_axes(p+Vector2(1,0))[axis]-world._trail_axes(p-Vector2(1,0))[axis]
			var dz := world._trail_axes(p+Vector2(0,1))[axis]-world._trail_axes(p-Vector2(0,1))[axis]
			var tangent := Vector2(-dz,dx).normalized()
			if tangent.length_squared()<.5:
				continue
			var a := p-tangent*2.
			var b := p+tangent*2.
			var grade := absf(world.riding_height(b.x,b.y)-world.riding_height(a.x,a.y))*25.
			samples += 1
			worst = maxf(worst,grade)
			if grade > LIMIT:
				failures += 1
				print("FAIL trail x=%d z=%d grade=%.2f%%" % [x,z,grade])
	print("TRAIL SURVEY samples=%d peak=%.2f%% total violations=%d" % [samples,worst,failures])
	world.free()
	quit(1 if failures>0 or samples==0 else 0)
