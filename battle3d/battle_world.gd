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
const Hook3D := preload("res://battle3d/hook_3d.gd")

const REASON_FALL: String = "fall"
const REASON_DESTROYED: String = "destroyed"
const REASON_TIME: String = "time"
## 操縦士の答えが読めなかったときの一言（今のバトルと同じ）
const CONFUSED_SAY: String = "えっと…"

var data: Data3D
var stage: Dictionary = {}
var robots: Array[RobotBody] = []
var rules: Array[RobotRules] = []
## 機体ごとのフレームのID（parts.json。初めは rules.json の battle3d.frames.reference）
var frames: Array[String] = []
var stage_bodies: Array[StaticBody3D] = []
var nav_region: NavigationRegion3D
## 機体ごとの操縦士（agent/agent_brain.gd の形。null なら手動か何もしない）、そのプロンプト、実行役
var brains: Array = []
var prompts: Array[String] = []
var drivers: Array[Driver3D] = []
## 武器（リフター、ロケット）と飛んでいる弾
var weapons: Weapons3D
## スキル（ブースター）
var skills: Skills3D
## チェーンフック（武器・スキルとは別のパーツ。手動運転だけが使う）
var hooks: Hook3D

## 試合の経過時間（秒）と制限時間
var time: float = 0.0
var time_limit: float = 0.0
var over: bool = false
## 決着：{"winner": 0 / 1 / -1（引き分け）, "reason": REASON_*, "t": 秒}
var result: Dictionary = {}
## 起きたことの記録（古い順）。画面は読んだところまでを覚えておき、増えた分だけ使う
## {"type": "ram", "t", "pos", "speed", "power", "damage": [0への, 1への]} / {"type": "self_right", "robot"} /
## {"type": "lift", "robot", "target", "damage", "pos"} / {"type": "shot", "robot", "weapon", "id"} /
## {"type": "explode", "robot", "id", "pos", "direct", "damage"} / {"type": "skill", "robot", "behavior", "name"} / {"type": "hook_fire", "robot"} / {"type": "hook", "robot", "hit", "pos", ("target", "damage")} /{"type": "unstick", "pos"} / {"type": "rescue", "robot"} / {"type": "intent", "robot", "intent", "say"} / {"type": "over", "winner", "reason"}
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
	var spawns: Array = stage["spawns"]
	for i: int in clampi(robot_count, 0, spawns.size()):
		var r := RobotBody.new()
		r.name = "Robot%d" % i
		var frame: String = data.reference_frame()
		r.setup(data.robot_cfg_for(frame), float(data.cfg["gravity"]))
		r.jet_cfg = data.jet_cfg_for(frame)
		frames.append(r.frame_id())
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
	hooks = Hook3D.new(self, robots.size())
	restart()


## 機体 i に武器を付ける（parts.json の武器のID）。3Dでまだ動かない武器と、ないIDは付けずに返す
func set_weapons(i: int, ids: Array) -> PackedStringArray:
	var skipped: PackedStringArray = weapons.set_weapons(i, ids)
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
func set_skills(i: int, ids: Array) -> PackedStringArray:
	var skipped: PackedStringArray = skills.set_skills(i, ids)
	if brains[i] != null:
		brains[i].begin(prompts[i], build_summary(i), data.rules_all)
	return skipped


## 手動運転などから、スキルを使いたいと伝える（index が -1 なら最初のスキル）。使えるようになった刻みで使う
func use_skill(i: int, index: int = -1) -> void:
	if not over and i < robots.size():
		skills.request(i, index)


## 機体 i のフレームを替える（parts.json のフレームのID。3Dで使えないIDなら何もせず false）。
## 重さ・大きさ・当たり判定・速さ・曲がる速さ・HP・ジェットパックが替わる。HPを満タンにして出る位置へ戻す
func set_frame(i: int, id: String) -> bool:
	if i >= robots.size() or not data.frame_ids().has(id):
		return false
	var r: RobotBody = robots[i]
	r.apply_cfg(data.robot_cfg_for(id))
	r.jet_cfg = data.jet_cfg_for(id)
	frames[i] = id
	rules[i].reset(max_hp(i))
	reset_robot(i)
	if brains[i] != null:
		brains[i].begin(prompts[i], build_summary(i), data.rules_all)
	return true


## 機体 i の最大HP（フレームで違う）
func max_hp(i: int) -> float:
	return float(data.robot_cfg_for(frames[i])["max_hp"])


## 操縦士に渡す機体の説明（今のバトルの BattleSim.build_summary と同じ形）
func build_summary(i: int) -> Dictionary:
	var rc: Dictionary = data.robot_cfg_for(frames[i]) if i < frames.size() else data.robot_cfg()
	var fd = data.frame_def(str(rc.get("frame", "")))
	return {
		"frame": {"name": fd.name if fd != null else "試作機", "hp": float(rc["max_hp"]),
			"speed_penalty": Data3D.mid_stat(fd, "speed_penalty") if fd != null else 0.0, "mass": float(rc["mass"])},
		"weapons": weapons.summary(i) if weapons != null else [],
		"skills": skills.summary(i) if skills != null else [],
	}


## 試合を最初からにする（機体を出る位置へ戻し、HPと時間を戻す）
func restart() -> void:
	time = 0.0
	time_limit = float(_match()["time_limit_sec"])
	over = false
	result = {}
	log.clear()
	_stuck_t = 0.0
	for i: int in robots.size():
		rules[i].reset(max_hp(i))
		robots[i].disabled = false
		reset_robot(i)
	if weapons != null:
		weapons.reset()
	if skills != null:
		skills.reset()
	if hooks != null:
		hooks.reset()
	for i: int in drivers.size():
		drivers[i].reset()
		if brains[i] != null:
			brains[i].begin(prompts[i], build_summary(i), data.rules_all)


## 操縦の入力を入れる（手動運転もCPUの実行役もここを通す）。試合が終わったあとは効かない
func set_control(i: int, steer: float, throttle: float) -> void:
	if over or i >= robots.size():
		return
	robots[i].steer = clampf(steer, -1.0, 1.0)
	robots[i].throttle = clampf(throttle, -1.0, 1.0)


## ジェットパックを噴かすか（手動運転の Space 長押し）。試合が終わったあとは止める
func set_jet(i: int, on: bool) -> void:
	if i < robots.size():
		robots[i].jet = on and not over


## ジェットパックを付けるか外すか。外すと Space を押しても噴かない
func set_jetpack(i: int, on: bool) -> void:
	if i < robots.size():
		robots[i].has_jetpack = on
		if not on:
			robots[i].jet = false


## チェーンフックを付けるか外すか
func set_hook(i: int, on: bool) -> void:
	if i < robots.size():
		hooks.set_equipped(i, on)


## チェーンフックを撃つ（手動運転の F）。撃てたら true。試合が終わったあとは撃てない
func fire_hook(i: int) -> bool:
	return not over and i < robots.size() and hooks.fire(i)


## 機体を出る位置へ戻す（止めて、まっすぐにする）
func reset_robot(i: int) -> void:
	var s: Dictionary = stage["spawns"][i]
	place_robot(i, Vector3(float(s["x"]), float(s.get("y", 0.0)), float(s["z"])), float(s["facing_deg"]))


## 機体を地面の高さ ground に置く。facing_deg は +x から +z へ回る向き（stages3d.json と同じ）
func place_robot(i: int, ground: Vector3, facing_deg: float) -> void:
	var r: RobotBody = robots[i]
	r.steer = 0.0
	r.throttle = 0.0
	r.jet = false
	if hooks != null:
		hooks.release_robot(i)  # 置き直した機体のフックと、その機体を引いているフックをしまう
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
	for i: int in 2:
		rules[i].ram_cd = maxf(0.0, rules[i].ram_cd - delta)
		_self_right(i, delta)
		_rescue(i, delta)
	for i: int in 2:
		if brains[i] != null:
			_think(i)  # 考える時刻なら戦況を渡す
			_poll(i)  # 答えが届いていれば方針を入れ替える
	skills.step(delta)  # 予約されたスキルを使い、効果を数える
	hooks.step(delta)  # 飛んでいるフックの当たりと、引き寄せ
	for i: int in 2:
		if brains[i] != null:
			var c: Dictionary = drivers[i].drive(delta)  # 実行役
			set_control(i, float(c["steer"]), float(c["throttle"]))
	weapons.step(delta)  # 武器の当たり判定とダメージ、飛んでいる弾
	_unstick(delta)
	_check_over()


# ---- 操縦士 ----

## 前回から決まった間隔がたったか、切っ掛けがあって最低の間隔が空いていれば、戦況を渡す
func _think(i: int) -> void:
	var r: RobotRules = rules[i]
	var agent: Dictionary = data.rules_all["agent"]
	var replan: Dictionary = data.rules_all["battle"]["replan"]
	var flipped: bool = Observation3D.is_flipped(robots[i])
	if flipped and not r.was_flipped:
		r.trigger = "ひっくり返された"
		r.notes.append("ひっくり返された")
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


## 四隅が接地しないまま止まっている（壁の上などに乗り上げた）状態が続いたら、網の上の一番近い所へ戻す。
## 相手に触れている間（穴の縁で押し合っているなど）は数えない
func _rescue(i: int, delta: float) -> void:
	var r: RobotBody = robots[i]
	var cfg: Dictionary = _match()["rescue"]
	var touching: bool = robots.size() > 1 and r.get_colliding_bodies().has(robots[1 - i])
	var beached: bool = r.ground_ratio < 1.0 and r.linear_velocity.length() < float(cfg["speed"]) \
		and not Observation3D.is_flipped(r) and not has_fallen(i) and not touching and not r.is_jetting()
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
	var dead: Array[bool] = [rules[0].hp <= 0.0, rules[1].hp <= 0.0]
	if dead[0] or dead[1]:
		_finish(-1 if dead[0] and dead[1] else (1 if dead[0] else 0), REASON_DESTROYED)
		return
	if time >= time_limit:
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
		r.jet = false
	hooks.release_all()
	if reason == REASON_DESTROYED:
		for i: int in 2:
			robots[i].disabled = rules[i].hp <= 0.0
	log.append({"type": "over", "t": time, "winner": winner, "reason": reason})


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
	var to_b: float = damage(1, 0, base * (a.mass / tot) * 2.0 * (by_a + self_share * by_b), a.global_position, "体当たり")
	var to_a: float = damage(0, 1, base * (b.mass / tot) * 2.0 * (by_b + self_share * by_a), b.global_position, "体当たり")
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
		var scoop: float = _scoop(1 - i, i)
		r.linear_velocity += away * float(c["knock"]) * share + Vector3.UP * float(c["pop"]) * share * scoop
		# 上の端が away の向きへ倒れる回転（軸は 上 × away）と、かすめた向きの横回転
		r.angular_velocity += Vector3.UP.cross(away) * float(c["tumble"]) * share * scoop + Vector3.UP * yaw * share
		r.slide_t = float(c["slide_sec"])
		r.slide_control = float(c["slide_control"])


## すくい上げの倍率：attacker のフレームに scoop があり、victim が attacker の正面（frames.scoop_arc_deg の中）にいれば、
## 浮かせる速さと転がす回転にかける倍率（くさび型が相手をすくい上げてひっくり返す）。そうでなければ 1
func _scoop(attacker: int, victim: int) -> float:
	var scoop: float = float(data.frame_shape(frames[attacker]).get("scoop", 1.0))
	if scoop <= 1.0:
		return 1.0
	var me: RobotBody = robots[attacker]
	var fwd: Vector3 = _flat(me.global_transform.basis.x)
	var to_v: Vector3 = _flat(robots[victim].global_position - me.global_position)
	if fwd.length_squared() < 1e-6 or to_v.length_squared() < 1e-6:
		return 1.0
	var half: float = float(data.cfg["frames"]["scoop_arc_deg"]) * 0.5
	return scoop if rad_to_deg(fwd.angle_to(to_v)) <= half else 1.0


## victim に amount のダメージ（全体の倍率と、後ろから受けたときの倍率をかける）。入った量を返す。
## from は攻撃が来た位置、label は記録に残す武器の名前。武器（weapons_3d.gd）からも呼ぶ
func damage(victim: int, attacker: int, amount: float, from: Vector3, label: String) -> float:
	if amount <= 0.0 or over:
		return 0.0
	var ram: Dictionary = data.cfg["hit"]
	var r: RobotBody = robots[victim]
	var fwd: Vector3 = _flat(r.global_transform.basis.x)
	var to_from: Vector3 = _flat(from - r.global_position)
	var mult: float = float(ram["damage_scale"])
	if fwd.length_squared() > 1e-6 and to_from.length_squared() > 1e-6 \
			and rad_to_deg(fwd.angle_to(to_from)) > float(ram["back_angle_deg"]):
		mult *= float(ram["back_mult"])
	var dmg: float = minf(amount * mult, rules[victim].hp)
	rules[victim].hp -= dmg
	rules[attacker].dealt += dmg
	rules[victim].damage_since += dmg
	rules[victim].notes.append("被弾:%s:%d" % [label, roundi(dmg)])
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
