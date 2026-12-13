shader_type spatial;
render_mode diffuse_lambert, specular_disabled;

uniform vec3 meadow : source_color = vec3(.32, .63, .34);
uniform vec3 lime : source_color = vec3(.73, .81, .34);
uniform vec3 gravel : source_color = vec3(.86, .65, .43);
uniform vec3 shore : source_color = vec3(.93, .79, .56);
varying vec3 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.)).xyz;
}

float hash(vec2 p) {
	vec3 v = fract(p.xyx * vec3(.1031, .1030, .0973));
	v += dot(v, v.yzx + 33.33);
	return fract((v.x + v.y) * v.z);
}

void fragment() {
	float path = abs(UV.x);
	vec3 field = mix(meadow, lime, smoothstep(.08, .95, UV.y));
	field = mix(field, shore, 1. - smoothstep(-9., -4., world.y));
	vec2 cell = world.xz * vec2(5., 7.);
	float seed = hash(floor(cell));
	vec2 center = .21 + .58 * vec2(hash(floor(cell) + 32.), hash(floor(cell) + 77.));
	vec2 q = abs(fract(cell) - center);
	float stone = 1. - smoothstep(.075, .16, q.x + q.y * .83);
	float fade = 1. - smoothstep(7., 24., length(VERTEX));
	float tracks = smoothstep(.019,.046,path) * (1.-smoothstep(.068,.095,path));
	vec3 trail = gravel * (.88 + .19 * tracks + .14 * UV.y);
	trail *= 1. + stone * fade * (seed - .54) * .62;
	float edge = path + .011 * (hash(floor(world.xz * 3.)) - .5);
	ALBEDO = mix(trail * vec3(.87,.81,.82), field * vec3(.77,.78,.88), smoothstep(.117,.143,edge));
	ROUGHNESS = 1.;
}
