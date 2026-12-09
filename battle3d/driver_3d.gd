# CPUの実行役（docs/design-3d.md「CPU操縦」）。機体1体ぶん。今の方針から目標地点を決め、経路探索の網で坂を通る道を引き、
# 道の次の点へ向かうハンドルとアクセルを出す。前に床がない（落ちたら負けの深さ）ならブレーキ、段差で詰まったらバックして抜け出す。
extends RefCounted

const StageBuilder := preload("res://battle3d/stage_builder.gd")

## 3Dで使える方針（今のバトルの方針 ＋ 高台を取る）
const INTENTS: Array[String] = [
	"charge", "flank", "keep_distance", "retreat", "push_to_pit", "go_repair", "circle", "hold", "take_high",
]

## BattleWorld（robots, rules, stage, data を読む）。循環して読み込まないよう型は Node3D にしておく
var world: Node3D
var index: int = 0
## 回り込み・周回・抜け出しで回る向き（1 か -1）
var side: float = 1.0
## 段差などで詰まって抜け出した回数（測る用）と、いま詰まっている時間
var stuck_count: int = 0
var stuck_t: float = 0.0
## 最後に出した目標地点（画面やテストで見る用）
var target: Vector3 = Vector3.ZERO
## 最後の drive で進もうとした水平の向き（長さ 1。止まるべきときは ZERO）。機敏な操作の暴走で、この向きへ加速なしで動かす
var move_dir: Vector3 = Vector3.ZERO

var _cfg: Dictionary = {}
var _path: PackedVector3Array = PackedVector3Array()
var _path_i: int = 0
var _path_target: Vector3 = Vector3.INF
var _repath_t: float = 0.0
var _unstuck_t: float = 0.0
var _high: Array[Dictionary] = []


func _init(battle_world: Node3D, robot_index: int) -> void:
	world = battle_world
	index = robot_index
	side = 1.0 if robot_index == 0 else -1.0
	_cfg = world.data.cfg["driver"]
	_high = StageBuilder.high_spots(world.stage, float(_cfg["high_min_top"]), float(_cfg["high_min_size"]))


func reset() -> void:
	stuck_count = 0
	stuck_t = 0.0
	_path = PackedVector3Array()
	_path_target = Vector3.INF
	_repath_t = 0.0
	_unstuck_t = 0.0


## 今の方針から、この刻みのハンドルとアクセルを決める。返す辞書：{ "steer": -1〜1, "throttle": -1〜1 }。
## intent_override を渡すと、その方針で走る（手動運転の機体を自動で走らせるとき。試走場の EXモードの暴走）
func drive(delta: float, intent_override: String = "") -> Dictionary:
	var me = world.robots[index]
	var en = world.robots[1 - index]
	if me.disabled or me.tilt() > 0.5:
		stuck_t = 0.0
		move_dir = Vector3.ZERO
		return {"steer": 0.0, "throttle": 0.0}  # 壊れた・ひっくり返っている間は何もしない
	if _unstuck_t > 0.0:
		_unstuck_t -= delta
		# 抜け出すためにバックする。後ろに床がなければ下がらない
		var back: Vector3 = -_flat(me.global_transform.basis.x).normalized()
		var behind_lethal: bool = _lethal_ahead(me, me.global_position, back, _flat(me.linear_velocity).length())
		move_dir = Vector3.ZERO if behind_lethal else back
		return {"steer": side, "throttle": 0.0 if behind_lethal else -0.8}

	var it: Dictionary = _cfg["intent"]
	var p: Vector3 = me.global_position
	var e: Vector3 = en.global_position
	var u: Vector3 = _flat(e - p)
	var d: float = u.length()
	u = u / d if d > 1e-6 else Vector3.RIGHT
	var perp := Vector3(-u.z, 0, u.x)

	var goal: Vector3 = e
	var aim: bool = false  # 向きだけを相手に合わせる（その場で）
	var throttle: float = 1.0
	var direct: bool = d < 4.0  # 相手が近いときは道を引かずにまっすぐ
	var intent: String = intent_override if intent_override != "" else world.rules[index].intent
	match intent:
		"charge":
			pass
		"flank":
			var ef: Vector3 = _flat(en.global_transform.basis.x).normalized()
			if rad_to_deg(ef.angle_to(_flat(p - e))) < float(it["flank_behind_deg"]):
				var ep := Vector3(-ef.z, 0, ef.x)
				goal = e + ep * side * float(it["flank_side"]) - ef * float(it["flank_back"])
				direct = false
		"keep_distance":
			var want: float = float(it["keep_distance"])
			var band: float = float(it["keep_distance_band"])
			if d < want - band:
				aim = true
				throttle = -1.0
			elif d <= want + band:
				aim = true
				throttle = 0.0
			else:
				direct = false
		"retreat", "go_repair":
			# 回復パックはまだないので、go_repair は retreat と同じ
			goal = _retreat_goal(p, u, perp, float(it["retreat_dist"]), float(it["wall_margin"]))
			direct = false
		"push_to_pit":
			var pit: Dictionary = world.nearest_drop(e)  # 穴の縁と、サドンデスで崩れた縁のうち近い方
			if not pit.is_empty():
				var dp: Vector3 = _flat(pit["point"] - e)
				if dp.length_squared() < 1e-4:
					dp = _flat(pit["center"] - e)
				dp = dp.normalized() if dp.length_squared() > 1e-6 else u
				var stand: Vector3 = e - dp * float(it["push_behind"])
				var lined: bool = u.dot(dp) > float(it["push_lined_dot"])
				if not lined and _flat(stand - p).length() > float(_cfg["arrive_dist"]) * 2.0:
					goal = stand
					direct = false
				else:
					goal = e + dp * 2.0  # 相手の向こう（穴の側）を狙って押し切る（遠いうちは道に沿って近づく）
		"circle":
			goal = e - u * float(it["circle_radius"]) + perp * side * float(it["circle_side"])
			direct = false
		"hold":
			aim = true
			throttle = 0.0
		"take_high":
			var spot: Dictionary = _nearest_high(p)
			if spot.is_empty():
				aim = true
				throttle = 0.0
			elif _on_spot(p, spot):
				aim = true  # 高台に着いたら、相手の方を向いて待つ
				throttle = 0.0
			else:
				goal = spot["top"]
				direct = false
		_:
			aim = true
			throttle = 0.0

	# サドンデス：崩れる（崩れた）所に行き先を置かない。自分がその外にいれば、まず内側へ戻る
	var keep: float = world.sudden_death.keep_half()
	if keep != INF:
		if maxf(absf(p.x), absf(p.z)) > keep:
			goal = Vector3(clampf(p.x, -keep, keep), p.y, clampf(p.z, -keep, keep))
			aim = false
			throttle = 1.0
			direct = false
		else:
			goal.x = clampf(goal.x, -keep, keep)
			goal.z = clampf(goal.z, -keep, keep)
	target = goal
	var dir: Vector3 = u
	if not aim:
		var to_goal: Vector3 = _flat(goal - p)
		if direct or to_goal.length() < float(_cfg["waypoint_reach"]) * 1.5:
			dir = to_goal
		else:
			dir = _path_dir(me, p, goal, delta)
			throttle = minf(throttle, _corner_throttle(me, p))
		if to_goal.length() < float(_cfg["arrive_dist"]) and intent != "charge" and intent != "push_to_pit":
			throttle = 0.0
	var fwd: Vector3 = _flat(me.global_transform.basis.x)
	var ang: float = 0.0
	if dir.length_squared() > 1e-6 and fwd.length_squared() > 1e-6:
		ang = fwd.normalized().signed_angle_to(dir.normalized(), Vector3.UP)  # 正なら左へ
	var steer: float = clampf(ang * float(_cfg["steer_gain"]), -1.0, 1.0)
	if throttle > 0.0 and absf(ang) > deg_to_rad(float(_cfg["sharp_turn_deg"])):
		throttle *= float(_cfg["sharp_turn_throttle"])

	# 進む向きに床がない（落ちたら負けの深さ）なら、方針に関係なく止まる。前へなら下がり、後ろへ（距離をとるなど）なら下がらない
	var speed: float = _flat(me.linear_velocity).length()
	if throttle > 0.0 and _lethal_ahead(me, p, fwd.normalized(), speed):
		throttle = -0.6
	elif throttle < 0.0 and _lethal_ahead(me, p, -fwd.normalized(), speed):
		throttle = 0.0

	# 踏んでいる（曲がろうとしている）のに、進まず向きも変わらない（段差や坂の側面に引っかかった）ときは、
	# バックしながら曲がって抜け出す
	var touching: bool = me.get_colliding_bodies().has(en)
	var trying: bool = throttle > 0.0 and (throttle > 0.5 or absf(steer) > 0.5)
	var turning: bool = absf(me.angular_velocity.dot(Vector3.UP)) >= deg_to_rad(float(_cfg["stuck_turn_deg"]))
	if trying and speed < float(_cfg["stuck_speed"]) and not turning and not touching:
		stuck_t += delta
		if stuck_t >= float(_cfg["stuck_sec"]):
			stuck_t = 0.0
			stuck_count += 1
			side = -side
			_unstuck_t = float(_cfg["unstuck_sec"])
			_repath_t = 0.0
	else:
		stuck_t = 0.0
	move_dir = Vector3.ZERO
	if throttle > 0.0 and dir.length_squared() > 1e-6 and not _lethal_ahead(me, p, dir.normalized(), speed):
		move_dir = dir.normalized()
	return {"steer": steer, "throttle": throttle}


## 道の次の点への向き。道は repath_sec ごとか、目標が repath_move 以上動いたら引き直す。道がなければまっすぐ
func _path_dir(me: Node3D, p: Vector3, goal: Vector3, delta: float) -> Vector3:
	_repath_t -= delta
	if _repath_t <= 0.0 or _path_target.distance_to(goal) > float(_cfg["repath_move"]):
		var map: RID = world.get_world_3d().navigation_map
		var lift := Vector3(0, me.rest_height(), 0)
		_path = NavigationServer3D.map_get_path(map, p - lift, goal - lift, true)
		_path_i = 1
		_path_target = goal
		_repath_t = float(_cfg["repath_sec"])
	if _path.size() < 2:
		return _flat(goal - p)
	var reach: float = float(_cfg["waypoint_reach"])
	# 道の点に近づいたか、通り過ぎたら（前の点からの向きで見て先にいる）、次の点へ。引き返さないように
	while _path_i < _path.size() - 1:
		var seg: Vector3 = _flat(_path[_path_i] - _path[_path_i - 1])
		var passed: bool = seg.length_squared() > 1e-6 and _flat(p - _path[_path_i]).dot(seg) > 0.0
		if _flat(_path[_path_i] - p).length() >= reach and not passed:
			break
		_path_i += 1
	return _flat(_path[_path_i] - p)


## 道の次の点で大きく曲がるなら、その点に着くまでに曲がれる速さまで落とすアクセル（落とさなくてよければ 1）
func _corner_throttle(me: Node3D, p: Vector3) -> float:
	if _path.size() < 2 or _path_i >= _path.size() - 1:
		return 1.0
	var inn: Vector3 = _flat(_path[_path_i] - p)
	var out: Vector3 = _flat(_path[_path_i + 1] - _path[_path_i])
	if inn.length_squared() < 1e-6 or out.length_squared() < 1e-6:
		return 1.0
	var turn: float = inn.angle_to(out)
	var max_speed: float = float(world.robot_cfg(index)["max_speed"])
	var corner_speed: float = maxf(float(_cfg["corner_min_speed"]), max_speed * cos(minf(turn, PI * 0.5)))
	var speed: float = _flat(me.linear_velocity).length()
	if speed <= corner_speed or inn.length() > speed * float(_cfg["corner_brake_sec"]):
		return 1.0
	return corner_speed / max_speed


## fwd の向きの先に床がないか（落ちたら負けの深さまで何もなければ true）
## 確かめる距離は lookahead ＋ 速さ × lookahead_per_speed ＋ 止まるまでに要る距離（速さ² ÷ 2 ÷ 加速の上限）。
## 加速板やブーストで速いときも、縁の手前で止まれるように
## 跳ね板：進む先に跳ね板があれば、そこから跳んだ先（今の速さで入ったときの着地点）にも床があるかを確かめる
func _lethal_ahead(me: Node3D, p: Vector3, fwd: Vector3, speed: float) -> bool:
	var brake: float = speed * speed / (2.0 * maxf(0.1, float(world.robot_cfg(index)["max_accel"])))
	var reach: float = float(_cfg["lookahead"]) + speed * float(_cfg["lookahead_per_speed"]) + brake
	var q: Vector3 = p + fwd * reach
	if _no_floor(me, q):
		return true
	# 進む先（自分の位置から q まで）に跳ね板があれば、跳んだ先も確かめる
	var ground: Vector3 = p - Vector3(0, me.rest_height(), 0)
	var tol: float = float(world.data.cfg["gimmicks"]["boost"]["height_tolerance"])
	var steps: int = maxi(1, int(ceil(reach / 1.0)))
	for k: int in range(1, steps + 1):
		var at: Vector3 = ground + fwd * (reach * float(k) / float(steps))
		if world.pad_under(at, tol) >= 0:
			var vel: Vector3 = fwd * maxf(speed, 0.1)
			return _no_floor(me, world.jump_landing(at, vel, fwd) + Vector3(0, me.rest_height(), 0))
	return false


## 点 q（機体の中心の高さ）の下に、落ちたら負けの深さまで床がないか。
## サドンデスの予告の間は、自分が安全な側にいれば、これから崩れる帯も床なしと見る（帯の中にいるときは逃げるのを止めない）
func _no_floor(me: Node3D, q: Vector3) -> bool:
	var warn: float = world.sudden_death.warn_half
	var p: Vector3 = me.global_position
	if warn != INF and maxf(absf(p.x), absf(p.z)) <= warn and maxf(absf(q.x), absf(q.z)) > warn:
		return true
	var from: Vector3 = q + Vector3.UP
	var to: Vector3 = q - Vector3.UP * (me.rest_height() + float(_cfg["lethal_drop"]))
	var space: PhysicsDirectSpaceState3D = world.get_world_3d().direct_space_state
	var hit: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, StageBuilder.LAYER_STAGE))
	return hit.is_empty()


## 相手から離れる先。壁際なら横へ流れる。網の上の一番近い点に寄せる
func _retreat_goal(p: Vector3, u: Vector3, perp: Vector3, back: float, margin: float) -> Vector3:
	var lim: float = minf(float(world.stage["half_size"]) - margin, world.sudden_death.keep_half())
	var g: Vector3 = p - u * back
	if absf(g.x) > lim or absf(g.z) > lim:
		g = p + perp * side * back
	g.x = clampf(g.x, -lim, lim)
	g.z = clampf(g.z, -lim, lim)
	var map: RID = world.get_world_3d().navigation_map
	if NavigationServer3D.map_get_iteration_id(map) > 0:
		var snapped: Vector3 = NavigationServer3D.map_get_closest_point(map, g)
		if snapped != Vector3.ZERO:
			g = snapped
	return g


func _nearest_high(p: Vector3) -> Dictionary:
	var best: Dictionary = {}
	var bd: float = INF
	for s: Dictionary in _high:
		var dd: float = _flat(s["top"] - p).length()
		if dd < bd:
			bd = dd
			best = s
	return best


## 高台の上にいるか（上面より上で、縁から少し内側）
func _on_spot(p: Vector3, spot: Dictionary) -> bool:
	var top: Vector3 = spot["top"]
	var half: Array = spot["half"]
	return p.y > top.y + 0.3 and absf(p.x - top.x) < float(half[0]) - 0.5 and absf(p.z - top.z) < float(half[1]) - 0.5


static func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0, v.z)
