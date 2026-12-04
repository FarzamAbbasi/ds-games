// Stylized ground for floating-island floors: painterly two-tone grass, flower specks,
// dirt paths from vertex colour R, and layered rock strata on slopes and cliffs.
// Colours are uniforms so each floor can re-theme the same shader (snow, sand, ash...).
shader_type spatial;

uniform vec3 grass_light : source_color = vec3(0.47, 0.70, 0.27);
uniform vec3 grass_dark : source_color = vec3(0.24, 0.48, 0.20);
uniform vec3 grass_warm : source_color = vec3(0.66, 0.72, 0.30);
uniform vec3 dirt : source_color = vec3(0.60, 0.46, 0.30);
uniform vec3 rock_light : source_color = vec3(0.66, 0.60, 0.52);
uniform vec3 rock_dark : source_color = vec3(0.38, 0.34, 0.33);
uniform vec3 flower_a : source_color = vec3(1.0, 0.92, 0.55);
uniform vec3 flower_b : source_color = vec3(0.95, 0.62, 0.78);
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform float rock_slope = 0.42;

varying vec3 world_pos;
varying vec3 world_nrm;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float big = texture(noise_tex, world_pos.xz * 0.004).r;
	float mid = texture(noise_tex, world_pos.xz * 0.03).r;
	float fine = texture(noise_tex, world_pos.xz * 0.35).r;

	vec3 grass = mix(grass_dark, grass_light, smoothstep(0.35, 0.65, big * 0.7 + mid * 0.3));
	grass = mix(grass, grass_warm, smoothstep(0.62, 0.8, mid) * 0.5);
	grass *= 0.92 + fine * 0.16;
	float speck = step(0.83, texture(noise_tex, world_pos.xz * 0.9).r) * step(0.55, big);
	grass = mix(grass, mix(flower_a, flower_b, step(0.5, mid)), speck * 0.8);

	vec3 path = dirt * (0.85 + fine * 0.3);
	vec3 ground = mix(grass, path, smoothstep(0.25, 0.75, COLOR.r));

	float slope = 1.0 - world_nrm.y;
	float strata = sin(world_pos.y * 0.9 + mid * 6.0) * 0.5 + 0.5;
	vec3 rock = mix(rock_dark, rock_light, strata * 0.6 + fine * 0.4);
	rock = mix(rock, rock_dark * 0.6, smoothstep(-20.0, -120.0, world_pos.y));   // darker underside
	float r = smoothstep(rock_slope - 0.06, rock_slope + 0.06, slope + (mid - 0.5) * 0.12);

	ALBEDO = mix(ground, rock, r);
	ROUGHNESS = 0.92;
	SPECULAR = 0.25;
}
