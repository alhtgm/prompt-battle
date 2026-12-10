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

## 武器の印の色（モデルがないときの仮の形）
const LIFTER_COLOR := Color(0.75, 0.6, 0.15)
const LAUNCHER_COLOR := Color(0.35, 0.37, 0.4)
const BOOSTER_COLOR := Color(0.25, 0.25, 0.27)
const STEEL := Color(0.62, 0.62, 0.6)

## 武器のモデル（assets/models/chassis/weapon_*.glb。前は +x、後ろの面が x=0、底が y=0。tip が先、spin は回る部分）。
## place：front（前の左右か真ん中）、low（前の真ん中の下。すくう・押す武器）、top（上。撃つ武器）。
## size：機体の長さに対する武器の長さ（bumper は機体の幅に対する武器の幅）
const WEAPON_LOOKS: Dictionary = {
	"weapon_drill": {"place": "front", "size": 0.6, "spin_axis": Vector3.RIGHT},
	"weapon_saw": {"place": "front", "size": 0.55, "spin_axis": Vector3.BACK},
	"weapon_spike": {"place": "front", "size": 0.55},
	"weapon_flamethrower": {"place": "front", "size": 0.5},
	"weapon_lifter": {"place": "low", "size": 0.5},
	"weapon_bumper": {"place": "low", "size": 1.05, "by_width": true},
	"weapon_mg": {"place": "top", "size": 0.55, "spin_axis": Vector3.RIGHT, "spin_on": "fire"},
	"weapon_rocket": {"place": "top", "size": 0.42},
}
const WEAPON_MODEL_DIR: String = "res://assets/models/chassis/"
## 武器の動き方（parts.json の behavior）ごとの、先の位置を探す武器の ID の順
const TIP_IDS: Dictionary = {
	"grind": ["weapon_drill", "weapon_saw"], "flame": ["weapon_flamethrower"], "strike": ["weapon_spike"],
	"ram": ["weapon_bumper"], "lift": ["weapon_lifter"], "shoot": ["weapon_mg", "weapon_rocket"],
}
## 回る部分（ドリルの刃・丸ノコの刃）の回る速さ（ラジアン/秒）：削っている間と、ふだん（空回り）。速さが変わる早さ（1秒あたり）
const SPIN_SPEED: float = 42.0
const SPIN_IDLE: float = 9.0
const SPIN_RAMP: float = 4.0
## 削っている間の武器の震え（m）と速さ（1秒あたりの揺れの回数のもと）
const GRIND_SHAKE: float = 0.02
const GRIND_SHAKE_HZ: float = 47.0
## 刃の熱：削っている間に赤く焼け（1秒で HEAT_UP）、離すと冷める（1秒で HEAT_DOWN）。焼けた色（明るさが 1 を超える分は光がにじむ）
const HEAT_UP: float = 0.8
const HEAT_DOWN: float = 0.35
const HEAT_COLOR := Color(2.4, 0.75, 0.2)
## 丸ノコの刃が速く回るときの残像の円盤（濃さの最大）
const BLUR_ALPHA: float = 0.45
## ガトリングの銃身：撃っている間の回る速さ（ラジアン/秒）、回り始めの早さと、止まるまでの遅さ（1秒あたり）。
## 撃ち続けると銃身が焼け（1秒で FIRE_HEAT_UP）、止めると冷める
const FIRE_SPIN_SPEED: float = 40.0
const FIRE_SPIN_UP: float = 6.0
const FIRE_SPIN_DOWN: float = 1.1
const FIRE_HEAT_UP: float = 0.22
const FIRE_HEAT_DOWN: float = 0.18

var body: RobotBody
var legs: AntLegs
## 人型でない機体の見た目（胴体と足回りを選んだときだけ。蟻型のときは null）
var chassis: Chassis3DView
## 武器の印を入れる入れ物（付け替えたら作り直す）
var _weapon_marks: Node3D
## 武器の ID ごとの先の位置（この見た目から見た位置。炎・火花・弾が出る所）
var _tips: Dictionary = {}
## 回る部分（ドリルの刃・丸ノコの刃）。{ node, axis（回る軸。部品から見た向き）, blur（残像の円盤。なければ null） }。
## ふだんは空回りし、spinning（削っている）の間は速く回って震え、刃が焼ける
var _spin_parts: Array[Dictionary] = []
var spinning: bool = false
## 撃っている（ガトリングの銃身を回す）
var firing: bool = false
var _spin_clock: float = 0.0
## 削る刃の焼け具合（0〜1。一番焼けている部品）
var heat: float = 0.0
## 武器の ID ごとの、薬莢の出口（モデルの eject。この見た目から見た位置）
var _ejects: Dictionary = {}
## 見た目の本体（爆発で部品をばらすもの）。人型でない機体は chassis、蟻型は胴体のモデル
var look: Node3D
## 蟻型の前の武器の付け根（モデルの weapon_N。なければ空）
var _ant_front: Array[Vector3] = []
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
	if look == null:
		look = chassis if chassis != null else self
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
	look = model
	var hips: Array[Vector3] = []
	for m: Transform3D in leg_marks:
		hips.append((m.origin - center) * s)
	# 頭の前の銃の付け根に、2本の銃身（真鍮の締め具つき）を付ける
	for m: Transform3D in gun_marks:
		var p: Vector3 = (m.origin - center) * s
		_ant_front.append(p)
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


## 付けている武器（parts.json の武器のID）の見た目を作り直す。前の武器は胴体の前の左右（1つなら真ん中）、
## すくう・押す武器は前の真ん中の下、撃つ武器は上に付ける。モデルがなければ箱や円柱で仮に組む
func set_weapons(ids: Array) -> void:
	for c: Node in _weapon_marks.get_children():
		c.queue_free()
	_tips.clear()
	_ejects.clear()
	_spin_parts.clear()
	var size: Vector3 = body.size
	var fronts: Array = []
	var tops: Array = []
	for id: Variant in ids:
		var look: Dictionary = WEAPON_LOOKS.get(str(id), {})
		if look.is_empty():
			continue
		match str(look["place"]):
			"front":
				fronts.append(str(id))
			"top":
				tops.append(str(id))
			_:
				_place_weapon(str(id), look, _low_mount())
	var front_marks: Array[Vector3] = _front_mounts()
	for k: int in fronts.size():
		var at: Vector3 = (front_marks[0] + front_marks[1]) * 0.5 if fronts.size() == 1 else front_marks[k % 2]
		_place_weapon(fronts[k], WEAPON_LOOKS[fronts[k]], at)
	var top: Vector3 = _top_mount()
	for k: int in tops.size():
		var dz: float = 0.0 if tops.size() == 1 else (-1.0 if k == 0 else 1.0) * size.z * 0.22
		_place_weapon(tops[k], WEAPON_LOOKS[tops[k]], top + Vector3(0, 0, dz))


## 壊れて爆発したとき：胴体以外の見た目（脚・武器・スキルの部品）を消す（胴体の部品は爆発がばらす）
func on_destroyed() -> void:
	_weapon_marks.visible = false
	_skill_marks.visible = false
	if legs != null:
		legs.visible = false


## その動き方（parts.json の behavior）の武器の先の位置（この見た目から見た位置）。付けていなければ機体の前の真ん中
func weapon_tip(behavior: String) -> Vector3:
	for id: Variant in TIP_IDS.get(behavior, []):
		if _tips.has(id):
			return _tips[id]
	return Vector3(body.size.x * 0.5, 0, 0)


## 前の武器の付け根2つ（左・右）。人型でない機体は胴体の weapon_0・1、蟻型は頭の前、なければ箱の前の面
func _front_mounts() -> Array[Vector3]:
	var size: Vector3 = body.size
	if chassis != null and chassis.weapon_marks.size() >= 2:
		return [chassis.weapon_marks[0], chassis.weapon_marks[1]]
	if _ant_front.size() >= 2:
		return [_ant_front[0], _ant_front[1]]
	return [Vector3(size.x * 0.5, 0, -size.z * 0.25), Vector3(size.x * 0.5, 0, size.z * 0.25)]


## すくう・押す武器の付け根（前の真ん中の、地面に近い所）
func _low_mount() -> Vector3:
	var f: Array[Vector3] = _front_mounts()
	return Vector3(maxf(f[0].x, f[1].x), -body.rest_height() + body.size.y * 0.12, 0)


## 撃つ武器の付け根（上）。人型でない機体は胴体の weapon_2
func _top_mount() -> Vector3:
	if chassis != null and chassis.weapon_marks.size() >= 3:
		return chassis.weapon_marks[2]
	return Vector3(body.size.x * 0.05, body.size.y * 0.5, 0)


## 武器を1つ置く。front・top は付け根に後ろの面を合わせ（front は高さの真ん中、top は底）、low は底を付け根に
func _place_weapon(id: String, look: Dictionary, at: Vector3) -> void:
	var size: Vector3 = body.size
	var holder := Node3D.new()
	holder.position = at
	_weapon_marks.add_child(holder)
	var model: Node3D = PartModels.instantiate(WEAPON_MODEL_DIR + id + ".glb")
	if model == null:
		_tips[id] = at + _fallback_weapon(id, holder)
		return
	var box: AABB = PartModels.bounds(model)
	var want: float = float(look["size"]) * (size.z if bool(look.get("by_width", false)) else size.x)
	var s: float = want / maxf(box.size.z if bool(look.get("by_width", false)) else box.size.x, 0.001)
	var lift: float = 0.0 if str(look["place"]) != "front" else -box.get_center().y
	model.scale = Vector3.ONE * s
	model.position = Vector3(-box.position.x, lift - (box.position.y if str(look["place"]) != "front" else 0.0), -box.get_center().z) * s
	PartModels.roughen(model, Color(0, 0, 0, 0))
	holder.add_child(model)
	var tip_node: Node = model.find_child("tip", true, false)
	var tip: Vector3 = (tip_node as Node3D).position if tip_node is Node3D else Vector3(box.end.x, box.get_center().y, 0)
	_tips[id] = at + model.position + tip * s
	var spin: Node = model.find_child("spin", true, false)
	if spin is Node3D:
		_add_spin(spin as Node3D, look.get("spin_axis", Vector3.RIGHT), str(look.get("spin_on", "grind")))
	var eject: Node = model.find_child("eject", true, false)
	if eject is Node3D:
		_ejects[id] = at + model.position + (eject as Node3D).position * s


## モデルがないときの仮の形を holder に組み、先の位置（holder から見た位置）を返す
func _fallback_weapon(id: String, holder: Node3D) -> Vector3:
	var size: Vector3 = body.size
	var l: float = float(WEAPON_LOOKS[id]["size"]) * size.x
	var mi: MeshInstance3D
	match id:
		"weapon_lifter":
			var plate := BoxMesh.new()
			plate.size = Vector3(l, 0.08, size.z * 0.8)
			mi = _add(plate, Vector3(l * 0.5, 0.05, 0), LIFTER_COLOR)
			mi.rotation = Vector3(0, 0, deg_to_rad(-8.0))  # 先を少し下げた、すくい上げる板
		"weapon_bumper":
			var plate := BoxMesh.new()
			plate.size = Vector3(0.25, size.y * 0.5, size.z * 1.05)
			mi = _add(plate, Vector3(0.12, size.y * 0.25, 0), STEEL)
			l = 0.25
		"weapon_rocket", "weapon_mg":
			var tube := CylinderMesh.new()
			tube.top_radius = 0.16 if id == "weapon_rocket" else 0.08
			tube.bottom_radius = tube.top_radius
			tube.height = l
			mi = _add(tube, Vector3(l * 0.5, 0.2, 0), LAUNCHER_COLOR)
			mi.rotation = Vector3(0, 0, PI * 0.5)
		_:
			var cone := CylinderMesh.new()
			cone.top_radius = 0.0 if id != "weapon_saw" else size.y * 0.3
			cone.bottom_radius = size.y * (0.15 if id != "weapon_saw" else 0.3)
			cone.height = l if id != "weapon_saw" else 0.06
			mi = _add(cone, Vector3(l * 0.5, 0, 0), STEEL if id != "weapon_flamethrower" else DARK)
			mi.rotation = Vector3(0, 0, -PI * 0.5) if id != "weapon_saw" else Vector3(PI * 0.5, 0, 0)
	mi.reparent(holder, false)
	if WEAPON_LOOKS[id].has("spin_axis"):
		_add_spin(mi, Vector3.UP, str(WEAPON_LOOKS[id].get("spin_on", "grind")))  # 仮の形は円柱を倒して置いているので、円柱の軸（上）で回す
	return Vector3(l, 0, 0)


## 回る部分を登録する。trigger は回すきっかけ（"grind"：削っている間、"fire"：撃っている間）。
## 円盤の刃（丸ノコ）には、速く回るときの残像の円盤を重ねる。回る部分には焼けた色を重ねる
func _add_spin(node: Node3D, axis: Vector3, trigger: String = "grind") -> void:
	var blur: MeshInstance3D = null
	if axis == Vector3.BACK and node is MeshInstance3D:
		var box: AABB = (node as MeshInstance3D).get_aabb()
		var disc := CylinderMesh.new()
		disc.top_radius = box.size.x * 0.5
		disc.bottom_radius = box.size.x * 0.5
		disc.height = maxf(box.size.z, 0.01) * 1.3
		disc.radial_segments = 40
		blur = MeshInstance3D.new()
		blur.mesh = disc
		blur.rotation = Vector3(PI * 0.5, 0, 0)  # 円柱の軸（上）を回る軸（z）へ
		var m := StandardMaterial3D.new()
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color = Color(0.55, 0.55, 0.58, 0.0)
		m.metallic = 0.8
		m.roughness = 0.25
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		blur.material_override = m
		blur.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.get_parent().add_child(blur)
		blur.position = node.position
	var heat_mat := StandardMaterial3D.new()
	heat_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	heat_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	heat_mat.albedo_color = Color(0, 0, 0)
	for g: Node in [node] + node.find_children("*", "GeometryInstance3D", true, false):
		if g is GeometryInstance3D:
			(g as GeometryInstance3D).material_overlay = heat_mat
	_spin_parts.append({"node": node, "axis": axis, "blur": blur, "trigger": trigger, "rate": 0.0, "heat": 0.0,
		"mat": heat_mat})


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
	_animate_spin(delta)


## 回る部分を回す。削る刃はふだん空回りし、削っている間は速く回って焼け、武器が震える。
## ガトリングの銃身は撃っている間だけ回り（止めるとゆっくり止まる）、撃ち続けると焼ける
func _animate_spin(delta: float) -> void:
	if _spin_parts.is_empty():
		_weapon_marks.position = Vector3.ZERO
		return
	_spin_clock += delta
	var grind_fast: float = 0.0
	heat = 0.0
	for sp: Dictionary in _spin_parts:
		var fire: bool = str(sp["trigger"]) == "fire"
		var on: bool = firing if fire else spinning
		var want: float = 0.0
		if not body.disabled:
			want = (FIRE_SPIN_SPEED if on else 0.0) if fire else (SPIN_SPEED if on else SPIN_IDLE)
		var rate_k: float = (FIRE_SPIN_UP if on else FIRE_SPIN_DOWN) if fire else SPIN_RAMP
		var rate: float = lerpf(float(sp["rate"]), want, minf(1.0, rate_k * delta))
		sp["rate"] = rate
		var up: float = FIRE_HEAT_UP if fire else HEAT_UP
		var down: float = FIRE_HEAT_DOWN if fire else HEAT_DOWN
		var h: float = clampf(float(sp["heat"]) + (up if on else -down) * delta, 0.0, 1.0)
		sp["heat"] = h
		(sp["mat"] as StandardMaterial3D).albedo_color = HEAT_COLOR * (h * h)
		(sp["node"] as Node3D).rotate_object_local(sp["axis"], rate * delta)
		if not fire:
			heat = maxf(heat, h)
			var fast: float = clampf((rate - SPIN_IDLE) / (SPIN_SPEED - SPIN_IDLE), 0.0, 1.0)
			grind_fast = maxf(grind_fast, fast)
			var blur: MeshInstance3D = sp["blur"]
			if blur != null:
				var m := blur.material_override as StandardMaterial3D
				m.albedo_color.a = BLUR_ALPHA * fast
				blur.visible = fast > 0.02
	# 削っている間は武器が細かく震える（向きの違う2つの揺れを重ねる。乱数は使わない）
	var shake: float = GRIND_SHAKE * grind_fast if spinning else 0.0
	_weapon_marks.position = Vector3(sin(_spin_clock * GRIND_SHAKE_HZ), sin(_spin_clock * GRIND_SHAKE_HZ * 1.37 + 1.0),
		sin(_spin_clock * GRIND_SHAKE_HZ * 0.83 + 2.0)) * shake


## 武器 id の銃口（先）と薬莢の出口の、世界での位置。付けていなければ null
func muzzle_global(id: String) -> Variant:
	return to_global(_tips[id]) if _tips.has(id) else null


func eject_global(id: String) -> Variant:
	return to_global(_ejects[id]) if _ejects.has(id) else null


## 削る武器の種類（火花の出し方を変える）："saw"・"drill"・""（付けていない）
func grind_kind() -> String:
	if _tips.has("weapon_drill"):
		return "drill"
	if _tips.has("weapon_saw"):
		return "saw"
	return ""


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
