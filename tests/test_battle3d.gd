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
const Hook3D := preload("res://battle3d/hook_3d.gd")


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
	var flat_wedge: Dictionary = cfg.duplicate(true)
	flat_wedge["frames"]["shapes"]["frame_wedge"]["wedge"] = 1.0
	cases.append(["くさびが前の面をなくすほど深い", flat_wedge, stage])
	var no_ref: Dictionary = cfg.duplicate(true)
	no_ref["frames"]["reference"] = "frame_nope"
	cases.append(["基準のフレームが shapes にない", no_ref, stage])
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


func test_robot_view_uses_part_models() -> void:
	# リフター・ロケット・ブースター・フックの発射機はチームのモデルで描き、ジェットパックは付けているときだけ見せる
	var tree := Engine.get_main_loop() as SceneTree
	var sandbox: Node3D = (load("res://view/arena3d/sandbox_3d.tscn") as PackedScene).instantiate()
	tree.root.add_child(sandbox)
	for id: String in ["frame_spider", "frame_light", "frame_tank"]:
		sandbox.settings.frame[0] = id
		sandbox._swap_frame(0)
		sandbox._loadout[0] = 2  # リフター＋ロケット
		sandbox._booster[0] = true
		sandbox._apply_loadout(0)
		await tree.process_frame
		var v = sandbox.robot_views[0]
		var holders: int = 0
		for c: Node in v._weapon_marks.get_children():
			if not (c is MeshInstance3D) and not c.is_queued_for_deletion():
				holders += 1
		check_eq(holders, 2, "%s：リフターとロケットはモデルで付ける" % id)
		check(v.boost_exits.size() == 2 and v._boost_flames.size() == 2, "%s：ブースターの噴射口が2つ" % id)
		var size: Vector3 = sandbox.world.robots[0].size
		check(v.boost_exits.all(func(e: Vector3) -> bool: return e.x < 0.0), "%s：ブースターは後ろ寄りで後ろへ噴く" % id)
		check(v.jet_exits.size() == 2 and v.jet_exits.all(func(e: Vector3) -> bool: return absf(e.z) > size.z * 0.5),
			"%s：ジェットパックの噴射口は胴の左右の外" % id)
		check(v._hook_launcher != null and v._hook_launcher.get_child_count() == 1, "%s：フックの発射機がある" % id)
		var pods: Array = v._jetpack.get_children().filter(func(c: Node) -> bool: return c.find_child("tank", true, false) != null)
		check_eq(pods.size(), 2, "%s：ジェットパックは左右ともモデルで描く" % id)
		if id == "frame_spider":
			var core: Node = v.find_child("body", true, false)
			check(core != null and core.find_child("head", true, false) != null, "多脚の胴体はモデルの body（頭も子に入る）")
	var v0 = sandbox.robot_views[0]
	check(v0._jetpack.visible, "ジェットパックを付けていれば見える")
	sandbox.settings.jetpack[0] = false
	sandbox.settings.hook[0] = false
	sandbox.settings_panel.changed.emit()
	await tree.process_frame
	check(not v0._jetpack.visible, "外すとジェットパックは隠れる")
	check(v0._hook_launcher == null, "フックを外すと発射機もなくなる")
	sandbox.queue_free()


func test_thruster_fx_spools_up_and_down() -> void:
	# 噴射の見た目：噴かすと炎が伸びきって火花と煙を出し、床が近ければ砂ぼこりも出す。止めると縮んで消える
	var tree := Engine.get_main_loop() as SceneTree
	var th: Node3D = load("res://view/arena3d/thruster_fx.gd").new()
	tree.root.add_child(th)
	th.setup(0.12, 1.0, true, true)
	var dt: float = 1.0 / 60.0
	for k: int in 12:
		th.update(true, Vector3(0, 1, 0), Vector3.DOWN, dt, Vector3.ZERO)
	check_eq(th.throttle, 1.0, "噴かし続けると炎は伸びきる")
	check(th._outer.visible and th._sparks.emitting, "炎が見え、火花を出す")
	check(th.dusting and th._dust.emitting and not th._smoke.emitting, "床が近いと煙の代わりに砂ぼこりを出す")
	th.update(true, Vector3(0, 9, 0), Vector3.DOWN, dt)
	check(not th.dusting and th._smoke.emitting, "床が遠ければ砂ぼこりは出さず、煙を出す")
	th.update(false, Vector3(0, 1, 0), Vector3.DOWN, dt * 4.0)
	check(th.throttle > 0.0 and th.throttle < 1.0 and th._outer.visible, "止めた直後は縮みながら見えている")
	for k: int in 20:
		th.update(false, Vector3(0, 1, 0), Vector3.DOWN, dt)
	check(th.throttle == 0.0 and not th._outer.visible and not th._sparks.emitting, "止めてしばらくすると消える")
	th.queue_free()


func test_impact_fx_cleans_up_after_itself() -> void:
	# 火花・砂ぼこり・爆発・撃った煙は一度だけ出して、消えたら片付ける。爆発は強く光る
	var tree := Engine.get_main_loop() as SceneTree
	var fx: Node3D = load("res://view/arena3d/impact_fx.gd").new()
	tree.root.add_child(fx)
	fx.sparks(Vector3(0, 1, 0), Vector3.UP, 1.0)
	fx.dust(Vector3.ZERO, 0.8)
	fx.explosion(Vector3(2, 1, 0))
	fx.puff(Vector3(0, 1, 0), Vector3.RIGHT)
	check_eq(fx.count(), 4, "出した演出の数")
	var light: OmniLight3D = (fx._bursts[2] as Dictionary)["light"]
	var first: float = light.light_energy
	check(first > 5.0, "爆発は強く光る")
	fx._process(0.05)
	check(fx.count() == 4 and light.light_energy < first, "光はすぐに弱まる")
	fx._process(3.0)
	check_eq(fx.count(), 0, "時間がたつと全部片付く")
	await tree.process_frame
	await tree.process_frame
	check_eq(fx.get_child_count(), 0, "片付けた演出のノードも消す")
	fx.queue_free()


func test_weapon_fx_reacts_to_battle_log() -> void:
	# 試合の記録の体当たり・ハンマーの当たり・爆発で火花や爆発を出す。ブースターとジェットパックは噴射の見た目で噴く
	var tree := Engine.get_main_loop() as SceneTree
	var sandbox: Node3D = (load("res://view/arena3d/sandbox_3d.tscn") as PackedScene).instantiate()
	tree.root.add_child(sandbox)
	var fx: Node3D = null
	for c: Node in sandbox.get_children():
		if c.get_script() == load("res://view/arena3d/weapon3d_fx_view.gd"):
			fx = c
	check(fx != null, "武器の見た目がある")
	var world = sandbox.world
	world.log.append({"type": "ram", "t": world.time, "pos": Vector3(0, 1, 0), "speed": 6.0, "power": 0.8, "damage": [0.0, 0.0]})
	world.log.append({"type": "strike", "t": world.time, "robot": 0, "target": 1, "weapon": "", "hit": true, "damage": 0.0,
		"pos": Vector3(1, 1, 0)})
	world.log.append({"type": "explode", "t": world.time, "robot": 0, "id": 0, "pos": Vector3(2, 1, 0), "direct": false,
		"damage": 0.0})
	await tree.process_frame
	check(fx._impact.count() >= 4, "体当たり・ハンマー（火花と砂ぼこり）・爆発を出す")
	# 噴射：画面の毎フレームの書き込みを止めて、ブースターとジェットパックを噴かす
	sandbox._booster[0] = true
	sandbox._apply_loadout(0)
	world.place_robot(0, Vector3(-3, 0, -12), 0)
	for k: int in 30:
		await tree.physics_frame
	sandbox.set_process(false)
	var v = sandbox.robot_views[0]
	v.boosting = true
	v.jetting = true
	for k: int in 12:
		await tree.physics_frame
		await tree.process_frame
	var thr = load("res://view/arena3d/thruster_fx.gd")
	check(v._boost_flames.size() == 2 and v._boost_flames.all(func(n: Node) -> bool: return n.get_script() == thr),
		"ブースターの噴射口2つに噴射の見た目")
	check(v._boost_flames[0].throttle == 1.0 and v._jet_flames[0].throttle == 1.0, "噴かすと炎が伸びきる")
	check(v._jet_flames.all(func(n: Node) -> bool: return n.dusting), "床の上でジェットパックを噴かすと砂ぼこり")
	v.boosting = false
	v.jetting = false
	for k: int in 30:
		await tree.process_frame
	check(v._boost_flames[0].throttle == 0.0 and v._jet_flames[0].throttle == 0.0, "止めると消える")
	sandbox.queue_free()


func test_ant_legs_walk_with_tripod_gait() -> void:
	# 蟻型の脚：歩くと脚が踏み出し、浮いている脚はいつも3本まで（三脚歩行）。脚先は地面の近くにある
	var tree := Engine.get_main_loop() as SceneTree
	var sandbox: Node3D = (load("res://view/arena3d/sandbox_3d.tscn") as PackedScene).instantiate()
	tree.root.add_child(sandbox)
	# ふつうに歩くときの脚を見るので、武器とブースターは外す（ブーストの速さでは脚が置き直しになる）
	for i: int in 2:
		sandbox._booster[i] = false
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
	sandbox.queue_free()


func test_wasd_follows_the_screen() -> void:
	# WASD は画面の向き：前を向いた機体で、W は真っすぐ進み、A は左へ曲がる。真後ろ（S）はバックする（下のテスト）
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


func test_back_key_reverses_without_turning() -> void:
	# 行きたい向きが後ろ寄りなら、振り向かずにバックする（画面の右は +z）
	var fwd := Vector3(1, 0, 0)
	var view := Vector3(1, 0, 0)
	var s: Vector2 = ManualInput.control_for(fwd, view, -1.0, 0.0)
	check(absf(s.x) < 0.01 and s.y < -0.99, "S は向きを変えずに真っすぐバック（%s）" % s)
	var sa: Vector2 = ManualInput.control_for(fwd, view, -1.0, -1.0)
	check(sa.y < -0.3 and sa.x < -0.5, "S+A はお尻を左手前へ向けながらバック（%s）" % sa)
	var sd: Vector2 = ManualInput.control_for(fwd, view, -1.0, 1.0)
	check(sd.y < -0.3 and sd.x > 0.5, "S+D はお尻を右手前へ向けながらバック（%s）" % sd)
	# 画面の手前を向いた機体で W（奥へ）を押すと、振り向かずに奥へバックする
	var w_facing_camera: Vector2 = ManualInput.control_for(Vector3(-1, 0, 0), view, 1.0, 0.0)
	check(absf(w_facing_camera.x) < 0.01 and w_facing_camera.y < -0.99, "手前を向いた機体の W もバック（%s）" % w_facing_camera)
	var a: Vector2 = ManualInput.control_for(fwd, view, 0.0, -1.0)
	check(a.y == 0.0 and a.x > 0.9, "真横（A）はこれまでどおりその場で回る（%s）" % a)


func test_reversing_keeps_heading_and_moves_back() -> void:
	var w := _world()
	w.place_robot(0, Vector3(-11, 0, 10), 0)
	await _wait_physics(20)
	var start: Vector3 = w.robots[0].global_position
	var view := Vector3(1, 0, 0)  # 画面の奥が機体の前
	for k: int in 60:
		var c: Vector2 = ManualInput.control_for(w.robots[0].global_transform.basis.x, view, -1.0, 0.0)
		w.set_control(0, c.x, c.y)
		await _wait_physics(1)
	var h: Vector3 = _heading(w, 0)
	var moved: Vector3 = w.robots[0].global_position - start
	check(h.x > 0.98, "向きは変わらない（向き %s）" % str(h))
	check(moved.x < -1.0, "後ろ（-x）へ下がる（動いた %s）" % str(moved))
	w.queue_free()


## ジェットパックを frames 刻み噴かし続け、そのあいだの一番高い中心の高さを返す
func _jet_for(w: BattleWorld, frames: int) -> float:
	var top: float = -INF
	for k: int in frames:
		w.set_jet(0, true)
		await _wait_physics(1)
		top = maxf(top, w.robots[0].global_position.y)
		check(_finite(w.robots[0].global_position) and _finite(w.robots[0].linear_velocity), "数値が壊れない")
	return top


func test_jetpack_rises_and_stops_at_height_cap() -> void:
	var w := _world()
	w.place_robot(0, Vector3(-11, 0, 10), 0)
	await _wait_physics(30)
	var r = w.robots[0]
	var ground_y: float = r.global_position.y
	var cap: float = float(w.data.cfg["jetpack"]["max_height"])
	var top: float = await _jet_for(w, 360)  # 6 秒噴かし続ける
	var y: float = r.global_position.y
	check(y > ground_y + 2.0, "長押しで上る（%.2f → %.2f）" % [ground_y, y])
	check(top < cap + 0.3, "高さの上限を大きく超えない（一番高い %.2f、上限 %.1f）" % [top, cap])
	check(absf(y - cap) < 0.3 and absf(r.linear_velocity.y) < 0.3,
		"上限で浮いたまま止まる（高さ %.2f、縦の速さ %.2f）" % [y, r.linear_velocity.y])
	check(r.tilt() < 0.05, "浮いている間も水平を保つ（傾き %.3f）" % r.tilt())
	check(not w.log.any(func(e: Dictionary) -> bool: return e["type"] == "rescue"), "浮いている間は救出されない")
	# 離すと落ちて、床に戻る
	w.set_jet(0, false)
	await _wait_physics(180)
	check(r.ground_ratio == 1.0 and r.global_position.y < ground_y + 0.1,
		"離すと床に戻る（高さ %.2f、接地 %.2f）" % [r.global_position.y, r.ground_ratio])
	w.queue_free()


func test_jetpack_allows_some_air_control() -> void:
	var w := _world()
	w.place_robot(0, Vector3(-11, 0, 10), 0)
	await _wait_physics(30)
	await _jet_for(w, 90)  # 浮かせる
	var start: Vector3 = w.robots[0].global_position
	check(w.robots[0].ground_ratio == 0.0, "地面から離れている")
	for k: int in 60:
		w.set_jet(0, true)
		w.set_control(0, 0.0, 1.0)
		await _wait_physics(1)
	var moved: Vector3 = w.robots[0].global_position - start
	check(moved.x > 1.0, "浮いたまま前へ進める（動いた %s）" % str(moved))
	w.set_jet(0, false)
	w.queue_free()


func test_jetpack_stops_when_match_is_over() -> void:
	var w := _world(2)
	w.set_jet(0, true)
	check(w.robots[0].is_jetting(), "試合中は噴かせる")
	w._finish(-1, BattleWorld.REASON_TIME)
	check(not w.robots[0].is_jetting(), "試合が終わったら止まる")
	w.set_jet(0, true)
	check(not w.robots[0].is_jetting(), "終わったあとは噴かせない")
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


func test_hammer_swings_then_slams_and_damages() -> void:
	# 近づくと振り上げ、windup_sec 後に振り下ろして当てる
	var w := _world(2)
	w.set_weapons(0, ["weapon_hammer"])
	w.place_robot(0, Vector3(-7, 0, -12), 0)
	w.place_robot(1, Vector3(-1, 0, -12), 90)
	await _wait_physics(20)
	var swung: bool = false
	for k: int in 240:
		swung = swung or w.log.any(func(e: Dictionary) -> bool: return e["type"] == "swing")
		w.set_control(0, 0.0, 0.0 if swung else 1.0)
		await _wait_physics(1)
		if w.log.any(func(e: Dictionary) -> bool: return e["type"] == "strike"):
			break
	var swings: Array = w.log.filter(func(e: Dictionary) -> bool: return e["type"] == "swing")
	var strikes: Array = w.log.filter(func(e: Dictionary) -> bool: return e["type"] == "strike")
	check(swings.size() > 0, "近づくとハンマーを振り上げる")
	check(strikes.size() > 0, "振り上げたら振り下ろす")
	if swings.is_empty() or strikes.is_empty():
		w.queue_free()
		return
	var windup: float = float(w.data.cfg["weapons"]["hammer"]["windup_sec"])
	var gap: float = float(strikes[0]["t"]) - float(swings[0]["t"])
	check(absf(gap - windup) <= 2.0 / 60.0, "振り下ろすのは振り上げの windup_sec 後（%.3f 秒）" % gap)
	check(strikes[0]["hit"], "止まった相手には当たる")
	check(w.rules[1].hp < w.rules[1].max_hp, "当たった相手にダメージが入る（HP %.1f）" % w.rules[1].hp)
	w.queue_free()


func test_hammer_pins_the_target_down() -> void:
	# 当たった瞬間、相手の横の速さは pin の割合だけ消え、下へ slam_speed 以上の速さになる
	var w := _world(2)
	w.place_robot(0, Vector3(-7, 0, -12), 0)
	w.place_robot(1, Vector3(-4.6, 0, -12), 90)
	await _wait_physics(30)
	w.set_weapons(0, ["weapon_hammer"])  # 落ち着くまでの間に勝手に叩かないよう、あとで付ける
	var cfg: Dictionary = w.data.cfg["weapons"]["hammer"]
	var en = w.robots[1]
	en.linear_velocity = Vector3(0, 1.0, 4.0)  # 横へ逃げようとしている
	var s = w.weapons.slots[0][0]
	w.weapons._hammer_down(0, s)
	var strike: Dictionary = w.log.filter(func(e: Dictionary) -> bool: return e["type"] == "strike")[-1]
	check(strike["hit"], "届く所の相手に当たる")
	check(en.linear_velocity.y <= -float(cfg["slam_speed"]) + 1e-4, "下へ叩きつける（%.2f）" % en.linear_velocity.y)
	check(absf(en.linear_velocity.z) <= 4.0 * (1.0 - float(cfg["pin"])) + 1e-3,
		"横へ逃げる速さを押さえつける（%.2f）" % en.linear_velocity.z)
	check(_finite(en.linear_velocity), "速さが壊れない")
	w.queue_free()


func test_hammer_misses_when_target_leaves() -> void:
	# 振り上げたあとに相手が離れたら空振り（ダメージなし）
	var w := _world(2)
	w.place_robot(0, Vector3(-7, 0, -12), 0)
	w.place_robot(1, Vector3(-4.6, 0, -12), 90)
	await _wait_physics(30)
	w.set_weapons(0, ["weapon_hammer"])  # 落ち着くまでの間に勝手に叩かないよう、あとで付ける
	var s = w.weapons.slots[0][0]
	check(w.weapons._hammer_reaches(0, s), "（前提）相手は届く所にいる")
	w.weapons._hammer_up(0, s)
	w.place_robot(1, Vector3(8, 0, -12), 90)
	await _wait_physics(int(float(w.data.cfg["weapons"]["hammer"]["windup_sec"]) * 60.0) + 5)
	var strikes: Array = w.log.filter(func(e: Dictionary) -> bool: return e["type"] == "strike")
	check_eq(strikes.size(), 1, "振り下ろしは1回")
	if not strikes.is_empty():
		check(not strikes[0]["hit"], "離れた相手には空振り")
	check_eq(w.rules[1].hp, w.rules[1].max_hp, "空振りならダメージなし")
	check(w.weapons.slots[0][0].cd > 0.0, "空振りでも待ち時間に入る")
	w.queue_free()


# ---- フレーム ----

func test_frames_scale_from_the_reference() -> void:
	var d := _data()
	var ids: Array[String] = d.frame_ids()
	for id: String in ["frame_light", "frame_standard", "frame_heavy", "frame_wedge", "frame_tank"]:
		check(ids.has(id), "%s が3Dで使える" % id)
	var base: Dictionary = d.robot_cfg()
	var ref: Dictionary = d.robot_cfg_for(d.reference_frame())
	check(is_equal_approx(float(ref["mass"]), float(base["mass"])) and is_equal_approx(float(ref["max_speed"]),
		float(base["max_speed"])) and is_equal_approx(float(ref["max_hp"]), float(base["max_hp"])),
		"基準のフレームは今の機体の値のまま")
	var light: Dictionary = d.robot_cfg_for("frame_light")
	var std: Dictionary = d.robot_cfg_for("frame_standard")
	var heavy: Dictionary = d.robot_cfg_for("frame_heavy")
	var wedge: Dictionary = d.robot_cfg_for("frame_wedge")
	var tank: Dictionary = d.robot_cfg_for("frame_tank")
	check(float(light["max_speed"]) > float(std["max_speed"]) and float(light["turn_rate_deg"]) > float(std["turn_rate_deg"])
		and float(light["mass"]) < float(std["mass"]), "軽量は速く小回りが利き、軽い")
	check(float(heavy["max_hp"]) > float(std["max_hp"]) and float(heavy["mass"]) > float(std["mass"])
		and float(heavy["max_speed"]) < float(std["max_speed"]), "重装甲はHPが高く重く、遅い")
	check(float(tank["mass"]) > float(heavy["mass"]) and float(tank["max_speed"]) < float(heavy["max_speed"])
		and float(tank["com_height_ratio"]) < float(std["com_height_ratio"]), "戦車は一番重く遅く、重心が低い")
	check(float(wedge["wedge"]) > 0.0 and float(std["wedge"]) == 0.0, "くさび型だけ前が斜面")
	var jl: Dictionary = d.jet_cfg_for("frame_light")
	var js: Dictionary = d.jet_cfg_for("frame_standard")
	var jh: Dictionary = d.jet_cfg_for("frame_heavy")
	check(float(jl["climb_speed"]) > float(js["climb_speed"]) and float(jh["climb_speed"]) < float(js["climb_speed"]),
		"ジェットは軽量が速く、重装甲は鈍く上る")
	check_eq(d.robot_cfg_for("frame_nope")["frame"], d.reference_frame(), "知らないフレームは基準のフレーム")


func test_every_frame_settles_and_drives() -> void:
	for id: String in _data().frame_ids():
		var w := _world(2)
		check(w.set_frame(0, id), "%s に替えられる" % id)
		var r = w.robots[0]
		var cfg: Dictionary = w.data.robot_cfg_for(id)
		check(is_equal_approx(r.mass, float(cfg["mass"])) and is_equal_approx(w.rules[0].max_hp, float(cfg["max_hp"]))
			and w.rules[0].hp == w.rules[0].max_hp, "%s：重さとHPが入る" % id)
		# 南の平らな床（x -9 から 15）。相手は北に離して置く
		w.place_robot(0, Vector3(-3, 0, -12), 0)
		w.place_robot(1, Vector3(-6, 0, 12), 90)
		await _wait_physics(90)
		check(r.ground_ratio == 1.0 and r.tilt() < 0.05 and absf(r.global_position.y - r.rest_height()) < 0.15,
			"%s：床に落ち着く（高さ %.2f、目安 %.2f）" % [id, r.global_position.y, r.rest_height()])
		var x0: float = r.global_position.x
		await _drive_until(w, 90, 0.0, 1.0, func() -> bool: return false)
		check(r.global_position.x - x0 > 3.0 and _finite(r.global_position), "%s：前へ走る（%.2f m）" % [id, r.global_position.x - x0])
		w.queue_free()
	var w2 := _world(2)
	check(not w2.set_frame(0, "frame_nope"), "知らないフレームには替えない")
	w2.queue_free()


func test_tank_outpushes_light() -> void:
	# 向かい合って押し合うと、重い戦車が軽量を押し返す
	var w := _world(2)
	w.set_frame(0, "frame_tank")
	w.set_frame(1, "frame_light")
	var gap: float = (w.robots[0].size.x + w.robots[1].size.x) * 0.5 + 0.15
	w.place_robot(0, Vector3(-4, 0, -12), 0)
	w.place_robot(1, Vector3(-4 + gap, 0, -12), 180)
	await _wait_physics(30)
	var x0: float = w.robots[0].global_position.x
	for k: int in 150:
		w.set_control(0, 0.0, 1.0)
		w.set_control(1, 0.0, 1.0)
		await _wait_physics(1)
	var moved: float = w.robots[0].global_position.x - x0
	check(moved > 0.5, "戦車が軽量を押し返す（戦車が進んだ %.2f m）" % moved)
	w.queue_free()


## frame の機体が助走して、止まっている標準フレームに体当たりする。相手が浮いた一番高い所（地面に置いたときから）を返す
func _ram_lift(frame: String) -> float:
	var w := _world(2)
	w.set_frame(0, frame)
	w.set_frame(1, "frame_standard")
	w.place_robot(0, Vector3(-3, 0, -12), 0)
	w.place_robot(1, Vector3(12.5, 0, -12), 90)
	await _wait_physics(20)
	var rest: float = w.robots[1].global_position.y
	await _drive_until(w, 360, 0.0, 1.0, func() -> bool:
		return w.log.any(func(e: Dictionary) -> bool: return e["type"] == "ram"))
	var top: float = rest
	for k: int in 60:
		w.set_control(0, 0.0, 0.0)
		await _wait_physics(1)
		top = maxf(top, w.robots[1].global_position.y)
	w.queue_free()
	return top - rest


func test_wedge_scoops_targets_in_front() -> void:
	var w := _world(2)
	w.set_frame(0, "frame_wedge")
	w.place_robot(0, Vector3(2, 0, -12), 0)
	w.place_robot(1, Vector3(6, 0, -12), 90)
	await _wait_physics(5)
	check(w._scoop(0, 1) > 1.0, "くさび型は正面の相手をすくい上げる")
	check_eq(w._scoop(1, 0), 1.0, "ほかのフレームはすくい上げない")
	w.place_robot(1, Vector3(-3, 0, -12), 90)
	await _wait_physics(2)
	check_eq(w._scoop(0, 1), 1.0, "後ろの相手はすくい上げない")
	w.queue_free()
	var by_wedge: float = await _ram_lift("frame_wedge")
	var by_std: float = await _ram_lift("frame_standard")
	check(by_wedge > by_std, "くさび型の体当たりは相手を高く浮かせる（くさび %.2f m / 標準 %.2f m）" % [by_wedge, by_std])


## チェーンフックを撃ち、フックがしまわれるか frames 刻みたつまで待つ
func _wait_hook_done(w: BattleWorld, i: int, frames: int) -> void:
	for k: int in frames:
		await _wait_physics(1)
		if w.hooks.hooks[i].state == Hook3D.IDLE:
			return


func test_hook_pulls_target_in_front() -> void:
	# 武器とは別に付く。正面の相手に当たったら、少しダメージを与えて自分の前まで引き寄せる
	var w := _world(2)
	w.place_robot(0, Vector3(-8, 0, -12), 0)
	w.place_robot(1, Vector3(4, 0, -12), 90)
	await _wait_physics(30)
	w.set_weapons(0, ["weapon_hammer", "weapon_rocket"])
	w.set_hook(0, true)
	check(w.weapons.slots[0].size() == 2 and w.hooks.is_equipped(0), "ハンマーとロケットとフックを同時に付けられる")
	w.weapons.slots[0][0].cd = 99.0  # 引き寄せたあとに武器が当たらないよう止めておく
	w.weapons.slots[0][1].cd = 99.0
	var cfg: Dictionary = w.data.cfg["hook"]
	check(w.fire_hook(0), "撃てる")
	check(not w.fire_hook(0), "出ている間と待ち時間の間は撃てない")
	await _wait_hook_done(w, 0, 180)
	var hits: Array = w.log.filter(func(e: Dictionary) -> bool: return e["type"] == "hook")
	check(hits.size() == 1 and hits[0]["hit"], "正面の相手に当たる")
	check(w.rules[1].hp < w.rules[1].max_hp and w.rules[1].max_hp - w.rules[1].hp <= float(cfg["damage"]) + 1e-3,
		"少しだけダメージが入る（HP %.1f）" % w.rules[1].hp)
	var me = w.robots[0]
	var local: Vector3 = me.global_transform.affine_inverse() * w.robots[1].global_position
	var want: float = me.size.x + float(cfg["gap"])
	check(local.x > 0.0 and absf(local.x - want) < 1.0 and absf(local.z) < 1.0,
		"自分の前まで引き寄せる（前 %.2f、横 %.2f、目安 %.2f）" % [local.x, local.z, want])
	check(not w.robots[1].pulled and _finite(w.robots[1].linear_velocity), "引き終わったら離す")
	var cd: float = w.hooks.hooks[0].cd
	check(cd > 0.0 and cd < float(cfg["cooldown_sec"]), "待ち時間は %.0f 秒から数える（残り %.1f）" % [float(cfg["cooldown_sec"]), cd])
	check(not w.fire_hook(0), "待ち時間の間は撃てない")
	w.hooks.hooks[0].cd = 0.0
	check(w.fire_hook(0), "待ち時間が終われば、また撃てる")
	w.queue_free()


func test_hook_misses_and_returns() -> void:
	# 誰もいない向きに撃つと、射程か壁まで飛んで戻る。ダメージなし
	var w := _world(2)
	w.place_robot(0, Vector3(-2, 0, -12), 180)
	w.place_robot(1, Vector3(6, 0, -12), 90)
	await _wait_physics(30)
	w.set_hook(0, true)
	check(w.fire_hook(0), "撃てる")
	await _wait_hook_done(w, 0, 180)
	var hooks: Array = w.log.filter(func(e: Dictionary) -> bool: return e["type"] == "hook")
	check(hooks.size() == 1 and not hooks[0]["hit"], "外れる")
	check_eq(w.hooks.hooks[0].state, Hook3D.IDLE, "外れたら戻ってしまわれる")
	check_eq(w.rules[1].hp, w.rules[1].max_hp, "外れたらダメージなし")
	check(w.hooks.hooks[0].cd > 0.0, "外れても待ち時間に入る")
	w.queue_free()


func test_hook_needs_the_part_and_a_running_match() -> void:
	var w := _world(2)
	check(not w.hooks.is_equipped(0) and not w.fire_hook(0), "付けていなければ撃てない")
	w.set_hook(0, true)
	w._finish(-1, BattleWorld.REASON_TIME)
	check(not w.fire_hook(0), "試合が終わったら撃てない")
	w.restart()
	check(w.fire_hook(0), "やり直せば撃てる")
	w.set_hook(0, false)
	check_eq(w.hooks.hooks[0].state, Hook3D.IDLE, "外すと出ていたフックもしまう")
	w.queue_free()


func test_only_ready_strike_weapons_are_attached() -> void:
	var w := _world(2)
	var skipped: PackedStringArray = w.set_weapons(0, ["weapon_hammer", "weapon_spike"])
	check_eq(Array(skipped), ["weapon_spike"], "叩く武器のうち、まだ動かないスパイクは付けない")
	check_eq(w.weapons.slots[0].size(), 1, "ハンマーだけ付く")
	w.queue_free()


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
	var skipped: PackedStringArray = w.set_weapons(0, ["weapon_lifter", "weapon_saw", "no_such_weapon"])
	check_eq(Array(skipped), ["weapon_saw", "no_such_weapon"], "3Dでまだ動かない武器と、ないIDは付けない")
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


func test_unsupported_skills_are_skipped() -> void:
	var w := _world(2)
	var skipped: PackedStringArray = w.set_skills(0, ["skill_booster", "skill_shield", "no_such_skill"])
	check_eq(Array(skipped), ["skill_shield", "no_such_skill"], "3Dでまだ動かないスキルと、ないIDは付けない")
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
	runner.matches = 24
	runner.parallel = 24
	runner.stage_id = "bowl"
	var t0: int = Time.get_ticks_msec()
	var results: Array[Dictionary] = await runner.run(Engine.get_main_loop() as SceneTree)
	var s: Dictionary = Battle3DRunner.summarize(results)
	check_eq(results.size(), 24, "24試合の結果がある")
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


# ---- 試走場の設定画面 ----

const SandboxSettings := preload("res://view/arena3d/sandbox_settings.gd")


func _new_settings() -> SandboxSettings:
	var first_loadout: Array[int] = [3, 1]
	var first_booster: Array[bool] = [true, true]
	return SandboxSettings.new(first_loadout, first_booster)


func test_sandbox_settings_bind_swaps_and_saves() -> void:
	var s := _new_settings()
	# 同じキーを別の操作に割り当てると、前のキーと入れ替える
	var swapped: String = s.bind("jet", KEY_W)
	check(swapped == "forward" and s.keys["jet"] == KEY_W and s.keys["forward"] == KEY_SPACE,
		"同じキーは入れ替える（%s：jet=%s forward=%s）" % [swapped, s.keys["jet"], s.keys["forward"]])
	check(s.bind("jet", KEY_ESCAPE) == "-" and s.keys["jet"] == KEY_W, "Esc は割り当てられない")
	check(s.manual_keys().size() == ManualInput.DEFAULT_KEYS.size() and not s.manual_keys().has("cam_left"),
		"手動運転に渡すのは手動運転のキーだけ")
	s.set_value("fov", 500.0)
	check(is_equal_approx(float(s.values["fov"]), float(SandboxSettings.RANGES["fov"][1])), "範囲の外は端に収める")
	s.invert_y = true
	s.cam_mode = 2
	s.chase = false
	s.loadout[0] = 5
	s.booster[1] = false
	s.jetpack[0] = false
	check(s.keys["hook"] == KEY_F and s.hook == [true, true], "チェーンフックは F、はじめは両方に付ける")
	s.hook[1] = false
	check(s.frame == ["frame_spider", "frame_spider"], "はじめのフレームは基準の多脚")
	s.frame[0] = "frame_tank"
	var path: String = "user://test_sandbox_settings.cfg"
	check(s.save_file(path) == OK, "保存できる")
	var t := _new_settings()
	check(t.load_file(path, 7, 3), "読める")
	check(t.keys["jet"] == KEY_W and t.keys["forward"] == KEY_SPACE and t.invert_y and t.cam_mode == 2 and not t.chase \
		and t.loadout[0] == 5 and not t.booster[1] and not t.jetpack[0] and t.jetpack[1] and t.hook == [true, false]
		and t.frame == ["frame_tank", "frame_spider"], "保存したとおりに戻る")
	check(not t.load_file("user://no_such_settings.cfg", 7, 3) and t.keys["jet"] == KEY_W, "ないファイルなら今の値のまま")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("[parts]\nloadout=[99, -4]\n[camera]\nmode=42\n")
	f.close()
	var u := _new_settings()
	u.load_file(path, 7, 3)
	check(u.loadout[0] == 6 and u.loadout[1] == 0 and u.cam_mode == 2, "範囲の外の番号は収める（%s, %d）" % [u.loadout, u.cam_mode])
	# 古い版の保存はキーの割り当てを読まない。やり直しは Enter のまま、設定を開くキーはもうない
	f = FileAccess.open(path, FileAccess.WRITE)
	f.store_string("[meta]
version=2
[keys]
restart=%d
settings=%d
forward=%d
" % [KEY_BACKSPACE, KEY_ENTER, KEY_I])
	f.close()
	var old := _new_settings()
	old.load_file(path, 7, 3)
	check(old.keys["restart"] == KEY_ENTER and old.keys["forward"] == KEY_W and not old.keys.has("settings"),
		"古い版のキーは読まない")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	u.reset_defaults()
	check(u.keys["jet"] == KEY_SPACE and u.loadout == [3, 1] and u.jetpack == [true, true] and float(u.values["fov"]) == 60.0,
		"初期設定に戻せる")


func test_sandbox_settings_panel_pauses_and_applies() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var sandbox: Node3D = (load("res://view/arena3d/sandbox_3d.tscn") as PackedScene).instantiate()
	tree.root.add_child(sandbox)
	await _wait_physics(10)
	check(sandbox.gear_button != null and sandbox.gear_button.get_parent() is CanvasLayer, "右上に歯車のボタンがある")
	check(sandbox.gear_button.focus_mode == Control.FOCUS_NONE, "歯車のボタンは Space や Enter で押されない")
	sandbox.open_settings()
	check(sandbox.settings_panel.is_open() and tree.paused, "開くと試合が止まる")
	check(sandbox.settings_panel.tabs.get_tab_count() == 4, "操作キー・感度・カメラ・機体のパーツのタブ")
	# キーの割り当て：画面から割り当てると手動運転に届く
	sandbox.settings_panel.bind_key("forward", KEY_I)
	check(sandbox.input.keys["forward"] == KEY_I, "割り当てたキーが手動運転に届く")
	# パーツ：赤の武器を「武器なし」にすると、すぐ付け替わる
	sandbox.settings.loadout[0] = sandbox.LOADOUTS.size() - 1
	sandbox.settings.booster[0] = false
	sandbox.settings_panel.changed.emit()
	check(sandbox._loadout[0] == sandbox.LOADOUTS.size() - 1 and sandbox.world.weapons.slots[0].is_empty(), "武器を外せる")
	check(sandbox.world.skills.slots[0].is_empty(), "ブースターを外せる")
	sandbox.settings.jetpack[0] = false
	sandbox.settings_panel.changed.emit()
	sandbox.world.set_jet(0, true)
	check(not sandbox.world.robots[0].has_jetpack and not sandbox.world.robots[0].is_jetting(), "ジェットパックを外すと噴かない")
	sandbox.settings.jetpack[0] = true
	sandbox.settings_panel.changed.emit()
	sandbox.world.set_jet(0, false)
	# フレーム：替えると体と見た目が替わる。多脚以外は蟻型の脚を出さない
	sandbox.settings.frame[0] = "frame_heavy"
	sandbox.settings_panel.changed.emit()
	var heavy: Dictionary = sandbox.world.data.robot_cfg_for("frame_heavy")
	check(sandbox.world.frames[0] == "frame_heavy" and is_equal_approx(sandbox.world.robots[0].mass, float(heavy["mass"]))
		and is_equal_approx(sandbox.world.rules[0].max_hp, float(heavy["max_hp"])), "フレームを替えると重さとHPが替わる")
	check(sandbox.robot_views[0].legs == null and sandbox.robot_view == sandbox.robot_views[0], "見た目も作り直す")
	sandbox.settings.frame[0] = "frame_spider"
	sandbox.settings_panel.changed.emit()
	check(sandbox.robot_views[0].legs != null, "多脚に戻すと脚が出る")
	# 感度・カメラ
	sandbox.settings.set_value("fov", 75.0)
	sandbox.settings.set_value("steer_gain", 4.0)
	sandbox.settings_panel.changed.emit()
	check(is_equal_approx(sandbox.camera.fov, 75.0) and is_equal_approx(sandbox.input.steer_gain, 4.0), "視野角とハンドルの効きが届く")
	sandbox.settings_panel.close()
	check(not tree.paused and not sandbox.settings_panel.is_open(), "閉じると試合が動く")
	# 割り当てたキーで実際に走る（W ではなく I）
	var ev := InputEventKey.new()
	ev.physical_keycode = KEY_I
	ev.keycode = KEY_I
	ev.pressed = true
	Input.parse_input_event(ev)
	await _wait_physics(5)
	check(sandbox.world.robots[0].throttle > 0.0 or absf(sandbox.world.robots[0].steer) > 0.0,
		"割り当てたキーで動く（アクセル %.2f）" % sandbox.world.robots[0].throttle)
	ev = ev.duplicate()
	ev.pressed = false
	Input.parse_input_event(ev)
	await _wait_physics(2)
	# Esc で設定画面を開き、もう一度 Esc で閉じる。Enter では開かない
	var opened: Array[bool] = []
	for step: Array in [[KEY_ESCAPE, true], [KEY_ESCAPE, false], [KEY_ESCAPE, true], [KEY_ESCAPE, false],
			[KEY_ENTER, true], [KEY_ENTER, false]]:
		var key_ev := InputEventKey.new()
		key_ev.physical_keycode = step[0]
		key_ev.keycode = step[0]
		key_ev.pressed = step[1]
		Input.parse_input_event(key_ev)
		await tree.process_frame
		await tree.process_frame
		if step[1]:
			opened.append(sandbox.settings_panel.is_open())
	check(opened == [true, false, false], "Esc で開き、もう一度 Esc で閉じる。Enter では開かない（%s）" % str(opened))
	check(sandbox.settings.keys["restart"] == KEY_ENTER, "やり直しは Enter")
	check(not tree.paused, "閉じたら試合が動く")
	sandbox.queue_free()
	await _wait_physics(1)
	check(not tree.paused, "試走場を消しても止まったままにならない")
