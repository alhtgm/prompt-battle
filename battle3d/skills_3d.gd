# 3Dのバトルのスキル（docs/design-3d.md「スキル」）。今はブースターだけ。
# 待ち時間・続く時間・倍率は data/parts.json（抽選するステータスは範囲の真ん中）と rules.json の battle3d.skills。
# 使いたいスキルは操縦士の答え（skill の番号）か手動運転（Space）で予約し、使えるようになった刻みで使う。
extends RefCounted

const Data3D := preload("res://battle3d/data3d.gd")
const GameData := preload("res://core/game_data.gd")
const Observation3D := preload("res://battle3d/observation_3d.gd")

## 3Dで動くスキルの動き方
const SUPPORTED: Array[String] = ["booster"]


## 機体に付けたスキル1つ
class Slot:
	var def: GameData.PartDef
	var cd: float = 0.0
	## 効果が続く残り時間
	var active_t: float = 0.0
	## 残りの使用回数。-1 は無制限
	var charges: int = -1

	func is_ready() -> bool:
		return cd <= 0.0 and active_t <= 0.0 and charges != 0


## BattleWorld（robots, rules, data, log を使う）。循環して読み込まないよう型は Node3D にしておく
var world: Node3D
## 機体ごとのスキル
var slots: Array = [[], []]
## 機体ごとの、使いたいスキルの番号（-1 はなし）
var wanted: Array[int] = [-1, -1]


func _init(battle_world: Node3D) -> void:
	world = battle_world


## 機体 i にスキルを付ける（parts.json のスキルのID）。3Dでまだ動かないスキルと、ないIDは付けずに返す
func set_skills(i: int, ids: Array) -> PackedStringArray:
	var skipped := PackedStringArray()
	var list: Array[Slot] = []
	for id: Variant in ids:
		var def: GameData.PartDef = world.data.skill_def(str(id))
		if def == null or not SUPPORTED.has(def.behavior):
			skipped.append(str(id))
			continue
		var s := Slot.new()
		s.def = def
		list.append(s)
	slots[i] = list
	reset_robot(i)
	return skipped


func reset() -> void:
	for i: int in slots.size():
		reset_robot(i)


func reset_robot(i: int) -> void:
	wanted[i] = -1
	for s: Slot in slots[i]:
		s.cd = 0.0
		s.active_t = 0.0
		var c: float = s.def.get_fixed("charges")
		s.charges = int(c) if c > 0.0 else -1
	if i < world.robots.size():
		world.robots[i].speed_mult = 1.0
		world.robots[i].accel_mult = 1.0


## 使いたいスキルを予約する。index が -1 なら、付けている中で最初のもの。使えるようになった刻みで使う
func request(i: int, index: int = -1) -> void:
	if slots[i].is_empty():
		return
	wanted[i] = index if index >= 0 and index < slots[i].size() else 0


## 戦況の me.skills の形（今のバトルと同じ）
func observation(i: int) -> Array:
	var out: Array = []
	for s: Slot in slots[i]:
		out.append({"name": s.def.name, "behavior": s.def.behavior, "ready": s.is_ready()})
	return out


## 操縦士に渡す機体の説明の skills の形
func summary(i: int) -> Array:
	var out: Array = []
	for s: Slot in slots[i]:
		out.append({"name": s.def.name, "behavior": s.def.behavior})
	return out


## ブースターが効いている間か（画面が炎を出すのに使う）
func boosting(i: int) -> bool:
	for s: Slot in slots[i]:
		if s.def.behavior == "booster" and s.active_t > 0.0:
			return true
	return false


func step(delta: float) -> void:
	for i: int in mini(slots.size(), world.robots.size()):
		var r = world.robots[i]
		var speed_mult: float = 1.0
		var accel_mult: float = 1.0
		for s: Slot in slots[i]:
			if s.active_t > 0.0:
				s.active_t = maxf(0.0, s.active_t - delta)
				if s.active_t <= 0.0:
					s.cd = s.def.get_fixed("cooldown_sec")  # 待ち時間は効果が切れてから数える
			else:
				s.cd = maxf(0.0, s.cd - delta)
		var w: int = wanted[i]
		if w >= 0 and slots[i][w].is_ready() and not r.disabled and not Observation3D.is_flipped(r):
			_use(i, slots[i][w])
			wanted[i] = -1
		for s: Slot in slots[i]:
			if s.def.behavior == "booster" and s.active_t > 0.0:
				var cfg: Dictionary = world.data.cfg["skills"]["booster"]
				speed_mult = maxf(speed_mult, Data3D.mid_stat(s.def, "speed_mult"))
				accel_mult = maxf(accel_mult, float(cfg["accel_mult"]))
		r.speed_mult = speed_mult
		r.accel_mult = accel_mult


func _use(i: int, s: Slot) -> void:
	var r = world.robots[i]
	s.active_t = s.def.get_fixed("duration_sec")
	if s.charges > 0:
		s.charges -= 1
	match s.def.behavior:
		"booster":
			# 使った瞬間に前へ蹴り出す（上から見た前の向き）
			var f: Vector3 = r.global_transform.basis.x
			f = Vector3(f.x, 0, f.z)
			if f.length_squared() > 1e-4:
				r.linear_velocity += f.normalized() * float(world.data.cfg["skills"]["booster"]["kick_speed"])
	world.log.append({"type": "skill", "t": world.time, "robot": i, "behavior": s.def.behavior, "name": s.def.name})
