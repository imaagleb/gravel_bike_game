extends Node3D

var _sign := Label3D.new()


func setup(world: WorldGenerator, index: int) -> void:
	var course := world.coast
	var start := course.starts[index]
	var tint: Color = course.COLORS[course.level(index)]
	position = Vector3(start.x, world.riding_height(start.x, start.y), start.y)
	# Follow the surface around the ring, even on a steep climb.
	var mesh := ImmediateMesh.new()
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in 65:
		var offset := Vector2.from_angle(TAU * i / 64.) * course.START_RADIUS
		var p := start + offset
		var base := Vector3(offset.x, world.riding_height(p.x, p.y) - position.y + .055, offset.y)
		mesh.surface_set_color(Color(tint, .93))
		mesh.surface_add_vertex(base)
		mesh.surface_set_color(Color(tint, .0))
		mesh.surface_add_vertex(base + Vector3.UP * 1.65)
	mesh.surface_end()
	var glow := StandardMaterial3D.new()
	glow.vertex_color_use_as_albedo = true
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glow.cull_mode = BaseMaterial3D.CULL_DISABLED
	var ring := MeshInstance3D.new()
	ring.mesh = mesh
	ring.material_override = glow
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ring)
	_sign.text = "%s · %d мин\nСТАРТ\n⌄" % [course.COURSES[index][0], course.COURSES[index][1]]
	if index >= 13:
		const Grades := preload("res://scripts/grade_scale.gd")
		var grade: float = course.COURSES[index][6] * 100.
		var band := Grades.band(grade)
		_sign.text = "%s · %d мин\n%s · %.1f%%\nСТАРТ  ⌄" % [course.COURSES[index][0], course.COURSES[index][1], Grades.LABELS[band], grade]
		tint = Color(Grades.COLORS[band])
	_sign.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_sign.modulate = tint
	_sign.outline_modulate = Color("08222c")
	_sign.outline_size = 12
	_sign.font_size = 42
	_sign.pixel_size = .012
	_sign.position.y = 3.3
	add_child(_sign)


func _process(_delta: float) -> void:
	if visible:
		_sign.position.y = 3.3 + .14 * sin(Time.get_ticks_msec() * .003)
