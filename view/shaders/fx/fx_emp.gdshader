// EMP の電気の膜（球）。縁ほど明るく、表面を電気の筋が走り、横の走査線が流れる。fade で消え、flicker で瞬く
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;
#include "res://view/shaders/fx/fx_common.gdshaderinc"

uniform vec4 tint : source_color = vec4(0.35, 0.75, 1.0, 1.0);
uniform float intensity = 2.6;
uniform float fade = 1.0;
uniform float flicker = 1.0;
uniform float seed = 0.0;

void fragment() {
	float rim = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 2.5);
	vec2 uv = UV * vec2(24.0, 12.0);
	float t = TIME * 6.0 + seed;
	// 電気の筋：ゆがめたノイズの細い谷
	float n = fx_noise(uv + vec2(t * 0.7, -t * 0.4));
	float n2 = fx_noise(uv * 1.9 - vec2(t * 0.5, t * 0.9));
	float vein = smoothstep(0.06, 0.0, abs(n - n2));
	// 横の走査線（上から下へ流れる）
	float scan = 0.5 + 0.5 * sin(UV.y * 90.0 + TIME * 25.0);
	float a = rim * (0.55 + 0.3 * scan) + vein * (0.35 + rim);
	ALBEDO = tint.rgb * intensity * a * fade * flicker;
}
