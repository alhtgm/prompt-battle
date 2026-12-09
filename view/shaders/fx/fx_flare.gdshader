// 閃光の板（いつもカメラを向く）。白く熱い芯・色の付いた光の輪・細い光の筋（rays 本）・横に長く伸びる光の筋（streak。映画のレンズの光）。粒（CPUParticles3D）の色 COLOR と、tint をかける
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, skip_vertex_transform;
#include "res://view/shaders/fx/fx_common.gdshaderinc"

uniform vec4 tint : source_color = vec4(0.3, 0.8, 1.0, 1.0);
uniform vec4 core : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float intensity = 1.8;
uniform float rays = 4.0;
uniform float ray_strength = 0.6;
uniform float halo = 1.0;
uniform float streak = 0.0;

void vertex() {
	vec3 c = MODEL_MATRIX[3].xyz;
	float s = length(MODEL_MATRIX[0].xyz);
	vec3 right = normalize(INV_VIEW_MATRIX[0].xyz);
	vec3 up = normalize(INV_VIEW_MATRIX[1].xyz);
	vec3 world = c + (right * VERTEX.x + up * VERTEX.y) * s;
	VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float a = atan(p.y, p.x);
	float hot = exp(-r * r * 40.0);
	float glow = exp(-r * r * 6.0) * halo;
	float ray = 0.0;
	if (rays > 0.0) {
		float k = pow(abs(cos(a * rays * 0.5)), 60.0);
		ray = k * exp(-r * 3.2) * ray_strength;
	}
	float flicker = 0.85 + 0.3 * fx_noise(vec2(a * 3.0, TIME * 20.0));
	vec3 col = core.rgb * hot * 2.0 + tint.rgb * (glow + ray) * flicker;
	col *= smoothstep(1.0, 0.7, r);
	// 横の光の筋は板の端まで届かせる（丸く切らない）
	float hs = streak * exp(-abs(p.y) * 38.0) * pow(1.0 - min(abs(p.x), 1.0), 2.0);
	col += mix(tint.rgb, core.rgb, 0.45) * hs * 1.6;
	ALBEDO = col * intensity * COLOR.rgb * COLOR.a;
}
