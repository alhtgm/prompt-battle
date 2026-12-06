# EXモードの機体の見た目（人型メカ MECH_Vanguard）。物理の体（箱）はそのままで、見た目だけを人型に替える。
# 体の位置と向きを読んで写し、速さに合わせて骨を動かして歩かせる。体当たりなどで剣を振る（見た目だけ）。右手には専用の剣 PHOTON EDGE を持たせる。
# 背中の翼は、飛ばせる羽根（ビット、wing_bits.gd）と取り付け台に替える。
extends Node3D

const RobotBody := preload("res://battle3d/robot_body.gd")
const StageBuilder := preload("res://battle3d/stage_builder.gd")
const PartModels := preload("res://view/arena/part_models.gd")
const WingBits := preload("res://view/arena3d/wing_bits.gd")

## 人型メカのモデル。前は +z、上は +y、機体の左は +x、身長約 3 m、足の裏が原点の高さ（art_source/mecha_vanguard）
const MODEL_PATH: String = "res://assets/models/mecha/mech_vanguard.glb"
## 右手に持たせる剣（art_source/photon_edge）。刀身の先が -z、刃の上側が +y、原点が握る位置（Grip_Point）
const WEAPON_PATH: String = "res://assets/models/mecha/photon_edge.glb"
## 人型メカのモデルに付いている元の剣（剣を持ち替えたら隠す）
const BUILTIN_WEAPON: String = "WEAPON_EnergyBlade"
## 待機の姿勢で剣が向く向き（モデルの座標：前へ傾けて下へ）と、刃の向き（左右）。元の剣と同じ向きにする
const WEAPON_DIR := Vector3(0.0, -0.866, 0.5)
const WEAPON_EDGE := Vector3(1.0, 0.0, 0.0)
## 背中の翼の取り付け台（左。右は左右を反転して使う）。空 Mount_A / Mount_B / Mount_C に羽根を付ける
const RACK_PATH: String = "res://assets/models/mecha/wing_rack_l.glb"
const RACK_MOUNTS: Array[String] = ["Mount_A", "Mount_B", "Mount_C"]
## 人型メカのモデルに付いている元の翼（羽根に替えたら隠す）
const BUILTIN_WINGS: String = "BACKPACK_Wing_"
## モデルにかける倍率（当たり判定の箱 2.4 m に対して、身長約 3.3 m）
const MODEL_SCALE: float = 1.1
## 歩き：1周期（左右1歩ずつ）で進む距離、腿の振り・膝の曲げ・腕の振りの最大角（度）、この速さ（m/s）で振りが最大
const GAIT_LENGTH: float = 3.4
const SWING_DEG: float = 30.0
const KNEE_DEG: float = 50.0
const ARM_SWING_DEG: float = 24.0
const FULL_SWING_SPEED: float = 6.0
## 振りの大きさが目標に寄る速さ（1秒あたり）と、歩くときの体の上下の揺れ（m）
const AMP_RATE: float = 8.0
const BOB: float = 0.07
## 速さ 1 m/s あたりの前傾（度）と上限、ブースト中に足す前傾
const LEAN_PER_SPEED: float = 1.4
const LEAN_MAX: float = 14.0
const BOOST_LEAN: float = 10.0
## 体の上と真上の内積がこれ未満（大きく傾いた・ひっくり返った）なら、見た目も体と一緒に倒す。それまでは坂にこの割合だけ沿わせる
const FALL_DOT: float = 0.6
const SLOPE_FOLLOW: float = 0.3
## 足元：体の真上から下へ飛ばす光線。体の底から地面までがこれ以下なら地面に立たせ、離れていれば空中の姿勢にする
const RAY_UP: float = 0.5
const RAY_LEN: float = 6.0
const GROUND_GAP_MAX: float = 1.1
## 地面が見つからないときの、体の底から足の裏までの距離
const HOVER_FALLBACK: float = 0.35
## 足元の高さが寄る速さ（1秒あたり）
const FOOT_FOLLOW: float = 14.0
## 剣を振る長さ（秒）
const SLASH_SEC: float = 0.5
## 材質：金属らしさの上限と粗さの下限（試走場には映り込む空がないので、金属のままだと白銀の装甲が黒く見える）
const METALLIC_MAX: float = 0.25
const ROUGHNESS_MIN: float = 0.4
## ブーストの噴射炎の色
const FLAME_COLOR := Color(0.45, 0.85, 1.0)

var body: RobotBody
## 刻みの間をなめらかにつないだ体の位置と向き（蟻型の見た目 Robot3DView を渡す。なければ体を直接読む）
var follow: Node3D
var model: Node3D
var skeleton: Skeleton3D
## モデルが読めたか（読めなければ何も描かない）
var uses_model: bool = false
## ブースターが効いているか（画面が毎フレーム入れる）
var boosting: bool = false

## 骨の名前 → 番号、番号 → 休みの回転と、モデルの x・y・z 軸を骨の向きで表したもの
var _bones: Dictionary = {}
var _rest: Dictionary = {}
var _axes: Dictionary = {}
## 歩きの位相（ラジアン）と、振りの大きさ（0〜1）、空中の度合い（0〜1）
var _phase: float = 0.0
var _amp: float = 0.0
var _air: float = 0.0
## 剣を振っている時間（振っていなければ負）
var _slash_t: float = -1.0
## 光線で見つけた地面の高さ（物理の刻みで更新）と、見つかったか
var _ground_y: float = 0.0
var _ground_hit: bool = false
var _foot_y: float = 0.0
var _foot_ready: bool = false
var _time: float = 0.0
var _flames: Array[MeshInstance3D] = []
## 右手に持たせた剣（読めなければ null で、元の剣のまま）
var weapon: Node3D
## 背中の羽根（読めなければ null で、元の翼のまま）
var bits: WingBits


func setup(target: RobotBody, follow_view: Node3D = null) -> void:
	body = target
	follow = follow_view
	model = PartModels.instantiate(MODEL_PATH)
	if model == null:
		return
	var found: Array[Node] = model.find_children("*", "Skeleton3D", true, false)
	if found.is_empty():
		model.free()
		model = null
		return
	skeleton = found[0] as Skeleton3D
	model.scale = Vector3.ONE * MODEL_SCALE
	add_child(model)
	# 骨ごとに、モデルの軸を骨の休みの向きで表しておく（骨の軸の決め方に左右されずに「前へ振る」などを書ける）
	for i: int in skeleton.get_bone_count():
		_bones[skeleton.get_bone_name(i)] = i
		_rest[i] = skeleton.get_bone_rest(i).basis.get_rotation_quaternion()
		var inv: Basis = skeleton.get_bone_global_rest(i).basis.orthonormalized().inverse()
		_axes[i] = [(inv * Vector3.RIGHT).normalized(), (inv * Vector3.UP).normalized(), (inv * Vector3.BACK).normalized()]
	# 置いてある待機ポーズの動き（AnimationPlayer）は使わず、骨は毎フレームここで決める
	for ap: Node in model.find_children("*", "AnimationPlayer", true, false):
		(ap as AnimationPlayer).stop()
	_hold_weapon()
	_add_wing_bits()
	var toned: Dictionary = {}
	_tone_materials(model, toned)
	if bits != null:
		_tone_materials(bits, toned)
	_add_flames()
	uses_model = true
	_place(0.0)


## 剣を振る（体当たりや攻撃のとき、画面が呼ぶ）
func slash() -> void:
	_slash_t = 0.0


## 骨の数（テスト用）
func bone_count() -> int:
	return skeleton.get_bone_count() if skeleton != null else 0


func _physics_process(_delta: float) -> void:
	if not uses_model or not is_instance_valid(body) or not is_inside_tree():
		return
	var from: Vector3 = body.global_position + Vector3.UP * RAY_UP
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * RAY_LEN, StageBuilder.LAYER_STAGE)
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
	_ground_hit = not hit.is_empty()
	if _ground_hit:
		_ground_y = (hit["position"] as Vector3).y


func _process(delta: float) -> void:
	if not uses_model or not is_instance_valid(body):
		return
	_time += delta
	if _slash_t >= 0.0:
		_slash_t += delta
		if _slash_t > SLASH_SEC:
			_slash_t = -1.0
	_place(delta)
	_pose(delta)
	for fl: MeshInstance3D in _flames:
		fl.visible = boosting
		if boosting:
			fl.scale = Vector3.ONE * (0.85 + 0.3 * absf(sin(_time * 40.0)))


## 体の位置と向きから、見た目の置き場所を決める。立っているときは真上を向けて足を地面に置く
func _place(delta: float) -> void:
	var xf: Transform3D = follow.global_transform if is_instance_valid(follow) else body.global_transform
	var body_up: Vector3 = xf.basis.y.normalized()
	var fallen: bool = body_up.dot(Vector3.UP) < FALL_DOT
	var up: Vector3 = body_up if fallen else Vector3.UP.lerp(body_up, SLOPE_FOLLOW).normalized()
	var fwd: Vector3 = xf.basis.x - up * xf.basis.x.dot(up)
	if fwd.length_squared() < 1e-6:
		fwd = up.cross(Vector3.RIGHT)
	fwd = fwd.normalized()
	var bottom: float = xf.origin.y - body.size.y * 0.5
	var on_ground: bool = not fallen and _ground_hit and bottom - _ground_y < GROUND_GAP_MAX
	var target_air: float = 0.0 if on_ground or fallen else 1.0
	_air = target_air if delta <= 0.0 else lerpf(_air, target_air, 1.0 - exp(-6.0 * delta))
	var pos: Vector3
	if on_ground:
		var want_y: float = _ground_y
		_foot_y = want_y if not _foot_ready or delta <= 0.0 else lerpf(_foot_y, want_y, 1.0 - exp(-FOOT_FOLLOW * delta))
		_foot_ready = true
		pos = Vector3(xf.origin.x, _foot_y, xf.origin.z)
	else:
		_foot_ready = false
		pos = xf.origin - up * (body.size.y * 0.5 + HOVER_FALLBACK)
	pos += up * (BOB * _amp * absf(sin(_phase)))
	# 前は +z（モデルの前）、上は up
	global_transform = Transform3D(Basis(up.cross(fwd), up, fwd), pos)


## 骨を動かす：歩き（腿・膝・腕の振り、胴のひねり）、前傾、空中で脚を縮める、剣を振る
func _pose(delta: float) -> void:
	var v: Vector3 = body.linear_velocity
	var flat: float = Vector2(v.x, v.z).length()
	var fwd: Vector3 = body.global_transform.basis.x
	var dir_sign: float = signf(v.dot(fwd)) if flat > 0.3 else 1.0
	_phase = fmod(_phase + dir_sign * flat * delta / GAIT_LENGTH * TAU, TAU)
	var target_amp: float = clampf(flat / FULL_SWING_SPEED, 0.0, 1.0) * (1.0 - _air)
	_amp = lerpf(_amp, target_amp, 1.0 - exp(-AMP_RATE * delta))
	var a: float = _amp
	var s: float = sin(_phase)
	var c: float = cos(_phase)
	var air: float = _air
	var lean: float = minf(LEAN_MAX, flat * LEAN_PER_SPEED) * (1.0 - air) + (BOOST_LEAN if boosting else 0.0)
	var breathe: float = sin(_time * 1.7) * 1.5 * (1.0 - a)

	_rot("pelvis", lean * 0.4, 5.0 * a * s)
	_rot("spine", lean * 0.4 + breathe * 0.5, -4.0 * a * s)
	_rot("chest", lean * 0.2 + breathe, -4.0 * a * s)
	_rot("head", -lean * 0.6)
	# 脚：前へ振るのは正、膝は後ろへ曲げるのが正。空中では膝を抱える
	var thigh_l: float = SWING_DEG * a * s
	var thigh_r: float = -SWING_DEG * a * s
	var knee_l: float = KNEE_DEG * a * maxf(0.0, c) + 6.0 * a
	var knee_r: float = KNEE_DEG * a * maxf(0.0, -c) + 6.0 * a
	thigh_l = lerpf(thigh_l, 38.0, air)
	thigh_r = lerpf(thigh_r, 22.0, air)
	knee_l = lerpf(knee_l, 62.0, air)
	knee_r = lerpf(knee_r, 48.0, air)
	_rot("thigh_L", thigh_l + lean * 0.3)
	_rot("thigh_R", thigh_r + lean * 0.3)
	_rot("shin_L", -knee_l)
	_rot("shin_R", -knee_r)
	_rot("foot_L", (knee_l - thigh_l) * 0.4)
	_rot("foot_R", (knee_r - thigh_r) * 0.4)
	# 腕：脚と逆に振る。空中では少し広げる
	var arm_l: float = -ARM_SWING_DEG * a * s - lean * 0.5
	var arm_r: float = ARM_SWING_DEG * a * s - lean * 0.5
	_rot("upper_arm_L", arm_l, 0.0, lerpf(0.0, 18.0, air))
	_rot("forearm_L", 15.0 + 20.0 * a)
	var arm_r_fwd: float = arm_r
	var arm_r_side: float = lerpf(0.0, -18.0, air)
	var fore_r: float = 15.0 + 20.0 * a
	var hand_r: float = 0.0
	var twist: float = 0.0
	if _slash_t >= 0.0:
		# 振りかぶる（前半）→ 斜めに振り下ろす（後半）
		var t: float = _slash_t / SLASH_SEC
		var up_k: float = smoothstep(0.0, 0.3, t)
		var down_k: float = smoothstep(0.3, 0.75, t)
		var back_k: float = smoothstep(0.75, 1.0, t)
		arm_r_fwd = lerpf(lerpf(arm_r, 150.0, up_k), 40.0, down_k)
		arm_r_fwd = lerpf(arm_r_fwd, arm_r, back_k)
		arm_r_side = lerpf(arm_r_side, -25.0, up_k * (1.0 - back_k))
		fore_r = lerpf(fore_r, lerpf(60.0, 10.0, down_k), 1.0 - back_k)
		hand_r = lerpf(0.0, lerpf(-30.0, 40.0, down_k), 1.0 - back_k)
		twist = lerpf(lerpf(0.0, -25.0, up_k), 20.0, down_k) * (1.0 - back_k)
	_rot("upper_arm_R", arm_r_fwd, 0.0, arm_r_side)
	_rot("forearm_R", fore_r)
	_rot("hand_R", hand_r)
	if twist != 0.0:
		_rot("chest", lean * 0.2 + breathe, -4.0 * a * s + twist)
	# 翼：ブースト中は広げる
	var wing: float = 14.0 if boosting else 0.0
	_rot("wing_L", 0.0, 0.0, wing)
	_rot("wing_R", 0.0, 0.0, -wing)


## 骨を、モデルの x 軸（左右）・y 軸（上）・z 軸（前）まわりに回す（度）。
## x 軸まわりは「前へ振る」を正にする（下を向いた手足が前へ出る向き）
func _rot(bone_name: String, fwd_deg: float, yaw_deg: float = 0.0, roll_deg: float = 0.0) -> void:
	var i: int = _bones.get(bone_name, -1)
	if i < 0:
		return
	var ax: Array = _axes[i]
	var q: Quaternion = _rest[i]
	if fwd_deg != 0.0:
		q = q * Quaternion(ax[0], deg_to_rad(-fwd_deg))
	if yaw_deg != 0.0:
		q = q * Quaternion(ax[1], deg_to_rad(yaw_deg))
	if roll_deg != 0.0:
		q = q * Quaternion(ax[2], deg_to_rad(roll_deg))
	skeleton.set_bone_pose_rotation(i, q.normalized())


## 右手の取り付け口（骨 weapon_socket）に剣を付け、元の剣を隠す。剣の Grip_Point を取り付け口に合わせる
func _hold_weapon() -> void:
	var i: int = _bones.get("weapon_socket", -1)
	if i < 0:
		return
	var w: Node3D = PartModels.instantiate(WEAPON_PATH)
	if w == null:
		return
	var att := BoneAttachment3D.new()
	att.bone_name = "weapon_socket"
	att.name = "WeaponSocket"
	skeleton.add_child(att)
	att.add_child(w)
	# 待機の姿勢で、刀身の先（剣の -z）が WEAPON_DIR、刃の上側（剣の +y）が WEAPON_EDGE を向くように
	var d: Vector3 = WEAPON_DIR.normalized()
	var e: Vector3 = (WEAPON_EDGE - d * WEAPON_EDGE.dot(d)).normalized()
	var want := Transform3D(Basis(e.cross(-d), e, -d), skeleton.get_bone_global_rest(i).origin)
	var grip: Transform3D = Transform3D.IDENTITY
	var gp: Node = w.find_child("Grip_Point", true, false)
	if gp is Node3D:
		grip = _relative_to(w, gp as Node3D)
	w.transform = skeleton.get_bone_global_rest(i).affine_inverse() * want * grip.affine_inverse()
	weapon = w
	for mi: Node in model.find_children(BUILTIN_WEAPON + "*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).visible = false


## 背中の翼を、取り付け台と羽根（ビット）に替える。台は翼の骨に付けるので、ブーストで翼を広げると一緒に動く
func _add_wing_bits() -> void:
	var mounts: Array[Node3D] = []
	for side: Array in [["wing_L", 1.0], ["wing_R", -1.0]]:
		var i: int = _bones.get(side[0], -1)
		if i < 0:
			return
		var rack: Node3D = PartModels.instantiate(RACK_PATH)
		if rack == null:
			return
		var att := BoneAttachment3D.new()
		att.bone_name = side[0]
		att.name = "Rack_" + str(side[0])
		skeleton.add_child(att)
		att.add_child(rack)
		# 台はメカの座標で作ってあるので、骨の休みの位置を打ち消して置く（右は左右を反転）
		var mirror := Transform3D(Basis.from_scale(Vector3(float(side[1]), 1.0, 1.0)), Vector3.ZERO)
		rack.transform = skeleton.get_bone_global_rest(i).affine_inverse() * mirror
		for m_name: String in RACK_MOUNTS:
			var m: Node = rack.find_child(m_name, true, false)
			if m is Node3D:
				mounts.append(m as Node3D)
	bits = WingBits.new()
	bits.name = "WingBits"
	add_child(bits)
	bits.setup(mounts)
	if bits.bits.is_empty():
		bits.queue_free()
		bits = null
		return
	for mi: Node in model.find_children(BUILTIN_WINGS + "*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).visible = false


## 子孫のノードの、root から見た変形（木に入る前でも使えるように、親をたどって掛け合わせる）
static func _relative_to(root: Node3D, node: Node3D) -> Transform3D:
	var t: Transform3D = Transform3D.IDENTITY
	var n: Node = node
	while n != null and n != root:
		if n is Node3D:
			t = (n as Node3D).transform * t
		n = n.get_parent()
	return t


## 材質を写して、金属らしさを抑える（同じ材質は1度だけ写す）
func _tone_materials(node: Node, done: Dictionary) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			for i: int in mi.mesh.get_surface_count():
				var src: Material = mi.get_active_material(i)
				if src is BaseMaterial3D:
					if not done.has(src):
						var m := src.duplicate() as BaseMaterial3D
						m.metallic = minf(m.metallic, METALLIC_MAX)
						m.roughness = maxf(m.roughness, ROUGHNESS_MIN)
						done[src] = m
					mi.set_surface_override_material(i, done[src])
	for c: Node in node.get_children():
		_tone_materials(c, done)


## ブースターの噴射炎：背中のユニットの後ろに2つ（骨に付けて、体と一緒に動く）
func _add_flames() -> void:
	var i: int = _bones.get("backpack", -1)
	if i < 0:
		return
	var att := BoneAttachment3D.new()
	att.bone_name = "backpack"
	skeleton.add_child(att)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = FLAME_COLOR
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color.a = 0.75
	var inv: Basis = skeleton.get_bone_global_rest(i).basis.orthonormalized().inverse()
	for side: float in [-1.0, 1.0]:
		var cone := CylinderMesh.new()
		cone.top_radius = 0.0
		cone.bottom_radius = 0.13
		cone.height = 0.9
		var mi := MeshInstance3D.new()
		mi.mesh = cone
		mi.material_override = mat
		# モデルの座標で、背中の後ろ（-z）・少し下へ、後ろ向きに
		var p_model := Vector3(side * 0.22, -0.1, -0.55)
		mi.position = inv * p_model
		mi.basis = inv * Basis(Vector3.RIGHT, deg_to_rad(-90.0))
		mi.visible = false
		att.add_child(mi)
		_flames.append(mi)
