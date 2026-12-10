# マップを区切る光の障壁（battle3d/stage_builder.gd の build_barrier、rules.json の battle3d.barrier）と、
# 外側の荒野の見た目（view/arena3d/horizon_view.gd）のテスト。障壁を越えて外へ出られないこと、外周から落ちるのは今のままなこと、
# サドンデスで消えないこと、見た目が組み立てられることを確かめる。
extends "res://tests/support/test_case.gd"

const Data3D := preload("res://battle3d/data3d.gd")
const BattleWorld := preload("res://battle3d/battle_world.gd")
const StageBuilder := preload("res://battle3d/stage_builder.gd")
const HorizonView := preload("res://view/arena3d/horizon_view.gd")
const Rng := preload("res://core/rng.gd")


func _data() -> Data3D:
	var d := Data3D.new()
	d.load_dir()
	return d


func _world(stage_id: String) -> BattleWorld:
	var w := BattleWorld.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(w)
	w.setup(_data(), stage_id, 2)
	w.time_limit = 1000.0
	return w


func _wait_physics(frames: int) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	for k: int in frames:
		await tree.physics_frame


func test_barrier_stands_around_every_stage() -> void:
	var data := _data()
	check(data.errors.is_empty(), "データが読める（%s）" % [data.errors])
	for s: Dictionary in data.stages:
		var w := _world(str(s["id"]))
		check_eq(w.barrier_bodies.size(), 4, "%s：障壁は4枚" % s["id"])
		var inner: float = StageBuilder.barrier_half(w.stage, data.cfg["barrier"])
		check(inner > float(w.stage["half_size"]), "%s：障壁はステージの外周より外" % s["id"])
		for b: StaticBody3D in w.barrier_bodies:
			check(b.collision_layer == StageBuilder.LAYER_STAGE, "障壁は機体がぶつかる層")
			check(not w.stage_bodies.has(b), "障壁はサドンデスで崩れる床の箱に入らない")
			var p: Vector3 = b.position
			check(is_equal_approx(maxf(absf(p.x), absf(p.z)), inner + float(data.cfg["barrier"]["thickness"]) * 0.5),
				"%s：壁の真ん中は内側の面から厚さの半分外" % s["id"])
		w.queue_free()


func test_flung_robot_cannot_leave_the_map() -> void:
	# 壁の上を越えて外へ飛ばしても、障壁にぶつかって外へ出ない
	var w := _world("terrace")
	var inner: float = StageBuilder.barrier_half(w.stage, w.data.cfg["barrier"])
	w.place_robot(0, Vector3(10, 4.0, 0), 0)
	w.place_robot(1, Vector3(-10, 0, -10), 0)
	await _wait_physics(2)
	w.robots[0].linear_velocity = Vector3(30, 6, 0)
	var far_x: float = 0.0
	for k: int in 150:
		await _wait_physics(1)
		far_x = maxf(far_x, w.robots[0].global_position.x)
	check(far_x > float(w.stage["half_size"]), "壁を越えて外周の外まで飛んだ（%.1f m）" % far_x)
	check(far_x < inner, "障壁より外へは出ない（%.1f m < %.1f m）" % [far_x, inner])
	check(w.robots[0].global_position.is_finite(), "数値が壊れない")
	w.queue_free()


func test_robot_outside_the_rim_falls() -> void:
	# すり鉢の縁の外（障壁と外周の間）へ押し出された機体は、穴へ落ちて負ける（障壁も穴も機体を受け止めない）
	var w := _world("bowl")
	var inner: float = StageBuilder.barrier_half(w.stage, w.data.cfg["barrier"])
	var gap_x: float = (float(w.stage["half_size"]) + inner) * 0.5
	w.place_robot(0, Vector3(gap_x, 3.0, 0), 90)
	w.place_robot(1, Vector3(-6, 0, 0), 0)
	for k: int in 240:
		await _wait_physics(1)
		if w.over:
			break
	check(w.over, "決着する")
	check_eq(str(w.result.get("reason", "")), "fall", "落下で決着（%s）" % w.result.get("reason", ""))
	check_eq(int(w.result.get("winner", -1)), 1, "落ちなかった方の勝ち")
	w.queue_free()


func test_barrier_survives_restart() -> void:
	var w := _world("terrace")
	var before: Array[StaticBody3D] = w.barrier_bodies.duplicate()
	w.restart()
	await _wait_physics(2)
	for b: StaticBody3D in before:
		check(is_instance_valid(b) and b.is_inside_tree(), "やり直しても障壁はそのまま")
	w.queue_free()


func test_horizon_view_builds() -> void:
	var data := _data()
	var stage: Dictionary = data.get_stage("terrace")
	var v := HorizonView.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(v)
	v.setup(stage, data.cfg)
	for n: String in ["Ground0", "Ground3", "Cliff0", "BarrierWall0", "BarrierWall3", "Rocks", "Mesas"]:
		check(v.get_node_or_null(n) != null, "%s がある" % n)
	var walls: MeshInstance3D = v.get_node("BarrierWall0")
	var inner: float = StageBuilder.barrier_half(stage, data.cfg["barrier"])
	check(absf(walls.position.x) > inner, "光る膜は当たり判定の壁の所にある")
	# 散らす物の置き場所は、上から見て障壁の正方形の外（画面なしでは MultiMesh の位置を読み返せないので、置き場所の関数で確かめる）
	var rng := Rng.new(1)
	var near_ok: bool = true
	for k: int in 500:
		var p: Vector3 = v._ring_point(rng, inner + 1.0, 100.0)
		if maxf(absf(p.x), absf(p.z)) < inner + 1.0 or p.length() > 100.0 + 0.001:
			near_ok = false
	check(near_ok, "散らす物は障壁の外にだけ置く")
	var env := Environment.new()
	HorizonView.configure_environment(env)
	check(env.background_mode == Environment.BG_SKY and env.fog_enabled, "空と霞を設定する")
	await (Engine.get_main_loop() as SceneTree).process_frame
	v.queue_free()


func test_meadow_has_only_the_barrier_at_the_ground_edge() -> void:
	# 草原：障壁は地面の端（見えない壁の所）に、地面の高さから立つ。外の景色は障壁だけで、荒野は作らない
	var data := _data()
	var stage: Dictionary = data.get_stage("meadow")
	check_eq(HorizonView.theme(stage), "meadow", "草原の外は草原")
	var inner: float = StageBuilder.barrier_half(stage, data.cfg["barrier"])
	check(is_equal_approx(inner, float(stage["terrain"]["half"])), "障壁は地面の端に立つ（%.1f m）" % inner)
	var base: float = StageBuilder.barrier_base(stage, inner)
	check(base > 2.0, "障壁の根元は土手の上の高さ（%.2f m）" % base)
	var w := _world("meadow")
	for b: StaticBody3D in w.barrier_bodies:
		var top: float = b.position.y + ((b.get_child(0) as CollisionShape3D).shape as BoxShape3D).size.y * 0.5
		check(is_equal_approx(top, base + float(data.cfg["barrier"]["height"])), "障壁の上は根元から height 上")
	w.queue_free()
	var v := HorizonView.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(v)
	v.setup(stage, data.cfg)
	var names: Array[String] = []
	for c: Node in v.get_children():
		names.append(str(c.name))
	names.sort()
	check_eq(names, ["BarrierWall0", "BarrierWall1", "BarrierWall2", "BarrierWall3"], "作るのは半透明の壁だけ")
	var env := Environment.new()
	HorizonView.configure_environment(env, "meadow")
	check(env.fog_light_color.b > env.fog_light_color.r, "草原の霞は青みがかる")
	await (Engine.get_main_loop() as SceneTree).process_frame
	v.queue_free()
