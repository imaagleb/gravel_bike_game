shader_type spatial;
varying vec3 local_p;
void vertex(){local_p=VERTEX;}
float hash(vec3 p){return fract(sin(dot(p,vec3(127.1,311.7,74.7)))*43758.5453);}
float noise3(vec3 p){vec3 i=floor(p),f=fract(p);f=f*f*(3.0-2.0*f);return mix(mix(mix(hash(i),hash(i+vec3(1,0,0)),f.x),mix(hash(i+vec3(0,1,0)),hash(i+vec3(1,1,0)),f.x),f.y),mix(mix(hash(i+vec3(0,0,1)),hash(i+vec3(1,0,1)),f.x),mix(hash(i+vec3(0,1,1)),hash(i+vec3(1,1,1)),f.x),f.y),f.z);}
void fragment(){float grain=noise3(local_p*vec3(9.,65.,9.));float scar=noise3(local_p*vec3(5.,29.,5.)+grain*.7);float mask=smoothstep(.68,.78,scar);ALBEDO=mix(mix(vec3(.48,.47,.42),vec3(.78,.76,.69),grain),vec3(.055,.045,.035),mask);ROUGHNESS=.91;}
