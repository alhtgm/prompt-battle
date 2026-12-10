// 衝撃波の輪（平らな板。progress 0→1 で広がりながら細く薄くなる）
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;
#include "res://view/shaders/fx/fx_common.gdshaderinc"

uniform vec4 tint : source_color = vec4(0.4, 0.85, 1.0, 1.0);
uniform float intensity = 2.5;
uniform float progress = 0.0;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float radius = mix(0.15, 0.95, 1.0 - pow(1.0 - progress, 3.0));
	float width = mix(0.2, 0.03, progress);
	float ring = exp(-pow((r - radius) / width, 2.0));
	float n = 0.7 + 0.6 * fx_noise(vec2(atan(p.y, p.x) * 6.0, progress * 4.0));
	ALBEDO = tint.rgb * intensity * ring * n * (1.0 - progress) * smoothstep(1.0, 0.9, r);
}
