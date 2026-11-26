shader_type canvas_item;
render_mode blend_add, unshaded;
// Неоновое свечение звезды: кольцевой ореол вокруг тела, затухающий к краям квада.

uniform vec4 glow_color : source_color = vec4(1.0);
uniform float intensity = 1.0;
uniform float body_ratio = 0.4; // радиус тела звезды относительно половины квада

void fragment() {
	float d = length(UV - vec2(0.5)) * 2.0;
	float outer = clamp((d - body_ratio) / (1.0 - body_ratio), 0.0, 1.0);
	float halo = pow(1.0 - outer, 2.6) * smoothstep(body_ratio * 0.55, body_ratio, d);
	float inner = 0.16 * (1.0 - smoothstep(0.0, body_ratio, d));
	COLOR = vec4(glow_color.rgb, clamp((halo * 0.6 + inner) * intensity, 0.0, 1.0));
}
