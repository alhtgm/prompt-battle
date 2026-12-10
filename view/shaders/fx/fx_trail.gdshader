// 剣の刃の軌跡。UV.x は新しい 0 → 古い 1、UV.y は刀身の根元 0 → 先 1、COLOR.a は強さ。
// 先頭の縁は白く熱く、後ろへ行くほどシアンから深い青になり、流れるノイズで食われて消える。刀身に沿う細い筋を入れる。
// 光は刃先に集め、古いところほど刃先の側だけが残る三日月の形にする（根元側は透ける）
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;
#include "res://view/shaders/fx/fx_common.gdshaderinc"

uniform vec4 core_color : source_color = vec4(0.9, 0.98, 1.0, 1.0);
uniform vec4 glow_color : source_color = vec4(0.2, 0.78, 1.0, 1.0);
uniform vec4 deep_color : source_color = vec4(0.05, 0.18, 0.85, 1.0);
uniform float intensity = 1.3;

void fragment() {
	float age = clamp(UV.x, 0.0, 1.0);
	float span = clamp(UV.y, 0.0, 1.0);
	float n = fx_fbm(vec2(age * 5.0 - TIME * 2.5, span * 3.0));
	float streak = fx_noise(vec2(age * 1.2 + 3.0, span * 22.0));
	float fade = pow(1.0 - age, 1.4);
	float tip = pow(span, 2.2);
	float crescent = smoothstep(age * 0.75 - 0.05, age * 0.75 + 0.2, span);
	float edge = smoothstep(0.14, 0.0, age);
	float erode = smoothstep(age * 1.15 - 0.1, age * 1.15 + 0.15, n);
	float v = fade * tip * crescent * erode * (0.5 + 0.7 * streak);
	vec3 col = mix(deep_color.rgb, glow_color.rgb, smoothstep(0.05, 0.5, v));
	col = mix(col, core_color.rgb, clamp(edge * tip + smoothstep(0.7, 1.0, v), 0.0, 1.0));
	ALBEDO = col * intensity * (v + edge * tip * 0.7) * COLOR.a;
}
