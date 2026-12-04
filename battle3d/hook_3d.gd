# 3Dのバトルのチェーンフック。武器・スキルとは別に付けるパーツで、手動運転の F で撃つ（CPUは使わない）。
# 機体の前へ一直線にフックを飛ばし、相手に当たったら少しダメージを与えて、自分の前まで無理やり引き寄せる。数値は rules.json の battle3d.hook。
extends RefCounted

const StageBuilder := preload("res://battle3d/stage_builder.gd")
const Observation3D := preload("res://battle3d/observation_3d.gd")

## フックの状態：しまってある・飛んでいる・外れて戻っている・相手を引き寄せている
const IDLE: int = 0
const FLYING: int = 1
const RETURNING: int = 2
const PULLING: int = 3
const LABEL: String = "チェーンフック"


## 機体1体のフック
class Hook:
	var equipped: bool = false
	var state: int = IDLE
	var cd: float = 0.0
	## フックの先の位置と、飛ぶ向き（水平）、飛んだ距離
	var tip: Vector3 = Vector3.ZERO
	var dir: Vector3 = Vector3.RIGHT
	var traveled: float = 0.0
	## 引き寄せている相手の番号と、引き始めてからの秒数
	var target: int = -1
	var pull_t: float = 0.0


## BattleWorld（robots, data, damage(), has_fallen(), log を使う）。循環して読み込まないよう型は Node3D にしておく
var world: Node3D
var hooks: Array[Hook] = []


func _init(battle_world: Node3D, count: int) -> void:
	world = battle_world
	for i: int in count:
		hooks.append(Hook.new())


func cfg() -> Dictionary:
	return world.data.cfg["hook"]


## フックを付けるか外すか。外すと飛んでいるフックもしまう
func set_equipped(i: int, on: bool) -> void:
	hooks[i].equipped = on
	if not on:
		_stow(i)


func is_equipped(i: int) -> bool:
	return i < hooks.size() and hooks[i].equipped


## 撃てるか（付けていて、しまってあり、待ち時間が終わっている）
func is_ready(i: int) -> bool:
	var h: Hook = hooks[i]
	return h.equipped and h.state == IDLE and h.cd <= 0.0


## 試合の始めに戻す（しまって、待ち時間をなくす）
func reset() -> void:
	for i: int in hooks.size():
		_stow(i)
		hooks[i].cd = 0.0


## 引き寄せをすべてやめる（試合が終わったとき）
func release_all() -> void:
	for i: int in hooks.size():
		if hooks[i].state != IDLE:
			_stow(i)


## 機体 i を置き直したとき：i のフックと、i を引いているフックをしまう
func release_robot(i: int) -> void:
	for k: int in hooks.size():
		if hooks[k].state != IDLE and (k == i or (hooks[k].state == PULLING and hooks[k].target == i)):
			_stow(k)


## フックが出る位置（機体の前の上）
func muzzle(i: int) -> Vector3:
	var me = world.robots[i]
	var c: Dictionary = cfg()
	return me.global_position + _forward(me) * (me.size.x * 0.5 + float(c["muzzle_forward"])) \
		+ Vector3.UP * float(c["muzzle_up"])


## フックを撃つ。撃てたら true
func fire(i: int) -> bool:
	if i >= world.robots.size() or not is_ready(i) or world.over:
		return false
	var me = world.robots[i]
	if me.disabled or Observation3D.is_flipped(me) or world.has_fallen(i):
		return false
	var h: Hook = hooks[i]
	h.state = FLYING
	h.cd = float(cfg()["cooldown_sec"])
	h.dir = _forward(me)
	h.tip = muzzle(i)
	h.traveled = 0.0
	world.log.append({"type": "hook_fire", "t": world.time, "robot": i})
	return true


func step(delta: float) -> void:
	for i: int in mini(hooks.size(), world.robots.size()):
		var h: Hook = hooks[i]
		h.cd = maxf(0.0, h.cd - delta)
		match h.state:
			FLYING:
				_fly(i, h, delta)
			RETURNING:
				var to_home: Vector3 = muzzle(i) - h.tip
				var move: float = float(cfg()["return_speed"]) * delta
				if to_home.length() <= move:
					h.state = IDLE
				else:
					h.tip += to_home.normalized() * move
			PULLING:
				_pull(i, h, delta)


## 飛んでいるフック：この刻みで進む線分の上に相手がいれば命中、地形に当たるか射程の端なら戻る
func _fly(i: int, h: Hook, delta: float) -> void:
	var c: Dictionary = cfg()
	var step_len: float = minf(float(c["speed"]) * delta, float(c["range"]) - h.traveled)
	var from: Vector3 = h.tip
	var to: Vector3 = from + h.dir * step_len
	var blocked: bool = false
	var space: PhysicsDirectSpaceState3D = world.get_world_3d().direct_space_state
	var hit: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, StageBuilder.LAYER_STAGE))
	if not hit.is_empty():
		to = hit["position"]
		blocked = true
	var en: int = 1 - i
	if world.robots.size() > 1 and not world.has_fallen(en) and not world.robots[en].disabled:
		var p: Vector3 = world.robots[en].global_position
		var closest: Vector3 = Geometry3D.get_closest_point_to_segment(p, from, to)
		if closest.distance_to(p) <= float(c["hit_radius"]):
			_hit(i, h, en, closest)
			return
	h.traveled += from.distance_to(to)
	h.tip = to
	if blocked or h.traveled >= float(c["range"]) - 1e-4:
		h.state = RETURNING
		world.log.append({"type": "hook", "t": world.time, "robot": i, "hit": false, "pos": h.tip})


func _hit(i: int, h: Hook, en: int, at: Vector3) -> void:
	var me = world.robots[i]
	h.state = PULLING
	h.target = en
	h.pull_t = 0.0
	h.tip = at
	var dmg: float = world.damage(en, i, float(cfg()["damage"]), me.global_position, LABEL)
	world.log.append({"type": "hook", "t": world.time, "robot": i, "target": en, "hit": true, "damage": dmg, "pos": at})


## 引き寄せ：相手の操縦を無視して、自分の前の位置へまっすぐ動かす。着いたか、時間切れで離す
func _pull(i: int, h: Hook, delta: float) -> void:
	var c: Dictionary = cfg()
	var me = world.robots[i]
	var en = world.robots[h.target]
	h.pull_t += delta
	var dest: Vector3 = me.global_position + _forward(me) * (me.size.x * 0.5 + en.size.x * 0.5 + float(c["gap"]))
	var to_dest: Vector3 = dest - en.global_position
	var d: float = to_dest.length()
	if d <= float(c["arrive_dist"]) or h.pull_t >= float(c["max_pull_sec"]) or me.disabled \
			or world.has_fallen(i) or world.has_fallen(h.target):
		en.linear_velocity = me.linear_velocity  # 自分の前で止める（自分と同じ速さにそろえる）
		en.angular_velocity = Vector3.ZERO
		_stow(i)
		return
	en.pulled = true
	en.pull_velocity = to_dest / d * minf(float(c["pull_speed"]), d / maxf(delta, 1e-4))
	h.tip = en.global_position


## フックをしまう。引いていた相手は離す
func _stow(i: int) -> void:
	var h: Hook = hooks[i]
	if h.state == PULLING and h.target >= 0 and h.target < world.robots.size():
		world.robots[h.target].pulled = false
	h.state = IDLE
	h.target = -1
	h.traveled = 0.0
	h.pull_t = 0.0


## 上から見た前の向き（水平、長さ1）
static func _forward(r: Node3D) -> Vector3:
	var f: Vector3 = r.global_transform.basis.x
	f = Vector3(f.x, 0, f.z)
	return f.normalized() if f.length_squared() > 1e-6 else Vector3.RIGHT
