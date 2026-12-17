// Segmented blade gradient inspired by Toon Grass, Francisco Cidade (CC0).
shader_type spatial;
render_mode cull_disabled, specular_disabled;
global uniform vec3 weather_wind;
uniform vec4 root_color : source_color = vec4(.13,.32,.055,1.);
uniform vec4 tip_color : source_color = vec4(.40,.72,.13,1.);
varying float patch;
void vertex(){
	vec3 origin = MODEL_MATRIX[3].xyz;
	float h = UV.y;
	// Tufts only rotate around Y and have identical X/Z scale.
	vec3 dir = normalize(transpose(mat3(MODEL_MATRIX))*vec3(weather_wind.x,0.,weather_wind.z));
	float gust = sin(dot(origin.xz,weather_wind.xz)*.32-TIME*1.8);
	VERTEX += dir * (.035+.025*gust) * h*h*weather_wind.y;
	patch = .5+.5*sin(origin.x*.23+sin(origin.z*.31));
}
void fragment(){
	float h = pow(UV.y,1.2);
	vec3 color = mix(root_color.rgb,tip_color.rgb,h);
	ALBEDO = color * mix(.8,1.12,patch)*UV.x;
	BACKLIGHT = ALBEDO * .35;
	ROUGHNESS = 1.;
}
