# 3D試走場のブースターの噴射1本の見た目。噴射口の位置に置き、後ろ（-x）へ噴く。
# 雑音を後ろへ流すシェーダーの炎（芯は青白く衝撃波の節が光り、外側は橙から赤へ透ける）・後ろの景色が揺れる陽炎・
# 噴射口の光・炎が周りを照らす光（点火の瞬間に強く光る）・後ろへ流れる煙と火の粉で組む。
# 炎の芯は明るさが 1 を超える色にしてあり、環境の光のにじみ（glow）で光が溢れて見える。
# 物理には触らず、Robot3DView が毎フレーム active（ブースト中か）を入れるだけ。揺れは時間とシェーダーの雑音で作る（乱数は使わない）。
extends Node3D

## 炎の長さ（噴射口の半径に対する倍率）と、芯・外側・陽炎の太さ（同じく）
const CORE_LEN: float = 7.0
const OUTER_LEN: float = 15.0
const HAZE_LEN: float = 20.0
const CORE_WIDTH: float = 1.0
const OUTER_WIDTH: float = 1.9
const HAZE_WIDTH: float = 3.2
## つく・消える速さ（1秒あたり）
const RAMP_ON: float = 14.0
const RAMP_OFF: float = 5.0
## 炎の色（根元・中ほど・先）と明るさ。明るさが 1 を超える分だけ光がにじむ
const CORE_COLORS: Array[Color] = [Color(0.85, 0.92, 1.0), Color(0.55, 0.7, 1.0), Color(1.0, 0.55, 0.25)]
const CORE_ENERGY: float = 1.5
const OUTER_COLORS: Array[Color] = [Color(1.0, 0.85, 0.5), Color(1.0, 0.45, 0.1), Color(0.6, 0.08, 0.02)]
const OUTER_ENERGY: float = 0.9
## 芯の中の衝撃波の明るい節（ショックダイヤモンド）の数と明るさ
const DIAMONDS: float = 3.0
const DIAMOND_GAIN: float = 2.2
## 炎の模様が後ろへ流れる速さ
const SCROLL: float = 7.0
## 陽炎のずらす量（画面の幅に対する割合）
const HAZE_STRENGTH: float = 0.012
const NOZZLE_COLOR := Color(1.5, 1.2, 0.85, 1.0)
## 炎が周りを照らす光：色、噴射中の明るさ、点火の瞬間に足す明るさ、届く距離（噴射口の半径に対する倍率）、点火の光が消える速さ
const LIGHT_COLOR := Color(1.0, 0.6, 0.3)
const LIGHT_ENERGY: float = 1.2
const LIGHT_FLASH: float = 4.0
const LIGHT_RANGE: float = 22.0
const FLASH_DECAY: float = 4.0
## 煙は足し合わせのかすかな熱気にする（Compatibility では混ぜ合わせの粒が黒く出ることがあるため）
const SMOKE_COLOR := Color(0.45, 0.35, 0.28, 0.35)
const EMBER_COLOR := Color(1.0, 0.6, 0.2, 1.0)

## 炎のシェーダー。円錐の中の位置（y が +0.5 で噴射口、-0.5 で先）から、根元からの割合 t を出して色と濃さを決める
const FLAME_SHADER: String = """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;
uniform vec4 col_hot : source_color = vec4(1.0);
uniform vec4 col_mid : source_color = vec4(1.0, 0.5, 0.1, 1.0);
uniform vec4 col_tail : source_color = vec4(0.6, 0.1, 0.0, 1.0);
uniform float energy = 1.5;
uniform float power = 0.0;
uniform float scroll = 7.0;
uniform float phase = 0.0;
uniform float diamonds = 0.0;
uniform float diamond_gain = 0.0;
varying vec3 lp;

float hash3(vec3 p) { return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453); }
float noise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = mix(mix(hash3(i), hash3(i + vec3(1, 0, 0)), f.x), mix(hash3(i + vec3(0, 1, 0)), hash3(i + vec3(1, 1, 0)), f.x), f.y);
	float b = mix(mix(hash3(i + vec3(0, 0, 1)), hash3(i + vec3(1, 0, 1)), f.x), mix(hash3(i + vec3(0, 1, 1)), hash3(i + vec3(1, 1, 1)), f.x), f.y);
	return mix(a, b, f.z);
}
float fbm(vec3 p) {
	float v = 0.0;
	float a = 0.5;
	for (int k = 0; k < 4; k++) { v += a * noise3(p); p *= 2.07; a *= 0.5; }
	return v;
}

void vertex() {
	lp = VERTEX;
	// 先へ行くほど輪郭を雑音で揺らす（燃え広がる炎の縁）
	float t = clamp(0.5 - VERTEX.y, 0.0, 1.0);
	float w = noise3(vec3(VERTEX.xz * 3.0, t * 4.0 - TIME * scroll * 0.5 + phase));
	VERTEX.xz *= 1.0 + (w - 0.5) * 0.5 * t;
}

void fragment() {
	float t = clamp(0.5 - lp.y, 0.0, 1.0);
	vec2 d = normalize(lp.xz + vec2(1e-5));
	float n = fbm(vec3(d * 1.7, t * 5.0 - TIME * scroll + phase));
	// 視線に正面を向いた所（円錐の真ん中）ほど濃く、縁は透ける
	float facing = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float body = pow(facing, 1.6);
	// 先の方は雑音でちぎれて消える。根元はすぐ立ち上がる
	float fade = 1.0 - smoothstep(0.25, 1.0, t + (n - 0.5) * 0.7);
	float a = body * fade * smoothstep(0.0, 0.03, t) * power;
	vec3 c = mix(col_hot.rgb, col_mid.rgb, smoothstep(0.0, 0.45, t));
	c = mix(c, col_tail.rgb, smoothstep(0.45, 1.0, t));
	// 衝撃波の節：芯の前半に、等間隔の明るい帯
	float dia = pow(0.5 + 0.5 * cos(t * 6.28318 * diamonds), 8.0) * (1.0 - smoothstep(0.3, 0.9, t));
	c *= (0.55 + 0.9 * n) * (1.0 + diamond_gain * dia);
	ALBEDO = c * energy * a;
}
"""

## 陽炎のシェーダー。後ろに見えている景色を雑音で少しずらして描き、熱で揺らいで見せる
const HAZE_SHADER: String = """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
uniform sampler2D screen : hint_screen_texture, filter_linear;
uniform float strength = 0.012;
uniform float power = 0.0;
uniform float scroll = 7.0;
uniform float phase = 0.0;
varying vec3 lp;

float hash3(vec3 p) { return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453); }
float noise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = mix(mix(hash3(i), hash3(i + vec3(1, 0, 0)), f.x), mix(hash3(i + vec3(0, 1, 0)), hash3(i + vec3(1, 1, 0)), f.x), f.y);
	float b = mix(mix(hash3(i + vec3(0, 0, 1)), hash3(i + vec3(1, 0, 1)), f.x), mix(hash3(i + vec3(0, 1, 1)), hash3(i + vec3(1, 1, 1)), f.x), f.y);
	return mix(a, b, f.z);
}

void vertex() { lp = VERTEX; }

void fragment() {
	float t = clamp(0.5 - lp.y, 0.0, 1.0);
	vec2 d = normalize(lp.xz + vec2(1e-5));
	vec3 q = vec3(d * 2.0, t * 6.0 - TIME * scroll * 0.6 + phase);
	vec2 o = vec2(noise3(q) - 0.5, noise3(q + vec3(5.2, 1.3, 7.7)) - 0.5);
	float facing = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float k = smoothstep(0.0, 0.5, facing) * (1.0 - smoothstep(0.5, 1.0, t)) * power;
	ALBEDO = texture(screen, SCREEN_UV + o * strength * k).rgb;
	ALPHA = k;
}
"""

static var _flame_shader: Shader
static var _haze_shader: Shader

## ブースト中か（Robot3DView が入れる）
var active: bool = false
## 今の強さ（0〜1。つく・消えるをなめらかにする）
var power: float = 0.0
## 点火の光の残り（1 で点火した瞬間、だんだん 0 へ）
var flash: float = 0.0
var _radius: float = 0.2
var _core: MeshInstance3D
var _outer: MeshInstance3D
var _haze: MeshInstance3D
var _glow: MeshInstance3D
var _light: OmniLight3D
var _smoke: CPUParticles3D
var _embers: CPUParticles3D
var _t: float = 0.0
## 揺れの位相をずらす（噴射口ごとに違う揺れ方にする）
var _phase: float = 0.0


## radius：噴射口の半径（m）。phase：揺れの位相
func setup(radius: float, phase: float = 0.0) -> void:
	_radius = maxf(radius, 0.02)
	_phase = phase
	_haze = _cone(HAZE_WIDTH, _haze_material())
	_outer = _cone(OUTER_WIDTH, _flame_material(OUTER_COLORS, OUTER_ENERGY, 0.0, 0.0))
	_core = _cone(CORE_WIDTH, _flame_material(CORE_COLORS, CORE_ENERGY, DIAMONDS, DIAMOND_GAIN))
	# 噴射口の光：いつもこちらを向く、縁のぼけた明るい丸
	_glow = MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2.ONE * _radius * 2.0
	_glow.mesh = q
	var gm := StandardMaterial3D.new()
	gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	gm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	gm.albedo_texture = _soft_dot()
	gm.albedo_color = NOZZLE_COLOR
	_glow.material_override = gm
	_glow.position = Vector3(-_radius * 0.3, 0, 0)
	add_child(_glow)
	_light = OmniLight3D.new()
	_light.light_color = LIGHT_COLOR
	_light.omni_range = _radius * LIGHT_RANGE
	_light.shadow_enabled = false
	_light.position = Vector3(-_radius * 3.0, 0, 0)
	add_child(_light)
	_smoke = _particles(SMOKE_COLOR, false)
	_embers = _particles(EMBER_COLOR, true)
	_apply(0.0)


func _process(delta: float) -> void:
	_t += delta
	var target: float = 1.0 if active else 0.0
	if active and power < 0.05:
		flash = 1.0  # 点火した瞬間
	power = move_toward(power, target, (RAMP_ON if active else RAMP_OFF) * delta)
	flash = maxf(0.0, flash - FLASH_DECAY * delta)
	_apply(power)


## 強さ p に合わせて、炎の長さ・明るさと、光、煙と火の粉を変える
func _apply(p: float) -> void:
	var on: bool = p > 0.01
	for n: Node3D in [_core, _outer, _haze, _glow, _light]:
		n.visible = on
	if _smoke != null:
		_smoke.emitting = p > 0.3
		_embers.emitting = p > 0.5
	if not on:
		return
	var t: float = _t * TAU + _phase
	# 長さの脈打ち（いくつかの sin を重ねて規則的に見えないように）。細かい揺れはシェーダーの雑音が受け持つ
	var flick: float = 0.9 + 0.05 * sin(t * 9.0) + 0.04 * sin(t * 23.0 + 1.3) + 0.03 * sin(t * 41.0 + 2.1)
	# 点火の瞬間は炎が一度大きく膨らむ
	var burst: float = 1.0 + 0.35 * flash
	_place_cone(_outer, OUTER_LEN * p * flick * burst, OUTER_WIDTH * burst)
	_place_cone(_core, CORE_LEN * p * (0.94 + 0.06 * sin(t * 31.0)), CORE_WIDTH)
	_place_cone(_haze, HAZE_LEN * p, HAZE_WIDTH)
	for mi: MeshInstance3D in [_core, _outer, _haze]:
		(mi.material_override as ShaderMaterial).set_shader_parameter("power", p)
	_glow.scale = Vector3.ONE * (0.8 + 0.25 * p * flick + 0.8 * flash)
	_light.light_energy = LIGHT_ENERGY * p * flick + LIGHT_FLASH * flash


## 噴射口から後ろへ伸びる円錐（先が細い）
func _cone(width: float, material: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = 0.5 * width
	c.bottom_radius = 0.0
	c.height = 1.0
	c.radial_segments = 24
	c.rings = 8  # 輪郭を雑音で揺らすので、長さの向きにも刻む
	c.cap_top = false
	c.cap_bottom = false
	mi.mesh = c
	mi.material_override = material
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


## 長さ len、太さ width（半径の倍率）の円錐を、噴射口から -x へ置く
func _place_cone(mi: MeshInstance3D, length: float, width: float) -> void:
	var l: float = maxf(length * _radius, 0.001)
	# 円柱は +y が太い側。+y を +x へ向け（z まわり -90°）、太い側を噴射口（x=0）に合わせて後ろ（-x）へ伸ばす
	var b := Basis(Vector3.BACK, -PI * 0.5) * Basis.from_scale(Vector3(_radius * width, l, _radius * width))
	mi.transform = Transform3D(b, Vector3(-l * 0.5, 0, 0))


## 炎の材質（colors：根元・中ほど・先の色）
func _flame_material(colors: Array[Color], energy: float, diamonds: float, diamond_gain: float) -> ShaderMaterial:
	if _flame_shader == null:
		_flame_shader = Shader.new()
		_flame_shader.code = FLAME_SHADER
	var m := ShaderMaterial.new()
	m.shader = _flame_shader
	m.set_shader_parameter("col_hot", colors[0])
	m.set_shader_parameter("col_mid", colors[1])
	m.set_shader_parameter("col_tail", colors[2])
	m.set_shader_parameter("energy", energy)
	m.set_shader_parameter("scroll", SCROLL)
	m.set_shader_parameter("phase", _phase * 3.0)
	m.set_shader_parameter("diamonds", diamonds)
	m.set_shader_parameter("diamond_gain", diamond_gain)
	return m


func _haze_material() -> ShaderMaterial:
	if _haze_shader == null:
		_haze_shader = Shader.new()
		_haze_shader.code = HAZE_SHADER
	var m := ShaderMaterial.new()
	m.shader = _haze_shader
	m.set_shader_parameter("strength", HAZE_STRENGTH)
	m.set_shader_parameter("scroll", SCROLL)
	m.set_shader_parameter("phase", _phase * 3.0)
	# 炎より先に描き、炎はその上に足す
	m.render_priority = -1
	return m


## 真ん中が濃く縁が透明な丸の画像（噴射口の光、煙と火の粉の粒に使う。1つを使い回す）
static var _dot: GradientTexture2D


static func _soft_dot() -> GradientTexture2D:
	if _dot == null:
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		_dot = GradientTexture2D.new()
		_dot.gradient = g
		_dot.fill = GradientTexture2D.FILL_RADIAL
		_dot.fill_from = Vector2(0.5, 0.5)
		_dot.fill_to = Vector2(1.0, 0.5)
		_dot.width = 64
		_dot.height = 64
	return _dot


## 後ろへ流れる粒（煙か火の粉）。世界の座標で流すので、機体が進むと尾を引く
func _particles(color: Color, ember: bool) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.local_coords = false
	p.emitting = false
	p.amount = 24 if ember else 32
	p.lifetime = 0.35 if ember else 0.9
	p.explosiveness = 0.0
	p.direction = Vector3(-1, 0, 0)
	p.spread = 14.0 if ember else 9.0
	p.initial_velocity_min = 7.0 if ember else 3.0
	p.initial_velocity_max = 11.0 if ember else 5.0
	p.gravity = Vector3(0, -4.0, 0) if ember else Vector3(0, 0.8, 0)
	p.damping_min = 0.0 if ember else 2.0
	p.damping_max = 0.0 if ember else 3.0
	p.position = Vector3(-_radius * (1.0 if ember else 6.0), 0, 0)
	var q := QuadMesh.new()
	q.size = Vector2.ONE * _radius * (0.25 if ember else 1.4)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = _soft_dot()  # 四角い板ではなく、縁のぼけた丸に見せる
	# 火の粉は明るさを 1 より上げて、光のにじみで光って見せる
	m.albedo_color = Color(2.5, 2.0, 1.6) if ember else Color.WHITE
	q.material = m
	p.mesh = q
	# 煙はだんだん大きく、色は薄く消える。火の粉は小さくなって消える
	var size := Curve.new()
	size.add_point(Vector2(0, 0.6 if not ember else 1.0))
	size.add_point(Vector2(1, 2.6 if not ember else 0.2))
	p.scale_amount_curve = size
	var ramp := Gradient.new()
	ramp.set_color(0, color)
	ramp.set_color(1, Color(color.r, color.g, color.b, 0.0))
	p.color_ramp = ramp
	add_child(p)
	return p
