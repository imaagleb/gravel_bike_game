extends RefCounted

# Build one flat-shaded mesh per species. Chunks instance the shared meshes.
var _st: SurfaceTool
var _rng := RandomNumberGenerator.new()


func build(kind: String) -> ArrayMesh:
	_rng.seed = hash(kind)
	_st = SurfaceTool.new()
	_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	match kind:
		"fir", "spruce":
			_bole(Vector3.ZERO, 7.0, .30, "673f34")
			var tint := Color("22776c") if kind == "fir" else Color("367e59")
			for i in 4:
				var p := Vector3(0, 1.5 + 1.48 * i, 0)
				var w := (2.18 - .32 * i) * (1.0 if kind == "fir" else .85)
				_form(p, Vector3(w, 3.65, w), [0, .09, .39, 1], [.04, 1, .63, 0], tint.lightened(.047 * i), 9)
		"maple", "oak", "birch":
			var birch := kind == "birch"
			_bole(Vector3.ZERO, 5.2, .19 if birch else .32, "e3dabb" if birch else "704338")
			var tint := Color("83b94a") if birch else Color("459655")
			if kind == "maple":
				tint = Color("eda23f")
			for i in 5:
				var a := i * 2.4
				var offset := Vector3(cos(a), 0, sin(a)) * (1.18 if birch else 1.62)
				_crown(offset + Vector3.UP * (2.9 + .36 * i), 1.36 if birch else 1.95, 3.48, tint)
			_crown(Vector3.UP * 4.65, 1.8 if birch else 2.48, 4.12, tint.lightened(.1))
		"bush", "heather":
			for i in 4:
				var p := Vector3(cos(i * 2.4), -.17, sin(i * 2.4)) * .51
				_crown(p, .68, _rng.randf_range(.72, 1.43), Color("418456") if kind == "bush" else Color("99b942"))
		"cactus":
			var green := Color("369665")
			_form(Vector3(0,-.24,0),Vector3(.24,3.55,.24),[0,.62,.94,1],[.85,1,.89,0],green,10)
			for side in [-1,1]:
				var y := 1.15 if side < 0 else 1.75
				for i in 4:
					var a := i*PI/6.
					var p := Vector3(side*(.15+.48*sin(a)),y+.42*(1.-cos(a)),0)
					_crown(p-Vector3.UP*.17,.19,.4,green)
				_form(Vector3(side*.63,y+.35,0),Vector3(.17,.95,.17),[0,.84,1],[1,.93,0],green,8)
			_crown(Vector3(0,3.19,0),.11,.21,Color("ff724a"))
		"wheat","crop":
			var grain := kind == "wheat"
			for i in 8:
				var p := Vector3((i%2)*.18,-.08,i*.13)
				var h := _rng.randf_range(.52,.84) if grain else _rng.randf_range(.27,.47)
				var tint := Color("f6c349") if grain else Color("85b633")
				var tip := p+Vector3(.07,h,.04)
				var w := .075 if grain else .15
				_face(p-Vector3.RIGHT*w,p+Vector3.RIGHT*w,tip,tint)
				_face(p+Vector3.RIGHT*w,p-Vector3.RIGHT*w,tip,tint)
				_face(p-Vector3.BACK*w,p+Vector3.BACK*w,tip,tint.darkened(.16))
				_face(p+Vector3.BACK*w,p-Vector3.BACK*w,tip,tint.darkened(.16))
		"reeds", "sedge", "rushes":
			var tall := kind != "sedge"
			for i in 22:
				var root := Vector3(_rng.randf_range(-.42,.42),0,_rng.randf_range(-.42,.42))
				var h := _rng.randf_range(.65,1.65) if tall else _rng.randf_range(.22,.65)
				var angle := _rng.randf_range(0.,TAU)
				var dir := Vector3(cos(angle),0,sin(angle))
				var edge := dir.cross(Vector3.UP)
				var tint := Color("#6f913b").lerp(Color("#b0b65a"),_rng.randf())
				var prev := root
				var prev_w := .022
				for j in range(1,8):
					var t := float(j)/7.
					var p := root+Vector3.UP*h*(t-.28*t*t*t)+dir*h*.48*t*t
					var width := .025*sin(PI*t)+.002
					_face(prev-edge*prev_w,prev+edge*prev_w,p+edge*width,tint)
					_face(prev-edge*prev_w,p+edge*width,p-edge*width,tint)
					_face(p+edge*width,prev+edge*prev_w,prev-edge*prev_w,tint.darkened(.12))
					_face(p-edge*width,p+edge*width,prev-edge*prev_w,tint.darkened(.12))
					prev = p
					prev_w = width
				if tall and i % 5 == 0:
					_bole(root,h,.012,"78854a")
					if kind == "rushes":
						_form(root+Vector3.UP*(h-.08),Vector3(.032,.19,.032),[0,.12,.8,1],[.4,1.,.9,.1],Color("#80502e"),12)
					else:
						_form(root+Vector3.UP*(h-.06),Vector3(.028,.22,.028),[0,.2,.5,.8,1],[.2,.8,1.,.6,0],Color("#b4a16b"),9)
		"bankstone":
			_form(Vector3(0,-.18,0),Vector3(.85,.95,.7),[0,.12,.32,.56,.78,.94,1],[.55,.85,1.,.94,.72,.35,0],Color("#77796b"),24)
		"lily":
			for i in 5:
				var p := Vector3(cos(i*2.4),0,sin(i*2.4))*.35
				var radius := _rng.randf_range(.12,.23)
				var tint := Color("#527536").lerp(Color("#a2b94f"),_rng.randf())
				for j in 22:
					var a := .28+float(j)*(TAU-.56)/22.
					var b := .28+float(j+1)*(TAU-.56)/22.
					_face(p,p+Vector3(cos(b)*radius,.008,sin(b)*radius),p+Vector3(cos(a)*radius,.008,sin(a)*radius),tint)
				if i == 2:
					for j in 12:
						var a := j*TAU/12.
						var d := Vector3(cos(a),0,sin(a))
						var e := d.cross(Vector3.UP)*.025
						_face(p+Vector3.UP*.03,p+d*.10+Vector3.UP*.075+e,p+d*.14+Vector3.UP*.09,Color("#fff5df"))
						_face(p+Vector3.UP*.03,p+d*.14+Vector3.UP*.09,p+d*.10+Vector3.UP*.075-e,Color("#fff5df"))
					_crown(p+Vector3.UP*.025,.035,.045,Color("#e7ba39"))
		"aquatic":
			for i in 12:
				var a := i*2.4
				var d := Vector3(cos(a),0,sin(a))
				var e := d.cross(Vector3.UP)*.035
				var prev := d*.06
				for j in range(1,9):
					var t := float(j)/8.
					var p := d*(.06+.24*t*t)+Vector3.UP*t*.85
					var width := sin(PI*t)*.9+.1
					_face(prev-e,prev+e,p+e*width,Color("#416d32"))
					_face(prev-e,p+e*width,p-e*width,Color("#56843a"))
					_face(p+e*width,prev+e,prev-e,Color("#416d32"))
					_face(p-e*width,p+e*width,prev-e,Color("#56843a"))
					prev = p
		"flowers":
			for i in 5:
				var p := Vector3(_rng.randf_range(-.34, .34), -.055, _rng.randf_range(-.34, .34))
				var h := _rng.randf_range(.26, .49)
				_bole(p, h, .014, "487542")
				_crown(p + Vector3.UP * (h - .04), .069, .082, Color("fff3cf") if i % 2 else Color("ffb420"))
	_st.generate_normals()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = .38 if kind == "bankstone" else 1.0
	if kind == "bankstone":
		mat.metallic_specular = .45
	_st.set_material(mat)
	return _st.commit()


func _bole(p: Vector3, h: float, w: float, color: String) -> void:
	_form(p - Vector3.UP * .25, Vector3(w, h + .25, w), [0, .15, 1], [1.32, .91, .52], Color(color), 7)


func _crown(p: Vector3, w: float, h: float, tint: Color) -> void:
	_form(p, Vector3(w, h, w), [0, .22, .55, .86, 1], [0, .83, 1, .68, 0], tint, 7)


func _form(p: Vector3, size: Vector3, levels: Array, widths: Array, tint: Color, sides: int) -> void:
	var prev := PackedVector3Array()
	for j in levels.size():
		var ring := PackedVector3Array()
		for i in sides:
			var a := TAU * (i + .23 * j) / sides
			var r: float = widths[j] * _rng.randf_range(.88, 1.12)
			ring.append(p + size * Vector3(r * cos(a), levels[j], r * sin(a)))
		if j > 0:
			for i in sides:
				var k := (i + 1) % sides
				var color := tint.darkened(_rng.randf_range(0, .09) + .16 * (1.0 - levels[j]))
				if widths[j - 1] > 0:
					_face(prev[i], prev[k], ring[i], color)
				if widths[j] > 0:
					_face(ring[i], prev[k], ring[k], color)
		prev = ring


func _face(a: Vector3, b: Vector3, c: Vector3, color: Color) -> void:
	_st.set_smooth_group(-1)
	_st.set_color(color)
	_st.add_vertex(a)
	_st.add_vertex(b)
	_st.add_vertex(c)
