# 胴体と足回りによる性能の違い（battle3d/chassis3d.gd、data/chassis3d.json）のテスト。
# 値が壊れないこと、組み合わせごとに床に落ち着くこと、特徴どおりに差が出ること（タイヤは速い、キャタピラーは押し負けにくい など）を確かめる。
extends "res://tests/support/test_case.gd"

const Data3D := preload("res://battle3d/data3d.gd")
const BattleWorld := preload("res://battle3d/battle_world.gd")
const Chassis3D := preload("res://battle3d/chassis3d.gd")


func _data() -> Data3D:
	var d := Data3D.new()
	check(d.load_dir(), "データを読める：%s" % ", ".join(d.errors))
	return d


func _world(robot_count: int = 1) -> BattleWorld:
	var w := BattleWorld.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(w)
	w.setup(_data(), "terrace", robot_count)
	return w


func _wait_physics(frames: int) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	for k: int in frames:
		await tree.physics_frame


func _ids(d: Data3D, list: String) -> Array[String]:
	var out: Array[String] = []
	for e: Dictionary in d.chassis.get(list, []):
		out.append(str(e["id"]))
	return out


func test_cfg_is_sane_for_every_combination() -> void:
	var d := _data()
	var base: Dictionary = d.robot_cfg()
	check(Chassis3D.make_cfg(base, d.chassis, "", "") == Chassis3D.make_cfg(base, {}, "x", "y"), "選ばなければ蟻型のまま")
	check_eq(float(Chassis3D.make_cfg(base, d.chassis, "", "")["mass"]), float(base["mass"]), "蟻型の重さは変わらない")
	for b: String in _ids(d, "bodies"):
		for l: String in _ids(d, "locos"):
			var c: Dictionary = Chassis3D.make_cfg(base, d.chassis, b, l)
			for key: String in Chassis3D.MULT_KEYS:
				var v: float = float(c[key])
				check(is_finite(v) and v > 0.0, "%s＋%s の %s が正の数（%.3f）" % [b, l, key, v])
			var s: Array = c["size"]
			check(float(s[0]) > float(base["size"][0]), "%s＋%s は基本より大きい（長さ %.2f）" % [b, l, float(s[0])])


func test_parts_have_distinct_features() -> void:
	var d := _data()
	var base: Dictionary = d.robot_cfg()
	var wheel: Dictionary = Chassis3D.make_cfg(base, d.chassis, "body_brick", "loco_wheel")
	var track: Dictionary = Chassis3D.make_cfg(base, d.chassis, "body_brick", "loco_track")
	var leg: Dictionary = Chassis3D.make_cfg(base, d.chassis, "body_brick", "loco_leg")
	var hover: Dictionary = Chassis3D.make_cfg(base, d.chassis, "body_brick", "loco_hover")
	check(float(wheel["max_speed"]) > float(track["max_speed"]), "タイヤはキャタピラーより速い")
	check(float(track["grip"]) > float(wheel["grip"]) and float(track["mass"]) > float(wheel["mass"]), "キャタピラーは滑らず重い")
	check(float(leg["ray_extra"]) > float(wheel["ray_extra"]) and float(leg["turn_rate_deg"]) > float(wheel["turn_rate_deg"]),
		"脚は段差に強く小回りが利く")
	check(float(hover["grip"]) < float(wheel["grip"]) and float(hover["mass"]) < float(wheel["mass"]), "ホバーは滑りやすく軽い")
	var brick: Dictionary = Chassis3D.make_cfg(base, d.chassis, "body_brick", "loco_wheel")
	var wedge: Dictionary = Chassis3D.make_cfg(base, d.chassis, "body_wedge", "loco_wheel")
	var disc: Dictionary = Chassis3D.make_cfg(base, d.chassis, "body_disc", "loco_wheel")
	var dome: Dictionary = Chassis3D.make_cfg(base, d.chassis, "body_dome", "loco_wheel")
	check(float(brick["max_hp"]) > float(wedge["max_hp"]) and float(brick["mass"]) > float(wedge["mass"]), "箱型は楔より硬く重い")
	check(float(wedge["ram_mult"]) > 1.0 and float(wedge["max_speed"]) > float(brick["max_speed"]), "楔は体当たりが痛く速い")
	check(float(disc["turn_rate_deg"]) > float(brick["turn_rate_deg"]), "円盤はよく回る")
	check(float(dome["angular_damp"]) > float(brick["angular_damp"]) and float(dome["max_hp"]) > 1.0 * float(base["max_hp"]),
		"ドームは転がりにくく粘り強い")


func test_broken_chassis_data_is_rejected() -> void:
	check(not Chassis3D.validate({"bodies": [], "locos": []}).is_empty(), "空の一覧は通さない")
	var bad := {"bodies": [{"id": "b", "stats": {"mass": -1}}], "locos": [{"id": "l", "stats": {"warp": 2}}]}
	check(Chassis3D.validate(bad).size() >= 2, "負の倍率と知らない項目は通さない")
	check(Chassis3D.validate(_data().chassis).is_empty(), "今の chassis3d.json は通る")


func test_every_combination_settles_on_floor() -> void:
	var w := _world()
	var d: Data3D = w.data
	for b: String in _ids(d, "bodies"):
		for l: String in _ids(d, "locos"):
			w.set_chassis(0, b, l)
			var r = w.robots[0]
			check(is_equal_approx(w.rules[0].max_hp, float(w.robot_cfg(0)["max_hp"])), "%s＋%s の HP が性能どおり" % [b, l])
			await _wait_physics(180)
			var p: Vector3 = r.global_position
			check(is_finite(p.x) and is_finite(p.y) and is_finite(p.z), "%s＋%s の位置が壊れない" % [b, l])
			check(r.tilt() < 0.05 and r.ground_ratio == 1.0, "%s＋%s が立って接地している（傾き %.3f）" % [b, l, r.tilt()])
			check(absf(p.y - r.rest_height()) < 0.15, "%s＋%s が決めた高さに浮く（%.2f / %.2f）" % [b, l, p.y, r.rest_height()])
	w.set_chassis(0, "", "")
	check_eq(w.robots[0].size, Data3D.vec3(w.data.robot_cfg()["size"]), "蟻型に戻すと基本の大きさ")
	w.queue_free()


## 同じ胴体で、タイヤはキャタピラーより遠くまで走る（西の坂の手前から1.5秒まっすぐ）
func test_wheels_outrun_tracks() -> void:
	var dist: Dictionary = {}
	for l: String in ["loco_wheel", "loco_track"]:
		var w := _world()
		w.set_chassis(0, "body_brick", l)
		w.place_robot(0, Vector3(-14, 0, 0), 0)
		await _wait_physics(60)
		var x0: float = w.robots[0].global_position.x
		for k: int in 90:
			w.set_control(0, 0.0, 1.0)
			await _wait_physics(1)
		dist[l] = w.robots[0].global_position.x - x0
		w.queue_free()
	check(float(dist["loco_wheel"]) > float(dist["loco_track"]) * 1.15,
		"タイヤ %.1f m はキャタピラー %.1f m より遠くへ進む" % [dist["loco_wheel"], dist["loco_track"]])
