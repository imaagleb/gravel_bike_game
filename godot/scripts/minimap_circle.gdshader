shader_type canvas_item;
uniform float diameter = 224.;
varying vec2 local_position;
varying vec4 tint;
void vertex(){
 local_position = VERTEX;
 tint = COLOR;
}
void fragment(){
 float r = length(local_position-vec2(diameter*.5))/(diameter*.5);
 float fade = 1.-smoothstep(.72,1.,r);
 float blur = smoothstep(.60,.96,r)*1.6;
 vec4 sample_color = texture(TEXTURE,UV);
 // Map tiles are small textures; leave solid vector primitives crisp.
 if (blur > .01 && TEXTURE_PIXEL_SIZE.x < .5 && TEXTURE_PIXEL_SIZE.y < .5){
  vec2 step_uv = TEXTURE_PIXEL_SIZE*blur;
  vec2 lo = TEXTURE_PIXEL_SIZE*.5;
  vec2 hi = vec2(1.)-lo;
  sample_color = sample_color*.40
   + texture(TEXTURE,clamp(UV+vec2(step_uv.x,0.),lo,hi))*.15
   + texture(TEXTURE,clamp(UV-vec2(step_uv.x,0.),lo,hi))*.15
   + texture(TEXTURE,clamp(UV+vec2(0.,step_uv.y),lo,hi))*.15
   + texture(TEXTURE,clamp(UV-vec2(0.,step_uv.y),lo,hi))*.15;
 }
 COLOR = tint*sample_color;
 COLOR.a *= fade;
}
