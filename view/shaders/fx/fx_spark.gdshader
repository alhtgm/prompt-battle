// 火花：飛ぶ向き（粒の y 軸）に細長く伸び、軸のまわりでカメラを向く板。先が熱く、尾は細い
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, skip_vertex_transform;

uniform float intensity = 5.0;

void vertex() {
	vec3 c = MODEL_MATRIX[3].xyz;
	vec3 y = MODEL_MATRIX[1].xyz;
	vec3 to_cam = normalize(CAMERA_POSITION_WORLD - c);
	vec3 x = cross(y, to_cam);
	if (length(x) < 1e-4) {
		x = normalize(INV_VIEW_MATRIX[0].xyz) * length(MODEL_MATRIX[0].xyz);
	} else {
		x = normalize(x) * length(MODEL_MATRIX[0].xyz);
	}
	vec3 world = c + x * VERTEX.x + y * VERTEX.y;
	VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	float across = 1.0 - abs(UV.x * 2.0 - 1.0);
	float along = UV.y;  // 0 が先（上）、1 が尾
	float body = smoothstep(0.0, 0.6, across) * (1.0 - along) * smoothstep(0.0, 0.08, along + 0.08);
	ALBEDO = COLOR.rgb * intensity * body * (1.0 + 2.0 * smoothstep(0.75, 1.0, across) * (1.0 - along)) * COLOR.a;
}
