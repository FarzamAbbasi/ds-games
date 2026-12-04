// Stylized lake water: depth-tinted colour, foam line where it touches the shore, scrolling ripples.
shader_type spatial;
render_mode specular_schlick_ggx;

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_texture : hint_depth_texture, filter_linear_mipmap;
uniform vec3 shallow : source_color = vec3(0.35, 0.78, 0.82);
uniform vec3 deep : source_color = vec3(0.07, 0.3, 0.48);
uniform vec3 foam : source_color = vec3(0.95, 0.98, 1.0);

void fragment() {
	vec3 world = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float depth = texture(depth_texture, SCREEN_UV).r;
	vec4 scene = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	scene.xyz /= scene.w;
	float thickness = VERTEX.z - scene.z;
	float r1 = texture(noise_tex, world.xz * 0.05 + TIME * vec2(0.02, 0.01)).r;
	float r2 = texture(noise_tex, world.xz * 0.11 - TIME * vec2(0.015, 0.02)).r;
	float shore = 1.0 - smoothstep(0.0, 0.9 + r1 * 0.6, thickness);
	vec3 col = mix(shallow, deep, clamp(thickness * 0.25, 0.0, 1.0));
	col = mix(col, foam, step(0.55, shore + r2 * 0.25) * 0.85);
	ALBEDO = col;
	ALPHA = clamp(0.55 + thickness * 0.2, 0.55, 0.92);
	ROUGHNESS = 0.08;
	NORMAL_MAP = normalize(vec3(r1 - 0.5, r2 - 0.5, 1.0) * vec3(0.6, 0.6, 1.0)) * 0.5 + 0.5;
}
