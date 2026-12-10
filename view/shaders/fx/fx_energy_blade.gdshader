// 暴走で伸びる光の刃（UV.y は根元 0 → 先 1、UV.x は周り）。is_core = 1 は白く熱い芯（正面ほど白く、縁で色づく）、
// 0 は外の光の殻（正面ほど明るく、輪郭へ向かって消える柔らかい光）。どちらも刃の向きにプラズマのうねりが流れ、細かく明滅する。
// level で全体の出（伸び具合）、glow_color が光の色
shader_type spatial;
render_mode unshaded, blend_add, cull_back, depth_draw_never, shadows_disabled;
#include "res://view/shaders/fx/fx_common.gdshaderinc"

uniform vec4 core_color : source_color = vec4(1.0, 0.92, 0.85, 1.0);
uniform vec4 glow_color : source_color = vec4(1.0, 0.12, 0.04, 1.0);
uniform float intensity = 2.0;
uniform float level = 1.0;
uniform float is_core = 0.0;
uniform float flow_speed = 3.5;

void fragment() {
	float along = UV.y;
	float facing = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float n = fx_fbm(vec2(UV.x * 3.0 + along * 1.5, along * 7.0 - TIME * flow_speed));
	float flick = 0.86 + 0.28 * fx_noise(vec2(TIME * 23.0, along * 4.0));
	float ends = smoothstep(0.0, 0.1, along) * smoothstep(1.0, 0.82, along);
	vec3 col;
	if (is_core > 0.5) {
		float hot = pow(facing, 0.7);
		col = mix(glow_color.rgb * 1.4, core_color.rgb, hot) * (0.85 + 0.35 * n) * (0.6 + 0.4 * hot);
	} else {
		float soft = pow(facing, 2.2);
		// うねりの濃い所ほど明るく、外へ揺らめく
		col = glow_color.rgb * soft * (0.35 + 1.1 * n);
	}
	ALBEDO = col * intensity * level * flick * ends;
}
