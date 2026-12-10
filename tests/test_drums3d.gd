# 3Dのバトルの、押せて爆発するドラム缶（battle3d/drums_3d.gd）のテスト。
# 置かれる・押すと動いて爆発しない・弾や近づく武器で爆発する・爆発は敵味方を問わず当たる・誘爆する・やり直すと戻ることを確かめる
extends "res://tests/support/test_case.gd"

const Data3D := preload("res://battle3d/data3d.gd")
const BattleWorld := preload("res://battle3d/battle_world.gd")
const StageBuilder := preload("res://battle3d/stage_builder.gd")

const STAGE: String = "terrace"
## 平らな所（0番を +x 向きに置く）
const A := Vector3(-7, 0, -12)


func _world() -> BattleWorld:
	var d := Data3D.new()
	d.load_dir()
	var w := BattleWorld.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(w)
	w.setup(d, STAGE, 2)
	w.set_seed(7)
	w.time_limit = 1000.0
	return w


func _wait_physics(frames: int) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	for k: int in frames:
		await tree.physics_frame


## k 番のドラム缶を、底の中心 ground に立てて止める
func _put(w: BattleWorld, k: int, ground: Vector3) -> void:
	var b: RigidBody3D = w.drums.drums[k].body
	b.global_transform = Transform3D(Basis.IDENTITY, ground)
	b.linear_velocity = Vector3.ZERO
	b.angular_velocity = Vector3.ZERO


## 使わないドラム缶を遠くの隅へよける（テストの邪魔をしないように）
func _clear_others(w: BattleWorld, keep: Array) -> void:
	for k: int in w.drums.drums.size():
		if not keep.has(k):
			_put(w, k, Vector3(-11 + k * 1.2, 0, 11))


func _count(w: BattleWorld, type: String) -> int:
	return w.log.filter(func(e: Dictionary) -> bool: return e["type"] == type).size()


func test_every_stage_places_movable_drums() -> void:
	var d := Data3D.new()
	d.load_dir()
	check(d.errors.is_empty(), "データが読める（%s）" % [d.errors])
	for s: Dictionary in d.stages:
		var w := BattleWorld.new()
		(Engine.get_main_loop() as SceneTree).root.add_child(w)
		w.setup(d, str(s["id"]), 2)
		var n: int = (s.get("props", []) as Array).filter(func(p: Dictionary) -> bool: return bool(p["movable"])).size()
		if str(s["id"]) != "meadow":
			check(n > 0, "%s にドラム缶がある" % s["id"])  # 草原は仕掛けのないステージ
		check_eq(w.drums.drums.size(), n, "%s：ドラム缶が全部置かれる" % s["id"])
		for dr in w.drums.drums:
			check(dr.body.collision_layer == StageBuilder.LAYER_PROP, "%s：ドラム缶の当たり判定の層" % s["id"])
		w.queue_free()
	await _wait_physics(1)


func test_robot_pushes_drum_without_exploding() -> void:
	var w := _world()
	_clear_others(w, [0])
	w.place_robot(0, A, 0)
	await _wait_physics(2)
	var start: Vector3 = A + Vector3(w.robots[0].size.x * 0.5 + 0.6, 0, 0)
	_put(w, 0, start)
	for k: int in 120:
		w.set_control(0, 0.0, 1.0)
		await _wait_physics(1)
	var dr = w.drums.drums[0]
	var moved: float = Vector2(dr.body.global_position.x - start.x, dr.body.global_position.z - start.z).length()
	check(moved > 1.0, "押すとドラム缶が動く（%.2f m）" % moved)
	check(dr.alive, "押すだけでは爆発しない")
	check_eq(_count(w, "drum_explode"), 0, "爆発の記録がない")
	check(dr.body.global_position.is_finite(), "数値が壊れない")
	w.queue_free()


func test_machine_gun_blows_up_drum_and_hurts_nearby_enemy() -> void:
	var w := _world()
	_clear_others(w, [0])
	w.set_weapons(0, ["weapon_mg"])
	w.place_robot(0, A, 0)
	w.place_robot(1, A + Vector3(10, 0, 0), 90)
	await _wait_physics(2)
	_put(w, 0, A + Vector3(7.6, 0, 0))  # 相手のすぐ手前（弾の通り道）
	var hp0: float = w.rules[1].hp
	await _wait_physics(150)
	check(_count(w, "drum_explode") >= 1, "撃たれたドラム缶が爆発する")
	check(not w.drums.drums[0].alive, "爆発したドラム缶は消える")
	var e: Dictionary = w.log.filter(func(x: Dictionary) -> bool: return x["type"] == "drum_explode")[0]
	check_eq(int(e["robot"]), 0, "爆発させたのは撃った機体")
	check(float(e["damage"][1]) > 0.0, "近くの相手に爆発のダメージ（%.1f）" % float(e["damage"][1]))
	check(w.rules[1].hp < hp0, "相手のHPが減る")
	w.queue_free()


func test_explosion_hurts_both_robots_and_throws_them_outward() -> void:
	var w := _world()
	_clear_others(w, [0])
	var c: Vector3 = A + Vector3(4, 0, 0)
	w.place_robot(0, c + Vector3(-2.4, 0, 0), 0)
	w.place_robot(1, c + Vector3(2.4, 0, 0), 180)
	await _wait_physics(2)
	_put(w, 0, c)
	await _wait_physics(1)
	w.drums.drums[0].last_by = 0
	var hp: Array = [w.rules[0].hp, w.rules[1].hp]
	w.drums.explode(0)
	check(w.rules[0].hp < hp[0], "爆発させた側も巻き込まれる")
	check(w.rules[1].hp < hp[1], "相手もダメージを受ける")
	check(absf(w.rules[0].dealt - (w.rules[1].max_hp - w.rules[1].hp)) < 1e-4, "自分への巻き込みは与えた分に数えない")
	check(w.robots[0].linear_velocity.x < -1.0 and w.robots[1].linear_velocity.x > 1.0, "どちらも外へ吹き飛ぶ")
	check(w.robots[0].linear_velocity.y > 1.0, "上へも跳ね上がる")
	w.queue_free()


func test_explosion_far_away_does_nothing() -> void:
	var w := _world()
	_clear_others(w, [0])
	w.place_robot(0, A, 0)
	w.place_robot(1, A + Vector3(12, 0, 0), 180)
	await _wait_physics(2)
	_put(w, 0, A + Vector3(6, 0, 6))
	await _wait_physics(1)
	var hp: Array = [w.rules[0].hp, w.rules[1].hp]
	w.drums.explode(0)
	check_eq(w.rules[0].hp, hp[0], "遠ければダメージなし（0番）")
	check_eq(w.rules[1].hp, hp[1], "遠ければダメージなし（1番）")
	w.queue_free()


func test_explosion_sets_off_nearby_drum_after_delay() -> void:
	var w := _world()
	_clear_others(w, [0, 1])
	w.place_robot(0, A + Vector3(0, 0, 8), 0)
	w.place_robot(1, A + Vector3(12, 0, 8), 180)
	await _wait_physics(2)
	_put(w, 0, A + Vector3(4, 0, 0))
	_put(w, 1, A + Vector3(5.2, 0, 0))
	await _wait_physics(1)
	w.drums.explode(0)
	check(w.drums.drums[1].alive, "すぐには誘爆しない")
	check(w.drums.drums[1].fuse_t > 0.0, "隣のドラム缶に火がつく")
	await _wait_physics(roundi(float(w.data.cfg["gimmicks"]["drum"]["chain_delay_sec"]) * 60.0) + 3)
	check(not w.drums.drums[1].alive, "少しあとに誘爆する")
	check_eq(_count(w, "drum_explode"), 2, "爆発が2回")
	w.queue_free()


func test_drill_grinds_drum_until_it_explodes() -> void:
	var w := _world()
	_clear_others(w, [0])
	w.set_weapons(0, ["weapon_drill"])
	w.place_robot(0, A, 0)
	w.place_robot(1, A + Vector3(0, 0, 12), 0)
	await _wait_physics(2)
	_put(w, 0, A + Vector3(w.robots[0].size.x * 0.5 + 0.45, 0, 0))
	await _wait_physics(90)
	check_eq(_count(w, "drum_explode"), 1, "ドリルで削ると爆発する")
	w.queue_free()


func test_restart_puts_drums_back() -> void:
	var w := _world()
	var home: Vector3 = w.drums.drums[0].body.global_position
	await _wait_physics(2)
	_put(w, 0, A)
	w.drums.explode(0)
	await _wait_physics(2)
	w.restart()
	await _wait_physics(2)
	var dr = w.drums.drums[0]
	check(dr.alive, "やり直すと戻る")
	check_eq(dr.hp, dr.max_hp, "耐久が満タン")
	check(dr.body.global_position.distance_to(home) < 0.2, "置いた所に戻る")
	check(dr.body.collision_layer == StageBuilder.LAYER_PROP, "当たり判定も戻る")
	w.queue_free()
