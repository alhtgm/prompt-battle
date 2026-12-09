// 風車回転の光の円盤（平らな板。UV の真ん中が剣の回る中心）。刃先が通る外周ほど明るく、回る向きに流れる筋と、内へ行くほど薄くなる。
// tint は色、alpha は全体の強さ（0 で消える）
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;
#include "res://view/shaders/fx/fx_common.gdshaderinc"

uniform vec4 tint : source_color = vec4(0.3, 0.82, 1.0, 1.0);
uniform float alpha = 1.0;
uniform float intensity = 1.6;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	if (r > 1.0) {
		discard;
	}
	float a = atan(p.y, p.x);
	// 外周（刃先の通り道）に明るい輪、内側は薄い膜
	float rim = exp(-pow((r - 0.9) / 0.07, 2.0));
	float film = smoothstep(0.15, 0.95, r) * 0.25;
	// 回る向きに流れる筋（角度と時間でずらす）
	float streak = fx_noise(vec2(a * 6.0 - TIME * 40.0, r * 8.0));
	streak = smoothstep(0.45, 0.95, streak);
	float v = (rim * 1.4 + film * (0.4 + streak)) * smoothstep(1.0, 0.96, r);
	vec3 col = mix(tint.rgb, vec3(1.0), rim * 0.45);
	ALBEDO = col * v * intensity * alpha;
}
