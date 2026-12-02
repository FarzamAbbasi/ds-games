// Grass blades (MultiMesh). UV.y runs 0 at the root to 1 at the tip; the tip sways in the wind.
shader_type spatial;
render_mode cull_disabled, specular_disabled;

uniform vec3 root_colour : source_color = vec3(0.10, 0.11, 0.04);
uniform vec3 tip_colour : source_color = vec3(0.52, 0.50, 0.24);
uniform float strength = 0.12;

void vertex() {
	vec3 origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float t = UV.y * UV.y;
	float wind = sin(TIME * 1.6 + origin.x * 0.31 + origin.z * 0.23) + 0.35 * sin(TIME * 3.7 + origin.x * 1.7);
	VERTEX.x += wind * strength * t;
	VERTEX.z += 0.5 * wind * strength * t;
	NORMAL = vec3(0.0, 1.0, 0.0);
}

void fragment() {
	ALBEDO = mix(root_colour, tip_colour, UV.y);
	ROUGHNESS = 0.85;
	BACKLIGHT = vec3(0.25, 0.3, 0.1);
}
