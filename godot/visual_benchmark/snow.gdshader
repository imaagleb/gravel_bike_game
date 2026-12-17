shader_type spatial;
render_mode cull_disabled;
void fragment(){
 vec2 p=UV*18.0;
 float n=fract(sin(dot(floor(p),vec2(12.9898,78.233)))*43758.5453);
 ALBEDO=mix(vec3(.64,.76,.84),vec3(.94,.97,1.),n);
 ROUGHNESS=.92;
}
