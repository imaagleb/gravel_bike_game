extends RefCounted
# Extract individual summer trees from the bundled CC-BY pack.
const PACK := "res://models/trees/gravel_rally_forest/scene.gltf"
const VARIANTS := {"fir":["Tall black pine","Black pine","Cypress"],"spruce":["Pine","Plantation pine"],"oak":["Oak","Beech","Plane"],"birch":["Birch","Poplar"],"maple":["Hornbeam","Walnut"],"bush":["Bush","Thicket"],"heather":["Juniper","Scrub"]}
var meshes: Dictionary = {}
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
	for kind in ["oak","birch","maple"]:
		meshes[kind] = broad
	for kind in ["bush","heather"]:
		var shrubs: Array = []
		_load_variant(shrubs,"Bush_Common",1.25)
		_load_variant(shrubs,"Bush_Common_Flowers",1.25)
		meshes[kind] = shrubs
	var grass: Array = []
	for name in ["Grass_Common_Short","Grass_Common_Tall","Grass_Wispy_Short","Grass_Wispy_Tall"]:
		_load_variant(grass,name,.28 if "Short" in name else .42)
	meshes["grass"] = grass
	var flowers: Array = []
	for name in ["Flower_3_Group","Flower_4_Group","Clover_1","Clover_2","Fern_1"]:
		_load_variant(flowers,name,.35)
	meshes["flowers"] = flowers
	if pine.is_empty() or grass.is_empty():
		push_warning("Nature MegaKit missing: run install_nature.py and import in Godot. Using classic vegetation.")

func _load_variant(list: Array, name: String, height: float) -> void:
	var path := NATURE + name + ".gltf"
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
