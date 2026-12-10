# 3Dのバトル1試合の世界（docs/design-3d.md「全体構成」「決着」）。ステージの当たり判定と機体を置き、操縦の入力を受け取り、
# 物理の刻みごとにルール（体当たりのダメージ、起き上がり、詰まりの押し離し、決着）を進める。画面は持たない（view/arena3d/ が読んで描く）。
extends Node3D

const Data3D := preload("res://battle3d/data3d.gd")
const StageBuilder := preload("res://battle3d/stage_builder.gd")
const RobotBody := preload("res://battle3d/robot_body.gd")
const RobotRules := preload("res://battle3d/robot_rules.gd")
const Driver3D := preload("res://battle3d/driver_3d.gd")
const Observation3D := preload("res://battle3d/observation_3d.gd")
const Weapons3D := preload("res://battle3d/weapons_3d.gd")
const Skills3D := preload("res://battle3d/skills_3d.gd")
const SuddenDeath3D := preload("res://battle3d/sudden_death_3d.gd")
const Drums3D := preload("res://battle3d/drums_3d.gd")
const Chassis3D := preload("res://battle3d/chassis3d.gd")
const Rng := preload("res://core/rng.gd")
const Build := preload("res://core/build.gd")
const GameData := preload("res://core/game_data.gd")

const REASON_FALL: String = "fall"
const REASON_DESTROYED: String = "destroyed"
const REASON_TIME: String = "time"
## 自爆装置で相手を道連れにした（両方壊れた）
const REASON_SELF_DESTRUCT: String = "self_destruct"
## 操縦士の答えが読めなかったときの一言（今のバトルと同じ）
const CONFUSED_SAY: String = "えっと…"

var data: Data3D
var stage: Dictionary = {}
var robots: Array[RobotBody] = []
var rules: Array[RobotRules] = []
## 機体ごとの胴体と足回りの ID（[胴体, 足回り]。空なら蟻型）
var chassis_ids: Array = []
## 機体ごとの本編のフレーム（set_build で決める。{"name", "hp", "speed_penalty"}。空なら試作機）
var frame_info: Array = []
var stage_bodies: Array[StaticBody3D] = []
## マップを区切る光の障壁の当たり判定（4枚。サドンデスで崩れない）
var barrier_bodies: Array[StaticBody3D] = []
var nav_region: NavigationRegion3D
## 機体ごとの操縦士（agent/agent_brain.gd の形。null なら手動か何もしない）、そのプロンプト、実行役
var brains: Array = []
var prompts: Array[String] = []
var drivers: Array[Driver3D] = []
## 武器と飛んでいる弾
var weapons: Weapons3D
## スキル
var skills: Skills3D
## ゲーム側の乱数（機関銃のばらつき・火傷にするか）。試合ごとの種から作る（set_seed）。物理そのもののばらつきは気にしない
var rng: Rng = Rng.new(1)
var _seed: int = 1
## 自爆の爆風でダメージを与えている間（壊された側の自爆装置に火をつけない。道連れなので）
var blasting: bool = false
## サドンデス（終盤に外周の床が崩れる）
var sudden_death: SuddenDeath3D
## 押せて爆発するドラム缶
var drums: Drums3D

## 試合の経過時間（秒）と制限時間
var time: float = 0.0
var time_limit: float = 0.0
var over: bool = false
## 決着：{"winner": 0 / 1 / -1（引き分け）, "reason": REASON_*, "t": 秒}
var result: Dictionary = {}
## 起きたことの記録（古い順）。画面は読んだところまでを覚えておき、増えた分だけ使う
## {"type": "ram", "t", "pos", "speed", "power", "damage": [0への, 1への]} / {"type": "self_right", "robot"} /
## {"type": "lift", "robot", "target", "damage", "pos"} / {"type": "shot", "robot", "weapon", "id"} /
## {"type": "explode", "robot", "id", "pos", "direct", "damage"} / {"type": "skill", "robot", "behavior", "name", "pos"
## （衝撃波・EMP は "range", "hit"、リペアは "heal"）} / {"type": "strike" / "bumper", "robot", "target", "damage", "pos"} /
## {"type": "bullet_hit", "robot", "pos", "damage"} / {"type": "burn", "robot", "by"} / {"type": "fuse", "robot"} /
## {"type": "self_destruct", "robot", "hit", "damage", "range", "pos"} /
## {"type": "boost_pad", "robot", "pad"（stages3d.json の boost_pads の番号）} /
## {"type": "collapse_warn", "half"（崩れたあとの範囲）, "at"（崩れる時刻）, "from"（今の範囲）} /
## {"type": "collapse", "half", "removed"（崩れた床の箱 { pos, size } の配列）} / {"type": "unstick", "pos"} / {"type": "rescue", "robot"} / {"type": "intent", "robot", "intent", "say"} / {"type": "over", "winner", "reason", "pos"（決着したときの2体の位置）}
var log: Array[Dictionary] = []

## 直前の刻みの前の速さ（体当たりの強さを、ぶつかって速さが変わる前の値で測るため）
var _pre_vel: Array[Vector3] = []
var _stuck_t: float = 0.0


## ステージを組み立て、出る位置に robot_count 体の機体を置く（最大2体）。試合のルールは2体のときだけ進む
func setup(game_data: Data3D, stage_id: String, robot_count: int = 2) -> void:
	data = game_data
	stage = data.get_stage(stage_id)
	assert(not stage.is_empty(), "stages3d.json にないステージ：%s" % stage_id)
	stage_bodies = StageBuilder.build(self, stage)
	nav_region = StageBuilder.build_nav(self, data.cfg["nav"])
	barrier_bodies = StageBuilder.build_barrier(self, stage, data.cfg["barrier"], float(data.cfg["fall_y"]))
	var spawns: Array = stage["spawns"]
	for i: int in clampi(robot_count, 0, spawns.size()):
		var r := RobotBody.new()
		r.name = "Robot%d" % i
		r.setup(data.robot_cfg(), float(data.cfg["gravity"]))
		chassis_ids.append(["", ""])
		frame_info.append({})
		add_child(r)
		robots.append(r)
		rules.append(RobotRules.new())
		_pre_vel.append(Vector3.ZERO)
		brains.append(null)
		prompts.append("")
		r.body_entered.connect(_on_robot_contact.bind(i))
	for i: int in robots.size():
		drivers.append(Driver3D.new(self, i))
	weapons = Weapons3D.new(self)
	skills = Skills3D.new(self)
	sudden_death = SuddenDeath3D.new(self)
	drums = Drums3D.new(self)
	restart()


## 機体 i に武器を付ける（parts.json の武器のID）。3Dでまだ動かない武器と、ないIDは付けずに返す
func set_weapons(i: int, ids: Array, stats: Array = []) -> PackedStringArray:
	var skipped: PackedStringArray = weapons.set_weapons(i, ids, stats)
	if brains[i] != null:
		brains[i].begin(prompts[i], build_summary(i), data.rules_all)
	return skipped


## 機体 i をCPUの操縦士に任せる（brain は agent/agent_brain.gd の形）。null で外す（手動に戻す）
func set_brain(i: int, brain: Variant, prompt: String = "") -> void:
	brains[i] = brain
	prompts[i] = prompt
	rules[i].last_think_t = -INF
	drivers[i].reset()
	if brain != null:
		brain.begin(prompt, build_summary(i), data.rules_all)
	else:
		robots[i].steer = 0.0
		robots[i].throttle = 0.0


## 機体 i にスキルを付ける（parts.json のスキルのID）。3Dでまだ動かないスキルと、ないIDは付けずに返す
func set_skills(i: int, ids: Array, stats: Array = []) -> PackedStringArray:
	var skipped: PackedStringArray = skills.set_skills(i, ids, stats)
	if brains[i] != null:
		brains[i].begin(prompts[i], build_summary(i), data.rules_all)
	return skipped


## 手動運転などから、スキルを使いたいと伝える（index が -1 なら最初のスキル）。使えるようになった刻みで使う
func use_skill(i: int, index: int = -1) -> void:
	if not over and i < robots.size():
		skills.request(i, index)


## i 番の機体の今の性能（battle3d.robot に胴体と足回りの倍率をかけたもの）
func robot_cfg(i: int) -> Dictionary:
	return robots[i].cfg() if i >= 0 and i < robots.size() else data.robot_cfg()


## i 番の機体の胴体と足回りを替える（chassis3d.json の ID。どちらか空なら蟻型）。当たり判定と性能を作り直し、
## HP を満タンにして出る位置へ戻す
func set_chassis(i: int, body_id: String, loco_id: String) -> void:
	if i < 0 or i >= robots.size():
		return
	chassis_ids[i] = [body_id, loco_id]
	robots[i].setup(Chassis3D.make_cfg(data.robot_cfg(), data.chassis, body_id, loco_id), float(data.cfg["gravity"]))
	rules[i].reset(float(robot_cfg(i)["max_hp"]))
	robots[i].disabled = false
	reset_robot(i)


## 本編の機体（core/build.gd）で組む：フレームから胴体・足回り・HP・最高速度を決め（rules.json の battle3d.main_game）、
## 抽選したステータスのまま武器とスキルを付ける。HP を満タンにして出る位置へ戻す。3Dでまだ動かないパーツの ID を返す
func set_build(i: int, build: Build) -> PackedStringArray:
	var skipped := PackedStringArray()
	if i < 0 or i >= robots.size() or build == null or build.frame == null:
		return skipped
	var mg: Dictionary = data.main_game()
	var fid: String = build.frame.def_id
	var hp: float = build.frame.get_stat("hp", float(mg.get("hp_ref", 120.0)))
	var pen: float = build.frame.get_stat("speed_penalty", 0.0)
	var fdef: GameData.PartDef = data.game_data.get_part(fid) if data.game_data != null else null
	chassis_ids[i] = Chassis3D.frame_ids(mg, fid)
	robots[i].setup(Chassis3D.make_frame_cfg(data.robot_cfg(), data.chassis, mg, fid, hp, pen), float(data.cfg["gravity"]))
	frame_info[i] = {"name": fdef.name if fdef != null else fid, "hp": hp, "speed_penalty": pen}
	rules[i].reset(float(robot_cfg(i)["max_hp"]))
	robots[i].disabled = false
	reset_robot(i)
	var ids: Array = []
	var stats: Array = []
	for w: Variant in build.weapons:
		ids.append(w.def_id)
		stats.append((w.stats as Dictionary).duplicate())
	skipped.append_array(set_weapons(i, ids, stats))
	ids = []
	stats = []
	for sk: Variant in build.skills:
		ids.append(sk.def_id)
		stats.append((sk.stats as Dictionary).duplicate())
	skipped.append_array(set_skills(i, ids, stats))
	return skipped


## 操縦士に渡す機体の説明（今のバトルの BattleSim.build_summary と同じ形。本編のフレームがなければ共通の試作機）
func build_summary(i: int) -> Dictionary:
	var rc: Dictionary = robot_cfg(i)
	var fi: Dictionary = frame_info[i] if i < frame_info.size() else {}
	return {
		"frame": {"name": str(fi.get("name", "試作機")), "hp": float(rc["max_hp"]),
			"speed_penalty": float(fi.get("speed_penalty", 0.0)), "mass": float(rc["mass"])},
		"weapons": weapons.summary(i) if weapons != null else [],
		"skills": skills.summary(i) if skills != null else [],
	}


## ゲーム側の乱数の種を決める（試合ごとに。restart で同じ種から作り直す）
func set_seed(value: int) -> void:
	_seed = value
	rng = Rng.new(value)


## 試合を最初からにする（機体を出る位置へ戻し、HPと時間を戻す）
func restart() -> void:
	rng = Rng.new(_seed)
	time = 0.0
	time_limit = float(_match()["time_limit_sec"])
	over = false
	result = {}
	log.clear()
	_stuck_t = 0.0
	for i: int in robots.size():
		rules[i].reset(float(robot_cfg(i)["max_hp"]))
		robots[i].disabled = false
		reset_robot(i)
	if weapons != null:
		weapons.reset()
	if skills != null:
		skills.reset()
	if drums != null:
		drums.reset()
	if sudden_death != null:
		_restore_stage()
		sudden_death.reset(stage_bodies.slice(0, (stage.get("boxes", []) as Array).size()))
	for i: int in drivers.size():
		drivers[i].reset()
		if brains[i] != null:
			brains[i].begin(prompts[i], build_summary(i), data.rules_all)


## 操縦の入力を入れる（手動運転もCPUの実行役もここを通す）。試合が終わったあとと、EMP で止められている間は効かない
func set_control(i: int, steer: float, throttle: float) -> void:
	if over or i >= robots.size():
		return
	if rules[i].stun_t > 0.0 or rules[i].self_destructed:
		steer = 0.0
		throttle = 0.0
	robots[i].steer = clampf(steer, -1.0, 1.0)
	robots[i].throttle = clampf(throttle, -1.0, 1.0)


## 機体を出る位置へ戻す（止めて、まっすぐにする）
func reset_robot(i: int) -> void:
	var s: Dictionary = stage["spawns"][i]
	place_robot(i, Vector3(float(s["x"]), float(s.get("y", 0.0)), float(s["z"])), float(s["facing_deg"]))


## 機体を地面の高さ ground に置く。facing_deg は +x から +z へ回る向き（stages3d.json と同じ）
func place_robot(i: int, ground: Vector3, facing_deg: float) -> void:
	var r: RobotBody = robots[i]
	r.steer = 0.0
	r.throttle = 0.0
	_teleport(r, Transform3D(Basis(Vector3.UP, -deg_to_rad(facing_deg)), ground + Vector3(0, r.rest_height(), 0)))


## 機体が落下線より下にいるか
func has_fallen(i: int) -> bool:
	return robots[i].global_position.y < float(data.cfg["fall_y"])


func time_left() -> float:
	return maxf(0.0, time_limit - time)


# ---- 刻みごとのルール ----

func _physics_process(delta: float) -> void:
	for i: int in robots.size():
		_pre_vel[i] = robots[i].linear_velocity
	if robots.size() < 2 or over:
		return
	time += delta
	sudden_death.step()  # 予告と崩れ（試合時間で決まる）
	if robots[0].get_colliding_bodies().has(robots[1]):
		rules[0].last_touch_t = time
		rules[1].last_touch_t = time
	for i: int in 2:
		rules[i].ram_cd = maxf(0.0, rules[i].ram_cd - delta)
		rules[i].stun_t = maxf(0.0, rules[i].stun_t - delta)
		_self_right(i, delta)
		_rescue(i, delta)
	for i: int in 2:
		if brains[i] != null:
			_think(i)  # 考える時刻なら戦況を渡す
			_poll(i)  # 答えが届いていれば方針を入れ替える
	skills.step(delta)  # 予約されたスキルを使い、効果を数える
	for i: int in 2:
		if brains[i] != null:
			var c: Dictionary = drivers[i].drive(delta)  # 実行役
			set_control(i, float(c["steer"]), float(c["throttle"]))
	weapons.step(delta)  # 武器の当たり判定とダメージ、飛んでいる弾
	drums.step(delta)  # ドラム缶を削り、誘爆させる
	for i: int in 2:
		_boost_pads(i, delta)  # 加速板
	_unstick(delta)
	_check_over()


# ---- 操縦士 ----

## 前回から決まった間隔がたったか、切っ掛けがあって最低の間隔が空いていれば、戦況を渡す
func _think(i: int) -> void:
	var r: RobotRules = rules[i]
	var agent: Dictionary = data.rules_all["agent"]
	var replan: Dictionary = data.rules_all["battle"]["replan"]
	if sudden_death.warn_at != INF and r.warned_for != sudden_death.warn_at:
		# 床が崩れる予告：予告ごとに1回だけ考え直す切っ掛けにする
		r.warned_for = sudden_death.warn_at
		r.trigger = "床が崩れる"
		r.notes.append("床が崩れる")
	var flipped: bool = Observation3D.is_flipped(robots[i])
	if flipped and not r.was_flipped:
		r.trigger = "ひっくり返された"
		r.notes.append("ひっくり返された")
		log.append({"type": "flip", "t": time, "robot": i})
	r.was_flipped = flipped
	var en_near: bool = Observation3D.near_pit(self, robots[1 - i].global_position,
		float(data.cfg["driver"]["near_pit_dist"]))
	if en_near and not r.enemy_was_near_pit:
		r.trigger = "相手が穴の近く"
	r.enemy_was_near_pit = en_near
	var low: bool = r.hp_ratio() < float(replan["hp_low_ratio"])
	if low and not r.hp_was_low:
		r.trigger = "HPが半分を切った"
	r.hp_was_low = low
	if r.damage_since >= float(replan["big_hit_damage"]):
		r.trigger = "大きく被弾"
	var since: float = time - r.last_think_t
	var due: bool = since >= float(agent["think_interval_sec"]) \
		or (not r.trigger.is_empty() and since >= float(agent["think_min_gap_sec"]))
	if not due:
		return
	brains[i].request(Observation3D.build(self, i))
	r.last_think_t = time
	r.trigger = ""
	r.notes.clear()
	r.damage_since = 0.0


func _poll(i: int) -> void:
	var answer: Variant = brains[i].poll(time)
	if not (answer is Dictionary) or (answer as Dictionary).is_empty():
		return
	var r: RobotRules = rules[i]
	var intent: Variant = (answer as Dictionary).get("intent")
	if not (intent is String) or not Driver3D.INTENTS.has(intent):
		r.say = CONFUSED_SAY  # 壊れた答え：前の方針を続ける
		return
	r.intent = intent
	r.say = str((answer as Dictionary).get("say", "")).left(int(data.rules_all["agent"]["say_max_chars"]))
	var sk: Variant = (answer as Dictionary).get("skill")
	if (sk is int or sk is float) and int(sk) >= 0:
		skills.request(i, int(sk))
	log.append({"type": "intent", "t": time, "robot": i, "intent": r.intent, "say": r.say})


## ひっくり返ったまま決まった時間がたったら、その場でまっすぐに戻す
func _self_right(i: int, delta: float) -> void:
	var r: RobotBody = robots[i]
	var cfg: Dictionary = _match()["self_right"]
	var angle: float = rad_to_deg(acos(clampf(r.global_transform.basis.y.normalized().dot(Vector3.UP), -1.0, 1.0)))
	if angle <= float(cfg["angle_deg"]) or has_fallen(i):
		rules[i].flip_t = 0.0
		return
	rules[i].flip_t += delta
	if rules[i].flip_t < float(cfg["sec"]):
		return
	rules[i].flip_t = 0.0
	# 向きは、鼻先を上から見た向きのまま残す（鼻先が真上・真下なら、横の向きから決める）
	var b: Basis = r.global_transform.basis
	var f := Vector3(b.x.x, 0, b.x.z)
	if f.length_squared() < 0.01:
		var s := Vector3(b.z.x, 0, b.z.z)
		f = Vector3(s.z, 0, -s.x)  # 横（+z）から見た前（+x）
	var th: float = atan2(f.z, f.x)
	var pos: Vector3 = r.global_position + Vector3(0, float(cfg["lift"]), 0)
	_teleport(r, Transform3D(Basis(Vector3.UP, -th), pos))
	log.append({"type": "self_right", "t": time, "robot": i})


# ---- ギミック ----

## 落ちたら負けの縁で、上から見た点 p に一番近い所（穴の縁と、サドンデスで崩れた縁のうち近い方）。なければ空の辞書
## 返す辞書：{ "point": 縁の上の点, "dist": 縁までの距離（穴や崩れた所の中は 0）, "center": 落ちる側の点 }
func nearest_drop(p: Vector3) -> Dictionary:
	var best: Dictionary = StageBuilder.nearest_pit_edge(stage, p)
	var edge: Dictionary = sudden_death.nearest_edge(p) if sudden_death != null else {}
	if best.is_empty() or (not edge.is_empty() and float(edge["dist"]) < float(best["dist"])):
		best = edge
	return best


## やり直すときに、サドンデスで崩した床の当たり判定を元に戻す（試合の始めの形にする）
func _restore_stage() -> void:
	if sudden_death.collapses == 0:
		return  # 崩れていなければ、組み立てたままの形
	for b: StaticBody3D in stage_bodies:
		if is_instance_valid(b):
			if b.get_parent() == self:
				remove_child(b)
			b.queue_free()
	stage_bodies = StageBuilder.build(self, stage)
	if nav_region != null:
		nav_region.navigation_mesh = StageBuilder.bake_navmesh(self, data.cfg["nav"])

## 加速板（跳ね板）：機体の中心が板の上に入ったら、入ったときに進んでいた向きへ放物線を描いて跳ねさせる。
## 最高 jump_height 上がり、最高速度で入ると jump_distance 先に着地する（速く入るほど遠く、最低 min_distance）。
## 打ち出したあとは、板の外の地面に着くまでと cooldown_sec 秒は跳ねない（止まったまま・着地した板の上で何度も跳ねないように）
func _boost_pads(i: int, delta: float) -> void:
	var pads: Array = stage.get("boost_pads", [])
	if pads.is_empty():
		return
	var r: RobotBody = robots[i]
	var rr: RobotRules = rules[i]
	var cfg: Dictionary = data.cfg["gimmicks"]["boost"]
	rr.boost_cd = maxf(0.0, rr.boost_cd - delta)
	var on: int = pad_under(r.global_position - Vector3(0, r.rest_height(), 0), float(cfg["height_tolerance"]))
	if on < 0:
		if r.ground_ratio > 0.0:
			rr.boost_lock = false  # 板の外の地面に着いたら、また跳べる（空中で板の上を離れただけでは戻さない）
		return
	if rr.boost_lock or rr.boost_cd > 0.0 or r.disabled:
		return
	r.linear_velocity = jump_velocity(r)
	r.angular_velocity = Vector3.ZERO
	r.start_jump(float(cfg["jump_gravity_mult"]))  # 跳んでいる間は重力を強めて、同じ放物線を速く描く
	r.slide_t = float(cfg["takeoff_sec"])  # 跳び立つ間は操縦と横滑り止めを切る（向きがずれないように）
	r.slide_control = 0.0
	rr.boost_lock = true
	rr.boost_cd = float(cfg["cooldown_sec"])
	log.append({"type": "boost_pad", "t": time, "robot": i, "pad": on})


## 地面の点 ground から、速さ vel（上から見た）で跳ね板に入ったときに着地する地面の点（CPUが跳んだ先に床があるかを見るため）
func jump_landing(ground: Vector3, vel: Vector3, forward: Vector3) -> Vector3:
	var cfg: Dictionary = data.cfg["gimmicks"]["boost"]
	var g: float = float(data.cfg["gravity"]) * float(cfg["jump_gravity_mult"])
	var flat := Vector3(vel.x, 0, vel.z)
	var speed: float = flat.length()
	var dir: Vector3 = flat / speed if speed >= float(cfg["min_entry_speed"]) else Vector3(forward.x, 0, forward.z).normalized()
	var flight: float = 2.0 * sqrt(2.0 * g * float(cfg["jump_height"])) / maxf(g, 0.01)
	var ref_speed: float = float(data.robot_cfg()["max_speed"])
	var dist: float = maxf(float(cfg["min_distance"]), speed * float(cfg["jump_distance"]) / ref_speed)
	return ground + dir * dist


## 跳ね板で跳ねるときの速さ。向きは今進んでいる向き（遅ければ機体の前）、上へは最高 jump_height に届く速さ。
## 前へは、最高速度で入ったとき jump_distance 先に着く速さを、入った速さに比例させる（最低 min_distance 先）
func jump_velocity(r: RobotBody) -> Vector3:
	var cfg: Dictionary = data.cfg["gimmicks"]["boost"]
	var g: float = float(data.cfg["gravity"]) * float(cfg["jump_gravity_mult"])
	var flat := Vector3(r.linear_velocity.x, 0, r.linear_velocity.z)
	var speed: float = flat.length()
	var dir: Vector3
	if speed >= float(cfg["min_entry_speed"]):
		dir = flat / speed
	else:
		var f: Vector3 = r.global_transform.basis.x
		dir = Vector3(f.x, 0, f.z).normalized() if Vector2(f.x, f.z).length_squared() > 1e-6 else Vector3.RIGHT
	var up: float = sqrt(2.0 * g * float(cfg["jump_height"]))
	var flight: float = 2.0 * up / maxf(g, 0.01)  # 同じ高さに着くまでの時間
	var ref_speed: float = float(data.robot_cfg()["max_speed"])
	var ahead: float = maxf(float(cfg["min_distance"]) / flight, speed * float(cfg["jump_distance"]) / (ref_speed * flight))
	return dir * ahead + Vector3.UP * up


## 地面の点 ground が乗っている加速板の番号（なければ -1）。板の高さとの差が tolerance 以内のときだけ。崩れた所の板は効かない
func pad_under(ground: Vector3, tolerance: float) -> int:
	var pads: Array = stage.get("boost_pads", [])
	if sudden_death != null and sudden_death.is_collapsed(ground):
		return -1
	for k: int in pads.size():
		var pos: Array = pads[k]["pos"]
		var size: Array = pads[k]["size"]
		var inside: bool = absf(ground.x - float(pos[0])) <= float(size[0]) * 0.5 \
			and absf(ground.z - float(pos[2])) <= float(size[1]) * 0.5
		if inside and absf(ground.y - float(pos[1])) <= tolerance:
			return k
	return -1


## 四隅が接地しないまま止まっている（壁の上などに乗り上げた）状態が続いたら、網の上の一番近い所へ戻す。
## 相手に触れている間（穴の縁で押し合っているなど）は数えない
func _rescue(i: int, delta: float) -> void:
	var r: RobotBody = robots[i]
	var cfg: Dictionary = _match()["rescue"]
	var touching: bool = robots.size() > 1 and r.get_colliding_bodies().has(robots[1 - i])
	var beached: bool = r.ground_ratio < 1.0 and r.linear_velocity.length() < float(cfg["speed"]) \
		and not Observation3D.is_flipped(r) and not has_fallen(i) and not touching
	if not beached:
		rules[i].beached_t = 0.0
		return
	rules[i].beached_t += delta
	if rules[i].beached_t < float(cfg["sec"]):
		return
	rules[i].beached_t = 0.0
	var map: RID = get_world_3d().navigation_map
	if NavigationServer3D.map_get_iteration_id(map) == 0:
		return
	var ground: Vector3 = NavigationServer3D.map_get_closest_point(map, r.global_position)
	var f: Vector3 = _flat(r.global_transform.basis.x)
	var th: float = atan2(f.z, f.x) if f.length_squared() > 1e-4 else 0.0
	_teleport(r, Transform3D(Basis(Vector3.UP, -th), ground + Vector3(0, r.rest_height(), 0)))
	log.append({"type": "rescue", "t": time, "robot": i})


## 2体が触れ合ったまま、どちらもほとんど動かない状態が続いたら、押し離す
func _unstick(delta: float) -> void:
	var cfg: Dictionary = _match()["stuck"]
	var a: RobotBody = robots[0]
	var b: RobotBody = robots[1]
	var slow: float = float(cfg["speed"])
	var touching: bool = a.get_colliding_bodies().has(b)
	if not touching or _flat(a.linear_velocity).length() >= slow or _flat(b.linear_velocity).length() >= slow:
		_stuck_t = 0.0
		return
	_stuck_t += delta
	if _stuck_t < float(cfg["sec"]):
		return
	_stuck_t = 0.0
	var dir: Vector3 = _flat(b.global_position - a.global_position)
	dir = dir.normalized() if dir.length_squared() > 1e-6 else Vector3.RIGHT
	var push: float = float(cfg["push_speed"])
	a.linear_velocity -= dir * push
	b.linear_velocity += dir * push
	log.append({"type": "unstick", "t": time, "pos": (a.global_position + b.global_position) * 0.5})


func _check_over() -> void:
	var fell: Array[bool] = [has_fallen(0), has_fallen(1)]
	if fell[0] or fell[1]:
		_finish(-1 if fell[0] and fell[1] else (1 if fell[0] else 0), REASON_FALL)
		return
	if rules[0].fuse_t >= 0.0 or rules[1].fuse_t >= 0.0:
		return  # 自爆装置の導火線が燃えている間は決着しない（自爆の結果を待つ）
	var dead: Array[bool] = [rules[0].hp <= 0.0, rules[1].hp <= 0.0]
	if dead[0] or dead[1]:
		var both: bool = dead[0] and dead[1]
		var blast: bool = both and (rules[0].self_destructed or rules[1].self_destructed)
		_finish(-1 if both else (1 if dead[0] else 0), REASON_SELF_DESTRUCT if blast else REASON_DESTROYED)
		return
	if time >= time_limit:
		var r0: float = rules[0].hp_ratio()
		var r1: float = rules[1].hp_ratio()
		var winner: int = -1
		if absf(r0 - r1) >= float(_match()["draw_hp_ratio_diff"]):
			winner = 0 if r0 > r1 else 1
		_finish(winner, REASON_TIME)


## 今の残りHPで、時間切れと同じ決め方ですぐ決着させる（本編の「最後まで飛ばす」。もう決着していれば何もしない）
func end_by_time() -> void:
	if over or robots.size() < 2:
		return
	var r0: float = rules[0].hp_ratio()
	var r1: float = rules[1].hp_ratio()
	var winner: int = -1
	if absf(r0 - r1) >= float(_match()["draw_hp_ratio_diff"]):
		winner = 0 if r0 > r1 else 1
	_finish(winner, REASON_TIME)


func _finish(winner: int, reason: String) -> void:
	over = true
	result = {"winner": winner, "reason": reason, "t": time}
	for r: RobotBody in robots:
		r.steer = 0.0
		r.throttle = 0.0
	if reason == REASON_DESTROYED or reason == REASON_SELF_DESTRUCT:
		for i: int in 2:
			robots[i].disabled = rules[i].hp <= 0.0
	log.append({"type": "over", "t": time, "winner": winner, "reason": reason,
		"pos": [robots[0].global_position, robots[1].global_position]})


# ---- 体当たり ----

## 機体が何かに触れ始めたとき。相手の機体なら、ぶつかる前の速さで体当たりのダメージを決める
func _on_robot_contact(other: Node, i: int) -> void:
	if i != 0 or robots.size() < 2 or other != robots[1] or over:
		return  # 2体の組は、0番の側の知らせだけで1回数える
	var a: RobotBody = robots[0]
	var b: RobotBody = robots[1]
	var ram: Dictionary = data.cfg["ram"]
	var n: Vector3 = b.global_position - a.global_position
	n = n.normalized() if n.length_squared() > 1e-6 else Vector3.RIGHT
	var speed: float = (_pre_vel[0] - _pre_vel[1]).dot(n)
	var min_speed: float = float(ram["min_speed"])
	if speed <= min_speed or rules[0].ram_cd > 0.0 or rules[1].ram_cd > 0.0:
		return
	var cd: float = float(ram["cooldown_sec"])
	rules[0].ram_cd = cd
	rules[1].ram_cd = cd
	var base: float = (speed - min_speed) * float(ram["damage_coef"])
	var tot: float = a.mass + b.mass
	# 距離を詰めた側が与える：受ける側は「相手が詰めた割合 + self_share × 自分が詰めた割合」を受ける
	var by_a: float = clampf(_pre_vel[0].dot(n) / speed, 0.0, 1.0)
	var by_b: float = clampf(-_pre_vel[1].dot(n) / speed, 0.0, 1.0)
	var self_share: float = float(ram["self_share"])
	var ram_a: float = float(robot_cfg(0).get("ram_mult", 1.0))  # 胴体による体当たりの強さ（楔・箱型）
	var ram_b: float = float(robot_cfg(1).get("ram_mult", 1.0))
	var to_b: float = damage(1, 0, base * ram_a * (a.mass / tot) * 2.0 * (by_a + self_share * by_b), a.global_position, "体当たり")
	var to_a: float = damage(0, 1, base * ram_b * (b.mass / tot) * 2.0 * (by_b + self_share * by_a), b.global_position, "体当たり")
	var power: float = clampf(speed / float(ram["impact_full_speed"]), 0.0, 1.0)
	_chaos(n, speed, power)
	log.append({"type": "ram", "t": time, "pos": (a.global_position + b.global_position) * 0.5, "speed": speed,
		"power": power, "damage": [to_a, to_b]})


## 体当たりで暴れる動き：突き飛ばす・浮かせる・ぶつかった向きへ転がす・かすめたら横に回す。
## n は 0番から1番への向き。ぶつかる速さのうち相手が詰めた分が多いほど大きく受け、自分が詰めた分は recoil の割合だけ返る
func _chaos(n: Vector3, speed: float, power: float) -> void:
	var c: Dictionary = data.cfg["ram"]["chaos"]
	var a: RobotBody = robots[0]
	var b: RobotBody = robots[1]
	var tot: float = a.mass + b.mass
	var recoil: float = float(c["recoil"])
	# 0番が詰めた分と1番が詰めた分（ぶつかる前の速さのうち、相手へ向かう成分）
	var by_a: float = clampf(_pre_vel[0].dot(n) / speed, 0.0, 1.0)
	var by_b: float = clampf(-_pre_vel[1].dot(n) / speed, 0.0, 1.0)
	var flat_n: Vector3 = _flat(n)
	flat_n = flat_n.normalized() if flat_n.length_squared() > 1e-6 else Vector3.RIGHT
	# かすめた速さ（2体の中心を結ぶ向きに直交する、上から見た相対速度）
	var rel: Vector3 = _flat(_pre_vel[0] - _pre_vel[1])
	var tangent: Vector3 = rel - flat_n * rel.dot(flat_n)
	var yaw: float = flat_n.cross(tangent).y * float(c["spin_coef"])
	for i: int in 2:
		var r: RobotBody = robots[i]
		var away: Vector3 = flat_n if i == 1 else -flat_n
		var hit_by_other: float = by_a if i == 1 else by_b
		var share: float = (hit_by_other + recoil * (1.0 - hit_by_other)) * power
		share *= ((a.mass if i == 1 else b.mass) / tot) * 2.0  # 軽い機体ほど大きく動く
		r.linear_velocity += away * float(c["knock"]) * share + Vector3.UP * float(c["pop"]) * share
		# 上の端が away の向きへ倒れる回転（軸は 上 × away）と、かすめた向きの横回転
		r.angular_velocity += Vector3.UP.cross(away) * float(c["tumble"]) * share + Vector3.UP * yaw * share
		r.slide_t = float(c["slide_sec"])
		r.slide_control = float(c["slide_control"])


## victim に amount のダメージ（全体の倍率と、後ろから受けたときの倍率をかける）。入った量を返す。
## from は攻撃が来た位置、label は記録に残す武器の名前。武器（weapons_3d.gd）からも呼ぶ
## attacker が -1 か victim 自身（ドラム缶の爆発に巻き込まれたときなど）なら、与えた分に数えず、オーバークロックも効かない
func damage(victim: int, attacker: int, amount: float, from: Vector3, label: String) -> float:
	if amount <= 0.0 or over or rules[victim].fuse_t >= 0.0 or rules[victim].self_destructed:
		return 0.0  # 導火線が燃えている機体と、自爆し終えた機体はもうダメージを受けない
	var ram: Dictionary = data.cfg["hit"]
	var r: RobotBody = robots[victim]
	var fwd: Vector3 = _flat(r.global_transform.basis.x)
	var to_from: Vector3 = _flat(from - r.global_position)
	var mult: float = float(ram["damage_scale"])
	var back: bool = fwd.length_squared() > 1e-6 and to_from.length_squared() > 1e-6 \
			and rad_to_deg(fwd.angle_to(to_from)) > float(ram["back_angle_deg"])
	if back:
		mult *= float(ram["back_mult"])
	if skills != null:
		mult *= skills.taken_mult(victim)  # シールド
		if attacker >= 0 and attacker != victim:
			mult *= skills.dealt_mult(attacker)  # オーバークロック
	var dmg: float = minf(amount * mult, rules[victim].hp)
	rules[victim].hp -= dmg
	if attacker >= 0 and attacker != victim:
		rules[attacker].dealt += dmg
	rules[victim].damage_since += dmg
	rules[victim].last_hit_t = time
	if dmg >= 0.5:
		rules[victim].notes.append("被弾:%s:%d" % [label, roundi(dmg)])
	if dmg > 0.0:
		# 本編の画面（実況・演出）が読む、今のバトルと同じ形の被弾の記録
		log.append({"type": "hit", "t": time, "robot": victim, "by": attacker, "weapon": label, "damage": dmg, "back": back})
	# HPが尽きたら、自爆装置があれば導火線に火がつく（自爆で壊されたときは道連れなのでつかない）
	if rules[victim].hp <= 0.0 and not blasting and skills != null:
		skills.arm_fuse(victim)
	return dmg


# ---- 手伝い ----

func _match() -> Dictionary:
	return data.cfg["match"]


static func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0, v.z)


## 物理の体を、次の刻みを待たずに置き直す（止めて）
static func _teleport(r: RobotBody, xform: Transform3D) -> void:
	r.global_transform = xform
	r.linear_velocity = Vector3.ZERO
	r.angular_velocity = Vector3.ZERO
	PhysicsServer3D.body_set_state(r.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, xform)
	PhysicsServer3D.body_set_state(r.get_rid(), PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.ZERO)
	PhysicsServer3D.body_set_state(r.get_rid(), PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3.ZERO)
