# 人型でない機体の胴体と足回りのモデル（assets/models/chassis/）のテスト。読み込めること、取り付けの目印がそろうこと、
# 大きさと置き方が決まりどおりなこと、金属らしさが抑えてあること（Compatibility で黒くつぶれない）を確かめる。
extends "res://tests/support/test_case.gd"

const PartModels := preload("res://view/arena/part_models.gd")

const DIR: String = "res://assets/models/chassis"
const BODIES: Array[String] = ["body_brick", "body_disc", "body_wedge", "body_dome"]
const LOCOS: Array[String] = ["loco_wheel", "loco_track", "loco_leg", "loco_hover"]
const METALLIC_MAX: float = 0.26


func test_bodies_have_marks() -> void:
	for id: String in BODIES:
		var root: Node3D = PartModels.instantiate("%s/%s.glb" % [DIR, id])
		check(root != null, "胴体のモデルを読み込める：%s" % id)
		if root == null:
			continue
		check(root.find_child("body", true, false) is MeshInstance3D, "%s に body の形がある" % id)
		var drives: Array[Transform3D] = PartModels.mounts(root, "drive_")
		check_eq(drives.size(), 4, "%s に足回りの付け根が4つある" % id)
		check_eq(PartModels.mounts(root, PartModels.MOUNT_WEAPON).size(), 3, "%s に武器の付け根が3つある" % id)
		check_eq(PartModels.mounts(root, PartModels.MOUNT_SKILL).size(), 2, "%s にスキルの付け根が2つある" % id)
		var box: AABB = PartModels.bounds(root)
		check(box.size.x > 1.8 and box.size.x < 3.0, "%s の長さが 1.8〜3.0（%.2f）" % [id, box.size.x])
		check(absf(box.position.y) < 0.05, "%s の底が y=0 にある（%.3f）" % [id, box.position.y])
		if drives.size() == 4:
			# 後ろ左、後ろ右、前左、前右の順
			check(drives[0].origin.x < drives[2].origin.x and drives[0].origin.z < drives[1].origin.z,
				"%s の付け根の並びが 後ろ左・後ろ右・前左・前右" % id)
		_check_metallic(root, id)
		root.free()


func test_locos_have_unit_and_ride() -> void:
	for id: String in LOCOS:
		var root: Node3D = PartModels.instantiate("%s/%s.glb" % [DIR, id])
		check(root != null, "足回りのモデルを読み込める：%s" % id)
		if root == null:
			continue
		var ride: Node = root.find_child("ride", true, false)
		check(ride is Node3D and (ride as Node3D).position.y > 0.1, "%s に胴体の底の高さ ride がある" % id)
		var unit: Node = root.find_child("unit_*", true, false)
		check(unit is Node3D, "%s に unit_corner か unit_side がある" % id)
		if unit is Node3D and ride is Node3D:
			var box: AABB = PartModels.bounds(unit as Node3D)
			var floor_y: float = box.position.y + (ride as Node3D).position.y
			check(absf(floor_y) < 0.12, "%s の下の端が地面に届く（ホバーは少し浮く）（%.3f）" % [id, floor_y])
			check(box.end.z > 0.0, "%s は右（+z）側へ向けて作ってある" % id)
		_check_metallic(root, id)
		root.free()


func _check_metallic(n: Node, id: String) -> void:
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		for s: int in mi.mesh.get_surface_count():
			var mat: Material = mi.get_active_material(s)
			if mat is BaseMaterial3D:
				check((mat as BaseMaterial3D).metallic <= METALLIC_MAX,
					"%s の金属らしさが %.2f 以下（%.2f）" % [id, METALLIC_MAX, (mat as BaseMaterial3D).metallic])
	for c: Node in n.get_children():
		_check_metallic(c, id)


## data/chassis3d.json の胴体×足回りを全部組めて、下の端が地面に届き、動かしても数値が壊れない
func test_all_combinations_build() -> void:
	var Chassis3DView: GDScript = load("res://view/arena3d/chassis3d_view.gd")
	var data: Dictionary = Chassis3DView.load_data()
	var bodies: Array = data.get("bodies", [])
	var locos: Array = data.get("locos", [])
	check_eq(bodies.size(), BODIES.size(), "chassis3d.json の胴体が %d 種" % BODIES.size())
	check_eq(locos.size(), LOCOS.size(), "chassis3d.json の足回りが %d 種" % LOCOS.size())
	for b: Dictionary in bodies:
		for l: Dictionary in locos:
			var v: Node3D = Chassis3DView.new()
			var tag: String = "%s＋%s" % [b["id"], l["id"]]
			check(v.build(data, str(b["id"]), str(l["id"]), 2.5, -0.9, Color.RED), "%s を組める" % tag)
			var box: AABB = PartModels.bounds(v)
			check(absf(box.position.y + 0.9) < 0.15, "%s の下の端が地面の近く（%.3f）" % [tag, box.position.y])
			for k: int in 30:
				v.animate(3.0, 1.0 / 60.0)
			var after: AABB = PartModels.bounds(v)
			check(after.size.is_finite() and after.size.length() < 10.0, "%s を動かしても大きさが壊れない" % tag)
			v.free()
