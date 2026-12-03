# 3D物理の実験（docs/design-3d.md）のテスト。データの検査と、機体が床に落ち着く・坂を登る・穴に落ちる・曲がる向きを確かめる。
# 物理の刻みを数えて待つので、実時間でも --fixed-fps でも同じように動く。同じ結果になることは確かめない（3D物理は手放した）。
extends "res://tests/support/test_case.gd"

const Data3D := preload("res://battle3d/data3d.gd")
const BattleWorld := preload("res://battle3d/battle_world.gd")

const STAGE: String = "terrace"


func _data() -> Data3D:
	var d := Data3D.new()
	d.load_dir()
	return d


func _world(robot_count: int = 1) -> BattleWorld:
	var w := BattleWorld.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(w)
	w.setup(_data(), STAGE, robot_count)
	return w


func _wait_physics(frames: int) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	for k: int in frames:
		await tree.physics_frame


func _finite(v: Vector3) -> bool:
	return is_finite(v.x) and is_finite(v.y) and is_finite(v.z)


## 機体の前の向き（上から見た平面）
func _heading(w: BattleWorld, i: int) -> Vector3:
	var f: Vector3 = w.robots[i].global_transform.basis.x
	return Vector3(f.x, 0, f.z).normalized()


func test_data_loads() -> void:
	var d := _data()
	check(d.errors.is_empty(), "読み込める：%s" % ", ".join(d.errors))
	check(not d.get_stage(STAGE).is_empty(), "段丘ステージがある")
	check_eq((d.robot_cfg()["size"] as Array).size(), 3, "機体の大きさは3つの数")


func test_broken_data_is_rejected() -> void:
	var d := _data()
	var cfg: Dictionary = d.cfg.duplicate(true)
	var stage: Dictionary = d.get_stage(STAGE).duplicate(true)
	var cases: Array = []
	var bad_ramp: Dictionary = stage.duplicate(true)
	bad_ramp["ramps"][0]["dir_deg"] = 45
	cases.append(["坂の向きが4方向のどれでもない", cfg, bad_ramp])
	var one_spawn: Dictionary = stage.duplicate(true)
	(one_spawn["spawns"] as Array).pop_back()
	cases.append(["出る位置が1つ", cfg, one_spawn])
	var no_boxes: Dictionary = stage.duplicate(true)
	no_boxes["boxes"] = []
	cases.append(["箱がない", cfg, no_boxes])
	var bad_cfg: Dictionary = cfg.duplicate(true)
	bad_cfg["robot"]["spring_hz"] = "fast"
	cases.append(["バネの固さが数でない", bad_cfg, stage])
	var neg_size: Dictionary = cfg.duplicate(true)
	neg_size["robot"]["size"] = [2.0, -1.0, 1.6]
	cases.append(["機体の大きさが負", neg_size, stage])
	for c: Array in cases:
		var t := Data3D.new()
		check(not t.load_from_values(c[1], {"stages": [c[2]]}), "%s は読み込みで止まる" % c[0])
		check(not t.errors.is_empty(), "%s は理由が出る" % c[0])


func test_robot_settles_on_floor() -> void:
	var w := _world()
	var r = w.robots[0]
	await _wait_physics(240)
	var max_vy: float = 0.0
	for k: int in 60:
		await _wait_physics(1)
		max_vy = maxf(max_vy, absf(r.linear_velocity.y))
		check(_finite(r.global_position) and _finite(r.linear_velocity), "数値が壊れない")
	var y: float = r.global_position.y
	check(y > r.size.y * 0.5 and y < r.rest_height() + 0.05,
		"床をすり抜けず、浮いて止まる（高さ %.3f、置いた高さ %.3f）" % [y, r.rest_height()])
	check(max_vy < 0.05, "弾み続けない（縦の速さ %.3f）" % max_vy)
	check(r.tilt() < 0.01, "まっすぐ立っている（傾き %.4f）" % r.tilt())
	check(r.ground_ratio == 1.0, "四隅とも接地している")
	w.queue_free()


func test_drives_up_ramp_onto_plateau() -> void:
	var w := _world()
	var r = w.robots[0]
	# 西の坂（x -10 → -5 で高さ 0 → 2）の手前から、+x へ走る
	w.place_robot(0, Vector3(-14, 0, 0), 0)
	await _wait_physics(30)
	var reached: bool = false
	for k: int in 360:
		w.set_control(0, 0.0, 1.0)
		await _wait_physics(1)
		if r.global_position.x > -2.0:
			reached = true
			break
	w.set_control(0, 0.0, 0.0)
	check(reached, "坂を登って高台の真ん中まで進む（x %.2f）" % r.global_position.x)
	check(r.global_position.y > 2.0 + r.size.y * 0.5,
		"高台の上にいる（高さ %.2f）" % r.global_position.y)
	check(r.tilt() < 0.1, "高台の上でひっくり返っていない（傾き %.3f）" % r.tilt())
	w.queue_free()


func test_drives_into_pit_and_falls() -> void:
	var w := _world()
	# 北東の角の穴（x 9〜15、z 9〜15 に床がない）へ、+x へ走って入る
	w.place_robot(0, Vector3(4, 0, 12), 0)
	await _wait_physics(20)
	var fell_at: int = -1
	for k: int in 300:
		w.set_control(0, 0.0, 1.0)
		await _wait_physics(1)
		if w.has_fallen(0):
			fell_at = k
			break
	check(fell_at >= 0, "穴に入ると落下線より下に落ちる（高さ %.2f）" % w.robots[0].global_position.y)
	w.queue_free()


func test_sandbox_scene_runs() -> void:
	# 試走場（view/arena3d/sandbox_3d.tscn）が画面なしでもエラーなく動き、機体の見た目が物理の体に付いていく
	var tree := Engine.get_main_loop() as SceneTree
	var sandbox: Node3D = (load("res://view/arena3d/sandbox_3d.tscn") as PackedScene).instantiate()
	tree.root.add_child(sandbox)
	await _wait_physics(60)
	await tree.process_frame
	var body: Node3D = sandbox.world.robots[0]
	var view: Node3D = sandbox.robot_view
	check(view.global_position.distance_to(body.global_position) < 0.5,
		"見た目が物理の体の近くにある（%.3f）" % view.global_position.distance_to(body.global_position))
	check(sandbox.hud.text.contains("速さ"), "計器の文字が出ている")
	sandbox.queue_free()


func test_steer_left_turns_counterclockwise_from_above() -> void:
	var w := _world()
	# +x を向いて、左へ曲がりながら進む → 上から見て反時計回り（-z の側）へ向く
	w.place_robot(0, Vector3(-11, 0, 10), 0)
	await _wait_physics(20)
	for k: int in 30:
		w.set_control(0, 1.0, 0.5)
		await _wait_physics(1)
	var h: Vector3 = _heading(w, 0)
	check(h.z < -0.3, "左へ曲がると -z の側を向く（向き %s）" % str(h))
	w.queue_free()
