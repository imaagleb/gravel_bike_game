shader_type spatial;
global uniform float weather_wet;
uniform vec4 wood_color : source_color = vec4(.65,.42,.24,1.);
uniform int grain_axis = 0;
varying vec3 local_pos;
void vertex(){local_pos=VERTEX;}
float hash3(vec3 p){return fract(sin(dot(p,vec3(127.1,311.7,74.7)))*43758.5453);}
float noise3(vec3 p){vec3 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);return mix(mix(mix(hash3(i),hash3(i+vec3(1,0,0)),f.x),mix(hash3(i+vec3(0,1,0)),hash3(i+vec3(1,1,0)),f.x),f.y),mix(mix(hash3(i+vec3(0,0,1)),hash3(i+vec3(1,0,1)),f.x),mix(hash3(i+vec3(0,1,1)),hash3(i+vec3(1,1,1)),f.x),f.y),f.z);}
void fragment(){
 vec3 p=local_pos;
 if(grain_axis==1){p=p.yxz;}else if(grain_axis==2){p=p.zyx;}
 float warp=noise3(p*vec3(1.4,8.,8.));
 float grain=noise3(p*vec3(3.,95.,95.)+warp*2.);
 float rings=sin((p.z+p.y*.6)*85.+warp*7.);
 float detail=grain*.65+rings*.18;
 float fade=1.-smoothstep(12.,45.,length(VERTEX));
 float wet=clamp(weather_wet,0.,1.);
 ALBEDO=wood_color.rgb*(.72+.38*warp+.22*detail*fade)*mix(1.,.63,wet);
 ROUGHNESS=mix(.78,.32,wet);
 SPECULAR=mix(.25,.48,wet);
 vec3 dx=dFdx(VERTEX),dy=dFdy(VERTEX);
 vec3 r1=cross(dy,NORMAL),r2=cross(NORMAL,dx);
 float det=dot(dx,r1);
 NORMAL=normalize(NORMAL*max(abs(det),.000001)-sign(det)*(dFdx(detail)*r1+dFdy(detail)*r2)*.0015*fade);
}
