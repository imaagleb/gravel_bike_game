extends Control

signal start_picked(index: int)

# North is +Z. Looking forward from spawn, +X is on the left.
const INK := Color("0a2832")
const MINT := Color("55e4cb")
const LIME := Color("d3ff52")
const OCEAN := Color("155676")
const EXTENT := 2432.
const TILE := 64
const LEVELS := [4864., 2432., 1216., 608., 304., 152.]
var terrain: WorldGenerator
var bike: Node3D
var full := false
var trace: Array[Vector2] = []
var center := Vector2.ZERO
var zoom := 0
var _tiles := {}
var _tile_task := -1
var _tile_key: Vector3i
var _tile_image: Image
var _wanted: Array[Vector3i] = []
var _overview: Array[Vector3i] = []
var _ramps := {}
var _heading := 0.


func setup(world: WorldGenerator, rider: Node3D, expanded: bool) -> void:
	terrain = world
	bike = rider
	full = expanded
	clip_contents = true
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	if full:
		# Pop the coarse island first, even while the panel is hidden.
		for step in [8, 16, 32]:
			var edge := ceili(EXTENT / (TILE * step))
			for x in range(-edge, edge):
				for y in range(-edge, edge):
					var key := Vector3i(x, y, step)
					if _tile_distance(key, Vector2.ZERO) <= pow(EXTENT + TILE * step, 2):
						_overview.append(key)
	else:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		get_viewport().size_changed.connect(_resize_mini)
		_resize_mini()


func _resize_mini() -> void:
	var viewport := get_viewport_rect().size
	var side := clampf(viewport.y * .265, 116., 224.)
	size = Vector2.ONE * side
	position = Vector2(viewport.x - side - 18., 18.)
	if not material:
		var mask := ShaderMaterial.new()
		mask.shader = preload("res://scripts/minimap_circle.gdshader")
		material = mask
	(material as ShaderMaterial).set_shader_parameter("diameter",side)
	queue_redraw()


func _player() -> Vector2:
	return Vector2(bike.global_position.x, bike.global_position.z)


func _process(delta: float) -> void:
	if full:
		_stream_map(center)
	if not is_visible_in_tree():
		return
	if full:
		if zoom > 0:
			var pan := Input.get_vector("ui_left","ui_right","ui_up","ui_down")
			var stick := Input.get_vector("map_left","map_right","map_up","map_down")
			if stick.length_squared() > pan.length_squared():
				pan = stick
			if pan.length_squared() > .01:
				_move(pan * delta * size.y * .72)
		return
	var point := _player()
	_stream_map(point)
	if trace.is_empty() or point.distance_squared_to(trace[-1]) >= 6.25:
		trace.append(point)
		if trace.size() > 8000:
			trace.pop_front()
	if point != center or bike.rotation.y != _heading:
		center = point
		_heading = bike.rotation.y
		queue_redraw()


func focus_player() -> void:
	center = _player()
	zoom = 4
	queue_redraw()


func overview() -> void:
	zoom = 0
	center = Vector2.ZERO
	queue_redraw()


func change_zoom(amount: int) -> void:
	var next := clampi(zoom + amount, 0, LEVELS.size()-1)
	if next == 0:
		overview()
		return
	if zoom == 0:
		center = _player()
	zoom = next
	_move(Vector2.ZERO)


func _scale_factor() -> float:
	return minf(size.x, size.y) / (LEVELS[zoom] if full else 128.)


func _move(pixels: Vector2) -> void:
	center -= pixels / _scale_factor()
	center = center.clamp(Vector2.ONE * -2210., Vector2.ONE * 2210.)
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if full and not terrain.coast.active and event.button_index == MOUSE_BUTTON_LEFT:
			var nearest := -1
			var radius := 14.
			for i in terrain.coast.starts.size():
				var d: float = event.position.distance_to(_screen(terrain.coast.starts[i]))
				if d < radius:
					nearest = i
					radius = d
			if nearest >= 0:
				start_picked.emit(nearest)
				accept_event()
				return
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			change_zoom(1)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			change_zoom(-1)
		elif event.button_index == MOUSE_BUTTON_LEFT and event.double_click:
			if zoom == 0:
				center += (size*.5 - event.position) / _scale_factor()
				zoom = 1
				_move(Vector2.ZERO)
			else:
				change_zoom(1)
	elif zoom > 0 and event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		_move(-event.relative)


func _screen(point: Vector2) -> Vector2:
	return size*.5 + (center - point) * _scale_factor()


func _exit_tree() -> void:
	if _tile_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_tile_task)
		_tile_task = -1


func _stream_map(point: Vector2) -> void:
	if _tile_task >= 0:
		if not WorkerThreadPool.is_task_completed(_tile_task):
			return
		WorkerThreadPool.wait_for_task_completion(_tile_task)
		_tile_task = -1
		_store_tile(_tile_key, _tile_image)
		queue_redraw()
	if full and not _overview.is_empty() and (_overview.back().z > 8 or not is_visible_in_tree()):
		_tile_key = _overview.pop_back()
		if _tiles.has(_tile_key):
			return
	elif not _wanted.is_empty() and is_visible_in_tree():
		var nearest := 0
		var distance := INF
		for i in _wanted.size():
			var d := _tile_distance(_wanted[i], point)
			if d < distance:
				nearest = i
				distance = d
		_tile_key = _wanted.pop_at(nearest)
	else:
		return
	_tile_task = WorkerThreadPool.add_task(_paint_next)


func _tile_distance(key: Vector3i, point: Vector2) -> float:
	return (Vector2(key.x + .5, key.y + .5) * TILE * key.z + point).length_squared()


func _paint_next() -> void:
	# Only read terrain parameters and write a private image on the worker.
	_tile_image = _paint_tile(Vector2i(_tile_key.x,_tile_key.y),_tile_key.z)


func _paint_tile(coord: Vector2i, step: int) -> Image:
	var img := Image.create(TILE,TILE,false,Image.FORMAT_RGB8)
	var origin := Vector2(coord * TILE) + Vector2(.5,.5)
	for y in TILE:
		for x in TILE:
			var p := -(origin + Vector2(x,y)) * step
			var d := terrain.inland(p)
			var color := OCEAN
			if d < 0:
				color = OCEAN.lerp(Color("329baa"), smoothstep(-85.,0.,d))
			elif terrain.on_bridge(p):
				color = Color("ffe0a6")
			elif terrain.highway_distance(p) <= terrain.LANE_EDGE:
				color = Color("374353")
			elif absf(minf(absf(p.x),absf(p.x-terrain.WEST))-12.) < 4. and absf(p.y-98.) < 21. and absf(wrapf(p.y-90.,0.,16.)-8.) < 4.:
				color = Color("b95335")
			elif terrain.water_distance(p) < 0.:
				color = Color("3ec1da")
			elif d < 18.:
				color = Color("edd5a0")
			else:
				var h := terrain._base_sample(p.x,p.y)
				var road := terrain.coast.road_sample(p)
				if road.x < terrain.coast.TrainingLoop.SHOULDER:
					h = lerpf(road.y, h, smoothstep(6., terrain.coast.TrainingLoop.SHOULDER, road.x))
				color = Color("256057").lerp(Color("89ae68"),smoothstep(-9.,9.,h))
				var sand := terrain.sand_weight(p)
				var dune := Color("bd814b").lerp(Color("ffe4a0"),smoothstep(-6.,6.,h))
				color = color.lerp(dune,sand)
				var alpine := terrain.mountain_weight(p)*smoothstep(40.,130.,d)
				var slope := Color("709844").lerp(Color("776f69"),smoothstep(15.,58.,h))
				color = color.lerp(slope.lerp(Color("f0f3ff"),smoothstep(60.,98.,h)),alpine)
				var farm := terrain.field_weight(p)
				color = color.lerp(Color("e5ad44") if terrain.field_grain(p) else Color("8ba640"),farm)
				var path := terrain._trail_distance(p.x,p.y)
				if step >= 4:
					# At island scale emphasise the coast route over individual paths.
					if absf(d-34.) < step*.75:
						color = Color("ffdb91")
					else:
						color = color.lerp(Color("3d795e"), .58*(1.-sand-alpine-farm))
						if path < .13:
							color = color.lerp(Color("f4d29a").lerp(Color("995d39"),sand), .24)
				else:
					color = color.lerp(Color("f4d29a").lerp(Color("995d39"),sand), 1.-smoothstep(.105,.143,path))
			img.set_pixel(x,y,color)
	return img


func _store_tile(key: Vector3i, img: Image) -> void:
	if _tiles.size() >= (768 if full else 240):
		for old: Vector3i in _tiles.keys():
			if old.z < 8:
				_tiles.erase(old)
				break
	var texture := ImageTexture.create_from_image(img)
	_tiles[key] = texture


func _draw() -> void:
	if not terrain or size.x < 1. or size.y < 1.:
		return
	draw_rect(Rect2(Vector2.ZERO,size),OCEAN)
	var scale_px := _scale_factor()
	var step := maxi(1, 8 >> zoom) if full else 1
	var span := float(TILE * step)
	var radius := size * .5 / scale_px
	_wanted.clear()
	if not full:
		radius += Vector2.ONE * 32.
	var lo := Vector2i(((-center-radius)/span).floor())
	var hi := Vector2i(((-center+radius)/span).floor())
	for x in range(lo.x,hi.x+1):
		for y in range(lo.y,hi.y+1):
			var cell := Vector2i(x,y)
			var p := -Vector2(cell)*span
			if p.length() > EXTENT + span:
				continue
			var a := _screen(p).round()
			var b := _screen(p - Vector2.ONE * span).round()
			var key := Vector3i(x,y,step)
			var dest := Rect2(a,b-a)
			if _tiles.has(key):
				draw_texture_rect(_tiles[key],dest,false)
				continue
			if _tile_task < 0 or key != _tile_key:
				_wanted.append(key)
			# Crop a cached parent while the detailed tile is being painted.
			var factor := 2
			while full and step * factor <= 32:
				var parent := (Vector2(cell) / factor).floor()
				var coarse := Vector3i(int(parent.x), int(parent.y), step * factor)
				if _tiles.has(coarse):
					var src := Rect2((Vector2(cell) / factor - parent) * TILE, Vector2.ONE * TILE / factor)
					draw_texture_rect_region(_tiles[coarse], dest, src)
					break
				factor *= 2
	if full and step >= 4:
		for row: float in terrain.CROSSINGS:
			var highway := PackedVector2Array()
			var start_x := -600. + terrain.corner_radius(-1.,row)
			var end_x := 600. - terrain.corner_radius(1.,row)
			for i in 241:
				var x := lerpf(start_x,end_x,i/240.)
				highway.append(_screen(Vector2(x,terrain.highway_z(x,row))))
			_draw_highway(highway)
		for side: float in [-1.,1.]:
			var highway := PackedVector2Array()
			var bottom := terrain.corner_radius(side,-470.)
			var top := terrain.corner_radius(side,530.)
			for i in 24:
				var a := PI*.5*i/24.
				highway.append(_screen(Vector2(side*(600.-bottom+bottom*sin(a)),-470.+bottom-bottom*cos(a))))
			for i in 201:
				var z := lerpf(-470.+bottom,530.-top,i/200.)
				highway.append(_screen(Vector2(terrain.highway_x(z,side),z)))
			for i in range(1,25):
				var a := PI*.5*i/24.
				highway.append(_screen(Vector2(side*(600.-top+top*cos(a)),530.-top+top*sin(a))))
			_draw_highway(highway)
		for point in terrain.rivers.bridges:
			var crossing := _screen(point)
			var half := Vector2(0,maxf(2.,14.*scale_px))
			draw_line(crossing-half,crossing+half,INK,4.)
			draw_line(crossing-half,crossing+half,Color("ffe0a6"),2.)
	if full or terrain.coast.active:
		_draw_coast(radius)
	_draw_park()
	if not full or zoom >= 3:
		_draw_ramps(radius)
	if trace.size() > 1:
		var line := PackedVector2Array()
		# Only the recent tail is relevant at handlebar scale on long rides.
		var first := 0 if full else maxi(0, trace.size() - 150)
		for i in range(first, trace.size()):
			var point := _screen(trace[i])
			if line.is_empty() or line[-1].distance_squared_to(point) > 2.:
				line.append(point)
		if line.size() > 1:
			draw_polyline(line,INK,4.,true)
			draw_polyline(line,MINT,2.,true)
	var town := _screen(terrain.TOWN)
	if full or zoom > 0 or town.distance_to(_screen(_player())) > 20.:
		draw_circle(town, 7., INK)
		draw_circle(town, 4.5, Color("ffa5b4"))
		if full:
			draw_rect(Rect2(town + Vector2(10, -26), Vector2(91, 23)), INK)
			draw_string(ThemeDB.fallback_font, town + Vector2(16, -10), "Ханасато", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color("ffc5cb"))
	var yard := _screen(terrain.FARM)
	draw_rect(Rect2(yard-Vector2(6,5),Vector2(12,10)),INK)
	draw_rect(Rect2(yard-Vector2(4,3),Vector2(8,6)),Color("ec6843"))
	if full:
		draw_rect(Rect2(yard+Vector2(8,-13),Vector2(68,24)),INK)
		draw_string(ThemeDB.fallback_font,yard+Vector2(14,4),"Ферма",HORIZONTAL_ALIGNMENT_LEFT,-1,15,Color("ffdb91"))
	if full:
		var tag := _screen(Vector2((terrain.PARK_NEAR + terrain.PARK_FAR) * .5, terrain.PARK_Z)) + Vector2(-54, 13)
		draw_rect(Rect2(tag,Vector2(108,24)),INK)
		draw_string(ThemeDB.fallback_font,tag+Vector2(9,17),"Байк-парк",HORIZONTAL_ALIGNMENT_LEFT,-1,16,Color("ffb649"))
	var here := _screen(_player())
	if not terrain.coast.active:
		_draw_starts(here)
	else:
		var start := _screen(terrain.coast.points[0])
		if start.distance_to(here) > 19.:
			draw_circle(start,7.,INK)
			draw_circle(start,4.,Color.WHITE)
	draw_circle(here,14.,INK,true,-1,true)
	var arrow := PackedVector2Array()
	for p in [Vector2(0,-12), Vector2(8,8),Vector2(0,5),Vector2(-8,8)]:
		arrow.append(here + p.rotated(-bike.rotation.y))
	draw_colored_polygon(arrow,LIME if full else Color("#487fff"))
	if not full:
		draw_arc(size*.5,size.x*.5-2.,0.,TAU,96,INK,4.,true)
		draw_arc(size*.5,size.x*.5-4.,0.,TAU,96,Color("#487fff"),1.,true)
		draw_circle(Vector2(size.x*.5,18.),12.,INK)
		draw_string(ThemeDB.fallback_font,Vector2(size.x*.5-5.,23.),"С",HORIZONTAL_ALIGNMENT_LEFT,-1,14,Color.WHITE)
		var bar := 20.*scale_px
		var x := (size.x-bar)*.5
		draw_rect(Rect2(x-8.,size.y-36.,bar+16.,25.),INK)
		draw_line(Vector2(x,size.y-15.),Vector2(x+bar,size.y-15.),Color.WHITE,2.)
		draw_string(ThemeDB.fallback_font,Vector2(size.x*.5-14.,size.y-20.),"20 м",HORIZONTAL_ALIGNMENT_LEFT,-1,12)
		return
	draw_rect(Rect2(Vector2.ZERO,size),INK,false,5.)
	draw_circle(Vector2(size.x-19,19),13,INK)
	draw_string(ThemeDB.fallback_font,Vector2(size.x-24,24),"С",HORIZONTAL_ALIGNMENT_LEFT,-1,14,Color.WHITE)
	var metres: int = 20 if not full else [500,250,100,50,25,10][zoom]
	var width := metres * scale_px
	draw_rect(Rect2(7,size.y-32,width+18,25),INK)
	draw_line(Vector2(16,size.y-12),Vector2(16+width,size.y-12),Color.WHITE,2.)
	draw_string(ThemeDB.fallback_font,Vector2(15,size.y-16),"%d м" % metres,HORIZONTAL_ALIGNMENT_LEFT,-1,12)


func _draw_starts(here: Vector2) -> void:
	var course := terrain.coast
	var bounds := Rect2(Vector2.ZERO, size).grow(-12.)
	for i in course.starts.size():
		var p := _screen(course.starts[i])
		var tint: Color = course.COLORS[course.level(i)]
		var target := i == course.waypoint
		if not full and course.waypoint >= 0 and not target:
			continue
		if not bounds.has_point(p) or (not full and p.distance_to(size*.5)>size.x*.5-14.):
			if not full and target:
				var v := (p - here).normalized()
				var tip := here + v * (size.x * .5 - 16.)
				var side := v.orthogonal() * 7.
				draw_circle(tip, 12., INK)
				draw_colored_polygon(PackedVector2Array([tip + v*9., tip - v*6. + side, tip - v*6. - side]), tint)
			continue
		var selected := full and course.selected == i
		var r := 10. if target or selected else 7.
		draw_circle(p, r + 2., INK)
		draw_circle(p, r, tint)
		draw_circle(p, r * .45, INK)
		if target or selected:
			draw_circle(p, r + 4., Color.WHITE, false, 1.5, true)
		if full and (selected or zoom >= 2):
			var title: String = course.COURSES[i][0]
			var width := ThemeDB.fallback_font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x + 14.
			var label := p + Vector2(16. if p.x + 16. + width < size.x else -width - 16., -13.)
			draw_rect(Rect2(label, Vector2(width, 25.)), INK)
			draw_string(ThemeDB.fallback_font, label + Vector2(7,18), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, tint)


func _draw_coast(radius: Vector2) -> void:
	var route := terrain.coast
	var line := PackedVector2Array()
	var stride := 4 if full and zoom < 2 else 1
	# Bound each 64-segment group by its arc length, including the loop seam.
	for i in range(0, route.points.size() - 1, 64):
		var end := mini(i + 64, route.points.size() - 1)
		var reach := radius.length() + route.lengths[end] - route.lengths[i]
		if center.distance_squared_to(route.points[i]) > reach * reach:
			if line.size() > 1:
				_draw_course_line(line)
			line.clear()
			continue
		if line.is_empty():
			line.append(_screen(route.points[i]))
		for j in range(i + stride, end, stride):
			line.append(_screen(route.points[j]))
		line.append(_screen(route.points[end]))
	if line.size() > 1:
		_draw_course_line(line)
	if full:
		# Keep direction markers spaced in screen pixels at each zoom level.
		var spacing := maxf(35., 105. / _scale_factor())
		var d := spacing * .5
		while d < route.length - spacing * .25:
			var pos := _screen(route.at(d))
			if Rect2(Vector2.ZERO, size).has_point(pos):
				var f := (_screen(route.at(d + 4.)) - _screen(route.at(d - 4.))).normalized()
				var side := f.orthogonal() * 4.
				var arrow := PackedVector2Array([pos - f * 4. + side, pos + f * 3., pos - f * 4. - side])
				draw_polyline(arrow, INK, 5., true)
				draw_polyline(arrow, LIME, 2.5, true)
			d += spacing


func _draw_course_line(line: PackedVector2Array) -> void:
	draw_polyline(line, INK, 5., true)
	draw_polyline(line, LIME, 2.8, true)


func _draw_park() -> void:
	if full and zoom <= 2:
		var zone := PackedVector2Array([_screen(Vector2.ZERO)])
		for i in 97:
			var a := PI + terrain.PARK_HALF_ANGLE * (i / 48. - 1.)
			zone.append(_screen(Vector2.from_angle(a) * terrain.coast_radius(a)))
		zone.append(zone[0])
		draw_colored_polygon(zone, Color("ffaf3526"))
		draw_polyline(zone, Color("ffb649ae"), 1.5, true)
	var course := PackedVector2Array([_screen(Vector2.ZERO)])
	for side in 2:
		var x := terrain.PARK_NEAR if side == 0 else terrain.PARK_FAR
		for i in 25:
			var a := PI * (.5 - side - i / 24.)
			course.append(_screen(Vector2(x, terrain.PARK_Z) + Vector2.from_angle(a) * terrain.PARK_RADIUS))
		for i in range(1,128):
			var along := i / 128. if side == 0 else 1. - i / 128.
			var px := lerpf(terrain.PARK_NEAR,terrain.PARK_FAR,along)
			var z := terrain.PARK_Z + terrain.park_bend(px) + (2*side-1)*terrain.PARK_RADIUS
			course.append(_screen(Vector2(px,z)))
	course.append(course[1])
	draw_polyline(course, INK, 4., true)
	draw_polyline(course, Color("ffb649"), 2., true)


func _draw_ramps(radius: Vector2) -> void:
	var low := Vector2i(((center-radius)/terrain.CHUNK_SIZE).floor())
	var high := Vector2i(((center+radius)/terrain.CHUNK_SIZE).floor())
	for x in range(low.x,high.x+1):
		for y in range(low.y,high.y+1):
			var cell := Vector2i(x,y)
			if not _ramps.has(cell):
				_ramps[cell] = terrain._pick_ramp(cell)
			var ramp = _ramps[cell]
			if ramp:
				var p := _screen(ramp.center)
				draw_circle(p,7.,INK)
				draw_colored_polygon(PackedVector2Array([p+Vector2(-5,3),p+Vector2(0,-4),p+Vector2(5,3)]),Color("ff4788" if ramp.big else "ffb649"))


func _draw_highway(points: PackedVector2Array) -> void:
	draw_polyline(points,Color("f9dea6"),4.,true)
	draw_polyline(points,INK,2.,true)
