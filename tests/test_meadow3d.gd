# 3Dのステージ「草原」（stages3d.json の meadow。起伏のある地面 terrain と岩の柱）のテスト。
# 地面の高さの式・当たり判定・出る位置と岩の柱の高さ合わせ・見た目（地面と草）・CPU どうしの試合が決着することを確かめる
extends "res://tests/support/test_case.gd"

const Data3D := preload("res://battle3d/data3d.gd")
const BattleWorld := preload("res://battle3d/battle_world.gd")
const StageBuilder := preload("res://battle3d/stage_builder.gd")
const Terrain3D := preload("res://battle3d/terrain3d.gd")
const StageView := preload("res://view/arena3d/stage_view.gd")
const Battle3DRunner := preload("res://tests/support/battle3d_runner.gd")


func _data() -> Data3D:
	var d := Data3D.new()
	d.load_dir()
	return d


func _world() -> BattleWorld:
	var w := BattleWorld.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(w)
	w.setup(_data(), "meadow", 2)
	return w


func _wait_physics(frames: int) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	for k: int in frames:
		await tree.physics_frame


func test_meadow_loads_with_hills_rocks_and_no_gimmicks() -> void:
	var d := _data()
	check(d.errors.is_empty(), "データが読める（%s）" % [d.errors])
	var s: Dictionary = d.get_stage("meadow")
	check(not s.is_empty(), "草原がある")
	var t: Dictionary = s["terrain"]
	var half: float = float(s["half_size"])
	check(half * 2.0 >= 50.0, "ほかのステージ（32 m）より広い（%.0f m）" % (half * 2.0))
	var top: float = 0.0
	var steep: float = 0.0
	for x: int in range(-int(half) + 2, int(half) - 1):
		for z: int in range(-int(half) + 2, int(half) - 1):
			top = maxf(top, Terrain3D.height(t, x, z))
			steep = maxf(steep, Terrain3D.slope_deg(t, x, z))
	check(top > 1.0, "丘がある（一番高い所 %.2f m）" % top)
	check(steep < float(d.cfg["nav"]["max_slope_deg"]), "戦う範囲の傾きは CPU が登れる（%.1f 度）" % steep)
	var rocks: int = 0
	for p: Dictionary in s["props"]:
		check(not bool(p["movable"]), "爆発するドラム缶などの仕掛けはない")
		if str(p["type"]).begins_with("rock_pillar"):
			rocks += 1
		var pos: Array = p["pos"]
		check(float(pos[1]) <= Terrain3D.height(t, float(pos[0]), float(pos[2])), "岩の柱の底が地面に埋まっている（浮かない）")
		check(ResourceLoader.exists(str(p["model"])), "岩の柱のモデル %s がある" % p["model"])
	check(rocks >= 5, "岩の柱が何本も立っている（%d 本）" % rocks)
	check(not s.has("boost_pads") and not bool(s.get("sudden_death", false)), "加速板もサドンデスもない")
	for sp: Dictionary in s["spawns"]:
		check(is_equal_approx(float(sp["y"]), Terrain3D.height(t, float(sp["x"]), float(sp["z"]))), "出る位置の高さが地面に合う")


func test_terrain_collision_matches_height_formula() -> void:
	var w := _world()
	await _wait_physics(2)
	var t: Dictionary = w.stage["terrain"]
	var space: PhysicsDirectSpaceState3D = w.get_world_3d().direct_space_state
	for p: Vector2 in [Vector2(0, -15), Vector2(-13, 13), Vector2(5.5, 4.2), Vector2(-20, 2), Vector2(10, 20)]:
		var q := PhysicsRayQueryParameters3D.create(Vector3(p.x, 30, p.y), Vector3(p.x, -10, p.y), StageBuilder.LAYER_STAGE)
		var hit: Dictionary = space.intersect_ray(q)
		check(not hit.is_empty(), "%s の地面に当たり判定がある" % [p])
		if not hit.is_empty():
			var want: float = Terrain3D.height(t, p.x, p.y)
			check(absf((hit["position"] as Vector3).y - want) < 0.15, "%s：当たり判定の高さ %.2f が式の高さ %.2f に合う" % [p, hit["position"].y, want])
	w.queue_free()


func test_robot_settles_on_hill_and_cannot_leave_the_field() -> void:
	var w := _world()
	var t: Dictionary = w.stage["terrain"]
	w.place_robot(0, Vector3(-13, Terrain3D.height(t, -13, 13), 13), 0)
	w.place_robot(1, Vector3(29.5, 8, 0), 0)  # 外周の土手の上から外へ
	await _wait_physics(90)
	var r = w.robots[0]
	check(r.global_position.is_finite(), "数値が壊れない")
	check(absf(r.global_position.y - Terrain3D.height(t, r.global_position.x, r.global_position.z)) < 1.6, "丘の上に乗っている（高さ %.2f）" % r.global_position.y)
	for k: int in 120:
		w.set_control(1, 0.0, 1.0)
		await _wait_physics(1)
	check(absf(w.robots[1].global_position.x) < 30.5, "見えない壁で外へ出られない（x %.2f）" % w.robots[1].global_position.x)
	check(not w.has_fallen(1), "落ちない")
	w.queue_free()


func test_meadow_view_draws_ground_and_grass() -> void:
	var s: Dictionary = _data().get_stage("meadow")
	var v := StageView.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(v)
	v.setup(s, -5.0)
	var grass: Array = v.find_children("*", "MultiMeshInstance3D", true, false)
	check(grass.size() == 1, "草を MultiMesh で1つにまとめて描く")
	if grass.size() == 1:
		var n: int = (grass[0] as MultiMeshInstance3D).multimesh.instance_count
		check(n > 2000 and n < 20000, "草の束の数がほどほど（%d）" % n)
	var walls: int = 0
	for mi: Node in v.find_children("*", "MeshInstance3D", true, false):
		if (mi as MeshInstance3D).mesh is BoxMesh:
			walls += 1
	check_eq(walls, 0, "見えない壁は描かない")
	v.queue_free()


func test_meadow_cpu_matches_finish_sanely() -> void:
	var runner := Battle3DRunner.new()
	runner.matches = 8
	runner.parallel = 8
	runner.stage_id = "meadow"
	var results: Array[Dictionary] = await runner.run(Engine.get_main_loop() as SceneTree)
	var s: Dictionary = Battle3DRunner.summarize(results)
	check_eq(s["unfinished"], 0, "すべて決着する")
	check_eq(s["broken"], 0, "数値が壊れない")
	for r: Dictionary in results:
		for i: int in 2:
			check(int(r["stuck"][i]) < 10, "試合 %d 機体 %d が詰まり続けない（抜け出し %d 回）" % [r["index"], i, r["stuck"][i]])
