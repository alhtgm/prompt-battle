# 蟻型の機体の6本の脚の見た目（物理には関わらない）。脚先を地面に置いたまま体が進み、離れすぎたら踏み出す。
# 歩き方は昆虫と同じ「三脚歩行」：左前・右中・左後ろの組と、右前・左中・右後ろの組が交互に踏み出し、いつも3本で体を支える。
# 脚先は下へ飛ばす光線で地面の高さに合わせる（坂や段差にもある程度沿う）。光線は物理の刻みで飛ばし、描画では使うだけ。
extends Node3D

const RobotBody := preload("res://battle3d/robot_body.gd")
const StageBuilder := preload("res://battle3d/stage_builder.gd")
const PartModels := preload("res://view/arena/part_models.gd")

## 脚の部品のモデル。腿とすねは原点が近い側の関節で +x へ長さ1（すねの先は爪）。付け根の関節は中心が原点で一番長い辺が1
## どれかがなければ、箱と球で仮に描く
const FEMUR_MODEL: String = "res://assets/models/parts/frame_spider_femur.glb"
const TIBIA_MODEL: String = "res://assets/models/parts/frame_spider_tibia.glb"
const COXA_MODEL: String = "res://assets/models/parts/frame_spider_coxa.glb"
## 付け根の関節のモデルの大きさ（一番長い辺）
const COXA_SIZE: float = 0.4

## 脚の付け根（胸の横。モデルに leg_N の目印があればそちらを使う）と、立っているときの脚先の位置（機体から見た位置。前は +x、脚先の y は地面からの高さではなく使わない）
## 前脚は前へ、中脚は横へ、後ろ脚は後ろへ広げる（蟻の脚の向き）
const DEFAULT_HIPS: Array[Vector3] = [
	Vector3(0.55, -0.05, -0.42), Vector3(0.15, -0.05, -0.48), Vector3(-0.25, -0.05, -0.42),
	Vector3(0.55, -0.05, 0.42), Vector3(0.15, -0.05, 0.48), Vector3(-0.25, -0.05, 0.42),
]
const FEET: Array[Vector3] = [
	Vector3(1.75, 0, -1.55), Vector3(0.2, 0, -1.95), Vector3(-1.45, 0, -1.6),
	Vector3(1.75, 0, 1.55), Vector3(0.2, 0, 1.95), Vector3(-1.45, 0, 1.6),
]
## 三脚歩行の組（0：左前・右中・左後ろ、1：右前・左中・右後ろ）
const GROUP: Array[int] = [0, 1, 0, 1, 0, 1]
## 腿（付け根→膝）とすね（膝→脚先）の長さ
const FEMUR: float = 0.95
const TIBIA: float = 1.8
## 脚先（杭）を地面に刺して見せる深さ
const FOOT_SINK: float = 0.08
## 踏み出すまでのずれ（止まっているとき）と、速さ1あたりに足す分
const STEP_DIST: float = 0.45
const STEP_DIST_PER_SPEED: float = 0.05
## 止まっているときに、これ以上ずれていたら脚をそろえ直す
const TIDY_DIST: float = 0.12
const TIDY_SEC: float = 0.25
## 1歩にかかる秒数（遅いとき・速いときの上限と下限）。速いほど細かく速く踏む
const STEP_SEC_SLOW: float = 0.26
const STEP_SEC_FAST: float = 0.11
const STEP_SEC_PER_SPEED: float = 0.02
## 脚を持ち上げる高さ
const LIFT: float = 0.35
const LIFT_PER_SPEED: float = 0.025
## 光線：脚先の真上のこの高さから、この長さだけ下へ
const RAY_UP: float = 1.6
const RAY_LEN: float = 4.2
## 付け根から脚先がこれより離れたら、組に関係なくすぐ踏み出す。さらに離れたら（置き直しなど）その場へ移す
const FORCE_STEP_RATIO: float = 0.98
const SNAP_RATIO: float = 1.5
## 空中やひっくり返ったときに脚を縮める位置（付け根と立ち位置の間）と、そこへ寄る速さ
const TUCK_RATIO: float = 0.6
const TUCK_RATE: float = 8.0

var body: RobotBody
## 脚の付け根（機体から見た位置。並びは FEET と同じ：左前・左中・左後ろ・右前・右中・右後ろ）
var _hips: Array[Vector3] = DEFAULT_HIPS.duplicate()
## 体の見た目（刻みの間をなめらかにつないだ位置と向き）。脚の付け根はこれに付いていく
var body_view: Node3D

## 脚ごとの状態：今の脚先、踏み出し中か、踏み出しの始点と進み具合
var _foot: Array[Vector3] = []
var _stepping: Array[bool] = []
var _from: Array[Vector3] = []
var _t: Array[float] = []
## 光線で求めた、次に置く場所（世界の位置）と、届いたか
var _target: Array[Vector3] = []
var _target_hit: Array[bool] = []
var _last_group: int = 1
var _still_t: float = 0.0
var _started: bool = false

## 腿とすね（モデルを使うときは長さ1・+x 向き、仮の箱のときは長さ1・+y 向き）、膝の球と爪（仮の箱のときだけ）、付け根の関節（モデルのときだけ）
var _femurs: Array[Node3D] = []
var _tibias: Array[Node3D] = []
var _knees: Array[Node3D] = []
var _claws: Array[Node3D] = []
var _coxas: Array[Node3D] = []
## 脚の部品にモデルを使っているか
var uses_models: bool = false


## hips：モデルから読んだ脚の付け根6つ（並びは問わない。左右と前後で並べ直す）。空なら決まった位置を使う
func setup(target: RobotBody, view: Node3D, metal: Color, dark: Color, accent: Color,
		hips: Array[Vector3] = []) -> void:
	body = target
	if hips.size() == 6:
		_hips = sort_hips(hips)
	body_view = view
	top_level = true
	global_transform = Transform3D.IDENTITY
	uses_models = _build_models(accent)
	if not uses_models:
		_build_boxes(metal, dark, accent)
	for i: int in _hips.size():
		_foot.append(Vector3.ZERO)
		_stepping.append(false)
		_from.append(Vector3.ZERO)
		_t.append(0.0)
		_target.append(Vector3.ZERO)
		_target_hit.append(false)


## 腿・すね・付け根の関節をモデルで作る。足りないモデルがあれば何も作らず false
func _build_models(accent: Color) -> bool:
	var parts: Array[Node3D] = []
	for i: int in _hips.size():
		for path: String in [FEMUR_MODEL, TIBIA_MODEL, COXA_MODEL]:
			var m: Node3D = PartModels.instantiate(path)
			if m == null:
				for p: Node3D in parts:
					p.free()
				return false
			PartModels.roughen(m, accent)
			parts.append(m)
	for i: int in _hips.size():
		_femurs.append(parts[i * 3])
		_tibias.append(parts[i * 3 + 1])
		_coxas.append(parts[i * 3 + 2])
		for k: int in 3:
			add_child(parts[i * 3 + k])
	# 付け根の関節は一番長い辺を COXA_SIZE に、中心を原点にそろえる
	var box: AABB = PartModels.bounds(_coxas[0])
	var cs: float = COXA_SIZE / maxf(maxf(box.size.x, box.size.y), maxf(box.size.z, 0.001))
	for c: Node3D in _coxas:
		var inner: Node3D = Node3D.new()
		for ch: Node in c.get_children():
			c.remove_child(ch)
			inner.add_child(ch)
		inner.position = -box.get_center()
		c.add_child(inner)
		c.set_meta("scale", cs)
	return true


## モデルがないときの仮の脚：箱の腿とすね、球の膝、円柱の爪
func _build_boxes(metal: Color, dark: Color, accent: Color) -> void:
	var seg := BoxMesh.new()
	seg.size = Vector3(0.26, 1.0, 0.3)
	var shin := BoxMesh.new()
	shin.size = Vector3(0.18, 1.0, 0.22)
	var joint := SphereMesh.new()
	joint.radius = 0.15
	joint.height = 0.3
	var claw := CylinderMesh.new()
	claw.top_radius = 0.09
	claw.bottom_radius = 0.03
	claw.height = 0.22
	for i: int in _hips.size():
		_femurs.append(_add(seg, metal))
		_tibias.append(_add(shin, metal.darkened(0.15)))
		_knees.append(_add(joint, accent))
		_claws.append(_add(claw, dark))


## 付け根を FEET の並び（左前・左中・左後ろ・右前・右中・右後ろ）にそろえる。左は -z、前は +x
static func sort_hips(hips: Array[Vector3]) -> Array[Vector3]:
	var left: Array[Vector3] = []
	var right: Array[Vector3] = []
	for h: Vector3 in hips:
		if h.z < 0.0:
			left.append(h)
		else:
			right.append(h)
	if left.size() != 3:
		return DEFAULT_HIPS.duplicate()
	var by_front := func(a: Vector3, b: Vector3) -> bool: return a.x > b.x
	left.sort_custom(by_front)
	right.sort_custom(by_front)
	var out: Array[Vector3] = []
	out.append_array(left)
	out.append_array(right)
	return out


## 次に置く場所を光線で求める（物理の刻みの中で空間を読む）。体の速さの分だけ先に置き、踏み出しの間に追い越されないようにする
func _physics_process(_delta: float) -> void:
	if not is_instance_valid(body):
		return
	var xf: Transform3D = body.global_transform
	var space: PhysicsDirectSpaceState3D = body.get_world_3d().direct_space_state
	var v: Vector3 = body.linear_velocity
	var w: Vector3 = body.angular_velocity
	var lead: float = _step_sec() * 0.9
	for i: int in FEET.size():
		var home: Vector3 = _home_point(xf, i)
		var r: Vector3 = home - xf.origin
		var vel: Vector3 = v + w.cross(r)
		vel.y = 0.0
		var p: Vector3 = home + vel * lead
		var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * RAY_UP, p - Vector3.UP * (RAY_LEN - RAY_UP),
			StageBuilder.LAYER_STAGE)
		var hit: Dictionary = space.intersect_ray(q)
		_target_hit[i] = not hit.is_empty()
		_target[i] = hit["position"] if _target_hit[i] else p


func _process(delta: float) -> void:
	if not is_instance_valid(body) or body_view == null:
		return
	var xf: Transform3D = body_view.global_transform
	if not _started:
		_started = true
		for i: int in FEET.size():
			_foot[i] = _aim(xf, i)
	var grounded: bool = body.ground_ratio > 0.0 and body.tilt() < 0.6
	if grounded:
		_walk(xf, delta)
	else:
		_tuck(xf, delta)
	for i: int in FEET.size():
		_draw_leg(xf, i)


func _walk(xf: Transform3D, delta: float) -> void:
	var speed: float = Vector2(body.linear_velocity.x, body.linear_velocity.z).length()
	var turn: float = absf(body.angular_velocity.y)
	var step_dist: float = STEP_DIST + STEP_DIST_PER_SPEED * speed
	var dur: float = _step_sec()
	var reach: float = FEMUR + TIBIA
	# 踏み出し中の脚を進める
	for i: int in FEET.size():
		var hip: Vector3 = xf * _hips[i]
		var aim: Vector3 = _aim(xf, i)
		if _foot[i].distance_to(hip) > reach * SNAP_RATIO:
			_foot[i] = aim  # 置き直したときなど：その場へ移す
			_stepping[i] = false
			continue
		if not _stepping[i]:
			continue
		_t[i] = minf(1.0, _t[i] + delta / dur)
		var k: float = smoothstep(0.0, 1.0, _t[i])
		_foot[i] = _from[i].lerp(aim, k) + Vector3.UP * (LIFT + LIFT_PER_SPEED * speed) * sin(PI * _t[i])
		if _t[i] >= 1.0:
			_stepping[i] = false
	# 止まっている間が続いたら、ずれた脚をそろえ直す
	_still_t = _still_t + delta if speed < 0.4 and turn < 0.3 else 0.0
	# 次に踏み出す組を決める。片方の組が踏み出している間、もう片方は地面に着けたまま（いつも3本で支える）
	var busy: Array[bool] = [false, false]
	var need: Array[float] = [0.0, 0.0]
	for i: int in FEET.size():
		if _stepping[i]:
			busy[GROUP[i]] = true
	for i: int in FEET.size():
		if _stepping[i]:
			continue
		var d: float = _flat_dist(_foot[i], _aim(xf, i))
		var hip: Vector3 = xf * _hips[i]
		if _foot[i].distance_to(hip) > reach * FORCE_STEP_RATIO and not busy[1 - GROUP[i]]:
			_start_step(i)  # 伸びきった脚は、もう片方の組が着いていれば待たずに踏み出す（浮く脚は3本まで）
			busy[GROUP[i]] = true
			continue
		need[GROUP[i]] = maxf(need[GROUP[i]], d)
	if busy[0] or busy[1]:
		return
	var tidy: bool = _still_t > TIDY_SEC
	var g: int = -1
	var ready0: bool = need[0] > step_dist or (tidy and need[0] > TIDY_DIST)
	var ready1: bool = need[1] > step_dist or (tidy and need[1] > TIDY_DIST)
	if ready0 and ready1:
		g = 1 - _last_group  # 両方なら、前に踏んでいないほう（交互にする）
	elif ready0:
		g = 0
	elif ready1:
		g = 1
	if g < 0:
		return
	_last_group = g
	for i: int in FEET.size():
		if GROUP[i] == g and _flat_dist(_foot[i], _aim(xf, i)) > TIDY_DIST * 0.5:
			_start_step(i)


## 空中・ひっくり返ったとき：脚を体の下へ縮める
func _tuck(xf: Transform3D, delta: float) -> void:
	for i: int in FEET.size():
		_stepping[i] = false
		var hip: Vector3 = xf * _hips[i]
		var rest: Vector3 = xf * (FEET[i] + Vector3(0, -0.8, 0))
		var want: Vector3 = hip.lerp(rest, TUCK_RATIO)
		_foot[i] = _foot[i].lerp(want, minf(1.0, TUCK_RATE * delta))


func _start_step(i: int) -> void:
	_stepping[i] = true
	_from[i] = _foot[i]
	_t[i] = 0.0


## 脚先を置きたい場所（光線が床に届かなければ、体の下の立ち位置）
func _aim(xf: Transform3D, i: int) -> Vector3:
	return _target[i] - Vector3.UP * FOOT_SINK if _target_hit[i] else _home_point(xf, i)


## 立っているときの脚先の位置（世界）。体が傾いていても、脚先は体の下の地面あたり
func _home_point(xf: Transform3D, i: int) -> Vector3:
	var p: Vector3 = xf * Vector3(FEET[i].x, 0, FEET[i].z)
	return p - xf.basis.y.normalized() * body.rest_height()


func _step_sec() -> float:
	var speed: float = Vector2(body.linear_velocity.x, body.linear_velocity.z).length()
	return clampf(STEP_SEC_SLOW - STEP_SEC_PER_SPEED * speed, STEP_SEC_FAST, STEP_SEC_SLOW)


## 付け根から脚先へ、膝を上・外へ曲げた2本の骨で脚を描く
func _draw_leg(xf: Transform3D, i: int) -> void:
	var hip: Vector3 = xf * _hips[i]
	var foot: Vector3 = _foot[i]
	var to_foot: Vector3 = foot - hip
	var d: float = clampf(to_foot.length(), 0.05, FEMUR + TIBIA - 0.001)
	var dir: Vector3 = to_foot.normalized() if to_foot.length_squared() > 1e-6 else -xf.basis.y
	if to_foot.length() > FEMUR + TIBIA:
		foot = hip + dir * d  # 届かないときは伸ばしきった所まで
	var side: float = signf(_hips[i].z)
	var pole: Vector3 = xf.basis.y.normalized() * 1.6 + xf.basis.z.normalized() * side
	var bend: Vector3 = pole - dir * pole.dot(dir)
	bend = bend.normalized() if bend.length_squared() > 1e-6 else xf.basis.y.normalized()
	var a: float = (FEMUR * FEMUR - TIBIA * TIBIA + d * d) / (2.0 * d)
	var h: float = sqrt(maxf(0.0, FEMUR * FEMUR - a * a))
	var knee: Vector3 = hip + dir * a + bend * h
	if uses_models:
		_place_model(_femurs[i], hip, knee, bend)
		_place_model(_tibias[i], knee, foot, bend)
		# 付け根の関節は体の上を上にして、脚の出る向き（水平）へ向ける
		var up: Vector3 = xf.basis.y.normalized()
		var out: Vector3 = knee - hip
		out = out - up * out.dot(up)
		if out.length_squared() < 1e-6:
			out = xf.basis.z.normalized() * side
		var cb: Basis = _basis_x(out, up)
		_coxas[i].global_transform = Transform3D(cb * Basis.from_scale(Vector3.ONE * float(_coxas[i].get_meta("scale"))), hip)
		return
	_place(_femurs[i], hip, knee, bend)
	_place(_tibias[i], knee, foot, bend)
	_knees[i].global_position = knee
	_claws[i].global_transform = Transform3D(_basis_along(foot - knee, bend), foot)


## 長さ1・+x 向きのモデルを、p から q へ渡す（太さも長さと同じ倍率で大きくする）。モデルの +y を膝の曲がる側へ向ける
func _place_model(n: Node3D, p: Vector3, q: Vector3, ref: Vector3) -> void:
	var length: float = maxf(p.distance_to(q), 0.01)
	n.global_transform = Transform3D(_basis_x(q - p, ref) * Basis.from_scale(Vector3.ONE * length), p)


## x を dir に向け、y をできるだけ ref に寄せた向き
static func _basis_x(dir: Vector3, ref: Vector3) -> Basis:
	var x: Vector3 = dir.normalized() if dir.length_squared() > 1e-8 else Vector3.RIGHT
	var y: Vector3 = ref - x * ref.dot(x)
	if y.length_squared() < 1e-6:
		y = Vector3.UP - x * x.y
		if y.length_squared() < 1e-6:
			y = Vector3.FORWARD
	y = y.normalized()
	return Basis(x, y, x.cross(y))


## 長さ1・y向きの部品を、p から q へ渡す
func _place(mi: Node3D, p: Vector3, q: Vector3, ref: Vector3) -> void:
	var length: float = maxf(p.distance_to(q), 0.01)
	var b: Basis = _basis_along(q - p, ref)
	b.y *= length
	mi.global_transform = Transform3D(b, (p + q) * 0.5)


## y を dir に向け、x を ref と直角にした向き
static func _basis_along(dir: Vector3, ref: Vector3) -> Basis:
	var y: Vector3 = dir.normalized() if dir.length_squared() > 1e-8 else Vector3.UP
	var x: Vector3 = y.cross(ref)
	if x.length_squared() < 1e-6:
		x = y.cross(Vector3.RIGHT if absf(y.dot(Vector3.RIGHT)) < 0.9 else Vector3.FORWARD)
	x = x.normalized()
	var z: Vector3 = x.cross(y)
	return Basis(x, y, z)


static func _flat_dist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length() + absf(a.y - b.y) * 0.5


func _add(mesh: Mesh, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.55
	m.metallic = 0.35
	mi.material_override = m
	add_child(mi)
	return mi
