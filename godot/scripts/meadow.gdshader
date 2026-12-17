shader_type spatial;
render_mode diffuse_lambert, specular_disabled;

uniform vec3 meadow : source_color = vec3(.32, .63, .34);
uniform vec3 lime : source_color = vec3(.73, .81, .34);
uniform vec3 gravel : source_color = vec3(.86, .65, .43);
uniform vec3 shore : source_color = vec3(.93, .79, .56);
uniform float road_edge;
varying vec3 world;
varying float sand;
varying float alpine;
varying float farmland;
varying float dirt;
varying float steepness;

void vertex() {
	sand = CUSTOM0.x;
	alpine = CUSTOM0.y;
	farmland = CUSTOM0.z;
	dirt = CUSTOM0.w;
	steepness = 1. - NORMAL.y;
	world = (MODEL_MATRIX * vec4(VERTEX, 1.)).xyz;
}

float hash(vec2 p) {
	vec3 v = fract(p.xyx * vec3(.1031, .1030, .0973));
	v += dot(v, v.yzx + 33.33);
	return fract((v.x + v.y) * v.z);
}

void fragment() {
	float path = UV.x;
	vec3 field = mix(meadow, lime, smoothstep(.08, .95, UV.y));
	field = mix(field, shore, 1. - smoothstep(-9., -4., world.y));
	field = mix(field, mix(shore, meadow, smoothstep(12., 30., UV2.x)), 1. - smoothstep(65., 165., UV2.x));
	field = mix(shore, field, smoothstep(0., 2.8, UV2.y));
	vec2 cell = world.xz * vec2(5., 7.);
	float seed = hash(floor(cell));
	vec2 center = .21 + .58 * vec2(hash(floor(cell) + 32.), hash(floor(cell) + 77.));
	vec2 q = abs(fract(cell) - center);
	float stone = 1. - smoothstep(.075, .16, q.x + q.y * .83);
	float fade = 1. - smoothstep(7., 24., length(VERTEX));
	if (farmland > 0.) {
		float plot = 1. - step(0.,sin(world.x*.031+world.z*.013+sin(world.z*.026)) + .59*cos(world.z*.046-world.x*.012));
		float rows = cos(world.x*6.28318)*.14*fade;
		vec3 crops = mix(vec3(.92,.56,.11),vec3(.34,.55,.09),plot)*(1.-rows);
		crops = mix(vec3(.56,.39,.2),crops,smoothstep(24.,28.,distance(world.xz,vec2(45.,465.))));
		field = mix(field,crops,farmland*smoothstep(2.,6.,UV2.y));
	}
	if (sand > 0.) {
		float ridge = world.x * 2.6 + world.z * 1.1 + 1.6 * sin(world.z * .43);
		float ripple = sin(ridge) * (1.-smoothstep(8.,30.,length(VERTEX)));
		vec3 dune = mix(vec3(.78,.45,.18), vec3(1.,.79,.44), smoothstep(.1,.87,UV.y));
		field = mix(field, dune * (1. + .045*ripple + .05*(seed-.5)*fade), sand);
	}
	if (alpine > 0.) {
		float band = sin(world.y * 1.8 + world.x * .31 + world.z * .16);
		float altitude = world.y + (UV.y-.5)*12. + band;
		float cliff = max(smoothstep(.08,.38,steepness),smoothstep(34.,64.,altitude));
		vec3 pasture = mix(vec3(.18,.42,.18),vec3(.6,.79,.25),UV.y);
		vec3 rock = mix(vec3(.23,.25,.29),vec3(.56,.53,.49),UV.y+.12*band);
		vec3 slope = mix(pasture,rock,cliff);
		float snow = smoothstep(75.,94.,altitude-27.*steepness);
		field = mix(field,mix(slope,vec3(.94,.97,1.),snow),alpine*smoothstep(36.,94.,UV2.x)*smoothstep(1.,6.,UV2.y));
	}
	float tracks = smoothstep(.019,.046,path) * (1.-smoothstep(.068,.095,path));
	vec3 trail = mix(gravel,vec3(.62,.38,.22),sand) * (.88 + .19 * tracks + .14 * UV.y);
	trail = mix(trail, vec3(.56,.245,.095) * (.84 + .18 * tracks + .16 * UV.y), dirt);
	trail *= 1. + stone * fade * (seed - .54) * .62;
	// Staggered sandstone paving in Hanasato's two streets.
	vec2 town = world.xz - vec2(0.,38.);
	float street = min(max(abs(town.x)-3.4, abs(town.y)-25.), max(abs(town.y)-3.4, abs(town.x-5.)-16.));
	if (street < 2.) {
		vec2 tile = world.xz * vec2(1.15, 2.45);
		tile.x += .5 * mod(floor(tile.y), 2.);
		vec2 seam = min(fract(tile), 1.-fract(tile)) * vec2(1.,.47);
		float edge_light = smoothstep(.004,.024,min(seam.x,seam.y));
		vec3 paving = mix(vec3(.47,.39,.33), vec3(.79,.70,.58), .28 + .54*hash(floor(tile)));
		paving *= .79 + .21 * edge_light;
		trail = mix(paving, trail, smoothstep(-.4,2.,street));
	}
	float edge = path + .011 * (hash(floor(world.xz * 3.)) - .5);
	ALBEDO = mix(trail * vec3(.87,.81,.82), field * vec3(.77,.78,.88), max(smoothstep(.117,.143,edge), 1.-smoothstep(8.,11.,UV2.x)));
	vec2 axes = abs(COLOR.rg - vec2(.5)) * 20.;
	float vertical = max(axes.x, COLOR.b * 10.);
	float horizontal = max(axes.y, COLOR.a * 10.);
	float road = min(vertical,horizontal);
	float lateral = vertical < horizontal ? axes.x : axes.y;
	float aa = clamp(fwidth(lateral), .025, .24);
	if (road < road_edge + .65) {
		float dash = step(3., mod(vertical < horizontal ? world.z : world.x, 8.));
		float stripe = min(abs(lateral - road_edge + .32), lateral + 1. - dash);
		float paint = (1. - smoothstep(.075-aa,.075+aa,stripe)) * smoothstep(4.,7.,max(vertical,horizontal));
		vec3 asphalt = vec3(.205,.225,.245) * (.93 + .12 * UV.y + .09 * (seed-.5) * fade);
		asphalt = mix(asphalt,vec3(.91,.89,.76),paint);
		ALBEDO = mix(asphalt,ALBEDO,smoothstep(road_edge-.07,road_edge+.07,road));
	}
	ROUGHNESS = 1.;
}
