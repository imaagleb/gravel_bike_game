shader_type spatial;
render_mode cull_disabled, specular_disabled;
global uniform vec3 weather_wind;
void vertex(){
	vec3 origin = MODEL_MATRIX[3].xyz;
	float h = clamp(VERTEX.y/.24,0.,1.);
	vec3 dir = normalize(inverse(mat3(MODEL_MATRIX))*vec3(weather_wind.x,0.,weather_wind.z));
	VERTEX += dir * sin(TIME*1.7+dot(origin.xz,vec2(.8,.6))) * h*h*.045*weather_wind.y;
}
void fragment(){
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 1.;
}
