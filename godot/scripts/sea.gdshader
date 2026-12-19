shader_type spatial;
render_mode cull_disabled;
global uniform vec3 weather_wind;
global uniform float weather_wet;
uniform vec3 deep : source_color = vec3(.025,.20,.78);
uniform vec3 shallows : source_color = vec3(.055,.52,.88);
uniform sampler2D scene_color : hint_screen_texture, filter_linear_mipmap;
uniform sampler2D scene_depth : hint_depth_texture, filter_nearest;
varying vec2 world;
void vertex(){ world = (MODEL_MATRIX * vec4(VERTEX,1.)).xz; }
float hash21(vec2 p){ return fract(sin(dot(p,vec2(127.1,311.7)))*43758.5453); }
float noise2(vec2 p){
 vec2 i=floor(p), f=fract(p);
 f=f*f*(3.-2.*f);
 return mix(mix(hash21(i),hash21(i+vec2(1.,0.)),f.x),mix(hash21(i+vec2(0.,1.)),hash21(i+vec2(1.,1.)),f.x),f.y);
}
// Bounded view-space reflection march; sky fallback for off-screen rays.
vec4 trace_reflection(vec3 start, vec3 ray, mat4 projection, mat4 inverse_projection) {
 if (ray.z > -.02) return vec4(0.);
 if (length(start) > 95.) return vec4(0.);
 for (int i=0;i<12;i++){
  float k=(float(i)+1.)*1.65;
  vec3 point=start+ray*(.12*k+.055*k*k);
  vec4 clip=projection*vec4(point,1.);
  if(clip.w<=0.) break;
  vec2 uv=clip.xy/clip.w*.5+.5;
  if(any(lessThan(uv,vec2(.005)))||any(greaterThan(uv,vec2(.995)))) break;
  float raw_depth=texture(scene_depth,uv).r;
  vec4 hit=inverse_projection*vec4(uv*2.-1.,raw_depth,1.);
  float gap=hit.z/hit.w-point.z;
  if(gap>=0. && gap<.22+.08*k){
   float edge=min(min(uv.x,1.-uv.x),min(uv.y,1.-uv.y));
   return vec4(textureLod(scene_color,uv,clamp(weather_wind.y*.65+weather_wet*.7,0.,2.)).rgb,smoothstep(0.,.08,edge)*(1.-smoothstep(16.,20.,k)));
  }
 }
 return vec4(0.);
}
void fragment(){
 float bank = max(0.,UV.y);
 vec2 dir = normalize(weather_wind.xz+vec2(.0001,.0002));
 vec2 side = vec2(-dir.y,dir.x);
 float wind = clamp(weather_wind.y,0.,2.);
 float t = TIME*(.48+.38*wind);
 float gust = noise2(world*.075+dir*t*.035);
 vec2 warp = vec2(noise2(world*.23+vec2(t*.06,0.)),noise2(world*.19+vec2(17.,-t*.04)))-.5;
 vec2 q = world+warp*2.4;
 float a = dot(q,dir)*1.7-t+gust*5.;
 float b = dot(q,normalize(side+dir*.38))*5.3+t*.72;
 float c = dot(q,normalize(dir-side*.85))*11.7-t*1.3;
 float d = dot(q,normalize(side-dir*.25))*17.1+t*1.6;
 float fade = 1.-smoothstep(45.,180.,length(VERTEX));
 vec2 slope = (dir*cos(a)*.021+normalize(side+dir*.38)*cos(b)*.016+normalize(dir-side*.85)*cos(c)*.011*fade+side*cos(d)*.007*fade)*mix(.25,1.3,gust);
 slope *= .35+wind*.65;
 if (weather_wet > 0.) {
   vec2 cell = floor(world*1.8);
   vec2 local = fract(world*1.8)-.5;
   float phase = fract(TIME*1.7+hash21(cell));
   float radius = length(local);
   float ring = sin((radius-phase*.48)*85.)*(1.-smoothstep(.02,.07,abs(radius-phase*.48)))*(1.-phase);
   slope += local*ring*.10*weather_wet;
 }
 vec3 n = normalize((VIEW_MATRIX*vec4(-slope.x,1.,-slope.y,0.)).xyz);
 if (!FRONT_FACING) { n = -n; }
 NORMAL = n;
 float fresnel = .02+.98*pow(1.-clamp(dot(n,VIEW),0.,1.),5.);
 float raw = texture(scene_depth,SCREEN_UV).r;
 vec4 behind = INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,raw,1.);
 float thickness = max(0.,-behind.z/behind.w+VERTEX.z);
 float depth = max(0., (INV_VIEW_MATRIX * vec4(VERTEX,1.)).y - (INV_VIEW_MATRIX * vec4(behind.xyz/behind.w,1.)).y);
 vec3 base = mix(shallows,deep,1.-exp(-depth*.38));
 vec2 refract_uv = clamp(SCREEN_UV+slope*.014*clamp(thickness,0.,1.),vec2(.002),vec2(.998));
 vec3 bottom = textureLod(scene_color,refract_uv,0.).rgb;
 float clear = exp(-depth*.95)*(1.-fresnel)*.94;
 vec3 floor_pos = (INV_VIEW_MATRIX * vec4(behind.xyz/behind.w,1.)).xyz;
 float ca = sin(floor_pos.x*8.2+sin(floor_pos.z*5.7+t)*1.6+t*.7);
 float cb = sin(floor_pos.z*9.1+sin(floor_pos.x*6.3-t)*1.5-t*.6);
 float caustic = pow(clamp(1.-abs(ca+cb)*.5,0.,1.),9.)*exp(-depth*1.8)*(1.-clamp(weather_wet,0.,1.));
 bottom *= 1.+caustic*.24;
 vec3 water = mix(base*.85,bottom*vec3(.55,.80,1.),clear*.78);
 vec3 reflected = reflect(-VIEW,n);
 vec3 sky_ray = (INV_VIEW_MATRIX*vec4(reflected,0.)).xyz;
 vec3 sky_tint = mix(vec3(.055,.22,.52),vec3(.20,.48,.88),smoothstep(0.,.65,sky_ray.y));
 vec4 reflection = trace_reflection(VERTEX+n*.08,reflected,PROJECTION_MATRIX,INV_PROJECTION_MATRIX);
 vec3 reflection_color=mix(sky_tint,reflection.rgb,reflection.a);
 water = mix(water,reflection_color,clamp(.08+fresnel*.92+reflection.a*.12,0.,1.));
 water *= mix(.88,1.10,gust);
 water = mix(water,vec3(.035,.22,.72),fresnel*.16);
 float shore_mask = (1.-smoothstep(.15,4.2+wind*.35+weather_wet*.25,bank))*smoothstep(.015,.09,bank);
 float foam = 0.;
 if (shore_mask > 0.) {
  // Two travelling wave trains with slowly varying local envelopes.
   float shore_group = noise2(world*.12+vec2(TIME*.035,-TIME*.018));
   float shore_speed = 1.15+wind*.55;
   float shore_phase = bank*5.1+TIME*shore_speed+noise2(world*.48)*3.2+sin(TIME*.24+shore_group*6.)*.8;
   float secondary_phase = bank*8.8+TIME*shore_speed*1.37+noise2(world*.29+vec2(8.))*5.;
   float crest = pow(max(0.,cos(shore_phase)),mix(7.,19.,shore_group));
   float secondary = pow(max(0.,cos(secondary_phase)),15.);
   float broken = smoothstep(.22,.72,noise2(world*2.1+vec2(TIME*.09)));
   float pulse = smoothstep(.18,.8,shore_group);
   float wash = pow(max(0.,cos(shore_phase-.65)),4.)*.18;
   float foam_lace = smoothstep(.32,.68,noise2(world*5.2+dir*TIME*.12));
   foam = (crest*mix(.22,1.,pulse)+secondary*.24+wash)*shore_mask*broken*.70;
   foam = clamp(foam*mix(.55,1.25,foam_lace)*(1.+weather_wet*.25),0.,.75);
   foam *= mix(1.,.65,smoothstep(35.,100.,length(VERTEX)));
   water *= 1.-shore_mask*(.085*sin(shore_phase)+.035*sin(secondary_phase))*mix(.5,1.4,pulse);
   water = mix(water,vec3(.76,.87,.96),foam);
 }
 ALBEDO = mix(water,vec3(.83,.91,1.),foam);
 ROUGHNESS = mix(mix(.045,.18,clamp(wind*.28+weather_wet*.35+gust*.25,0.,1.)),.48,foam);
 SPECULAR = mix(.85,.35,foam);
 METALLIC = 0.;
 ALBEDO *= .65;
 EMISSION = water*.35 + vec3(.12)*foam;
}
