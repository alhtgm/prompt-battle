// 光の刃の光の帯（刃の向きを軸にカメラへ向ける細長い板。UV.x は横 0〜1、UV.y は根元 0 → 先 1）。
// 真ん中に白く熱い芯の線、外へなだらかに広がる光。先は細く尖り、刃の向きにうねりが流れる
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;
#include "res://view/shaders/fx/fx_common.gdshaderinc"

uniform vec4 core_color : source_color = vec4(1.0, 0.95, 0.9, 1.0);
uniform vec4 glow_color : source_color = vec4(1.0, 0.12, 0.04, 1.0);
uniform float intensity = 2.2;
uniform float level = 1.0;

void fragment() {
	float along = UV.y;
	// 先へ向かって細くなる幅
	float w = mix(1.0, 0.08, pow(along, 1.6));
	float x = abs(UV.x - 0.5) * 2.0 / max(w, 0.02);
	float n = fx_noise(vec2(along * 9.0 - TIME * 6.0, UV.x * 3.0));
	float flick = 0.88 + 0.24 * fx_noise(vec2(TIME * 27.0, 1.3));
	float core = exp(-x * x * 60.0);
	float glow = exp(-x * x * 5.0) * (0.55 + 0.6 * n);
	float ends = smoothstep(0.0, 0.08, along) * smoothstep(1.0, 0.9, along);
	vec3 col = core_color.rgb * core * 1.6 + glow_color.rgb * glow;
	ALBEDO = col * intensity * level * flick * ends * step(x, 1.0);
}
