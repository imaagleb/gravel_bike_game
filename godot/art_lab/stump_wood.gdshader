shader_type spatial;
render_mode cull_disabled;
uniform float radius = 0.3;
uniform bool broken = false;
varying vec3 p;
void vertex(){p=VERTEX;}
void fragment(){
 vec2 q=p.xz+vec2(.018,-.012);
 float r=length(q);
 float a=atan(q.y,q.x);
 float wave=r*185.0+sin(a*5.0+r*22.0)*.65+sin(a*9.0)*.25;
 float rings=smoothstep(.72,.96,sin(wave));
 float grain=sin(q.x*430.0+sin(q.y*73.0)*2.0)*.035;
 vec3 wood=mix(vec3(.58,.39,.19),vec3(.32,.19,.085),rings*.75);
 wood+=grain;
 float rim=smoothstep(radius*.88,radius*1.04,r);
 wood=mix(wood,vec3(.19,.13,.075),rim*.8);
 if(broken){wood*=.72+.18*sin(q.x*94.0+q.y*13.0);}
 ALBEDO=wood;
 ROUGHNESS=.94;
}
