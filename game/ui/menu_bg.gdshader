shader_type canvas_item;
// Title-screen backdrop: dusk sky, a slow aurora, three ridges of snowy mountains with
// haze between them, and drifting snow. All procedural (no textures).

float hash(float n) { return fract(sin(n) * 43758.5453); }
float hash2(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

float noise(float x) {
	float i = floor(x);
	float f = fract(x);
	return mix(hash(i), hash(i + 1.0), f * f * (3.0 - 2.0 * f));
}

float ridge(float x, float seed, float scale) {
	float h = 0.0;
	float a = 0.5;
	float fr = scale;
	for (int i = 0; i < 5; i++) {
		h += a * (1.0 - abs(noise(x * fr + seed) * 2.0 - 1.0));
		fr *= 2.1;
		a *= 0.5;
	}
	return h;
}

void fragment() {
	vec2 uv = UV;
	float aspect = 1.0 / SCREEN_PIXEL_SIZE.x * SCREEN_PIXEL_SIZE.y;
	float t = TIME;
	// Sky: deep navy at the top to cold teal at the horizon.
	vec3 col = mix(vec3(0.16, 0.27, 0.36), vec3(0.02, 0.035, 0.07), pow(1.0 - uv.y, 1.4));
	// Aurora: two soft bands that sway.
	for (int k = 0; k < 2; k++) {
		float fk = float(k);
		float y = 0.2 + 0.08 * fk + 0.05 * sin(uv.x * (3.0 + fk) + t * (0.08 + 0.03 * fk)) + 0.03 * sin(uv.x * 9.0 - t * 0.12);
		float band = exp(-pow((uv.y - y) / (0.05 + 0.02 * fk), 2.0));
		float rays = 0.6 + 0.4 * noise(uv.x * 40.0 + t * 0.3 + fk * 10.0);
		col += band * rays * mix(vec3(0.15, 0.75, 0.55), vec3(0.35, 0.45, 0.95), fk) * 0.35;
	}
	// Stars
	vec2 sp = floor(uv * vec2(260.0, 260.0 / aspect));
	float star = step(0.9965, hash2(sp)) * (0.5 + 0.5 * sin(t * 2.0 + hash2(sp + 3.0) * 30.0));
	col += vec3(star) * smoothstep(0.55, 0.1, uv.y) * 0.8;
	// Mountains: far to near, each lighter at its snowy peaks and fading into haze.
	vec3 haze = vec3(0.14, 0.22, 0.3);
	for (int m = 0; m < 3; m++) {
		float fm = float(m);
		float base = 0.58 + fm * 0.12;
		float h = base - ridge(uv.x * (0.9 + fm * 0.6) + t * 0.004 * (fm + 1.0), fm * 17.3, 1.6) * (0.26 - fm * 0.05);
		if (uv.y > h) {
			float depth = (uv.y - h);
			vec3 rock = mix(vec3(0.1, 0.13, 0.17), vec3(0.03, 0.04, 0.06), fm / 2.0);
			vec3 snowc = mix(vec3(0.75, 0.84, 0.92), vec3(0.42, 0.5, 0.58), fm / 2.0);
			vec3 mc = mix(snowc, rock, smoothstep(0.0, 0.05 + 0.02 * noise(uv.x * 60.0), depth));
			col = mix(mc, haze, 0.55 - fm * 0.22);
		}
	}
	// Ground haze at the bottom.
	col = mix(col, vec3(0.05, 0.08, 0.11), smoothstep(0.75, 1.0, uv.y) * 0.6);
	// Snow: three layers of drifting flakes.
	for (int l = 0; l < 3; l++) {
		float fl = float(l);
		float sc = 30.0 + fl * 22.0;
		vec2 p = vec2(uv.x * sc, uv.y * sc / aspect);
		p.y -= t * (1.2 + fl * 0.5);
		p.x += sin(t * 0.5 + p.y * 0.3 + fl) * 0.6;
		vec2 cell = floor(p);
		vec2 f = fract(p) - 0.5;
		vec2 off = vec2(hash2(cell), hash2(cell + 7.1)) - 0.5;
		float d = length(f - off * 0.6);
		float flake = smoothstep(0.08 - fl * 0.02, 0.0, d) * step(0.55, hash2(cell + 2.3));
		col += vec3(flake) * (0.55 - fl * 0.15);
	}
	// Vignette, darker on the left behind the menu.
	float vig = smoothstep(1.25, 0.35, length((uv - vec2(0.55, 0.45)) * vec2(1.2, 1.0)));
	col *= mix(0.55, 1.0, vig);
	col *= mix(0.6, 1.0, smoothstep(0.0, 0.45, uv.x));
	COLOR = vec4(col, 1.0);
}
