shader_type spatial;
render_mode cull_disabled, specular_disabled;

uniform vec3 deep : source_color = vec3(.035, .52, .66);
uniform vec3 shallow : source_color = vec3(.23, .79, .76);
uniform float radius = 34.;
varying vec2 lake;

void vertex() {
	lake = VERTEX.xz;
}

void fragment() {
	float shore = smoothstep(.54, .96, length(lake) / radius);
	vec2 p = vec2(lake.y * .61, lake.x * 2.8);
	p.y += .26 * sin(p.x + TIME * .9);
	float row = floor(p.y);
	p.x += sin(row * 71.3) * 9. + TIME * .13;
	float seed = fract(sin(dot(floor(p), vec2(27.1, 51.7))) * 4261.);
	vec2 d = abs(fract(p) - .5);
	float streak = 1. - smoothstep(.17, .24, d.x + 2. * d.y);
	float glint = streak * step(.84, seed) * (.5 + .4 * sin(TIME * 1.6 + row));
	ALBEDO = mix(mix(deep, shallow, shore), vec3(.81, 1., 1.), glint);
	ROUGHNESS = 1.;
}
