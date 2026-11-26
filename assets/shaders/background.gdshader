shader_type canvas_item;
render_mode unshaded;
// Тёмный градиент и три слоя звёздной пыли с параллаксом. Всё процедурное, без текстур.

uniform vec4 base_color : source_color = vec4(0.043, 0.055, 0.102, 1.0);
uniform vec4 lift_color : source_color = vec4(0.075, 0.098, 0.188, 1.0);
uniform vec2 scroll = vec2(0.0); // смещение камеры в пикселях
uniform vec2 drift = vec2(2.5, 1.0); // собственный дрейф, px/с

float hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

void fragment() {
	vec2 px = SCREEN_UV / SCREEN_PIXEL_SIZE;
	float lift = 1.0 - smoothstep(0.0, 1.0, distance(SCREEN_UV, vec2(0.5, 0.35)) * 1.35);
	vec3 color = mix(base_color.rgb * mix(1.0, 0.65, SCREEN_UV.y), lift_color.rgb, lift);
	for (int i = 0; i < 3; i++) {
		float depth = float(i + 1) / 3.0; // 1 = ближний слой
		float cell = mix(38.0, 130.0, depth);
		vec2 p = px + (scroll + drift * TIME) * depth * 0.6;
		vec2 id = floor(p / cell) + float(i) * 57.0;
		vec2 center = vec2(hash(id + 1.7), hash(id + 9.2)) * 0.8 + 0.1;
		float dist = length(fract(p / cell) - center) * cell;
		float radius = mix(0.7, 1.8, depth) * (0.6 + 0.4 * hash(id + 4.4));
		float twinkle = 0.8 + 0.2 * sin(TIME * (0.4 + hash(id)) + hash(id + 2.0) * 6.283);
		float speck = (1.0 - smoothstep(radius * 0.4, radius * 1.4, dist)) * step(0.45, hash(id + 3.1));
		color += vec3(0.55, 0.68, 0.95) * speck * twinkle * mix(0.22, 0.6, depth);
	}
	COLOR = vec4(color, 1.0);
}
