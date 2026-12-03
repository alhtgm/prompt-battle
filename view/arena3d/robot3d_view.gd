# 3D物理の実験の機体の見た目（仮の箱）。物理の体の位置と向きを読んで写すだけ。
# 物理は1秒に60回、描画はそれより速いことがあるので、前後2回の刻みの間をなめらかにつなぐ。
extends Node3D

const RobotBody := preload("res://battle3d/robot_body.gd")

## 1刻みでこれより大きく動いたら、置き直したとみなす
const JUMP_DIST: float = 3.0

## 武器の印の色
const LIFTER_COLOR := Color(0.75, 0.6, 0.15)
const LAUNCHER_COLOR := Color(0.35, 0.37, 0.4)
const BOOSTER_COLOR := Color(0.25, 0.25, 0.27)
const BOOST_FLAME_COLOR := Color(1.0, 0.6, 0.2)

var body: RobotBody
## 武器の印を入れる入れ物（付け替えたら作り直す）
var _weapon_marks: Node3D
## スキルの印を入れる入れ物と、ブースターの炎（使っている間だけ見せる）
var _skill_marks: Node3D
var _boost_flames: Array[MeshInstance3D] = []
## ブースターが効いているか（画面が毎フレーム入れる）
var boosting: bool = false
var _prev: Transform3D
var _curr: Transform3D


func setup(target: RobotBody, color: Color) -> void:
	body = target
	var size: Vector3 = body.size
	var hull := BoxMesh.new()
	hull.size = size
	_add(hull, Vector3.ZERO, color)
	# 前（+x）が分かる印：鼻先の明るい板と、上の細い線
	var nose := BoxMesh.new()
	nose.size = Vector3(0.12, size.y * 0.7, size.z * 0.9)
	_add(nose, Vector3(size.x * 0.5 + 0.06, 0, 0), color.lightened(0.6))
	var stripe := BoxMesh.new()
	stripe.size = Vector3(size.x * 0.6, 0.04, 0.2)
	_add(stripe, Vector3(size.x * 0.15, size.y * 0.5 + 0.02, 0), color.lightened(0.6))
	# 浮いている高さが見えるよう、四隅に車輪の代わりの円柱を付ける
	var wheel := CylinderMesh.new()
	wheel.top_radius = 0.28
	wheel.bottom_radius = 0.28
	wheel.height = 0.18
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			var w := _add(wheel, Vector3(sx * size.x * 0.32, -size.y * 0.5, sz * (size.z * 0.5 + 0.1)),
				Color(0.12, 0.12, 0.12))
			w.rotation = Vector3(PI * 0.5, 0, 0)
	_weapon_marks = Node3D.new()
	add_child(_weapon_marks)
	_skill_marks = Node3D.new()
	add_child(_skill_marks)
	_curr = body.global_transform
	_prev = _curr
	global_transform = _curr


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


func _process(_delta: float) -> void:
	if not is_instance_valid(body):
		return
	var t: float = Engine.get_physics_interpolation_fraction()
	global_transform = _prev.interpolate_with(_curr, t)
	for fl: MeshInstance3D in _boost_flames:
		fl.visible = boosting
		if boosting:
			fl.scale = Vector3.ONE * (0.8 + 0.4 * absf(sin(float(Time.get_ticks_msec()) * 0.05)))


func _add(mesh: Mesh, pos: Vector3, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.7
	mi.material_override = m
	add_child(mi)
	return mi
