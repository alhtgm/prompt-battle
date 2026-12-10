// 草の束（view/arena3d/terrain3d_view.gd が MultiMesh で並べる）。絵の透けた所を切り抜き、上の方ほど風で揺らす。
// 束ごとの色は MultiMesh の色（COLOR）で少しずつ変える
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;

uniform sampler2D blades : source_color, filter_linear_mipmap;
uniform float wind_strength = 0.12;
uniform float wind_speed = 1.6;
uniform vec3 tip_tint : source_color = vec3(1.08, 1.12, 0.85);

void vertex() {
	vec3 world = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float sway = sin(TIME * wind_speed + world.x * 0.35 + world.z * 0.22) + 0.4 * sin(TIME * wind_speed * 2.3 + world.z * 0.9);
	float up = 1.0 - UV.y;  // 根元は動かず、先ほど揺れる
	VERTEX.x += sway * wind_strength * up * up;
	VERTEX.z += sway * wind_strength * 0.5 * up * up;
}

void fragment() {
	vec4 t = texture(blades, UV);
	if (t.a < 0.45) {
		discard;
	}
	float up = 1.0 - UV.y;
	ALBEDO = t.rgb * COLOR.rgb * mix(vec3(0.55), tip_tint, up);
	ROUGHNESS = 0.9;
	SPECULAR = 0.2;
}
