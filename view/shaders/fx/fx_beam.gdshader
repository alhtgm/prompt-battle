// ビーム（円筒。UV.y は撃った所 0 → 当たる所 1、UV.x は周り）。白く熱い芯と、外のシアンの光。
// 流れるノイズのうねりと細かい揺らぎ。width_k で細く、fade で消える。length_m は長さ（m。ノイズの細かさを長さに合わせる）
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;
#include "res://view/shaders/fx/fx_common.gdshaderinc"

uniform vec4 core_color : source_color = vec4(0.95, 1.0, 1.0, 1.0);
uniform vec4 glow_color : source_color = vec4(0.2, 0.8, 1.0, 1.0);
uniform float intensity = 2.5;
uniform float fade = 1.0;
uniform float length_m = 10.0;
uniform float head = 1.0;
uniform float core_only = 0.0;

void fragment() {
	float along = UV.y;
	if (along > head) {
		discard;
	}
	float facing = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float n = fx_fbm(vec2(UV.x * 5.0, along * length_m * 0.8 - TIME * 30.0));
	float ripple = 0.75 + 0.5 * n;
	float core = smoothstep(0.55, 0.95, facing);
	float glow = pow(facing, 2.2) * ripple;
	float ends = smoothstep(0.0, 0.02, along) * smoothstep(head, head - 0.01, along);
	vec3 col = core_only > 0.5 ? core_color.rgb * core * 1.6 : mix(glow_color.rgb * glow, core_color.rgb, core * 0.8);
	ALBEDO = col * intensity * fade * ends;
}
