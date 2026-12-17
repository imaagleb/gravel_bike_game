shader_type spatial;
render_mode cull_disabled;
global uniform vec3 weather_wind;
uniform vec3 deep : source_color = vec3(.035,.28,.43);
uniform vec3 shallow : source_color = vec3(.24,.72,.64);
varying vec2 world;
void vertex() { world = (MODEL_MATRIX * vec4(VERTEX,1.)).xz; }
void fragment() {
	float depth = max(0.,-UV.y);
	vec2 dir = normalize(weather_wind.xz);
	float t = TIME * (.45 + weather_wind.y*.5);
	float a = dot(world,dir)*2.1-t;
	float b = dot(world,vec2(-dir.y,dir.x))*3.7+t*.7;
	float ripple = sin(a)+.35*sin(b);
	float shallow_mask = 1.-smoothstep(.1,7.,depth);
	float sand = (sin(world.x*4.+sin(world.y*3.))*sin(world.y*4.1))*.035;
	vec3 water = mix(deep,shallow,shallow_mask);
	water += sand*shallow_mask;
	float foam = (1.-smoothstep(.06,.22,abs(depth-.22-.10*sin(a)))) * smoothstep(.15,.85,sin(b)*.5+.5);
	ALBEDO = mix(water,vec3(.83,.94,.88),foam*.48);
	ROUGHNESS = mix(.13,.29,clamp(weather_wind.y*.5,0.,1.));
	SPECULAR = .5;
	NORMAL = normalize(NORMAL + vec3(cos(a),0.,cos(b))*.035*weather_wind.y);
}
