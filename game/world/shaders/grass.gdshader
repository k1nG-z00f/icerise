shader_type spatial;
render_mode cull_disabled;
// Alpha-cutout grass/flower cards that sway in the wind. UV.y is 0 at the tip.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap;
uniform vec4 tint : source_color = vec4(0.55, 0.75, 0.35, 1.0);
uniform float wind_strength = 0.12;
uniform float wind_speed = 1.6;

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float w = 1.0 - UV.y;
	float t = TIME * wind_speed + wp.x * 0.15 + wp.z * 0.11;
	float gust = 0.6 + 0.4 * sin(TIME * 0.35 + wp.x * 0.01);
	VERTEX.x += sin(t) * wind_strength * w * gust;
	VERTEX.z += cos(t * 0.8) * wind_strength * 0.6 * w * gust;
}

void fragment() {
	vec4 c = texture(albedo_tex, UV);
	if (c.a < 0.5) {
		discard;
	}
	ALBEDO = c.rgb * tint.rgb * mix(0.7, 1.05, 1.0 - UV.y);
	ROUGHNESS = 0.9;
	SPECULAR = 0.2;
}
