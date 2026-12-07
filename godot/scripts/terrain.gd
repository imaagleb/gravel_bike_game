extends Node3D

# Procedural forest road. The road runs along +Z; long-wavelength hills define
# the gradient that the smart trainer will resist. The sides rise into hills
# with scattered trees to sell the "MTB / gravel in the forest" feel.

# --- Geometry tunables ------------------------------------------------------
const LENGTH := 3000.0     # track length along +Z (metres)
const HALF_W := 45.0       # half width of the terrain mesh (metres)
const ROAD_HALF := 6.0     # half width of the drivable road (metres)
const SEG_Z := 400         # mesh segments along Z
const SEG_X := 48          # mesh segments along X
const TREE_COUNT := 260

# --- Surface types ----------------------------------------------------------
const SURFACE_ASPHALT := 0
const SURFACE_GRAVEL := 1
const SURFACE_GRASS := 2
# rolling-resistance coefficient per surface (used by the bike power model)
const ROLLING_RESISTANCE := [0.006, 0.012, 0.020]
const SURFACE_COLORS := [
	Color(0.16, 0.16, 0.19),   # asphalt
	Color(0.52, 0.46, 0.36),   # gravel
	Color(0.22, 0.40, 0.18),   # grass
]

var _surfaces := PackedInt32Array()


func _ready() -> void:
	_build_surfaces()
	_build_mesh()
	_build_trees()


# --- Public helpers (called by game.gd) -------------------------------------
func total_length() -> float:
	return LENGTH


func road_half_width() -> float:
	return ROAD_HALF


func rolling_resistance(surface_id: int) -> float:
	var i := clampi(surface_id, 0, ROLLING_RESISTANCE.size() - 1)
	return ROLLING_RESISTANCE[i]


# --- Height field -----------------------------------------------------------
func road_height(z: float) -> float:
	# sum of a few sine waves -> gentle rolling hills
	return 7.0 * sin(z * 0.005) + 3.0 * sin(z * 0.013 + 1.3) + 1.0 * sin(z * 0.031 + 0.7)


func height_at(x: float, z: float) -> float:
	var road := road_height(z)
	var edge := maxf(0.0, absf(x) - ROAD_HALF)
	var blend := clampf(edge / 18.0, 0.0, 1.0)
	var hillside := 0.30 * edge * blend + 2.5 * blend * sin(z * 0.03 + x * 0.08)
	return road + hillside


# d(height)/dZ expressed as a fraction (0.05 == 5%).
func gradient_at(z: float) -> float:
	var dz := 2.0
	return (road_height(z + dz) - road_height(z - dz)) / (2.0 * dz)


# --- Surfaces ---------------------------------------------------------------
func _build_surfaces() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	var count := int(LENGTH / 20.0) + 1
	_surfaces.resize(count)
	var current := SURFACE_ASPHALT
	var remaining := 0
	for i in count:
		if remaining <= 0:
			current = rng.randi_range(0, 2)
			remaining = rng.randi_range(3, 9)   # 60..180 m long sections
		_surfaces[i] = current
		remaining -= 1


func surface_at(z: float) -> int:
	if _surfaces.is_empty():
		return SURFACE_ASPHALT
	var i := int(clampf(z, 0.0, LENGTH) / 20.0)
	i = clampi(i, 0, _surfaces.size() - 1)
	return _surfaces[i]


func _color_at(x: float, z: float) -> Color:
	var s := surface_at(z)
	var base: Color = SURFACE_COLORS[s]
	# grass/hills tint away from the road
	if absf(x) > ROAD_HALF:
		base = base.lerp(Color(0.16, 0.30, 0.14), clampf((absf(x) - ROAD_HALF) / 12.0, 0.0, 1.0))
	return base


# --- Mesh -------------------------------------------------------------------
func _build_mesh() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for iz in range(SEG_Z):
		var z0 := LENGTH * float(iz) / float(SEG_Z)
		var z1 := LENGTH * float(iz + 1) / float(SEG_Z)
		for ix in range(SEG_X):
			var x0 := -HALF_W + 2.0 * HALF_W * float(ix) / float(SEG_X)
			var x1 := -HALF_W + 2.0 * HALF_W * float(ix + 1) / float(SEG_X)
			var p00 := Vector3(x0, height_at(x0, z0), z0)
			var p10 := Vector3(x1, height_at(x1, z0), z0)
			var p01 := Vector3(x0, height_at(x0, z1), z1)
			var p11 := Vector3(x1, height_at(x1, z1), z1)
			var col := _color_at((x0 + x1) * 0.5, (z0 + z1) * 0.5)
			_tri(st, p00, p01, p10, col)
			_tri(st, p10, p01, p11, col)

	var mesh := st.commit()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 1.0
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	add_child(mi)
	mi.create_trimesh_collision()


func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, col: Color) -> void:
	for v in [a, b, c]:
		st.set_color(col)
		st.set_uv(Vector2(v.x, v.z) * 0.15)
		st.set_normal(_normal_at(v.x, v.z))
		st.add_vertex(v)


func _normal_at(x: float, z: float) -> Vector3:
	var e := 1.0
	var hl := height_at(x - e, z)
	var hr := height_at(x + e, z)
	var hd := height_at(x, z - e)
	var hu := height_at(x, z + e)
	return Vector3(hl - hr, 2.0 * e, hd - hu).normalized()


# --- Trees ------------------------------------------------------------------
func _build_trees() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 999

	var trunk_mat := StandardMaterial3D.new()
	trunk_mat.albedo_color = Color(0.35, 0.24, 0.15)
	var leaf_mat := StandardMaterial3D.new()
	leaf_mat.albedo_color = Color(0.12, 0.32, 0.13)

	var trunk_mesh := CylinderMesh.new()
	trunk_mesh.top_radius = 0.18
	trunk_mesh.bottom_radius = 0.28
	trunk_mesh.height = 2.2

	var leaf_mesh := CylinderMesh.new()
	leaf_mesh.top_radius = 0.0
	leaf_mesh.bottom_radius = 1.6
	leaf_mesh.height = 4.0

	for i in TREE_COUNT:
		var z := rng.randf_range(0.0, LENGTH)
		var side := 1.0 if rng.randf() > 0.5 else -1.0
		var x := side * rng.randf_range(ROAD_HALF + 3.0, HALF_W - 2.0)
		var y := height_at(x, z)

		var tree := Node3D.new()
		tree.position = Vector3(x, y, z)
		tree.scale = Vector3.ONE * rng.randf_range(0.8, 1.5)

		var trunk := MeshInstance3D.new()
		trunk.mesh = trunk_mesh
		trunk.material_override = trunk_mat
		trunk.position = Vector3(0, 1.1, 0)
		tree.add_child(trunk)

		var leaves := MeshInstance3D.new()
		leaves.mesh = leaf_mesh
		leaves.material_override = leaf_mat
		leaves.position = Vector3(0, 3.6, 0)
		tree.add_child(leaves)

		add_child(tree)
