shader_type canvas_item;
render_mode unshaded;
// Тёмный градиент и три слоя звёздной пыли с параллаксом. Слой — сетка ячеек, в ячейке не больше одной
// точки. Где точка, какого она радиуса и с какой фазой мерцает, Background заранее записал в маленькую
// текстуру (пиксель = ячейка, повтор по кругу): здесь одна выборка на слой вместо шести hash.
// Точка рисуется по расстоянию до центра, как раньше, поэтому дробный сдвиг не размывает и не гасит её.

uniform vec4 base_color : source_color = vec4(0.043, 0.055, 0.102, 1.0);
uniform vec4 lift_color : source_color = vec4(0.075, 0.098, 0.188, 1.0);
uniform vec2 scroll = vec2(0.0); // смещение камеры в пикселях
uniform vec2 drift = vec2(2.5, 1.0); // собственный дрейф, px/с
// RGBA ячейки: центр точки в долях ячейки (R, G), радиус / MAX_RADIUS (B, 0 — пустая ячейка), фаза (A)
uniform sampler2D far_cells : filter_nearest, repeat_enable;
uniform sampler2D mid_cells : filter_nearest, repeat_enable;
uniform sampler2D near_cells : filter_nearest, repeat_enable;

const vec3 DUST = vec3(0.55, 0.68, 0.95);
const float MAX_RADIUS = 2.0; // px

// Яркость точки ячейки в точке p (px) с мерцанием 0,8–1,0 своей фазы и скорости.
float speck(sampler2D cells, vec2 p, float cell) {
	vec2 count = vec2(textureSize(cells, 0));
	vec2 id = floor(p / cell);
	vec4 dot_data = texelFetch(cells, ivec2(mod(id, count)), 0);
	float radius = max(dot_data.b * MAX_RADIUS, 0.01);
	float dist = length(fract(p / cell) - dot_data.rg) * cell;
	float shape = (1.0 - smoothstep(radius * 0.4, radius * 1.4, dist)) * step(0.001, dot_data.b);
	if (shape <= 0.0) {
		return 0.0; // почти весь экран: мерцание (sin) считается только у точек
	}
	return shape * (0.8 + 0.2 * sin(TIME * (0.4 + fract(dot_data.a * 13.7)) + dot_data.a * 6.283));
}

void fragment() {
	vec2 px = SCREEN_UV / SCREEN_PIXEL_SIZE;
	float lift = 1.0 - smoothstep(0.0, 1.0, distance(SCREEN_UV, vec2(0.5, 0.35)) * 1.35);
	vec3 color = mix(base_color.rgb * mix(1.0, 0.65, SCREEN_UV.y), lift_color.rgb, lift);
	vec2 shift = (scroll + drift * TIME) * 0.6; // ближний слой; дальние — 2/3 и 1/3 этого
	// ячейки 38–130 px и яркость 0,22–0,6 от дальнего слоя к ближнему, как в прежней процедурной пыли
	float dust = speck(far_cells, px + shift / 3.0, 68.667) * 0.3467
			+ speck(mid_cells, px + shift * (2.0 / 3.0), 99.333) * 0.4733
			+ speck(near_cells, px + shift, 130.0) * 0.6;
	COLOR = vec4(color + DUST * dust, 1.0);
}
