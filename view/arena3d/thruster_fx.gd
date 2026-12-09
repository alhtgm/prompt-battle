# 3D物理の実験の噴射の見た目（ジェットパックかブースターの噴射口1つ分）。白い芯と橙の炎の円すいが揺れ、炎の粒・飛び散る火花・
# 後ろに残る煙・揺れる光・轟音を出す。噴かし始めは炎が伸び、止めると縮む。床が近いと、噴射の当たる所から砂ぼこりが広がる。
# 粒は世界に置くので、動くと煙や火花が後ろへ流れる。粒の形と色の作り方は impact_fx.gd と同じものを使う。
# 画面だけの見た目で、物理には関わらない。robot3d_view.gd が毎フレーム update() を呼ぶ。
extends Node3D

const Sfx := preload("res://view/sfx.gd")
const ImpactFx := preload("res://view/arena3d/impact_fx.gd")

## 芯（白っぽい青）・炎（橙）・火花（黄）・煙（灰）・砂ぼこり（土色）・光の色
const CORE_COLOR := Color(0.8, 0.88, 1.0)
const FLAME_COLOR := Color(1.0, 0.5, 0.12)
const SPARK_COLOR := Color(1.0, 0.82, 0.45)
const SMOKE_COLOR := Color(0.5, 0.49, 0.47)
const DUST_COLOR := Color(0.62, 0.56, 0.46)
const LIGHT_COLOR := Color(1.0, 0.55, 0.22)
## 噴かし始めて炎が伸びきるまで・止めて縮みきるまでの秒数
const SPOOL_UP_SEC: float = 0.12
const SPOOL_DOWN_SEC: float = 0.25
## 噴射の先の床がこの距離（m）より近いと砂ぼこりを出す（床を探すのは robot3d_view.gd の物理の刻み）
const DUST_RANGE: float = 3.2
## 光の強さ（揺れの真ん中）と届く距離（m）
const LIGHT_ENERGY: float = 2.4
const LIGHT_RANGE: float = 4.5
## 轟音の大きさ（dB）
const ROAR_DB: float = -14.0

## 噴射の強さ 0〜1（噴かし始めと止めたあとの伸び縮み。テストと確認用）
var throttle: float = 0.0
## 砂ぼこりを出しているか（テストと確認用）
var dusting: bool = false
var _core: Node3D
var _outer: Node3D
var _diamonds: Array[MeshInstance3D] = []
var _flame: CPUParticles3D
var _sparks: CPUParticles3D
var _smoke: CPUParticles3D
var _dust: CPUParticles3D
var _light: OmniLight3D
var _roar: AudioStreamPlayer3D
var _clock: float = 0.0


## radius は噴射口の半径、length は炎の長さ（m）。diamonds は芯に明るい輪を並べるか（ブースターの強い噴射）、
## with_light は光と轟音を付けるか（重いので、並んだ噴射口の1つだけに付ける）、pitch は轟音の高さ
func setup(radius: float, length: float, diamonds: bool, with_light: bool, pitch: float = 1.0) -> void:
	_clock = float(get_instance_id() % 97)  # 噴射口ごとに揺れをずらす（乱数は使わない）
	_outer = _cone(radius * 1.05, length, ImpactFx.glow(Color(FLAME_COLOR, 0.55)))
	_core = _cone(radius * 0.6, length * 0.5, ImpactFx.glow(Color(CORE_COLOR, 0.9)))
	if diamonds:
		for k: int in 3:
			var d := MeshInstance3D.new()
			var sp := SphereMesh.new()
			sp.radius = radius * (0.42 - 0.08 * k)
			sp.height = sp.radius * 1.4
			sp.radial_segments = 8
			sp.rings = 4
			d.mesh = sp
			d.material_override = ImpactFx.glow(Color(1.0, 0.92, 0.75, 0.8))
			d.position = Vector3(length * (0.18 + 0.17 * k), 0, 0)
			d.rotation = Vector3(0, 0, PI * 0.5)
			add_child(d)
			_diamonds.append(d)
	var speed: float = length / 0.16
	# 炎の粒：白っぽい黄 → 橙 → 赤 → 消える
	_flame = _particles(28, 0.16, 6.0, speed * 0.8, speed * 1.1,
		ImpactFx.ramp([0.0, 0.3, 0.7, 1.0], [Color(1.0, 0.85, 0.55, 0.9), Color(FLAME_COLOR, 0.75), Color(0.8, 0.12, 0.04, 0.4),
			Color(0.2, 0.03, 0.0, 0.0)]), ImpactFx.soft_mesh(radius * 2.2, true))
	_flame.scale_amount_curve = ImpactFx.grow(0.6, 1.8)
	# 火花：細い光の筋が飛び散り、重さで落ちる
	_sparks = _particles(16, 0.55, 28.0, speed * 0.35, speed * 0.7,
		ImpactFx.ramp([0.0, 0.6, 1.0], [Color(1.0, 0.95, 0.8, 1.0), Color(SPARK_COLOR, 0.9), Color(1.0, 0.35, 0.05, 0.0)]),
		ImpactFx.streak_mesh(0.16))
	_sparks.gravity = Vector3(0, -9.8, 0)
	_sparks.particle_flag_align_y = true
	# 煙：炎の先から出て、ふくらみながらゆっくり上る
	_smoke = _particles(22, 1.5, 14.0, speed * 0.12, speed * 0.2,
		ImpactFx.ramp([0.0, 0.2, 1.0], [Color(SMOKE_COLOR, 0.0), Color(SMOKE_COLOR, 0.4), Color(SMOKE_COLOR, 0.0)]),
		ImpactFx.soft_mesh(radius * 2.6, false))
	_smoke.position = Vector3(length * 0.8, 0, 0)
	_smoke.gravity = Vector3(0, 1.4, 0)
	_smoke.damping_min = 2.0
	_smoke.damping_max = 3.0
	_smoke.scale_amount_curve = ImpactFx.grow(0.6, 3.2)
	# 砂ぼこり：噴射の当たる床から、まわりへ輪になって広がる（床の上に置くので、機体の向きには付いていかない）
	_dust = _particles(30, 0.9, 180.0, 3.0, 6.0,
		ImpactFx.ramp([0.0, 0.25, 1.0], [Color(DUST_COLOR, 0.0), Color(DUST_COLOR, 0.5), Color(DUST_COLOR, 0.0)]),
		ImpactFx.soft_mesh(0.6, false))
	_dust.top_level = true
	_dust.flatness = 1.0  # 向き +x のまま全方位へ広げ、flatness で床と平らな輪にする
	_dust.damping_min = 4.0
	_dust.damping_max = 6.0
	_dust.gravity = Vector3(0, 0.5, 0)
	_dust.scale_amount_curve = ImpactFx.grow(0.5, 2.6)
	if with_light:
		_light = OmniLight3D.new()
		_light.light_color = LIGHT_COLOR
		_light.omni_range = LIGHT_RANGE
		_light.light_energy = 0.0
		_light.shadow_enabled = false
		_light.position = Vector3(length * 0.4, 0, 0)
		add_child(_light)
		_roar = AudioStreamPlayer3D.new()
		_roar.stream = Sfx.flame_roar()
		_roar.volume_db = ROAR_DB
		_roar.pitch_scale = pitch
		_roar.unit_size = 10.0
		add_child(_roar)
	_set_visible(false)


## on は噴かしているか、exit は噴射口の出口、dir は噴く向き（どちらも世界の座標）。
## ground は噴射の当たる床の位置（DUST_RANGE より近いとき。なければ null）で、あれば砂ぼこりを出す
func update(on: bool, exit: Vector3, dir: Vector3, delta: float, ground: Variant = null) -> void:
	_clock += delta
	var d: Vector3 = dir.normalized() if dir.length_squared() > 1e-6 else Vector3.DOWN
	global_transform = Transform3D(ImpactFx.basis_along(d), exit)
	var rate: float = delta / (SPOOL_UP_SEC if on else SPOOL_DOWN_SEC)
	throttle = clampf(throttle + (rate if on else -rate), 0.0, 1.0)
	var shown: bool = throttle > 0.01
	_set_visible(shown)
	if shown:
		var flicker: float = 0.85 + 0.15 * sin(_clock * 53.0) * sin(_clock * 31.0)
		var w: float = 0.75 + 0.25 * throttle
		_outer.scale = Vector3(throttle * flicker, w, w)
		_core.scale = Vector3(throttle * (0.9 + 0.1 * sin(_clock * 71.0)), w, w)
		for k: int in _diamonds.size():
			_diamonds[k].scale = Vector3.ONE * throttle * (0.8 + 0.2 * sin(_clock * 40.0 + k))
	# 砂ぼこり：噴射の先に床があれば、そこから広がる。床に当たっている間は、煙の代わりに砂ぼこりを出す（煙が床に埋まらないように）
	dusting = on and ground is Vector3
	if dusting:
		_dust.global_transform = Transform3D(Basis.IDENTITY, (ground as Vector3) + Vector3.UP * 0.1)
	_dust.emitting = dusting
	var firing: bool = on and throttle > 0.5
	_flame.emitting = firing
	_sparks.emitting = firing
	_smoke.emitting = on and not dusting
	if _light != null:
		_light.light_energy = LIGHT_ENERGY * throttle * (0.75 + 0.25 * sin(_clock * 29.0) * sin(_clock * 17.0))
	if _roar != null and _roar.is_inside_tree():
		if on and not _roar.playing:
			_roar.play()
		elif not on and _roar.playing:
			_roar.stop()


func _set_visible(on: bool) -> void:
	_outer.visible = on
	_core.visible = on
	for d: MeshInstance3D in _diamonds:
		d.visible = on


## 先を +x へ向けた円すい。根元が入れ物の原点なので、入れ物の x の倍率で根元から伸び縮みする
func _cone(radius: float, length: float, mat: Material) -> Node3D:
	var m := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = 0.0
	c.bottom_radius = radius
	c.height = length
	c.radial_segments = 12
	c.rings = 1
	m.mesh = c
	m.material_override = mat
	m.rotation = Vector3(0, 0, -PI * 0.5)  # 円すいの先（+y）を +x へ
	m.position = Vector3(length * 0.5, 0, 0)
	var holder := Node3D.new()
	holder.add_child(m)
	add_child(holder)
	return holder


## 出し続ける粒（世界に置く）。向きは +x、spread は広がり（度）
func _particles(amount: int, life: float, spread: float, vmin: float, vmax: float, colors: Gradient, mesh: Mesh) -> CPUParticles3D:
	var p: CPUParticles3D = ImpactFx.particle_stream(amount, life, spread, vmin, vmax, colors, mesh)
	p.direction = Vector3.RIGHT
	add_child(p)
	return p
