extends RefCounted
# Extract individual summer trees from the bundled CC-BY pack.
const PACK := "res://models/trees/gravel_rally_forest/scene.gltf"
const VARIANTS := {"fir":["Tall black pine","Black pine","Cypress"],"spruce":["Pine","Plantation pine"],"oak":["Oak","Beech","Plane"],"birch":["Birch","Poplar"],"maple":["Hornbeam","Walnut"],"bush":["Bush","Thicket"],"heather":["Juniper","Scrub"]}
var meshes: Dictionary = {}
var placements: Dictionary[Mesh, Transform3D] = {}
const WIND := preload("res://scripts/vegetation_wind.gdshader")

const NATURE := "res://models/nature_megakit/"
func prepare() -> void:
	var pine: Array = []
	var broad: Array = []
	for i in range(1,6):
		_load_variant(pine,"Pine_%d" % i,7.)
		_load_variant(broad,"CommonTree_%d" % i,7.)
	# Optional additional conifers from the same local asset library.
	for name in ["Pine_6","Pine_7","Pine_8","Spruce_1","Spruce_2","Fir_1","Fir_2"]:
		_load_variant(pine,name,7.)
	for kind in ["fir","spruce"]:
		meshes[kind] = pine.duplicate()
	for kind in ["oak","maple"]:
		meshes[kind] = broad
	meshes["birch"] = broad
	# Grove meshes have two surfaces on one node to retain imported LODs.
	for kind in ["birch", "spruce", "fir"]:
		var prefix: String = {"birch":"Birch", "spruce":"Spruce", "fir":"Pine"}[kind]
		var grove: Array = []
		for i in range(1,6):
			_load_variant(grove, "%s_%d" % [prefix,i], (7.5 if kind == "birch" else 9.) + .65*i, "res://models/trees/Grove/")
		if not grove.is_empty():
			if kind == "birch":
				for mesh: Mesh in grove:
					for surface in mesh.get_surface_count():
						var mat := mesh.surface_get_material(surface) as ShaderMaterial
						if mat != null and mat.shader == WIND:
							mat.set_shader_parameter("summer_leaves",true)
				meshes[kind] = grove
			else:
				meshes[kind].append_array(grove.slice(0,2))
	var shrubs: Array = []
	_load_variant(shrubs,"Bush_Common",1.25)
	_load_variant(shrubs,"Bush_Common_Flowers",1.25)
	for kind in ["bush","heather"]:
		meshes[kind] = shrubs
	var flowers: Array = []
	for name in ["Flower_3_Group","Flower_4_Group","Clover_1","Clover_2"]:
		_load_variant(flowers,name,.35)
	meshes["flowers"] = flowers
	var undergrowth: Array = []
	for name in ["Clover_1","Clover_2","Grass_Common_Tall","Grass_Wispy_Tall","Bush_Common_Flowers"]:
		_load_variant(undergrowth,name,.65 if name == "Fern_1" else .42)
	meshes["undergrowth"] = undergrowth
	if pine.is_empty() or broad.is_empty():
		push_warning("Nature MegaKit missing: run install_nature.py and import in Godot. Using classic vegetation.")

func _load_variant(list: Array, name: String, height: float, folder := NATURE) -> void:
	var path := folder + name + ".gltf"
	if not ResourceLoader.exists(path):
		return
	var scene := load(path) as PackedScene
	if scene == null:
		return
	var root := scene.instantiate()
	var parts: Array = []
	_collect(root,root.transform if root is Node3D else Transform3D.IDENTITY,parts)
	var mesh := _normalize(parts,height)
	root.free()
	if mesh != null:
		list.append(mesh)

func _collect(node: Node, pose: Transform3D, parts: Array) -> void:
	if node is MeshInstance3D and node.mesh != null:
		var materials: Array = []
		for i in node.mesh.get_surface_count():
			materials.append(node.get_active_material(i))
		parts.append([node.mesh,pose,materials])
	for child in node.get_children():
		var next := pose
		if child is Node3D:
			next = pose * child.transform
		_collect(child,next,parts)

func _normalize(parts: Array, height: float) -> ArrayMesh:
	if parts.is_empty():
		return null
	var bounds: AABB = parts[0][1] * parts[0][0].get_aabb()
	for part in parts:
		bounds = bounds.merge(part[1] * part[0].get_aabb())
	if bounds.size.y < .01:
		return null
	var scale_factor := height / bounds.size.y
	var pivot := bounds.position + Vector3(bounds.size.x*.5,0,bounds.size.z*.5)
	var normalize := Transform3D(Basis.IDENTITY.scaled(Vector3.ONE*scale_factor),-pivot*scale_factor)
	# Baking through SurfaceTool discards imported LOD index buffers. For upright
	# single-mesh plants apply the identical normalization to each instance instead.
	if parts.size() == 1 and parts[0][0] is ArrayMesh and parts[0][1].basis.is_equal_approx(Basis.IDENTITY):
		var native := parts[0][0].duplicate() as ArrayMesh
		placements[native] = normalize * parts[0][1]
		for i in native.get_surface_count():
			var source_material: Material = parts[0][2][i]
			if source_material != null:
				var material := _wind_material(source_material, height)
				if material is ShaderMaterial and material.shader == WIND:
					material.set_shader_parameter("plant_height", bounds.size.y)
					material.set_shader_parameter("plant_base", pivot - parts[0][1].origin)
					material.set_shader_parameter("bend", (.12 if height > 3. else height*.23) / scale_factor)
				native.surface_set_material(i, material)
		return native
	var result := ArrayMesh.new()
	for part in parts:
		var source: Mesh = part[0]
		for i in source.get_surface_count():
			if source.surface_get_primitive_type(i) != Mesh.PRIMITIVE_TRIANGLES:
				continue
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			st.append_from(source,i,normalize * part[1])
			var surface_index := result.get_surface_count()
			st.commit(result)
			if result.get_surface_count() > surface_index:
				var mat: Material = part[2][i]
				if mat == null:
					mat = source.surface_get_material(i)
				if mat != null:
					result.surface_set_material(surface_index,_wind_material(mat,height))
				else:
					push_warning("Visual pilot: missing imported tree material")
	return result if result.get_surface_count() > 0 else null

func _wind_material(source: Material, height: float) -> Material:
	if not source is StandardMaterial3D:
		return source
	var original := source as StandardMaterial3D
	# Preserve unsupported blended materials rather than changing their appearance.
	if original.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED and original.transparency != BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR:
		return source
	var material := ShaderMaterial.new()
	material.shader = WIND
	var texture := original.albedo_texture
	if texture == null:
		var image := Image.create(1,1,false,Image.FORMAT_RGBA8)
		image.fill(Color.WHITE)
		texture = ImageTexture.create_from_image(image)
	material.set_shader_parameter("albedo_tex",texture)
	material.set_shader_parameter("tint",original.albedo_color)
	material.set_shader_parameter("vertex_color",original.vertex_color_use_as_albedo)
	material.set_shader_parameter("plant_height",height)
	material.set_shader_parameter("bend",.12 if height > 3. else height*.23)
	material.set_shader_parameter("cutout",original.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR)
	material.set_shader_parameter("cutoff",original.alpha_scissor_threshold)
	material.set_shader_parameter("roughness_value",original.roughness)
	if original.normal_enabled and original.normal_texture != null:
		material.set_shader_parameter("has_normal",true)
		material.set_shader_parameter("normal_tex",original.normal_texture)
	return material

func _birch(seed_value: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 9317 + seed_value
	var result := ArrayMesh.new()
	var bark := StandardMaterial3D.new()
	bark.vertex_color_use_as_albedo = true
	bark.roughness = .94
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var height := rng.randf_range(6.4,8.2)
	var lean := Vector3(rng.randf_range(-.45,.45),0.,rng.randf_range(-.45,.45))
	for j in range(24):
		var y0 := height*j/24.
		var y1 := height*(j+1)/24.
		for k in range(10):
			var a := TAU*k/10.
			var b := TAU*(k+1)/10.
			var r0 := lerpf(.19,.025,float(j)/24.)
			var r1 := lerpf(.19,.025,float(j+1)/24.)
			var c := Color("#e4e0d5").lerp(Color("#a8aaa0"),rng.randf()*.35)
			if rng.randf() < .19:
				c = Color("#42413c")
			var points := [Vector3(cos(a)*r0,y0,sin(a)*r0)+lean*y0/height,Vector3(cos(b)*r0,y0,sin(b)*r0)+lean*y0/height,Vector3(cos(a)*r1,y1,sin(a)*r1)+lean*y1/height,Vector3(cos(b)*r1,y1,sin(b)*r1)+lean*y1/height]
			for idx in [0,1,2,2,1,3]:
				st.set_color(c)
				st.add_vertex(points[idx])
	st.generate_normals()
	st.set_material(bark)
	st.commit(result)
	var leaves := SurfaceTool.new()
	leaves.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(34):
		var a := rng.randf_range(0.,TAU)
		var y := rng.randf_range(height*.48,height*.96)
		var radius := sin((y/height-.4)/.65*PI)*rng.randf_range(.65,1.8)
		var center := Vector3(cos(a)*radius,y,sin(a)*radius)+lean*y/height
		var crown := SphereMesh.new()
		crown.radius = 1.
		crown.height = 2.
		crown.radial_segments = 7
		crown.rings = 4
		var scale := Vector3(rng.randf_range(.42,.85),rng.randf_range(.55,1.),rng.randf_range(.42,.85))
		leaves.append_from(crown,0,Transform3D(Basis.from_scale(scale),center))
	var green := StandardMaterial3D.new()
	green.albedo_color = Color("#729e42").lerp(Color("#477b38"),rng.randf())
	green.roughness = .95
	leaves.set_material(_wind_material(green,height))
	leaves.commit(result)
	return result
