# 人型メカのエフェクトの部品箱（見た目だけ）。閃光・火花・エネルギーの粒・煙・衝撃波の輪・一瞬の照明を、置いた所で出して自分で消す。
# 当たりの演出は「白く熱い一瞬の閃光 → 飛び散る火花と光の粒・広がる輪 → ゆっくり残る煙」の順に重ね、明るい光ほど手前・短く、暗い煙ほど奥・長くする。
extends Node3D

const FLARE_SHADER := preload("res://view/shaders/fx/fx_flare.gdshader")
const SPARK_SHADER := preload("res://view/shaders/fx/fx_spark.gdshader")
const SMOKE_SHADER := preload("res://view/shaders/fx/fx_smoke.gdshader")
const RING_SHADER := preload("res://view/shaders/fx/fx_ring.gdshader")

## エネルギー（剣・ビーム）の色と、金属が焼けて飛ぶ火花の色
const ENERGY_COLOR := Color(0.3, 0.82, 1.0)
const METAL_COLOR := Color(1.0, 0.55, 0.18)
const HOT_WHITE := Color(1.0, 0.97, 0.9)

## 当たりの演出の大きさ（size 1 のとき）：閃光（m）、残る光の輪郭の大きさ、火花の数と速さ（m/s）、煙の数と大きさ（m）、輪の大きさ（m）、照明
const IMPACT_FLASH: float = 1.1
const IMPACT_HALO: float = 1.7
const METAL_SPARKS: int = 26
const METAL_SPEED := Vector2(6.0, 16.0)
const ENERGY_MOTES: int = 18
const ENERGY_SPEED := Vector2(3.0, 9.0)
const SMOKE_PUFFS: int = 6
const SMOKE_SIZE := Vector2(0.9, 1.7)
const RING_SIZE: float = 2.2
const LIGHT_ENERGY: float = 3.5
const LIGHT_RANGE: float = 6.0
## 近い所（m）・短い間（秒）に重なった当たりは、閃光・輪・照明を1つにまとめる（何発も同時に当たって真っ白にならないように）
const MERGE_DIST: float = 1.2
const MERGE_SEC: float = 0.22

## 当たりの光の色（暴走モードでは赤にする）
var energy_color: Color = ENERGY_COLOR
## 時間で消すもの：[ノード, 経った時間, 残る時間, 種類（"free" "ring" "light"）, 始めの値]
var _timed: Array = []
## 作った材質と形（種類ごとに1つを使い回す）
var _mats: Dictionary = {}
var _meshes: Dictionary = {}
## 最近出した当たり：[位置, 経った時間]
var _recent: Array = []


## 当たった所の演出一式。normal は飛び散る向き（当たった面の外向き・振った向き）、size は大きさの倍率
func impact(pos: Vector3, normal: Vector3, size: float = 1.0, metal: bool = true) -> void:
	var n: Vector3 = normal.normalized() if normal.length_squared() > 1e-6 else Vector3.UP
	var merged: bool = false
	for r: Array in _recent:
		if (r[0] as Vector3).distance_to(pos) < MERGE_DIST * size:
			merged = true
			break
	if not merged:
		_recent.append([pos, 0.0])
		flash(pos, IMPACT_FLASH * size, energy_color, 0.16, 6.0)
		flash(pos, IMPACT_HALO * size, energy_color, 0.32, 0.0)
		ring(pos, n, RING_SIZE * size, 0.3, energy_color)
		light(pos + n * 0.5, energy_color.lerp(HOT_WHITE, 0.5), LIGHT_ENERGY * size, LIGHT_RANGE * size, 0.22)
	if metal:
		sparks(pos, n, roundi(METAL_SPARKS * size), METAL_SPEED * sqrt(size), METAL_COLOR, 0.55, 70.0, 14.0, 0.05, 0.55)
	sparks(pos, n, roundi(ENERGY_MOTES * size), ENERGY_SPEED * sqrt(size), energy_color, 0.38, 90.0, 0.0, 0.04, 0.3, 5.0)
	smoke(pos, roundi(SMOKE_PUFFS * size * (0.5 if merged else 1.0)), SMOKE_SIZE * size, 1.2)


## 一瞬の閃光（カメラを向く光の板）。rays は光の筋の本数（0 で丸い光だけ）
func flash(pos: Vector3, size: float, tint: Color, life: float, rays: float = 4.0) -> void:
	var p: CPUParticles3D = _particles(_quad(), _flare_mat(tint, rays), 1, life, pos)
	p.gravity = Vector3.ZERO
	p.initial_velocity_min = 0.0
	p.initial_velocity_max = 0.0
	p.scale_amount_min = size
	p.scale_amount_max = size
	p.scale_amount_curve = _curve([Vector2(0.0, 0.35), Vector2(0.15, 1.0), Vector2(1.0, 0.0)])
	p.color_ramp = _ramp([Color(1, 1, 1, 1), Color(1, 1, 1, 0.8), Color(1, 1, 1, 0)], [0.0, 0.3, 1.0])
	p.emitting = true


## 飛び散る火花。dir のまわり spread 度に、speed（最小・最大 m/s）で。gravity は下向きの重さ（m/s²）、width・length は火花の太さと長さ（m）
func sparks(pos: Vector3, dir: Vector3, count: int, speed: Vector2, color: Color, life: float, spread: float,
		gravity: float, width: float, length: float, damping: float = 1.0) -> void:
	if count <= 0:
		return
	var p: CPUParticles3D = _particles(_spark_mesh(width, length), _mat("spark", SPARK_SHADER), count, life, pos)
	p.direction = dir
	p.spread = spread
	p.initial_velocity_min = speed.x
	p.initial_velocity_max = speed.y
	p.gravity = Vector3.DOWN * gravity
	p.damping_min = damping
	p.damping_max = damping * 2.0
	p.particle_flag_align_y = true
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.2
	p.scale_amount_curve = _curve([Vector2(0.0, 1.0), Vector2(1.0, 0.15)])
	p.lifetime_randomness = 0.5
	p.color_ramp = _ramp([HOT_WHITE, color, Color(color.r * 0.6, color.g * 0.3, color.b * 0.3, 0.0)], [0.0, 0.25, 1.0])
	p.emitting = true


## 煙・砂ぼこり：ゆっくりふくらんで上がり、薄くなって消える
func smoke(pos: Vector3, count: int, size: Vector2, life: float, tint: Color = Color(1, 1, 1)) -> void:
	if count <= 0:
		return
	var p: CPUParticles3D = _particles(_quad(), _mat("smoke", SMOKE_SHADER), count, life, pos)
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = size.x * 0.3
	p.direction = Vector3.UP
	p.spread = 180.0
	p.initial_velocity_min = 0.4
	p.initial_velocity_max = 1.6
	p.gravity = Vector3.UP * 0.6
	p.damping_min = 1.0
	p.damping_max = 2.0
	p.scale_amount_min = size.x
	p.scale_amount_max = size.y
	p.scale_amount_curve = _curve([Vector2(0.0, 0.4), Vector2(0.4, 0.85), Vector2(1.0, 1.25)])
	p.lifetime_randomness = 0.35
	p.color_ramp = _ramp([Color(tint, 0.0), Color(tint, 0.55), Color(tint, 0.0)], [0.0, 0.12, 1.0])
	p.emitting = true


## 足元から周りへ吹く砂ぼこりの風（風車回転）。pos を中心に半径 radius の輪から、地面に沿って外へ広がって薄れる
func dust_ring(pos: Vector3, radius: float, count: int, tint: Color = Color(0.82, 0.78, 0.7)) -> void:
	if count <= 0:
		return
	var p: CPUParticles3D = _particles(_quad(), _mat("smoke", SMOKE_SHADER), count, 0.9, pos)
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	p.emission_ring_axis = Vector3.UP
	p.emission_ring_radius = radius
	p.emission_ring_inner_radius = radius * 0.6
	p.emission_ring_height = 0.1
	p.direction = Vector3(1.0, 0.15, 0.0)
	p.spread = 180.0
	p.flatness = 0.9
	p.initial_velocity_min = 2.5
	p.initial_velocity_max = 5.0
	p.damping_min = 3.0
	p.damping_max = 5.0
	p.gravity = Vector3.UP * 0.3
	p.scale_amount_min = 0.5
	p.scale_amount_max = 0.9
	p.scale_amount_curve = _curve([Vector2(0.0, 0.5), Vector2(0.4, 1.0), Vector2(1.0, 1.4)])
	p.color_ramp = _ramp([Color(tint, 0.0), Color(tint, 0.4), Color(tint, 0.0)], [0.0, 0.15, 1.0])
	p.emitting = true


## 衝撃波の輪：normal を向いた面で広がる
func ring(pos: Vector3, normal: Vector3, size: float, life: float, tint: Color) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = _quad()
	var m := ShaderMaterial.new()
	m.shader = RING_SHADER
	m.set_shader_parameter("tint", tint)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.top_level = true
	add_child(mi)
	var n: Vector3 = normal.normalized()
	var ref: Vector3 = Vector3.UP if absf(n.y) < 0.9 else Vector3.RIGHT
	var x: Vector3 = ref.cross(n).normalized()
	var y: Vector3 = n.cross(x)
	# 板（QuadMesh）は xy 面で +z を向くので、z を normal に合わせる
	mi.global_transform = Transform3D(Basis(x * size, y * size, n), pos)
	_timed.append([mi, 0.0, life, "ring", 0.0])


## 一瞬の照明（周りの機体や床を照らす）。だんだん暗くなって消える
func light(pos: Vector3, color: Color, energy: float, light_range: float, life: float) -> void:
	var l := OmniLight3D.new()
	l.light_color = color
	l.light_energy = energy
	l.omni_range = light_range
	l.omni_attenuation = 1.6
	l.shadow_enabled = false
	l.top_level = true
	add_child(l)
	l.global_position = pos
	_timed.append([l, 0.0, life, "light", energy])


## 出ている演出の数（テスト用）
func active_count() -> int:
	return _timed.size()


func _process(delta: float) -> void:
	for i: int in range(_recent.size() - 1, -1, -1):
		_recent[i][1] = float(_recent[i][1]) + delta
		if float(_recent[i][1]) > MERGE_SEC:
			_recent.remove_at(i)
	for i: int in range(_timed.size() - 1, -1, -1):
		var e: Array = _timed[i]
		var node: Node = e[0]
		e[1] = float(e[1]) + delta
		var k: float = float(e[1]) / float(e[2])
		if k >= 1.0 or not is_instance_valid(node):
			if is_instance_valid(node):
				node.queue_free()
			_timed.remove_at(i)
			continue
		match e[3]:
			"ring":
				((node as MeshInstance3D).material_override as ShaderMaterial).set_shader_parameter("progress", k)
			"light":
				(node as OmniLight3D).light_energy = float(e[4]) * (1.0 - k) * (1.0 - k)


## 一度に出す粒。位置は世界の座標のまま動く（出したノードが動いても残る）
func _particles(mesh: Mesh, mat: Material, amount: int, life: float, pos: Vector3) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.mesh = mesh
	p.material_override = mat
	p.amount = maxi(1, amount)
	p.lifetime = life
	p.one_shot = true
	p.explosiveness = 1.0
	p.local_coords = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.top_level = true
	p.emitting = false
	add_child(p)
	p.global_position = pos
	_timed.append([p, 0.0, life * 1.6 + 0.1, "free", 0.0])
	return p


func _quad() -> QuadMesh:
	if not _meshes.has("quad"):
		var q := QuadMesh.new()
		q.size = Vector2.ONE
		_meshes["quad"] = q
	return _meshes["quad"]


func _spark_mesh(width: float, length: float) -> QuadMesh:
	var key: String = "spark_%.3f_%.3f" % [width, length]
	if not _meshes.has(key):
		var q := QuadMesh.new()
		q.size = Vector2(width, length)
		# 粒の位置が火花の先になるよう、板を後ろ（-y）へずらす
		q.center_offset = Vector3(0.0, -length * 0.5, 0.0)
		_meshes[key] = q
	return _meshes[key]


func _mat(key: String, shader: Shader) -> ShaderMaterial:
	if not _mats.has(key):
		var m := ShaderMaterial.new()
		m.shader = shader
		_mats[key] = m
	return _mats[key]


func _flare_mat(tint: Color, rays: float) -> ShaderMaterial:
	var key: String = "flare_%s_%.0f" % [tint.to_html(false), rays]
	if not _mats.has(key):
		var m := ShaderMaterial.new()
		m.shader = FLARE_SHADER
		m.set_shader_parameter("tint", tint)
		m.set_shader_parameter("rays", rays)
		m.set_shader_parameter("halo", 1.0 if rays > 0.0 else 0.6)
		_mats[key] = m
	return _mats[key]


static func _curve(points: Array[Vector2]) -> Curve:
	var c := Curve.new()
	c.max_value = 2.0
	for pt: Vector2 in points:
		c.add_point(pt)
	return c


static func _ramp(colors: Array[Color], offsets: Array[float]) -> Gradient:
	var g := Gradient.new()
	g.colors = PackedColorArray(colors)
	g.offsets = PackedFloat32Array(offsets)
	return g
