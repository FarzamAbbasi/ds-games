// The sea of clouds below every floor: two layers of drifting noise, soft edges where it
// meets the cliffs (depth fade), brighter where the sun lights the cloud tops.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_texture : hint_depth_texture, filter_linear_mipmap;
uniform vec3 top_colour : source_color = vec3(1.0, 0.97, 0.94);
uniform vec3 shadow_colour : source_color = vec3(0.62, 0.68, 0.82);
uniform float speed = 0.004;

void fragment() {
	vec3 world = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float a = texture(noise_tex, world.xz * 0.0016 + TIME * vec2(speed, speed * 0.4)).r;
	float b = texture(noise_tex, world.xz * 0.0041 - TIME * vec2(speed * 0.6, speed)).r;
	float c = a * 0.65 + b * 0.35;
	float depth = texture(depth_texture, SCREEN_UV).r;
	vec4 scene = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	scene.xyz /= scene.w;
	float fade = clamp((VERTEX.z - scene.z) * 0.08, 0.0, 1.0);
	ALBEDO = mix(shadow_colour, top_colour, smoothstep(0.35, 0.75, c));
	ALPHA = smoothstep(0.18, 0.5, c) * fade * 0.97;
}
