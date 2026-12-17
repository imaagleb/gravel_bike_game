shader_type spatial;
render_mode cull_disabled;
global uniform vec3 weather_wind;
varying vec2 world;
uniform vec3 deep : source_color = vec3(.035,.25,.43);
uniform vec3 shallows : source_color = vec3(.16,.67,.66);
void vertex() { world = (MODEL_MATRIX*vec4(VERTEX,1.)).xz; }
void fragment() {
	vec2 dir = normalize(weather_wind.xz);
	float t = TIME*(.45+.45*weather_wind.y);
	float wave = sin(dot(world,dir)*.65-t);
	float cross_wave = sin(dot(world,vec2(-dir.y,dir.x))*1.7+t*.7);
	float d = max(0.,UV.y);
	vec3 water = mix(shallows,deep,smoothstep(0.,38.,d));
	float crest = abs(fract(d*.24-t*.12+wave*.09)-.5);
	float foam = (1.-smoothstep(.025,.10,crest))*(1.-smoothstep(1.,10.,d))*smoothstep(-.5,.6,cross_wave);
	float edge = 1.-smoothstep(.15,.65,abs(d-.35-wave*.15));
	ALBEDO = mix(water,vec3(.87,.96,.93),clamp(foam*.48+edge*.65,0.,1.));
	ROUGHNESS = mix(.13,.29,clamp(weather_wind.y*.5,0.,1.));
	SPECULAR = .5;
	NORMAL = normalize(NORMAL+vec3(wave,0.,cross_wave)*.035*weather_wind.y);
}
