# データの部品（箱・坂・障害物）から、ステージの当たり判定（StaticBody3D）を組み立てる。見た目は作らない（view/arena3d/stage_view.gd が描く）。
# 坂の形もここで決め、見た目と当たり判定で同じ形を使えるようにする。
extends RefCounted

const Data3D := preload("res://battle3d/data3d.gd")
const Terrain3D := preload("res://battle3d/terrain3d.gd")

## 当たり判定の層：ステージ（床・坂・壁）と機体と、動く障害物（ドラム缶）
const LAYER_STAGE: int = 1
const LAYER_ROBOT: int = 2
const LAYER_PROP: int = 4


## stage の部品を parent の下に組み立てる。作った StaticBody3D の配列を返す（動く障害物は battle3d/drums_3d.gd が作る）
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
	for p: Dictionary in stage.get("props", []):
		if bool(p.get("movable", false)):
			continue
		var shape := CylinderShape3D.new()
		shape.radius = float(p["radius"])
		shape.height = float(p["height"])
		out.append(_add_body(parent, shape, prop_transform(p).translated_local(Vector3(0, shape.height * 0.5, 0))))
	# 起伏のある地面（箱の後ろに足す。サドンデスは箱だけを崩す）
	if stage.get("terrain") is Dictionary:
		var t: Dictionary = stage["terrain"]
		var hm := HeightMapShape3D.new()
		hm.map_width = Terrain3D.grid_size(t)
		hm.map_depth = Terrain3D.grid_size(t)
		hm.map_data = Terrain3D.grid(t)
		out.append(_add_body(parent, hm, Transform3D.IDENTITY))
	return out


## マップを区切る光の障壁の、上から見た正方形の内側の半分の大きさ（中心から壁の内側の面まで）
static func barrier_half(stage: Dictionary, barrier_cfg: Dictionary) -> float:
	return float(stage["half_size"]) + float(stage.get("barrier_margin", barrier_cfg["margin"]))


## 光の障壁の根元の高さ：起伏のある地面なら、障壁の所の地面の高さ（辺に沿って測った平均）。そうでなければ床の高さ 0
static func barrier_base(stage: Dictionary, inner: float) -> float:
	var t: Variant = stage.get("terrain")
	if not (t is Dictionary):
		return 0.0
	var sum: float = 0.0
	for k: int in 9:
		sum += Terrain3D.height(t, inner, -inner + inner * 2.0 * float(k) / 8.0)
	return sum / 9.0


## マップを区切る光の障壁の当たり判定（4枚の壁）を parent の下に組み立てる（rules.json の battle3d.barrier）。
## 根元（barrier_base。ふつうは床の高さ 0）から height 上まで、落下線より depth 下まで。サドンデスで崩れる床とは別に持つ
static func build_barrier(parent: Node3D, stage: Dictionary, barrier_cfg: Dictionary, fall_y: float) -> Array[StaticBody3D]:
	var out: Array[StaticBody3D] = []
	var inner: float = barrier_half(stage, barrier_cfg)
	var t: float = float(barrier_cfg["thickness"])
	var top: float = barrier_base(stage, inner) + float(barrier_cfg["height"])
	var bottom: float = fall_y - float(barrier_cfg["depth"])
	var mid: float = inner + t * 0.5
	var long: float = (inner + t) * 2.0
	var cy: float = (top + bottom) * 0.5
	var h: float = top - bottom
	for k: int in 4:
		var shape := BoxShape3D.new()
		var pos: Vector3
		if k < 2:
			shape.size = Vector3(t, h, long)
			pos = Vector3(mid if k == 0 else -mid, cy, 0)
		else:
			shape.size = Vector3(long, h, t)
			pos = Vector3(0, cy, mid if k == 2 else -mid)
		var body := _add_body(parent, shape, Transform3D(Basis.IDENTITY, pos))
		body.name = "Barrier%d" % k
		out.append(body)
	return out


## 障害物の向きと位置（底面の中心が原点）
static func prop_transform(p: Dictionary) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, -deg_to_rad(float(p.get("yaw_deg", 0.0)))), Data3D.vec3(p["pos"]))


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


## 当たり判定（LAYER_STAGE の StaticBody3D）から経路探索の網を焼き、parent の下に置く。
## parent はシーンの木に入っていること。網が使えるようになるのは、経路探索の世界が更新されたあと（数刻み後）
static func build_nav(parent: Node3D, nav_cfg: Dictionary) -> NavigationRegion3D:
	var region := NavigationRegion3D.new()
	region.navigation_mesh = bake_navmesh(parent, nav_cfg)
	parent.add_child(region)
	return region


## parent の下の当たり判定（LAYER_STAGE の StaticBody3D）から、経路探索の網を焼いて返す（サドンデスで床が崩れたら焼き直す）
static func bake_navmesh(parent: Node3D, nav_cfg: Dictionary) -> NavigationMesh:
	var nm := NavigationMesh.new()
	nm.cell_size = float(nav_cfg["cell_size"])
	nm.cell_height = float(nav_cfg["cell_height"])
	nm.agent_radius = float(nav_cfg["agent_radius"])
	nm.agent_height = float(nav_cfg["agent_height"])
	nm.agent_max_climb = float(nav_cfg["max_climb"])
	nm.agent_max_slope = float(nav_cfg["max_slope_deg"])
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.geometry_collision_mask = LAYER_STAGE
	var src := NavigationMeshSourceGeometryData3D.new()
	NavigationServer3D.parse_source_geometry_data(nm, src, parent)
	NavigationServer3D.bake_from_source_geometry_data(nm, src)
	return nm


## 高台（上面が min_top 以上で、幅も奥行きも min_size 以上の箱）の一覧。{ "top": 上面の中心, "half": [x, z] の半分の大きさ }
static func high_spots(stage: Dictionary, min_top: float, min_size: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for b: Dictionary in stage.get("boxes", []):
		var pos: Vector3 = Data3D.vec3(b["pos"])
		var size: Vector3 = Data3D.vec3(b["size"])
		var top: float = pos.y + size.y * 0.5
		if top >= min_top and size.x >= min_size and size.z >= min_size:
			out.append({"top": Vector3(pos.x, top, pos.z), "half": [size.x * 0.5, size.z * 0.5]})
	return out


## 上から見た点 p に一番近い穴の、縁の上で一番近い点（穴の中なら p そのもの）と距離。穴がなければ空の辞書
## 返す辞書：{ "point": Vector3（y は 0）, "dist": 縁までの距離（穴の中は 0） }
static func nearest_pit_edge(stage: Dictionary, p: Vector3) -> Dictionary:
	var best: Dictionary = {}
	for pit: Dictionary in stage.get("pits", []):
		var c: Array = pit["pos"]
		var s: Array = pit["size"]
		var hx: float = float(s[0]) * 0.5
		var hz: float = float(s[1]) * 0.5
		var q := Vector3(clampf(p.x, float(c[0]) - hx, float(c[0]) + hx), 0.0,
			clampf(p.z, float(c[1]) - hz, float(c[1]) + hz))
		var d: float = Vector2(q.x - p.x, q.z - p.z).length()
		if best.is_empty() or d < float(best["dist"]):
			best = {"point": q, "dist": d, "center": Vector3(float(c[0]), 0.0, float(c[1]))}
	return best
