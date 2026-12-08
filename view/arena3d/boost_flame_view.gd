# 3D試走場のブースターの噴射1本の見た目。噴射口の位置に置き、後ろ（-x）へ噴く。
# 芯の白い炎・外側の橙の炎・衝撃波の明るい節（ショックダイヤモンド）・噴射口の光・後ろへ流れる煙と火の粉で組む。
# 物理には触らず、Robot3DView が毎フレーム active（ブースト中か）を入れるだけ。ちらつきは時間の sin で作る（乱数は使わない）。
extends Node3D

## 炎の長さ（噴射口の半径に対する倍率）と、芯・外側の太さ（同じく）
const CORE_LEN: float = 8.0
const OUTER_LEN: float = 14.0
const CORE_WIDTH: float = 1.1
const OUTER_WIDTH: float = 1.7
## 衝撃波の節の数と、間隔（噴射口の半径に対する倍率）
const DIAMONDS: int = 3
const DIAMOND_GAP: float = 2.0
## つく・消える速さ（1秒あたり）
const RAMP_ON: float = 14.0
const RAMP_OFF: float = 5.0
const CORE_COLOR := Color(1.0, 0.95, 0.8, 0.95)
const OUTER_COLOR := Color(1.0, 0.42, 0.08, 0.7)
const DIAMOND_COLOR := Color(0.75, 0.85, 1.0, 0.8)
const GLOW_COLOR := Color(1.0, 0.7, 0.3, 0.9)
## 煙は足し合わせのかすかな熱気にする（Compatibility では混ぜ合わせの粒が黒く出ることがあるため）
const SMOKE_COLOR := Color(0.45, 0.35, 0.28, 0.35)
const EMBER_COLOR := Color(1.0, 0.6, 0.2, 1.0)

## ブースト中か（Robot3DView が入れる）
var active: bool = false
## 今の強さ（0〜1。つく・消えるをなめらかにする）
var power: float = 0.0
var _radius: float = 0.2
var _core: MeshInstance3D
var _outer: MeshInstance3D
var _glow: MeshInstance3D
var _diamonds: Array[MeshInstance3D] = []
var _smoke: CPUParticles3D
var _embers: CPUParticles3D
var _t: float = 0.0
## ちらつきの位相をずらす（噴射口ごとに違う揺れ方にする）
var _phase: float = 0.0


## radius：噴射口の半径（m）。phase：ちらつきの位相
func setup(radius: float, phase: float = 0.0) -> void:
	_radius = maxf(radius, 0.02)
	_phase = phase
	_outer = _cone(OUTER_WIDTH, OUTER_COLOR)
	_core = _cone(CORE_WIDTH, CORE_COLOR)
	for k: int in DIAMONDS:
		var d := MeshInstance3D.new()
		var s := SphereMesh.new()
		s.radius = 0.5
		s.height = 1.0
		s.radial_segments = 12
		s.rings = 6
		d.mesh = s
		d.material_override = _glow_material(DIAMOND_COLOR)
		add_child(d)
		_diamonds.append(d)
	_glow = MeshInstance3D.new()
	var g := SphereMesh.new()
	g.radius = _radius * 1.25
	g.height = _radius * 1.0
	_glow.mesh = g
	_glow.rotation.z = PI * 0.5  # 平たい円盤を噴射口の面に向ける
	_glow.material_override = _glow_material(GLOW_COLOR)
	add_child(_glow)
	_smoke = _particles(SMOKE_COLOR, false)
	_embers = _particles(EMBER_COLOR, true)
	_apply(0.0)


func _process(delta: float) -> void:
	_t += delta
	var target: float = 1.0 if active else 0.0
	power = move_toward(power, target, (RAMP_ON if active else RAMP_OFF) * delta)
	_apply(power)


## 強さ p に合わせて、炎の長さ・太さ・明るさと、煙と火の粉を変える
func _apply(p: float) -> void:
	var on: bool = p > 0.01
	for n: Node3D in [_core, _outer, _glow]:
		n.visible = on
	for d: MeshInstance3D in _diamonds:
		d.visible = on and p > 0.6
	if _smoke != null:
		_smoke.emitting = p > 0.3
		_embers.emitting = p > 0.5
	if not on:
		return
	var t: float = _t * TAU + _phase
	# 速いちらつき（いくつかの sin を重ねて規則的に見えないように）
	var flick: float = 0.88 + 0.07 * sin(t * 9.0) + 0.05 * sin(t * 23.0 + 1.3) + 0.04 * sin(t * 41.0 + 2.1)
	var w: float = 0.85 + 0.15 * sin(t * 17.0 + 0.7)
	_place_cone(_outer, OUTER_LEN * p * flick, OUTER_WIDTH * w)
	_place_cone(_core, CORE_LEN * p * (0.92 + 0.08 * sin(t * 31.0)), CORE_WIDTH)
	for k: int in _diamonds.size():
		var d: MeshInstance3D = _diamonds[k]
		var x: float = (k + 1) * DIAMOND_GAP * _radius
		var fade: float = 1.0 - float(k) / float(DIAMONDS)
		d.position = Vector3(-x, 0, 0)
		d.scale = Vector3(1.6, 0.8, 0.8) * _radius * fade * (0.9 + 0.1 * sin(t * 13.0 + k))
	_glow.scale = Vector3.ONE * (0.8 + 0.25 * p * flick)


## 噴射口から後ろへ伸びる円錐（先が細い）
func _cone(width: float, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = 0.5 * width
	c.bottom_radius = 0.0
	c.height = 1.0
	c.radial_segments = 16
	c.rings = 1
	c.cap_top = false
	c.cap_bottom = false
	mi.mesh = c
	mi.material_override = _glow_material(color)
	add_child(mi)
	return mi


## 長さ len、太さ width（半径の倍率）の円錐を、噴射口から -x へ置く
func _place_cone(mi: MeshInstance3D, length: float, width: float) -> void:
	var l: float = maxf(length * _radius, 0.001)
	# 円柱は +y が太い側。+y を +x へ向け（z まわり -90°）、太い側を噴射口（x=0）に合わせて後ろ（-x）へ伸ばす
	var b := Basis(Vector3.BACK, -PI * 0.5) * Basis.from_scale(Vector3(_radius * width, l, _radius * width))
	mi.transform = Transform3D(b, Vector3(-l * 0.5, 0, 0))


## 足し合わせで光る、影なしの材質（炎や光の玉）
func _glow_material(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.no_depth_test = false
	m.albedo_color = color
	return m


## 真ん中が濃く縁が透明な丸の画像（煙と火の粉の粒に使う。1つを使い回す）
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
