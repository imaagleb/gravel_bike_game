shader_type spatial;
render_mode unshaded, cull_disabled;
varying vec2 world;
uniform vec3 deep : source_color = vec3(.045,.34,.57);
uniform vec3 shallows : source_color = vec3(.15,.83,.78);

void vertex() {
	world = VERTEX.xz;
}

void fragment() {
	float wave = sin(dot(world,vec2(.65,.39)) + TIME);
	float d = UV.y + wave * .21 + .25 * sin(TIME * 1.3);
	vec3 water = mix(shallows,deep,smoothstep(0.,38.,d));
	float foam = 1. - smoothstep(.45, .68, d);
	float line = 1. - smoothstep(.08,.2,abs(fract(d*.24 + TIME*.18) - .5));
	foam += line * (1.-smoothstep(1.,11.,d)) * .42;
	float glint = sin(world.x*.82 + TIME) + sin(world.y*3.1 + wave + TIME*.6);
	ALBEDO = mix(water, vec3(.88,1.,.98), clamp(foam + smoothstep(1.86,2.,glint)*.46,0.,1.));
}
