// Stylized grass blades for GrassField. Root-to-tip gradient matched to terrain_stylized,
// wind sway on the tips, and back-lighting so blades glow when the sun is behind them.
shader_type spatial;
render_mode cull_disabled, specular_disabled;

uniform vec3 root_colour : source_color = vec3(0.20, 0.42, 0.16);
uniform vec3 tip_colour : source_color = vec3(0.62, 0.80, 0.32);
uniform float sway = 0.14;
uniform float wind_speed = 1.4;

void vertex() {
	vec3 origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float t = UV.y * UV.y;
	float gust = sin(TIME * wind_speed + origin.x * 0.12 + origin.z * 0.08);
	float flutter = sin(TIME * 4.1 + origin.x * 1.3 + origin.z * 0.7) * 0.3;
	VERTEX.x += (gust + flutter) * sway * t;
	VERTEX.z += (gust * 0.6) * sway * t;
	NORMAL = vec3(0.0, 1.0, 0.0);
}

void fragment() {
	ALBEDO = mix(root_colour, tip_colour, UV.y);
	ROUGHNESS = 0.9;
	BACKLIGHT = vec3(0.35, 0.45, 0.15);
}
