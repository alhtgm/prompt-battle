# 3D物理の実験の機体の見た目。多脚フレームは蟻型の6本脚（胴体は frame_spider.glb の "body"、なければ箱や円柱で仮に組む）。
# ほかのフレームは parts.json のモデルを当たり判定の箱の大きさにそろえて置き、底を地面に合わせる（なければ箱とタイヤ）。
# リフター・ロケット・ブースター・フックの発射機はチームのモデル、ジェットパックは左右のタンクと噴射口を部品で組む。
# ブースターとジェットパックの噴射口からは thruster_fx.gd の炎・火花・煙を出す。物理の体の位置と向きを読んで写すだけ。
# 物理は1秒に60回、描画はそれより速いことがあるので、前後2回の刻みの間をなめらかにつなぐ。脚は ant_legs.gd が歩かせる。
extends Node3D

const RobotBody := preload("res://battle3d/robot_body.gd")
const AntLegs := preload("res://view/arena3d/ant_legs.gd")
const PartModels := preload("res://view/arena/part_models.gd")
const ThrusterFx := preload("res://view/arena3d/thruster_fx.gd")
const StageBuilder := preload("res://battle3d/stage_builder.gd")

## 蟻型の胴体のモデル。前は +x、上は +y。"body" が胴体、leg_N が脚の付け根の目印、weapon_N が銃の付け根の目印
const MODEL_PATH: String = "res://assets/models/parts/frame_spider.glb"
## 胴体の長さを、当たり判定の箱の長さのこの倍率にそろえる
const MODEL_LENGTH_RATIO: float = 1.3
## 多脚以外のフレームのモデルを、当たり判定の箱の長さと幅のこの倍率に収める
const FRAME_FOOTPRINT: float = 1.1

## 1刻みでこれより大きく動いたら、置き直したとみなす
const JUMP_DIST: float = 3.0
const METAL := Color(0.47, 0.5, 0.49)
const DARK := Color(0.17, 0.18, 0.19)
const BRASS := Color(0.85, 0.55, 0.15)
const LAMP := Color(0.85, 0.12, 0.1)

## ハンマーのモデル（Blender で作ったもの。tools/blender/make_models.py）。pivot_0 が振る中心（軸）の目印
const HAMMER_PATH: String = "res://assets/models/parts/weapon_hammer.glb"
## ハンマーの頭の先を、機体の中心から前へ（機体の半分の長さ + これ）の所に合わせる。parts.json の届く距離 0.9 に近い見た目
const HAMMER_FRONT: float = 0.9
## ハンマーの軸の位置（機体の長さ・高さに対する割合。胸の上）と、軸を胴の上へ浮かせる高さ（m）
const HAMMER_PIVOT_X: float = 0.1
const HAMMER_PIVOT_LIFT: float = 0.35
## ハンマーの腕の角度（度。上へ振り上げる向きが正）：構え・振り上げ・振り下ろし
const HAMMER_REST_DEG: float = 25.0
const HAMMER_RAISE_DEG: float = 115.0
const HAMMER_SLAM_DEG: float = -12.0
## 振り下ろしにかける秒数、叩いたまま止める秒数、構えに戻す秒数
const HAMMER_SLAM_SEC: float = 0.08
const HAMMER_HOLD_SEC: float = 0.2
const HAMMER_BACK_SEC: float = 0.45

## 武器の印の色
const LIFTER_COLOR := Color(0.75, 0.6, 0.15)
const LAUNCHER_COLOR := Color(0.35, 0.37, 0.4)
const BOOSTER_COLOR := Color(0.25, 0.25, 0.27)
## 噴射の炎：ブースターとジェットパックの噴射口の半径と炎の長さ（m）
const BOOST_EXIT_R: float = 0.12
const BOOST_FLAME_LEN: float = 1.1
const JET_FLAME_LEN: float = 1.15

## 武器・スキル・フックの発射機のモデル（チームの glb）。なければ箱や筒で仮に描く
const ROCKET_PATH: String = "res://assets/models/parts/weapon_rocket.glb"
const LIFTER_PATH: String = "res://assets/models/parts/weapon_lifter.glb"
const BOOSTER_PATH: String = "res://assets/models/parts/skill_booster.glb"
const HOOK_PATH: String = "res://assets/models/parts/weapon_harpoon.glb"
## ジェットパックの片側のモデル（tools/blender/make_parts.py で作る）。大きさはそのまま m、タンクの真ん中が原点、
## 腕は -z へ伸び、噴射口の出口に exit_0 の目印
const JETPACK_PATH: String = "res://assets/models/parts/jetpack.glb"
## モデルの一番長い辺をこの長さ（m）にそろえる
const ROCKET_SIZE: float = 1.1
const LIFTER_SIZE: float = 0.9
const BOOSTER_SIZE: float = 0.75
const HOOK_SIZE: float = 1.1
## ブースターのモデルの噴射口（モデルの中の位置。後ろの -x へ向く2つ）
const BOOSTER_EXITS: Array[Vector3] = [Vector3(-0.3, 0.28, -0.13), Vector3(-0.3, 0.28, 0.13)]
## フックの発射機のモデルで、先からこの長さ（モデルの中の長さ）にある部品は釣り針なので隠す。釣り針は weapon3d_fx_view.gd が描く
const HOOK_HEAD_LEN: float = 0.4
## ジェットパック：左右の噴射ポッドの前後の位置（機体の長さに対する割合）、胴の横からの張り出し（m）、
## タンクの半径と高さ（m）、噴射口の長さ（m）
const JET_POD_X: float = -0.08
const JET_POD_OUT: float = 0.24
const JET_TANK_R: float = 0.15
const JET_TANK_H: float = 0.55
const JET_NOZZLE_H: float = 0.22

var body: RobotBody
var legs: AntLegs
## 武器の印を入れる入れ物（付け替えたら作り直す）
var _weapon_marks: Node3D
## スキルの印を入れる入れ物と、ブースターの噴射（thruster_fx.gd。使っている間だけ噴く）
var _skill_marks: Node3D
var _boost_flames: Array[Node3D] = []
## ブースターが効いているか（画面が毎フレーム入れる）
var boosting: bool = false
## ジェットパックの噴射（左右の噴射口から下へ。噴かしている間だけ噴く）と、噴かしているか（画面が毎フレーム入れる）
var _jet_flames: Array[Node3D] = []
var jetting: bool = false
## ジェットパックの噴射の当たる床の位置（噴射口ごと。近くに床がなければ null）。物理の刻みで探す
var _jet_ground: Array = []
## ハンマーの腕（軸で回す入れ物）と、振り始めてからの秒数（負なら振っていない）、振り上げにかける秒数
var hammer_arms: Array[Node3D] = []
var _swing_t: float = -1.0
var _windup: float = 0.3
var _color: Color = Color.WHITE
## 武器とスキルの印を下げる量。フレームのモデルが当たり判定の箱より低いとき、印がモデルの上に乗るように
var _mount_dy: float = 0.0
## フレームのモデルの武器・スキルの付け位置（機体から見た向きと位置）。なければ決まった位置に付ける
var _weapon_mounts: Array[Transform3D] = []
var _skill_mounts: Array[Transform3D] = []
## ブースターとジェットパックの噴射口（機体から見た位置）。炎はここから出る。ブースターは後ろ、ジェットパックは下へ噴く
var boost_exits: Array[Vector3] = []
var jet_exits: Array[Vector3] = []
## ジェットパックの見た目（外しているときは隠す）と、チェーンフックの発射機（付けていなければ null）
var _jetpack: Node3D
var _hook_launcher: Node3D
var _prev: Transform3D
var _curr: Transform3D


## frame_model はフレームのモデルのパス（parts.json の model）。多脚フレームのモデルなら蟻型の脚で歩かせる
func setup(target: RobotBody, color: Color, frame_model: String = MODEL_PATH) -> void:
	body = target
	_color = color
	var spider: bool = frame_model == MODEL_PATH
	var hips: Array[Vector3] = []
	if spider:
		hips = _build_from_model(color)
		if hips.is_empty():
			_build_body(color)
	elif not _build_frame_model(frame_model, color):
		_build_frame_box(color)
	_weapon_marks = Node3D.new()
	_weapon_marks.position.y = _mount_dy
	add_child(_weapon_marks)
	_skill_marks = Node3D.new()
	_skill_marks.position.y = _mount_dy
	add_child(_skill_marks)
	_build_jetpack(color)
	_add_jet_flames()
	_curr = body.global_transform
	_prev = _curr
	global_transform = _curr
	if spider:
		legs = AntLegs.new()
		add_child(legs)
		legs.setup(body, self, METAL, DARK, color, hips)


## 多脚以外のフレームのモデルを置く。長さと幅が当たり判定の箱に収まる大きさにそろえ、前後左右の真ん中を機体の中心に、
## 底を地面（機体の中心から rest_height 下）に合わせる。モデルがなければ false
func _build_frame_model(path: String, color: Color) -> bool:
	var model: Node3D = PartModels.instantiate(path)
	if model == null:
		return false
	var box: AABB = PartModels.bounds(model)
	var s: float = minf(body.size.x * FRAME_FOOTPRINT / maxf(box.size.x, 0.001),
		body.size.z * FRAME_FOOTPRINT / maxf(box.size.z, 0.001))
	var c: Vector3 = box.get_center()
	model.scale = Vector3.ONE * s
	model.position = Vector3(-c.x * s, -body.rest_height() - box.position.y * s, -c.z * s)
	# モデルの上の端が箱の上より低ければ（軽量の車など）、その分だけ武器とスキルの印を下げる
	_mount_dy = minf(0.0, model.position.y + box.end.y * s - body.size.y * 0.5)
	# 武器とスキルの付け位置（モデルの weapon_N / skill_N）。付けるパーツはフレームの倍率で伸ばさない
	for t: Transform3D in PartModels.mounts(model, PartModels.MOUNT_WEAPON):
		_weapon_mounts.append(Transform3D(Basis.IDENTITY, model.transform * t.origin))
	for t: Transform3D in PartModels.mounts(model, PartModels.MOUNT_SKILL):
		_skill_mounts.append(Transform3D(Basis.IDENTITY, model.transform * t.origin))
	add_child(model)
	PartModels.roughen(model, color)
	return true


## モデルがないときの仮の車体：当たり判定の箱と同じ大きさの鉄板の箱と、上に機体の色の板、下の黒いタイヤ
func _build_frame_box(color: Color) -> void:
	var s: Vector3 = body.size
	_box(s, Vector3.ZERO, METAL)
	_box(Vector3(s.x * 0.8, 0.08, s.z * 0.8), Vector3(0, s.y * 0.5 + 0.04, 0), color)
	var wheel_h: float = body.rest_height() - s.y * 0.5
	for sx: float in [-0.32, 0.32]:
		for sz: float in [-1.0, 1.0]:
			_box(Vector3(0.6, wheel_h + 0.3, 0.25), Vector3(s.x * sx, -s.y * 0.5 - wheel_h * 0.5 + 0.15, sz * (s.z * 0.5 + 0.1)), DARK)


## モデルの胴体を置き、脚の付け根（機体から見た位置）を返す。モデルがなければ空を返す
## モデルの脚（leg_N_limb）は固い1つの塊なので使わず、脚は ant_legs.gd が腿とすねを計算して描く
func _build_from_model(color: Color) -> Array[Vector3]:
	var model: Node3D = PartModels.instantiate(MODEL_PATH)
	if model == null:
		return []
	var leg_marks: Array[Transform3D] = PartModels.mounts(model, "leg_")
	var gun_marks: Array[Transform3D] = PartModels.mounts(model, PartModels.MOUNT_WEAPON)
	var skill_marks: Array[Transform3D] = PartModels.mounts(model, PartModels.MOUNT_SKILL)
	var core: Node = model.find_child("body", true, false)
	if core == null or not (core is Node3D) or leg_marks.size() != 6:
		model.free()
		return []
	# 胴体以外（脚の塊など）を外す。目印は位置を読んだので要らない
	for c: Node in model.get_children():
		if c != core and not c.is_ancestor_of(core):
			model.remove_child(c)
			c.free()
	PartModels.roughen(model, color)
	var box: AABB = PartModels.bounds(model)
	var s: float = body.size.x * MODEL_LENGTH_RATIO / maxf(box.size.x, 0.001)
	var center: Vector3 = box.get_center()
	model.scale = Vector3.ONE * s
	model.position = -center * s
	add_child(model)
	var hips: Array[Vector3] = []
	for m: Transform3D in leg_marks:
		hips.append((m.origin - center) * s)
	# 背中のスキルの付け位置（ブースターを載せる）。銃の付け根には下の銃身があるので、武器は決まった位置に付ける
	for m: Transform3D in skill_marks:
		_skill_mounts.append(Transform3D(Basis.IDENTITY, (m.origin - center) * s))
	# 頭の前の銃の付け根に、2本の銃身（真鍮の締め具つき）を付ける
	for m: Transform3D in gun_marks:
		var p: Vector3 = (m.origin - center) * s
		var barrel := _cyl(0.05, 0.9, p + Vector3(0.45, 0, 0), DARK)
		barrel.rotation = Vector3(0, 0, PI * 0.5)
		var collar := _cyl(0.09, 0.16, p + Vector3(0.12, 0, 0), BRASS)
		collar.rotation = Vector3(0, 0, PI * 0.5)
	return hips


## 前は +x。頭（機銃つき）・胸（脚の付け根、上にミサイル箱）・腹（大きい装甲）の3つに分ける（蟻の体の分かれ方）
func _build_body(color: Color) -> void:
	# 胸
	_box(Vector3(0.95, 0.5, 0.95), Vector3(0.2, 0.0, 0), METAL)
	_box(Vector3(0.85, 0.1, 0.85), Vector3(0.2, 0.3, 0), color)
	# 胸の下の脚の付け根の張り出し
	_box(Vector3(0.95, 0.22, 1.1), Vector3(0.15, -0.12, 0), DARK)
	# 首と頭
	_box(Vector3(0.25, 0.25, 0.35), Vector3(0.75, 0.05, 0), DARK)
	_box(Vector3(0.55, 0.42, 0.7), Vector3(1.05, 0.08, 0), METAL)
	_box(Vector3(0.06, 0.16, 0.5), Vector3(1.34, 0.14, 0), DARK)  # 目の帯（前が分かる印）
	_box(Vector3(0.4, 0.08, 0.55), Vector3(1.0, 0.32, 0), color)
	# 大顎の代わりの2本の機銃（真鍮の締め具つき）
	for sz: float in [-1.0, 1.0]:
		var barrel := _cyl(0.05, 1.0, Vector3(1.75, -0.08, sz * 0.2), DARK)
		barrel.rotation = Vector3(0, 0, PI * 0.5)
		var collar := _cyl(0.1, 0.18, Vector3(1.45, -0.08, sz * 0.2), BRASS)
		collar.rotation = Vector3(0, 0, PI * 0.5)
		# 触角
		var ant := _cyl(0.025, 0.8, Vector3(1.35, 0.55, sz * 0.18), DARK)
		ant.rotation = Vector3(sz * 0.35, 0, -0.75)
	# くびれ（胸と腹のつなぎ）
	var waist := _cyl(0.15, 0.4, Vector3(-0.4, 0.02, 0), DARK)
	waist.rotation = Vector3(0, 0, PI * 0.5)
	# 腹（大きい装甲の箱。上に機体の色の板）
	_box(Vector3(1.0, 0.7, 1.05), Vector3(-0.95, 0.12, 0), METAL)
	_box(Vector3(0.9, 0.12, 0.95), Vector3(-0.95, 0.5, 0), color)
	_box(Vector3(0.35, 0.5, 0.85), Vector3(-1.5, 0.05, 0), METAL.darkened(0.1))
	# 胸の上のミサイル箱と、正面の赤い発射口
	_box(Vector3(0.6, 0.28, 0.42), Vector3(0.15, 0.5, 0), DARK)
	for sz: float in [-1.0, 1.0]:
		var lamp := _cyl(0.07, 0.04, Vector3(0.46, 0.5, sz * 0.1), LAMP)
		lamp.rotation = Vector3(0, 0, PI * 0.5)


## 付けている武器（parts.json の武器のID）の見た目を作り直す。リフターとロケットはチームのモデルで、
## フレームの武器の付け位置に順に付ける（なければリフターは前の下、ロケットは上の横）。ハンマーは胸の上
func set_weapons(ids: Array) -> void:
	for c: Node in _weapon_marks.get_children():
		c.queue_free()
	hammer_arms.clear()
	_swing_t = -1.0
	var size: Vector3 = body.size
	var used: int = 0  # 使ったフレームの武器の付け位置の数
	for id: Variant in ids:
		match str(id):
			"weapon_hammer":
				_add_hammer(size)
			"weapon_lifter":
				var lm: Transform3D = _weapon_mount(used, Vector3(size.x * 0.5 - 0.2, -size.y * 0.3, 0))
				used += 1
				if _attach(LIFTER_PATH, lm, LIFTER_SIZE, false, _weapon_marks) == null:
					var plate := BoxMesh.new()
					plate.size = Vector3(0.7, 0.08, size.z * 0.8)
					var mi := _add(plate, Vector3(size.x * 0.5 + 0.3, -size.y * 0.35, 0), LIFTER_COLOR)
					mi.rotation = Vector3(0, 0, deg_to_rad(12.0))  # 先を少し下げた、すくい上げる板
					mi.reparent(_weapon_marks, false)
			"weapon_rocket":
				var rm: Transform3D = _weapon_mount(used, Vector3(-size.x * 0.05, size.y * 0.5 + 0.28, size.z * 0.25))
				used += 1
				if _attach(ROCKET_PATH, rm, ROCKET_SIZE, false, _weapon_marks) == null:
					var tube := CylinderMesh.new()
					tube.top_radius = 0.16
					tube.bottom_radius = 0.16
					tube.height = 1.1
					var mt := _add(tube, Vector3(size.x * 0.1, size.y * 0.5 + 0.2, size.z * 0.3), LAUNCHER_COLOR)
					mt.rotation = Vector3(0, 0, PI * 0.5 - deg_to_rad(15.0))  # 前（+x）へ、少し上向き
					mt.reparent(_weapon_marks, false)


## k 番目に使う武器の付け位置。フレームのモデルに付け位置があればそこ、なければ fallback（機体から見た位置）
func _weapon_mount(k: int, fallback: Vector3) -> Transform3D:
	if k < _weapon_mounts.size():
		var m: Transform3D = _weapon_mounts[k]
		m.origin.y -= _mount_dy  # 入れ物ごと _mount_dy 下げてあるので、モデルの付け位置はその分だけ戻す
		return m
	return Transform3D(Basis.IDENTITY, fallback)


## 武器やスキルのモデルを付け位置に付ける（view/arena/robot_view.gd と同じ付け方）。武器はモデルの後ろの面を付け位置に当てて
## 前（+x）へ伸ばし、スキル（on_top）は底を付け位置に乗せる。一番長い辺を size（m）にそろえる。
## モデルを入れた入れ物（倍率と位置ずらし。親は付け位置の入れ物）を返し、モデルがなければ null
func _attach(path: String, mount: Transform3D, size: float, on_top: bool, parent: Node3D) -> Node3D:
	var model: Node3D = PartModels.instantiate(path)
	if model == null:
		return null
	var box: AABB = PartModels.bounds(model)
	var s: float = PartModels.fit_scale(box, size)
	var c: Vector3 = box.get_center()
	var offset: Vector3 = Vector3(-c.x, -box.position.y, -c.z) if on_top else Vector3(-box.position.x, -c.y, -c.z)
	var holder := Node3D.new()
	holder.transform = mount
	var inner := Node3D.new()
	inner.scale = Vector3.ONE * s
	inner.position = offset * s
	inner.add_child(model)
	holder.add_child(inner)
	parent.add_child(holder)
	PartModels.roughen(model, _color)
	return inner


## ハンマーを胸の上に付ける。軸（pivot_0）を回る中心にして、頭の先が機体の前 HAMMER_FRONT に届く大きさにそろえる。
## モデルがなければ、箱で仮の腕と頭を作る
func _add_hammer(size: Vector3) -> void:
	var arm := Node3D.new()
	arm.position = Vector3(size.x * HAMMER_PIVOT_X, size.y * 0.5 + HAMMER_PIVOT_LIFT, 0)
	arm.rotation = Vector3(0, 0, deg_to_rad(HAMMER_REST_DEG))
	_weapon_marks.add_child(arm)
	hammer_arms.append(arm)
	var front: float = size.x * 0.5 + HAMMER_FRONT - arm.position.x
	var model: Node3D = PartModels.instantiate(HAMMER_PATH)
	if model == null:
		var stick := _box(Vector3(front - 0.3, 0.12, 0.12), Vector3((front - 0.3) * 0.5, 0, 0), LAUNCHER_COLOR)
		stick.reparent(arm, false)
		var head := _box(Vector3(0.35, 0.7, 0.55), Vector3(front - 0.17, 0, 0), DARK)
		head.reparent(arm, false)
		return
	var box: AABB = PartModels.bounds(model)
	var pivots: Array[Transform3D] = PartModels.mounts(model, "pivot_")
	var pivot: Vector3 = pivots[0].origin if not pivots.is_empty() else Vector3(box.position.x, box.get_center().y, 0)
	var s: float = front / maxf(box.end.x - pivot.x, 0.001)
	model.scale = Vector3.ONE * s
	model.position = -pivot * s
	arm.add_child(model)
	PartModels.roughen(model, _color)


## ハンマーを振る（画面が試合の記録の「振り上げ」を見て呼ぶ）。windup 秒で振り上げ、続けて振り下ろす
func swing_hammer(windup: float) -> void:
	if hammer_arms.is_empty():
		return
	_windup = maxf(windup, 0.01)
	_swing_t = 0.0


## 振り始めてから t 秒の腕の角度（度）。振り上げ → 振り下ろし → 叩いたまま → 構えに戻す
func _hammer_angle(t: float) -> float:
	if t < _windup:
		var u: float = t / _windup
		return lerpf(HAMMER_REST_DEG, HAMMER_RAISE_DEG, 1.0 - (1.0 - u) * (1.0 - u))
	t -= _windup
	if t < HAMMER_SLAM_SEC:
		return lerpf(HAMMER_RAISE_DEG, HAMMER_SLAM_DEG, t / HAMMER_SLAM_SEC)
	t -= HAMMER_SLAM_SEC
	if t < HAMMER_HOLD_SEC:
		return HAMMER_SLAM_DEG
	t -= HAMMER_HOLD_SEC
	return lerpf(HAMMER_SLAM_DEG, HAMMER_REST_DEG, clampf(t / HAMMER_BACK_SEC, 0.0, 1.0))


func _swing_total() -> float:
	return _windup + HAMMER_SLAM_SEC + HAMMER_HOLD_SEC + HAMMER_BACK_SEC


## 付けているスキル（parts.json のスキルのID）の見た目を作り直す。ブースターはチームのモデルを背中の後ろ寄り
## （フレームのスキルの付け位置があれば、1つめの前後と高さで左右の真ん中）に載せ、噴射口2つから後ろへ炎を出す
func set_skills(ids: Array) -> void:
	for c: Node in _skill_marks.get_children():
		c.queue_free()
	_boost_flames.clear()
	boost_exits.clear()
	var size: Vector3 = body.size
	if not ids.has("skill_booster"):
		return
	var at := Vector3(-size.x * 0.3, size.y * 0.5, 0)
	if not _skill_mounts.is_empty():
		at = Vector3(_skill_mounts[0].origin.x, _skill_mounts[0].origin.y - _mount_dy, 0)
	var inner: Node3D = _attach(BOOSTER_PATH, Transform3D(Basis.IDENTITY, at), BOOSTER_SIZE, true, _skill_marks)
	if inner != null:
		var xf: Transform3D = (inner.get_parent() as Node3D).transform * inner.transform
		for e: Vector3 in BOOSTER_EXITS:
			boost_exits.append(_skill_marks.position + xf * e)
	else:
		for sz: float in [-1.0, 1.0]:
			var nozzle := CylinderMesh.new()
			nozzle.top_radius = 0.14
			nozzle.bottom_radius = 0.18
			nozzle.height = 0.35
			var mn := _add(nozzle, Vector3(-size.x * 0.5 - 0.12, size.y * 0.1, sz * size.z * 0.25), BOOSTER_COLOR)
			mn.rotation = Vector3(0, 0, PI * 0.5)  # 後ろ（-x）へ向ける
			mn.reparent(_skill_marks, false)
			boost_exits.append(_skill_marks.position + Vector3(-size.x * 0.5 - 0.3, size.y * 0.1, sz * size.z * 0.25))
	# 噴射：芯に明るい輪の並ぶ強い炎。光は1つめの噴射口だけ
	for k: int in boost_exits.size():
		var th := ThrusterFx.new()
		_skill_marks.add_child(th)
		th.setup(BOOST_EXIT_R, BOOST_FLAME_LEN, true, k == 0)
		_boost_flames.append(th)


## ジェットパック：胴の左右に張り出した腕の先に、縦のタンク（上は丸い）と下向きの噴射口を1つずつ。
## モデル（JETPACK_PATH）があればそれを置き、なければ筒と球で仮に組む。噴射口の出口を jet_exits に入れる。外しているときは _process が隠す
func _build_jetpack(color: Color) -> void:
	_jetpack = Node3D.new()
	add_child(_jetpack)
	jet_exits.clear()
	var size: Vector3 = body.size
	var half_w: float = size.z * 0.5 * FRAME_FOOTPRINT
	var x: float = size.x * JET_POD_X
	var y: float = size.y * 0.5 + _mount_dy - 0.05  # タンクの真ん中の高さ
	for sz: float in [-1.0, 1.0]:
		var z: float = sz * (half_w + JET_POD_OUT)
		var pod: Node3D = PartModels.instantiate(JETPACK_PATH)
		if pod != null:
			# モデルの腕は -z（右の胴）へ伸びる。左は y のまわりに半回りさせて胴へ向ける
			pod.transform = Transform3D(Basis(Vector3.UP, PI) if sz < 0.0 else Basis.IDENTITY, Vector3(x, y, z))
			_jetpack.add_child(pod)
			PartModels.roughen(pod, color)
			var ends: Array[Transform3D] = PartModels.mounts(pod, "exit_")
			var exit: Vector3 = ends[0].origin if not ends.is_empty() else Vector3(0, -JET_TANK_H * 0.5 - JET_NOZZLE_H, 0)
			jet_exits.append(pod.transform * exit)
			continue
		var parts: Array[MeshInstance3D] = []
		parts.append(_box(Vector3(0.16, 0.08, JET_POD_OUT + 0.2), Vector3(x, y + 0.1, sz * (half_w + JET_POD_OUT * 0.5 - 0.1)), DARK))
		parts.append(_cyl(JET_TANK_R, JET_TANK_H, Vector3(x, y, z), METAL))
		var dome := SphereMesh.new()
		dome.radius = JET_TANK_R
		dome.height = JET_TANK_R * 2.0
		parts.append(_add(dome, Vector3(x, y + JET_TANK_H * 0.5, z), METAL))
		parts.append(_cyl(JET_TANK_R + 0.012, 0.08, Vector3(x, y + 0.08, z), color))
		var bell := CylinderMesh.new()
		bell.top_radius = JET_TANK_R * 0.55
		bell.bottom_radius = JET_TANK_R * 0.95
		bell.height = JET_NOZZLE_H
		bell.radial_segments = 16
		var nozzle_y: float = y - JET_TANK_H * 0.5 - JET_NOZZLE_H * 0.5
		parts.append(_add(bell, Vector3(x, nozzle_y, z), DARK))
		for p: MeshInstance3D in parts:
			p.reparent(_jetpack, false)
		jet_exits.append(Vector3(x, nozzle_y - JET_NOZZLE_H * 0.5, z))


## ジェットパックの噴射：左右の噴射口から下へ。光は1つめだけ。ジェットパックの見た目と一緒に隠れる
func _add_jet_flames() -> void:
	for k: int in jet_exits.size():
		var th := ThrusterFx.new()
		_jetpack.add_child(th)
		th.setup(JET_TANK_R * 0.9, JET_FLAME_LEN, false, k == 0)
		_jet_flames.append(th)
		_jet_ground.append(null)


## チェーンフックの発射機を付け外しする。tip は機体から見た撃ち出す位置（Hook3D.muzzle と同じ所）で、
## 発射機の先（釣り針の付け根）をそこに合わせる。モデルがなければ筒で仮に描く
func set_hook(on: bool, tip: Vector3) -> void:
	if _hook_launcher != null:
		_hook_launcher.queue_free()
		_hook_launcher = null
	if not on:
		return
	_hook_launcher = Node3D.new()
	add_child(_hook_launcher)
	var model: Node3D = PartModels.instantiate(HOOK_PATH)
	if model == null:
		var barrel := _cyl(0.08, HOOK_SIZE, tip - Vector3(HOOK_SIZE * 0.5, 0, 0), DARK)
		barrel.rotation = Vector3(0, 0, PI * 0.5)
		barrel.reparent(_hook_launcher, false)
		return
	var box: AABB = PartModels.bounds(model)
	var head_from: float = box.end.x - HOOK_HEAD_LEN
	for n: Node in model.find_children("*", "MeshInstance3D", true, false):
		if _origin_in(model, n as Node3D).x > head_from:
			(n as Node3D).visible = false
	var s: float = PartModels.fit_scale(box, HOOK_SIZE)
	var c: Vector3 = box.get_center()
	model.scale = Vector3.ONE * s
	model.position = tip - Vector3(head_from, c.y, c.z) * s
	_hook_launcher.add_child(model)
	PartModels.roughen(model, _color)


## n の位置を、root から見た位置で返す（root の中の入れ物の並びをたどる）
static func _origin_in(root: Node, n: Node3D) -> Vector3:
	var xf: Transform3D = n.transform
	var p: Node = n.get_parent()
	while p != null and p != root:
		if p is Node3D:
			xf = (p as Node3D).transform * xf
		p = p.get_parent()
	return xf.origin


func _physics_process(_delta: float) -> void:
	if not is_instance_valid(body):
		return
	var now: Transform3D = body.global_transform
	# 置き直したとき（大きく飛んだとき）は、前の位置からなめらかにつながない
	_prev = now if _curr.origin.distance_to(now.origin) > JUMP_DIST else _curr
	_curr = now
	# ジェットパックの噴射の先に床があれば、砂ぼこりを出す所として覚える（床を探すのは物理の刻みの中だけ）
	var on: bool = jetting and body.has_jetpack and is_inside_tree()
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state if on else null
	for k: int in _jet_ground.size():
		_jet_ground[k] = null
		if space == null:
			continue
		var from: Vector3 = now * jet_exits[k]
		var q := PhysicsRayQueryParameters3D.create(from, from - now.basis.y * ThrusterFx.DUST_RANGE, StageBuilder.LAYER_STAGE)
		var hit: Dictionary = space.intersect_ray(q)
		if not hit.is_empty():
			_jet_ground[k] = hit["position"]


func _process(delta: float) -> void:
	if not is_instance_valid(body):
		return
	var t: float = Engine.get_physics_interpolation_fraction()
	global_transform = _prev.interpolate_with(_curr, t)
	if _swing_t >= 0.0:
		_swing_t += delta
		var deg: float = HAMMER_REST_DEG if _swing_t >= _swing_total() else _hammer_angle(_swing_t)
		for arm: Node3D in hammer_arms:
			arm.rotation = Vector3(0, 0, deg_to_rad(deg))
		if _swing_t >= _swing_total():
			_swing_t = -1.0
	if _jetpack != null:
		_jetpack.visible = body.has_jetpack
	# 噴射：ブースターは機体の後ろへ、ジェットパックは機体の下へ噴く
	var xf: Transform3D = global_transform
	for k: int in _boost_flames.size():
		(_boost_flames[k] as ThrusterFx).update(boosting, xf * boost_exits[k], -xf.basis.x, delta)
	var jet_on: bool = jetting and body.has_jetpack
	for k: int in _jet_flames.size():
		(_jet_flames[k] as ThrusterFx).update(jet_on, xf * jet_exits[k], -xf.basis.y, delta, _jet_ground[k])


func _box(size: Vector3, pos: Vector3, color: Color) -> MeshInstance3D:
	var m := BoxMesh.new()
	m.size = size
	return _add(m, pos, color)


func _cyl(radius: float, height: float, pos: Vector3, color: Color) -> MeshInstance3D:
	var m := CylinderMesh.new()
	m.top_radius = radius
	m.bottom_radius = radius
	m.height = height
	m.radial_segments = 12
	return _add(m, pos, color)


func _add(mesh: Mesh, pos: Vector3, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.55
	m.metallic = 0.3
	mi.material_override = m
	add_child(mi)
	return mi
