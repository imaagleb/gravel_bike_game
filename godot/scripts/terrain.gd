class_name WorldGenerator
extends Node3D

const Ramp := preload("res://scripts/jump_ramp.gd")
const CoastRoute := preload("res://scripts/coast_route.gd")
# Half-angle giving 1/8 of the island area, integrated over coast_radius².
const PARK_HALF_ANGLE := .40671
const PARK_NEAR := -352.
const PARK_FAR := -1568.
const PARK_Z := -64.
const PARK_RADIUS := 32.
const CHUNK_SIZE := 64
const GRID_STEP := 2
const MOUNTAIN_START := 1024
const ALPINE_STEP := 1
const CHUNK_RADIUS := 1
var _horizon_radius := 6
const ISLAND_RADIUS := 2000.0
const SEA_LEVEL := -16.
const BEACH_MARGIN := 2.5
const PROFILE_HALF_LENGTH := 96.0
const HILL_AMPLITUDE := 14.0
const Woodland := preload("res://scripts/woodland.gd")
const BIG_TREES := ["fir", "spruce", "fir", "oak", "oak", "spruce", "maple"]
const BUSHES := ["bush", "heather"]

const GRASS_PER_CHUNK := 3000          # grass tufts scattered across every chunk

# x, z and two shoreline radii in metres.
const LAKES := [
	Vector4(-1145,506,105,66), Vector4(824,265,87,51),
	Vector4(-966,-1110,132,88), Vector4(800,-640,93,105),
	Vector4(-619,1130,85,130), Vector4(915,-246,106,65),
	Vector4(185,-205,55,31), Vector4(-350,430,89,48),
	Vector4(360,1180,166,99), Vector4(-225,-1250,119,62)
]
var rivers := preload("res://scripts/rivers.gd").new()
const DECK := 1.2
const FARM := Vector2(45,465)
const TOWN := Vector2(0, 38)
const VILLAGE := Vector2(0, 98)
const WEST := -600.
const LANE_EDGE := 3.5

# Trees get a slim vertical trunk collider so the bike bumps into them.
const TRUNK_RADIUS := 0.35       # trunk collision radius (m)
const TRUNK_HEIGHT := 5.0        # trunk collision height (m)

const SURFACE_ASPHALT := 0
const SURFACE_GRAVEL := 1
const SURFACE_GRASS := 2
const SURFACE_SAND := 3
const ROLLING_RESISTANCE := [0.006, 0.012, 0.020, 0.029]

var _height_noise := FastNoiseLite.new()
var _trail_noise := FastNoiseLite.new()
var _color_noise := FastNoiseLite.new()
var _ramps: Dictionary[Vector2i, Ramp] = {}
var _chunks: Dictionary[Vector2i, Node3D] = {}
var _pending_horizon: Array[Vector2i] = []
var _horizon: Dictionary[Vector2i, Node3D] = {}
var _center := Vector2i(2147483647, 2147483647)
var _terrain_material := ShaderMaterial.new()
var _plants: Dictionary[String, Mesh] = {}
var _grass_mesh: ArrayMesh
var _pilot_grass: ArrayMesh
var _pilot_rock: ArrayMesh
var _pilot_assets := preload("res://scripts/visual_pilot_assets.gd").new()
var _grass_material := StandardMaterial3D.new()
var _rock := SphereMesh.new()
var _sandstone: Mesh
var _log: Mesh
var _mushroom_stem := CylinderMesh.new()
var _mushroom_cap := SphereMesh.new()
var _meadow_carpet: ArrayMesh
var _water_material := ShaderMaterial.new()
var coast: CoastRoute
var _mountain_surface := preload("res://scripts/mountain_surface.gd").new()


func _init() -> void:
	coast = CoastRoute.new(self)
	_height_noise.seed = 20240607
	_height_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_height_noise.frequency = 0.006
	_height_noise.fractal_octaves = 3
	_height_noise.fractal_gain = 0.4

	_trail_noise.seed = 99173
	_trail_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_trail_noise.frequency = .0032
	_trail_noise.fractal_type = FastNoiseLite.FRACTAL_NONE
	_color_noise.seed = 47373
	_color_noise.frequency = 0.038

	_water_material.shader = preload("res://scripts/lake.gdshader")


const VILLAGE_LAMP := preload("res://models/roadside/street_lamp_01.gltf")
const ROAD_LAMP := preload("res://models/roadside/street_lamp_02.gltf")

func _ready() -> void:
	_terrain_material.shader = preload("res://scripts/meadow.gdshader")
	_terrain_material.set_shader_parameter("road_edge",LANE_EDGE)
	_terrain_material.set_shader_parameter("paving_rough", preload("res://models/roadside/textures/asphalt_02_rough_1k.jpg"))
	_terrain_material.set_shader_parameter("paving_normal", preload("res://models/roadside/textures/asphalt_02_nor_gl_1k.jpg"))
	_terrain_material.set_shader_parameter("paving_color", preload("res://models/roadside/textures/asphalt_02_diff_1k.jpg"))
	var woodland := Woodland.new()
	_load_bank_rocks()
	for kind in BIG_TREES + BUSHES + ["birch","flowers","wheat","crop","cactus","reeds","sedge","rushes","lily","aquatic","bankstone"]:
		if not _plants.has(kind):
			_plants[kind] = woodland.build(kind)

	_log = _build_natural_log()
	_mushroom_stem.height = 0.15
	_mushroom_stem.top_radius = 0.026
	_mushroom_stem.bottom_radius = 0.036
	_mushroom_stem.radial_segments = 5
	_mushroom_stem.material = _prop_material(Color("#e8d8ac"))
	_mushroom_cap.radius = 0.10
	_mushroom_cap.height = 0.09
	_mushroom_cap.radial_segments = 6
	_mushroom_cap.rings = 2
	_mushroom_cap.material = _prop_material(Color("#bd633f"))

	# Grass: one generated tuft mesh, scattered hundreds of times per chunk and
	# drawn without shadow casting to keep the meadow cheap.
	_grass_material.vertex_color_use_as_albedo = true
	_grass_material.vertex_color_is_srgb = true
	_grass_material.roughness = 1.0
	_grass_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_grass_mesh = _build_grass_mesh()
	_pilot_assets.prepare()
	_pilot_grass = _build_grass_mesh(true)
	_pilot_rock = _build_pilot_rock()
	_sandstone = _build_pilot_rock(Color("#a77e60"))
	_build_landmarks()
	_setup_sea()


signal _resume_build

const BUILD_BUDGET_US := 2200
var _deadline := 0
var _building := false
var _unfinished: Node3D
var _pending_chunks: Array[Vector2i] = []
var _fallback: Dictionary[Vector2i, Node3D] = {}
var _slice_start := 0
var _build_us := 0
var last_chunk_us := 0
var last_horizon_us := 0
var last_update_us := 0
var _shadow_reference := Vector3.INF
var _view_priority := Vector2.ZERO


func _exit_tree() -> void:
	if _unfinished != null:
		_unfinished.free()


func update_chunks(position_in_world: Vector3) -> void:
	var started := Time.get_ticks_usec()
	_update_stream(position_in_world)
	if _building:
		_build_us += Time.get_ticks_usec() - _slice_start
	last_update_us = Time.get_ticks_usec() - started


func _update_stream(position_in_world: Vector3) -> void:
	var center := Vector2i(floori(position_in_world.x / CHUNK_SIZE), floori(position_in_world.z / CHUNK_SIZE))
	var radius_changed := _horizon_radius != Graphics.horizon_radius()
	_horizon_radius = Graphics.horizon_radius()
	if radius_changed and center == _center:
		_update_horizon(center)
	if center != _center:
		# Spawn and teleports need the ground and collisions immediately.
		var immediate := _chunks.is_empty() or not _chunks.has(center)
		if immediate and _building:
			_deadline = 0
			_slice_start = Time.get_ticks_usec()
			_resume_build.emit()
		_center = center
		_update_horizon(center)
		_pending_chunks.clear()
		for coord in _chunks.keys():
			if not _nearby(coord):
				if not immediate:
					_retire_chunk(coord)
				_chunks[coord].queue_free()
				_chunks.erase(coord)
				_ramps.erase(coord)
		for z in range(center.y - CHUNK_RADIUS, center.y + CHUNK_RADIUS + 1):
			for x in range(center.x - CHUNK_RADIUS, center.x + CHUNK_RADIUS + 1):
				var coord := Vector2i(x, z)
				if not _chunks.has(coord):
					_pending_chunks.append(coord)
		if immediate:
			_deadline = 0
			_shadow_reference = position_in_world
			while not _pending_chunks.is_empty():
				_stream_tile(_pending_chunks.pop_back(), false)
			for chunk in _chunks.values():
				_update_tree_shadows(chunk)
			return
		var rider := Vector2(position_in_world.x, position_in_world.z) / CHUNK_SIZE - Vector2(.5,.5)
		_pending_chunks.sort_custom(func(a: Vector2i, b: Vector2i):
			return Vector2(a).distance_squared_to(rider) > Vector2(b).distance_squared_to(rider))

	if position_in_world.distance_squared_to(_shadow_reference) >= 16.:
		_shadow_reference = position_in_world
		for chunk in _chunks.values():
			_update_tree_shadows(chunk)
	_prioritize_horizon()
	_slice_start = Time.get_ticks_usec()
	_deadline = _slice_start + BUILD_BUDGET_US
	if _building:
		_resume_build.emit()
	elif not _pending_chunks.is_empty():
		_stream_tile(_pending_chunks.pop_back(), false)
	elif not _pending_horizon.is_empty():
		_stream_tile(_pending_horizon.pop_back(), true)


func _nearby(coord: Vector2i) -> bool:
	var offset := (coord - _center).abs()
	return maxi(offset.x, offset.y) <= CHUNK_RADIUS


func _budget_used() -> bool:
	return _deadline != 0 and Time.get_ticks_usec() >= _deadline


func _stream_tile(coord: Vector2i, distant: bool) -> void:
	_slice_start = Time.get_ticks_usec()
	_build_us = 0
	_building = true
	if distant:
		var tile := await _build_horizon(coord)
		_pending_horizon.erase(coord)
		var offset := (coord - _center).abs()
		if maxi(offset.x, offset.y) <= _horizon_radius and not _chunks.has(coord):
			_clear_fallback(coord)
			_horizon[coord] = tile
			add_child(tile)
		else:
			tile.free()
		last_horizon_us = _build_us + Time.get_ticks_usec() - _slice_start
	else:
		var ramp := _pick_ramp(coord)
		var chunk := await _build_chunk(coord, ramp)
		_pending_chunks.erase(coord)
		if _nearby(coord):
			if _horizon.has(coord):
				_horizon[coord].hide()
			_clear_fallback(coord)
			_chunks[coord] = chunk
			if ramp != null:
				_ramps[coord] = ramp
			add_child(chunk)
			_update_tree_shadows(chunk)
			if _deadline != 0:
				_fade_trees(chunk, false)
		else:
			chunk.free()
		last_chunk_us = _build_us + Time.get_ticks_usec() - _slice_start
	_unfinished = null
	_building = false


func _clear_fallback(coord: Vector2i) -> void:
	if _fallback.has(coord):
		_fallback[coord].hide()
		_fallback[coord].queue_free()
		_fallback.erase(coord)


func _retire_chunk(coord: Vector2i) -> void:
	var chunk := _chunks[coord]
	# Keep only the rendered surface until a coarse replacement exists. Collision
	# bodies and ramps are still removed at the original streaming boundary.
	if not _horizon.has(coord):
		var shell := Node3D.new()
		shell.position = chunk.position
		add_child(shell)
		_fallback[coord] = shell
		for child in chunk.get_children():
			if child is MeshInstance3D and child.material_override in [_terrain_material, _water_material]:
				child.reparent(shell, false)
	_fade_trees(chunk, true)


func _update_tree_shadows(chunk: Node3D) -> void:
	var distance := float([35,55,90][Graphics.foliage])
	var center := chunk.position + Vector3(32.,0.,32.)
	var offset := Vector2(center.x - _shadow_reference.x, center.z - _shadow_reference.z)
	var cast := offset.length_squared() <= (distance + 16.) * (distance + 16.)
	for tree: MultiMeshInstance3D in chunk.get_meta(&"tree_batches", []):
		tree.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _fade_trees(chunk: Node3D, outgoing: bool) -> void:
	var trees: Array = chunk.get_meta(&"tree_batches", [])
	if trees.is_empty():
		return
	var parent := chunk
	if outgoing:
		parent = Node3D.new()
		parent.position = chunk.position
		add_child(parent)
	var tween := parent.create_tween().set_parallel()
	for tree: MultiMeshInstance3D in trees:
		if outgoing:
			tree.reparent(parent, false)
			tree.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		else:
			tree.transparency = 1.
		tween.tween_property(tree, "transparency", 1. if outgoing else 0., .45)
	if outgoing:
		tween.chain().tween_callback(parent.queue_free)


func _prioritize_horizon() -> void:
	if _pending_horizon.is_empty():
		return
	var camera := get_viewport().get_camera_3d()
	if not camera:
		return
	var forward := -camera.global_transform.basis.z
	var direction := Vector2(forward.x, forward.z).normalized()
	if direction.dot(_view_priority) > .75 or direction.is_zero_approx():
		return
	_view_priority = direction
	# Keep the entire radius queued, but stream visible terrain first.
	var scores := {}
	for coord in _pending_horizon:
		var v := Vector2(coord - _center)
		scores[coord] = v.length_squared() + (24. if direction.dot(v) < -1. else 0.)
	_pending_horizon.sort_custom(func(a: Vector2i, b: Vector2i): return scores[a] > scores[b])


# Low-detail tiles around the normal riding area. The outer edges retain
# the 2 m vertex spacing so the two mesh resolutions meet without cracks.
func _update_horizon(center: Vector2i) -> void:
	_pending_horizon.clear()
	_view_priority = Vector2.ZERO
	var radius := _horizon_radius
	for coord in _fallback.keys():
		var delta: Vector2i = (coord - center).abs()
		if maxi(delta.x,delta.y) > radius:
			_clear_fallback(coord)
	for coord in _horizon.keys():
		var offset: Vector2i = coord-center
		if maxi(absi(offset.x),absi(offset.y)) > radius or radius == 0:
			_horizon[coord].queue_free()
			_horizon.erase(coord)
	if radius == 0:
		return
	for z in range(-radius,radius+1):
		for x in range(-radius,radius+1):
			var coord := center+Vector2i(x,z)
			var distant := maxi(absi(x),absi(z)) > CHUNK_RADIUS
			if distant and not _horizon.has(coord):
				_pending_horizon.append(coord)
			if _horizon.has(coord):
				_horizon[coord].visible = distant or not _chunks.has(coord)
	_pending_horizon.sort_custom(func(a: Vector2i,b: Vector2i):
		return a.distance_squared_to(center) > b.distance_squared_to(center))


func _build_horizon(coord: Vector2i) -> Node3D:
	var origin := Vector2(coord)*CHUNK_SIZE
	var tile := Node3D.new()
	_unfinished = tile
	tile.position = Vector3(origin.x,0,origin.y)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_custom_format(0,SurfaceTool.CUSTOM_RGBA8_UNORM)
	const STEP := 4
	var indices: Dictionary[Vector2i, int] = {}
	var alpine := origin.x >= MOUNTAIN_START
	st.set_color(Color.WHITE)
	st.set_normal(Vector3.UP)
	for z in range(0,CHUNK_SIZE,STEP):
		for x in range(0,CHUNK_SIZE,STEP):
			if x % 16 == 0 and _budget_used():
				await _resume_build
			var mid := Vector2i(x+2,z+2)
			var corner := Vector2i(x,z)
			for axis: Vector2i in [Vector2i.RIGHT,Vector2i.DOWN,Vector2i.LEFT,Vector2i.UP]:
				var edge := corner.y if axis.x else corner.x
				var spacing := ALPINE_STEP if alpine else GRID_STEP
				var stride := spacing if edge == 0 or edge == CHUNK_SIZE else STEP
				for n in range(0,STEP,stride):
					var next := corner+axis*stride
					for v: Vector2i in [mid,corner,next]:
						if not indices.has(v):
							indices[v] = indices.size()
							var p := origin + Vector2(v)
							var bank := water_distance(p)
							var coast_d := inland(p)
							st.set_uv(Vector2(_gravel(p,bank,coast_d) if alpine else .6,.5))
							st.set_uv2(Vector2(coast_d,bank))
							st.set_custom(0,Color(0,mountain_weight(p),0.))
							st.add_vertex(_vertex(origin,v.x,v.y))
						st.add_index(indices[v])
					corner = next
	if _budget_used():
		await _resume_build
	st.generate_normals()
	if _budget_used():
		await _resume_build
	var arrays := st.commit_to_arrays()
	await _add_water(tile,arrays)
	var ground := MeshInstance3D.new()
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	ground.mesh = mesh
	ground.material_override = _terrain_material
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	tile.add_child(ground)
	return tile

func total_length() -> float:
	return PROFILE_HALF_LENGTH * 2.0


func road_height(z: float) -> float:
	return height_at(0.0, z - PROFILE_HALF_LENGTH)


func rolling_resistance(surface_id: int) -> float:
	return ROLLING_RESISTANCE[clampi(surface_id, 0, ROLLING_RESISTANCE.size() - 1)]


# The map projects both world axes in reverse. Blend over a 120 m fringe.
func field_weight(p: Vector2) -> float:
	var d := p-Vector2(70,419)
	if absf(d.x) > 540. or absf(d.y) > 250.:
		return 0.
	d.y += 39.*sin(.009*d.x) + 10.*sin(.032*d.x)
	d.x += 18.*sin(.024*d.y)
	return 1.-smoothstep(.76,1.,Vector2(d.x/520.,d.y/200.).length())


func field_grain(p: Vector2) -> bool:
	return sin(p.x*.031+p.y*.013+sin(p.y*.026)) + .59*cos(p.y*.046-p.x*.012) >= 0.


func sand_weight(p: Vector2) -> float:
	if p.x > -220. or p.y > -220.:
		return 0.
	var west := -p.x + 85.*sin(p.y*.007) + 32.*sin(p.y*.021)
	var south := -p.y + 95.*sin(p.x*.006) + 30.*sin(p.x*.019)
	return smoothstep(355.,475.,minf(west,south))


func mountain_weight(p: Vector2) -> float:
	if p.x < 850.:
		return 0.
	var boundary := p.x-.00019*p.y*p.y+120.*sin(p.y*.006)+45.*sin(p.y*.017)
	return smoothstep(1020.,1270.,boundary)


# The first pass collects the lowland trails. Beyond it, each valley
# and saddle follows the same winding centreline as the rideable trail.
func _pass_x(p: Vector2) -> float:
	var bend := smoothstep(1140.,1370.,p.x)
	return p.x + lerpf(65.*_trail_noise.get_noise_2d(p.x,p.y),
		88.*sin(p.y*.009)+31.*sin(p.y*.021+p.x*.004)+.17*p.y,bend)


func _alpine_axes(p: Vector2, x: float) -> Vector2:
	var z := p.y + 94.*sin(p.x*.008+p.y*.003)+27.*sin(p.x*.027) - .48*(p.x-1100.)
	var spine := x - 1180. + 44.*sin(.011*p.y)
	var saddle := z - 380.*sin(p.y*.0017) + 105.*_trail_noise.get_noise_2d(p.x,p.y)
	return Vector2(wrapf(spine+192.,0.,384.)-192.,wrapf(saddle+247.,0.,494.)-247.)


func _mountains(p: Vector2, hills: float) -> float:
	# The watershed is independent of the trail network. Warp long ridges
	# with low-frequency noise, then break up their flanks at a finer scale.
	var warp := _height_noise.get_noise_2d(p.x*.46, p.y*.46)
	var q := p + Vector2(97., -61.) * warp
	var massif := _height_noise.get_noise_2d(q.x*.58 + 710., q.y*.42)
	var folds := _height_noise.get_noise_2d(q.x*1.4, q.y*.94 + 517.)
	var ridge := 1. - smoothstep(.0, .64, absf(massif))
	var shore := coast_radius(p.angle()) - p.length()
	var upland := 13. + 40.*ridge*ridge + 17.*warp + 13.*folds + hills*.25
	return lerpf(SEA_LEVEL + 4.5, upland, smoothstep(125., 480., shore))

func _base_sample(x: float, z: float) -> float:
	var hills := _height_noise.get_noise_2d(x, z) * HILL_AMPLITUDE
	var field := field_weight(Vector2(x,z))
	if field > 0.:
		return lerpf(hills,hills*.24+1.,field)
	var alpine := mountain_weight(Vector2(x,z))
	if alpine > 0.:
		var base := lerpf(hills,1.8*sin(x*.016)+1.4*cos(z*.013),smoothstep(0.,.48,alpine))
		return lerpf(base,_mountains(Vector2(x,z),base),alpine)
	var sand := sand_weight(Vector2(x,z))
	if sand == 0.:
		return hills
	var phase := .058*x + .025*z + 1.5*sin(z*.024)
	var dunes := 2.4*sin(phase) + .42*sin(2.*phase+.7)
	return lerpf(hills,hills*.45+dunes,sand)


# Odd harmonics keep opposite shores 4 km apart on every line through spawn.
func coast_radius(a: float) -> float:
	return ISLAND_RADIUS + 122.*sin(3.*a) + 77.*cos(5.*a) + 43.*sin(11.*a) + 19.*cos(23.*a) + 8.*sin(51.*a)


func inland(p: Vector2) -> float:
	if p.length_squared() < 1500.*1500.:
		return 500.
	return coast_radius(p.angle()) - p.length()


func can_ride(p: Vector2) -> bool:
	if inland(p) < BEACH_MARGIN:
		return false
	if on_bridge(p):
		return true
	var bank := water_distance(p)
	# Keep both wheels clear of the shoreline, including irregular lake rims.
	return bank >= 2.5 and (bank > 6. or height_at(p.x,p.y) > _water_level(inland(p)) + .25)


func limit_to_shore(previous: Vector3, destination: Vector3) -> Vector3:
	# Check the whole move, including jump trajectories and fast trainer input.
	var start := Vector2(previous.x,previous.z)
	var end := Vector2(destination.x,destination.z)
	var steps := maxi(1,ceili(start.distance_to(end)/.5))
	var safe := start
	for i in range(1,steps+1):
		var p := start.lerp(end,float(i)/steps)
		if not can_ride(p):
			return Vector3(safe.x,destination.y,safe.y)
		safe = p
	return destination

func _setup_sea() -> void:
	# Rings share the land outline. UV.y measures metres offshore for surf.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var bands := [-3., 0., 5., 25., 180., 1200.]
	for i in 1024:
		for j in bands.size() - 1:
			for corner in [0, 1, 2, 1, 3, 2]:
				var a: float = TAU * (i + (corner & 1)) / 1024.
				var d: float = bands[j + (corner >> 1)]
				var p := Vector2.from_angle(a) * (coast_radius(a) + d)
				st.set_uv(Vector2(0, d))
				st.set_normal(Vector3.UP)
				st.add_vertex(Vector3(p.x, SEA_LEVEL, p.y))
	var ocean := MeshInstance3D.new()
	ocean.name = "Sea"
	ocean.mesh = st.commit()
	var water := ShaderMaterial.new()
	water.shader = preload("res://scripts/sea.gdshader")
	ocean.material_override = water
	ocean.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ocean)


func _water_level(d: float) -> float:
	return SEA_LEVEL * (1. - smoothstep(48., 180., d))


func _deck_height(p: Vector2) -> float:
	if absf(p.x) < 1900.:
		return DECK
	var a := p.angle()
	return SEA_LEVEL + 3.6 + 1.15 * sin(12.*a) + .42 * sin(21.*a)


# Terrain height including the carved lake basin (the mesh, collisions and the
# bike's ground-following all use this).
func _height_sample(x: float, z: float) -> float:
	if x == MOUNTAIN_START and fmod(z,2.) != 0.:
		var z0 := floorf(z*.5)*2.
		return lerpf(_height_sample(x,z0),_height_sample(x,z0+2.),(z-z0)*.5)
	var p := Vector2(x,z)
	var road_sample := coast.road_sample(p)
	if road_sample.x <= 3.:
		return road_sample.y
	if x <= _mountain_surface.ORIGIN.x:
		return _ungraded_height(p, road_sample)
	return _mountain_surface.height(self, p, road_sample)


func _ungraded_height(p: Vector2, road_sample: Vector2) -> float:
	if road_sample.x <= 6.:
		return road_sample.y
	var natural := _natural_height(p.x, p.y)
	var blend := smoothstep(6., CoastRoute.TrainingLoop.SHOULDER, road_sample.x)
	return lerpf(road_sample.y, natural, blend)


func _natural_height(x: float, z: float) -> float:
	var d := inland(Vector2(x, z))
	if d < 180.:
		var beach := SEA_LEVEL + clampf(d, -20., 45.) * .105
		var land := lerpf(beach, _base_sample(x,z), smoothstep(25., 180., d))
		# A level cross-section and long rolling grades along the coast road.
		var offset := absf(d - CoastRoute.INSET)
		if offset < 22.:
			var a := atan2(z, x)
			var road := SEA_LEVEL + 3.6 + 1.15 * sin(12.*a) + .42 * sin(21.*a)
			land = lerpf(road, land, smoothstep(6., 22., offset))
		var shore_bank := water_distance(Vector2(x,z))
		if shore_bank >= 12.:
			return land
		var level := _water_level(d)
		var edge := level + DECK * clampf(shore_bank / 4., -2., 1.)
		if offset < 22.:
			edge += (_deck_height(Vector2(x,z)) - level - DECK) * smoothstep(0.,6.,shore_bank) * (1.-smoothstep(6.,22.,offset))
		return lerpf(edge,land,smoothstep(7.,12.,shore_bank))
	var p := Vector2(x,z)
	var bank := water_distance(p)
	var land := lerpf(DECK, _base_sample(x,z), smoothstep(9., 53., bank))
	if absf(x) < 52. and z > -12. and z < 86.:
		var edge := maxf(absf(x - 5.) - 30., absf(z - TOWN.y) - 30.)
		land = lerpf(DECK, land, smoothstep(0., 16., edge))
	land = lerpf(DECK, land, smoothstep(23., 49., village_distance(p)))
	# Keep takeoffs and landings on the same gentle grade. Blend into the
	# surrounding hills before applying the existing highway crossings.
	if x < -220. and x > PARK_FAR - 80. and z > -170. and z < 40.:
		var distance := park_distance(p)
		var grade := DECK + 1.4 * sin((x + 600.) * TAU / 224.) * smoothstep(36., 110., absf(x + 600.))
		var weight := smoothstep(220., 340., -x) * (1. - smoothstep(7., 42., distance))
		land = lerpf(land, grade, weight)
	var road := highway_distance(p)
	if road < 32.:
		var t := smoothstep(32.,-WEST-32.,absf(x))
		var grade := DECK + 3.5*sin(TAU*t)*smoothstep(9.,42.,bank)
		land = lerpf(grade,land,smoothstep(5.,32.,road))
	land = lerpf(land,2.,1.-smoothstep(27.,48.,p.distance_to(FARM)))
	if bank < 4.:
		return DECK * clampf(bank / 4., -2., 1.)
	return land


func height_at(x: float, z: float) -> float:
	# Interpolate the same triangles used by the terrain mesh, including at seams.
	var step := ALPINE_STEP if x >= MOUNTAIN_START else GRID_STEP
	var x0 := floorf(x / step) * step
	var z0 := floorf(z / step) * step
	var u := (x - x0) / step
	var v := (z - z0) / step
	var h10 := _height_sample(x0 + step, z0)
	var h01 := _height_sample(x0, z0 + step)
	if u + v <= 1.0:
		return _height_sample(x0, z0) * (1.0 - u - v) + h10 * u + h01 * v
	return _height_sample(x0 + step, z0 + step) * (u + v - 1.0) + h10 * (1.0 - v) + h01 * (1.0 - u)


func gradient_along(x: float, z: float, dx: float, dz: float) -> float:
	var step := 2.0
	return (_road_height_at(x + dx * step, z + dz * step) - _road_height_at(x - dx * step, z - dz * step)) / (2.0 * step)


func water_distance(p: Vector2) -> float:
	var nearest := rivers.bank(p)
	for lake: Vector4 in LAKES:
		var offset := p - Vector2(lake.x,lake.y)
		if absf(offset.x) > lake.z*1.25+110. or absf(offset.y) > lake.w*1.25+110.:
			continue
		var q := offset / Vector2(lake.z,lake.w)
		var a := q.angle()
		var rim := 1. + .14*sin(3.*a+lake.x) + .08*cos(5.*a+lake.y) + .035*sin(9.*a)
		nearest = minf(nearest,(q.length()-rim)*minf(lake.z,lake.w))
	return nearest


# Three cross-island roads meet two winding north-south roads.
const CROSSINGS := [-470.,90.,530.]


func corner_radius(side: float, row: float) -> float:
	if row == 90.:
		return 0.
	return (86. if side < 0. else 137.) if row < 0. else (114. if side < 0. else 75.)


func highway_z(x: float, row := 90.) -> float:
	var t := smoothstep(32.,-WEST-32.,absf(x))
	if row == 90.:
		return 90. - (108. if x < 0. else 73.)*pow(sin(PI*t),2.) + 12.*sin(TAU*t)
	var weight := smoothstep(0.,134.,600.-absf(x)-corner_radius(x,row))
	var drift := 49.*sin(x*.009 + row) + 26.*sin(x*.017) + 11.*cos(x*.031)
	if row > 0.:
		drift *= smoothstep(22.,132.,absf(x-FARM.x))
		drift *= smoothstep(65.,148.,absf(x+350.))
	return row + weight*drift


func highway_x(z: float, side: float) -> float:
	# Straight through both villages, bridge decks and junctions.
	var t := smoothstep(-470.+corner_radius(side,-470.),40.,z) if z < 150. else smoothstep(185.,530.-corner_radius(side,530.),z)
	var bend := 68.*sin(.014*z+side*2.) + 31.*cos(.029*z) + 27.*side
	var envelope := sin(PI*t)
	return side*(600.+envelope*envelope*bend)


func highway_axes(p: Vector2) -> Vector2:
	var row := -470. if p.y < -200. else (90. if p.y < 310. else 530.)
	var radius := corner_radius(p.x,row)
	if radius > 0.:
		var corner := Vector2(absf(p.x)-600.+radius,(p.y-row)*signf(row)+radius)
		if corner.x > 0. and corner.y > 0.:
			return Vector2(corner.length()-radius,100.)
	return Vector2(p.x-highway_x(p.y,signf(p.x) if p.x != 0. else 1.), p.y-highway_z(p.x,row))


func highway_distance(p: Vector2) -> float:
	# Include the full highway bends and their 32 m grading shoulders.
	if absf(p.x) > 770. or p.y < -590. or p.y > 650.:
		return 100.
	var axes := highway_axes(p).abs()
	var vertical := maxf(axes.x,maxf(-470.-p.y,p.y-530.))
	vertical = maxf(vertical,17.5-absf(p.y-150.))
	return minf(vertical,maxf(axes.y,absf(p.x)-600.))

func village_distance(p: Vector2) -> float:
	var d := (p-VILLAGE).abs()
	d.x = minf(d.x,absf(p.x-WEST))
	return maxf(d.x,d.y-5.)


func bridge_offset(p: Vector2) -> Vector2:
	return rivers.bridge_offset(p)


func on_bridge(p: Vector2) -> bool:
	var b := bridge_offset(p)
	return b.x <= 3. and b.y <= 14.


func _reserved(x: float, z: float, margin := 0.) -> bool:
	var p := Vector2(x,z)
	if absf(x - 5.) < 30. + margin and absf(z - TOWN.y) < 30. + margin:
		return true
	if coast.road_sample(p).x < 5. + margin:
		return true
	return highway_distance(p) < 5.+margin or water_distance(p) < margin + 2. or village_distance(p) < 21.+margin or (bridge_offset(p).x < 5.+margin and bridge_offset(p).y < 27.+margin)


# Follow irregular noise contours with a winding through-trail. Access spurs
# connect each bridge to both bank paths even when the contour turns away.
func _trail_axes(p: Vector2) -> Vector2:
	if p.x >= MOUNTAIN_START:
		var pass_x := _pass_x(p)
		if pass_x >= 1100.:
			return _alpine_axes(p,pass_x)
	var warp := _trail_noise.get_noise_2d(p.x,p.y)
	var x := p.x + 82.*warp + 43.*sin(.009*p.y + .003*p.x)
	var z := p.y + 79.*_trail_noise.get_noise_2d(p.y+340.,-p.x) + 52.*sin(.012*p.x)
	var path := _trail_noise.get_noise_2d(x*1.25 + 713.,z*1.25 - 182.) * 107.
	var through := z + .32*x + 34.*sin(x*.018)
	var bends := wrapf(through + 127.,0.,254.) - 127.
	if absf(p.x) < 70. and absf(p.y) < 125.:
		var lane := p.x - 11.*sin(.046*p.y)*smoothstep(8.,56.,absf(p.y))*(1.-smoothstep(54.,90.,absf(p.y)))
		path = minf(absf(path),maxf(absf(lane),absf(p.y)-110.))
	return Vector2(path,bends)
func _road_distance(p: Vector2) -> float:
	var axes := _trail_axes(p).abs()
	return minf(axes.x,axes.y)*.042


func _gravel(p: Vector2, bank: float, coast_d: float) -> float:
	# Shared width normalization for terrain, vegetation and surface physics.
	return _raw_gravel(p,bank,coast_d) / lerpf(1.,.65,sand_weight(p))

func _raw_gravel(p: Vector2, bank: float, coast_d: float) -> float:
	if absf(p.x - 5.) < 30. and p.y > 0. and p.y < 70.:
		var lane := minf(absf(p.x), absf(p.y - TOWN.y))
		var edge_blend := maxf(absf(p.x - 5.) - 23., absf(p.y - 35.) - 28.)
		if edge_blend <= 0.:
			return lane * .034
		return lerpf(lane * .034, _natural_gravel(p, bank, coast_d), smoothstep(0., 7., edge_blend))
	return _natural_gravel(p, bank, coast_d)


func _natural_gravel(p: Vector2, bank: float, coast_d: float) -> float:
	# Every clipped line terminates on a continuous perimeter trail.
	var rim := minf(bank-12.,village_distance(p)-21.)
	var edge := minf(rim,coast_d-34.)
	var path := minf(absf(edge)*.042,maxf(-edge*.042,_road_distance(p)))
	if p.y >= FARM.y and p.y <= 532.:
		path = minf(path,absf(p.x-FARM.x)*.042)
	var bridge := bridge_offset(p)
	path = minf(path,maxf(bridge.x,bridge.y-25.)*.042)
	if p.y > 60. and p.y < 150.:
		path = minf(path,minf(absf(p.x),absf(p.x-WEST))*.042)
	return minf(path, minf(park_distance(p), coast.road_sample(p).x) * .032)


func _trail_distance(x: float, z: float) -> float:
	var p := Vector2(x,z)
	return _gravel(p,water_distance(p),inland(p))

func surface_at(x: float, z: float) -> int:
	if highway_distance(Vector2(x,z)) <= LANE_EDGE:
		return SURFACE_ASPHALT
	if _trail_distance(x,z) < .13:
		return SURFACE_SAND if sand_weight(Vector2(x,z)) >= .5 else SURFACE_GRAVEL
	return SURFACE_SAND if sand_weight(Vector2(x,z)) >= .5 else SURFACE_GRASS


func park_bend(x: float) -> float:
	var weight := smoothstep(PARK_FAR,PARK_FAR+160.,x) * (1.-smoothstep(-875.,-670.,x))
	return weight * (14.*sin(.013*x) + 5.*cos(.021*x))


func park_distance(p: Vector2) -> float:
	if p.x > 10. or p.x < PARK_FAR - 80. or p.y > 38. or p.y < -168.:
		return 100.
	var nearest := Vector2(clampf(p.x, PARK_FAR, PARK_NEAR), PARK_Z + park_bend(p.x))
	var loop := absf(p.distance_to(nearest) - PARK_RADIUS)
	var entry := Vector2(PARK_NEAR, PARK_Z + PARK_RADIUS)
	return minf(loop, p.distance_to(Geometry2D.get_closest_point_to_segment(p, Vector2.ZERO, entry)))


func _pick_ramp(coord: Vector2i) -> Ramp:
	# Keep the approach clear on either side of the highway crossing.
	if coord.y != -1 and coord.y != -2:
		return null
	var p := (Vector2(coord) + Vector2(.5,.5)) * CHUNK_SIZE
	if p.x <= PARK_FAR or p.x >= PARK_NEAR or highway_distance(p) < 32.:
		return null
	p.y += park_bend(p.x)
	if absf(p.y) + 10. > -p.x * tan(PARK_HALF_ANGLE) or inland(p) < 55.:
		return null
	var big := coord.y == -2 and coord.x % 2 == 0
	var axis := Vector2(2.,park_bend(p.x+1.)-park_bend(p.x-1.))
	return Ramp.new(p, axis, big)


func near_big_jump(p: Vector2) -> bool:
	for ramp: Ramp in _ramps.values():
		if ramp.big and p.distance_squared_to(ramp.center) < 17. * 17.:
			return true
	return false


func _clear_for_jump(point: Vector2, ramp: Ramp) -> bool:
	return park_distance(point) < 9. or (ramp != null and point.distance_squared_to(ramp.center) < 144.)


func _road_height_at(x: float, z: float) -> float:
	return _deck_height(Vector2(x,z)) if on_bridge(Vector2(x,z)) else height_at(x,z)


func riding_height(x: float, z: float) -> float:
	var y := _road_height_at(x,z)
	var point := Vector2(x, z)
	for ramp: Ramp in _ramps.values():
		if point.distance_squared_to(ramp.center) < 49.:
			return y + ramp.lift(point)
	return y


func jump_speed(before: Vector3, after: Vector3, delta: float) -> float:
	var point := Vector2(after.x, after.z)
	for ramp: Ramp in _ramps.values():
		if point.distance_squared_to(ramp.center) < 9.:
			return ramp.launch_velocity(Vector2(before.x, before.z), point, delta)
	return 0.


func _build_chunk(coord: Vector2i, ramp: Ramp) -> Node3D:
	var chunk := Node3D.new()
	_unfinished = chunk
	chunk.name = "Chunk_%d_%d" % [coord.x, coord.y]
	var origin := Vector2(coord) * CHUNK_SIZE
	chunk.position = Vector3(origin.x, 0.0, origin.y)

	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_custom_format(0,SurfaceTool.CUSTOM_RGBA8_UNORM)
	var grid := GroundGrid.new()
	if origin.x >= MOUNTAIN_START:
		await _build_alpine_grid(surface,origin)
	else:
		# Adjacent triangles share samples, but keep their original flat normals.
		for z in GroundGrid.SIDE:
			if _budget_used():
				await _resume_build
			for x in GroundGrid.SIDE:
				var world := origin + Vector2(x, z) * GRID_STEP
				var h := _height_sample(world.x, world.y)
				grid.heights.append(h)
				grid.points.append(Vector3(x * GRID_STEP, h, z * GRID_STEP))
				_ground_attributes(grid, world)
		for z in GroundGrid.SIDE - 1:
			if _budget_used():
				await _resume_build
			for x in GroundGrid.SIDE - 1:
				var i := z * GroundGrid.SIDE + x
				grid.triangle(surface, i, i + 1, i + GroundGrid.SIDE)
				grid.triangle(surface, i + 1, i + GroundGrid.SIDE + 1, i + GroundGrid.SIDE)

	if _budget_used():
		await _resume_build
	var arrays := surface.commit_to_arrays()
	await _add_water(chunk,arrays)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	var ground := MeshInstance3D.new()
	ground.mesh = mesh
	ground.material_override = _terrain_material
	chunk.add_child(ground)
	if ramp != null:
		chunk.add_child(ramp.build(origin, height_at))
	await _scatter(chunk, origin, coord, ramp, grid)
	_add_street_lamps(chunk, origin)
	return chunk


func _vertex(origin: Vector2, x: int, z: int) -> Vector3:
	return Vector3(x, _height_sample(origin.x + x, origin.y + z), z)


# Shared vertices and a one-cell border give matching smooth normals
# on both sides of each streaming boundary.
func _build_alpine_grid(surface: SurfaceTool, origin: Vector2) -> void:
	var side := CHUNK_SIZE / ALPINE_STEP + 1
	var stride := side+2
	var heights := PackedFloat32Array()
	heights.resize(stride*stride)
	for z in stride:
		if _budget_used():
			await _resume_build
		for x in stride:
			heights[z*stride+x] = _height_sample(origin.x+(x-1)*ALPINE_STEP,origin.y+(z-1)*ALPINE_STEP)
	for z in side:
		if _budget_used():
			await _resume_build
		for x in side:
			var k := (z+1)*stride+x+1
			var p := origin+Vector2(x,z)*ALPINE_STEP
			var normal := Vector3(heights[k-1]-heights[k+1],2.*ALPINE_STEP,heights[k-stride]-heights[k+stride])
			surface.set_normal(normal.normalized())
			surface.set_custom(0,Color(0,mountain_weight(p),0.))
			surface.set_color(Color.WHITE)
			var d := inland(p)
			var bank := water_distance(p)
			surface.set_uv2(Vector2(d,bank))
			surface.set_uv(Vector2(_gravel(p,bank,d),.5+.8*_color_noise.get_noise_2d(p.x,p.y)))
			surface.add_vertex(Vector3(x*ALPINE_STEP,heights[k],z*ALPINE_STEP))
			if x > 0 and z > 0:
				var i := z*side+x
				for index in [i-side-1,i-side,i-1,i-side,i,i-1]:
					surface.add_index(index)

class GroundGrid:
	const SIDE := CHUNK_SIZE / GRID_STEP + 1
	var heights := PackedFloat64Array()
	var points := PackedVector3Array()
	var custom := PackedColorArray()
	var colors := PackedColorArray()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()

	func triangle(surface: SurfaceTool, a: int, b: int, c: int) -> void:
		var normal := (points[c] - points[a]).cross(points[b] - points[a]).normalized()
		surface.set_normal(normal)
		for i: int in [a, b, c]:
			surface.set_custom(0, custom[i])
			surface.set_uv2(uv2[i])
			surface.set_color(colors[i])
			surface.set_uv(uv[i])
			surface.add_vertex(points[i])

	# Same interpolation and precision as height_at, scoped to this build only.
	func scatter_height(world: Vector2, origin: Vector2, terrain: WorldGenerator) -> float:
		var p := world - origin
		if heights.is_empty() or p.x < 0. or p.y < 0. or p.x >= CHUNK_SIZE or p.y >= CHUNK_SIZE:
			return terrain.height_at(world.x, world.y)
		var x := floori(p.x / GRID_STEP)
		var z := floori(p.y / GRID_STEP)
		var u := (p.x - x * GRID_STEP) / GRID_STEP
		var v := (p.y - z * GRID_STEP) / GRID_STEP
		var i := z * SIDE + x
		if u + v <= 1.:
			return heights[i] * (1. - u - v) + heights[i+1] * u + heights[i+SIDE] * v
		return heights[i+SIDE+1] * (u+v-1.) + heights[i+1] * (1.-v) + heights[i+SIDE] * (1.-u)


func _ground_attributes(grid: GroundGrid, world: Vector2) -> void:
	var bank := water_distance(world)
	var coast_d := inland(world)
	var dirt := 1. - smoothstep(3., 5., park_distance(world))
	grid.custom.append(Color(sand_weight(world),mountain_weight(world),field_weight(world),dirt))
	grid.uv2.append(Vector2(coast_d, bank))
	var axes := highway_axes(world)
	var limits := Vector2(maxf(maxf(-470.-world.y,world.y-530.),17.5-absf(world.y-150.)),absf(world.x)-600.)
	if absf(axes.x) > 15.:
		limits.x = 10.
	if absf(axes.y) > 15.:
		limits.y = 10.
	grid.colors.append(Color(clampf(.5+axes.x/20.,0.,1.),clampf(.5+axes.y/20.,0.,1.),
		clampf(limits.x/10.,0.,1.),clampf(limits.y/10.,0.,1.)))
	grid.uv.append(Vector2(_gravel(world,bank,coast_d),
		.5 + .8 * _color_noise.get_noise_2d(world.x, world.y)))


# A small tuft of thin tapered blades, colour-graded from a dark base to a
# lighter tip. One mesh is shared by every grass instance in the world.
func _build_grass_mesh(pilot := false) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 90210
	var blades := 24 if pilot else 7
	var base_color := Color("315d38") if pilot else Color("438447")
	var tip_color := Color("83a94d") if pilot else Color("bfdb54")
	for b in range(blades):
		var ang := TAU * float(b) / float(blades) + rng.randf_range(-0.4, 0.4)
		var dir := Vector2(cos(ang), sin(ang))
		var root := dir * rng.randf_range(0.02, 0.12)
		var blade_height := rng.randf_range(0.18, 0.40) if pilot else rng.randf_range(0.15, 0.34)
		var half_w := rng.randf_range(0.009, 0.018) if pilot else rng.randf_range(0.022, 0.045)
		var side := Vector3(-dir.y, 0.0, dir.x) * half_w
		var base := Vector3(root.x, 0.0, root.y)
		var tip := Vector3(root.x + dir.x * blade_height * 0.4, blade_height, root.y + dir.y * blade_height * 0.4)
		var c_base := base_color * rng.randf_range(0.8, 1.2)
		if pilot:
			var mid := base.lerp(tip,.55) - Vector3(dir.x,0,dir.y)*blade_height*.10
			var points := [base-side,base+side,mid+side*.65,base-side,mid+side*.65,mid-side*.65,mid-side*.65,mid+side*.65,tip]
			for i in points.size():
				st.set_normal(Vector3.UP)
				st.set_color(c_base.lerp(tip_color,clampf(points[i].y/blade_height,0.,1.)))
				st.add_vertex(points[i])
			continue
		st.set_normal(Vector3.UP)
		st.set_color(c_base)
		st.add_vertex(base - side)
		st.set_color(c_base)
		st.add_vertex(base + side)
		st.set_color(tip_color)
		st.add_vertex(tip)
	st.set_material(_grass_material)
	return st.commit()


func _push_xform(dict: Dictionary, key: String, xform: Transform3D) -> void:
	var arr: Array = dict.get(key, [])
	arr.append(xform)
	dict[key] = arr


# Keep the obstacle RNG sequence intact. Only the visual species changes.
func _forest_species(p: Vector2, alpine: float, fallback: String) -> String:
	var patch := _color_noise.get_noise_2d(p.x*.12+91.,p.y*.12-42.)
	var roll := _grass_sample(p)
	var spruce := smoothstep(.16,.86,alpine+.13*patch)
	var pine := 1.-smoothstep(85.,255.,inland(p)+patch*48.)
	var grove := smoothstep(.22,.48,patch)*(1.-smoothstep(35.,160.,water_distance(p)))* (1.-alpine)
	if roll < grove*.65:
		return "birch"
	if roll < grove*.65+spruce*.24:
		return "spruce"
	if roll > 1.-pine*.28:
		return "fir"
	return fallback if fallback != "birch" else "oak"


func _scatter(chunk: Node3D, origin: Vector2, coord: Vector2i, ramp: Ramp, grid: GroundGrid) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(coord)
	var trees: Dictionary = {}
	var bushes: Dictionary = {}
	var rocks: Array[Transform3D] = []
	var sandstone: Array[Transform3D] = []
	var cacti: Array[Transform3D] = []
	var logs: Array[Transform3D] = []
	var stems: Array[Transform3D] = []
	var caps: Array[Transform3D] = []
	var flowers: Array[Transform3D] = []
	var grass: Array[Transform3D] = []
	var reeds: Array[Transform3D] = []
	var sedges: Array[Transform3D] = []
	var rushes: Array[Transform3D] = []
	var lilies: Array[Transform3D] = []
	var aquatic: Array[Transform3D] = []
	var bankstones: Array[Transform3D] = []

	# Jittered grid of many different tree species; kept clear of the spawn and
	# thinned right next to the path so the trail stays ridable.
	for z in range(3, CHUNK_SIZE, 6):
		if _budget_used():
			await _resume_build
		for x in range(3, CHUNK_SIZE, 6):
			var local := Vector2(x + rng.randf_range(-2.4, 2.4), z + rng.randf_range(-2.4, 2.4))
			var world := origin + local
			if field_weight(world) > .3 or inland(world) < 42. or world.length_squared() < 100.0 or _clear_for_jump(world, ramp) or _reserved(world.x, world.y, 2.0):
				continue
			var forest_patch := _color_noise.get_noise_2d(world.x*.065+314.,world.y*.065-127.)
			var density := lerpf(.12,.95,smoothstep(-.28,.30,forest_patch))
			if rng.randf() > density:
				continue
			var trail := _trail_distance(world.x, world.y)
			var pos := Vector3(local.x, grid.scatter_height(world, origin, self), local.y)
			var yaw := Basis(Vector3.UP, rng.randf_range(0.0, TAU))
			if trail < 0.16:
				continue
			var sand := sand_weight(world)
			if sand > 0. and rng.randf() < sand:
				if sand > .8 and trail > .22 and rng.randf() < .017:
					var size := rng.randf_range(.62,1.28)
					cacti.append(Transform3D(yaw.scaled(Vector3.ONE*size),pos))
					_add_tree_collider(chunk,pos,size)
				elif rng.randf() < .045:
					_push_xform(bushes,"heather",Transform3D(yaw.scaled(Vector3.ONE*.65),pos))
				continue
			var alpine := mountain_weight(world)
			if alpine > .1:
				if rng.randf() < alpine*smoothstep(30.,65.,pos.y)*.65 or rng.randf() < .20*alpine:
					continue
				if alpine > .5:
					var conifer := "fir" if rng.randf() < .5 else "spruce"
					_push_xform(trees,_forest_species(world,alpine,conifer),Transform3D(yaw,pos))
					_add_tree_collider(chunk,pos,1.)
					continue
			if trail < 0.23:
				if rng.randf() < 0.5:
					continue
				var bush: String = BUSHES[rng.randi_range(0, BUSHES.size() - 1)]
				_push_xform(bushes, bush, Transform3D(yaw.scaled(Vector3.ONE * rng.randf_range(0.6, 1.1)), pos))
			else:
				var tree: String = BIG_TREES[rng.randi_range(0, BIG_TREES.size() - 1)]
				var tree_scale := rng.randf_range(.65,1.35)
				if _grass_sample(world) < .16:
					tree_scale *= .65
				_push_xform(trees, _forest_species(world,alpine,tree), Transform3D(yaw.scaled(Vector3.ONE * tree_scale), pos))
				_add_tree_collider(chunk, pos, tree_scale)

	# Rocks, fallen logs and mushrooms, randomly and sparsely placed.
	for i in range(40):
		if i % 8 == 0 and _budget_used():
			await _resume_build
		var local := Vector2(rng.randf_range(1.0, 63.0), rng.randf_range(1.0, 63.0))
		var world := origin + local
		if field_weight(world) > .3 or inland(world) < 42. or world.length_squared() < 81.0 or _clear_for_jump(world, ramp) or _reserved(world.x, world.y, 2.0):
			continue
		var pos := Vector3(local.x, grid.scatter_height(world, origin, self), local.y)
		var yaw := Basis(Vector3.UP, rng.randf_range(0.0, TAU))
		if not _natural_prop_clear(world):
			continue
		var sand := sand_weight(world)
		if sand > 0. and rng.randf() < sand:
			if i % 4 == 0 and _trail_distance(world.x,world.y) > .23:
				var scale_x := rng.randf_range(.35,2.1)
				sandstone.append(Transform3D(yaw.scaled_local(Vector3(scale_x,scale_x*.8,scale_x*.68)),pos))
				var stone := SphereShape3D.new()
				stone.radius = scale_x*.67
				_add_obstacle(chunk,Transform3D(Basis.IDENTITY,pos),stone)
			continue
		if pos.y > 60. and mountain_weight(world) > .5:
			continue
		match i % 3:
			0:
				var radius := rng.randf_range(.20,.55)
				rocks.append(Transform3D(yaw.scaled_local(Vector3(radius,radius*rng.randf_range(.65,1.),radius*rng.randf_range(.8,1.3))),pos-Vector3.UP*.04))
			1:
				var axis := yaw.rotated(yaw.x, PI / 2.0)
				var width := rng.randf_range(.09,.16)
				logs.append(Transform3D(axis.scaled_local(Vector3(width,rng.randf_range(.65,1.4),width)),pos+Vector3.UP*width*.65))
			2:
				stems.append(Transform3D(yaw,pos+Vector3.UP*.075))
				caps.append(Transform3D(yaw,pos+Vector3.UP*.16))

	var pilot := true
	# Dense grass across the meadow, but almost none on the bare gravel trail.
	for i in range(GRASS_PER_CHUNK):
		if i % 32 == 0 and _budget_used():
			await _resume_build
		var local := Vector2(rng.randf_range(0.0, 63.0), rng.randf_range(0.0, 63.0))
		var world := origin + local
		if i % 2 == 0:
			var bank := water_distance(world)
			if bank > -.65 and bank < 3.4 and bridge_offset(world).x > 5. and inland(world) > 40. and _color_noise.get_noise_2d(world.x*1.7+240.,world.y*1.7) > .12:
				var root := Vector3(local.x,grid.scatter_height(world, origin, self)-.09,local.y)
				var scale := .65 + .65 * _grass_sample(world)
				var pose := Transform3D(Basis(Vector3.UP,i*2.4).scaled(Vector3.ONE*scale),root)
				if bank > 1.5:
					sedges.append(pose)
				elif i % 10 == 0:
					rushes.append(pose)
				else:
					reeds.append(pose)
		var sand := sand_weight(world)
		if sand > 0. and rng.randf() < sand:
			continue
		if field_weight(world) > .3 or inland(world) < 20. or _reserved(world.x, world.y) or _trail_distance(world.x, world.y) < .135:
			continue
		if rng.randf() < 0.1:
			continue
		var pos := Vector3(local.x, grid.scatter_height(world, origin, self) + 0.02, local.y)
		var yaw := Basis(Vector3.UP, rng.randf_range(0.0, TAU))
		if pos.y > 41. and mountain_weight(world) > .5:
			continue
		if i % 13 == 0:
			flowers.append(Transform3D(yaw, pos))
		var base_size := rng.randf_range(0.8, 1.5)
		# Pilot tufts use the finer grid below. Keep all seeded draws for flowers.
		if pilot:
			continue
		var habitat := _grass_habitat(world)
		if _grass_sample(world) < habitat.x:
			grass.append(Transform3D(yaw.scaled_local(Vector3(base_size,base_size*habitat.y,base_size)),pos))

	var undergrowth: Array[Transform3D] = []
	var canopy := PackedVector2Array()
	var first_tree := chunk.get_child_count()
	for species in trees:
		for pose: Transform3D in trees[species]:
			canopy.append(origin + Vector2(pose.origin.x, pose.origin.z))
		_add_pilot_plants(chunk, species, trees[species], pilot)
	var tree_batches := []
	for i in range(first_tree, chunk.get_child_count()):
		tree_batches.append(chunk.get_child(i))
	chunk.set_meta(&"tree_batches", tree_batches)
	chunk.set_meta(&"canopy", canopy)
	for species in bushes:
		_add_pilot_plants(chunk, species, bushes[species], pilot)
	if pilot:
		# Separate visual RNG: never change existing obstacle or tree placement.
		var detail_rng := RandomNumberGenerator.new()
		detail_rng.seed = hash(coord) + 17421
		var spacing := float([1.45,1.05,.72][Graphics.foliage])
		var side := ceili(64./spacing)
		for i in range(side*side):
			if i % 16 == 0 and _budget_used():
				await _resume_build
			var local := Vector2((i % side + detail_rng.randf_range(.15,.85))*spacing,(floori(float(i)/side)+detail_rng.randf_range(.15,.85))*spacing)
			if local.x >= 64. or local.y >= 64.:
				continue
			var world := origin + local
			# _reserved with a 1 m margin already excludes roads and banks.
			if _reserved(world.x,world.y,1.) or _clear_for_jump(world,ramp) or inland(world)<20.:
				continue
			var trail := _trail_distance(world.x, world.y)
			if trail < .13 or sand_weight(world) >= .5 or (mountain_weight(world) > .5 and grid.scatter_height(world, origin, self) > 60.):
				continue
			var habitat := _grass_habitat(world, trail)
			if _grass_sample(world) >= habitat.x:
				continue
			var pos := Vector3(local.x,grid.scatter_height(world, origin, self)+.015,local.y)
			var size := detail_rng.randf_range(.95,1.45)
			var yaw := Basis(Vector3.UP,detail_rng.randf_range(0.,TAU))
			grass.append(Transform3D(yaw.scaled_local(Vector3(size*1.35,size*habitat.y*.65,size*1.35)),pos))
			if i % 97 != 0 and i % 11 != 0:
				continue
			var patch := _color_noise.get_noise_2d(world.x*2.5,world.y*2.5)
			if i % 97 == 0 and patch > .15:
				flowers.append(Transform3D(yaw,pos))
			if i % 11 == 0 and patch > -.05:
				undergrowth.append(Transform3D(yaw.scaled(Vector3.ONE*detail_rng.randf_range(.7,1.3)),pos))
		flowers = flowers.filter(func(t: Transform3D): return _color_noise.get_noise_2d(origin.x+t.origin.x,origin.y+t.origin.z) > .05)
	_add_pilot_plants(chunk, "flowers", flowers, pilot, false)
	if pilot and not _pilot_assets.meshes.get("undergrowth", []).is_empty():
		_add_pilot_plants(chunk,"undergrowth",undergrowth,true,false)
	var bank_rng := RandomNumberGenerator.new()
	bank_rng.seed = hash(coord) + 38191
	for i in range(1100):
		if i % 32 == 0 and _budget_used():
			await _resume_build
		var local := Vector2(bank_rng.randf_range(0.,63.),bank_rng.randf_range(0.,63.))
		var world := origin + local
		var bank := water_distance(world)
		if bank < -5. or bank > 4.5 or on_bridge(world) or _clear_for_jump(world,ramp):
			continue
		if bank > 0. and (highway_distance(world)<5. or _trail_distance(world.x,world.y)<.18):
			continue
		var ground := grid.scatter_height(world, origin, self)
		var level := _water_level(inland(world))
		var depth := level-ground
		var pos := Vector3(local.x,ground,local.y)
		var yaw := Basis(Vector3.UP,bank_rng.randf_range(0.,TAU))
		var patch := _color_noise.get_noise_2d(world.x*2.,world.y*2.)
		# World-space geology fields keep clusters continuous across chunk borders.
		var geology := _color_noise.get_noise_2d(world.x*.055+721.,world.y*.055-391.)
		var pocket := _color_noise.get_noise_2d(world.x*.32-93.,world.y*.32+172.)
		var cluster := smoothstep(-.12,.42,geology)
		var density := lerpf(.025,.68,cluster*cluster)*lerpf(.45,1.3,smoothstep(-.4,.4,pocket))
		density *= 1.-smoothstep(.35,2.1,depth)
		if bank_rng.randf() < density and bankstones.size() < 96:
			var size_roll := bank_rng.randf()
			var radius := lerpf(.10,.42,pow(size_roll,1.8))
			if size_roll > .86:
				radius = bank_rng.randf_range(.48,1.15)
			var stone_pos := pos - Vector3.UP*radius*bank_rng.randf_range(.04,.20)
			var stone_basis := yaw * Basis(Vector3.RIGHT,bank_rng.randf_range(-.20,.20)) * Basis(Vector3.BACK,bank_rng.randf_range(-.18,.18))
			bankstones.append(Transform3D(stone_basis.scaled_local(Vector3(radius*bank_rng.randf_range(.75,1.25),radius*bank_rng.randf_range(.42,.85),radius*bank_rng.randf_range(.85,1.45))),stone_pos))
		elif depth > .12 and depth < 2.4 and bank < -.3:
			if depth < 1.1 and patch > .05 and i % 3 == 0:
				lilies.append(Transform3D(yaw.scaled(Vector3.ONE*bank_rng.randf_range(.65,1.3)),Vector3(local.x,level+.035,local.y)))
			elif patch > -.25:
				var plant_scale := minf(depth*.65,1.15)
				aquatic.append(Transform3D(yaw.scaled_local(Vector3(1.2,1.,1.2)*plant_scale),pos))
		elif depth < .25 and bank < 3.5 and patch > -.05:
			var pose := Transform3D(yaw.scaled(Vector3.ONE*bank_rng.randf_range(.65,1.25)),pos)
			if bank > 1.2:
				sedges.append(pose)
			elif i % 7 == 0:
				rushes.append(pose)
			else:
				reeds.append(pose)
	_add_instances(chunk,_plants["lily"],lilies,false,90.)
	_add_instances(chunk,_plants["aquatic"],aquatic,false,65.)
	if not _bank_rocks.is_empty():
		for k in _bank_rocks.size():
			var group: Array[Transform3D] = []
			for pose in bankstones:
				if posmod(hash(pose.origin + chunk.position),_bank_rocks.size()) == k:
					group.append(pose)
			_add_instances(chunk,_bank_rocks[k],group,false,90.)
	else:
		_add_instances(chunk,_plants["bankstone"],bankstones,false,90.)
	_add_instances(chunk, _pilot_rock, rocks)
	_add_instances(chunk, _sandstone, sandstone)
	_add_instances(chunk, _plants["cactus"], cacti)
	await _plant_fields(chunk,origin)
	_add_instances(chunk, _log, logs)
	_add_instances(chunk, _mushroom_stem, stems)
	_add_instances(chunk, _mushroom_cap, caps)
	if pilot:
		await _add_meadow_carpet(chunk,grass)
	else:
		_add_instances(chunk, _pilot_grass if pilot else _grass_mesh, grass, false)
	_add_instances(chunk, _plants["reeds"], reeds, false, 110.)
	_add_instances(chunk, _plants["sedge"], sedges, false, 85.)
	_add_instances(chunk, _plants["rushes"], rushes, false, 110.)


func _add_instances(chunk: Node3D, mesh: Mesh, transforms: Array, cast_shadow: bool = true, detail_range: float = 0.) -> void:
	if transforms.is_empty():
		return
	var instances := MultiMesh.new()
	instances.transform_format = MultiMesh.TRANSFORM_3D
	instances.mesh = mesh
	instances.instance_count = transforms.size()
	for i in transforms.size():
		instances.set_instance_transform(i, transforms[i])
	var visual := MultiMeshInstance3D.new()
	visual.multimesh = instances
	visual.extra_cull_margin = .5
	if detail_range > 0.:
		visual.set_meta(&"base_range", detail_range)
		visual.add_to_group("graphics_detail")
		Graphics.configure_detail(visual)
		visual.visibility_range_end_margin = 8.
		visual.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	if not cast_shadow:
		visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	chunk.add_child(visual)


func canopy_at(point: Vector2) -> float:
	# Only read tree positions from completed chunks within earshot.
	var density := 0.
	var low := Vector2i(((point - Vector2.ONE * 30.) / CHUNK_SIZE).floor())
	var high := Vector2i(((point + Vector2.ONE * 30.) / CHUNK_SIZE).floor())
	for x in range(low.x, high.x + 1):
		for z in range(low.y, high.y + 1):
			var chunk := _chunks.get(Vector2i(x, z)) as Node3D
			if chunk == null or not chunk.has_meta(&"canopy"):
				continue
			for tree: Vector2 in chunk.get_meta(&"canopy"):
				density += 1. - smoothstep(25., 900., point.distance_squared_to(tree))
	return smoothstep(0., 10., density)


func _add_tree_collider(chunk: Node3D, pos: Vector3, tree_scale: float) -> void:
	var shape := CylinderShape3D.new()
	shape.radius = TRUNK_RADIUS * tree_scale
	shape.height = TRUNK_HEIGHT * tree_scale
	_add_obstacle(chunk, Transform3D(Basis.IDENTITY, pos + Vector3.UP * shape.height * 0.5), shape)


func _add_obstacle(chunk: Node3D, placement: Transform3D, shape: Shape3D) -> void:
	var body := StaticBody3D.new()
	body.transform = placement
	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	chunk.add_child(body)


func _prop_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 1.0
	return material


# Copy only triangles intersecting the basin, with identical shoreline edges.
func _add_water(chunk: Node3D, arrays: Array) -> void:
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var banks: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var wet := false
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	var indexed := not indices.is_empty()
	for i in range(0,indices.size() if indexed else vertices.size(),3):
		if i % 768 == 0 and _budget_used():
			await _resume_build
		var a := indices[i] if indexed else i
		var b := indices[i+1] if indexed else i+1
		var c := indices[i+2] if indexed else i+2
		if minf(banks[a].y,minf(banks[b].y,banks[c].y)) >= 0.:
			continue
		wet = true
		for j: int in [a,b,c]:
			var v := vertices[j]
			st.set_uv(banks[j])
			st.set_normal(Vector3.UP)
			st.add_vertex(Vector3(v.x,_water_level(banks[j].x),v.z))
	if wet:
		var water := MeshInstance3D.new()
		water.mesh = st.commit()
		water.material_override = _water_material
		water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		chunk.add_child(water)


func _block(parent: Node3D, pos: Vector3, size: Vector3, tint: String, solid := false, wood_axis := -1) -> void:
	var part := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	box.material = _prop_material(Color(tint))
	if wood_axis >= 0:
		var wood := ShaderMaterial.new()
		wood.shader = preload("res://scripts/bridge_wood.gdshader")
		wood.set_shader_parameter("wood_color",Color(tint))
		wood.set_shader_parameter("grain_axis",wood_axis)
		box.material = wood
	part.mesh = box
	part.position = pos
	parent.add_child(part)
	if solid:
		var shape := BoxShape3D.new()
		shape.size = size
		_add_obstacle(parent,Transform3D(Basis.IDENTITY,pos),shape)


func _build_overlook(track, title: String) -> void:
	# Pick the clearer side of the crest. Stay in the vegetation-free shoulder.
	var crest := 0
	for i in track.points.size():
		if track._height[i] > track._height[crest]:
			crest = i
	var p: Vector2 = track.points[crest]
	var facing: Vector2 = (track.points[crest+1] - track.points[crest-1]).normalized().orthogonal()
	var a := p + facing * 14.
	var b := p - facing * 14.
	if height_at(a.x, a.y) > height_at(b.x, b.y):
		facing = -facing
	var center := p + facing * 4.
	var deck := Node3D.new()
	deck.position = Vector3(center.x, height_at(center.x, center.y) + .08, center.y)
	deck.rotation.y = facing.angle_to(Vector2.DOWN)
	add_child(deck)
	for i in 8:
		_block(deck, Vector3(0, -.07, -.875 + i * .25), Vector3(4, .14, .244), "a47b52", false, 0)
	for x in [-1.9, 0., 1.9]:
		_block(deck, Vector3(x, .04, .91), Vector3(.14, 2., .14), "735034", true, 1)
	for y in [.48, 1.]:
		_block(deck, Vector3(0, y, .91), Vector3(4., .1, .12), "966941", true, 0)
	var marker := Label3D.new()
	marker.text = "%s  ·  %.0f м" % [title, deck.position.y - SEA_LEVEL]
	marker.font_size = 48
	marker.pixel_size = .005
	marker.position = Vector3(0, 1.32, .91)
	marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	marker.visibility_range_end = 58.
	deck.add_child(marker)
	for child in deck.get_children():
		if child is MeshInstance3D:
			child.visibility_range_end = 160.


func _build_landmarks() -> void:
	for id in [13, 14, 15]:
		_build_overlook(coast.tracks[id], coast.COURSES[id][0])
	var town := preload("res://scripts/hanasato.gd").new()
	town.position = Vector3(TOWN.x, DECK, TOWN.y)
	add_child(town)
	_build_farm()
	for point in rivers.bridges:
		var bridge := Node3D.new()
		bridge.position = Vector3(point.x,_deck_height(point),point.y)
		add_child(bridge)
		_block(bridge,Vector3(0,-.17,0),Vector3(6,.3,28),"694633",false,2)
		for plank in 40:
			_block(bridge,Vector3(0,-.04,plank*.7-13.65),Vector3(6,.08,.69),
				"c59562" if plank%3 else "b78655",false,0)
		for side: int in [-1,1]:
			for z in range(-12,13,4):
				_block(bridge,Vector3(side*2.85,-1,z),Vector3(.26,4.4,.26),"694633")
			_block(bridge,Vector3(side*2.85,1,0),Vector3(.19,.18,27),"93613c",true,2)
			_block(bridge,Vector3(side*2.85,.48,0),Vector3(.12,.12,27),"825535",false,2)
	_build_village(0.)
	_build_village(WEST)


func _build_village(center_x: float) -> void:
	for side: int in [-1,1]:
		for i in 3:
			var house := Node3D.new()
			house.position = Vector3(center_x+side*12,DECK,VILLAGE.y+(i-1)*16)
			house.rotation.y = -side*PI*.5
			add_child(house)
			_block(house,Vector3(0,1.8,0),Vector3(8,3.8,7),["e7c491","bc7954","ecdfa9"][(i+side+3+int(center_x != 0.))%3],true)
			_block(house,Vector3(0,.18,0),Vector3(8.2,.4,7.2),"71685e")
			var roof := MeshInstance3D.new()
			var prism := PrismMesh.new()
			prism.size = Vector3(9.4,2.7,8.3)
			prism.material = _prop_material(Color("994837" if i != 1 else "385664"))
			roof.mesh = prism
			roof.position.y = 5.
			house.add_child(roof)
			_block(house,Vector3(2,5,-2),Vector3(.8,3,.8),"814739")
			_block(house,Vector3(0,1.2,3.59),Vector3(1.4,2.4,.22),"573827")
			for x in [-2.5,2.5]:
				_block(house,Vector3(x,2,3.54),Vector3(1.7,1.6,.15),"fff2d6")
				for pane in [-.36,.36]:
					_block(house,Vector3(x+pane,2,3.63),Vector3(.63,1.3,.06),"416476")

func _plant_fields(chunk: Node3D, origin: Vector2) -> void:
	if field_weight(origin+Vector2(32,32)) == 0.:
		return
	var wheat: Array[Transform3D] = []
	var crops: Array[Transform3D] = []
	for x in CHUNK_SIZE:
		if _budget_used():
			await _resume_build
		for z in CHUNK_SIZE:
			var p := origin+Vector2(x+.4,z)
			if field_weight(p)<.33 or p.distance_squared_to(FARM)<729.:
				continue
			if highway_distance(p)<5. or _trail_distance(p.x,p.y)<.2 or water_distance(p)<4.:
				continue
			var pose := Transform3D(Basis.IDENTITY,Vector3(x+.4,height_at(p.x,p.y),z))
			if field_grain(p):
				wheat.append(pose)
			else:
				crops.append(pose)
	_add_instances(chunk,_plants["wheat"],wheat,false)
	_add_instances(chunk,_plants["crop"],crops,false)


func _farm_round(parent: Node3D, pos: Vector3, radius: float, h: float, top: float, tint: String) -> void:
	var part := MeshInstance3D.new()
	var shape := CylinderMesh.new()
	shape.bottom_radius = radius
	shape.top_radius = top
	shape.height = h
	shape.radial_segments = 16
	shape.material = _prop_material(Color(tint))
	part.mesh = shape
	part.position = pos
	parent.add_child(part)


func _build_farm() -> void:
	var yard := Node3D.new()
	yard.name = "Farm"
	yard.position = Vector3(FARM.x,2.,FARM.y)
	add_child(yard)
	for barn in [true,false]:
		var house := Node3D.new()
		yard.add_child(house)
		house.position = Vector3(0,0,-8) if barn else Vector3(15,0,4)
		var h := 6. if barn else 3.6
		var w := 14. if barn else 9.
		var depth := 15. if barn else 8.
		_block(house,Vector3(0,h*.5-.1,0),Vector3(w,h+.2,depth),"b33d2c" if barn else "ffe4b2",true)
		var roof := MeshInstance3D.new()
		var prism := PrismMesh.new()
		prism.size = Vector3(w+1.,h*.65,depth+1.)
		prism.material = _prop_material(Color("364956" if barn else "96402a"))
		roof.mesh = prism
		roof.position.y = h*1.325-.05
		house.add_child(roof)
		var front := depth*.5+.07
		_block(house,Vector3(0,h*.35,front),Vector3(w*.39,h*.7,.2),"572f21")
		for side in [-1,1]:
			_block(house,Vector3(side*w*.2,h*.35,front+.1),Vector3(.19,h*.7,.15),"ffefce")
			_block(house,Vector3(side*w*.49,h*.5,front),Vector3(.24,h,.2),"ffefce")
			_block(house,Vector3(side*w*.35,h*.55,front),Vector3(1.45,1.35,.2),"314956")
			if barn:
				_block(house,Vector3(0,2.1,front+.17),Vector3(6.7,.17,.1),"ffefce")
				house.get_child(-1).rotation.z = side*.64
		_block(house,Vector3(0,h*.72,front+.1),Vector3(w*.42,.23,.22),"ffefce")
		_block(house,Vector3(0,h,front),Vector3(w,.23,.22),"ffefce")
	var silo := Vector3(-12,0,-9)
	_farm_round(yard,silo+Vector3.UP*6.,3.,12.,3.,"a5b6b9")
	_farm_round(yard,silo+Vector3.UP*13.,3.3,2.,.15,"4e616b")
	for i in 6:
		_farm_round(yard,silo+Vector3.UP*(1.+i*2.),3.04,.13,3.04,"516674")
	var cylinder := CylinderShape3D.new()
	cylinder.radius = 3.
	cylinder.height = 12.
	_add_obstacle(yard,Transform3D(Basis.IDENTITY,silo+Vector3.UP*6.),cylinder)
	for i in 5:
		var hay := Vector3(-12+(i%3)*3.,.75+1.5*(i/3),5)
		if i>=3:
			hay.x+=1.5
		_block(yard,hay,Vector3(2.94,1.48,2.),"dfa33e",true)
		for side in [-1,1]:
			_block(yard,hay+Vector3.RIGHT*side*.92,Vector3(.1,1.51,2.03),"916635")
	for side in [-1,1]:
		for i in 6:
			_block(yard,Vector3(side*(5+i*2),.65,15),Vector3(.17,1.3,.17),"825035")
		for h in [.45,1.]:
			_block(yard,Vector3(side*10,h,15),Vector3(10.,.15,.12),"b0784a",true)


# Roadside furniture is streamed with the terrain, not the entire island.
func _add_street_lamps(chunk: Node3D, origin: Vector2) -> void:
	var spacing := 32
	for axis in range(2):
		var start := origin.y if axis == 0 else origin.x
		for i in range(ceili(start / spacing), ceili((start + CHUNK_SIZE) / spacing)):
			var along := float(i * spacing)
			var side := 1. if i % 2 == 0 else -1.
			var centers: Array[Vector2] = []
			if axis == 0:
				for road_side in [-1.,1.]:
					centers.append(Vector2(highway_x(along, road_side), along))
			else:
				for row in [-470.,90.,530.]:
					centers.append(Vector2(along, highway_z(along,row)))
			for center in centers:
				if highway_distance(center) > .8:
					continue
				var offset := Vector2(side * 5.5,0) if axis == 0 else Vector2(0,side * 5.5)
				var p := center + offset
				if p.x < origin.x or p.x >= origin.x + CHUNK_SIZE or p.y < origin.y or p.y >= origin.y + CHUNK_SIZE:
					continue
				if highway_distance(p) < LANE_EDGE + .7 or inland(p) < 3. or water_distance(p) < 3.:
					continue
				_make_street_lamp(chunk, p-origin, height_at(p.x,p.y), -offset.normalized(), false)
	for cx in [0., WEST]:
		for z in [-24.,-8.,8.,24.]:
			var p := Vector2(cx+5.8,VILLAGE.y+z)
			if p.x >= origin.x and p.x < origin.x+CHUNK_SIZE and p.y >= origin.y and p.y < origin.y+CHUNK_SIZE and highway_distance(p) > LANE_EDGE + .7:
				_make_street_lamp(chunk,p-origin,height_at(p.x,p.y),Vector2.LEFT,true)

func _make_street_lamp(parent: Node3D, p: Vector2, y: float, toward: Vector2, village: bool) -> void:
	var root := Node3D.new()
	root.position = Vector3(p.x,y,p.y)
	parent.add_child(root)
	root.rotation.y = atan2(toward.x,toward.y)
	var fixture := (VILLAGE_LAMP if village else ROAD_LAMP).instantiate() as Node3D
	root.add_child(fixture)
	# The bracket faces local +Z. Offset its back plate to the pole surface.
	var source := Vector3(0,3.265,0)
	if not village:
		var pole := MeshInstance3D.new()
		var shaft := CylinderMesh.new()
		shaft.top_radius = .085
		shaft.bottom_radius = .145
		shaft.height = 5.95
		shaft.radial_segments = 20
		shaft.rings = 1
		var steel := _prop_material(Color("#39434b"))
		steel.metallic = .65
		steel.roughness = .42
		shaft.material = steel
		pole.mesh = shaft
		pole.visibility_range_end = 160.
		pole.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pole.position.y = 2.88
		root.add_child(pole)
		fixture.position = Vector3(0,5.55,.077)
		fixture.scale = Vector3.ONE*1.35
		source = fixture.transform * Vector3(0,.674,.614)
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("#e6dfcc")
	material.emission_enabled = true
	material.emission = Color("#ffd39a") if village else Color("#e5efff")
	material.emission_energy_multiplier = 0.
	var glass := StandardMaterial3D.new()
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.albedo_color = Color(.78,.89,.97,.19)
	glass.roughness = .16
	var parts := fixture.find_children("*","MeshInstance3D",true,false)
	if fixture is MeshInstance3D:
		parts.append(fixture)
	for part in parts:
		part.visibility_range_end = 115. if village else 160.
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for i in part.mesh.get_surface_count():
			var name_tag: String = part.mesh.surface_get_material(i).resource_name
			if name_tag.ends_with("_glass"):
				part.set_surface_override_material(i,glass)
			elif name_tag.ends_with("_bulb"):
				part.set_surface_override_material(i,material)
	var light := OmniLight3D.new()
	light.position = source - Vector3.UP*.16
	light.light_color = material.emission
	light.omni_range = 12. if village else 19.
	light.light_energy = 0.
	light.shadow_enabled = false
	light.visible = false
	root.add_child(light)
	root.set_meta("lamp_light",light)
	root.set_meta("lamp_material",material)
	root.add_to_group("street_lamps")


# Temporary visual review start on the existing island, not a new route.
const VISUAL_PILOT_CENTER := Vector2(820., 265.)
func visual_pilot_spawn() -> Vector3:
	var best := Vector2.ZERO
	var score := INF
	for z in range(137,394,2):
		for x in range(692,949,2):
			var p := Vector2(x,z)
			var d := p.distance_squared_to(VISUAL_PILOT_CENTER)
			if d >= score:
				continue
			if surface_at(p.x,p.y) != SURFACE_GRAVEL or _reserved(p.x,p.y,3.) or inland(p) < 55.:
				continue
			if _trail_distance(p.x,p.y) > .10 or water_distance(p) < 12.:
				continue
			score = d
			best = p
	return Vector3(best.x, riding_height(best.x,best.y) + 2.,best.y)


func _add_pilot_plants(chunk: Node3D, species: String, poses: Array, pilot: bool, cast_shadow: bool = true) -> void:
	var variants: Array = _pilot_assets.meshes.get(species, []) if pilot else []
	if variants.is_empty():
		_add_instances(chunk,_plants[species],poses,cast_shadow)
		return
	var groups: Array = []
	for mesh in variants:
		groups.append([])
	for i in poses.size():
		var pose: Transform3D = poses[i]
		var seed_value := hash(pose.origin + chunk.position)
		var variant := posmod(seed_value, variants.size())
		if species in ["fir","spruce"]:
			var width := lerpf(.78,1.24,float(posmod(int(seed_value / 17),101))/100.)
			var height := lerpf(.85,1.18,float(posmod(int(seed_value / 103),101))/100.)
			pose.basis = pose.basis * Basis.from_scale(Vector3(width,height,width))
		if _pilot_assets.placements.has(variants[variant]):
			pose = pose * _pilot_assets.placements[variants[variant]]
		groups[variant].append(pose)
	var small := species in ["grass","flowers","undergrowth"]
	if small:
		# Spatial batches avoid drawing an entire 64m chunk for a few nearby plants.
		var distance := float([32,48,75][Graphics.foliage])
		for i in variants.size():
			var cells: Dictionary = {}
			for pose in groups[i]:
				var cell := Vector2i(floori(pose.origin.x/16.),floori(pose.origin.z/16.))
				if not cells.has(cell):
					cells[cell] = []
				cells[cell].append(pose)
			for cell in cells:
				_add_instances(chunk,variants[i],cells[cell],false,distance)
	else:
		# Native mesh LOD keeps each tree's silhouette, scale and wind at distance.
		for i in variants.size():
			_add_instances(chunk,variants[i],groups[i],cast_shadow)

func _natural_prop_clear(p: Vector2) -> bool:
	return highway_distance(p) > LANE_EDGE + 2.5 and _trail_distance(p.x,p.y) > .23

func _build_pilot_rock(tint: Color = Color("#929da7")) -> ArrayMesh:
	var source := SphereMesh.new()
	source.radius = 1.
	source.height = 1.45
	source.radial_segments = 20
	source.rings = 10
	var arrays := source.get_mesh_arrays()
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for i in vertices.size():
		var v := vertices[i]
		var factor := 1. + .13*sin(v.x*8.+v.z*5.)*cos(v.y*7.)
		vertices[i] = v*factor
	arrays[Mesh.ARRAY_VERTEX] = vertices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	var st := SurfaceTool.new()
	st.create_from(mesh,0)
	st.generate_normals()
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://scripts/natural_props.gdshader")
	mat.set_shader_parameter("tint",tint)
	st.set_material(mat)
	return st.commit()

func _build_natural_log() -> ArrayMesh:
	var source := CylinderMesh.new()
	source.height = 1.
	source.top_radius = .76
	source.bottom_radius = 1.
	source.radial_segments = 24
	source.rings = 5
	var arrays := source.get_mesh_arrays()
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for i in vertices.size():
		var v := vertices[i]
		var angle := atan2(v.z,v.x)
		var bark := 1. + .07*sin(angle*7.) + .04*cos(angle*11.+v.y*5.)
		vertices[i] = Vector3(v.x*bark+.06*sin(v.y*5.),v.y+.018*sin(angle*5.)*minf(1.,Vector2(v.x,v.z).length()),v.z*bark)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	var st := SurfaceTool.new()
	st.create_from(mesh,0)
	st.generate_normals()
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://scripts/natural_props.gdshader")
	mat.set_shader_parameter("wood",true)
	st.set_material(mat)
	return st.commit()

# Continuous world-space habitat fields: no chunk-local patch boundaries.
func _grass_habitat(p: Vector2, trail := -1.) -> Vector2:
	var broad := _color_noise.get_noise_2d(p.x*.62+913.,p.y*.62-407.)
	var detail := _color_noise.get_noise_2d(p.x*2.8-173.,p.y*2.8+531.)
	var habitat := broad*.78+detail*.22
	var cover := smoothstep(-.30,.16,habitat)
	var height := smoothstep(-.15,.38,habitat)
	var edge := smoothstep(.135,.23,trail if trail >= 0. else _trail_distance(p.x,p.y))
	var sand := sand_weight(p)
	var grove := smoothstep(.22,.48,_color_noise.get_noise_2d(p.x*.12+91.,p.y*.12-42.))*(1.-smoothstep(35.,160.,water_distance(p)))
	height = lerpf(height,.95,grove*(1.-mountain_weight(p))*smoothstep(85.,255.,inland(p)))
	return Vector2(lerpf(.035,1.,cover)*lerpf(.42,1.,edge)*(1.-sand*.8),lerpf(.30,2.1,height)*lerpf(.55,1.,edge))

func _grass_sample(p: Vector2) -> float:
	return float(posmod(hash(Vector2i(floori(p.x*100.),floori(p.y*100.))),10007))/10007.

func _add_meadow_carpet(chunk: Node3D, poses: Array) -> void:
	if _meadow_carpet == null:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var medium := PackedInt32Array()
		var far := PackedInt32Array()
		var rng := RandomNumberGenerator.new()
		rng.seed = 71023
		# Segmented tapered blade strip, adapted from Francisco Cidade's
		# Toon Grass (CC0). Bake curvature and scatter into a shared tuft mesh.
		for i in range(19):
			var a := rng.randf_range(0.,TAU)
			var root := Vector3(rng.randf_range(-.36,.36),0.,rng.randf_range(-.36,.36))
			var axis := Vector3(cos(a),0.,sin(a))
			var lean := Vector3(-axis.z,0.,axis.x)*rng.randf_range(.045,.16)
			var h := rng.randf_range(.11,.29)
			var w := rng.randf_range(.009,.018)
			var points: Array[Vector3] = []
			var heights: Array[float] = []
			for j in range(5):
				var t := float(j)/5.
				var width := w*pow(1.-t,.65)
				var center := root+Vector3.UP*h*t+lean*t*t
				points.append(center-axis*width)
				points.append(center+axis*width)
				heights.append(t)
				heights.append(t)
			points.append(root+Vector3.UP*h+lean)
			heights.append(1.)
			var indices: Array[int] = []
			for j in range(4):
				var k := j*2
				indices.append_array([k,k+2,k+1,k+1,k+2,k+3])
			indices.append_array([8,10,9])
			var shade := rng.randf_range(.8,1.)
			for j in points.size():
				st.set_uv(Vector2(shade,heights[j]))
				st.set_normal(Vector3.UP)
				st.add_vertex(points[j])
			# All 19 blades keep their root and tip at every screen-space LOD.
			var base := i * points.size()
			for j in indices:
				st.add_index(base + j)
			for j in [0,4,1,1,4,5,4,8,5,5,8,9,8,10,9]:
				medium.append(base + j)
			for j in [0,6,1,1,6,7,6,10,7]:
				far.append(base + j)
		_meadow_carpet = ArrayMesh.new()
		_meadow_carpet.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, st.commit_to_arrays(), [], {.008: medium, .018: far})
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://scripts/meadow_carpet.gdshader")
		_meadow_carpet.surface_set_material(0,mat)
	var cells: Dictionary = {}
	for i in poses.size():
		if i % 256 == 0 and _budget_used():
			await _resume_build
		var pose: Transform3D = poses[i]
		var cell := Vector2i(floori(pose.origin.x/16.),floori(pose.origin.z/16.))
		if not cells.has(cell):
			cells[cell] = []
		cells[cell].append(pose)
	for cell in cells:
		if _budget_used():
			await _resume_build
		_add_instances(chunk,_meadow_carpet,cells[cell],false,float([26,40,58][Graphics.foliage]))

var _bank_rocks: Array[Mesh] = []

func _load_bank_rocks() -> void:
	for i in range(1,13):
		var path := "res://models/shore_rocks/rock_%02d.glb" % i
		if not ResourceLoader.exists(path):
			continue
		var scene := load(path) as PackedScene
		if scene == null:
			continue
		var root := scene.instantiate()
		for node in root.find_children("*","MeshInstance3D",true,false):
			var instance := node as MeshInstance3D
			if instance.mesh != null:
				_bank_rocks.append(instance.mesh)
		root.free()
