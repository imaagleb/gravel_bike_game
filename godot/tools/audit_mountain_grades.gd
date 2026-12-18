extends SceneTree
# Run from the Godot project directory:
# godot --headless --path . --script res://tools/audit_mountain_grades.gd
const STEP := 2
const TARGET := 12.0
const LIMIT := preload("res://scripts/grade_scale.gd").LIMIT

func _initialize() -> void:
	call_deferred("_audit")

func _audit() -> void:
	var world = load("res://scripts/terrain.gd").new()
	var out := FileAccess.open("user://mountain_grades.csv",FileAccess.WRITE)
	if out == null:
		world.free()
		quit(2)
		return
	out.store_line("x,z,grade_percent,direction_x,direction_z")
	var count := 0
	var warnings := 0
	var failures := 0
	var maximum := 0.0
	for x in range(850,2201,STEP):
		for z in range(-2200,2201,STEP):
			var p := Vector2(x,z)
			if world.inland(p) < 20. or world.mountain_weight(p) < .05 or world.water_distance(p) < 5.:
				continue
			if world._trail_distance(p.x,p.y) > .13:
				continue
			# Test every locally connected trail direction, including junctions.
			var h: float = world.riding_height(p.x,p.y)
			for direction in [Vector2(1,0),Vector2(0,1),Vector2(1,1),Vector2(1,-1)]:
				var q: Vector2 = p + direction*STEP
				if world._trail_distance(q.x,q.y) > .13 or world.water_distance(q) < 5.:
					continue
				var grade := absf(world.riding_height(q.x,q.y)-h)/p.distance_to(q)*100.
				count += 1
				maximum = maxf(maximum,grade)
				if grade > TARGET:
					warnings += 1
					out.store_csv_line(PackedStringArray([str(x),str(z),str(grade),str(direction.x),str(direction.y)]))
				if grade > LIMIT:
					failures += 1
	out.close()
	print("Mountain grade audit: segments=",count," >12%=",warnings," >15%=",failures," max=",maximum,"%")
	print("Report: ",ProjectSettings.globalize_path("user://mountain_grades.csv"))
	world.free()
	quit(1 if failures > 0 or count == 0 else 0)
