class_name WorldGenerator
extends Node3D

const CHUNK_SIZE := 64
const GRID_STEP := 2
const CHUNK_RADIUS := 1
const PROFILE_HALF_LENGTH := 96.0
const HILL_AMPLITUDE := 14.0
const VEGETATION_SCENE := preload("res://models/trees/gravel_rally_forest/scene.gltf")
const VEGETATION_SEASON := "Summer"    # selects the summer foliage group of the pack

# Which species of the tree pack act as full-size trees vs. low roadside scrub.
const BIG_TREES := [
	"Tall black pine", "Poplar", "Plane", "Beech", "Birch", "Oak", "Locust",
	"Walnut", "Cypress", "Pine", "Black pine", "Plantation pine", "Hedge cypress",
	"Hornbeam", "Willow", "Fruit tree", "Bare locust", "Bare oak", "Dead pine",
]
const BUSHES := [
	"Sapling", "Hazel", "Thicket", "Bush", "Juniper", "Broom", "Scrub", "Bramble",
]

const GRASS_PER_CHUNK := 3000          # grass tufts scattered across every chunk

# A single hand-placed lake: the terrain is carved into a bowl here and a
# translucent water disc fills it. The water level is derived from the lake rim
# so the whole shoreline always sits above the surface.
const LAKE_CENTER := Vector2(46.0, 84.0)
const LAKE_RADIUS := 34.0
const LAKE_DEPTH := 5.0
const LAKE_SHORE_MARGIN := 0.7         # water sits this far below the lowest rim point
const LAKE_SEGMENTS := 64

# Trees get a slim vertical trunk collider so the bike bumps into them.
const TRUNK_RADIUS := 0.35       # trunk collision radius (m)
const TRUNK_HEIGHT := 5.0        # trunk collision height (m)

const SURFACE_ASPHALT := 0
const SURFACE_GRAVEL := 1
const SURFACE_GRASS := 2
const ROLLING_RESISTANCE := [0.006, 0.012, 0.020]

var _height_noise := FastNoiseLite.new()
var _trail_noise := FastNoiseLite.new()
var _color_noise := FastNoiseLite.new()
var _chunks: Dictionary[Vector2i, Node3D] = {}
var _center := Vector2i(2147483647, 2147483647)
var _terrain_material := StandardMaterial3D.new()
var _plants: Dictionary[String, Array] = {}
var _grass_mesh: ArrayMesh
var _grass_material := StandardMaterial3D.new()
var _rock := SphereMesh.new()
var _log := CylinderMesh.new()
var _mushroom_stem := CylinderMesh.new()
var _mushroom_cap := SphereMesh.new()
var _water_level := 0.0
var _water: MeshInstance3D


func _init() -> void:
	_height_noise.seed = 20240607
	_height_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_height_noise.frequency = 0.006
	_height_noise.fractal_octaves = 3
	_height_noise.fractal_gain = 0.4

	_trail_noise.seed = 99173
	_trail_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_trail_noise.frequency = 0.013
	_trail_noise.fractal_type = FastNoiseLite.FRACTAL_NONE
	_color_noise.seed = 47373
	_color_noise.frequency = 0.038

	_compute_lake_level()


func _ready() -> void:
	_terrain_material.vertex_color_use_as_albedo = true
	_terrain_material.roughness = 1.0
	_load_vegetation()

	_rock.radius = 1.0
	_rock.height = 1.45
	_rock.radial_segments = 7
	_rock.rings = 3
	_rock.material = _prop_material(Color("#807469"))
	_log.height = 1.0
	_log.top_radius = 0.67
	_log.bottom_radius = 1.0
	_log.radial_segments = 6
	_log.material = _prop_material(Color("#73533a"))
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
	_grass_material.roughness = 1.0
	_grass_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_grass_mesh = _build_grass_mesh()
	_setup_lake()


func update_chunks(position_in_world: Vector3) -> void:
	var center := Vector2i(floori(position_in_world.x / CHUNK_SIZE), floori(position_in_world.z / CHUNK_SIZE))
	if center == _center:
		return
	_center = center
	for coord in _chunks.keys():
		var offset: Vector2i = coord - center
		if absi(offset.x) > CHUNK_RADIUS or absi(offset.y) > CHUNK_RADIUS:
			var chunk: Node3D = _chunks[coord]
			remove_child(chunk)
			chunk.queue_free()
			_chunks.erase(coord)
	for z in range(center.y - CHUNK_RADIUS, center.y + CHUNK_RADIUS + 1):
		for x in range(center.x - CHUNK_RADIUS, center.x + CHUNK_RADIUS + 1):
			var coord := Vector2i(x, z)
			if not _chunks.has(coord):
				_chunks[coord] = _build_chunk(coord)


func total_length() -> float:
	return PROFILE_HALF_LENGTH * 2.0


func road_height(z: float) -> float:
	return height_at(0.0, z - PROFILE_HALF_LENGTH)


func rolling_resistance(surface_id: int) -> float:
	return ROLLING_RESISTANCE[clampi(surface_id, 0, ROLLING_RESISTANCE.size() - 1)]


func _base_sample(x: float, z: float) -> float:
	return _height_noise.get_noise_2d(x, z) * HILL_AMPLITUDE


# Terrain height including the carved lake basin (the mesh, collisions and the
# bike's ground-following all use this).
func _height_sample(x: float, z: float) -> float:
	return _carve_lake(x, z, _base_sample(x, z))


func height_at(x: float, z: float) -> float:
	# Interpolate the same triangles used by the terrain mesh, including at seams.
	var x0 := floorf(x / GRID_STEP) * GRID_STEP
	var z0 := floorf(z / GRID_STEP) * GRID_STEP
	var u := (x - x0) / GRID_STEP
	var v := (z - z0) / GRID_STEP
	var h10 := _height_sample(x0 + GRID_STEP, z0)
	var h01 := _height_sample(x0, z0 + GRID_STEP)
	if u + v <= 1.0:
		return _height_sample(x0, z0) * (1.0 - u - v) + h10 * u + h01 * v
	return _height_sample(x0 + GRID_STEP, z0 + GRID_STEP) * (u + v - 1.0) + h10 * (1.0 - v) + h01 * (1.0 - u)


func gradient_along(x: float, z: float, dx: float, dz: float) -> float:
	var step := 2.0
	return (height_at(x + dx * step, z + dz * step) - height_at(x - dx * step, z - dz * step)) / (2.0 * step)


# --- Lake -------------------------------------------------------------------
func _compute_lake_level() -> void:
	# Water sits just below the lowest point of the lake rim, so the entire
	# shoreline terrain is always above the surface.
	var rim_min := 1e9
	for i in range(LAKE_SEGMENTS):
		var a := TAU * i / LAKE_SEGMENTS
		var px := LAKE_CENTER.x + cos(a) * LAKE_RADIUS
		var pz := LAKE_CENTER.y + sin(a) * LAKE_RADIUS
		rim_min = minf(rim_min, _base_sample(px, pz))
	_water_level = rim_min - LAKE_SHORE_MARGIN


func _in_lake(x: float, z: float, margin: float = 0.0) -> bool:
	return Vector2(x - LAKE_CENTER.x, z - LAKE_CENTER.y).length() < LAKE_RADIUS + margin


# Blends the noise height down into a bowl inside the lake and back up to the
# surrounding ground near the rim, so the shore meets the land naturally.
func _carve_lake(x: float, z: float, base: float) -> float:
	var d := Vector2(x - LAKE_CENTER.x, z - LAKE_CENTER.y).length()
	if d >= LAKE_RADIUS:
		return base
	var t := clampf(d / LAKE_RADIUS, 0.0, 1.0)
	var floor_y := _water_level - LAKE_DEPTH
	var bowl := lerpf(floor_y, _water_level, smoothstep(0.0, 1.0, t))
	return lerpf(bowl, base, smoothstep(0.78, 1.0, t))


# Builds the translucent water surface disc, placed once at world level.
func _setup_lake() -> void:
	var water := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.height = 0.12
	disc.top_radius = LAKE_RADIUS
	disc.bottom_radius = LAKE_RADIUS
	disc.radial_segments = 96
	disc.rings = 1
	water.mesh = disc
	water.position = Vector3(LAKE_CENTER.x, _water_level, LAKE_CENTER.y)

	var water_mat := StandardMaterial3D.new()
	water_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	water_mat.albedo_color = Color(0.09, 0.33, 0.54, 0.72)
	water_mat.roughness = 0.06
	water_mat.metallic = 0.20
	water_mat.metallic_specular = 0.65
	water_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	water.material_override = water_mat
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(water)
	_water = water


func _trail_distance(x: float, z: float) -> float:
	return absf(_trail_noise.get_noise_2d(x, z))


func surface_at(x: float, z: float) -> int:
	return SURFACE_GRAVEL if _trail_distance(x, z) < 0.13 else SURFACE_GRASS


func _color_at(x: float, z: float, height: float) -> Color:
	var variation := clampf(_color_noise.get_noise_2d(x, z) * 0.8 + 0.5, 0.0, 1.0)
	var grass := Color("#556b32").lerp(Color("#9ca45c"), variation)
	var sand := Color("#b49b6e").lerp(Color("#c7ab7c"), variation)
	var ground := grass.lerp(sand, 1.0 - smoothstep(-9.0, -4.0, height))
	var trail := Color("#8b6948").lerp(Color("#c0a173"), variation)
	return trail.lerp(ground, smoothstep(0.09, 0.18, _trail_distance(x, z)))


func _build_chunk(coord: Vector2i) -> Node3D:
	var chunk := Node3D.new()
	chunk.name = "Chunk_%d_%d" % [coord.x, coord.y]
	var origin := Vector2(coord) * CHUNK_SIZE
	chunk.position = Vector3(origin.x, 0.0, origin.y)

	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for z in range(0, CHUNK_SIZE, GRID_STEP):
		for x in range(0, CHUNK_SIZE, GRID_STEP):
			var a := _vertex(origin, x, z)
			var b := _vertex(origin, x + GRID_STEP, z)
			var c := _vertex(origin, x, z + GRID_STEP)
			var d := _vertex(origin, x + GRID_STEP, z + GRID_STEP)
			_triangle(surface, origin, a, b, c)
			_triangle(surface, origin, b, d, c)

	var ground := MeshInstance3D.new()
	ground.mesh = surface.commit()
	ground.material_override = _terrain_material
	chunk.add_child(ground)
	_scatter(chunk, origin, coord)
	add_child(chunk)
	return chunk


func _vertex(origin: Vector2, x: int, z: int) -> Vector3:
	return Vector3(x, _height_sample(origin.x + x, origin.y + z), z)


func _triangle(surface: SurfaceTool, origin: Vector2, a: Vector3, b: Vector3, c: Vector3) -> void:
	var normal := (c - a).cross(b - a).normalized()
	for point in [a, b, c]:
		surface.set_normal(normal)
		surface.set_color(_color_at(origin.x + point.x, origin.y + point.z, point.y))
		surface.add_vertex(point)


func _load_vegetation() -> void:
	var models := VEGETATION_SCENE.instantiate()
	var base_path := "Sketchfab_model/root/GLTF_SceneRootNode"
	var season: Node = models.get_node_or_null(base_path + "/" + VEGETATION_SEASON)
	if season == null:
		# Fall back to the first season group so a repack/rename can't break us.
		var groups: Node = models.get_node_or_null(base_path)
		if groups != null and groups.get_child_count() > 0:
			season = groups.get_child(0)
	if season == null:
		season = models
	for model in season.get_children():
		# Node names look like "Oak (summer)_32"; keep just the species name.
		var species := String(model.name).split(" (")[0]
		var meshes: Array[Mesh] = []
		for part in model.get_children():
			if part is MeshInstance3D:
				meshes.append(_prepare_plant_mesh((part as MeshInstance3D).mesh))
		if not meshes.is_empty():
			_plants[species] = meshes
	models.free()


# The tree pack stores its colour as a per-vertex RGB tint in COLOR_0 (its
# base-colour textures are greyscale). Godot only applies that tint when the
# material uses vertex colours as albedo, but the pack leaves every COLOR_0
# alpha at 0, which would make the alpha-scissored needle cards vanish. So we
# enable the tint and rebuild each mesh with the vertex alpha set back to 1.
func _prepare_plant_mesh(mesh: Mesh) -> Mesh:
	if not mesh is ArrayMesh:
		return mesh
	var source: ArrayMesh = mesh
	var tinted := ArrayMesh.new()
	for i in range(source.get_surface_count()):
		var arrays := source.surface_get_arrays(i)
		var material := source.surface_get_material(i)
		if material is BaseMaterial3D:
			var base := material as BaseMaterial3D
			base.vertex_color_use_as_albedo = true
		var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		for j in range(colors.size()):
			var c := colors[j]
			colors[j] = Color(c.r, c.g, c.b, 1.0)
		arrays[Mesh.ARRAY_COLOR] = colors
		tinted.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		tinted.surface_set_material(tinted.get_surface_count() - 1, material)
	return tinted


# A small tuft of thin tapered blades, colour-graded from a dark base to a
# lighter tip. One mesh is shared by every grass instance in the world.
func _build_grass_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 90210
	var blades := 7
	var base_color := Color(0.16, 0.30, 0.09)
	var tip_color := Color(0.44, 0.60, 0.24)
	for b in range(blades):
		var ang := TAU * float(b) / float(blades) + rng.randf_range(-0.4, 0.4)
		var dir := Vector2(cos(ang), sin(ang))
		var root := dir * rng.randf_range(0.02, 0.12)
		var blade_height := rng.randf_range(0.35, 0.65)
		var half_w := rng.randf_range(0.015, 0.028)
		var side := Vector3(-dir.y, 0.0, dir.x) * half_w
		var base := Vector3(root.x, 0.0, root.y)
		var tip := Vector3(root.x + dir.x * blade_height * 0.4, blade_height, root.y + dir.y * blade_height * 0.4)
		var c_base := base_color * rng.randf_range(0.8, 1.2)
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


func _scatter(chunk: Node3D, origin: Vector2, coord: Vector2i) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(coord)
	var trees: Dictionary = {}
	var bushes: Dictionary = {}
	var rocks: Array[Transform3D] = []
	var logs: Array[Transform3D] = []
	var stems: Array[Transform3D] = []
	var caps: Array[Transform3D] = []
	var grass: Array[Transform3D] = []

	# Jittered grid of many different tree species; kept clear of the spawn and
	# thinned right next to the path so the trail stays ridable.
	for z in range(3, CHUNK_SIZE, 6):
		for x in range(3, CHUNK_SIZE, 6):
			var local := Vector2(x + rng.randf_range(-2.4, 2.4), z + rng.randf_range(-2.4, 2.4))
			var world := origin + local
			if world.length_squared() < 100.0 or _in_lake(world.x, world.y, 2.0):
				continue
			if rng.randf() < 0.15:
				continue
			var trail := _trail_distance(world.x, world.y)
			var pos := Vector3(local.x, height_at(world.x, world.y), local.y)
			var yaw := Basis(Vector3.UP, rng.randf_range(0.0, TAU))
			if trail < 0.23:
				if rng.randf() < 0.5:
					continue
				var bush: String = BUSHES[rng.randi_range(0, BUSHES.size() - 1)]
				_push_xform(bushes, bush, Transform3D(yaw.scaled(Vector3.ONE * rng.randf_range(0.6, 1.1)), pos))
			else:
				var tree: String = BIG_TREES[rng.randi_range(0, BIG_TREES.size() - 1)]
				var tree_scale := rng.randf_range(0.7, 1.3)
				_push_xform(trees, tree, Transform3D(yaw.scaled(Vector3.ONE * tree_scale), pos))
				_add_tree_collider(chunk, pos, tree_scale)

	# Rocks, fallen logs and mushrooms, randomly and sparsely placed.
	for i in range(40):
		var local := Vector2(rng.randf_range(1.0, 63.0), rng.randf_range(1.0, 63.0))
		var world := origin + local
		if world.length_squared() < 81.0 or _in_lake(world.x, world.y, 2.0):
			continue
		var pos := Vector3(local.x, height_at(world.x, world.y), local.y)
		var yaw := Basis(Vector3.UP, rng.randf_range(0.0, TAU))
		var on_trail := surface_at(world.x, world.y) == SURFACE_GRAVEL
		match i % 3:
			0:
				var radius := rng.randf_range(0.20, 0.45)
				rocks.append(Transform3D(yaw.scaled(Vector3.ONE * radius), pos))
				if on_trail:
					var shape := SphereShape3D.new()
					shape.radius = radius
					_add_obstacle(chunk, Transform3D(Basis.IDENTITY, pos), shape)
			1:
				var axis := yaw.rotated(yaw.x, PI / 2.0)
				logs.append(Transform3D(axis.scaled_local(Vector3(0.10, 0.70, 0.10)), pos + Vector3.UP * 0.07))
				if on_trail:
					var shape := CylinderShape3D.new()
					shape.radius = 0.10
					shape.height = 0.70
					_add_obstacle(chunk, Transform3D(axis, pos + Vector3.UP * 0.07), shape)
			2:
				if not on_trail:
					stems.append(Transform3D(yaw, pos + Vector3.UP * 0.075))
					caps.append(Transform3D(yaw, pos + Vector3.UP * 0.16))

	# Dense grass across the meadow, but almost none on the bare gravel trail.
	for i in range(GRASS_PER_CHUNK):
		var local := Vector2(rng.randf_range(0.0, 63.0), rng.randf_range(0.0, 63.0))
		var world := origin + local
		if _in_lake(world.x, world.y) or (surface_at(world.x, world.y) == SURFACE_GRAVEL and rng.randf() < 0.85):
			continue
		if rng.randf() < 0.1:
			continue
		var pos := Vector3(local.x, height_at(world.x, world.y) + 0.02, local.y)
		var yaw := Basis(Vector3.UP, rng.randf_range(0.0, TAU))
		grass.append(Transform3D(yaw.scaled(Vector3.ONE * rng.randf_range(0.8, 1.5)), pos))

	for species in trees:
		for mesh in _plants.get(species, []):
			_add_instances(chunk, mesh, trees[species])
	for species in bushes:
		for mesh in _plants.get(species, []):
			_add_instances(chunk, mesh, bushes[species])
	_add_instances(chunk, _rock, rocks)
	_add_instances(chunk, _log, logs)
	_add_instances(chunk, _mushroom_stem, stems)
	_add_instances(chunk, _mushroom_cap, caps)
	_add_instances(chunk, _grass_mesh, grass, false)


func _add_instances(chunk: Node3D, mesh: Mesh, transforms: Array, cast_shadow: bool = true) -> void:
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
	if not cast_shadow:
		visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	chunk.add_child(visual)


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
