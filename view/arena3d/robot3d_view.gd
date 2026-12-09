# 3D物理の実験の機体の見た目。多脚フレームは蟻型の6本脚（胴体は frame_spider.glb の "body"、なければ箱や円柱で仮に組む）。
# ほかのフレームは parts.json のモデルを当たり判定の箱の大きさにそろえて置き、底を地面に合わせる（なければ箱とタイヤ）。
# 物理の体の位置と向きを読んで写すだけ。
# 物理は1秒に60回、描画はそれより速いことがあるので、前後2回の刻みの間をなめらかにつなぐ。脚は ant_legs.gd が歩かせる。
extends Node3D

const RobotBody := preload("res://battle3d/robot_body.gd")
const AntLegs := preload("res://view/arena3d/ant_legs.gd")
const PartModels := preload("res://view/arena/part_models.gd")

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
const BOOST_FLAME_COLOR := Color(1.0, 0.6, 0.2)

var body: RobotBody
var legs: AntLegs
## 武器の印を入れる入れ物（付け替えたら作り直す）
var _weapon_marks: Node3D
## スキルの印を入れる入れ物と、ブースターの炎（使っている間だけ見せる）
var _skill_marks: Node3D
var _boost_flames: Array[MeshInstance3D] = []
## ブースターが効いているか（画面が毎フレーム入れる）
var boosting: bool = false
## ジェットパックの炎（機体の底から下へ。噴かしている間だけ見せる）と、噴かしているか（画面が毎フレーム入れる）
var _jet_flames: Array[MeshInstance3D] = []
var jetting: bool = false
## ハンマーの腕（軸で回す入れ物）と、振り始めてからの秒数（負なら振っていない）、振り上げにかける秒数
var hammer_arms: Array[Node3D] = []
var _swing_t: float = -1.0
var _windup: float = 0.3
var _color: Color = Color.WHITE
## 武器とスキルの印を下げる量。フレームのモデルが当たり判定の箱より低いとき、印がモデルの上に乗るように
var _mount_dy: float = 0.0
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


## 付けている武器（parts.json の武器のID）の印を作り直す。リフターは前の下の板、ロケットは上の筒、ハンマーはモデル
func set_weapons(ids: Array) -> void:
	for c: Node in _weapon_marks.get_children():
		c.queue_free()
	hammer_arms.clear()
	_swing_t = -1.0
	var size: Vector3 = body.size
	for id: Variant in ids:
		match str(id):
			"weapon_hammer":
				_add_hammer(size)
			"weapon_lifter":
				var plate := BoxMesh.new()
				plate.size = Vector3(0.7, 0.08, size.z * 0.8)
				var mi := _add(plate, Vector3(size.x * 0.5 + 0.3, -size.y * 0.35, 0), LIFTER_COLOR)
				mi.rotation = Vector3(0, 0, deg_to_rad(12.0))  # 先を少し下げた、すくい上げる板
				mi.reparent(_weapon_marks, false)
			"weapon_rocket":
				var tube := CylinderMesh.new()
				tube.top_radius = 0.16
				tube.bottom_radius = 0.16
				tube.height = 1.1
				var mt := _add(tube, Vector3(size.x * 0.1, size.y * 0.5 + 0.2, size.z * 0.3), LAUNCHER_COLOR)
				mt.rotation = Vector3(0, 0, PI * 0.5 - deg_to_rad(15.0))  # 前（+x）へ、少し上向き
				mt.reparent(_weapon_marks, false)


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


## 付けているスキル（parts.json のスキルのID）の印を作り直す。ブースターは後ろの噴射口2つと、使っている間の炎
func set_skills(ids: Array) -> void:
	for c: Node in _skill_marks.get_children():
		c.queue_free()
	_boost_flames.clear()
	var size: Vector3 = body.size
	if not ids.has("skill_booster"):
		return
	for sz: float in [-1.0, 1.0]:
		var nozzle := CylinderMesh.new()
		nozzle.top_radius = 0.14
		nozzle.bottom_radius = 0.18
		nozzle.height = 0.35
		var mn := _add(nozzle, Vector3(-size.x * 0.5 - 0.12, size.y * 0.1, sz * size.z * 0.25), BOOSTER_COLOR)
		mn.rotation = Vector3(0, 0, PI * 0.5)  # 後ろ（-x）へ向ける
		mn.reparent(_skill_marks, false)
		var flame := SphereMesh.new()
		flame.radius = 0.22
		flame.height = 0.6
		var mf := _add(flame, Vector3(-size.x * 0.5 - 0.5, size.y * 0.1, sz * size.z * 0.25), BOOST_FLAME_COLOR)
		mf.rotation = Vector3(0, 0, PI * 0.5)
		var m := mf.material_override as StandardMaterial3D
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mf.visible = false
		mf.reparent(_skill_marks, false)
		_boost_flames.append(mf)


## ジェットパックの炎：機体の底の四隅寄りから下へ伸びる4つ（ブースターと同じ色）
func _add_jet_flames() -> void:
	var size: Vector3 = body.size
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			var flame := CylinderMesh.new()
			flame.top_radius = 0.16
			flame.bottom_radius = 0.02
			flame.height = 0.7
			var mf := _add(flame, Vector3(sx * size.x * 0.25, -size.y * 0.5 - 0.4, sz * size.z * 0.25), BOOST_FLAME_COLOR)
			(mf.material_override as StandardMaterial3D).shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mf.visible = false
			_jet_flames.append(mf)


func _physics_process(_delta: float) -> void:
	if not is_instance_valid(body):
		return
	var now: Transform3D = body.global_transform
	# 置き直したとき（大きく飛んだとき）は、前の位置からなめらかにつながない
	_prev = now if _curr.origin.distance_to(now.origin) > JUMP_DIST else _curr
	_curr = now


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
	for fl: MeshInstance3D in _boost_flames:
		fl.visible = boosting
		if boosting:
			fl.scale = Vector3.ONE * (0.8 + 0.4 * absf(sin(float(Time.get_ticks_msec()) * 0.05)))
	for k: int in _jet_flames.size():
		var jf: MeshInstance3D = _jet_flames[k]
		jf.visible = jetting
		if jetting:
			jf.scale = Vector3(1.0, 0.8 + 0.5 * absf(sin(float(Time.get_ticks_msec()) * 0.04 + float(k))), 1.0)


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
