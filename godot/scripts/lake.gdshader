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
void fragment(){
 float bank = max(0.,-UV.y);
 vec2 dir = normalize(weather_wind.xz+vec2(.0001,.0002));
 vec2 side = vec2(-dir.y,dir.x);
 float wind = clamp(weather_wind.y,0.,2.);
 float t = TIME*(.48+.38*wind);
 float a = dot(world,dir)*2.2-t;
 float b = dot(world,side)*3.1+t*.72;
 float c = dot(world,normalize(dir+side*.7))*6.7-t*1.3;
 vec2 slope = dir*cos(a)*.045+side*cos(b)*.022+normalize(dir+side*.7)*cos(c)*.012;
 vec2 cell = floor(world*1.8);
 vec2 local = fract(world*1.8)-.5;
 float phase = fract(TIME*1.7+hash21(cell));
 float radius = length(local);
 float ring = sin((radius-phase*.48)*85.)*(1.-smoothstep(.02,.07,abs(radius-phase*.48)))*(1.-phase);
 slope = slope*(.35+wind*.65)+local*ring*.10*weather_wet;
 vec3 n = normalize((VIEW_MATRIX*vec4(-slope.x,1.,-slope.y,0.)).xyz);
 if (!FRONT_FACING) { n = -n; }
 NORMAL = n;
 float fresnel = pow(1.-clamp(dot(n,VIEW),0.,1.),4.);
 float raw = texture(scene_depth,SCREEN_UV).r;
 vec4 behind = INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,raw,1.);
 float thickness = max(0.,-behind.z/behind.w+VERTEX.z);
 float depth = min(thickness,bank*1.0+.12);
 vec3 base = mix(shallow,deep,1.-exp(-depth*.38));
 vec2 refract_uv = clamp(SCREEN_UV+slope*.014*clamp(thickness,0.,1.),vec2(.002),vec2(.998));
 vec3 bottom = textureLod(scene_color,refract_uv,0.).rgb;
 float clear = exp(-depth*1.2)*(1.-fresnel)*.78;
 vec3 water = mix(base,bottom,clear);
 float foam = (1.-smoothstep(.02,.16,abs(bank-.12-.04*sin(a))))*smoothstep(.65,.95,sin(b)*.5+.5)*.12;
 ALBEDO = mix(water,vec3(.76,.83,.77),foam);
 ROUGHNESS = mix(.085,.24,clamp(wind*.45+weather_wet*.35,0.,1.));
 SPECULAR = .55;
 METALLIC = 0.;
}
