shader_type spatial;
render_mode cull_disabled;
float hash(vec2 p){return fract(sin(dot(p,vec2(127.1,311.7)))*43758.5453);}
void fragment(){
 vec2 p=UV*19.0;
 vec2 cell=floor(p);
 vec2 f=fract(p)-vec2(hash(cell),hash(cell+17.0))*0.5-0.25;
 float pebble=1.0-smoothstep(0.13,0.32,length(f));
 float variation=hash(floor(UV*1.4));
 vec3 dirt=mix(vec3(0.40,0.24,0.13),vec3(0.62,0.43,0.27),variation);
 ALBEDO=mix(dirt,vec3(0.63,0.60,0.54),pebble*hash(cell+4.0));
 ROUGHNESS=0.96;
 NORMAL_MAP=vec3(0.5 + (hash(cell+2.0)-0.5)*pebble*0.35, 0.5 + (hash(cell+9.0)-0.5)*pebble*0.35, 1.0);
 NORMAL_MAP_DEPTH=0.45;
}
