// 噴射の炎（円錐の筒。UV.y は噴射口 0 → 先 1）。噴射口の近くは白く熱い芯、外へ行くほど青。
// 芯の中に衝撃波の明るい節（ショックダイヤモンド）が並び、流れるノイズでちらつく。縁は面の向きで柔らかく消す
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;
#include "res://view/shaders/fx/fx_common.gdshaderinc"

uniform vec4 core_color : source_color = vec4(0.92, 0.98, 1.0, 1.0);
uniform vec4 glow_color : source_color = vec4(0.25, 0.75, 1.0, 1.0);
uniform vec4 tail_color : source_color = vec4(0.1, 0.25, 1.0, 1.0);
uniform float intensity = 2.0;
uniform float throttle = 1.0;
uniform float diamonds = 4.0;
uniform float diamond_strength = 0.8;
uniform float flow_speed = 9.0;

void fragment() {
	float along = clamp(UV.y, 0.0, 1.0);
	float facing = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float soft = pow(facing, 1.8);
	float n = fx_fbm(vec2(UV.x * 6.0, along * 5.0 - TIME * flow_speed));
	float body = (1.0 - along) * (0.55 + 0.6 * n);
	float shock = pow(0.5 + 0.5 * cos(along * diamonds * 6.2832 - TIME * 2.0), 8.0) * smoothstep(0.75, 0.0, along) * diamond_strength;
	float hot = smoothstep(0.45, 0.0, along) * pow(facing, 3.0);
	vec3 col = mix(tail_color.rgb, glow_color.rgb, smoothstep(0.0, 0.6, body));
	col = mix(col, core_color.rgb, clamp(hot + shock * pow(facing, 2.0), 0.0, 1.0));
	ALBEDO = col * intensity * throttle * soft * (body + shock * 0.8 + hot * 0.6) * smoothstep(1.0, 0.75, along) * smoothstep(0.0, 0.04, along + 0.02);
}
