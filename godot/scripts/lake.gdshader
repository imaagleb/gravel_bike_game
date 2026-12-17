shader_type spatial;
render_mode cull_disabled;
global uniform vec3 weather_wind;
global uniform float weather_wet;
uniform vec3 deep : source_color = vec3(.055,.23,.27);
uniform vec3 shallow : source_color = vec3(.30,.49,.39);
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
void fragment(){
 float bank = max(0.,-UV.y);
 vec2 dir = normalize(weather_wind.xz+vec2(.0001,.0002));
 vec2 side = vec2(-dir.y,dir.x);
 float wind = clamp(weather_wind.y,0.,2.);
 float t = TIME*(.48+.38*wind);
 float gust = noise2(world*.075+dir*t*.035);
 vec2 warp = vec2(noise2(world*.23+vec2(t*.06,0.)),noise2(world*.19+vec2(17.,-t*.04)))-.5;
 vec2 q = world+warp*2.4;
 float a = dot(q,dir)*3.4-t+gust*5.;
 float b = dot(q,normalize(side+dir*.38))*5.3+t*.72;
 float c = dot(q,normalize(dir-side*.85))*11.7-t*1.3;
 float d = dot(q,normalize(side-dir*.25))*17.1+t*1.6;
 float fade = 1.-smoothstep(45.,180.,length(VERTEX));
 vec2 slope = (dir*cos(a)*.021+normalize(side+dir*.38)*cos(b)*.016+normalize(dir-side*.85)*cos(c)*.011*fade+side*cos(d)*.007*fade)*mix(.25,1.3,gust);
 vec2 cell = floor(world*1.8);
 vec2 local = fract(world*1.8)-.5;
 float phase = fract(TIME*1.7+hash21(cell));
 float radius = length(local);
 float ring = sin((radius-phase*.48)*85.)*(1.-smoothstep(.02,.07,abs(radius-phase*.48)))*(1.-phase);
 slope = slope*(.35+wind*.65)+local*ring*.10*weather_wet;
 vec3 n = normalize((VIEW_MATRIX*vec4(-slope.x,1.,-slope.y,0.)).xyz);
 if (!FRONT_FACING) { n = -n; }
 NORMAL = n;
 float fresnel = .02+.98*pow(1.-clamp(dot(n,VIEW),0.,1.),5.);
 float raw = texture(scene_depth,SCREEN_UV).r;
 vec4 behind = INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,raw,1.);
 float thickness = max(0.,-behind.z/behind.w+VERTEX.z);
 float depth = min(max(0., ((INV_VIEW_MATRIX * vec4(VERTEX,1.)).y - (INV_VIEW_MATRIX * vec4(behind.xyz/behind.w,1.)).y)),bank*1.0+.12);
 vec3 base = mix(shallow,deep,1.-exp(-depth*.38));
 vec2 refract_uv = clamp(SCREEN_UV+slope*.014*clamp(thickness,0.,1.),vec2(.002),vec2(.998));
 vec3 bottom = textureLod(scene_color,refract_uv,0.).rgb;
 float clear = exp(-depth*.65)*(1.-fresnel)*.94;
 vec3 floor_pos = (INV_VIEW_MATRIX * vec4(behind.xyz/behind.w,1.)).xyz;
 float ca = sin(floor_pos.x*8.2+sin(floor_pos.z*5.7+t)*1.6+t*.7);
 float cb = sin(floor_pos.z*9.1+sin(floor_pos.x*6.3-t)*1.5-t*.6);
 float caustic = pow(clamp(1.-abs(ca+cb)*.5,0.,1.),9.)*exp(-depth*1.8)*(1.-clamp(weather_wet,0.,1.));
 bottom *= 1.+caustic*.24;
 vec3 water = mix(base*.48,bottom,clear);
 vec3 reflected = reflect(-VIEW,n);
 vec3 sky_ray = (INV_VIEW_MATRIX*vec4(reflected,0.)).xyz;
 vec3 sky_tint = mix(vec3(.19,.29,.32),vec3(.30,.49,.72),smoothstep(0.,.65,sky_ray.y));
 water = mix(water,sky_tint,fresnel*.65);
 water *= mix(.88,1.10,gust);
 water = mix(water,vec3(.16,.27,.32),fresnel*.12);
 float foam = (1.-smoothstep(.02,.16,abs(bank-.12-.04*sin(a))))*smoothstep(.65,.95,sin(b)*.5+.5)*.12;
 ALBEDO = mix(water,vec3(.76,.83,.77),foam);
 ROUGHNESS = mix(.045,.18,clamp(wind*.28+weather_wet*.35+gust*.25,0.,1.));
 SPECULAR = .85;
 METALLIC = .25;
 ALBEDO *= 1.-fresnel*.12;
}
