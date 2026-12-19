shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap;
uniform bool has_normal = false;
uniform bool vertex_color = false;
uniform vec4 tint : source_color = vec4(1.0);
uniform float plant_height = 1.0;
uniform vec3 plant_base = vec3(0.);
global uniform vec3 weather_wind;
uniform float bend = 0.08;
uniform float cutoff = 0.5;
uniform bool cutout = false;
uniform bool summer_leaves = false;
uniform float roughness_value = 1.0;
void vertex() {
	vec3 origin = (MODEL_MATRIX * vec4(plant_base, 1.)).xyz;
	float h = clamp((VERTEX.y - plant_base.y) / plant_height, 0.0, 1.0);
	float phase = dot(origin.xz, vec2(0.13, 0.09));
	float gust = sin(TIME * 1.4 + phase) * 0.65 + sin(TIME * 2.7 + phase * 1.7) * 0.25;
	// Instance bases contain rotation and scale, never shear.
	mat3 basis = mat3(MODEL_MATRIX);
	vec3 scale2 = vec3(dot(basis[0],basis[0]), dot(basis[1],basis[1]), dot(basis[2],basis[2]));
	vec3 local_wind = normalize((transpose(basis) * vec3(weather_wind.x, 0., weather_wind.z)) / scale2);
	VERTEX += local_wind * gust * bend * h * h * weather_wind.y;
}
void fragment() {
	vec4 c = texture(albedo_tex, UV) * tint;
	if (vertex_color) { c *= COLOR; }
	if (cutout && c.a < cutoff) { discard; }
	if (summer_leaves) {
		float yellow = smoothstep(.035,.18,min(c.r,c.g)-c.b)*smoothstep(.0,.08,c.r-c.b);
		c.rgb = mix(c.rgb,vec3(c.r*.43,c.g*.91,c.b*.75),yellow);
	}
	ALBEDO = c.rgb;
	BACKLIGHT = ALBEDO * .18;
	ROUGHNESS = roughness_value;
	if (has_normal) { NORMAL_MAP = texture(normal_tex, UV).rgb; }
}
