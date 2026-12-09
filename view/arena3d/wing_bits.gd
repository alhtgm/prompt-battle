# 人型メカの背中の羽根（ビット）。合図で翼から飛び立ち、相手のまわりを回りながらビームを撃ち、時間が来たら翼へ戻る。
# 見た目だけ（試合の結果は変えない）。羽根の待機の位置は、翼の骨に付けた取り付け台の空（Mount_*）。相手の位置は読むだけ。
# 撃つときは「発射口に光が集まる（溜め）→ 白く熱い芯とシアンの光のビームが一瞬で伸びる → 当たった所に閃光・火花・輪・煙 → ビームが細くなって消える」の順。
# 羽根の後ろには噴射の炎（thruster_fx.gd）を付ける。
extends Node3D

const PartModels := preload("res://view/arena/part_models.gd")
const VfxKit := preload("res://view/arena3d/vfx_kit.gd")
const ThrusterFx := preload("res://view/arena3d/thruster_fx.gd")
const BEAM_SHADER := preload("res://view/shaders/fx/fx_beam.gdshader")
const FLARE_SHADER := preload("res://view/shaders/fx/fx_flare.gdshader")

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
## 撃つ前に発射口へ光が集まる時間（秒）と、その光の最大の大きさ（m）
const CHARGE_SEC: float = 0.22
const CHARGE_SIZE: float = 0.9
## ビーム：先が相手まで伸びる時間・伸び切ったまま光る時間・細くなって消える時間（秒）
const BEAM_TRAVEL_SEC: float = 0.05
const BEAM_HOLD_SEC: float = 0.07
const BEAM_FADE_SEC: float = 0.28
## ビームの外の光と芯の太さ（半径 m）。消えるときはこの割合まで細くなる
const BEAM_WIDTH: float = 0.16
const BEAM_CORE: float = 0.045
const BEAM_THIN: float = 0.25
## 撃った瞬間の発射口の閃光（m）と、当たった所の演出の大きさ（vfx_kit.gd の倍率）
const MUZZLE_FLASH: float = 1.1
const IMPACT_SCALE: float = 0.6
## 羽根の噴射の炎：長さと噴射口の半径（羽根のモデルの m）、位置（羽根の根元の後ろ）
const FLAME_LEN: float = 0.7
const FLAME_RADIUS: float = 0.05
const FLAME_POS := Vector3(0.0, 0.005, 0.06)
const BEAM_COLOR := Color(0.25, 0.8, 1.0)

enum State { DOCKED, OUT, RETURN }

## ビームが当たったとき（当たった位置）
signal beam_hit(pos: Vector3)


## 羽根 1 枚
class Bit:
	var node: Node3D
	var mount: Node3D
	var muzzle: Node3D
	var flame: ThrusterFx
	## 溜めの残り（秒。溜めていなければ負）と、溜めの光、撃つ番号
	var charge: float = -1.0
	var charge_fx: MeshInstance3D
	var shot_k: int = 0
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
## 出ているビーム：[外の光, 芯, 外の材質, 芯の材質, 撃った所, 当たる所, 経った時間, 当たったか]
var _beams: Array = []
var _beam_mesh: CylinderMesh
var _charge_mesh: QuadMesh
## 当たりや閃光の演出
var kit: VfxKit


## 取り付け台の空ごとに羽根を作る。モデルが読めなければ何も作らない
func setup(mounts: Array[Node3D]) -> void:
	_make_fx_resources()
	kit = VfxKit.new()
	kit.name = "VfxKit"
	add_child(kit)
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
		b.flame = ThrusterFx.new()
		b.flame.position = FLAME_POS
		holder.add_child(b.flame)
		b.flame.setup(FLAME_LEN, FLAME_RADIUS, false, false, b.phase)
		b.flame.kit = kit
		b.charge_fx = _make_charge()
		b.muzzle.add_child(b.charge_fx)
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
		b.flame.throttle = 1.0
		b.flame.ignite()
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
		b.flame.throttle = 0.0
		b.flame.level = 0.0
		b.charge = -1.0
		b.charge_fx.visible = false
	for e: Array in _beams:
		(e[0] as Node).queue_free()
		(e[1] as Node).queue_free()
	_beams.clear()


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
				b.flame.throttle = 0.0
				continue
			State.OUT:
				_fly_out(b, k, home, delta)
			State.RETURN:
				if _fly_home(b, home, delta):
					docked += 1
		b.flame.throttle = 1.0
		_update_charge(b, delta)
	if state == State.RETURN and docked == bits.size():
		state = State.DOCKED
		_cool = COOLDOWN_SEC
		for b: Bit in bits:
			b.node.global_transform = _mount_xf(b)
			b.flame.throttle = 0.0
	_update_beams(delta)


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


## 撃つ：まず発射口に光を集め（溜め）、溜め終わったらビームを出す（_update_charge）
func _fire(b: Bit, k: int) -> void:
	b.charge = CHARGE_SEC
	b.shot_k = k


## 溜め：発射口の光をだんだん大きく明るくし、溜め終わったらビームを撃つ
func _update_charge(b: Bit, delta: float) -> void:
	if b.charge < 0.0:
		b.charge_fx.visible = false
		return
	b.charge -= delta
	var k: float = clampf(1.0 - b.charge / CHARGE_SEC, 0.0, 1.0)
	b.charge_fx.visible = true
	# 羽根の大きさに左右されないよう、世界の大きさで置く
	var s: float = CHARGE_SIZE * (0.15 + 0.85 * k * k) * (0.9 + 0.2 * sin(_time * 60.0))
	var parent_scale: float = maxf(b.muzzle.global_transform.basis.get_scale().x, 1e-3)
	b.charge_fx.scale = Vector3.ONE * s / parent_scale
	if b.charge <= 0.0:
		b.charge = -1.0
		b.charge_fx.visible = false
		if state == State.OUT and is_instance_valid(target):
			_shoot(b, b.shot_k)


## ビームを撃つ：発射口から相手へ伸ばし、発射口に閃光を出す（当たりの演出はビームが届いたとき）
func _shoot(b: Bit, k: int) -> void:
	var from: Vector3 = b.muzzle.global_position
	var to: Vector3 = target.global_position + Vector3(sin(float(k) * 2.4) * 0.45, 0.25 + 0.2 * cos(float(k) * 1.7), cos(float(k) * 2.4) * 0.45)
	var outer: Array = _beam_node(from, to, BEAM_WIDTH, false)
	var core: Array = _beam_node(from, to, BEAM_CORE, true)
	_beams.append([outer[0], core[0], outer[1], core[1], from, to, 0.0, false])
	kit.flash(from, MUZZLE_FLASH, BEAM_COLOR, 0.12, 4.0, 0.8)
	kit.light(from, BEAM_COLOR, 2.0, 4.0, 0.12)
	beams_fired += 1


func _beam_node(from: Vector3, to: Vector3, width: float, core_only: bool) -> Array:
	var mi := MeshInstance3D.new()
	mi.mesh = _beam_mesh
	var m := ShaderMaterial.new()
	m.shader = BEAM_SHADER
	m.set_shader_parameter("glow_color", BEAM_COLOR)
	m.set_shader_parameter("core_only", 1.0 if core_only else 0.0)
	m.set_shader_parameter("intensity", 3.0 if core_only else 2.2)
	m.set_shader_parameter("length_m", from.distance_to(to))
	m.set_shader_parameter("head", 0.0)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.top_level = true
	add_child(mi)
	_place_beam(mi, from, to, width)
	return [mi, m]


## 円筒（高さ 1・半径 1、上の端 +y が UV の 0）を、上の端が from、下の端が to になるよう置く
static func _place_beam(mi: MeshInstance3D, from: Vector3, to: Vector3, width: float) -> void:
	var d: Vector3 = from - to
	var y: Vector3 = d.normalized()
	var ref: Vector3 = Vector3.UP if absf(y.y) < 0.95 else Vector3.RIGHT
	var x: Vector3 = ref.cross(y).normalized()
	var z: Vector3 = x.cross(y)
	mi.global_transform = Transform3D(Basis(x * width, y * d.length(), z * width), (from + to) * 0.5)


## ビーム：先を伸ばし、届いたら当たりの演出、そのあと細くして消す
func _update_beams(delta: float) -> void:
	for i: int in range(_beams.size() - 1, -1, -1):
		var e: Array = _beams[i]
		e[6] = float(e[6]) + delta
		var t: float = e[6]
		var head: float = clampf(t / BEAM_TRAVEL_SEC, 0.0, 1.0)
		var fade_k: float = clampf((t - BEAM_TRAVEL_SEC - BEAM_HOLD_SEC) / BEAM_FADE_SEC, 0.0, 1.0)
		if fade_k >= 1.0:
			(e[0] as Node).queue_free()
			(e[1] as Node).queue_free()
			_beams.remove_at(i)
			continue
		if head >= 1.0 and not e[7]:
			e[7] = true
			var from: Vector3 = e[4]
			var to: Vector3 = e[5]
			kit.impact(to, (from - to).normalized(), IMPACT_SCALE)
			beam_hit.emit(to)
		var thin: float = lerpf(1.0, BEAM_THIN, fade_k)
		# 撃った直後は少し太く（勢い）
		var burst: float = 1.0 + 0.6 * clampf(1.0 - t / (BEAM_TRAVEL_SEC + BEAM_HOLD_SEC), 0.0, 1.0)
		for j: int in 2:
			var m: ShaderMaterial = e[2 + j]
			m.set_shader_parameter("head", head)
			m.set_shader_parameter("fade", (1.0 - fade_k) * (1.0 - fade_k))
			_place_beam(e[j], e[4], e[5], (BEAM_WIDTH if j == 0 else BEAM_CORE) * thin * burst)


func _make_fx_resources() -> void:
	_beam_mesh = CylinderMesh.new()
	_beam_mesh.top_radius = 1.0
	_beam_mesh.bottom_radius = 1.0
	_beam_mesh.height = 1.0
	_beam_mesh.radial_segments = 12
	_beam_mesh.rings = 8
	_beam_mesh.cap_top = false
	_beam_mesh.cap_bottom = false
	_charge_mesh = QuadMesh.new()
	_charge_mesh.size = Vector2.ONE


## 溜めの光（発射口に付ける。カメラを向く光の玉）
func _make_charge() -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _charge_mesh
	var m := ShaderMaterial.new()
	m.shader = FLARE_SHADER
	m.set_shader_parameter("tint", BEAM_COLOR)
	m.set_shader_parameter("rays", 4.0)
	m.set_shader_parameter("ray_strength", 0.35)
	m.set_shader_parameter("intensity", 2.6)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visible = false
	return mi
