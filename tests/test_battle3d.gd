# 3D物理の実験（docs/design-3d.md）のテスト。データの検査と、機体が床に落ち着く・坂を登る・穴に落ちる・曲がる向きを確かめる。
# 物理の刻みを数えて待つので、実時間でも --fixed-fps でも同じように動く。同じ結果になることは確かめない（3D物理は手放した）。
extends "res://tests/support/test_case.gd"

const Data3D := preload("res://battle3d/data3d.gd")
const BattleWorld := preload("res://battle3d/battle_world.gd")
const AgentBrain := preload("res://agent/agent_brain.gd")
const MockBrain := preload("res://agent/mock_brain.gd")
const Rng := preload("res://core/rng.gd")
const Weapons3D := preload("res://battle3d/weapons_3d.gd")
const Battle3DRunner := preload("res://tests/support/battle3d_runner.gd")
const ManualInput := preload("res://battle3d/manual_input.gd")


## いつも同じ方針を返す操縦士（実行役だけを確かめるため）
class FixedBrain extends AgentBrain:
	var intent: String = "charge"
	var _asked: bool = false

	func _init(fixed_intent: String) -> void:
		intent = fixed_intent

	func request(_observation: Dictionary) -> void:
		_asked = true

	func poll(_now: float) -> Dictionary:
		if not _asked:
			return {}
		_asked = false
		return {"intent": intent, "skill": null, "say": ""}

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


func test_sandbox_held_key_not_repressed_after_reload() -> void:
	# G でシーンを読み直したとき、押したままの G を新しいシーンで「今押された」と見なさない（1回の G でステージが2〜3個飛ぶ不具合）
	var scene := load("res://view/arena3d/sandbox_3d.tscn") as PackedScene
	var old_scene: Node3D = scene.instantiate()
	_send_key(KEY_G, true)
	check(old_scene._pressed(KEY_G), "G を押した瞬間は「今押された」になる")
	# 読み直し後の新しいシーン（G はまだ押されたまま）
	var new_scene: Node3D = scene.instantiate()
	check(not new_scene._pressed(KEY_G), "読み直した直後、押したままの G は「今押された」にならない")
	_send_key(KEY_G, false)
	check(not new_scene._pressed(KEY_G), "離したときは「今押された」にならない")
	_send_key(KEY_G, true)
	check(new_scene._pressed(KEY_G), "もう一度押せば「今押された」になる")
	_send_key(KEY_G, false)
	new_scene._pressed(KEY_G)
	old_scene.free()
	new_scene.free()


## キーを押す・離す入力を送る（同じフレームで同じ入力を使い回すとエラーになるので、毎回作る）
func _send_key(key: Key, pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = key
	ev.pressed = pressed
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func test_ant_legs_walk_with_tripod_gait() -> void:
	# 蟻型の脚：歩くと脚が踏み出し、浮いている脚はいつも3本まで（三脚歩行）。脚先は地面の近くにある
	var tree := Engine.get_main_loop() as SceneTree
	var sandbox: Node3D = (load("res://view/arena3d/sandbox_3d.tscn") as PackedScene).instantiate()
	tree.root.add_child(sandbox)
	# 赤を蟻型にする（試走場は人型でない機体で始まることがある）
	sandbox._body_pick[0] = -1
	sandbox._build_view(0)
	# ふつうに歩くときの脚を見るので、武器とブースターは外す（ブーストの速さでは脚が置き直しになる）
	for i: int in 2:
		sandbox._skill_pick[i] = sandbox.SKILL_CHOICES.size() - 1
		sandbox._loadout[i] = sandbox.LOADOUTS.size() - 1
		sandbox._apply_loadout(i)
	sandbox._watch = true
	sandbox._apply_pilots()
	var legs = sandbox.robot_views[0].legs
	check(legs.uses_models, "脚は腿・すね・付け根のモデルで描く")
	var steps: int = 0
	var max_up: int = 0
	var was: Array[bool] = [false, false, false, false, false, false]
	for k: int in 240:
		await tree.physics_frame  # 物理の刻みで4秒分（脚は描画のたびに動くが、数えるのは刻みごとでよい）
		var up: int = 0
		for i: int in 6:
			if legs._stepping[i]:
				up += 1
				if not was[i]:
					steps += 1
			was[i] = legs._stepping[i]
		max_up = maxi(max_up, up)
	check(steps >= 6, "歩くと脚が踏み出す（%d 歩）" % steps)
	check(max_up <= 3, "浮いている脚は3本まで（最大 %d 本）" % max_up)
	var body: Node3D = sandbox.world.robots[0]
	for i: int in 6:
		var f: Vector3 = legs._foot[i]
		check(f.distance_to(body.global_position) < 3.5 and is_finite(f.y), "脚先が体の近くにある（脚 %d）" % i)
	sandbox._body_pick[0] = 0  # 選んだ胴体は static で残るので、はじめの値に戻す
	sandbox.queue_free()


func test_wasd_follows_the_screen() -> void:
	# WASD は画面の向き：前を向いた機体で、W は真っすぐ進み、A は左へ曲がる。真後ろ（S）はその場で回る
	var fwd := Vector3(1, 0, 0)
	var view := Vector3(1, 0, 0)  # 画面の奥が機体の前
	var w: Vector2 = ManualInput.control_for(fwd, view, 1.0, 0.0)
	check(absf(w.x) < 0.01 and w.y > 0.99, "W は真っすぐ（%s）" % w)
	var a: Vector2 = ManualInput.control_for(fwd, view, 0.0, -1.0)
	check(a.x > 0.9 and a.y < 0.01, "A は左へ回る（%s）" % a)
	var d: Vector2 = ManualInput.control_for(fwd, view, 0.0, 1.0)
	check(d.x < -0.9, "D は右へ回る（%s）" % d)
	var wa: Vector2 = ManualInput.control_for(fwd, view, 1.0, -1.0)
	check(wa.x > 0.5 and wa.y > 0.3, "W+A は左へ曲がりながら進む（%s）" % wa)
	check(ManualInput.control_for(fwd, view, 0.0, 0.0) == Vector2.ZERO, "押さなければ止まる")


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


# ---- 段階2：2体とぶつかり合い ----

## 機体 0 を走らせ続けて、条件を満たすか frames 刻みたつまで待つ。満たしたら true
func _drive_until(w: BattleWorld, frames: int, steer: float, throttle: float, done: Callable) -> bool:
	for k: int in frames:
		w.set_control(0, steer, throttle)
		await _wait_physics(1)
		if done.call():
			return true
	return false


## a が助走して、止まっている b に体当たりする。b が受けたダメージと、ぶつかる速さを返す
func _ram_damage(a_ground: Vector3, b_ground: Vector3) -> Dictionary:
	var w := _world(2)
	w.place_robot(0, a_ground, 0)
	w.place_robot(1, b_ground, 90)  # b は横を向けて止まっている
	await _wait_physics(20)
	var got: bool = await _drive_until(w, 360, 0.0, 1.0, func() -> bool:
		return w.log.any(func(e: Dictionary) -> bool: return e["type"] == "ram"))
	var out: Dictionary = {"hit": got, "damage": 0.0, "speed": 0.0}
	for e: Dictionary in w.log:
		if e["type"] == "ram":
			out = {"hit": true, "damage": float(e["damage"][1]), "speed": float(e["speed"])}
			break
	w.queue_free()
	return out


func test_ram_downhill_hurts_more_than_on_flat() -> void:
	# 同じ助走の長さで、高台から東の坂を下ってぶつかる場合と、平地でぶつかる場合を比べる
	var downhill: Dictionary = await _ram_damage(Vector3(-3, 2, 0), Vector3(12.5, 0, 0))
	var flat: Dictionary = await _ram_damage(Vector3(-3, 0, -12), Vector3(12.5, 0, -12))
	check(downhill["hit"] and flat["hit"], "どちらもぶつかる")
	check(flat["damage"] > 0.0, "平地でも最高速度でぶつかればダメージが入る（%.2f、速さ %.2f）" % [flat["damage"], flat["speed"]])
	check(downhill["speed"] > flat["speed"] + 0.5,
		"坂を下るとぶつかる速さが上がる（坂 %.2f / 平地 %.2f）" % [downhill["speed"], flat["speed"]])
	check(downhill["damage"] > flat["damage"],
		"坂を下ってぶつかると平地より大きいダメージ（坂 %.2f / 平地 %.2f）" % [downhill["damage"], flat["damage"]])


func test_push_opponent_into_pit_wins_by_fall() -> void:
	var w := _world(2)
	# 北東の角の穴（x 9 から先に床がない）の手前に相手を置き、後ろから押し込む
	w.place_robot(0, Vector3(1, 0, 12), 0)
	w.place_robot(1, Vector3(6.5, 0, 12), 90)
	await _wait_physics(20)
	await _drive_until(w, 600, 0.0, 1.0, func() -> bool: return w.over)
	check(w.over, "決着する")
	check_eq(w.result.get("winner"), 0, "押し込んだ側の勝ち")
	check_eq(w.result.get("reason"), BattleWorld.REASON_FALL, "落下で決着")
	w.queue_free()


func test_destroyed_when_hp_runs_out() -> void:
	var w := _world(2)
	w.place_robot(0, Vector3(-3, 0, -12), 0)
	w.place_robot(1, Vector3(12.5, 0, -12), 90)
	w.rules[1].hp = 0.5
	await _wait_physics(20)
	await _drive_until(w, 360, 0.0, 1.0, func() -> bool: return w.over)
	check_eq(w.result.get("winner"), 0, "HPを削りきった側の勝ち")
	check_eq(w.result.get("reason"), BattleWorld.REASON_DESTROYED, "破壊で決着")
	check(w.robots[1].disabled, "壊れた機体は動かない")
	w.queue_free()


func test_time_limit_ends_in_draw_or_hp_ratio() -> void:
	var w := _world(2)
	w.time_limit = 1.0
	await _wait_physics(70)
	check(w.over, "制限時間で決着する")
	check_eq(w.result.get("reason"), BattleWorld.REASON_TIME, "時間切れ")
	check_eq(w.result.get("winner"), -1, "HPが同じなら引き分け")
	w.restart()
	w.time_limit = 1.0
	w.rules[0].hp -= 10.0
	await _wait_physics(70)
	check_eq(w.result.get("winner"), 1, "残りHPの割合が高い方の勝ち")
	w.queue_free()


func test_flipped_robot_rights_itself() -> void:
	var w := _world(2)
	var r = w.robots[0]
	# 平らな所で、裏返しにして置く
	w.place_robot(0, Vector3(-11, 0.5, 10), 30)
	r.global_transform = Transform3D(Basis(Vector3.RIGHT, PI) * r.global_transform.basis, r.global_position)
	await _wait_physics(60)
	check(r.tilt() > 1.5, "裏返しのまま止まっている（傾き %.2f）" % r.tilt())
	var sec: float = float(w.data.cfg["match"]["self_right"]["sec"])
	await _wait_physics(int(sec * 60.0) + 90)
	check(r.tilt() < 0.05, "決まった時間で起き上がる（傾き %.3f）" % r.tilt())
	check(w.log.any(func(e: Dictionary) -> bool: return e["type"] == "self_right" and e["robot"] == 0),
		"起き上がったことが記録に残る")
	check(r.ground_ratio == 1.0, "起き上がったあと接地している")
	w.queue_free()


func test_stuck_robots_are_pushed_apart() -> void:
	var w := _world(2)
	# 正面から押し合わせる（どちらも進めない）
	w.place_robot(0, Vector3(-3, 0, -12), 0)
	w.place_robot(1, Vector3(-0.9, 0, -12), 180)
	await _wait_physics(10)
	var sec: float = float(w.data.cfg["match"]["stuck"]["sec"])
	for k: int in int(sec * 60.0) + 120:
		w.set_control(0, 0.0, 0.3)
		w.set_control(1, 0.0, 0.3)
		await _wait_physics(1)
		if w.log.any(func(e: Dictionary) -> bool: return e["type"] == "unstick"):
			break
	check(w.log.any(func(e: Dictionary) -> bool: return e["type"] == "unstick"), "押し合いが続くと押し離される")
	w.queue_free()


func test_numbers_stay_sane_in_a_scramble() -> void:
	# 2体を高台の上でぶつけ合わせ、数値が壊れず、床をすり抜けないことを確かめる
	var w := _world(2)
	w.place_robot(0, Vector3(-3, 2, -3), 45)
	w.place_robot(1, Vector3(3, 2, 3), 225)
	w.time_limit = 1000.0
	for k: int in 600:
		var s: float = sin(float(k) * 0.05)
		w.set_control(0, s, 1.0)
		w.set_control(1, -s, 1.0)
		await _wait_physics(1)
		for i: int in 2:
			var r = w.robots[i]
			check(_finite(r.global_position) and _finite(r.linear_velocity) and _finite(r.angular_velocity),
				"数値が壊れない（機体 %d、%d 刻み目）" % [i, k])
			check(is_finite(w.rules[i].hp) and w.rules[i].hp >= 0.0 and w.rules[i].hp <= w.rules[i].max_hp,
				"HPが範囲内（機体 %d）" % i)
		if not failures.is_empty() or w.over:
			break
	for i: int in 2:
		var p: Vector3 = w.robots[i].global_position
		var inside: bool = absf(p.x) < 15.5 and absf(p.z) < 15.5
		check(not inside or p.y > -0.2 or w.has_fallen(i), "穴の外で床をすり抜けていない（機体 %d、%s）" % [i, str(p)])
	w.queue_free()


func test_ram_knocks_and_tilts_the_victim_more_than_the_rammer() -> void:
	# 平地で止まっている相手の横腹へ体当たりすると、相手は傾いて飛ばされ、ぶつけた側はあまり傾かない
	var w := _world(2)
	w.time_limit = 1000.0
	w.place_robot(0, Vector3(-7, 0, -12), 0)
	w.place_robot(1, Vector3(6, 0, -12), 90)
	await _wait_physics(20)
	var hit: bool = await _drive_until(w, 300, 0.0, 1.0, func() -> bool:
		return w.log.any(func(e: Dictionary) -> bool: return e["type"] == "ram"))
	check(hit, "ぶつかる")
	var start: Vector3 = w.robots[1].global_position
	var tilt_a: float = 0.0
	var tilt_b: float = 0.0
	var dist_b: float = 0.0
	for k: int in 120:
		w.set_control(0, 0.0, 0.0)
		await _wait_physics(1)
		tilt_a = maxf(tilt_a, w.robots[0].tilt())
		tilt_b = maxf(tilt_b, w.robots[1].tilt())
		dist_b = maxf(dist_b, Vector2(w.robots[1].global_position.x - start.x, w.robots[1].global_position.z - start.z).length())
	check(tilt_b > 1.0 - cos(deg_to_rad(15.0)), "相手は大きく傾く（傾き %.3f）" % tilt_b)
	check(dist_b > 2.0, "相手は飛ばされる（%.2f m）" % dist_b)
	check(tilt_a < tilt_b, "ぶつけた側は相手より傾かない（%.3f / %.3f）" % [tilt_a, tilt_b])
	w.queue_free()



# ---- 段階3：CPU操縦 ----

## 経路探索の網が使えるようになるまで待つ（網を置いてから数刻みかかる）
func _wait_nav(w: BattleWorld) -> void:
	var map: RID = w.get_world_3d().navigation_map
	for k: int in 60:
		var p: PackedVector3Array = NavigationServer3D.map_get_path(map, Vector3(-11, 0, 6), Vector3(0, 2, 0), true)
		if not p.is_empty():
			return
		await _wait_physics(1)


func test_nav_path_goes_over_ramp() -> void:
	var w := _world(1)
	await _wait_nav(w)
	var map: RID = w.get_world_3d().navigation_map
	var path: PackedVector3Array = NavigationServer3D.map_get_path(map, Vector3(-11, 0, 6), Vector3(0, 2, 0), true)
	check(path.size() >= 2, "出る位置から高台の真ん中まで道が引ける（%d 点）" % path.size())
	if path.size() >= 2:
		check(path[path.size() - 1].y > 1.5, "道の終わりは高台の上（高さ %.2f）" % path[path.size() - 1].y)
		var on_ramp: bool = false
		for v: Vector3 in path:
			on_ramp = on_ramp or (v.y > 0.6 and v.y < 1.9)
		check(on_ramp, "道は坂の途中を通る")
	var into_pit: Vector3 = NavigationServer3D.map_get_closest_point(map, Vector3(12, 0, 12))
	check(not (into_pit.x > 9.0 and into_pit.z > 9.0), "穴の中には網がない（一番近い点 %s）" % str(into_pit))
	w.queue_free()


func test_cpu_charge_climbs_to_enemy_on_plateau() -> void:
	var w := _world(2)
	w.place_robot(1, Vector3(0, 2, 0), 90)  # 相手は高台の真ん中で止まっている
	await _wait_nav(w)
	w.set_brain(0, FixedBrain.new("charge"))
	var hit: bool = await _drive_until_cpu(w, 600, func() -> bool:
		return w.log.any(func(e: Dictionary) -> bool: return e["type"] == "ram") 			or w.robots[0].global_position.distance_to(w.robots[1].global_position) < 2.5)
	check(hit, "坂を登って高台の相手まで届く（距離 %.2f）" % w.robots[0].global_position.distance_to(w.robots[1].global_position))
	check(not w.has_fallen(0), "自分は落ちない")
	w.queue_free()


func test_cpu_take_high_climbs_plateau() -> void:
	var w := _world(2)
	w.place_robot(1, Vector3(11, 0, -6), 180)
	await _wait_nav(w)
	w.set_brain(0, FixedBrain.new("take_high"))
	var up: bool = await _drive_until_cpu(w, 600, func() -> bool: return w.robots[0].global_position.y > 2.3)
	check(up, "高台に登る（高さ %.2f）" % w.robots[0].global_position.y)
	w.queue_free()


func test_cpu_push_to_pit_wins_without_falling_itself() -> void:
	var w := _world(2)
	w.place_robot(0, Vector3(-8, 0, 7), 0)
	w.place_robot(1, Vector3(6.5, 0, 12), 90)  # 北東の角の穴（x 9 から先）の手前で止まっている相手
	await _wait_nav(w)
	w.set_brain(0, FixedBrain.new("push_to_pit"))
	await _drive_until_cpu(w, 1200, func() -> bool: return w.over)
	check(w.over, "決着する")
	check_eq(w.result.get("reason"), BattleWorld.REASON_FALL, "落下で決着")
	check_eq(w.result.get("winner"), 0, "押し込んだ側の勝ち（自分は落ちない）")
	w.queue_free()


func test_beached_robot_is_rescued() -> void:
	# 外周の壁の上に、壁をまたぐ向きで載せる（四隅とも床に届かず、動けない）
	var w := _world(2)
	await _wait_nav(w)
	w.place_robot(0, Vector3(15.5, 2.5, 0), 0)
	var sec: float = float(w.data.cfg["match"]["rescue"]["sec"])
	await _wait_physics(int(sec * 60.0) + 60)
	var p: Vector3 = w.robots[0].global_position
	check(w.log.any(func(e: Dictionary) -> bool: return e["type"] == "rescue" and e["robot"] == 0), "救出が記録に残る")
	check(absf(p.x) < 14.5 and p.y < 1.0, "壁の内側の床に戻る（%s）" % str(p))
	check(w.robots[0].ground_ratio == 1.0, "戻ったあと接地している")
	w.queue_free()


func test_fifty_cpu_matches_finish_sanely() -> void:
	# 段階5：CPUどうし（今の仮の頭脳、武器の組み合わせ16通りを順に）の50試合を別々の世界で同時に回す。
	# 必ず決着し、数値が壊れず、段差で詰まり続けない。決着の内訳と1試合あたりの時間を出す
	var runner := Battle3DRunner.new()
	runner.matches = 50
	runner.parallel = 25
	var t0: int = Time.get_ticks_msec()
	var results: Array[Dictionary] = await runner.run(Engine.get_main_loop() as SceneTree)
	var wall: float = float(Time.get_ticks_msec() - t0) / 1000.0
	check_eq(results.size(), 50, "50試合の結果がある")
	var s: Dictionary = Battle3DRunner.summarize(results)
	check_eq(s["unfinished"], 0, "すべて決着する")
	check_eq(s["broken"], 0, "数値が壊れない")
	for r: Dictionary in results:
		for i: int in 2:
			check(int(r["stuck"][i]) < 10, "試合 %d 機体 %d が段差で詰まり続けない（抜け出し %d 回）" % [r["index"], i, r["stuck"][i]])
	var lines: PackedStringArray = Battle3DRunner.report_lines(s, wall)
	check(lines.size() >= 3 and lines[1].begins_with("決着："), "決着の内訳と1試合あたりの時間を出せる")
	for line: String in lines:
		print("    " + line)


## CPUに任せたまま、条件を満たすか frames 刻みたつまで待つ
func _drive_until_cpu(w: BattleWorld, frames: int, done: Callable) -> bool:
	for k: int in frames:
		await _wait_physics(1)
		if done.call():
			return true
	return false



# ---- 段階4：武器 ----

## 別々の世界（SubViewport）に BattleWorld を置く（何試合かを同時に回すため）
func _world_in_viewport(holders: Array) -> BattleWorld:
	var vp := SubViewport.new()
	vp.own_world_3d = true
	(Engine.get_main_loop() as SceneTree).root.add_child(vp)
	var w := BattleWorld.new()
	vp.add_child(w)
	w.setup(_data(), STAGE, 2)
	w.time_limit = 1000.0
	holders.append(vp)
	return w


func test_ram_damage_goes_to_who_closed_the_gap() -> void:
	# 止まっている相手にぶつけると、相手は大きく、ぶつけた側は self_share の割合だけ受ける
	var w := _world(2)
	w.place_robot(0, Vector3(-7, 0, -12), 0)
	w.place_robot(1, Vector3(6, 0, -12), 90)
	await _wait_physics(20)
	await _drive_until(w, 300, 0.0, 1.0, func() -> bool:
		return w.log.any(func(e: Dictionary) -> bool: return e["type"] == "ram"))
	var ram: Dictionary = {}
	for e: Dictionary in w.log:
		if e["type"] == "ram":
			ram = e
			break
	check(not ram.is_empty(), "ぶつかる")
	if not ram.is_empty():
		var to_rammer: float = float(ram["damage"][0])
		var to_victim: float = float(ram["damage"][1])
		var share: float = float(w.data.cfg["ram"]["self_share"])
		check(to_victim > 0.0 and to_rammer < to_victim, "受ける側の方が大きい（ぶつけた側 %.2f / 相手 %.2f）" % [to_rammer, to_victim])
		check(absf(to_rammer - to_victim * share) < to_victim * 0.1 + 0.05,
			"ぶつけた側は相手のおよそ %.1f 倍（%.2f / %.2f）" % [share, to_rammer, to_victim])
	w.queue_free()


func test_launch_angle_reaches_the_target() -> void:
	var g: float = 9.8
	var speed: float = 16.0
	for target: Vector2 in [Vector2(10, 0), Vector2(12, -2), Vector2(8, 2)]:
		var a: Variant = Weapons3D.launch_angle(target.x, target.y, speed, g)
		check(a != null, "届く距離なら角度が出る（%s）" % str(target))
		if a != null:
			var t: float = target.x / (speed * cos(float(a)))
			var y: float = speed * sin(float(a)) * t - 0.5 * g * t * t
			check(absf(y - target.y) < 0.01, "その角度で撃つと狙った高さを通る（%s：%.3f）" % [str(target), y])
	check(Weapons3D.launch_angle(30.0, 0.0, speed, g) == null, "届かない距離では角度が出ない")
	var low: float = float(Weapons3D.launch_angle(12.0, -2.0, speed, g))
	var high: float = float(Weapons3D.launch_angle(12.0, 2.0, speed, g))
	check(low < high, "低い所を狙う方が浅い角度で届く")


func test_lifter_lifts_and_damages() -> void:
	var w := _world(2)
	w.set_weapons(0, ["weapon_lifter"])
	w.place_robot(0, Vector3(-7, 0, -12), 0)
	w.place_robot(1, Vector3(-1, 0, -12), 90)
	await _wait_physics(20)
	var max_tilt: float = 0.0
	var lifted: bool = false
	for k: int in 240:
		lifted = lifted or w.log.any(func(e: Dictionary) -> bool: return e["type"] == "lift")
		w.set_control(0, 0.0, 0.0 if lifted else 1.0)
		await _wait_physics(1)
		max_tilt = maxf(max_tilt, w.robots[1].tilt())
	check(lifted, "近づくとリフターで持ち上げる")
	check(w.rules[1].hp < w.rules[1].max_hp, "持ち上げた相手にダメージが入る（HP %.1f）" % w.rules[1].hp)
	check(max_tilt > 1.0 - cos(deg_to_rad(45.0)), "相手は大きく傾く（傾き %.2f）" % max_tilt)
	w.queue_free()


func test_lifter_flips_sometimes_not_always() -> void:
	# 相手の向きを12通りに変えて同時に持ち上げる。ひっくり返る（起き上がりが記録される）のは、全部でも0でもない
	var holders: Array = []
	var worlds: Array[BattleWorld] = []
	for k: int in 12:
		var w := _world_in_viewport(holders)
		w.set_weapons(0, ["weapon_lifter"])
		w.place_robot(0, Vector3(-7, 0, -12), 0)
		w.place_robot(1, Vector3(-1, 0, -12), 30.0 * k)
		worlds.append(w)
	await _wait_physics(20)
	for f: int in 60 * 6:
		for w: BattleWorld in worlds:
			var lifted: bool = w.log.any(func(e: Dictionary) -> bool: return e["type"] == "lift")
			w.set_control(0, 0.0, 0.0 if lifted else 1.0)
		await _wait_physics(1)
	var lifted_n: int = 0
	var flipped_n: int = 0
	for w: BattleWorld in worlds:
		if w.log.any(func(e: Dictionary) -> bool: return e["type"] == "lift"):
			lifted_n += 1
		if w.log.any(func(e: Dictionary) -> bool: return e["type"] == "self_right" and e["robot"] == 1):
			flipped_n += 1
	check_eq(lifted_n, 12, "どの向きでも持ち上げる")
	check(flipped_n > 0 and flipped_n < 12, "ひっくり返るのは毎回ではない（%d / 12）" % flipped_n)
	for vp: Node in holders:
		vp.queue_free()


func test_rocket_from_high_ground_hits_target_below() -> void:
	var w := _world(2)
	w.set_weapons(1, [])
	w.set_weapons(0, ["weapon_rocket"])
	w.place_robot(0, Vector3(2, 2, -2), rad_to_deg(atan2(-6.0, 10.0)))  # 高台の上から、下の相手の方を向く
	w.place_robot(1, Vector3(12, 0, -8), 90)
	await _wait_physics(240)
	var shots: int = w.log.filter(func(e: Dictionary) -> bool: return e["type"] == "shot").size()
	var hits: int = w.log.filter(func(e: Dictionary) -> bool: return e["type"] == "explode" and float(e["damage"]) > 0.0).size()
	check(shots > 0, "撃つ")
	check(hits > 0, "高台から撃ったロケットが下の相手に届く（撃った %d / 当たった %d）" % [shots, hits])
	check(w.rules[1].hp < w.rules[1].max_hp, "相手にダメージが入る")
	check_eq(w.weapons.ammo_total(0), 6 - shots, "撃った分だけ弾が減る")
	w.queue_free()


func test_rocket_holds_fire_out_of_range() -> void:
	var w := _world(2)
	w.set_weapons(0, ["weapon_rocket"])
	w.place_robot(0, Vector3(-13, 0, -12), 0)
	w.place_robot(1, Vector3(13, 0, -12), 90)  # 26m先（射程18mより遠い）
	await _wait_physics(120)
	check(not w.log.any(func(e: Dictionary) -> bool: return e["type"] == "shot"), "射程の外では撃たない")
	w.queue_free()


func test_unknown_or_unsupported_weapons_are_skipped() -> void:
	var w := _world(2)
	var skipped: PackedStringArray = w.set_weapons(0, ["weapon_lifter", "weapon_harpoon", "no_such_weapon"])
	check_eq(Array(skipped), ["weapon_harpoon", "no_such_weapon"], "3Dでまだ動かない武器（銛）と、ないIDは付けない")
	check_eq(w.weapons.slots[0].size(), 1, "リフターだけ付く")
	check_eq(w.build_summary(0)["weapons"].size(), 1, "操縦士に渡す説明にも武器が入る")
	w.queue_free()


# ---- ブースター（スキル） ----

func test_booster_speeds_up_and_waits_for_cooldown() -> void:
	var w := _world(2)
	w.set_skills(0, ["skill_booster"])
	w.place_robot(0, Vector3(-8, 0, -12), 0)
	await _drive_until(w, 75, 0.0, 1.0, func() -> bool: return false)
	var normal: float = _flat_speed(w.robots[0])
	w.use_skill(0)
	var top: float = 0.0
	for k: int in 40:
		w.set_control(0, 0.0, 1.0)
		await _wait_physics(1)
		top = maxf(top, _flat_speed(w.robots[0]))
	var used: int = w.log.filter(func(e: Dictionary) -> bool: return e["type"] == "skill").size()
	check_eq(used, 1, "使える")
	check(top > normal * 1.6, "速さが大きく上がる（ふつう %.1f → %.1f）" % [normal, top])
	check(not w.skills.observation(0)[0]["ready"], "使ったあとはしばらく使えない")
	w.use_skill(0)
	await _wait_physics(30)
	check_eq(w.log.filter(func(e: Dictionary) -> bool: return e["type"] == "skill").size(), 1, "待ち時間の間は使えない（予約は残る）")
	w.queue_free()


func test_boosted_ram_hurts_more() -> void:
	var holders: Array = []
	var worlds: Array[BattleWorld] = []
	for boost: bool in [false, true]:
		var w := _world_in_viewport(holders)
		w.set_skills(0, ["skill_booster"])
		w.place_robot(0, Vector3(-8, 0, -12), 0)
		w.place_robot(1, Vector3(7, 0, -12), 90)
		worlds.append(w)
	await _wait_physics(20)
	for f: int in 240:
		for k: int in 2:
			var w: BattleWorld = worlds[k]
			var hit: bool = w.log.any(func(e: Dictionary) -> bool: return e["type"] == "ram")
			w.set_control(0, 0.0, 0.0 if hit else 1.0)
			if k == 1 and w.robots[0].global_position.x > -1.0:
				w.use_skill(0)
		await _wait_physics(1)
	var dmg: Array[float] = []
	for w: BattleWorld in worlds:
		var d: float = 0.0
		for e: Dictionary in w.log:
			if e["type"] == "ram":
				d = float(e["damage"][1])
				break
		dmg.append(d)
	check(dmg[0] > 0.0, "ふつうの体当たりもダメージが入る（%.1f）" % dmg[0])
	check(dmg[1] > dmg[0] * 2.0, "ブーストした体当たりはずっと強い（ふつう %.1f / ブースト %.1f）" % [dmg[0], dmg[1]])
	for vp: Node in holders:
		vp.queue_free()


func test_cpu_uses_booster_when_charging() -> void:
	var w := _world(2)
	w.set_skills(0, ["skill_booster"])
	await _wait_nav(w)
	w.place_robot(0, Vector3(-6, 0, -12), 0)
	w.place_robot(1, Vector3(4, 0, -12), 90)
	w.set_brain(0, MockBrain.new(Rng.new(7)), "とにかく突撃して殴れ")
	var used: bool = await _drive_until_cpu(w, 300, func() -> bool:
		return w.log.any(func(e: Dictionary) -> bool: return e["type"] == "skill" and e["robot"] == 0))
	check(used, "突撃中に相手が近いと、CPUがブースターを使う")
	check(w.build_summary(0)["skills"].size() == 1, "操縦士に渡す説明にスキルが入る")
	w.queue_free()


func test_unknown_skills_are_skipped() -> void:
	var w := _world(2)
	var skipped: PackedStringArray = w.set_skills(0, ["skill_booster", "no_such_skill"])
	check_eq(Array(skipped), ["no_such_skill"], "ないIDは付けない（スキルはすべて3Dで動く）")
	check_eq(w.skills.slots[0].size(), 1, "ブースターだけ付く")
	w.queue_free()


static func _flat_speed(r: Node3D) -> float:
	return Vector2(r.linear_velocity.x, r.linear_velocity.z).length()


# ---- 段階6：すり鉢 ----

func test_bowl_paths_go_down_the_ramps() -> void:
	# 前のテストの網が残っている世界を避けて、別の世界に置く
	var vp := SubViewport.new()
	vp.own_world_3d = true
	(Engine.get_main_loop() as SceneTree).root.add_child(vp)
	var w := BattleWorld.new()
	vp.add_child(w)
	w.setup(_data(), "bowl", 2)
	var map: RID = w.get_world_3d().navigation_map
	var path: PackedVector3Array = PackedVector3Array()
	for k: int in 60:
		path = NavigationServer3D.map_get_path(map, Vector3(-9, 2, 9), Vector3(0, 0, -4.25), true)
		if not path.is_empty():
			break
		await _wait_physics(1)
	check(path.size() >= 2, "角の台から低い輪まで道が引ける（%d 点）" % path.size())
	if path.size() >= 2:
		check(path[path.size() - 1].y < 1.0, "道の終わりは低い輪（高さ %.2f）" % path[path.size() - 1].y)
		# 崖を飛び降りない：隣り合う点の間の傾きが坂（2 ÷ 5 = 0.4）ほどに収まる（崖は横に進まずに2m落ちる）
		var steepest: float = 0.0
		for k: int in path.size() - 1:
			var run: float = Vector2(path[k + 1].x - path[k].x, path[k + 1].z - path[k].z).length()
			steepest = maxf(steepest, absf(path[k + 1].y - path[k].y) / maxf(run, 0.01))
		check(steepest < 0.6, "道は坂を通る（崖を飛び降りない。一番急な所の傾き %.2f）" % steepest)
	for i: int in 2:
		check(w.robots[i].global_position.y > 2.0, "機体 %d は角の台の上に出る" % i)
	vp.queue_free()


func test_bowl_cpu_matches_finish_sanely() -> void:
	var runner := Battle3DRunner.new()
	runner.matches = 12
	runner.parallel = 12
	runner.stage_id = "bowl"
	var t0: int = Time.get_ticks_msec()
	var results: Array[Dictionary] = await runner.run(Engine.get_main_loop() as SceneTree)
	var s: Dictionary = Battle3DRunner.summarize(results)
	check_eq(results.size(), 12, "12試合の結果がある")
	check_eq(s["unfinished"], 0, "すべて決着する")
	check_eq(s["broken"], 0, "数値が壊れない")
	for line: String in Battle3DRunner.report_lines(s, float(Time.get_ticks_msec() - t0) / 1000.0):
		print("    " + line)


# ---- 試走場のカメラの操作 ----

func test_tank_controls_map_keys_to_robot_frame() -> void:
	check_eq(ManualInput.tank_control(1.0, 0.0), Vector2(0.0, 1.0), "W は前へ")
	check_eq(ManualInput.tank_control(-1.0, 0.0), Vector2(0.0, -1.0), "S は後ろへ")
	check_eq(ManualInput.tank_control(0.0, -1.0), Vector2(1.0, 0.0), "A は左へ曲がる（steer +1 が左）")
	check_eq(ManualInput.tank_control(0.0, 1.0), Vector2(-1.0, 0.0), "D は右へ曲がる")


func test_sandbox_camera_modes_switch() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var sandbox: Node3D = (load("res://view/arena3d/sandbox_3d.tscn") as PackedScene).instantiate()
	tree.root.add_child(sandbox)
	await _wait_physics(10)
	# 前の設定：機体から見た操作になり、カメラは機体の後ろに来る
	sandbox._cam_mode = sandbox.CAM_CLASSIC
	sandbox._apply_cam_mode()
	check(sandbox.input.tank_controls, "前の設定では機体から見た操作になる")
	for k: int in 90:
		await tree.process_frame
	var body: Node3D = sandbox.world.robots[0]
	var f: Vector3 = body.global_transform.basis.x
	var to_cam: Vector3 = sandbox.camera.global_position - body.global_position
	check(Vector2(f.x, f.z).dot(Vector2(to_cam.x, to_cam.z)) < 0.0, "前の設定ではカメラが機体の後ろにある")
	# マウス：画面の向きの操作に戻り、ホイールで寄る・引く
	sandbox._cam_mode = sandbox.CAM_MOUSE
	sandbox._apply_cam_mode()
	check(not sandbox.input.tank_controls, "マウスのモードでは画面の向きの操作")
	var d0: float = sandbox._cam_dist
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	sandbox._unhandled_input(wheel)
	check(sandbox._cam_dist < d0, "ホイールを上へ回すと寄る（%.2f → %.2f）" % [d0, sandbox._cam_dist])
	for k: int in 30:
		await tree.process_frame
	check(_finite(sandbox.camera.global_position), "カメラの位置が壊れない")
	# 今の設定に戻す（ほかのテストのために、モードは static なので戻しておく）
	sandbox._cam_mode = sandbox.CAM_KEYS
	sandbox._apply_cam_mode()
	check(not sandbox.input.tank_controls, "今の設定では画面の向きの操作")
	sandbox.queue_free()


## 機体 v の見た目の、体の部品（top_level でない GeometryInstance3D）の描画レイヤーを集める
func _body_layers(n: Node, out: Array[int], keep: Node = null) -> void:
	if n is GeometryInstance3D:
		out.append((n as GeometryInstance3D).layers)
	for c: Node in n.get_children():
		if c == keep or (c is Node3D and (c as Node3D).top_level):
			continue
		_body_layers(c, out, keep)


func test_sandbox_first_person() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var sandbox: Node3D = (load("res://view/arena3d/sandbox_3d.tscn") as PackedScene).instantiate()
	tree.root.add_child(sandbox)
	await _wait_physics(10)
	sandbox._cam_mode = sandbox.CAM_FIRST
	sandbox._apply_cam_mode()
	check(sandbox.input.tank_controls, "主観では機体から見た操作になる")
	for k: int in 60:
		await tree.process_frame
	var cam: Camera3D = sandbox.camera
	var view: Node3D = sandbox.robot_views[0]
	var f: Vector3 = view.global_transform.basis.x
	var flat := Vector3(f.x, 0, f.z).normalized()
	var look: Vector3 = -cam.global_transform.basis.z
	check(cam.global_position.distance_to(view.global_position) < 2.0, "主観ではカメラが機体の目の位置にある（%.2f）" % cam.global_position.distance_to(view.global_position))
	check(look.dot(flat) > 0.9, "主観ではカメラが機体の前を向く（%.2f）" % look.dot(flat))
	check(cam.global_position.y > view.global_position.y, "目は機体の中心より上")
	check(absf(cam.fov - sandbox.FPV_FOV) < 1.0, "主観の視野角になる（%.1f）" % cam.fov)
	# 自分の機体の体は映さず、相手は映す
	check_eq(cam.cull_mask & sandbox.FPV_HIDDEN_LAYER, 0, "カメラは隠すレイヤーを映さない")
	var own: Array[int] = []
	_body_layers(view, own)
	check(not own.is_empty() and own.all(func(l: int) -> bool: return l == sandbox.FPV_HIDDEN_LAYER), "自分の機体の体は隠すレイヤーにある")
	var other: Array[int] = []
	_body_layers(sandbox.robot_views[1], other)
	check(not other.is_empty() and other.all(func(l: int) -> bool: return l == sandbox.DEFAULT_LAYER), "相手の機体は映る")
	# ひっくり返ったら後ろ・上へ引いて機体を映し、起き上がったら目線に戻る
	var upright: Transform3D = view.global_transform
	view.global_transform = Transform3D(Basis(Vector3.RIGHT, PI) * upright.basis, upright.origin)
	for k: int in 5:
		sandbox._update_camera(1.0)
	var to_view: Vector3 = view.global_position - cam.global_position
	check(to_view.length() > 3.0 and cam.global_position.y > view.global_position.y + 1.0, "ひっくり返ったら後ろ・上へ引く（%.2f）" % to_view.length())
	check((-cam.global_transform.basis.z).dot(to_view.normalized()) > 0.9, "引いたカメラは機体を向く")
	var pulled: Array[int] = []
	_body_layers(view, pulled)
	check(pulled.all(func(l: int) -> bool: return l == sandbox.DEFAULT_LAYER), "引いている間は自分の機体の体を映す")
	view.global_transform = upright
	for k: int in 5:
		sandbox._update_camera(1.0)
	check(cam.global_position.distance_to(view.global_position) < 2.0, "起き上がったら目線に戻る")
	var again: Array[int] = []
	_body_layers(view, again)
	check(again.all(func(l: int) -> bool: return l == sandbox.FPV_HIDDEN_LAYER), "目線に戻ったら体をまた隠す")
	# 決着（落下を含む）でも引いて映す
	sandbox.world.over = true
	for k: int in 5:
		sandbox._update_camera(1.0)
	check(cam.global_position.distance_to(view.global_position) > 3.0, "決着したら引いて機体を映す")
	sandbox.world.over = false
	for k: int in 5:
		sandbox._update_camera(1.0)
	# EXモードの人型は背が高いので、目も高い
	var eye_y: float = cam.global_position.y - view.global_position.y
	sandbox._set_ex(0, true)
	for k: int in 30:
		await tree.process_frame
	if sandbox.mech_views[0] != null:
		check(cam.global_position.y - sandbox.robot_views[0].global_position.y > eye_y + 0.5, "EXモードでは目が高い")
		var mv: Node3D = sandbox.mech_views[0]
		var mech: Array[int] = []
		_body_layers(mv, mech, mv.weapon)
		check(not mech.is_empty() and mech.all(func(l: int) -> bool: return l == sandbox.FPV_HIDDEN_LAYER), "EXモードの人型の体も隠す")
		if mv.weapon != null:
			var sword: Array[int] = []
			_body_layers(mv.weapon, sword)
			check(not sword.is_empty() and sword.all(func(l: int) -> bool: return l == sandbox.DEFAULT_LAYER), "EXモードの剣は主観でも映る")
		# 背中の羽根は、背中に付いている間は隠し、飛び立ったら映す
		if mv.bits != null and not mv.bits.bits.is_empty():
			var docked: Array[int] = []
			_body_layers(mv.bits.bits[0].node, docked)
			check(not docked.is_empty() and docked.all(func(l: int) -> bool: return l == sandbox.FPV_HIDDEN_LAYER), "背中に付いている羽根は主観では隠す")
			if sandbox._launch_bits(0):
				for k: int in 2:
					await tree.process_frame
				var flying: Array[int] = []
				_body_layers(mv.bits.bits[0].node, flying)
				check(flying.all(func(l: int) -> bool: return l == sandbox.DEFAULT_LAYER), "飛び立った羽根は主観でも映る")
			mv.bits.dock_now()
	sandbox._set_ex(0, false)
	check(_finite(cam.global_position), "カメラの位置が壊れない")
	# ほかのモードに戻すと、体はまた映る（モードは static なので戻しておく）
	sandbox._cam_mode = sandbox.CAM_KEYS
	sandbox._apply_cam_mode()
	for k: int in 2:
		await tree.process_frame
	var back: Array[int] = []
	_body_layers(view, back)
	check(back.all(func(l: int) -> bool: return l == sandbox.DEFAULT_LAYER), "主観をやめると自分の機体がまた映る")
	sandbox.queue_free()


# ---- ギミック：加速板 ----

## 別の世界にステージを置く（前のテストの経路探索の網が残っている世界を避ける）
func _stage_world(stage_id: String, holders: Array) -> BattleWorld:
	var vp := SubViewport.new()
	vp.own_world_3d = true
	(Engine.get_main_loop() as SceneTree).root.add_child(vp)
	var w := BattleWorld.new()
	vp.add_child(w)
	w.setup(_data(), stage_id, 2)
	w.time_limit = 1000.0
	holders.append(vp)
	return w


## 跳ね板 (9, 9)（x 7.75〜10.25）へ、x=1 から +x に throttle で走らせ、跳んだ所・最高の高さ・着地した所を返す
func _jump_run(throttle: float, opponent: Vector3) -> Dictionary:
	var holders: Array = []
	var w := _stage_world("boost", holders)
	w.place_robot(0, Vector3(1, 0, 9), 0)
	w.place_robot(1, opponent, 90)
	var out: Dictionary = {"from": Vector3.INF, "peak": 0.0, "land": Vector3.INF, "jumps": 0, "tilt": 0.0, "opponent": Vector3.ZERO}
	var airborne: bool = false
	for k: int in 300:
		var jumped: bool = w.log.any(func(e: Dictionary) -> bool: return e["type"] == "boost_pad" and e["robot"] == 0)
		w.set_control(0, 0.0, 0.0 if jumped else throttle)
		await _wait_physics(1)
		var r = w.robots[0]
		if jumped and out["from"] == Vector3.INF:
			out["from"] = r.global_position
		if out["from"] != Vector3.INF:
			out["peak"] = maxf(out["peak"], r.global_position.y - r.rest_height())
			out["tilt"] = maxf(out["tilt"], r.tilt())
			airborne = airborne or r.ground_ratio == 0.0
			if airborne and out["land"] == Vector3.INF and r.ground_ratio > 0.0:
				out["land"] = r.global_position
	out["jumps"] = w.log.filter(func(e: Dictionary) -> bool: return e["type"] == "boost_pad" and e["robot"] == 0).size()
	out["opponent"] = w.robots[1].global_position
	out["fallen"] = w.has_fallen(0)
	for vp: Node in holders:
		vp.queue_free()
	return out


func test_jump_pad_jumps_in_entry_direction() -> void:
	var run: Dictionary = await _jump_run(1.0, Vector3(11, 0, -12))
	var cfg: Dictionary = _data().cfg["gimmicks"]["boost"]
	check_eq(run["jumps"], 1, "1回だけ跳ねる（着地した所で跳ね直さない）")
	check(absf(float(run["peak"]) - float(cfg["jump_height"])) < 0.3, "最高の高さは jump_height ほど（%.2f）" % run["peak"])
	check(run["land"] != Vector3.INF, "着地する")
	if run["land"] != Vector3.INF:
		var d: Vector3 = run["land"] - run["from"]
		var far: float = float(cfg["jump_distance"])
		check(d.x > far * 0.5 and d.x < far * 1.25, "入った向き（+x）へ jump_distance ほど先に着く（%.1f m）" % d.x)
		check(absf(d.z) < 0.5, "横へはそれない（%.2f m）" % d.z)


func test_jump_pad_goes_farther_when_faster() -> void:
	var slow: Dictionary = await _jump_run(0.5, Vector3(11, 0, -12))
	var fast: Dictionary = await _jump_run(1.0, Vector3(11, 0, -12))
	var ds: float = (slow["land"] as Vector3).x - (slow["from"] as Vector3).x
	var df: float = (fast["land"] as Vector3).x - (fast["from"] as Vector3).x
	check(df > ds + 1.0, "速く入るほど遠くへ跳ぶ（ゆっくり %.1f m / 速く %.1f m）" % [ds, df])
	check(ds >= float(_data().cfg["gimmicks"]["boost"]["min_distance"]) - 0.3, "ゆっくりでも機体1台分は跳ぶ（%.1f m）" % ds)
	check(absf(float(slow["peak"]) - float(fast["peak"])) < 0.2, "高さは入る速さによらない（%.2f / %.2f）" % [slow["peak"], fast["peak"]])


func test_jump_pad_hops_over_an_opponent() -> void:
	# 跳ね板のすぐ先に、横を向けて止まっている相手（x 10.25〜12.15 にまたがる）
	var run: Dictionary = await _jump_run(1.0, Vector3(11.2, 0, 9))
	check(run["land"] != Vector3.INF, "着地する")
	if run["land"] != Vector3.INF:
		check((run["land"] as Vector3).x > (run["opponent"] as Vector3).x + 1.0,
			"相手の向こうに着く（着地 x %.1f / 相手 x %.1f）" % [(run["land"] as Vector3).x, (run["opponent"] as Vector3).x])
	check(not run["fallen"], "落ちない")


func test_jump_velocity_follows_diagonal_entry() -> void:
	var holders: Array = []
	var w := _stage_world("boost", holders)
	var r = w.robots[0]
	r.linear_velocity = Vector3(4, 0, -4)
	var v: Vector3 = w.jump_velocity(r)
	var flat := Vector2(v.x, v.z).normalized()
	check(flat.distance_to(Vector2(1, -1).normalized()) < 0.01, "斜めに入れば斜めに跳ぶ（%s）" % str(flat))
	check(v.y > 0.0, "上へ跳ぶ")
	for vp: Node in holders:
		vp.queue_free()


func test_broken_boost_pads_are_rejected() -> void:
	var d := _data()
	var stage: Dictionary = d.get_stage("boost").duplicate(true)
	stage["boost_pads"][0]["size"] = [3, -1]
	var t := Data3D.new()
	check(not t.load_from_values(d.cfg, {"stages": [stage]}), "大きさの壊れた跳ね板は読み込みで止まる")


func test_boost_stage_cpu_matches_finish_sanely() -> void:
	var runner := Battle3DRunner.new()
	runner.matches = 12
	runner.parallel = 12
	runner.stage_id = "boost"
	var t0: int = Time.get_ticks_msec()
	var results: Array[Dictionary] = await runner.run(Engine.get_main_loop() as SceneTree)
	var s: Dictionary = Battle3DRunner.summarize(results)
	check_eq(s["unfinished"], 0, "すべて決着する")
	check_eq(s["broken"], 0, "数値が壊れない")
	for r: Dictionary in results:
		for i: int in 2:
			check(int(r["stuck"][i]) < 10, "試合 %d 機体 %d が詰まり続けない（抜け出し %d 回）" % [r["index"], i, r["stuck"][i]])
	for line: String in Battle3DRunner.report_lines(s, float(Time.get_ticks_msec() - t0) / 1000.0):
		print("    " + line)


# ---- ギミック：サドンデス ----

func test_sudden_death_collapses_on_schedule() -> void:
	var holders: Array = []
	var w := _stage_world("terrace", holders)
	w.time_limit = 30.0  # 残り25秒から崩れる：5秒に1回目、13秒に2回目（20×20で止まる）
	var cfg: Dictionary = w.data.cfg["gimmicks"]["sudden_death"]
	var first: Dictionary = w.sudden_death.schedule(1)
	check_eq(first, {"t": 5.0, "half": 12.5}, "1回目は5秒に、範囲12.5まで")
	check_eq(w.sudden_death.schedule(2)["half"], 10.0, "2回目は範囲10まで")
	check(w.sudden_death.schedule(3).is_empty(), "範囲が min_half より狭くなるなら崩さない")
	w.place_robot(0, Vector3(-13.5, 0, 0), 90)  # 外周の帯で止まっている
	w.place_robot(1, Vector3(0, 2, 0), 0)
	await _wait_physics(int((5.0 - float(cfg["warn_sec"])) * 60.0) + 5)
	check(w.log.any(func(e: Dictionary) -> bool: return e["type"] == "collapse_warn"), "崩れる前に予告がある")
	check_eq(w.sudden_death.collapses, 0, "予告の間はまだ崩れない")
	await _wait_physics(int(float(cfg["warn_sec"]) * 60.0) + 60)
	check_eq(w.sudden_death.collapses, 1, "決まった時刻に崩れる")
	check(w.has_fallen(0) or w.robots[0].global_position.y < 0.0, "帯にいた機体は落ちる（高さ %.2f）" % w.robots[0].global_position.y)
	var floor_box: Dictionary = w.sudden_death.boxes[0]
	check_eq((floor_box["size"] as Vector3).x, 25.0, "真ん中の床の箱は範囲の分だけ縮む")
	var map: RID = w.get_world_3d().navigation_map
	var near: Vector3 = NavigationServer3D.map_get_closest_point(map, Vector3(-14, 0, 0))
	check(near.x > -12.5, "経路探索の網も崩れた所からなくなる（一番近い点 %s）" % str(near))
	check(w.nearest_drop(Vector3(-11, 0, 0))["dist"] <= 1.5 + 0.01, "崩れた縁も「落ちる縁」に数える")
	for vp: Node in holders:
		vp.queue_free()


func test_cpu_leaves_the_collapsing_band() -> void:
	var holders: Array = []
	var w := _stage_world("terrace", holders)
	w.time_limit = 30.0
	w.place_robot(0, Vector3(-13.5, 0, 0), 90)
	w.place_robot(1, Vector3(13.5, 0, 0), 270)  # 相手は帯で止まったまま
	w.set_brain(0, FixedBrain.new("circle"))
	await _wait_physics(60 * 7)
	check(not w.has_fallen(0), "CPUは予告を見て内側へ逃げる")
	check(w.over and w.result.get("winner") == 0, "帯に残った相手だけが落ちる（結果 %s）" % str(w.result))
	var obs: Dictionary = BattleWorld.Observation3D.build(w, 0)
	check(obs.get("collapse") is Dictionary and float(obs["collapse"]["safe_half"]) == 12.5, "戦況に崩れた範囲が入る")
	for vp: Node in holders:
		vp.queue_free()


func test_restart_restores_the_floor() -> void:
	var holders: Array = []
	var w := _stage_world("terrace", holders)
	w.time_limit = 30.0
	await _wait_physics(60 * 6)
	check_eq(w.sudden_death.collapses, 1, "崩れる")
	w.restart()
	check_eq(w.sudden_death.collapses, 0, "やり直すと崩れた回数が戻る")
	check_eq((w.sudden_death.boxes[0]["size"] as Vector3).x, 30.0, "床の箱が元の大きさに戻る")
	await _wait_physics(30)
	check(w.robots[0].ground_ratio == 1.0 and not w.has_fallen(0), "出る位置の床がある")
	for vp: Node in holders:
		vp.queue_free()


func test_no_sudden_death_on_short_limit_or_other_stages() -> void:
	var holders: Array = []
	var w := _stage_world("terrace", holders)
	w.time_limit = 2.0
	check(w.sudden_death.schedule(1).is_empty(), "制限時間が短いと崩さない")
	var b := _stage_world("bowl", holders)
	check(not b.sudden_death.enabled, "すり鉢にはサドンデスがない")
	check(BattleWorld.Observation3D.build(b, 0)["collapse"] == null, "サドンデスのないステージの戦況は collapse が null")
	for vp: Node in holders:
		vp.queue_free()
