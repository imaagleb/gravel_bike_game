extends RefCounted
# Extract individual summer trees from the bundled CC-BY pack.
const PACK := "res://models/trees/gravel_rally_forest/scene.gltf"
const VARIANTS := {"fir":["Tall black pine","Black pine","Cypress"],"spruce":["Pine","Plantation pine"],"oak":["Oak","Beech","Plane"],"birch":["Birch","Poplar"],"maple":["Hornbeam","Walnut"],"bush":["Bush","Thicket"],"heather":["Juniper","Scrub"]}
var meshes: Dictionary = {}

func prepare() -> void:
	var scene := load(PACK) as PackedScene
	if scene == null:
		push_warning("Visual pilot: tree pack unavailable")
		return
	var root := scene.instantiate()
	_scan(root, Transform3D.IDENTITY)
	root.free()

func _scan(node: Node, parent_pose: Transform3D) -> void:
	var pose := parent_pose
	if node is Node3D:
		pose = parent_pose * node.transform
	var label := String(node.name).to_lower()
	for kind in VARIANTS:
		for variant in VARIANTS[kind]:
			var prefix := String(variant).to_lower()
			if label.begins_with(prefix + " ") or label.begins_with(prefix + "_"):
				if "summer" in label:
					var parts: Array = []
					_collect(node, pose, parts)
					var mesh := _normalize(parts, 1.25 if kind in ["bush","heather"] else 7.0)
					if mesh != null:
						var list: Array = meshes.get(kind, [])
						list.append(mesh)
						meshes[kind] = list
					return
	for child in node.get_children():
		_scan(child, pose)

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
					result.surface_set_material(surface_index,mat)
				else:
					push_warning("Visual pilot: missing imported tree material")
	return result if result.get_surface_count() > 0 else null
