shader_type spatial;
render_mode cull_disabled;
varying vec3 wp;
float wave(vec2 p,float t){
 return sin(dot(p,vec2(.31,.17))+t*.9)*.13+sin(dot(p,vec2(-.19,.43))-t*1.3)*.07;
}
void vertex(){
 wp=(MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;
 VERTEX.y+=wave(wp.xz,TIME);
}
void fragment(){
 vec2 p=wp.xz;
 float z=p.y;
 float center=12.0*sin(z*.025)+5.0*sin(z*.051);
 float base=9.0+1.6*sin(z*.024);
 float d=p.x-center;
 float bed=base-13.0*smoothstep(5.0,40.0,d)+9.0*smoothstep(5.0,65.0,-d)+sin(z*.13)*sin(p.x*.17)*smoothstep(4.0,12.0,abs(d));
 float depth=max(0.0,-bed)+max(0.0,d-40.0)*.12;
 float shallow=1.0-smoothstep(.2,8.0,depth);
 float ripple=sin(dot(p,vec2(2.1,1.4))+TIME*1.7)*.5+sin(dot(p,vec2(-1.3,2.7))-TIME*1.2)*.5;
 float dx=.075*cos(dot(p,vec2(2.1,1.4))+TIME*1.7)-.05*cos(dot(p,vec2(-1.3,2.7))-TIME*1.2);
 float dz=.05*cos(dot(p,vec2(2.1,1.4))+TIME*1.7)+.09*cos(dot(p,vec2(-1.3,2.7))-TIME*1.2);
 NORMAL=normalize((VIEW_MATRIX*vec4(normalize(vec3(-dx,1.0,-dz)),0.0)).xyz);
 float fresnel=pow(1.0-clamp(dot(NORMAL,VIEW),0.0,1.0),4.0);
 vec3 col=mix(vec3(.012,.10,.24),vec3(.035,.49,.43),shallow);
 col=mix(col,vec3(.24,.43,.58),fresnel*.65);
 float foam=(1.0-smoothstep(.08,.65,abs(bed-wave(p,TIME))))*smoothstep(-.45,.35,ripple);
 ALBEDO=mix(col,vec3(.82,.94,.96),foam*.85);
 ROUGHNESS=mix(.13,.25,shallow)+foam*.4;
 SPECULAR=.65;
}
