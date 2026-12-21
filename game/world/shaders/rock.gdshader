shader_type spatial;
// World rocks: triplanar rock texture, moss on top in the green basin, snow on top
// (and dusted over the sides) on high ground and toward the frozen world border.
// The snow formula matches TerrainBuilder.snow_amount() without its noise.

uniform sampler2D rock_alb : source_color, filter_linear_mipmap, repeat_enable;
uniform vec3 tint : source_color = vec3(0.66, 0.62, 0.58);
uniform vec3 moss : source_color = vec3(0.27, 0.4, 0.17);
uniform vec3 snow : source_color = vec3(0.9, 0.94, 1.0);
uniform float uv_scale = 0.22;
uniform float snow_low = 80.0;
uniform float snow_high = 115.0;
uniform float edge_start = 819.0;
uniform float edge_end = 963.0;
uniform float cold_drop = 45.0;

varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 b = pow(abs(wnrm), vec3(4.0));
	b /= (b.x + b.y + b.z);
	vec3 c = texture(rock_alb, wpos.zy * uv_scale).rgb * b.x
		+ texture(rock_alb, wpos.xz * uv_scale).rgb * b.y
		+ texture(rock_alb, wpos.xy * uv_scale).rgb * b.z;
	c *= tint;
	float top = smoothstep(0.5, 0.8, wnrm.y);
	float edge = smoothstep(edge_start, edge_end, max(abs(wpos.x), abs(wpos.z)));
	float low = snow_low - cold_drop * smoothstep(300.0, 1100.0, -wpos.z);
	float sn = clamp(max(smoothstep(low, low + snow_high - snow_low, wpos.y), edge), 0.0, 1.0);
	c = mix(c, moss, top * 0.7 * (1.0 - sn));
	c = mix(c, snow, clamp(top * sn * 1.2 + sn * 0.2, 0.0, 1.0));
	ALBEDO = c;
	ROUGHNESS = mix(0.92, 0.7, sn * top);
}
