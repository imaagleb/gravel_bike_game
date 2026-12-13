extends RefCounted

# Ordered control points (x, z). The long river crosses both coasts, the
# southern tributary feeds a lake and the northern creek fades into grass.
const COURSES := [
	[Vector2(-2250,315),Vector2(-1950,315),Vector2(-1730,425),Vector2(-1490,194),
	Vector2(-1310,257),Vector2(-1125,118),Vector2(-940,273),Vector2(-776,212),
	Vector2(-600,150),Vector2(-474,214),Vector2(-308,123),Vector2(-163,204),
	Vector2(0,150),Vector2(152,233),Vector2(362,135),Vector2(482,192),
	Vector2(600,150),Vector2(824,265),Vector2(1020,204),Vector2(1230,380),
	Vector2(1465,182),Vector2(1630,301),Vector2(1860,158),Vector2(2030,208),Vector2(2250,208)],
	[Vector2(-1390,-960),Vector2(-1200,-890),Vector2(-1050,-706),Vector2(-790,-794),
	Vector2(-564,-632),Vector2(-325,-716),Vector2(-90,-610),Vector2(78,-690),
	Vector2(240,-655),Vector2(431,-822),Vector2(650,-737),Vector2(800,-640)],
	[Vector2(-1270,896),Vector2(-1100,732),Vector2(-910,815),Vector2(-705,660),
	Vector2(-468,786),Vector2(-210,662),Vector2(90,856),Vector2(265,691),
	Vector2(450,740),Vector2(612,654),Vector2(821,916),Vector2(1010,884)]
]
const CROSSINGS := [
	[-2009.24,-1675.,-1294.,-930.,-600.,-310.,0.,362.,600.,970.,1320.,1682.,2077.45],
	[-1110.,-723.,-402.,47.,362.,610.],
	[-1015.,-691.,-230.,203.,589.,859.]
]
const OFFSET := 2400
var bridges: Array[Vector2] = []
var _channels: Array[PackedVector2Array] = []
var _crossings: Array[PackedVector2Array] = []


func _init() -> void:
	for id in COURSES.size():
		var path: Array = COURSES[id]
		var samples := PackedVector2Array()
		var decks := PackedVector2Array()
		samples.resize(2 * OFFSET + 1)
		decks.resize(samples.size())
		var segment := 0
		for i in samples.size():
			var x := float(i - OFFSET)
			while segment < path.size()-2 and x > path[segment+1].x:
				segment += 1
			var a: Vector2 = path[segment]
			var b: Vector2 = path[segment+1]
			var z := lerpf(a.y,b.y,smoothstep(a.x,b.x,x))
			var wiggle := 12.*sin(.048*x + id) + 4.*cos(.103*x)
			z += wiggle * smoothstep(0.,55.,minf(x-a.x,b.x-x))
			var width := [9.,6.,4.5][id] as float
			width += 1.6*sin(.023*x+id) + .75*cos(.077*x)
			var taper := minf(x-path[0].x,path.back().x-x)
			if id != 0:
				width = width * smoothstep(0.,200.,taper) + minf(taper,0.)
			samples[i] = Vector2(z,width)
			decks[i] = Vector2(9999,9999)
		for x: float in CROSSINGS[id]:
			var k := roundi(x)+OFFSET
			var bridge := Vector2(x,samples[k].x)
			bridges.append(bridge)
			for j in range(k-80,k+81):
				decks[j] = bridge
				var weight := 1.-smoothstep(8.,65.,absf(j-k))
				samples[j] = samples[j].lerp(Vector2(bridge.y,7.),weight)
		_channels.append(samples)
		_crossings.append(decks)


func _channel(z: float) -> int:
	return 1 if z < -235. else (2 if z > 535. else 0)


func bank(p: Vector2) -> float:
	var line := _channels[_channel(p.y)]
	var x := clampf(p.x + OFFSET,0.,2.*OFFSET-1.)
	var k := int(x)
	var sample := line[k].lerp(line[k+1],x-k)
	return minf(100.,absf(p.y-sample.x)-sample.y)


func bridge_offset(p: Vector2) -> Vector2:
	var line := _crossings[_channel(p.y)]
	return (p-line[clampi(roundi(p.x)+OFFSET,0,2*OFFSET)]).abs()
