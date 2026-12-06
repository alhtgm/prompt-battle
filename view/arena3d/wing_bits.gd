# 人型メカの背中の羽根（ビット）。合図で翼から飛び立ち、相手のまわりを回りながらビームを撃ち、時間が来たら翼へ戻る。
# 見た目だけ（試合の結果は変えない）。羽根の待機の位置は、翼の骨に付けた取り付け台の空（Mount_*）。相手の位置は読むだけ。
extends Node3D

const PartModels := preload("res://view/arena/part_models.gd")

## 羽根 1 枚のモデル（art_source/wing_bits）。原点が根元、先端が -z、先端の空 Muzzle_Point からビームを撃つ
const BIT_PATH: String = "res://assets/models/mecha/wing_bit.glb"
## 攻撃する長さ・戻ってから次に飛ばせるまでの待ち（秒）
const ATTACK_SEC: float = 6.0
const COOLDOWN_SEC: float = 4.0
## 飛び立つとき、まず翼から後ろ・上へ離れる時間（秒）と距離（m）
const DEPLOY_SEC: float = 0.35
const DEPLOY_BACK: float = 1.2
const DEPLOY_UP: float = 0.6
## 相手のまわりを回る半径・高さ（m）、回る速さ（ラジアン/秒）、上下・半径の揺れ（m）
const ORBIT_RADIUS: float = 4.2
const ORBIT_HEIGHT: float = 3.0
const ORBIT_SPEED: float = 0.9
const ORBIT_WAVE: float = 0.6
## 位置と向きが目標に寄る速さ（1秒あたり）。戻るときは速く
const FLY_RATE: float = 3.2
const RETURN_RATE: float = 5.0
const TURN_RATE: float = 6.0
## この距離まで寄ったら、戻った（翼に付いた）とみなす（m）
const DOCK_DIST: float = 0.05
## 撃つ間隔（秒）、撃てる位置とみなす目標からの距離（m）
const FIRE_INTERVAL: float = 1.1
const FIRE_READY_DIST: float = 1.6
## ビーム：残る時間（秒）、外側の光と芯の太さ（m）
const BEAM_SEC: float = 0.28
const BEAM_WIDTH: float = 0.11
const BEAM_CORE: float = 0.035
## 当たった所の光：残る時間（秒）と最大の大きさ（m）
const IMPACT_SEC: float = 0.35
const IMPACT_SIZE: float = 1.1
## 噴射の炎の長さ（m）
const FLAME_LEN: float = 0.5
const BEAM_COLOR := Color(0.25, 0.8, 1.0, 0.65)
const CORE_COLOR := Color(0.85, 0.97, 1.0, 1.0)

enum State { DOCKED, OUT, RETURN }

## ビームが当たったとき（当たった位置）
signal beam_hit(pos: Vector3)


## 羽根 1 枚
class Bit:
	var node: Node3D
	var mount: Node3D
	var muzzle: Node3D
	var flame: MeshInstance3D
	## 翼に付いているときの大きさ（飛んでいる間も同じ大きさにする）
	var size: Vector3 = Vector3.ONE
	## 回る位置のずれ（ラジアン）と、次に撃つまでの時間
	var phase: float = 0.0
	var fire_t: float = 0.0


var bits: Array[Bit] = []
var state: int = State.DOCKED
## 攻撃する相手（見た目のノード）
var target: Node3D
## 撃ったビームの数（テスト用）
var beams_fired: int = 0
var _t: float = 0.0
var _cool: float = 0.0
var _time: float = 0.0
## 出ている光（[ノード, 経った時間, 残る時間, 種類, 太さ]）
var _fx: Array = []
var _beam_mesh: CylinderMesh
var _beam_mat: StandardMaterial3D
var _core_mat: StandardMaterial3D
var _flash_mesh: SphereMesh


## 取り付け台の空ごとに羽根を作る。モデルが読めなければ何も作らない
func setup(mounts: Array[Node3D]) -> void:
	_make_fx_resources()
	for k: int in mounts.size():
		var n: Node3D = PartModels.instantiate(BIT_PATH)
		if n == null:
			return
		var holder := Node3D.new()
		holder.top_level = true
		holder.name = "Bit%d" % k
		add_child(holder)
		holder.add_child(n)
		var b := Bit.new()
		b.node = holder
		b.mount = mounts[k]
		var mz: Node = n.find_child("Muzzle_Point", true, false)
		b.muzzle = mz as Node3D if mz is Node3D else holder
		b.phase = TAU * float(k) / float(mounts.size())
		b.flame = _make_flame()
		holder.add_child(b.flame)
		bits.append(b)


func can_launch() -> bool:
	return state == State.DOCKED and _cool <= 0.0 and not bits.is_empty()


## 羽根を飛ばす。飛ばせないときは false
func launch(t: Node3D) -> bool:
	if not can_launch() or not is_instance_valid(t):
		return false
	target = t
	state = State.OUT
	_t = 0.0
	for k: int in bits.size():
		var b: Bit = bits[k]
		b.size = _mount_xf(b).basis.get_scale()
		b.fire_t = DEPLOY_SEC + 0.6 + 0.18 * float(k)
	return true


## 攻撃をやめて戻す
func recall() -> void:
	if state == State.OUT:
		state = State.RETURN
		_t = 0.0


## すぐ翼に戻す（やり直すときなど）
func dock_now() -> void:
	state = State.DOCKED
	_cool = 0.0
	for b: Bit in bits:
		b.node.global_transform = _mount_xf(b)
		b.flame.visible = false
	for f: Array in _fx:
		(f[0] as Node).queue_free()
	_fx.clear()


## 計器に出す今の様子
func status_text() -> String:
	match state:
		State.OUT:
			return "攻撃中 %d 秒" % ceili(maxf(0.0, ATTACK_SEC - _t))
		State.RETURN:
			return "戻り中"
	return "使える" if _cool <= 0.0 else "待ち %d 秒" % ceili(_cool)


## 翼から離れている羽根の数（テスト用）
func bits_away(dist: float = 0.3) -> int:
	var n: int = 0
	for b: Bit in bits:
		if b.node.global_position.distance_to(_mount_xf(b).origin) > dist:
			n += 1
	return n


func _process(delta: float) -> void:
	if bits.is_empty() or not is_inside_tree():
		return
	_time += delta
	_t += delta
	if state == State.DOCKED:
		_cool = maxf(0.0, _cool - delta)
	elif state == State.OUT and (_t > ATTACK_SEC or not is_instance_valid(target)):
		state = State.RETURN
		_t = 0.0
	var docked: int = 0
	for k: int in bits.size():
		var b: Bit = bits[k]
		var home: Transform3D = _mount_xf(b)
		match state:
			State.DOCKED:
				b.node.global_transform = home
				b.flame.visible = false
				continue
			State.OUT:
				_fly_out(b, k, home, delta)
			State.RETURN:
				if _fly_home(b, home, delta):
					docked += 1
		b.flame.visible = state != State.DOCKED
		var pulse: float = 0.8 + 0.35 * absf(sin(_time * 37.0 + b.phase * 5.0))
		b.flame.scale = Vector3(1.0, pulse, 1.0)
	if state == State.RETURN and docked == bits.size():
		state = State.DOCKED
		_cool = COOLDOWN_SEC
		for b: Bit in bits:
			b.node.global_transform = _mount_xf(b)
			b.flame.visible = false
	_update_fx(delta)


func _fly_out(b: Bit, k: int, home: Transform3D, delta: float) -> void:
	var cur: Transform3D = b.node.global_transform
	var goal: Vector3
	var face: Vector3
	if _t < DEPLOY_SEC:
		# 翼から後ろ・上へ離れる（向きは翼に付いていたまま）
		var back: Vector3 = home.basis.x.normalized()
		if back.dot(-_owner_forward()) < 0.0:
			back = -back
		goal = home.origin + back * DEPLOY_BACK + Vector3.UP * DEPLOY_UP
		face = -home.basis.z
	else:
		var tp: Vector3 = target.global_position
		var dir: float = 1.0 if k % 2 == 0 else -1.0
		var a: float = b.phase + dir * _t * ORBIT_SPEED
		var r: float = ORBIT_RADIUS + 0.5 * sin(_t * 1.1 + float(k))
		goal = tp + Vector3(cos(a) * r, ORBIT_HEIGHT + ORBIT_WAVE * sin(_t * 1.7 + b.phase), sin(a) * r)
		face = (tp + Vector3.UP * 0.3) - cur.origin
		b.fire_t -= delta
		if b.fire_t <= 0.0 and cur.origin.distance_to(goal) < FIRE_READY_DIST:
			_fire(b, k)
			b.fire_t = FIRE_INTERVAL
	var pos: Vector3 = cur.origin.lerp(goal, 1.0 - exp(-FLY_RATE * delta))
	_set_pose(b, pos, face, delta)


## 戻る。翼に付いたら true
func _fly_home(b: Bit, home: Transform3D, delta: float) -> bool:
	var cur: Transform3D = b.node.global_transform
	var to_home: Vector3 = home.origin - cur.origin
	var pos: Vector3 = cur.origin.lerp(home.origin, 1.0 - exp(-RETURN_RATE * delta))
	if to_home.length() > 1.5:
		_set_pose(b, pos, to_home, delta)
	else:
		var q: Quaternion = cur.basis.orthonormalized().get_rotation_quaternion()
		var hq: Quaternion = home.basis.orthonormalized().get_rotation_quaternion()
		q = q.slerp(hq, 1.0 - exp(-TURN_RATE * 1.5 * delta))
		b.node.global_transform = Transform3D(Basis(q) * Basis.from_scale(b.size), pos)
	return to_home.length() < DOCK_DIST


## 位置を置き、先端（-z）を face の向きへ回していく
func _set_pose(b: Bit, pos: Vector3, face: Vector3, delta: float) -> void:
	var cur: Basis = b.node.global_transform.basis.orthonormalized()
	var q: Quaternion = cur.get_rotation_quaternion()
	if face.length_squared() > 1e-6:
		var up: Vector3 = Vector3.UP if absf(face.normalized().y) < 0.98 else Vector3.FORWARD
		var want: Quaternion = Basis.looking_at(face, up).get_rotation_quaternion()
		q = q.slerp(want, 1.0 - exp(-TURN_RATE * delta))
	b.node.global_transform = Transform3D(Basis(q) * Basis.from_scale(b.size), pos)


## 取り付け台の空の変形。左右を反転した翼では、羽根の厚みの向き（x）を戻して回転だけにする
func _mount_xf(b: Bit) -> Transform3D:
	var t: Transform3D = b.mount.global_transform
	if t.basis.determinant() < 0.0:
		t.basis.x = -t.basis.x
	return t


## メカの前（親のメカの見た目の +z）
func _owner_forward() -> Vector3:
	var p: Node = get_parent()
	return (p as Node3D).global_transform.basis.z.normalized() if p is Node3D else Vector3.FORWARD


## ビームを撃つ：発射口から相手へ光の筋と、当たった所の光
func _fire(b: Bit, k: int) -> void:
	var from: Vector3 = b.muzzle.global_position
	var to: Vector3 = target.global_position + Vector3(sin(float(k) * 2.4) * 0.45, 0.25 + 0.2 * cos(float(k) * 1.7), cos(float(k) * 2.4) * 0.45)
	_add_beam(from, to, BEAM_WIDTH, _beam_mat)
	_add_beam(from, to, BEAM_CORE, _core_mat)
	_add_flash(to, IMPACT_SIZE)
	_add_flash(from, IMPACT_SIZE * 0.35)
	beams_fired += 1
	beam_hit.emit(to)


func _add_beam(from: Vector3, to: Vector3, width: float, mat: StandardMaterial3D) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = _beam_mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.top_level = true
	add_child(mi)
	var d: Vector3 = to - from
	var y: Vector3 = d.normalized()
	var ref: Vector3 = Vector3.UP if absf(y.y) < 0.95 else Vector3.RIGHT
	var x: Vector3 = ref.cross(y).normalized()
	var z: Vector3 = x.cross(y)
	mi.global_transform = Transform3D(Basis(x * width, y * d.length(), z * width), (from + to) * 0.5)
	_fx.append([mi, 0.0, BEAM_SEC, "beam", width])


func _add_flash(pos: Vector3, size: float) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = _flash_mesh
	mi.material_override = _beam_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.top_level = true
	add_child(mi)
	mi.global_position = pos
	mi.scale = Vector3.ONE * 0.01
	_fx.append([mi, 0.0, IMPACT_SEC, "flash", size])


## 光を細く・小さくしていき、時間が来たら消す
func _update_fx(delta: float) -> void:
	for i: int in range(_fx.size() - 1, -1, -1):
		var f: Array = _fx[i]
		var mi: MeshInstance3D = f[0]
		f[1] = float(f[1]) + delta
		var k: float = float(f[1]) / float(f[2])
		if k >= 1.0:
			mi.queue_free()
			_fx.remove_at(i)
			continue
		if f[3] == "beam":
			var w: float = float(f[4]) * (1.0 - k * k)
			var xf: Transform3D = mi.global_transform
			mi.global_transform = Transform3D(Basis(xf.basis.x.normalized() * w, xf.basis.y, xf.basis.z.normalized() * w), xf.origin)
		else:
			var s: float = float(f[4]) * sin(k * PI) + 0.01
			mi.scale = Vector3.ONE * s


func _make_fx_resources() -> void:
	_beam_mesh = CylinderMesh.new()
	_beam_mesh.top_radius = 1.0
	_beam_mesh.bottom_radius = 1.0
	_beam_mesh.height = 1.0
	_beam_mesh.radial_segments = 8
	_beam_mesh.rings = 1
	_beam_mat = _glow_material(BEAM_COLOR)
	_core_mat = _glow_material(CORE_COLOR)
	_flash_mesh = SphereMesh.new()
	_flash_mesh.radius = 0.5
	_flash_mesh.height = 1.0
	_flash_mesh.radial_segments = 12
	_flash_mesh.rings = 6


func _glow_material(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = c
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


## 羽根の根元の後ろ（+z）へ伸びる噴射の炎
func _make_flame() -> MeshInstance3D:
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 0.06
	cone.height = FLAME_LEN
	cone.radial_segments = 8
	var mi := MeshInstance3D.new()
	mi.mesh = cone
	mi.material_override = _beam_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# 円錐の細い端（+y）を後ろ（+z）へ
	mi.transform = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(90.0)), Vector3(0.0, 0.005, 0.08 + FLAME_LEN * 0.5))
	mi.visible = false
	return mi
