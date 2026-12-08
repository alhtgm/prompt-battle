# 3D試走場の、風を切る演出（画面全体）。ブースト中だけ、画面の縁から外へ向かって白い線が流れ、縁が少し暗くなる。
# 縁ほど景色が中心から外へ流れるようにぶれ（放射状のぼかし）、赤と青が少しずれる（色ずれ）。
# 試合の状態は読まず、試走場が毎フレーム active を入れるだけ。線は画面のシェーダーで描く（Compatibility でも動く）。
extends CanvasLayer

## つく・消える速さ（1秒あたり）
const RAMP_ON: float = 6.0
const RAMP_OFF: float = 3.0

const SHADER_CODE: String = """
shader_type canvas_item;
uniform sampler2D screen : hint_screen_texture, filter_linear;
uniform float intensity : hint_range(0.0, 1.0) = 0.0;
uniform float time_s = 0.0;
uniform float aspect = 1.777;
// 線の本数、流れる速さ、線が出始める中心からの距離
uniform float lines = 110.0;
uniform float speed = 2.4;
uniform float inner = 0.32;
// 縁でのぶれの長さ（中心へ向かって何割まで引きのばすか）と、色ずれの幅
uniform float blur = 0.06;
uniform float aberration = 0.008;

float hash(float n) { return fract(sin(n * 91.345) * 47453.5453); }

void fragment() {
	vec2 c = SCREEN_UV - 0.5;
	vec2 p = c * vec2(aspect, 1.0);
	float r = length(p);
	// 放射状のぼかしと色ずれ：中心から離れるほど強く。赤は外寄り、青は内寄りから取る
	float k = smoothstep(0.12, 0.85, r) * intensity;
	vec3 col = vec3(0.0);
	const int N = 6;
	for (int i = 0; i < N; i++) {
		float s = 1.0 - blur * k * float(i) / float(N - 1);
		float ab = aberration * k;
		col.r += texture(screen, 0.5 + c * (s + ab)).r;
		col.g += texture(screen, 0.5 + c * s).g;
		col.b += texture(screen, 0.5 + c * (s - ab)).b;
	}
	col /= float(N);
	float a = atan(p.y, p.x) / 6.28318 + 0.5;
	float cell = floor(a * lines);
	float h = hash(cell);
	float h2 = hash(cell + 17.0);
	// 線の幅（角度の中で細く）。本数の半分くらいだけ光らせて、ばらつかせる
	float f = fract(a * lines);
	float thin = smoothstep(0.5 - 0.12 * h2, 0.5, f) * (1.0 - smoothstep(0.5, 0.5 + 0.12 * h2, f));
	// 外へ流れる短い筋：中心からの距離に沿って、時間で外へ動く
	float seg = fract(r * (1.6 + h * 1.4) - time_s * speed * (0.7 + h * 0.6) + h * 10.0);
	float streak = smoothstep(0.0, 0.08, seg) * (1.0 - smoothstep(0.35, 0.6, seg));
	float on = step(0.45, h);
	float edge = smoothstep(inner, inner + 0.35, r);
	float line_a = thin * streak * on * edge * intensity * 0.55;
	// 縁を少し暗くして、中心に目を寄せる
	float vig = smoothstep(0.45, 1.0, r) * intensity * 0.35;
	col = mix(col, vec3(1.0), line_a) * (1.0 - vig);
	COLOR = vec4(col, 1.0);
}
"""

## ブースト中か（試走場が入れる）
var active: bool = false
## 今の強さ（0〜1）
var power: float = 0.0
var _rect: ColorRect
var _mat: ShaderMaterial
var _t: float = 0.0


func _ready() -> void:
	layer = 0  # 計器の文字（別の層）より下に描く
	_rect = ColorRect.new()
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = SHADER_CODE
	_mat = ShaderMaterial.new()
	_mat.shader = sh
	_rect.material = _mat
	_rect.visible = false
	add_child(_rect)


func _process(delta: float) -> void:
	_t += delta
	power = move_toward(power, 1.0 if active else 0.0, (RAMP_ON if active else RAMP_OFF) * delta)
	_rect.visible = power > 0.001
	if not _rect.visible:
		return
	var size: Vector2 = _rect.get_viewport_rect().size
	_mat.set_shader_parameter("intensity", power)
	_mat.set_shader_parameter("time_s", _t)
	_mat.set_shader_parameter("aspect", size.x / maxf(size.y, 1.0))
