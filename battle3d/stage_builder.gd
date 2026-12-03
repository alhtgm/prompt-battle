# データの部品（箱・坂）から、ステージの当たり判定（StaticBody3D）を組み立てる。見た目は作らない（view/arena3d/stage_view.gd が描く）。
# 坂の形もここで決め、見た目と当たり判定で同じ形を使えるようにする。
extends RefCounted

const Data3D := preload("res://battle3d/data3d.gd")

## 当たり判定の層：ステージ（床・坂・壁）と機体
const LAYER_STAGE: int = 1
const LAYER_ROBOT: int = 2


## stage の部品を parent の下に組み立てる。作った StaticBody3D の配列を返す
static func build(parent: Node3D, stage: Dictionary) -> Array[StaticBody3D]:
	var out: Array[StaticBody3D] = []
	for b: Dictionary in stage.get("boxes", []):
		var shape := BoxShape3D.new()
		shape.size = Data3D.vec3(b["size"])
		out.append(_add_body(parent, shape, Transform3D(Basis.IDENTITY, Data3D.vec3(b["pos"]))))
	for r: Dictionary in stage.get("ramps", []):
		var shape := ConvexPolygonShape3D.new()
		shape.points = ramp_points(r)
		out.append(_add_body(parent, shape, ramp_transform(r)))
	return out


## 坂の向きと位置（底面の中心が原点。登る向きが +x）
static func ramp_transform(r: Dictionary) -> Transform3D:
	var basis := Basis(Vector3.UP, -deg_to_rad(float(r["dir_deg"])))
	return Transform3D(basis, Data3D.vec3(r["pos"]))


## 坂の形（直角三角形の柱）の6つの角。登る向きが +x、高い側が +x の端
static func ramp_points(r: Dictionary) -> PackedVector3Array:
	var size: Array = r["size"]
	var hl: float = float(size[0]) * 0.5
	var h: float = float(size[1])
	var hw: float = float(size[2]) * 0.5
	return PackedVector3Array([
		Vector3(-hl, 0, -hw), Vector3(-hl, 0, hw),
		Vector3(hl, 0, -hw), Vector3(hl, 0, hw),
		Vector3(hl, h, -hw), Vector3(hl, h, hw),
	])


static func _add_body(parent: Node3D, shape: Shape3D, xform: Transform3D) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = LAYER_STAGE
	body.collision_mask = 0
	body.transform = xform
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	parent.add_child(body)
	return body
