# 本編（ひとり用の6人戦）を3D物理のバトルで進めるテスト（battle3d/battle3d_backend.gd・battle3d_sim.gd）。
# フレームが3Dの性能に反映されること、3Dで動かないパーツが配られないこと、CPU6人の試合が3Dのバトルで
# ラウンドを重ねて最後の1人まで進むこと（数値が壊れない、決着の理由が今のバトルの呼び名になる）を確かめる。
# 物理の刻みを待つので --fixed-fps 60 で回す。3D物理なので同じ種でも同じ結果になることは確かめない。
extends "res://tests/support/test_case.gd"

const GameData := preload("res://core/game_data.gd")
const MatchSession := preload("res://core/match_session.gd")
const Build := preload("res://core/build.gd")
const PartInstance := preload("res://core/part_instance.gd")
const DefaultAgents := preload("res://agent/default_agents.gd")
const Data3D := preload("res://battle3d/data3d.gd")
const Chassis3D := preload("res://battle3d/chassis3d.gd")
const Battle3DBackend := preload("res://battle3d/battle3d_backend.gd")
const Battle3DSim := preload("res://battle3d/battle3d_sim.gd")
const Arena3DView := preload("res://view/arena3d/arena3d_view.gd")

## テストの試合の制限時間（秒）
const TIME_LIMIT: float = 25.0
const REASONS: Array[String] = ["pit", "destroyed", "time", "self_destruct"]


func _data3d() -> Data3D:
	var d := Data3D.new()
	check(d.load_dir(), "3Dのデータが読める：%s" % ", ".join(d.errors))
	return d


func _frame(id: String, hp: float, pen: float) -> PartInstance:
	var p := PartInstance.new()
	p.def_id = id
	p.kind = GameData.KIND_FRAME
	p.stats = {"hp": hp, "speed_penalty": pen}
	return p


func test_main_game_settings_are_valid() -> void:
	var d := _data3d()
	check(d.check_main_game().is_empty(), "battle3d.main_game が検査を通る")
	check(Battle3DBackend.enabled_for_single_player(d), "ひとり用の本編は3Dで遊ぶ設定になっている")
	for fid: String in ["frame_light", "frame_standard", "frame_heavy", "frame_wedge", "frame_tank", "frame_spider"]:
		check((d.main_game()["frames"] as Dictionary).has(fid), "フレーム %s の3Dの形が決まっている" % fid)
	# 壊れた設定は検査で見つかる
	var bad := _data3d()
	bad.cfg["main_game"] = {"stages": ["nowhere"], "hp_ref": 0, "speed_penalty_ref": 1.5,
		"frames": {"frame_light": {"body": "body_brick", "loco": ""}, "frame_nothing": {"body": "", "loco": ""}}}
	var errs: PackedStringArray = bad.check_main_game()
	check(errs.size() >= 5, "壊れた main_game を見つける（%d 件：%s）" % [errs.size(), " / ".join(errs)])


func test_frames_change_3d_stats() -> void:
	var d := _data3d()
	var mg: Dictionary = d.main_game()
	var base: Dictionary = d.robot_cfg()
	var light: Dictionary = Chassis3D.make_frame_cfg(base, d.chassis, mg, "frame_light", 90.0, 0.05)
	var standard: Dictionary = Chassis3D.make_frame_cfg(base, d.chassis, mg, "frame_standard", 120.0, 0.12)
	var tank: Dictionary = Chassis3D.make_frame_cfg(base, d.chassis, mg, "frame_tank", 180.0, 0.38)
	check(is_equal_approx(float(standard["max_hp"]), float(base["max_hp"])), "hp_ref と同じHPのフレームは基本のHPになる")
	check(float(tank["max_hp"]) > float(standard["max_hp"]) and float(standard["max_hp"]) > float(light["max_hp"]),
		"HPはフレームのHPの順になる（軽量 %.0f < 標準 %.0f < 戦車 %.0f）" % [light["max_hp"], standard["max_hp"], tank["max_hp"]])
	check(float(light["max_speed"]) > float(tank["max_speed"]), "軽量は戦車より速い（%.1f > %.1f）" % [light["max_speed"], tank["max_speed"]])
	check(float(tank["mass"]) > float(light["mass"]), "戦車は軽量より重い")
	check_eq(Chassis3D.frame_ids(mg, "frame_spider"), ["", ""], "多脚フレームは蟻型")
	check_eq(Chassis3D.frame_ids(mg, "no_such_frame"), ["", ""], "知らないフレームは蟻型")


func test_unsupported_parts_are_not_dealt() -> void:
	var data := GameData.new()
	data.load_dir()
	var ids: Array[String] = Battle3DBackend.unsupported_part_ids(data)
	check(ids.has("weapon_harpoon"), "3Dで動かないハープーンガンを外す")
	check(ids.has("weapon_hammer"), "別のブランチで作っているハンマーを外す")
	check(not ids.has("weapon_lifter") and not ids.has("skill_booster"), "3Dで動くパーツは外さない")
	for id: String in ids:
		data.excluded_part_ids[id] = true
	for kind: String in [GameData.KIND_WEAPON, GameData.KIND_SKILL]:
		for d: GameData.PartDef in data.defs_of_kind(kind):
			check(not ids.has(d.id), "外したパーツ %s が抽選の候補に出ない" % d.id)
	check(data.get_part("weapon_harpoon") != null, "外しても型の情報は引ける")


func test_set_build_uses_frame_and_rolled_stats() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var backend := Battle3DBackend.new()
	check(backend.setup(), "3Dのバトルの作り役が準備できる")
	tree.root.add_child(backend)
	var b := Build.new()
	b.frame = _frame("frame_heavy", 160.0, 0.3)
	var w := PartInstance.new()
	w.def_id = "weapon_lifter"
	w.kind = GameData.KIND_WEAPON
	w.stats = {"damage": 7.5, "knockback": 3.0}
	b.weapons.append(w)
	var h := PartInstance.new()
	h.def_id = "weapon_harpoon"
	h.kind = GameData.KIND_WEAPON
	h.stats = {"damage": 5.0, "knockback": 1.0}
	b.weapons.append(h)
	var stage: Dictionary = backend.data3d.get_stage("terrace")
	var sim: Battle3DSim = backend.make_battle([b, b], [null, null], ["", ""], ["A", "B"],
		preload("res://core/rng.gd").new(7), stage, 0)
	var world: Node3D = sim.world
	check_eq(world.chassis_ids[0], ["body_dome", "loco_track"], "重装甲フレームはドーム＋キャタピラー")
	var expect_hp: float = float(backend.data3d.robot_cfg()["max_hp"]) * 160.0 / 120.0
	check(is_equal_approx(world.rules[0].max_hp, expect_hp), "HPはフレームのHPから決まる（%.1f）" % world.rules[0].max_hp)
	check_eq(world.weapons.slots[0].size(), 1, "3Dで動かない武器は付けない")
	check(is_equal_approx(world.weapons.slots[0][0].damage, 7.5), "武器は抽選したダメージのまま付く")
	check_eq(world.build_summary(0)["frame"]["name"], "重装甲フレーム", "操縦士にフレームの名前を渡す")
	check_eq(sim.robots[0].name, "A", "名前が読める")
	check(sim.robots[0].hp > 0.0 and not sim.over, "始まったばかりの試合が読める")
	sim.run_to_end()
	check(sim.over, "最後まで飛ばすと決着する")
	check(REASONS.has(str(sim.result["reason"])), "決着の理由が今のバトルの呼び名になる（%s）" % sim.result["reason"])
	backend.queue_free()
	await tree.process_frame


func test_cpu_match_runs_through_3d_rounds() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var data := GameData.new()
	data.load_dir()
	var backend := Battle3DBackend.new()
	check(backend.setup(), "3Dのバトルの作り役が準備できる")
	backend.time_limit_override = TIME_LIMIT
	tree.root.add_child(backend)
	for id: String in Battle3DBackend.unsupported_part_ids(data):
		data.excluded_part_ids[id] = true
	var setup: Array = []
	for i: int in 6:
		setup.append({"name": "CPU%d" % (i + 1), "is_human": false})
	var s := MatchSession.new(data, 2026, setup, DefaultAgents.new(), backend)
	s.finish_draft()
	var stage_ids: Array = backend.data3d.main_game()["stages"]
	var physics_rounds: int = 0
	var guard: int = 0
	while not s.is_finished() and guard < 200:
		guard += 1
		match s.phase:
			MatchSession.PHASE_BUILD:
				check(stage_ids.has(str(s.stage.get("id", ""))), "ラウンド %d：3Dのステージで戦う（%s）" % [s.round_no, s.stage.get("id", "")])
				s.finish_build()
			MatchSession.PHASE_BATTLE:
				physics_rounds += 1
				await _run_battles_with_physics(tree, s)
			MatchSession.PHASE_ROUND_RESULT:
				_check_round(s)
				s.finish_round_result()
			MatchSession.PHASE_LOOT:
				s.finish_loot()
	check(s.is_finished(), "3Dのバトルで最後の1人まで進む（%d ラウンド）" % s.round_no)
	check_eq(s.alive_players().size(), 1, "生き残りは1人")
	check(physics_rounds == s.round_no, "全ラウンドを物理で回した（%d ラウンド）" % physics_rounds)
	backend.queue_free()
	await tree.process_frame


## 物理の刻みを待って、ラウンドの3試合がそろって決着し、進行役が結果へ進むまで回す
func _run_battles_with_physics(tree: SceneTree, s: MatchSession) -> void:
	var frames: int = 0
	var limit: int = int((TIME_LIMIT + 10.0) * 60.0)
	while s.phase == MatchSession.PHASE_BATTLE and frames < limit:
		await tree.physics_frame
		frames += 1
		s.update(1.0 / 60.0)
		for b: Variant in s.battles:
			for r: Variant in b.sim.robots:
				if is_nan(r.hp) or is_nan(r.x) or is_nan(r.z):
					check(false, "ラウンド %d：数値が壊れた" % s.round_no)
					return
	check(s.phase != MatchSession.PHASE_BATTLE, "ラウンド %d：3試合とも制限時間のうちに決着する" % s.round_no)
	for b: Variant in s.battles:
		check(b.sim is Battle3DSim, "試合は3D物理で行う")
		var kinds: Dictionary = {}
		for e: Dictionary in b.sim.log:
			kinds[str(e["type"])] = true
		check(kinds.has("over"), "決着が記録に残る")
		check(kinds.has("intent"), "操縦士の方針が記録に残る")


func _check_round(s: MatchSession) -> void:
	var h: Dictionary = s.history[s.history.size() - 1]
	check(not (h["battles"] as Array).is_empty(), "ラウンド %d：試合の記録がある" % s.round_no)
	for e: Dictionary in h["battles"]:
		check(REASONS.has(str(e["reason"])), "ラウンド %d：決着の理由が今のバトルの呼び名（%s）" % [s.round_no, e["reason"]])
		var m: float = float(e["margin"])
		check(not is_nan(m) and m >= 0.0 and m <= 1.0, "ラウンド %d：差の値が 0〜1（%s）" % [s.round_no, str(m)])


## 本編の画面で3Dの試合を映す：アリーナが3Dのものになり、試合の絵が描かれ、早送りで速さが上がり、
## 決着すると結果の画面へ進む。タイトルに戻ると作り役が片付き、物理の速さがもとに戻る
func test_battle_screen_shows_3d_battle() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var main: Node = load("res://view/main.tscn").instantiate()
	main.use_llm = false
	tree.root.add_child(main)
	await tree.process_frame
	main.start_game(5150)
	check(main.battle3d != null, "ひとり用の本編は3Dのバトルの作り役を持つ")
	main.session.finish_draft()
	await tree.process_frame
	main.session.finish_build()
	await tree.process_frame
	await tree.process_frame
	var screen: Node = main.screen
	check(screen.get_script() == preload("res://view/arena/battle_screen.gd"), "バトルの画面になる")
	check(screen.arena.get_script() == Arena3DView, "アリーナは3Dのもの")
	check(screen.arena_viewport != null and screen.arena_viewport.render_target_update_mode == SubViewport.UPDATE_ALWAYS,
		"映す試合の絵を描く")
	var sim: Variant = screen.watched_battle.sim
	check(sim is Battle3DSim, "見ている試合は3D物理")
	for _i: int in 120:
		await tree.physics_frame
	check(sim.now() > 0.0, "試合の時間が進む（%.2f 秒）" % sim.now())
	screen.skip()
	await tree.process_frame
	check(is_equal_approx(main.battle_speed, screen.FAST_FORWARD_3D), "「飛ばす」は3Dでは早送りにする")
	# 残りは画面なしと同じく、今の残りHPで決着させて結果へ進める
	main.session.run_battles_to_end()
	for _i: int in 5:
		await tree.process_frame
	check_eq(main.session.phase, MatchSession.PHASE_ROUND_RESULT, "決着するとラウンドの結果へ進む")
	check(is_equal_approx(Engine.time_scale, 1.0), "バトルが終わると物理の速さがもとに戻る")
	main.show_title()
	await tree.process_frame
	check(main.battle3d == null, "タイトルに戻ると3Dのバトルの作り役を片付ける")
	check_eq(Engine.physics_ticks_per_second, 60, "物理の刻みがもとに戻る")
	main.queue_free()
	await tree.process_frame
