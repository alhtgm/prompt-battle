# 3D物理の実験の機体の見た目（蟻型の6本脚の戦車）。胴体は frame_spider.glb の "body" を使い、なければ箱や円柱で仮に組む。
# 物理の体の位置と向きを読んで写すだけ。胴体と足回りの ID を渡すと、蟻型の代わりに chassis3d_view.gd で組む（見た目だけ）。
# 物理は1秒に60回、描画はそれより速いことがあるので、前後2回の刻みの間をなめらかにつなぐ。脚は ant_legs.gd が歩かせる。
extends Node3D

const RobotBody := preload("res://battle3d/robot_body.gd")
const AntLegs := preload("res://view/arena3d/ant_legs.gd")
const PartModels := preload("res://view/arena/part_models.gd")
const Chassis3DView := preload("res://view/arena3d/chassis3d_view.gd")
const BoostFlameView := preload("res://view/arena3d/boost_flame_view.gd")

## ブースターのモデル（後ろ向きの噴射口 nozzle_N の目印つき。前は +x）。なければ円柱で仮に組む
const BOOSTER_MODEL: String = "res://assets/models/chassis/booster.glb"
## ブースターの長さ（機体の当たり判定の箱の長さに対する割合）と、噴射口の半径（ブースターの長さに対する割合）
const BOOSTER_LENGTH_RATIO: float = 0.5
const NOZZLE_RADIUS_RATIO: float = 0.16

## 蟻型の胴体のモデル。前は +x、上は +y。"body" が胴体、leg_N が脚の付け根の目印、weapon_N が銃の付け根の目印
const MODEL_PATH: String = "res://assets/models/parts/frame_spider.glb"
## 胴体の長さを、当たり判定の箱の長さのこの倍率にそろえる
const MODEL_LENGTH_RATIO: float = 1.3

## 1刻みでこれより大きく動いたら、置き直したとみなす
const JUMP_DIST: float = 3.0
const METAL := Color(0.47, 0.5, 0.49)
const DARK := Color(0.17, 0.18, 0.19)
const BRASS := Color(0.85, 0.55, 0.15)
const LAMP := Color(0.85, 0.12, 0.1)

## 武器の印の色
const LIFTER_COLOR := Color(0.75, 0.6, 0.15)
const LAUNCHER_COLOR := Color(0.35, 0.37, 0.4)
const BOOSTER_COLOR := Color(0.25, 0.25, 0.27)

var body: RobotBody
var legs: AntLegs
## 人型でない機体の見た目（胴体と足回りを選んだときだけ。蟻型のときは null）
var chassis: Chassis3DView
## 武器の印を入れる入れ物（付け替えたら作り直す）
var _weapon_marks: Node3D
## スキルの印を入れる入れ物と、ブースターの炎（使っている間だけ見せる）
var _skill_marks: Node3D
var _boost_flames: Array[BoostFlameView] = []
## ブースターが効いているか（画面が毎フレーム入れる）
var boosting: bool = false
var _prev: Transform3D
var _curr: Transform3D


## body_id・loco_id（data/chassis3d.json の ID）を両方渡すと、その組み合わせで組む。空か組めなければ蟻型
func setup(target: RobotBody, color: Color, body_id: String = "", loco_id: String = "") -> void:
	body = target
	var hips: Array[Vector3] = []
	var use_chassis: bool = false
	if not body_id.is_empty() and not loco_id.is_empty():
		var data: Dictionary = Chassis3DView.load_data()
		chassis = Chassis3DView.new()
		add_child(chassis)
		var length: float = body.size.x * float(data.get("length_ratio", 1.0))
		use_chassis = chassis.build(data, body_id, loco_id, length, -body.rest_height(), color)
		if not use_chassis:
			chassis.queue_free()
			chassis = null
	if not use_chassis:
		hips = _build_from_model(color)
		if hips.is_empty():
			_build_body(color)
	_weapon_marks = Node3D.new()
	add_child(_weapon_marks)
	_skill_marks = Node3D.new()
	add_child(_skill_marks)
	_curr = body.global_transform
	_prev = _curr
	global_transform = _curr
	if chassis == null:
		legs = AntLegs.new()
		add_child(legs)
		legs.setup(body, self, METAL, DARK, color, hips)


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


## 付けている武器（parts.json の武器のID）の印を作り直す。リフターは前の下の板、ロケットは上の筒
func set_weapons(ids: Array) -> void:
	for c: Node in _weapon_marks.get_children():
		c.queue_free()
	var size: Vector3 = body.size
	for id: Variant in ids:
		match str(id):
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


## 付けているスキル（parts.json のスキルのID）の印を作り直す。ブースターは後ろ向きのジェット（モデル）と、使っている間の噴射
func set_skills(ids: Array) -> void:
	for c: Node in _skill_marks.get_children():
		c.queue_free()
	_boost_flames.clear()
	if not ids.has("skill_booster"):
		return
	var size: Vector3 = body.size
	# 置く場所：人型でない機体は胴体のスキルの付け根（上の後ろ寄り）、蟻型は腹の上の後ろ
	var base: Vector3 = Vector3(-size.x * 0.32, size.y * 0.5, 0)
	if chassis != null and not chassis.skill_marks.is_empty():
		base = chassis.skill_marks[0]
	var length: float = size.x * BOOSTER_LENGTH_RATIO
	var holder := Node3D.new()
	holder.position = base
	_skill_marks.add_child(holder)
	var nozzles: Array[Vector3] = []
	var model: Node3D = PartModels.instantiate(BOOSTER_MODEL)
	if model != null:
		var box: AABB = PartModels.bounds(model)
		var s: float = length / maxf(box.size.x, 0.001)
		var marks: Array[Transform3D] = PartModels.mounts(model, "nozzle_")
		# 底を付け根に合わせ、前後の真ん中を付け根に置く
		var off := Vector3(-box.get_center().x, -box.position.y, -box.get_center().z)
		model.scale = Vector3.ONE * s
		model.position = off * s
		PartModels.roughen(model, Color(0, 0, 0, 0))
		holder.add_child(model)
		for m: Transform3D in marks:
			nozzles.append((m.origin + off) * s)
	if nozzles.is_empty():
		# モデルがないとき：後ろ向きの噴射口2つを円柱で仮に組む
		for sz: float in [-1.0, 1.0]:
			var nozzle := CylinderMesh.new()
			nozzle.top_radius = length * NOZZLE_RADIUS_RATIO * 0.8
			nozzle.bottom_radius = length * NOZZLE_RADIUS_RATIO
			nozzle.height = length * 0.6
			var mn := _add(nozzle, base + Vector3(-length * 0.2, length * 0.18, sz * length * 0.25), BOOSTER_COLOR)
			mn.rotation = Vector3(0, 0, PI * 0.5)
			mn.reparent(holder, false)
			mn.position = Vector3(-length * 0.2, length * 0.18, sz * length * 0.25)
			nozzles.append(Vector3(-length * 0.5, length * 0.18, sz * length * 0.25))
	for k: int in nozzles.size():
		var fl := BoostFlameView.new()
		fl.position = nozzles[k]
		holder.add_child(fl)
		fl.setup(length * NOZZLE_RADIUS_RATIO, float(k) * 1.7)
		_boost_flames.append(fl)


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
	if chassis != null:
		chassis.animate(body.linear_velocity.dot(body.global_transform.basis.x), delta)
	for fl: BoostFlameView in _boost_flames:
		fl.active = boosting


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
