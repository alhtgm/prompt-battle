// 煙・砂ぼこりの板（カメラを向く）。ノイズで縁を崩し、ゆっくり渦を巻く。光を足さずに重ねる（暗い煙が明るい光の奥に見える）
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled, skip_vertex_transform;
#include "res://view/shaders/fx/fx_common.gdshaderinc"

uniform vec4 color : source_color = vec4(0.32, 0.33, 0.36, 1.0);
uniform float density = 0.7;

void vertex() {
	vec3 c = MODEL_MATRIX[3].xyz;
	float s = length(MODEL_MATRIX[0].xyz);
	vec3 right = normalize(INV_VIEW_MATRIX[0].xyz);
	vec3 up = normalize(INV_VIEW_MATRIX[1].xyz);
	VERTEX = (VIEW_MATRIX * vec4(c + (right * VERTEX.x + up * VERTEX.y) * s, 1.0)).xyz;
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float seed = fract(MODEL_MATRIX[3].x * 0.37 + MODEL_MATRIX[3].z * 0.71) * 50.0;
	float n = fx_fbm(p * 2.2 + vec2(seed, TIME * 0.4));
	float m = smoothstep(1.0, 0.25, length(p) + (n - 0.5) * 0.9);
	ALBEDO = color.rgb * COLOR.rgb * (0.75 + 0.5 * n);
	ALPHA = m * density * COLOR.a;
}
