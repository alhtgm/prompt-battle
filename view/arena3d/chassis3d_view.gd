# 3D試走場の、人型でない機体の見た目（胴体＋足回り。data/chassis3d.json）。胴体の drive_N の目印に足回りの部品を付けて組む。
# 物理には触らず、Robot3DView が毎フレーム渡す前への速さで、車輪を回す・脚を振る・ホバーを揺らすだけ。
extends Node3D

const PartModels := preload("res://view/arena/part_models.gd")

const DATA_PATH: String = "res://data/chassis3d.json"

## 足回りの部品1つ（置き場所のノード、動かす中身、左側か）
var _units: Array[Dictionary] = []
var _loco: Dictionary = {}
var _dist: float = 0.0
var _phase: float = 0.0
var _time: float = 0.0
## 車輪の半径（モデルの大きさから測る。回す角度＝進んだ距離÷半径）
var _wheel_radius: float = 0.4
## 胴体のスキルの付け根（このノードから見た位置。ブースターを載せる）
var skill_marks: Array[Vector3] = []
## 胴体の武器の付け根（このノードから見た位置）。weapon_0・1 は前の左右、weapon_2 は上
var weapon_marks: Array[Vector3] = []


## data/chassis3d.json を読む。読めなければ空
static func load_data() -> Dictionary:
	var f := FileAccess.open(DATA_PATH, FileAccess.READ)
	if f == null:
		return {}
	var v: Variant = JSON.parse_string(f.get_as_text())
	return v if v is Dictionary else {}


## id の項目を list（bodies か locos）から探す。なければ空
static func find_entry(data: Dictionary, list: String, id: String) -> Dictionary:
	for e: Variant in data.get(list, []):
		if e is Dictionary and str((e as Dictionary).get("id", "")) == id:
			return e
	return {}


## 組む。length：胴体のモデルをこの長さにそろえる。ground_y：このノードから見た地面の高さ。組めなければ false
func build(data: Dictionary, body_id: String, loco_id: String, length: float, ground_y: float, color: Color) -> bool:
	var body_e: Dictionary = find_entry(data, "bodies", body_id)
	_loco = find_entry(data, "locos", loco_id)
	if body_e.is_empty() or _loco.is_empty():
		return false
	var body: Node3D = PartModels.instantiate(str(body_e["model"]))
	var loco: Node3D = PartModels.instantiate(str(_loco["model"]))
	if body == null or loco == null:
		if body != null:
			body.free()
		if loco != null:
			loco.free()
		return false
	var drives: Array[Transform3D] = PartModels.mounts(body, "drive_")
	var skills: Array[Transform3D] = PartModels.mounts(body, PartModels.MOUNT_SKILL)
	var ride_node: Node = loco.find_child("ride", true, false)
	var unit: Node3D = null
	for c: Node in loco.get_children():
		if c is Node3D and c.name.begins_with("unit_"):
			unit = c
	if drives.size() != 4 or not (ride_node is Node3D) or unit == null:
		body.free()
		loco.free()
		return false
	var ride: float = (ride_node as Node3D).position.y
	var side: bool = unit.name.begins_with("unit_side")
	var box: AABB = PartModels.bounds(body)
	var s: float = length / maxf(box.size.x, 0.001)

	# 地面を原点にした入れ物に組み、まとめて大きさをそろえる
	var rig := Node3D.new()
	rig.scale = Vector3.ONE * s
	rig.position = Vector3(0, ground_y, 0)
	add_child(rig)
	body.position = Vector3(0, ride, 0)
	rig.add_child(body)
	PartModels.roughen(body, color)
	for m: Transform3D in skills:
		skill_marks.append(rig.transform * (body.transform * m.origin))
	for m: Transform3D in PartModels.mounts(body, PartModels.MOUNT_WEAPON):
		weapon_marks.append(rig.transform * (body.transform * m.origin))

	var places: Array = []  # [付け根の位置, 左側か, x の伸ばし]
	if side:
		var span_extra: float = float(_loco.get("side_extra", 0.0)) * box.size.x
		for left: bool in [true, false]:
			var a: Vector3 = drives[0 if left else 1].origin
			var b: Vector3 = drives[2 if left else 3].origin
			places.append([(a + b) * 0.5, left, a.distance_to(b) + span_extra])
	else:
		for i: int in drives.size():
			places.append([drives[i].origin, i % 2 == 0, 1.0])
	for p: Array in places:
		var holder := Node3D.new()
		holder.position = (p[0] as Vector3) + Vector3(0, ride, 0)
		holder.rotation.y = PI if bool(p[1]) else 0.0
		rig.add_child(holder)
		var part: Node3D = unit.duplicate()
		part.scale = Vector3(float(p[2]), 1, 1)
		holder.add_child(part)
		PartModels.roughen(part, color)
		_units.append({"holder": holder, "part": part, "left": bool(p[1]), "base_y": holder.position.y,
			"meshes": _meshes(part)})
	if bool(_loco.get("spin", false)):
		_wheel_radius = maxf(PartModels.bounds(unit).size.y * 0.5 * s, 0.05)
	loco.free()
	return true


## 毎フレーム：forward_speed は機体の前への速さ（m/s、後ろへは負）
func animate(forward_speed: float, delta: float) -> void:
	_time += delta
	_dist += forward_speed * delta
	_phase += absf(forward_speed) * float(_loco.get("step_hz", 0.0)) * TAU * delta
	var step: float = deg_to_rad(float(_loco.get("step_deg", 0.0)))
	var bob: float = float(_loco.get("bob_amp", 0.0)) * sin(_time * float(_loco.get("bob_hz", 0.0)) * TAU)
	for k: int in _units.size():
		var u: Dictionary = _units[k]
		var holder: Node3D = u["holder"]
		var left: bool = u["left"]
		if bool(_loco.get("spin", false)):
			# 右の部品は前へ進むと z のまわりに負へ回る。左は 180° 回して置いたので向きが逆
			var ang: float = _dist / _wheel_radius * (1.0 if left else -1.0)
			for mi: MeshInstance3D in u["meshes"]:
				mi.rotation.z = ang
		if step > 0.0:
			# 対角の脚が同じ向きに振れる（後ろ左と前右、後ろ右と前左）
			var pair: float = 0.0 if (k == 0 or k == 3) else PI
			holder.rotation.y = (PI if left else 0.0) + step * sin(_phase + pair)
		if bob != 0.0:
			holder.position.y = float(u["base_y"]) + bob


func _meshes(n: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if n is MeshInstance3D:
		out.append(n)
	for c: Node in n.get_children():
		out.append_array(_meshes(c))
	return out
