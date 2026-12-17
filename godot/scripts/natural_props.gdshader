shader_type spatial;
uniform vec4 tint : source_color = vec4(.48,.53,.55,1.);
uniform bool wood = false;
varying vec3 local_pos;
varying vec3 local_normal;
void vertex(){
 local_pos = VERTEX;
 local_normal = NORMAL;
}
void fragment(){
 vec3 p = local_pos;
 if (wood){
  float angle = atan(p.z,p.x);
  float grooves = sin(angle*23.+sin(p.y*13.)*.65)*.5+.5;
  float grain = sin(angle*51.+p.y*9.)*.5+.5;
  vec3 bark = mix(vec3(.12,.065,.033),vec3(.30,.19,.10),grooves*.75+grain*.25);
  float rings = sin(length(p.xz)*42.+sin(angle*5.)*.6)*.5+.5;
  vec3 endwood = mix(vec3(.32,.19,.09),vec3(.65,.46,.25),rings*.45+.35);
  ALBEDO = mix(bark,endwood,smoothstep(.55,.9,abs(local_normal.y)));
 } else {
  float grain = sin(p.x*39.+sin(p.z*27.))*sin(p.y*35.+p.z*17.);
  float strata = sin(p.y*15.+p.x*3.+sin(p.z*8.));
  ALBEDO = tint.rgb*(.85+.09*grain+.12*strata);
 }
 ROUGHNESS = .94;
}
