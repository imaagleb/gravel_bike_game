shader_type spatial;
render_mode diffuse_lambert;
global uniform float weather_wet;
global uniform vec3 weather_wind;

uniform vec3 meadow : source_color = vec3(.43, .56, .23);
uniform vec3 lime : source_color = vec3(.64, .72, .31);
uniform vec3 gravel : source_color = vec3(.58, .54, .47);
uniform vec3 shore : source_color = vec3(.93, .79, .56);
uniform float road_edge;
uniform sampler2D paving_color : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D paving_normal : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D paving_rough : repeat_enable, filter_linear_mipmap_anisotropic;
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

float noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f*f*(3.-2.*f);
	return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+vec2(1,1)),f.x),f.y);
}

float ground_height(vec2 p, float road_mask) {
	float fine = noise2(p*36.);
	float grit = noise2(p*12.);
	return mix(fine*.35+grit*.65, fine*.65+grit*.35,road_mask);
}

void fragment() {
	float path = UV.x;
	float pilot = 1.-smoothstep(175.,205.,distance(world.xz,vec2(820.,265.)));
	vec3 field = mix(meadow, lime, smoothstep(.08, .95, UV.y));
	field = mix(field, shore, 1. - smoothstep(-9., -4., world.y));
	field = mix(field, mix(shore, meadow, smoothstep(12., 30., UV2.x)), 1. - smoothstep(65., 165., UV2.x));
	float bank_patch = noise2(world.xz*.85);
	// The bank perturbation is bounded by 1.1 m.
	if (UV2.y < 3.9) {
		float bank_edge = UV2.y + (bank_patch-.5)*2.2;
		vec3 sediment = mix(vec3(.19,.15,.09),vec3(.53,.44,.27),noise2(world.xz*3.4));
		float pebble = smoothstep(.58,.79,noise2(world.xz*17.));
		sediment = mix(sediment,vec3(.36,.37,.31),pebble*.75);
		field = mix(sediment, field, smoothstep(-.1, 2.8, bank_edge));
	}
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
	// Path-relative worn tracks follow the existing curved road network.
	float tracks = 0.;
	if (path < .1) {
		float wear = noise2(world.xz*.19);
		float car_presence = smoothstep(.64,.79,noise2(world.xz*.025));
		float car = (1.-smoothstep(.006,.013,abs(path-.042))) * car_presence;
		float bike_center = .014 + .009*noise2(world.xz*.12);
		float bike = (1.-smoothstep(.0018,.0055,abs(path-bike_center))) * smoothstep(.22,.58,wear);
		float bike_outer = (1.-smoothstep(.0015,.0045,abs(path-.085-.008*noise2(world.xz*.08)))) * smoothstep(.48,.75,wear);
		float tread = .65+.35*noise2(world.xz*13.);
		tracks = car*.16*tread + (bike+bike_outer)*.095;
	}
	vec3 trail = mix(gravel,vec3(.87,.64,.34),sand) * (.93 + .14 * UV.y - tracks);
	trail = mix(trail, vec3(.56,.245,.095) * (.90 - tracks + .16 * UV.y), dirt);
	trail *= 1. + stone * fade * (seed - .54) * .62 * (1.-sand*.85);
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
	float patch = noise2(world.xz*.38)*.6+noise2(world.xz*1.7)*.4;
	float micro = noise2(world.xz*19.);
	field = mix(field,field*mix(vec3(.64,.75,.59),vec3(1.16,1.09,.83),patch)*(.88+.24*micro),pilot);
	float meadow_mask = pilot * smoothstep(1.2,3.,UV2.y)*smoothstep(20.,35.,UV2.x)*(1.-sand)*(1.-farmland);
	field = mix(field, mix(vec3(.075,.145,.028),vec3(.24,.34,.075),patch)*(.82+.26*micro),meadow_mask*.8);
	trail = mix(trail,trail*(.76+.30*patch+.20*micro)*(1.-stone*fade*.23),pilot);
	float edge = path + .011 * (hash(floor(world.xz * 3.)) - .5) + pilot*.045*(noise2(world.xz*1.8)-.5);
	// Sandy pine litter along the outer shore and shaded alpine understory.
	float forest = (1.-sand)*(1.-farmland)*smoothstep(3.,10.,UV2.y);
	float pine_shore = (1.-smoothstep(85.,255.,UV2.x))*smoothstep(20.,42.,UV2.x);
	field = mix(field,vec3(.58,.46,.26)*(.82+.22*bank_patch),pine_shore*forest*(1.-alpine)*.64);
	field *= mix(vec3(1.),vec3(.54,.65,.59),forest*alpine*(1.-smoothstep(43.,75.,world.y)));
	ALBEDO = mix(trail * vec3(.87,.81,.82), field * vec3(.90,.91,.80), max(smoothstep(.117,.143,edge), 1.-smoothstep(8.,11.,UV2.x)));
	vec2 axes = abs(COLOR.rg - vec2(.5)) * 20.;
	float vertical = max(axes.x, COLOR.b * 10.);
	float horizontal = max(axes.y, COLOR.a * 10.);
	float road = min(vertical,horizontal);
	float lateral = vertical < horizontal ? axes.x : axes.y;
	float aa = clamp(fwidth(lateral), .025, .24);
	float paved = 0.;
	float pavement_rough = 1.;
	vec3 grain = vec3(0.);
	vec2 uv = world.xz / 3.2;
	vec2 dx = dFdx(uv);
	vec2 dy = dFdy(uv);
	if (road < road_edge + .65) {
		vec3 aggregate = textureGrad(paving_color,uv,dx,dy).rgb;
		vec2 relief = textureGrad(paving_normal,uv,dx,dy).xy * 2. - 1.;
		grain = mat3(VIEW_MATRIX) * vec3(relief.x,0.,-relief.y);
		float rough = textureGrad(paving_rough,uv,dx,dy).r;
		float wear = 1.-smoothstep(.08,.38,abs(abs(lateral-road_edge*.5)-.72));
		float fringe = road - road_edge + .19*(bank_patch-.5) + .08*(rough-.5);
		paved = 1.-smoothstep(-.06,.08,fringe);
		float dust = smoothstep(road_edge-.38,road_edge+.36,fringe+road_edge);
		float dash = step(3., mod(vertical < horizontal ? world.z : world.x, 8.));
		float stripe = min(abs(lateral - road_edge + .32), lateral + 1. - dash);
		float paint = (1. - smoothstep(.075-aa,.075+aa,stripe)) * smoothstep(4.,7.,max(vertical,horizontal));
		paint *= clamp(.82 + .25*(rough-.5) + .13*(bank_patch-.5),.5,.98);
		vec3 asphalt = aggregate * vec3(1.12,1.16,1.21) * (.93 + .16*patch - .13*wear);
		asphalt = mix(asphalt,vec3(.75,.74,.66),paint);
		asphalt = mix(asphalt,trail,.42*dust);
		ALBEDO = mix(ALBEDO,asphalt,paved);
		pavement_rough = clamp(.28+.62*rough-.1*wear+.08*dust,.34,.96);
	}
	float road_mask = max(paved,1.-smoothstep(.10,.15,edge));
	float bump = ground_height(world.xz,road_mask);
	vec3 dpdx = dFdx(VERTEX);
	vec3 dpdy = dFdy(VERTEX);
	vec3 r1 = cross(dpdy,NORMAL);
	vec3 r2 = cross(NORMAL,dpdx);
	float det = dot(dpdx,r1);
	vec3 grad = sign(det)*(dFdx(bump)*r1+dFdy(bump)*r2);
	NORMAL = normalize(NORMAL*max(abs(det),.000001)-grad*.018*pilot*fade*(1.-paved));
	NORMAL = normalize(NORMAL + grain*.52*paved);
	float bank_distance = min(UV2.x,UV2.y);
	float wet_bank = 0.;
	if (bank_distance < 4.5) {
		// Approximate run-up and slow drainage, without a persistent wetness buffer.
		float shore_wind = clamp(weather_wind.y,0.,2.);
		float shore_group = noise2(world.xz*.12+vec2(TIME*.035,-TIME*.018));
		float run_phase = TIME*(.72+shore_wind*.55)+noise2(world.xz*.48)*3.2+sin(TIME*.24+shore_group*6.)*.8;
		float runup = pow(.5+.5*cos(run_phase-.9),2.);
		float reach = .22+runup*(.25+.28*shore_wind)*mix(.4,1.,shore_group);
		wet_bank = max((1.-smoothstep(.05,.45,bank_distance)),(1.-smoothstep(reach,reach+.38,bank_distance+(bank_patch-.5)*.35))*.85);
		wet_bank *= 1.-smoothstep(2.,4.,bank_distance);
		float bank_detail = (1.-smoothstep(1.5,4.5,abs(bank_distance)))*fade;
		float gravel_detail = noise2(world.xz*26.);
		ALBEDO *= 1.+(gravel_detail-.5)*.32*bank_detail;
		ALBEDO *= mix(vec3(1.),vec3(.65,.69,.67),wet_bank*.85);
	}
	float wetness = weather_wet * mix(.55,1.,road_mask);
	ALBEDO *= mix(vec3(1.),vec3(.62,.67,.70),wetness);
	float damp_patch = smoothstep(.48,.75,patch)*wetness*road_mask;
	ROUGHNESS = mix(mix(mix(1.,.28,wet_bank),pavement_rough,paved),mix(.42,.27,paved),wetness);
	ROUGHNESS = mix(ROUGHNESS,.22,damp_patch);
	SPECULAR = max(.23*paved,max(.35*wetness,.48*wet_bank));
}
