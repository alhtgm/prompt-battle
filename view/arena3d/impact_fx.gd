# 3D物理の実験の当たりと爆発の見た目。体当たり・ハンマー・リフター・フックの金属の火花（光の筋と白い閃き）、
# ロケットの爆発（閃光・火の玉・遅れて立ちのぼる黒煙・飛び散る火の粉・広がる衝撃の輪・爆音）、床の砂ぼこり、ロケットを撃った煙。
# どれも一度だけ出して、消えたら片付ける。煙や炎の粒は、ぼかした丸をいつも正面に向けて描く（thruster_fx.gd も使う）。
# 画面だけの見た目で、物理には関わらない。weapon3d_fx_view.gd が呼ぶ。
extends Node3D

const Sfx := preload("res://view/sfx.gd")

const SPARK_HOT := Color(1.0, 0.95, 0.8)
const SPARK_COLOR := Color(1.0, 0.72, 0.3)
const FIRE_COLOR := Color(1.0, 0.5, 0.15)
const SMOKE_COLOR := Color(0.1, 0.095, 0.09)
const PUFF_COLOR := Color(0.55, 0.54, 0.52)
const DUST_COLOR := Color(0.62, 0.56, 0.46)
const RING_COLOR := Color(1.0, 0.7, 0.4)
## 火花：光の強さ・届く距離（m）・光る秒数
const SPARK_LIGHT: float = 3.0
const SPARK_LIGHT_RANGE: float = 3.5
const SPARK_LIGHT_SEC: float = 0.12
## 爆発：閃光の強さ・届く距離（m）・光る秒数、衝撃の輪の広がる大きさ（m）と秒数
const BLAST_LIGHT: float = 9.0
const BLAST_LIGHT_RANGE: float = 10.0
const BLAST_LIGHT_SEC: float = 0.4
const RING_SIZE: float = 5.0
const RING_SEC: float = 0.35
## 音の大きさ（dB）
const CLANK_DB: float = -10.0
const BOOM_DB: float = -4.0

## 煙や炎の粒に貼る、真ん中が濃く外へぼける丸（一度作って使い回す）
static var _dot: GradientTexture2D = null

## 出ている演出：{"node", "t", "life", "light", "energy", "light_sec", "grow": [[mesh, from, to, sec], ...]}
var _bursts: Array[Dictionary] = []


## 金属どうしがぶつかった火花。dir は火花の飛ぶ真ん中の向き、power は強さ（0.2〜1.5 くらい。数・速さ・光・音が増える）
func sparks(pos: Vector3, dir: Vector3, power: float) -> void:
	var b: Dictionary = _burst(pos, dir, 0.7)
	var root: Node3D = b["node"]
	var p: CPUParticles3D = _particles(root, 10 + int(28.0 * power), 0.5, 55.0, 4.0 * (0.6 + power), 10.0 * (0.6 + power),
		ramp([0.0, 0.5, 1.0], [Color(SPARK_HOT, 1.0), Color(SPARK_COLOR, 0.9), Color(1.0, 0.3, 0.05, 0.0)]), streak_mesh(0.2))
	p.gravity = Vector3(0, -12.0, 0)
	p.particle_flag_align_y = true
	_light(b, SPARK_HOT, SPARK_LIGHT * power, SPARK_LIGHT_RANGE, SPARK_LIGHT_SEC)
	_glow_ball(b, SPARK_HOT, 0.1, 0.5 + 0.3 * power, 0.1)
	_sound(root, Sfx.clank(), CLANK_DB + 6.0 * clampf(power - 0.5, -1.0, 1.0))


## 床の砂ぼこり：pos（床の上）から、まわりへ輪になって広がる。power は強さ
func dust(pos: Vector3, power: float) -> void:
	var b: Dictionary = _burst(pos, Vector3.RIGHT, 1.2)  # 入れ物を傾けず、床と平らな輪にする
	var p: CPUParticles3D = _particles(b["node"], 14 + int(16.0 * power), 1.0, 180.0, 2.0 * power + 1.0, 5.0 * power + 1.5,
		ramp([0.0, 0.2, 1.0], [Color(DUST_COLOR, 0.0), Color(DUST_COLOR, 0.5), Color(DUST_COLOR, 0.0)]), soft_mesh(0.8, false))
	p.flatness = 1.0
	p.damping_min = 4.0
	p.damping_max = 6.0
	p.gravity = Vector3(0, 0.4, 0)
	p.scale_amount_curve = grow(0.6, 3.0)


## ロケットの爆発：閃光、白い芯から橙・赤へ変わる火の玉、遅れて立ちのぼる黒煙、飛び散る火の粉、広がる衝撃の輪、爆音
func explosion(pos: Vector3, power: float = 1.0) -> void:
	var b: Dictionary = _burst(pos, Vector3.UP, 2.6)
	var root: Node3D = b["node"]
	_light(b, Color(1.0, 0.75, 0.45), BLAST_LIGHT * power, BLAST_LIGHT_RANGE, BLAST_LIGHT_SEC)
	_glow_ball(b, Color(1.0, 0.85, 0.6), 0.3, 2.0 * power, 0.14)
	var fire: CPUParticles3D = _particles(root, 40, 0.6, 180.0, 2.0, 6.0 * power,
		ramp([0.0, 0.15, 0.5, 0.8, 1.0], [Color(1.0, 0.9, 0.65, 0.7), Color(1.0, 0.65, 0.25, 0.7), Color(FIRE_COLOR, 0.6),
			Color(0.6, 0.08, 0.02, 0.35), Color(0.1, 0.02, 0.0, 0.0)]), soft_mesh(1.5, true))
	fire.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	fire.emission_sphere_radius = 0.4
	fire.damping_min = 6.0
	fire.damping_max = 9.0
	fire.scale_amount_curve = grow(0.5, 2.4)
	# 黒煙：火の玉が明るいうちは薄く、火が引くころに濃くなって立ちのぼる
	var smoke: CPUParticles3D = _particles(root, 26, 2.2, 55.0, 1.5, 3.5,
		ramp([0.0, 0.15, 0.35, 0.7, 1.0], [Color(SMOKE_COLOR, 0.0), Color(SMOKE_COLOR, 0.05), Color(SMOKE_COLOR, 0.6),
			Color(SMOKE_COLOR.lightened(0.25), 0.35), Color(SMOKE_COLOR, 0.0)]), soft_mesh(1.6, false))
	smoke.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	smoke.emission_sphere_radius = 0.6
	smoke.gravity = Vector3(0, 1.6, 0)
	smoke.damping_min = 1.2
	smoke.damping_max = 2.0
	smoke.scale_amount_curve = grow(0.6, 3.2)
	var embers: CPUParticles3D = _particles(root, 34, 1.0, 75.0, 6.0, 13.0 * power,
		ramp([0.0, 0.6, 1.0], [Color(SPARK_HOT, 1.0), Color(SPARK_COLOR, 0.9), Color(1.0, 0.25, 0.05, 0.0)]), streak_mesh(0.2))
	embers.gravity = Vector3(0, -12.0, 0)
	embers.particle_flag_align_y = true
	# 衝撃の輪：床と平らな細い輪が一気に広がって消える
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.46
	torus.outer_radius = 0.5
	torus.rings = 32
	torus.ring_segments = 4
	ring.mesh = torus
	ring.material_override = glow(Color(RING_COLOR, 0.5))
	ring.top_level = true
	root.add_child(ring)
	ring.global_transform = Transform3D(Basis.IDENTITY.scaled(Vector3(1.0, 0.15, 1.0)), pos)
	(b["grow"] as Array).append([ring, 0.4, RING_SIZE * power, RING_SEC])
	_sound(root, Sfx.ko_boom(), BOOM_DB)


## ロケットを撃ったとき：発射口の後ろへ吹く煙と、短い閃き
func puff(pos: Vector3, dir: Vector3) -> void:
	var b: Dictionary = _burst(pos, -dir, 1.4)
	var p: CPUParticles3D = _particles(b["node"], 14, 1.1, 40.0, 1.0, 3.0,
		ramp([0.0, 0.15, 1.0], [Color(PUFF_COLOR, 0.0), Color(PUFF_COLOR, 0.55), Color(PUFF_COLOR, 0.0)]), soft_mesh(0.8, false))
	p.gravity = Vector3(0, 0.8, 0)
	p.damping_min = 2.0
	p.damping_max = 3.0
	p.scale_amount_curve = grow(0.6, 2.4)
	_light(b, FIRE_COLOR, 2.0, 3.0, 0.1)
	_glow_ball(b, Color(1.0, 0.8, 0.5), 0.1, 0.6, 0.08)
	_sound(b["node"], Sfx.flame_ignite(), CLANK_DB)


## ロケットの煙の尾（出し続ける粒、世界に置く）。ロケットの尾に置き、進む向きの後ろ（+z）へ出す
func make_trail() -> CPUParticles3D:
	var p: CPUParticles3D = particle_stream(30, 1.2, 10.0, 0.3, 0.8,
		ramp([0.0, 0.1, 1.0], [Color(PUFF_COLOR, 0.0), Color(PUFF_COLOR, 0.5), Color(PUFF_COLOR, 0.0)]), soft_mesh(0.5, false))
	p.direction = Vector3.BACK
	p.gravity = Vector3(0, 0.6, 0)
	p.scale_amount_curve = grow(0.6, 3.0)
	return p


## 引きずられる機体の足もとの火花（出し続ける粒、世界に置く）。上を真ん中に広がって落ちる
func make_drag_sparks() -> CPUParticles3D:
	var p: CPUParticles3D = particle_stream(40, 0.45, 60.0, 3.0, 7.0,
		ramp([0.0, 0.5, 1.0], [Color(SPARK_HOT, 1.0), Color(SPARK_COLOR, 0.9), Color(1.0, 0.3, 0.05, 0.0)]), streak_mesh(0.2))
	p.direction = Vector3.UP
	p.gravity = Vector3(0, -12.0, 0)
	p.particle_flag_align_y = true
	return p


## 外した粒（ロケットの煙の尾など）を預かり、sec 秒たったら片付ける。粒は出し終えたものが消えるまで残る
func keep(node: Node3D, sec: float) -> void:
	_bursts.append({"node": node, "t": 0.0, "life": sec, "light": null, "energy": 0.0, "light_sec": 1.0, "grow": []})


## 出ている演出の数（テストと確認用）
func count() -> int:
	return _bursts.size()


func _process(delta: float) -> void:
	for k: int in range(_bursts.size() - 1, -1, -1):
		var b: Dictionary = _bursts[k]
		b["t"] = float(b["t"]) + delta
		var t: float = b["t"]
		if t >= float(b["life"]):
			(b["node"] as Node3D).queue_free()
			_bursts.remove_at(k)
			continue
		var light: OmniLight3D = b["light"]
		if light != null:
			var u: float = clampf(1.0 - t / float(b["light_sec"]), 0.0, 1.0)
			light.light_energy = float(b["energy"]) * u * u
		for g: Array in b["grow"]:
			var mi: MeshInstance3D = g[0]
			var v: float = clampf(t / float(g[3]), 0.0, 1.0)
			mi.visible = v < 1.0
			var s: float = lerpf(float(g[1]), float(g[2]), sqrt(v))
			# 衝撃の輪（top_level）は床と平らなまま広げる。光の玉はそのままふくらむ
			mi.scale = Vector3(s, 0.15 * s, s) if mi.top_level else Vector3.ONE * s
			(mi.material_override as StandardMaterial3D).albedo_color.a = (1.0 - v) * 0.8


# ---- 部品（thruster_fx.gd も使う） ----

## 煙・炎・砂ぼこりの粒の形：いつも正面を向く板に、ぼかした丸を貼る。additive なら光を足し合わせる
static func soft_mesh(size: float, additive: bool) -> QuadMesh:
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	var m: StandardMaterial3D = _particle_material(additive)
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	# 粒の大きさ（scale_amount_curve）を効かせる。出す前の粒は大きさ0なので、これがないと黒い板が残る
	m.billboard_keep_scale = true
	m.albedo_texture = _soft_dot()
	q.material = m
	return q


## 火花の筋：細長い棒を光らせる（粒の y を進む向きにそろえて使う）
static func streak_mesh(length: float) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = Vector3(0.025, length, 0.025)
	b.material = _particle_material(true)
	return b


static func grow(from: float, to: float) -> Curve:
	var c := Curve.new()
	c.max_value = maxf(1.0, to)
	c.add_point(Vector2(0, from))
	c.add_point(Vector2(1, to))
	return c


static func ramp(offsets: Array, colors: Array) -> Gradient:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array(offsets)
	g.colors = PackedColorArray(colors)
	return g


## 光を足し合わせる、影のつかない色
static func glow(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = col
	return m


## dir を x にした向き（y はなるべく上）
static func basis_along(dir: Vector3) -> Basis:
	var side: Vector3 = dir.cross(Vector3.UP)
	if side.length() < 0.001:
		side = dir.cross(Vector3.FORWARD)
	side = side.normalized()
	var up: Vector3 = side.cross(dir).normalized()
	return Basis(dir, up, dir.cross(up))


static func _particle_material(additive: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if additive:
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.vertex_color_use_as_albedo = true
	return m


static func _soft_dot() -> GradientTexture2D:
	if _dot == null:
		_dot = GradientTexture2D.new()
		_dot.gradient = ramp([0.0, 0.35, 1.0], [Color(1, 1, 1, 1), Color(1, 1, 1, 0.6), Color(1, 1, 1, 0)])
		_dot.fill = GradientTexture2D.FILL_RADIAL
		_dot.fill_from = Vector2(0.5, 0.5)
		_dot.fill_to = Vector2(1.0, 0.5)
		_dot.width = 64
		_dot.height = 64
	return _dot


## 演出1つの入れ物を pos に置く（x を dir へ向ける）。life 秒で片付ける
func _burst(pos: Vector3, dir: Vector3, life: float) -> Dictionary:
	var root := Node3D.new()
	add_child(root)
	var d: Vector3 = dir.normalized() if dir.length_squared() > 1e-6 else Vector3.UP
	root.global_transform = Transform3D(basis_along(d), pos)
	var b: Dictionary = {"node": root, "t": 0.0, "life": life, "light": null, "energy": 0.0, "light_sec": 1.0, "grow": []}
	_bursts.append(b)
	return b


## 一度だけ全部を出す粒（世界に置く）。向きは入れ物の +x
func _particles(root: Node3D, amount: int, life: float, spread: float, vmin: float, vmax: float, colors: Gradient,
		mesh: Mesh) -> CPUParticles3D:
	var p: CPUParticles3D = particle_stream(amount, life, spread, vmin, vmax, colors, mesh)
	p.one_shot = true
	p.explosiveness = 0.95
	p.direction = Vector3.RIGHT
	root.add_child(p)
	p.emitting = true
	return p


## 出し続ける粒（世界に置く。まだどこにも付けない）。emitting は使う側が入れる
static func particle_stream(amount: int, life: float, spread: float, vmin: float, vmax: float, colors: Gradient,
		mesh: Mesh) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.emitting = false
	p.local_coords = false
	p.amount = maxi(1, amount)
	p.lifetime = life
	p.spread = spread
	p.initial_velocity_min = vmin
	p.initial_velocity_max = vmax
	p.gravity = Vector3.ZERO
	p.color_ramp = colors
	p.mesh = mesh
	return p


func _light(b: Dictionary, color: Color, energy: float, range_m: float, sec: float) -> void:
	var l := OmniLight3D.new()
	l.light_color = color
	l.omni_range = range_m
	l.light_energy = energy
	l.shadow_enabled = false
	(b["node"] as Node3D).add_child(l)
	b["light"] = l
	b["energy"] = energy
	b["light_sec"] = sec


## 一瞬ふくらんで消える光の玉
func _glow_ball(b: Dictionary, color: Color, from: float, to: float, sec: float) -> void:
	var mi := MeshInstance3D.new()
	var sp := SphereMesh.new()
	sp.radius = 0.5
	sp.height = 1.0
	sp.radial_segments = 12
	sp.rings = 6
	mi.mesh = sp
	mi.material_override = glow(Color(color, 0.8))
	mi.scale = Vector3.ONE * from
	(b["node"] as Node3D).add_child(mi)
	(b["grow"] as Array).append([mi, from, to, sec])


func _sound(root: Node3D, stream: AudioStream, db: float) -> void:
	var a := AudioStreamPlayer3D.new()
	a.stream = stream
	a.volume_db = db
	a.unit_size = 12.0
	root.add_child(a)
	a.play()
