# 3Dのバトルのスキル（docs/design-3d.md「スキル」）。ブースター・シールド・リペア・衝撃波・EMP・オーバークロック・自爆装置。
# 待ち時間・続く時間・倍率は data/parts.json（抽選するステータスは範囲の真ん中）と rules.json の battle3d.skills。
# 使いたいスキルは操縦士の答え（skill の番号）か手動運転（Space）で予約し、使えるようになった刻みで使う。
# 自爆装置だけは自分では使えず、HP が 0 になると導火線に火がつく（arm_fuse）。
extends RefCounted

const Data3D := preload("res://battle3d/data3d.gd")
const GameData := preload("res://core/game_data.gd")
const Observation3D := preload("res://battle3d/observation_3d.gd")

## 3Dで動くスキルの動き方
const SUPPORTED: Array[String] = ["booster", "shield", "repair", "shockwave", "emp", "overclock", "self_destruct"]
## 自爆装置の導火線が燃えている間の、操縦士の一言
const SELF_DESTRUCT_SAY: String = "道連れだ！"


## 機体に付けたスキル1つ
class Slot:
	var def: GameData.PartDef
	var cd: float = 0.0
	## 効果が続く残り時間
	var active_t: float = 0.0
	## 残りの使用回数。-1 は無制限
	var charges: int = -1
	## 抽選したステータス（本編のパーツの実物）。ないものは範囲の真ん中
	var stats: Dictionary = {}

	func stat(stat_name: String) -> float:
		return float(stats[stat_name]) if stats.has(stat_name) else Data3D.mid_stat(def, stat_name)

	func is_ready() -> bool:
		return cd <= 0.0 and active_t <= 0.0 and charges != 0 and def.behavior != "self_destruct"


## BattleWorld（robots, rules, data, damage(), log を使う）。循環して読み込まないよう型は Node3D にしておく
var world: Node3D
## 機体ごとのスキル
var slots: Array = [[], []]
## 機体ごとの、使いたいスキルの番号（-1 はなし）
var wanted: Array[int] = [-1, -1]


func _init(battle_world: Node3D) -> void:
	world = battle_world


## 3Dで動くスキルか（parts.json のスキルのID）
func supports(id: String) -> bool:
	var def: GameData.PartDef = world.data.skill_def(id)
	return def != null and SUPPORTED.has(def.behavior)


## 機体 i にスキルを付ける（parts.json のスキルのID）。3Dでまだ動かないスキルと、ないIDは付けずに返す
## stats は ids と同じ順の、抽選したステータスの辞書（本編のパーツの実物）。なければ範囲の真ん中
func set_skills(i: int, ids: Array, stats: Array = []) -> PackedStringArray:
	var skipped := PackedStringArray()
	var list: Array[Slot] = []
	for k: int in ids.size():
		var id: String = str(ids[k])
		if not supports(id):
			skipped.append(id)
			continue
		var s := Slot.new()
		s.def = world.data.skill_def(id)
		if k < stats.size() and stats[k] is Dictionary:
			s.stats = (stats[k] as Dictionary).duplicate()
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


## 使いたいスキルを予約する。index が -1 なら、付けている中で自分で使える最初のもの。使えるようになった刻みで使う
func request(i: int, index: int = -1) -> void:
	if index >= 0 and index < slots[i].size():
		if slots[i][index].def.behavior != "self_destruct":
			wanted[i] = index
		return
	for k: int in slots[i].size():
		if slots[i][k].def.behavior != "self_destruct":
			wanted[i] = k
			return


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


## そのスキルの効果が続いている間か（画面が見た目を出すのに使う）
func is_active(i: int, behavior: String) -> bool:
	if i < 0 or i >= slots.size():
		return false
	for s: Slot in slots[i]:
		if s.def.behavior == behavior and s.active_t > 0.0:
			return true
	return false


## ブースターが効いている間か（画面が炎を出すのに使う）
func boosting(i: int) -> bool:
	return is_active(i, "booster")


## 続いている効果の残りの割合（0〜1。なければ 0。シールドの消え際の見た目に使う）
func active_frac(i: int, behavior: String) -> float:
	for s: Slot in slots[i]:
		if s.def.behavior == behavior and s.active_t > 0.0:
			return s.active_t / maxf(0.001, s.def.get_fixed("duration_sec"))
	return 0.0


## i 番が受けるダメージにかける倍率（シールドで減る）
func taken_mult(i: int) -> float:
	var m: float = 1.0
	for s: Slot in slots[i]:
		if s.def.behavior == "shield" and s.active_t > 0.0:
			m *= 1.0 - clampf(s.stat("damage_cut"), 0.0, 1.0)
	return m


## i 番が与えるダメージにかける倍率（オーバークロックで増える）
func dealt_mult(i: int) -> float:
	var m: float = 1.0
	for s: Slot in slots[i]:
		if s.def.behavior == "overclock" and s.active_t > 0.0:
			m *= maxf(0.0, s.stat("damage_mult"))
	return m


## 自爆装置のスロット（なければ null）
func self_destruct_slot(i: int) -> Slot:
	for s: Slot in slots[i]:
		if s.def.behavior == "self_destruct":
			return s
	return null


## HP が 0 になったとき：自爆装置があれば導火線に火をつける。ついたら true
func arm_fuse(i: int) -> bool:
	var s: Slot = self_destruct_slot(i)
	var rr = world.rules[i]
	if s == null or s.charges == 0 or rr.fuse_t >= 0.0 or rr.self_destructed or world.has_fallen(i):
		return false
	if s.charges > 0:
		s.charges -= 1
	rr.fuse_t = maxf(0.01, s.def.get_fixed("fuse_sec"))
	rr.fuse_total = rr.fuse_t
	rr.stun_t = 0.0
	rr.burn_t = 0.0
	s.active_t = rr.fuse_t
	world.robots[i].disabled = false
	world.log.append({"type": "fuse", "t": world.time, "robot": i, "name": s.def.name})
	return true


func step(delta: float) -> void:
	for i: int in mini(slots.size(), world.robots.size()):
		var r = world.robots[i]
		var rr = world.rules[i]
		var speed_mult: float = 1.0
		var accel_mult: float = 1.0
		for s: Slot in slots[i]:
			if s.def.behavior == "self_destruct":
				continue  # 導火線は下で数える
			if s.active_t > 0.0:
				s.active_t = maxf(0.0, s.active_t - delta)
				if s.active_t <= 0.0:
					s.cd = s.def.get_fixed("cooldown_sec")  # 待ち時間は効果が切れてから数える
			else:
				s.cd = maxf(0.0, s.cd - delta)
		var w: int = wanted[i]
		var can_act: bool = not r.disabled and not Observation3D.is_flipped(r) and rr.stun_t <= 0.0 and rr.fuse_t < 0.0
		if w >= 0 and w < slots[i].size() and slots[i][w].is_ready() and can_act:
			_use(i, slots[i][w])
			wanted[i] = -1
		for s: Slot in slots[i]:
			if s.def.behavior == "booster" and s.active_t > 0.0:
				var cfg: Dictionary = world.data.cfg["skills"]["booster"]
				speed_mult = maxf(speed_mult, s.stat("speed_mult"))
				accel_mult = maxf(accel_mult, float(cfg["accel_mult"]))
		if rr.fuse_t >= 0.0:
			var sd: Slot = self_destruct_slot(i)
			speed_mult = maxf(speed_mult, sd.def.get_fixed("speed_mult", 1.0))
			accel_mult = maxf(accel_mult, float(world.data.cfg["skills"]["self_destruct"]["accel_mult"]))
			rr.intent = "charge"  # 導火線が燃えている間は相手へ突っ込む
			rr.say = SELF_DESTRUCT_SAY
			rr.fuse_t -= delta
			sd.active_t = maxf(0.0, rr.fuse_t)
			if rr.fuse_t <= 0.0 or world.time >= world.time_limit:
				_explode(i, sd)
		r.speed_mult = speed_mult
		r.accel_mult = accel_mult


func _use(i: int, s: Slot) -> void:
	var r = world.robots[i]
	var dur: float = s.def.get_fixed("duration_sec")
	if dur > 0.0:
		s.active_t = dur
	else:
		s.cd = s.def.get_fixed("cooldown_sec")  # すぐ終わるスキルは、使った瞬間から待つ
	if s.charges > 0:
		s.charges -= 1
	var e: Dictionary = {"type": "skill", "t": world.time, "robot": i, "behavior": s.def.behavior, "name": s.def.name,
		"pos": r.global_position}
	match s.def.behavior:
		"booster":
			# 使った瞬間に前へ蹴り出す（上から見た前の向き）
			var f: Vector3 = _flat(r.global_transform.basis.x)
			if f.length_squared() > 1e-4:
				r.linear_velocity += f.normalized() * float(world.data.cfg["skills"]["booster"]["kick_speed"])
		"repair":
			var rr = world.rules[i]
			var before: float = rr.hp
			rr.hp = minf(rr.max_hp, rr.hp + s.stat("heal"))
			e["heal"] = rr.hp - before
		"shockwave":
			var cfg: Dictionary = world.data.cfg["skills"]["shockwave"]
			var en_i: int = _enemy_in_range(i, s.def.get_fixed("range"), float(cfg["enemy_radius"]))
			e["range"] = s.def.get_fixed("range") + r.size.x * 0.5
			e["hit"] = en_i >= 0
			if en_i >= 0:
				var en = world.robots[en_i]
				var out: Vector3 = _flat(en.global_position - r.global_position)
				out = out.normalized() if out.length_squared() > 1e-4 else _flat(r.global_transform.basis.x).normalized()
				en.linear_velocity += out * s.stat("knockback") / maxf(0.01, en.mass) \
					+ Vector3.UP * float(cfg["pop"])
				world.rules[en_i].trigger = "吹き飛ばされた"
		"emp":
			var cfg: Dictionary = world.data.cfg["skills"]["emp"]
			var en_i: int = _enemy_in_range(i, s.def.get_fixed("range"), float(cfg["enemy_radius"]))
			e["range"] = s.def.get_fixed("range") + r.size.x * 0.5
			e["hit"] = en_i >= 0
			if en_i >= 0:
				var er = world.rules[en_i]
				er.stun_t = maxf(er.stun_t, s.stat("stun_sec"))
				er.trigger = "動けなくされた"
				er.notes.append("EMPで停止")
	world.log.append(e)


## 爆発する。範囲内の相手に大きなダメージと吹き飛ばし。自爆した機体は壊れる
func _explode(i: int, s: Slot) -> void:
	var r = world.rules[i]
	var me = world.robots[i]
	var cfg: Dictionary = world.data.cfg["skills"]["self_destruct"]
	r.fuse_t = -1.0
	r.self_destructed = true
	r.hp = 0.0
	s.active_t = 0.0
	var reach: float = s.def.get_fixed("range")
	var en_i: int = _enemy_in_range(i, reach, float(cfg["enemy_radius"]), true)
	var dmg: float = 0.0
	if en_i >= 0:
		var en = world.robots[en_i]
		world.blasting = true
		dmg = world.damage(en_i, i, s.stat("blast_damage"), me.global_position, s.def.name)
		world.blasting = false
		var out: Vector3 = _flat(en.global_position - me.global_position)
		out = out.normalized() if out.length_squared() > 1e-4 else Vector3.RIGHT
		en.linear_velocity += out * s.def.get_fixed("knockback") / maxf(0.01, en.mass) + Vector3.UP * float(cfg["pop"])
	world.log.append({"type": "self_destruct", "t": world.time, "robot": i, "hit": en_i >= 0, "damage": dmg,
		"range": reach + me.size.x * 0.5, "pos": me.global_position})


## 相手が自分の周り range（＋自分の半分の長さ＋enemy_radius）以内にいれば相手の番号、いなければ -1。
## 落ちた相手と、ignore_fuse でなければ導火線の燃えている相手は数えない
func _enemy_in_range(i: int, reach: float, enemy_radius: float, ignore_fuse: bool = false) -> int:
	if world.robots.size() < 2:
		return -1
	var en_i: int = 1 - i
	var me = world.robots[i]
	var en = world.robots[en_i]
	if world.has_fallen(en_i) or (not ignore_fuse and world.rules[en_i].fuse_t >= 0.0):
		return -1
	var d: float = me.global_position.distance_to(en.global_position)
	return en_i if d <= reach + me.size.x * 0.5 + enemy_radius else -1


static func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0, v.z)
