# 3D物理の実験の機体の見た目（蟻型の6本脚の戦車）。胴体は frame_spider.glb の "body" を使い、なければ箱や円柱で仮に組む。
# 物理の体の位置と向きを読んで写すだけ。
# 物理は1秒に60回、描画はそれより速いことがあるので、前後2回の刻みの間をなめらかにつなぐ。脚は ant_legs.gd が歩かせる。
extends Node3D

const RobotBody := preload("res://battle3d/robot_body.gd")
const AntLegs := preload("res://view/arena3d/ant_legs.gd")
const PartModels := preload("res://view/arena/part_models.gd")
const StageBuilder := preload("res://battle3d/stage_builder.gd")

## 蟻型の胴体のモデル。前は +x、上は +y。"body" が胴体、leg_N が脚の付け根の目印、weapon_N が銃の付け根の目印
const MODEL_PATH: String = "res://assets/models/parts/frame_spider.glb"
## 胴体の長さを、当たり判定の箱の長さのこの倍率にそろえる
const MODEL_LENGTH_RATIO: float = 1.3

## 1刻みでこれより大きく動いたら、置き直したとみなす
const JUMP_DIST: float = 3.0
## 体の上と真上の内積がこれ未満（大きく傾いた・ひっくり返った）なら、見た目の胴体が地面に沈まないように持ち上げる
## （見た目の胴体は物理の箱より大きいので、背中から落ちると沈む）。地面との余裕（m）と、下ろす速さ（1秒あたり）
const FLIP_DOT: float = 0.5
const GROUND_CLEAR: float = 0.02
const LIFT_SETTLE: float = 8.0
const METAL := Color(0.47, 0.5, 0.49)
const DARK := Color(0.17, 0.18, 0.19)
const BRASS := Color(0.85, 0.55, 0.15)
const LAMP := Color(0.85, 0.12, 0.1)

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
var _prev: Transform3D
var _curr: Transform3D
## 見た目の胴体の大きさ（この見た目の座標。脚と武器・スキルの印は入れない）
var _shell: AABB
## 体の真下の地面の高さ（物理の刻みで更新）と、見つかったか。沈まないように持ち上げている量
var _ground_y: float = 0.0
var _ground_hit: bool = false
var _lift: float = 0.0


func setup(target: RobotBody, color: Color) -> void:
	body = target
	var hips: Array[Vector3] = _build_from_model(color)
	if hips.is_empty():
		_build_body(color)
	_weapon_marks = Node3D.new()
	add_child(_weapon_marks)
	_skill_marks = Node3D.new()
	add_child(_skill_marks)
	_curr = body.global_transform
	_prev = _curr
	global_transform = _curr
	_shell = _local_bounds(self)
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


func _physics_process(_delta: float) -> void:
	if not is_instance_valid(body):
		return
	var now: Transform3D = body.global_transform
	# 置き直したとき（大きく飛んだとき）は、前の位置からなめらかにつながない
	_prev = now if _curr.origin.distance_to(now.origin) > JUMP_DIST else _curr
	_curr = now
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(now.origin, now.origin + Vector3.DOWN * 4.0, StageBuilder.LAYER_STAGE)
	var hit: Dictionary = space.intersect_ray(q)
	_ground_hit = not hit.is_empty()
	if _ground_hit:
		_ground_y = (hit["position"] as Vector3).y


func _process(_delta: float) -> void:
	if not is_instance_valid(body):
		return
	var t: float = Engine.get_physics_interpolation_fraction()
	global_transform = _prev.interpolate_with(_curr, t)
	_lift_off_ground(_delta)
	for fl: MeshInstance3D in _boost_flames:
		fl.visible = boosting
		if boosting:
			fl.scale = Vector3.ONE * (0.8 + 0.4 * absf(sin(float(Time.get_ticks_msec()) * 0.05)))


## ひっくり返っている間、見た目の胴体の一番低い所が地面より下に入らないように持ち上げる（上げるのはすぐ、下ろすのはなめらかに）
func _lift_off_ground(delta: float) -> void:
	var want: float = 0.0
	if _ground_hit and _shell.has_volume() and global_transform.basis.y.normalized().dot(Vector3.UP) < FLIP_DOT:
		var low: float = INF
		for c: int in 8:
			low = minf(low, (global_transform * _shell.get_endpoint(c)).y)
		want = maxf(0.0, _ground_y + GROUND_CLEAR - low)
	_lift = want if want >= _lift else lerpf(_lift, want, 1.0 - exp(-LIFT_SETTLE * delta))
	if _lift > 0.0:
		global_position.y += _lift


## n の下にある形（MeshInstance3D）をすべて囲む箱（この見た目の座標）
func _local_bounds(n: Node) -> AABB:
	var out := AABB()
	var first: bool = true
	for mi: Node in n.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		var box: AABB = (global_transform.affine_inverse() * m.global_transform) * m.get_aabb()
		out = box if first else out.merge(box)
		first = false
	return out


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
