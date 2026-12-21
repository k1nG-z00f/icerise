shader_type spatial;
render_mode cull_disabled, depth_draw_always;
// Lake water: colour deepens with depth below the surface, foam where it meets the
// shore, two scrolling normal maps for small waves.

uniform sampler2D depth_tex : hint_depth_texture, filter_linear_mipmap;
uniform sampler2D wave_a : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D wave_b : hint_normal, filter_linear_mipmap, repeat_enable;
uniform vec3 shallow : source_color = vec3(0.22, 0.5, 0.55);
uniform vec3 deep : source_color = vec3(0.04, 0.14, 0.24);
uniform vec3 foam : source_color = vec3(0.92, 0.96, 1.0);
uniform float depth_range = 3.0;
uniform float foam_width = 0.45;
uniform float wave_scale = 0.06;
uniform float wave_speed = 0.025;

void fragment() {
	float d = texture(depth_tex, SCREEN_UV).r;
	vec4 v = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, d, 1.0);
	v.xyz /= v.w;
	float thickness = max(VERTEX.z - v.z, 0.0);
	vec3 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 uv = wp.xz * wave_scale;
	vec3 n1 = texture(wave_a, uv + vec2(TIME * wave_speed, TIME * wave_speed * 0.6)).rgb;
	vec3 n2 = texture(wave_b, uv * 1.7 - vec2(TIME * wave_speed * 0.8, -TIME * wave_speed)).rgb;
	NORMAL_MAP = normalize(mix(n1, n2, 0.5));
	NORMAL_MAP_DEPTH = 0.6;
	float k = clamp(thickness / depth_range, 0.0, 1.0);
	vec3 c = mix(shallow, deep, sqrt(k));
	float ripple = n1.r * 0.5 + n2.g * 0.5;
	float f = 1.0 - smoothstep(0.0, foam_width * (0.7 + ripple * 0.6), thickness);
	ALBEDO = mix(c, foam, f * 0.85);
	ALPHA = clamp(mix(0.45, 0.93, k) + f * 0.5, 0.0, 1.0);
	ROUGHNESS = mix(0.04, 0.6, f);
	SPECULAR = 0.6;
	METALLIC = 0.0;
}
