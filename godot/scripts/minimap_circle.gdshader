shader_type canvas_item;
uniform float diameter = 224.;
varying vec2 local_position;
void vertex(){ local_position = VERTEX; }
void fragment(){
 float d = length(local_position-vec2(diameter*.5));
 COLOR.a *= 1.-smoothstep(diameter*.5-1.,diameter*.5,d);
}
