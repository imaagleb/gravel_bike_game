shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap;
uniform bool has_normal = false;
uniform bool vertex_color = false;
uniform vec4 tint : source_color = vec4(1.0);
uniform float plant_height = 1.0;
global uniform vec3 weather_wind;
uniform float bend = 0.08;
uniform float cutoff = 0.5;
uniform bool cutout = false;
uniform float roughness_value = 1.0;
void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	float h = clamp(VERTEX.y / plant_height, 0.0, 1.0);
	float phase = dot(origin.xz, vec2(0.13, 0.09));
	float gust = sin(TIME * 1.4 + phase) * 0.65 + sin(TIME * 2.7 + phase * 1.7) * 0.25;
	vec3 wind = normalize(vec3(weather_wind.x, 0.0, weather_wind.z));
	vec3 local_wind = normalize(inverse(mat3(MODEL_MATRIX)) * wind);
	VERTEX += local_wind * gust * bend * h * h * weather_wind.y;
}
void fragment() {
	vec4 c = texture(albedo_tex, UV) * tint;
	if (vertex_color) { c *= COLOR; }
	if (cutout && c.a < cutoff) { discard; }
	ALBEDO = c.rgb;
	BACKLIGHT = ALBEDO * .18;
	ROUGHNESS = roughness_value;
	if (has_normal) { NORMAL_MAP = texture(normal_tex, UV).rgb; }
}
