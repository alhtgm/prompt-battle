# 本編の1試合を3D物理（battle_world.gd）で行うときの包み。試合の進行役（core/match_session.gd）と本編の画面が、
# 平面の計算（core/battle_sim.gd）と同じ名前（over / result / robots / log / now() / step() / run_to_end() など）で読めるようにする。
# 物理は世界（SubViewport の中の BattleWorld）が自分の刻みで進めるので、step() は何もしない。状態は読むだけで書き換えない。
extends RefCounted

const BattleWorld := preload("res://battle3d/battle_world.gd")

## 3Dの決着の理由を、今のバトルの呼び名にそろえる（ラウンド結果・実況・演出が読む）
const REASONS: Dictionary = {
	BattleWorld.REASON_FALL: "pit", BattleWorld.REASON_DESTROYED: "destroyed", BattleWorld.REASON_TIME: "time",
	BattleWorld.REASON_SELF_DESTRUCT: "self_destruct",
}


## 機体1体を、今のバトルの機体（core/battle_robot.gd）と同じ名前で読む
class RobotProxy:
	extends RefCounted
	var world: Node3D
	var index: int = 0
	var name: String = ""
	## 組み立て（core/build.gd）。演出がフレームの名前を出すのに使う
	var build: RefCounted = null
	var hp: float:
		get:
			return world.rules[index].hp
	var max_hp: float:
		get:
			return world.rules[index].max_hp
	var dealt: float:
		get:
			return world.rules[index].dealt
	var intent: String:
		get:
			return world.rules[index].intent
	var say: String:
		get:
			return world.rules[index].say
	## 落ちたか。決着したあとは決着の時点で決める（勝った側が決着のあとに勢いで落ちても、落ちた扱いにしない）
	var fell: bool:
		get:
			if world.over:
				var w: int = int(world.result.get("winner", -1))
				return str(world.result.get("reason", "")) == BattleWorld.REASON_FALL and (w < 0 or w != index)
			return world.has_fallen(index)
	var stun: float:
		get:
			return world.rules[index].stun_t
	var fuse: float:
		get:
			return world.rules[index].fuse_t
	var burn_t: float:
		get:
			return world.rules[index].burn_t
	var x: float:
		get:
			return world.robots[index].global_position.x
	var z: float:
		get:
			return world.robots[index].global_position.z

	func hp_ratio() -> float:
		return world.rules[index].hp_ratio()

	## 今の位置（演出と吹き出しの置き場所）
	func position() -> Vector3:
		return world.robots[index].global_position


## 試合の世界と、それを入れている SubViewport（画面はこの絵を映す）
var world: BattleWorld
var viewport: SubViewport
var robots: Array = []
## このバトルのステージ（stages3d.json の1つ）
var stage: Dictionary = {}
## 開発モード用の項目（本編の3Dでは使わない。画面が読むので置いておく）
var invincible: Array[bool] = [false, false]
var no_time_limit: bool = false

var over: bool:
	get:
		return world.over
## 決着（今のバトルの result と同じ形）。決着するまでは空
var result: Dictionary:
	get:
		return _result()
## 起きたこと（今のバトルの log と同じ形に直したもの。読むたびに増えた分を直す）
var log: Array[Dictionary]:
	get:
		_sync_log()
		return _log

var _log: Array[Dictionary] = []
var _log_read: int = 0


func _init(battle_world: BattleWorld, holder: SubViewport, names: Array, builds: Array) -> void:
	world = battle_world
	viewport = holder
	stage = world.stage
	for i: int in 2:
		var r := RobotProxy.new()
		r.world = world
		r.index = i
		r.name = str(names[i])
		r.build = builds[i]
		robots.append(r)


func now() -> float:
	return world.time


func time_left() -> float:
	return world.time_left()


## 物理は世界が自分で進めるので、ここでは何もしない（進行役が平面の計算と同じように呼ぶ）
func step() -> void:
	pass


## 「最後まで飛ばす」：物理を早回しせず、今の残りHPで時間切れと同じ決め方ですぐ決着させる
func run_to_end() -> Dictionary:
	world.end_by_time()
	return result


func _result() -> Dictionary:
	if not world.over:
		return {}
	var w: int = int(world.result.get("winner", -1))
	return {
		"winner": w,
		"reason": REASONS.get(str(world.result.get("reason", "")), "time"),
		"time": float(world.result.get("t", world.time)),
		"ticks": roundi(float(world.result.get("t", world.time)) * 60.0),
		"hp_ratio": [robots[0].hp_ratio(), robots[1].hp_ratio()],
		"dealt": [robots[0].dealt, robots[1].dealt],
		# ダメージ計算の「差」に使う：勝った側の機体の残りHPの割合（今のバトルと同じ）
		"margin": robots[w].hp_ratio() if w >= 0 else 0.0,
	}


## 世界の記録のうち、本編の画面が使うものを今のバトルの形に直して足す
func _sync_log() -> void:
	var src: Array[Dictionary] = world.log
	while _log_read < src.size():
		var e: Dictionary = src[_log_read]
		_log_read += 1
		match str(e.get("type", "")):
			"hit", "flip", "intent", "burn", "self_destruct":
				_log.append(e)
			"skill":
				var s: Dictionary = e.duplicate()
				s["skill"] = str(e.get("name", ""))
				_log.append(s)
			"fuse":
				var f: Dictionary = e.duplicate()
				f["skill"] = "自爆装置"
				_log.append(f)
			"over":
				var reason: String = REASONS.get(str(e.get("reason", "")), "time")
				if reason == "pit":
					for i: int in 2:
						if robots[i].fell:
							_log.append({"type": "fall", "t": float(e.get("t", 0.0)), "robot": i})
				_log.append({"type": "over", "t": float(e.get("t", 0.0)), "winner": int(e.get("winner", -1)), "reason": reason})
