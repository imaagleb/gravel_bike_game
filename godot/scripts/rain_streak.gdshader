shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never;
global uniform vec3 weather_wind;
void vertex(){
 vec3 center = MODEL_MATRIX[3].xyz;
 vec3 axis = normalize(vec3(-weather_wind.x*weather_wind.y*.24,1.,-weather_wind.z*weather_wind.y*.24));
 vec3 eye = normalize(INV_VIEW_MATRIX[3].xyz-center);
 vec3 right = normalize(cross(axis,eye)+vec3(.00001,0.,0.));
 vec3 point = center + right*VERTEX.x + axis*VERTEX.y;
 VERTEX = (inverse(MODEL_MATRIX)*vec4(point,1.)).xyz;
}
void fragment(){
 float core = 1.-smoothstep(.05,.5,abs(UV.x-.5));
 float taper = smoothstep(0.,.22,UV.y)*(1.-smoothstep(.58,1.,UV.y));
 float dist = length(VERTEX);
 ALBEDO = vec3(.55,.68,.78);
 ALPHA = core*taper*.36*smoothstep(.7,2.5,dist)*(1.-smoothstep(14.,25.,dist));
}
