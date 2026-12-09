# 試走場の EXモードの映画のような画面の仕上げ（見た目だけ）。画面全体に post_cinematic.gdshader をかけ、環境の色の調子（ACES）と光のにじみを強める。
# 当たりや咆哮の揺れ（punch）で一瞬の色ずれ・放射状のぶれ、暴走の赤さ（rage）で周りが赤く焼ける。EX 機体がいないときは消して、環境も元に戻す。
extends CanvasLayer

const SHADER := preload("res://view/shaders/post_cinematic.gdshader")

## 仕上げをかけている間の環境：色の調子（ACES）の露出と白の明るさ、光のにじみの強さ・広がり
const EXPOSURE: float = 1.25
const WHITE: float = 6.0
const GLOW_INTENSITY: float = 1.0
const GLOW_BLOOM: float = 0.04
## 揺れの値から punch への倍率と、punch が引く速さ（1秒あたり）
const PUNCH_GAIN: float = 1.2
const PUNCH_DECAY: float = 5.0

var env: Environment
var active: bool = false
var punch: float = 0.0
var rage: float = 0.0
var _rect: ColorRect
var _mat: ShaderMaterial
## 元の環境の値（戻すため）
var _saved: Dictionary = {}


func _init() -> void:
	layer = -1  # 3D の上、計器（文字）の下
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	_rect = ColorRect.new()
	_rect.material = _mat
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rect.visible = false
	add_child(_rect)


## 仕上げをかけるか（EX 機体がいるか）。環境の値も切り替える
func set_active(on: bool) -> void:
	if on == active:
		return
	active = on
	_rect.visible = on
	if env == null:
		return
	if on:
		_saved = {"tonemap": env.tonemap_mode, "exposure": env.tonemap_exposure, "white": env.tonemap_white,
			"glow": env.glow_intensity, "bloom": env.glow_bloom}
		env.tonemap_mode = Environment.TONE_MAPPER_ACES
		env.tonemap_exposure = EXPOSURE
		env.tonemap_white = WHITE
		env.glow_intensity = GLOW_INTENSITY
		env.glow_bloom = GLOW_BLOOM
	elif not _saved.is_empty():
		env.tonemap_mode = _saved["tonemap"]
		env.tonemap_exposure = _saved["exposure"]
		env.tonemap_white = _saved["white"]
		env.glow_intensity = _saved["glow"]
		env.glow_bloom = _saved["bloom"]


## 毎フレーム：shake は画面の揺れの強さ（0〜1）、heat は暴走の赤さ（0〜1）
func step(delta: float, shake: float, heat: float) -> void:
	punch = maxf(punch - PUNCH_DECAY * delta, clampf(shake * PUNCH_GAIN, 0.0, 1.0))
	rage = heat
	_mat.set_shader_parameter("punch", punch if active else 0.0)
	_mat.set_shader_parameter("rage", rage if active else 0.0)
