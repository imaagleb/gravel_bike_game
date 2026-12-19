shader_type spatial;
render_mode cull_disabled;
uniform bool road = false;
varying vec3 wp;
void vertex(){wp=(MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;}
float h(vec2 p){return fract(sin(dot(p,vec2(127.1,311.7)))*43758.5453);}
float n(vec2 p){vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);return mix(mix(h(i),h(i+vec2(1,0)),f.x),mix(h(i+vec2(0,1)),h(i+vec2(1,1)),f.x),f.y);}
void fragment(){
 vec2 p=wp.xz;
 float broad=n(p*.12)*.65+n(p*.65)*.35;
 float fine=n(p*24.);
 vec3 meadow=mix(vec3(.055,.16,.022),vec3(.19,.32,.045),broad)*(.82+.36*fine);
 vec3 gravel=mix(vec3(.22,.15,.09),vec3(.46,.35,.23),broad)*(.8+.4*fine);
 float grit=smoothstep(.65,.85,n(p*38.));
 ALBEDO=road?mix(gravel,vec3(.42,.40,.34),grit*.6):meadow;
 ROUGHNESS=.94;
}
