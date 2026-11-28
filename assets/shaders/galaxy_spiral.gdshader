shader_type canvas_item;
// Фон экрана галактики: спиральная галактика под созвездиями, вписанная в их овал.
// q — точка в долях полуосей овала (|q| = 1 — край созвездий). Тёплое светлое ядро и четыре тонких
// холодных рукава логарифмической спирали. Поворот, закрутку и сдвиг шума задаёт GalaxyBackdrop из зерна.
// Цвета вне палитры игроков: рукава — бледный сине-лиловый (не голубой своих владений), ядро — кремовое
// (бледнее жёлтого и оранжевого игроков и особых звёзд).

uniform vec2 rect_size;  // px мира
uniform vec2 radii;      // полуоси овала созвездий, px мира
uniform float spin;      // поворот рисунка, рад
uniform float twist;     // закрутка рукавов; знак — направление
uniform vec2 offset;     // сдвиг шума

const float ARMS = 4.0;
const float ARM_SHARPNESS = 14.0;  // степень: чем больше, тем тоньше рукав
const float ARM_ALPHA = 0.2;
const float CORE_ALPHA = 0.26;     // ярче — подписи в центре выбеливаются
const float HALO_ALPHA = 0.11;
const vec3 ARM_COLOR = vec3(0.66, 0.71, 1.0);
const vec3 CORE_COLOR = vec3(1.0, 0.8, 0.58);

// Целочисленный хеш узла решётки. fract(sin(...)) на больших аргументах теряет точность и даёт разные
// значения одного узла в соседних ячейках — на приближении видны прямоугольные края.
float hash(vec2 p) {
	uvec2 q = uvec2(ivec2(p)) * uvec2(1597334673u, 3812015801u);
	uint n = (q.x ^ q.y) * 1597334673u;
	return float(n) / 4294967295.0;
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
			mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

// Две октавы вместо четырёх: на приглушённом фоне разницы не видно, а кадр дешевле.
float fbm(vec2 p) {
	return 0.65 * noise(p) + 0.35 * noise(p * 2.03 + vec2(17.0, 9.0));
}

void fragment() {
	vec2 q = (UV - 0.5) * rect_size / radii;
	float r = length(q);
	vec2 grain = q * 3.0 + offset;
	// шум слегка изгибает рукава, чтобы они не были циркульными
	float th = atan(q.y, q.x) + spin + 0.15 * (fbm(grain * 2.0) - 0.5);
	float wave = 0.5 + 0.5 * cos(ARMS * (th - twist * log(max(r, 0.02))));
	float arm = pow(wave, ARM_SHARPNESS) * smoothstep(1.12, 0.55, r) * smoothstep(0.05, 0.25, r);
	arm *= 0.7 + 0.6 * fbm(grain * 4.0);
	float ca = CORE_ALPHA * exp(-r * r / 0.008) + HALO_ALPHA * exp(-r * r / 0.07);
	float aa = ARM_ALPHA * arm;
	float a = min(ca + aa, 1.0);
	COLOR = vec4((CORE_COLOR * ca + ARM_COLOR * aa) / max(ca + aa, 0.001), a);
}
