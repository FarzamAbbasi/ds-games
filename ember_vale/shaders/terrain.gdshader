// Ground: grass on flat areas, cliff rock on slopes (triplanar so cliffs don't stretch),
// with a large-scale colour variation so the texture tiling is not obvious.
shader_type spatial;

uniform sampler2D grass_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_rough : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_rough : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform float grass_scale = 0.16;
uniform float rock_scale = 0.06;
uniform float water_level = -2.0;

varying vec3 world_pos;
varying vec3 world_nrm;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

vec3 tri_weights(vec3 n) {
	vec3 w = pow(abs(n), vec3(4.0));
	return w / (w.x + w.y + w.z);
}

void fragment() {
	vec2 guv = world_pos.xz * grass_scale;
	float macro = texture(grass_albedo, world_pos.xz * 0.011).g;
	float slope = 1.0 - world_nrm.y;
	float rock = smoothstep(0.22, 0.42, slope + (macro - 0.35) * 0.25);
	rock = max(rock, smoothstep(38.0, 48.0, world_pos.y));       // bare rock up on the peaks
	float shore = 1.0 - smoothstep(water_level, water_level + 1.2, world_pos.y);

	vec3 grass = texture(grass_albedo, guv).rgb * mix(0.75, 1.2, macro);
	vec3 tw = tri_weights(world_nrm);
	vec3 rp = world_pos * rock_scale;
	vec3 stone = texture(rock_albedo, rp.zy).rgb * tw.x + texture(rock_albedo, rp.xz).rgb * tw.y + texture(rock_albedo, rp.xy).rgb * tw.z;
	float stone_rough = texture(rock_rough, rp.zy).r * tw.x + texture(rock_rough, rp.xz).r * tw.y + texture(rock_rough, rp.xy).r * tw.z;
	stone *= vec3(0.82, 0.84, 0.92) * mix(0.8, 1.15, macro);
	vec3 col = mix(grass, stone, rock);
	col = mix(col, col * vec3(0.55, 0.5, 0.45), shore);             // wet, darker banks

	ALBEDO = col;
	ROUGHNESS = mix(mix(texture(grass_rough, guv).r, stone_rough, rock), 0.25, shore);
	NORMAL_MAP = mix(texture(grass_normal, guv).rgb, texture(rock_normal, world_pos.xz * rock_scale).rgb, rock);
	NORMAL_MAP_DEPTH = 1.2;
}
