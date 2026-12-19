extends "res://visual_benchmark/alpine_coast.gd"

func center(z: float) -> float:
	return 12.0 * sin(z * 0.035)

func height_at(x: float, z: float) -> float:
	return 2.0 + 1.4 * sin(z * 0.025) + 2.0 * sin(x * 0.035) - 5.0 * smoothstep(25.0, 55.0, x)

func _ready() -> void:
	_setup_input_map()
	rng.seed = 1901
	_trainer_ride = Trainer.active
	var env := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color("#267fc3")
	sm.sky_horizon_color = Color("#b4d9f3")
	sky.sky_material = sm
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.45
	env.fog_enabled = false
	env.fog_light_color = Color("#a8c9e6")
	env.fog_density = 0.004
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#a5b8d2")
	env.ambient_light_energy = 0.35
	var world := WorldEnvironment.new()
	world.environment = env
	add_child(world)
	var sun := DirectionalLight3D.new()
	add_child(sun)
	sun.rotation_degrees = Vector3(-48,-38,0)
	sun.light_energy = 1.15
	sun.light_color = Color("#fff1d8")
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 100
	var grass := ShaderMaterial.new()
	grass.shader = preload("res://art_lab/ground.gdshader")
	var gravel := ShaderMaterial.new()
	gravel.shader = preload("res://art_lab/ground.gdshader")
	gravel.set_shader_parameter("road",true)
	for band in range(3):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var left: float = [-125.0,-2.5,2.5][band]
		var right: float = [-2.5,2.5,125.0][band]
		var cols := 2 if band == 1 else 60
		for j in range(125):
			var z := float(j)*2.0
			for i in range(cols):
				var a := lerpf(left,right,float(i)/cols)
				var b := lerpf(left,right,float(i+1)/cols)
				for v in [Vector2(a,z),Vector2(b,z),Vector2(b,z+2),Vector2(a,z),Vector2(b,z+2),Vector2(a,z+2)]:
					var x: float = center(v.y)+v.x
					st.set_uv(Vector2(x,v.y))
					st.add_vertex(Vector3(x,height_at(x,v.y),v.y))
		st.generate_normals()
		var ground := mesh_at(st.commit(),Vector3.ZERO,gravel if band == 1 else grass)
		ground.create_trimesh_collision()
	var river := PlaneMesh.new()
	river.size = Vector2(90,250)
	var water := ShaderMaterial.new()
	water.shader = preload("res://visual_benchmark/alpine_ocean.gdshader")
	mesh_at(river,Vector3(85,0,125),water)
	build_vegetation()
	build_landscape_backdrop(grass)
	var layer := CanvasLayer.new()
	add_child(layer)
	hud = Label.new()
	layer.add_child(hud)
	hud.position = Vector2(24,64)
	hud.add_theme_font_size_override("font_size",20)
	camera = Camera3D.new()
	add_child(camera)
	camera.current = true
	camera.fov = 72
	bike = Bike.new()
	bike.ground_height = height_at
	bike.manual_drive = not _trainer_ride
	add_child(bike)
	reset_ride()
	loading = false

func reset_ride() -> void:
	bike.position = Vector3(center(15),height_at(center(15),15)+0.05,15)
	bike.heading = atan2(center(16)-center(15),1.0)
	bike.rotation = Vector3(0,bike.heading,0)
	bike.velocity = Vector3.ZERO
	bike.airborne = false
	bike.speed = 0.0

func _physics_process(delta: float) -> void:
	if loading or not is_instance_valid(bike):
		return
	var drive := Input.get_axis("brake","accelerate")
	if not Input.is_action_pressed("balance_mode"):
		drive = clampf(drive + Input.get_axis("stick_back","stick_forward"),-1.,1.)
	if _trainer_ride:
		bike.cadence = Trainer.pedal_rpm()
		if not bike.airborne:
			bike.speed = Trainer.speed_mps() if Trainer.status == "connected" and Trainer.has_speed() else 0.
	elif not bike.airborne:
		bike.speed = clampf(bike.speed + delta*(drive*3.-0.18),0.,18.)
		bike.cadence = minf(105.,bike.speed*12.) if drive > 0 else 0.
	if Input.is_physical_key_pressed(KEY_R) or bike.position.z < 0 or bike.position.z > 250 or absf(bike.position.x-center(bike.position.z)) > 120 or bike.position.x > 45:
		reset_ride()
	var fwd: Vector3 = bike.forward_dir()
	if cockpit:
		camera.global_position = bike._model.to_global(Vector3(0,1.49,.16))
		var basis: Basis = bike._model.global_basis.orthonormalized()
		camera.look_at(camera.global_position + basis * Vector3(0,-.39,.92),basis.y)
	else:
		camera.position = camera.position.lerp(bike.position-fwd*5.2+Vector3.UP*2.7,1.-exp(-8.*delta))
		camera.look_at(bike.position+fwd*7.+Vector3.UP*1.2)
	hud.text = "ART LAB 001 / PROTOTYPE\n%02d KM/H  |  C CAMERA  R RESET  ESC MENU" % roundi(bike.speed*3.6)

func build_vegetation() -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in range(9):
		var angle := float(k)*2.39996
		var b := Basis(Vector3.UP,angle)
		var h := rng.randf_range(0.13,0.28)
		var w := rng.randf_range(0.012,0.023)
		var lean := rng.randf_range(0.04,0.12)
		for j in range(4):
			var t := float(j)/4.0
			var u := float(j+1)/4.0
			var p := Vector3(lean*t*t,h*t,0)
			var q := Vector3(lean*u*u,h*u,0)
			var l := Vector3(0,0,w*(1.0-t))
			var m := Vector3(0,0,w*(1.0-u))
			for v in [p-l,p+l,q+m,p-l,q+m,q-m]:
				surface.add_vertex(b*v)
	surface.generate_normals()
	var blade := surface.commit()
	var grass_mat := material(Color("#86ad49"))
	grass_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = blade
	mm.instance_count = 65000
	for i in range(mm.instance_count):
		var z := rng.randf_range(1,249)
		var x := center(z) + rng.randf_range(2.7,38.0) * (-1.0 if i%2 == 0 else 1.0)
		if x > 30.0:
			x = center(z)-rng.randf_range(3.0,38.0)
		var scale_factor := rng.randf_range(0.65,1.45)
		mm.set_instance_transform(i,Transform3D(Basis(Vector3.UP,rng.randf_range(0,TAU)).scaled(Vector3.ONE*scale_factor),Vector3(x,height_at(x,z)+0.0,z)))
		mm.set_instance_color(i,Color.WHITE.lerp(Color("#9ab96b"),rng.randf()))
	var patch := MultiMeshInstance3D.new()
	patch.multimesh = mm
	patch.material_override = grass_mat
	patch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(patch)
	if _custom_grove():
		return
	var species := ["Birch","Pine"]
	for kind in species:
		var variants: Array[PackedScene] = []
		for i in range(1,6):
			var path := "res://models/trees/Grove/%s_%d.gltf" % [kind,i]
			if ResourceLoader.exists(path):
				var asset := load(path) as PackedScene
				if asset != null:
					variants.append(asset)
		if variants.is_empty():
			continue
		for i in range(42):
			var z := clampf((65.0 if kind == "Birch" else 185.0)+rng.randfn(0,22),8,242)
			var x := center(z)-rng.randf_range(18,55)
			var tree_node := variants[i%variants.size()].instantiate() as Node3D
			add_child(tree_node)
			tree_node.position = Vector3(x,height_at(x,z),z)
			tree_node.rotation.y = rng.randf_range(0,TAU)
			var tree_scale := rng.randf_range(0.65,1.35)
			tree_node.scale = Vector3(tree_scale*1.35,tree_scale,tree_scale*1.35)
			if kind == "Birch":
				_green_birch(tree_node)

func build_landscape_backdrop(mat: Material) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for iz in range(80):
		for ix in range(80):
			var x := -600.0+ix*15.0
			var z := -475.0+iz*15.0
			if x > -150 and x < 150 and z > -15 and z < 265:
				continue
			for p in [Vector2(x,z),Vector2(x+15,z),Vector2(x+15,z+15),Vector2(x,z),Vector2(x+15,z+15),Vector2(x,z+15)]:
				var edge := maxf(absf(p.x)-135.0,maxf(-p.y,p.y-250.0))
				var hills := 8.0+12.0*sin(p.x*.012+p.y*.007)+9.0*cos(p.y*.019-p.x*.008)
				var y := lerpf(-5.0,hills,smoothstep(0.0,150.0,edge))
				st.add_vertex(Vector3(p.x,y,p.y))
	st.generate_normals()
	mesh_at(st.commit(),Vector3.ZERO,mat)

func _green_birch(node: Node) -> void:
	if node is MeshInstance3D:
		var mesh_node := node as MeshInstance3D
		if mesh_node.mesh != null:
			for i in range(mesh_node.mesh.get_surface_count()):
				var original := mesh_node.get_active_material(i) as StandardMaterial3D
				if original == null:
					continue
				var name_hint := (original.resource_name+" "+mesh_node.name).to_lower()
				if "leaf" in name_hint or "leaves" in name_hint or "foliage" in name_hint:
					var summer := original.duplicate() as StandardMaterial3D
					summer.albedo_color = Color(0.72,1.0,0.65)
					mesh_node.set_surface_override_material(i,summer)
	for child in node.get_children():
		_green_birch(child)

func _custom_grove() -> bool:
	var assets: Array[PackedScene] = []
	for variant in range(1,6):
		for lod in range(3):
			var path := "res://models/trees/Graveloop/GL_Birch_%02d_LOD%d.glb" % [variant,lod]
			if not ResourceLoader.exists(path):
				return false
			var asset := load(path) as PackedScene
			if asset == null:
				return false
			assets.append(asset)
	var v4: Array[PackedScene] = []
	for lod in range(3):
		var file := "res://models/trees/Graveloop/GL_Birch_01_V4_LOD%d.glb" % lod
		if ResourceLoader.exists(file):
			var packed := load(file) as PackedScene
			if packed != null:
				v4.append(packed)
	var debris: Dictionary = {}
	for kind: String in ["Dead","Fallen","Uprooted","Rooted"]:
		var levels: Array[PackedScene] = []
		for lod in range(3):
			var file := "res://models/trees/Graveloop/GL_Birch_%s_LOD%d.glb" % [kind,lod]
			if ResourceLoader.exists(file):
				var packed := load(file) as PackedScene
				if packed != null:
					levels.append(packed)
		if levels.size() == 3:
			debris[kind] = levels
	var shape_cache: Dictionary = {}
	var gen := RandomNumberGenerator.new()
	gen.seed = 190105
	var positions: Array[Vector3] = []
	for group: Vector2 in [Vector2(-13,32),Vector2(-29,78),Vector2(-20,130),Vector2(-39,190),Vector2(-17,224)]:
		for attempt in range(28):
			var z := clampf(group.y + gen.randfn(0,12),5,245)
			var x: float = center(z) + group.x + gen.randfn(0,8)
			if absf(x-center(z)) < 5.5 or x > 28 or x < -105:
				continue
			var pos := Vector3(x,height_at(x,z),z)
			var clear := true
			for other in positions:
				if pos.distance_squared_to(other) < 16.0:
					clear = false
					break
			if not clear:
				continue
			positions.append(pos)
			var tree := Node3D.new()
			add_child(tree)
			tree.position = pos
			tree.rotation.y = gen.randf_range(0,TAU)
			var age := gen.randf()
			# Three age cohorts: saplings, middle-aged trees and mature canopy.
			var h: float
			if age < 0.30:
				h = gen.randf_range(0.18,0.40)
			elif age < 0.72:
				h = gen.randf_range(0.70,1.02)
			else:
				h = gen.randf_range(1.38,1.85)
			var trunk_class := gen.randi_range(0,2)
			var crown_class := gen.randi_range(0,2)
			var w: float = pow(h, 1.12) * [0.68,1.0,1.35][trunk_class]
			tree.scale = Vector3(w,h,w)
			var variant := gen.randi_range(0,4)
			var life := gen.randf()
			var kind := ""
			if life < 0.07:
				kind = "Dead"
			elif life < 0.12:
				kind = "Fallen"
			elif life < 0.15:
				kind = "Uprooted"
			if life >= 0.15 and life < 0.23:
				tree.scale = Vector3.ONE
				_birch_stump(tree, gen.randf_range(0.16,0.42), gen.randf_range(0.25,0.65), life < 0.19)
				continue
			if debris.has(kind):
				if kind == "Dead":
					_add_birch_debris(tree,debris[kind])
					continue
				elif absf(x-center(z)) > 15.0:
					# Keep logs roughly parallel to the road and fit the terrain slope.
					var direction := 1.0 if z < 235.0 else -1.0
					var length := gen.randf_range(0.7,1.15)
					var dz := 7.0 * length * direction
					var end_height: float = height_at(x,z+dz)
					var safe := true
					for step in range(9):
						var zz := z + dz * float(step)/8.0
						if absf(x-center(zz)) < 7.0 or absf(height_at(x,zz)-lerpf(pos.y,end_height,float(step)/8.0)) > 0.25:
							safe = false
					if not safe:
						tree.queue_free()
						continue
					var axis := Vector3(0,end_height-pos.y,dz).normalized()
					var cross_axis := axis.cross(Vector3.UP).normalized()
					tree.basis = Basis(axis, cross_axis.cross(axis).normalized(), cross_axis).scaled(Vector3.ONE*length)
					tree.position.y -= 0.22 * length
					_add_birch_debris(tree,debris[kind])
					continue
			if not (v4.size() == 3 and variant == 0) and age > 0.72 and debris.has("Rooted") and gen.randf() < 0.55:
				var roots := Node3D.new()
				tree.add_child(roots)
				roots.scale = Vector3(0.68,0.40,0.68)
				roots.position.y = -0.10
				_add_birch_debris(roots,debris["Rooted"])
			# Separate RNG: foliage variation must not change the existing grove layout.
			var foliage_rng := RandomNumberGenerator.new()
			foliage_rng.seed = 7103 + positions.size() * 7919
			var density_roll := foliage_rng.randf()
			var tint: Color = [Color(1.0,1.0,1.0),Color(1.16,1.20,0.83),Color(0.82,1.12,0.88),Color(0.94,1.04,0.86),Color(1.22,1.12,0.72),Color(0.92,1.23,1.02),Color(1.28,1.32,1.12)][foliage_rng.randi_range(0,6)]
			var density: int = 0 if density_roll < 0.15 else (1 if density_roll < 0.50 else 2)
			for lod in range(3):
				var use_v4 := v4.size() == 3 and variant == 0
				if use_v4:
					tree.name = "GL_Linden_%d" % positions.size()
				var model := (v4[lod] if use_v4 else assets[variant*3+lod]).instantiate() as Node3D
				tree.add_child(model)
				_tree_lod(model,lod)
				_shape_birch(model, crown_class, trunk_class, shape_cache)
				if not use_v4:
					_fill_birch_crown(model, density, lod, shape_cache)
				else:
					_v4_cutout(model)
					_linden_bark(model,shape_cache)
				_tint_birch(model,tint,shape_cache)
	print("Art Lab custom birches: ",positions.size())
	return true

func _tree_lod(node: Node, lod: int) -> void:
	if node is GeometryInstance3D:
		var geometry := node as GeometryInstance3D
		geometry.visibility_range_begin = [0.0,18.0,45.0][lod]
		geometry.visibility_range_end = [18.0,45.0,150.0][lod]
		if lod == 2:
			geometry.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for child in node.get_children():
		_tree_lod(child,lod)

# Cached mesh variants: independently widen the upper crown relative to the trunk.
func _shape_birch(node: Node, crown_class: int, trunk_class: int, cache: Dictionary) -> void:
	if node is MeshInstance3D:
		var inst := node as MeshInstance3D
		var source := inst.mesh
		if source is ArrayMesh:
			var key := "%s:%d:%d" % [source.get_instance_id(), crown_class, trunk_class]
			if not cache.has(key):
				var shaped := ArrayMesh.new()
				var crown: float = [0.72,1.0,1.38][crown_class]
				var trunk: float = [0.68,1.0,1.35][trunk_class]
				for surface in range(source.get_surface_count()):
					var arrays: Array = source.surface_get_arrays(surface)
					var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
					var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL] if arrays[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
					for i in range(vertices.size()):
						var p := vertices[i]
						var blend := smoothstep(1.4,4.8,p.y)
						var factor := lerpf(1.0,crown/trunk,blend)
						p.x *= factor
						p.z *= factor
						vertices[i] = p
						if i < normals.size():
							var n := normals[i]
							normals[i] = Vector3(n.x/factor,n.y,n.z/factor).normalized()
					arrays[Mesh.ARRAY_VERTEX] = vertices
					if not normals.is_empty():
						arrays[Mesh.ARRAY_NORMAL] = normals
					shaped.add_surface_from_arrays(source.surface_get_primitive_type(surface),arrays)
					shaped.surface_set_material(surface,source.surface_get_material(surface))
				cache[key] = shaped
			inst.mesh = cache[key] as ArrayMesh
	for child in node.get_children():
		_shape_birch(child,crown_class,trunk_class,cache)

func _add_birch_debris(parent: Node3D, levels: Array) -> void:
	for lod in range(3):
		var packed := levels[lod] as PackedScene
		var model := packed.instantiate() as Node3D
		parent.add_child(model)
		_tree_lod(model,lod)
		_repair_debris_bark(model)

func _repair_debris_bark(node: Node) -> void:
	if node is MeshInstance3D:
		var inst := node as MeshInstance3D
		if inst.mesh != null:
			var bark := ShaderMaterial.new()
			bark.shader = preload("res://art_lab/birch_bark.gdshader")
			for i in range(inst.mesh.get_surface_count()):
				var mat := inst.get_active_material(i)
				if mat != null and ("ivory bark" in mat.resource_name.to_lower() or "dark bark" in mat.resource_name.to_lower()):
					inst.set_surface_override_material(i,bark)
	for child in node.get_children():
		_repair_debris_bark(child)

# Add coherent foliage layers, sharing cached geometry between trees.
# Only leaf surfaces are copied; trunks, roots and deadwood remain unchanged.
func _fill_birch_crown(node: Node, density: int, lod: int, cache: Dictionary) -> void:
	if density == 0:
		return
	var children := node.get_children()
	if node is MeshInstance3D:
		var inst := node as MeshInstance3D
		var source := inst.mesh
		if source != null:
			var key := "foliage:%s" % source.get_instance_id()
			if not cache.has(key):
				var foliage := ArrayMesh.new()
				for surface in range(source.get_surface_count()):
					var mat := inst.get_active_material(surface)
					var hint := String(inst.name).to_lower()
					if mat != null:
						hint += " " + mat.resource_name.to_lower()
					if not ("foliage" in hint or "leaf" in hint or "leaves" in hint):
						continue
					var arrays: Array = source.surface_get_arrays(surface)
					foliage.add_surface_from_arrays(source.surface_get_primitive_type(surface), arrays)
					foliage.surface_set_material(foliage.get_surface_count()-1,mat)
				cache[key] = foliage
			var leaf_mesh := cache[key] as ArrayMesh
			if leaf_mesh.get_surface_count() > 0:
				var copies: int = density if lod < 2 else 1
				for i in range(copies):
					var layer := MeshInstance3D.new()
					layer.mesh = leaf_mesh
					layer.rotation.y = 0.13 if i == 0 else -0.19
					layer.scale = Vector3(0.94,0.98,0.94) if i == 0 else Vector3(1.04,0.96,1.04)
					layer.position = Vector3(0.06,-0.08,0.04) if i == 0 else Vector3(-0.08,0.13,-0.05)
					layer.visibility_range_begin = inst.visibility_range_begin
					layer.visibility_range_end = inst.visibility_range_end
					layer.cast_shadow = inst.cast_shadow if i == 0 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					inst.add_child(layer)
	for child in children:
		_fill_birch_crown(child,density,lod,cache)


func _v4_cutout(node: Node) -> void:
	if node is MeshInstance3D:
		var inst := node as MeshInstance3D
		if inst.mesh != null:
			for i in range(inst.mesh.get_surface_count()):
				var original := inst.get_active_material(i) as StandardMaterial3D
				if original != null and "v4 foliage" in original.resource_name.to_lower():
					var cutout := original.duplicate() as StandardMaterial3D
					cutout.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
					cutout.alpha_scissor_threshold = 0.35
					cutout.cull_mode = BaseMaterial3D.CULL_DISABLED
					inst.set_surface_override_material(i,cutout)
	for child in node.get_children():
		_v4_cutout(child)

func _tint_birch(node: Node, tint: Color, cache: Dictionary) -> void:
	if node is MeshInstance3D:
		var inst := node as MeshInstance3D
		if inst.mesh != null:
			for i in range(inst.mesh.get_surface_count()):
				var original := inst.get_active_material(i) as StandardMaterial3D
				if original == null:
					continue
				var hint := (original.resource_name + " " + String(inst.name)).to_lower()
				if not ("leaf" in hint or "leaves" in hint or "foliage" in hint):
					continue
				var key := "tint:%s:%s" % [original.get_instance_id(),str(tint)]
				if not cache.has(key):
					var mat := original.duplicate() as StandardMaterial3D
					mat.albedo_color = original.albedo_color * tint
					if "v4" in hint:
						mat.albedo_color = Color(1.0,1.0,0.92) * tint
						mat.emission_enabled = true
						mat.emission = Color(0.19,0.32,0.065)
						mat.emission_energy_multiplier = 0.32
						mat.backlight_enabled = true
						mat.backlight = Color(0.22,0.36,0.10)
					cache[key] = mat
				inst.set_surface_override_material(i,cache[key] as Material)
	for child in node.get_children():
		_tint_birch(child,tint,cache)

func _birch_stump(parent: Node3D, radius: float, h: float, broken: bool) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var top: Array[Vector3] = []
	var bottom: Array[Vector3] = []
	for i in range(20):
		var angle := TAU*float(i)/20.0
		var r := radius*(1.0+0.07*sin(angle*5.0))
		var y := h + (0.13*sin(angle*7.0)+0.06*cos(angle*3.0) if broken else 0.012*sin(angle*3.0))
		top.append(Vector3(cos(angle)*r,y,sin(angle)*r))
		bottom.append(Vector3(cos(angle)*r*1.22,-0.10,sin(angle)*r*1.22))
	for i in range(20):
		var j := (i+1)%20
		for p in [bottom[i],top[j],top[i],bottom[i],bottom[j],top[j]]:
			st.add_vertex(p)
	st.generate_normals()
	var bark := ShaderMaterial.new()
	bark.shader = preload("res://art_lab/birch_bark.gdshader")
	var side := MeshInstance3D.new()
	side.mesh = st.commit()
	side.material_override = bark
	parent.add_child(side)
	var cap := SurfaceTool.new()
	cap.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(20):
		var j := (i+1)%20
		for ring in range(8):
			var a := float(ring)/8.0
			var b := float(ring+1)/8.0
			var mid := Vector3(0,h-(0.09 if broken else 0.0),0)
			var col := Color("#a88b62") if ring%2 == 0 else Color("#c5ad80")
			if broken:
				col = col.darkened(0.18)
			for p in [mid.lerp(top[i],a),mid.lerp(top[j],b),mid.lerp(top[i],b),mid.lerp(top[i],a),mid.lerp(top[j],a),mid.lerp(top[j],b)]:
				cap.set_color(col)
				cap.add_vertex(p)
	cap.generate_normals()
	var wood := ShaderMaterial.new()
	wood.shader = preload("res://art_lab/stump_wood.gdshader")
	wood.set_shader_parameter("radius",radius)
	wood.set_shader_parameter("broken",broken)
	var end := MeshInstance3D.new()
	end.mesh = cap.commit()
	end.material_override = wood
	parent.add_child(end)

# Reuse the dense canopy pilot as a separate broadleaf species.
func _linden_bark(node: Node, cache: Dictionary) -> void:
	if node is MeshInstance3D:
		var inst := node as MeshInstance3D
		if inst.mesh != null:
			for i in range(inst.mesh.get_surface_count()):
				var original := inst.get_active_material(i)
				var hint := String(inst.name).to_lower()
				if original != null:
					hint += " " + original.resource_name.to_lower()
				if "foliage" in hint or "leaf" in hint or "leaves" in hint:
					continue
				if not cache.has("linden_bark"):
					var shader := Shader.new()
					shader.code = """shader_type spatial;
varying vec3 p;
void vertex(){p=VERTEX;}
void fragment(){
float a=atan(p.z,p.x);
float warp=sin(p.y*3.1+a*5.0)*.35+sin(p.y*11.0+a*9.0)*.12;
float grooves=pow(0.5+0.5*sin(a*23.0+warp),12.0);
float grain=0.5+0.5*sin(a*71.0+sin(p.y*17.0)*.6);
ALBEDO=mix(vec3(.32,.28,.21),vec3(.14,.12,.09),grooves*.8)+grain*.045;
ROUGHNESS=.96;
}"""
					var bark := ShaderMaterial.new()
					bark.shader = shader
					cache["linden_bark"] = bark
				inst.set_surface_override_material(i,cache["linden_bark"] as Material)
	for child in node.get_children():
		_linden_bark(child,cache)
