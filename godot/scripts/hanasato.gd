extends Node3D

# Local +Z faces the street. Batch repeated architectural details by shape.
const TIMBER := "59382e"
const CEDAR := "975039"
const SLATE := "303e50"
const RED := "d64129"
const PAPER := "ffdb93"
var _frame := Transform3D.IDENTITY
var _parts := {}
var _rng := RandomNumberGenerator.new()
var _roofs := SurfaceTool.new()
var _walls := StaticBody3D.new()


func _ready() -> void:
	_rng.seed = 35297
	add_child(_walls)
	_roofs.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side in [-1, 1]:
		for i in 4:
			var z: float = [-18., -8., 8., 18.][i]
			var style := (i + (2 if side == 1 else 0)) % 4
			_frame = Transform3D(Basis(Vector3.UP, -side * PI / 2.), Vector3(side * (9.4 + .45 * (style % 2)), 0, z))
			_shop(style)
		_frame = Transform3D.IDENTITY
		for z in [-25., -12.9, 13., 25.]:
			_cherry(Vector3(side * (6. + _rng.randf()), 0., z), _rng.randf_range(.85, 1.17))
		for z in [-26., -5., 5., 26.]:
			_stone_light(Vector3(side * 4.25, 0., z))
		for i in 26:
			var z := i * 2. - 25.
			if absf(z) > 3.:
				_box(Vector3(3.76 * side, -.03, z), Vector3(1.38, .14, 1.955), ["998c7c","ad9d89","b3a896"][i%3])
		for i in 80:
			var p := Vector3(side * _rng.randf_range(1.8, 4.5), .065, _rng.randf_range(-26., 26.))
			_box(p, Vector3(.085, .012, .055), "ffc0d0", Basis(Vector3.UP, i))
	_string_lights(-13.)
	_string_lights(13.)
	_garden()
	_tea_corner()
	_petals()
	_finish()


func _part(kind: String, p: Vector3, size: Vector3, tint: String, basis := Basis.IDENTITY) -> void:
	if not _parts.has(kind):
		_parts[kind] = []
	_parts[kind].append([_frame * Transform3D(basis.scaled_local(size), p), Color(tint)])


func _box(p: Vector3, size: Vector3, tint: String, basis := Basis.IDENTITY) -> void:
	_part("box", p, size, tint, basis)


func _beam(a: Vector3, b: Vector3, width: float, tint: String) -> void:
	var axis := b - a
	_box((a + b) * .5, Vector3(width, axis.length(), width), tint, Basis(Quaternion(Vector3.UP, axis.normalized())))


func _solid(p: Vector3, size: Vector3) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.transform = _frame * Transform3D(Basis.IDENTITY, p)
	_walls.add_child(collider)


func _finish() -> void:
	for key in _parts:
		var shape: PrimitiveMesh
		if key == "box":
			shape = BoxMesh.new()
		else:
			var sphere := SphereMesh.new()
			sphere.radial_segments = 8 if key == "leaf" else 14
			sphere.rings = 4 if key == "leaf" else 8
			shape = sphere
		var mat := StandardMaterial3D.new()
		mat.vertex_color_use_as_albedo = true
		mat.roughness = .9
		if key == "lamp":
			mat.emission_enabled = true
			mat.emission = Color("ff9c43")
			mat.emission_energy_multiplier = .52
		shape.material = mat
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.use_colors = true
		batch.mesh = shape
		batch.instance_count = _parts[key].size()
		for i in batch.instance_count:
			batch.set_instance_transform(i, _parts[key][i][0])
			batch.set_instance_color(i, _parts[key][i][1])
		var node := MultiMeshInstance3D.new()
		node.multimesh = batch
		node.visibility_range_end = 145.
		add_child(node)
	_parts.clear()
	var tiles := MeshInstance3D.new()
	_roofs.generate_normals()
	tiles.mesh = _roofs.commit()
	var clay := StandardMaterial3D.new()
	clay.vertex_color_use_as_albedo = true
	clay.cull_mode = BaseMaterial3D.CULL_DISABLED
	tiles.material_override = clay
	tiles.visibility_range_end = 145.
	add_child(tiles)


func _roof(h: float, w: float, d: float, rise: float) -> void:
	# Three overlapping pitches and rising corners form the tiled hip roof.
	var prev := PackedVector3Array()
	for t: float in [0., .28, .63, 1.]:
		var ring := PackedVector3Array()
		var half := Vector3(lerpf(w, maxf(.18, w - d), t), 0., lerpf(d, .08, t))
		for corner in [Vector3(-1,0,1), Vector3(1,0,1), Vector3(1,0,-1), Vector3(-1,0,-1)]:
			ring.append(half * corner + Vector3.UP * (h + rise * pow(t, 1.55)))
		for i in 4:
			var j := (i + 1) % 4
			_beam(ring[i], ring[j], .13 if t == 0. else .055, SLATE)
			if t == 0.:
				_beam(ring[i] - Vector3.UP * .16, ring[j] - Vector3.UP * .16, .19, TIMBER)
				continue
			var n := ceili(prev[i].distance_to(prev[j]) / .33)
			for k in n:
				var a := prev[i].lerp(prev[j], float(k) / n)
				var b := prev[i].lerp(prev[j], float(k+1) / n)
				var c := ring[i].lerp(ring[j], float(k) / n)
				var e := ring[i].lerp(ring[j], float(k+1) / n)
				_roofs.set_color(Color("475568").lightened(.025 * (k%3)))
				for v in [a,c,b,b,c,e]:
					_roofs.add_vertex(_frame * v)
			_beam(prev[i], ring[i], .19, "596775")
		prev = ring
	var ridge := maxf(.18, w - d)
	_box(Vector3(0,h+rise+.08,0), Vector3(2.*ridge+.6,.24,.31), SLATE)
	for side in [-1,1]:
		_beam(Vector3(side*w,h, d), Vector3(side*(w+.22),h+.21,d+.22), .18, SLATE)


func _lantern(p: Vector3, cream := false) -> void:
	_part("lamp", p, Vector3(.46,.67,.46), PAPER if cream else "fa3822")
	for side in [-1,1]:
		_box(p + Vector3.UP * side * .31, Vector3(.26,.08,.26), TIMBER)
	_box(p - Vector3.UP * .44, Vector3(.036,.21,.036), RED)


func _string_lights(z: float) -> void:
	var last := Vector3(-6,5.6,z)
	for i in range(-5,7):
		var p := Vector3(i, 4.65 + .95 * i*i / 36., z)
		_beam(last, p, .025, TIMBER)
		if abs(i) < 5:
			_lantern(p - Vector3.UP * .35, i%2 == 0)
		last = p


func _shop(style: int) -> void:
	var high := style == 0 or style == 3
	var h := 5.85 if high else 3.35
	var cloth: String = ["204868","b53c32","397363","9b5631"][style]
	var wall: String = ["e8cc9d","f6deba","eadbbb","d5aa80"][style]
	_box(Vector3(0,h*.5,0), Vector3(7.7,h,6.), wall)
	_solid(Vector3(0,h*.5,0), Vector3(7.7,h,6.))
	_box(Vector3(0,.15,.46), Vector3(8.,.32,7.3), "786555")
	for j in 6:
		_box(Vector3(0,.36,3.05+j*.19), Vector3(7.94,.11,.177), CEDAR)
	for side in [-1,1]:
		_box(Vector3(side*3.86,.8,0), Vector3(.1,1.6,6.), TIMBER)
		for z in [-3.,0.,3.]:
			_box(Vector3(side*3.85,h*.5,z), Vector3(.19,h,.19), TIMBER)
		_box(Vector3(side*3.92,2.18,1.52),Vector3(.1,1.13,1.97),PAPER)
		for slat in 8:
			_box(Vector3(side*4.,2.18,.54+slat*.28),Vector3(.09,1.24,.058),TIMBER)
		for y in [1.57,2.18,2.79]:
			_box(Vector3(side*4.,y,1.5),Vector3(.09,.072,2.1),TIMBER)
		_box(Vector3(side*3.57,1.72,3.95), Vector3(.15,3.2,.15), TIMBER)
		_lantern(Vector3(side*2.99,2.38,4.), style%2==0)
		_box(Vector3(side*2.39,1.61,3.06),Vector3(2.46,2.28,.13),PAPER)
		for j in 12:
			_box(Vector3(side*(1.22+.21*j),1.6,3.15),Vector3(.046,2.34,.08),TIMBER)
		for y in [.48,1.,1.62,2.2,2.78]:
			_box(Vector3(side*2.4,y,3.15),Vector3(2.5,.065,.09),TIMBER)
		_box(Vector3(side*1.07,1.67,3.18),Vector3(.14,2.63,.18),TIMBER)
		_box(Vector3(side*.5,1.6,3.03), Vector3(.98,2.48,.08), "603f30")
		_box(Vector3(side*.5,1.49,3.09), Vector3(.8,1.47,.07), "c49058")
		for k in 5:
			_box(Vector3(side*(.15+k*.17),1.45,3.15),Vector3(.04,1.65,.06),TIMBER)
	for y in [2.91,h-.2]:
		_box(Vector3(0,y,3.1),Vector3(8.,.21,.2),TIMBER)
	if high:
		_box(Vector3(0,3.22,3.66),Vector3(8.65,.2,1.86),SLATE,Basis(Vector3.RIGHT,.19))
		_box(Vector3(0,4.6,3.02),Vector3(6.6,1.48,.1),"846345")
		for j in 27:
			_box(Vector3(-3.25+j*.25,4.6,3.13),Vector3(.06,1.55,.09),TIMBER)
		for y in [3.81,4.58,5.39]:
			_box(Vector3(0,y,3.14),Vector3(6.95,.11,.13),TIMBER)
	_roof(h+.05,4.63,4.52 if not high else 3.74,1.68)
	# Split noren curtains with a five-petal shop crest.
	_box(Vector3(0,2.76,3.64), Vector3(2.85,.075,.075),CEDAR)
	for j in 4:
		var x := (j-1.5)*.62
		_box(Vector3(x,2.29,3.64), Vector3(.59,.91,.036),cloth)
		for k in 5:
			var a := TAU*k/5.
			_part("leaf", Vector3(x+.09*sin(a),2.32+.09*cos(a),3.67),Vector3(.09,.15,.025),"ffebc3",Basis(Vector3.BACK,-a))
	_box(Vector3(-2.39,.66,4.46),Vector3(1.9,.15,.44),CEDAR)
	for x in [-3.,-1.78]:
		_box(Vector3(x,.3,4.46),Vector3(.14,.6,.35),TIMBER)
	_box(Vector3(2.2,.28,4.45),Vector3(1.82,.5,.5),TIMBER)
	for j in 12:
		var p := Vector3(1.42+.14*j,.58,4.45+sin(j)*.09)
		_part("leaf",p,Vector3(.35,.34,.33),"528144")
		_part("leaf",p+Vector3.UP*.15,Vector3(.17,.18,.17),"ffb9cf" if j%2 else "ef6753")


func _cherry(p: Vector3, scale_tree: float) -> void:
	var fork := p + Vector3(.35,2.65,.15)*scale_tree
	_beam(p,fork,.4,TIMBER)
	_solid(p + Vector3.UP*1.25, Vector3(.55,2.5,.55))
	for i in 7:
		var a := i*2.4
		var top := fork + Vector3(cos(a)*1.8,1.2+i*.32,sin(a)*1.8)*scale_tree
		_beam(fork,top,.18,TIMBER)
		for j in 10:
			var delta := Vector3(_rng.randf_range(-1.,1.),_rng.randf_range(-.5,.6),_rng.randf_range(-1.,1.))
			var tint: String = ["d67e9b","ee92af","ffaec4","ffd4da"][clampi(roundi(delta.y*3.+1.8),0,3)]
			_part("leaf",top+delta*scale_tree,Vector3(1.84,1.36,1.83)*scale_tree,tint)


func _stone_light(p: Vector3) -> void:
	_solid(p + Vector3.UP * .83, Vector3(.48,1.66,.48))
	_box(p+Vector3.UP*.55,Vector3(.28,1.1,.28),"777873")
	_box(p+Vector3.UP*.1,Vector3(.65,.2,.65),"625f59")
	for y in [1.05,1.64]:
		_box(p+Vector3.UP*y,Vector3(.74,.14,.74),"575759")
	_box(p+Vector3.UP*1.36,Vector3(.45,.46,.45),PAPER)
	_part("leaf",p+Vector3.UP*1.79,Vector3(.5,.4,.5),"777873")
	for x in [-.23,.23]:
		for z in [-.23,.23]:
			_box(p+Vector3(x,1.33,z),Vector3(.06,.57,.06),SLATE)


func _garden() -> void:
	_frame = Transform3D(Basis(Vector3.UP,-PI/2.),Vector3(26,0,0))
	for side in [-1,1]:
		_cherry(Vector3(side*7.,0,4.),1.25)
		_cherry(Vector3(side*8.,0,-5.),1.)
		_stone_light(Vector3(side*3.1,0,6.))
		var post := Vector3(side*3.4,0,12.)
		_box(post+Vector3.UP*2.48,Vector3(.43,4.96,.43),RED)
		_box(post+Vector3.UP*.46,Vector3(.52,.92,.52),SLATE)
		_solid(post+Vector3.UP*2.,Vector3(.5,4.,.5))
		for j in 9:
			var p := Vector3(side*5.,0,j*1.2-2.)
			_part("leaf",p,Vector3(2.,1.9,1.9),"568144" if j%2 else "406d40")
		for x in [-4.,4.]:
			_box(Vector3(x,2.,side*3.),Vector3(.4,4.,.4),RED)
	_box(Vector3(0,3.86,12),Vector3(8.6,.24,.29),RED)
	_box(Vector3(0,4.84,12),Vector3(9.6,.42,.55),RED)
	_box(Vector3(0,5.12,12),Vector3(9.94,.2,.68),SLATE)
	_box(Vector3(0,4.39,12),Vector3(.59,.91,.37),RED)
	_box(Vector3(0,2.,0),Vector3(7.9,4.,5.9),TIMBER)
	_solid(Vector3(0,2.,0),Vector3(8.,4.,6.))
	for side in [-1,1]:
		_box(Vector3(side*.83,1.82,3.04),Vector3(1.58,2.95,.16),CEDAR)
		_box(Vector3(side*2.68,1.92,3.04),Vector3(1.56,2.22,.14),PAPER)
		for j in 8:
			_box(Vector3(side*(1.93+j*.215),1.92,3.15),Vector3(.07,2.28,.11),TIMBER)
		for y in [.91,1.91,2.99]:
			_box(Vector3(side*2.68,y,3.18),Vector3(1.78,.09,.13),TIMBER)
			_box(Vector3(side*.83,y,3.15),Vector3(1.59,.094,.1),"4a3027")
		for x in [1.75,3.67]:
			_box(Vector3(side*x,2.,3.24),Vector3(.25,4.,.25),RED)
		_lantern(Vector3(side*2.67,3.25,4.14))
		_part("leaf", Vector3(side*.25,1.65,3.23),Vector3(.2,.2,.1),"d19f4f")
	_box(Vector3(0,3.69,3.42),Vector3(8.7,.3,.43),RED)
	_box(Vector3(0,3.69,3.68),Vector3(1.49,.62,.12),"d8a85e")
	_box(Vector3(0,3.69,3.76),Vector3(1.34,.49,.09),SLATE)
	for x in [-.36,0.,.36]:
		_box(Vector3(x,3.69,3.83),Vector3(.19,.19,.05),"ffe29b",Basis(Vector3.BACK,PI/4.))
	for i in 4:
		_box(Vector3(0,.09*i,4.2-i*.31),Vector3(8.6,.16,.45),"968675")
	for i in 3:
		_roof(4.+i*2.75,5.6-i,4.8-i,1.68)
		if i<2:
			_box(Vector3(0,5.99+2.75*i,0), Vector3(6.-i*2.,1.55,5.-i*2.),RED)
			for x in range(-2+i,3-i):
				_box(Vector3(x,6.08+2.75*i,2.51-i),Vector3(.71,.81,.1),PAPER)
	_box(Vector3(0,12.,0),Vector3(.15,2.6,.15),"ba8840")
	for i in 6:
		_part("leaf",Vector3(0,11.44+i*.27,0),Vector3(.68-i*.07,.15,.68-i*.07),"e2ab47")
	_frame = Transform3D.IDENTITY
	for z in [-6.,6.]:
		_cherry(Vector3(-16.,0,z),1.1)
	for i in 8:
		_box(Vector3(-13.,.32,-3.5+i),Vector3(1.6,.54,.92),"85756a")
		_part("leaf",Vector3(-13.,.67,-3.5+i),Vector3(2.3,1.8,1.8),"639047")


func _tea_corner() -> void:
	var center := Vector3(-8.8,0,0)
	_box(center+Vector3.UP*1.52,Vector3(.11,3.05,.11),TIMBER)
	_solid(center+Vector3.UP,Vector3(.26,2.,.26))
	var top := center + Vector3.UP*3.23
	for i in 24:
		var a := TAU*i/24.
		var b := TAU*(i+1)/24.
		var p := center + Vector3(cos(a)*2.65,2.36,sin(a)*2.65)
		var q := center + Vector3(cos(b)*2.65,2.36,sin(b)*2.65)
		_roofs.set_color(Color("e64634" if i%2 else "c92d2e"))
		for vertex in [top,p,q]:
			_roofs.add_vertex(vertex)
		_beam(top,p,.037,"813124")
		_beam(p,q,.065,RED)
	for side in [-1,1]:
		var seat := center + Vector3(0,.52,side*1.36)
		_box(seat,Vector3(3.35,.2,.76),CEDAR)
		_solid(seat,Vector3(3.35,.36,.76))
		_box(seat+Vector3.UP*.13,Vector3(3.3,.09,.78),"b73333")
		for x in [-1.25,1.25]:
			_box(seat+Vector3(x,-.3,0),Vector3(.19,.47,.68),TIMBER)
		var tray := center + Vector3(side*.92,.75,0)
		_solid(tray,Vector3(1.22,.39,1.05))
		_box(tray,Vector3(1.22,.14,1.05),TIMBER)
		_box(tray-Vector3.UP*.39,Vector3(.24,.74,.24),CEDAR)
		_part("leaf",tray+Vector3.UP*.19,Vector3(.34,.26,.34),"587b76")
		for z in [-.32,.32]:
			_part("leaf",tray+Vector3(.12,.15,z),Vector3(.17,.18,.17),"f5ead1")


func _petals() -> void:
	var falling := GPUParticles3D.new()
	falling.amount = 420
	falling.lifetime = 8.
	falling.preprocess = 4.
	falling.position.y = 6.
	falling.visibility_aabb = AABB(Vector3(-11,-7,-29),Vector3(22,9,58))
	falling.visibility_range_end = 85.
	var motion := ParticleProcessMaterial.new()
	motion.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	motion.emission_box_extents = Vector3(6.,.6,25.)
	motion.gravity = Vector3(.08,-.13,.03)
	motion.direction = Vector3(-.2,-1.,.15)
	motion.initial_velocity_min = .32
	motion.initial_velocity_max = .61
	motion.angular_velocity_min = -145.
	motion.angular_velocity_max = 145.
	falling.process_material = motion
	var petal := QuadMesh.new()
	petal.size = Vector2(.06,.038)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("ffc5d4")
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	petal.material = mat
	falling.draw_pass_1 = petal
	falling.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(falling)
