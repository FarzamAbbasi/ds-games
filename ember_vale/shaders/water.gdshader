// Lake surface: two scrolling ripple normal maps, colour and opacity from water depth.
shader_type spatial;
render_mode specular_schlick_ggx;

uniform sampler2D ripples_a : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D ripples_b : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_texture : hint_depth_texture, filter_linear_mipmap;
uniform vec3 shallow : source_color = vec3(0.09, 0.17, 0.18);
uniform vec3 deep : source_color = vec3(0.01, 0.03, 0.05);

void fragment() {
	vec3 world = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 n1 = texture(ripples_a, world.xz * 0.045 + TIME * vec2(0.012, 0.007)).rgb;
	vec3 n2 = texture(ripples_b, world.xz * 0.09 - TIME * vec2(0.009, 0.013)).rgb;
	NORMAL_MAP = normalize(mix(n1, n2, 0.5));
	NORMAL_MAP_DEPTH = 0.6;

	float scene_depth = texture(depth_texture, SCREEN_UV).r;
	vec4 scene = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, scene_depth, 1.0);
	scene.xyz /= scene.w;
	float thickness = clamp((VERTEX.z - scene.z) * 0.22, 0.0, 1.0);

	ALBEDO = mix(shallow, deep, thickness);
	ALPHA = mix(0.45, 0.94, thickness);
	ROUGHNESS = 0.03;
	METALLIC = 0.0;
	SPECULAR = 0.7;
}
