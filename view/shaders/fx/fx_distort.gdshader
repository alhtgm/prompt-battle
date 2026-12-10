// 陽炎・衝撃波のゆがみ（後ろの景色をずらして描く）。熱い炎や光の刃のまわりの揺らぎ、衝撃波の輪の空気のゆがみに使う。
// shape：0 カメラを向く丸い揺らぎ、1 広がる輪（progress 0→1）、2 筒（面の向きで縁を消す。UV.y は根元 0 → 先 1）、
// 3 刃の軌跡（UV.x 新しい 0 → 古い 1、UV.y 根元 0 → 先 1）、4 光の帯（UV.x 横、UV.y 根元 0 → 先 1）。strength はずらす量（画面の幅に対する割合）
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, depth_test_disabled, shadows_disabled;
#include "res://view/shaders/fx/fx_common.gdshaderinc"

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform int shape = 0;
uniform float strength = 0.02;
uniform float fade = 1.0;
uniform float progress = 0.0;
uniform float flow = 1.5;
uniform float detail = 4.0;
uniform vec4 tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);

void vertex() {
	if (shape == 0) {
		vec3 c = MODEL_MATRIX[3].xyz;
		float s = length(MODEL_MATRIX[0].xyz);
		vec3 right = normalize(INV_VIEW_MATRIX[0].xyz);
		vec3 up = normalize(INV_VIEW_MATRIX[1].xyz);
		VERTEX = (inverse(MODEL_MATRIX) * vec4(c + (right * VERTEX.x + up * VERTEX.y) * s, 1.0)).xyz;
	}
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float mask = 0.0;
	vec2 push = vec2(0.0);
	if (shape == 0) {
		mask = smoothstep(1.0, 0.15, r);
	} else if (shape == 1) {
		float radius = mix(0.1, 0.95, 1.0 - pow(1.0 - progress, 3.0));
		float w = mix(0.22, 0.05, progress);
		mask = exp(-pow((r - radius) / w, 2.0)) * (1.0 - progress) * smoothstep(1.0, 0.9, r);
		push = p / max(r, 1e-3) * 1.5;
	} else if (shape == 2) {
		mask = pow(abs(dot(normalize(NORMAL), normalize(VIEW))), 1.5) * smoothstep(0.0, 0.12, UV.y) * smoothstep(1.0, 0.55, UV.y);
	} else if (shape == 3) {
		mask = pow(1.0 - clamp(UV.x, 0.0, 1.0), 1.3) * smoothstep(0.15, 0.85, UV.y);
	} else {
		float x = abs(UV.x - 0.5) * 2.0;
		mask = exp(-x * x * 2.5) * smoothstep(0.0, 0.1, UV.y) * smoothstep(1.0, 0.85, UV.y);
	}
	float n1 = fx_noise(UV * detail + vec2(0.0, -TIME * flow));
	float n2 = fx_noise(UV * detail * 1.7 + vec2(TIME * flow * 0.7, 3.1));
	vec2 off = ((vec2(n1, n2) - 0.5) * 2.0 + push) * strength * mask * fade;
	ALBEDO = textureLod(screen_tex, SCREEN_UV + off, 0.0).rgb * mix(vec3(1.0), tint.rgb, mask * fade * 0.25);
	ALPHA = clamp(mask * fade * 3.0, 0.0, 1.0);
}
