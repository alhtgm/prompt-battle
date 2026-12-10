# 3Dのステージの障害物（stages3d.json の props と prop_types）のテスト。
# 読み込み・置き場所の決まり・当たり判定があること・まちがった書き方を見つけることを確かめる。
extends "res://tests/support/test_case.gd"

const Data3D := preload("res://battle3d/data3d.gd")
const BattleWorld := preload("res://battle3d/battle_world.gd")
const StageBuilder := preload("res://battle3d/stage_builder.gd")


func _data() -> Data3D:
	var d := Data3D.new()
	d.load_dir()
	return d


func _stages_json() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string("res://data/stages3d.json"))


func test_every_stage_has_props_with_resolved_values() -> void:
	var d := _data()
	check(d.errors.is_empty(), "データが読める（%s）" % [d.errors])
	for s: Dictionary in d.stages:
		var props: Array = s.get("props", [])
		check(props.size() > 0, "%s に障害物がある" % s["id"])
		for p: Dictionary in props:
			check(float(p["height"]) > 0.0 and float(p["radius"]) > 0.0, "%s：高さと半径が写されている" % s["id"])
			check(ResourceLoader.exists(str(p["model"])), "%s：モデル %s がある" % [s["id"], p["model"]])


func test_props_stay_clear_of_spawns_ramps_pads_and_collapse() -> void:
	var d := _data()
	var min_half: float = float(d.cfg["gimmicks"]["sudden_death"]["min_half"])
	for s: Dictionary in d.stages:
		for p: Dictionary in s.get("props", []):
			var pos: Vector3 = Data3D.vec3(p["pos"])
			var r: float = float(p["radius"])
			var c := Vector2(pos.x, pos.z)
			if bool(s.get("sudden_death", false)):
				check(maxf(absf(c.x), absf(c.y)) + r <= min_half, "%s：サドンデスで崩れない範囲にある" % s["id"])
			for sp: Dictionary in s["spawns"]:
				check(c.distance_to(Vector2(float(sp["x"]), float(sp["z"]))) >= r + 2.0, "%s：出る位置から離れている" % s["id"])
			for pad: Dictionary in s.get("boost_pads", []):
				var pp: Array = pad["pos"]
				var ps: Array = pad["size"]
				var gap_x: float = absf(c.x - float(pp[0])) - float(ps[0]) * 0.5
				var gap_z: float = absf(c.y - float(pp[2])) - float(ps[1]) * 0.5
				check(maxf(gap_x, gap_z) >= r + 0.5, "%s：加速板に重ならない" % s["id"])
			for ramp: Dictionary in s.get("ramps", []):
				var aabb: AABB = StageBuilder.ramp_transform(ramp) * AABB(Vector3(-float(ramp["size"][0]) * 0.5, 0, -float(ramp["size"][2]) * 0.5),
					Vector3(float(ramp["size"][0]), 1, float(ramp["size"][2])))
				var gx: float = maxf(aabb.position.x - c.x, c.x - aabb.end.x)
				var gz: float = maxf(aabb.position.z - c.y, c.y - aabb.end.z)
				check(maxf(gx, gz) >= r + 0.5, "%s：坂に重ならない" % s["id"])


func test_prop_has_collision() -> void:
	# 動かない障害物は壁の層、動くドラム缶はドラム缶の層に、置いた所で当たり判定がある
	var d := _data()
	for id: String in ["terrace", "bowl", "boost"]:
		var w := BattleWorld.new()
		(Engine.get_main_loop() as SceneTree).root.add_child(w)
		w.setup(d, id, 2)
		await (Engine.get_main_loop() as SceneTree).physics_frame
		var p: Dictionary = (w.stage["props"] as Array)[0]
		var q := PhysicsPointQueryParameters3D.new()
		q.position = Data3D.vec3(p["pos"]) + Vector3(0, float(p["height"]) * 0.5, 0)
		q.collision_mask = StageBuilder.LAYER_PROP if bool(p["movable"]) else StageBuilder.LAYER_STAGE
		var hits: Array[Dictionary] = w.get_world_3d().direct_space_state.intersect_point(q)
		check(hits.size() > 0, "%s：障害物の中は当たり判定がある" % id)
		w.queue_free()


func test_bad_props_are_reported() -> void:
	var j := _stages_json()
	(j["stages"][0]["props"] as Array).append({"type": "nothing", "pos": [0, 0, 0]})
	var d := Data3D.new()
	var rules: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
	check(not d.load_from_values(rules["battle3d"], j), "知らない種類はエラー")
	j = _stages_json()
	j["prop_types"]["drums"]["radius"] = -1
	check(not d.load_from_values(rules["battle3d"], j), "負の半径はエラー")
