# 3Dのバトルの武器（docs/design-3d.md「武器とダメージ」）。段階4はリフターとロケット（撃つ武器）、あとでハンマーを足した。
# 武器はすべて機体の前に付く。数値は data/parts.json（抽選するステータスは範囲の真ん中）と rules.json の battle3d.weapons。
extends RefCounted

const Data3D := preload("res://battle3d/data3d.gd")
const GameData := preload("res://core/game_data.gd")
const StageBuilder := preload("res://battle3d/stage_builder.gd")
const Observation3D := preload("res://battle3d/observation_3d.gd")

## 3Dで動く武器の動き方
const SUPPORTED: Array[String] = ["lift", "shoot", "strike"]
## 叩く武器（strike）のうち、3Dで動くもの。今はハンマーだけ（スパイクはまだ）
const STRIKE_READY: Array[String] = ["weapon_hammer"]


## 機体に付けた武器1つ
class Slot:
	var def: GameData.PartDef
	var damage: float = 0.0
	var knockback: float = 0.0
	var cd: float = 0.0
	## 残りの弾。-1 は弾を使わない武器
	var ammo: int = -1
	## ハンマー：振り上げてから振り下ろすまでの残りの秒数。負なら振っていない
	var swing: float = -1.0


## 飛んでいる弾（ロケット）
class Rocket:
	var id: int = 0
	var owner: int = 0
	var pos: Vector3 = Vector3.ZERO
	var vel: Vector3 = Vector3.ZERO
	var damage: float = 0.0
	var knockback: float = 0.0
	var life: float = 0.0
	var label: String = ""


## BattleWorld（robots, rules, data, damage(), log を使う）。循環して読み込まないよう型は Node3D にしておく
var world: Node3D
## 機体ごとの武器
var slots: Array = [[], []]
var rockets: Array[Rocket] = []
var _next_id: int = 1


func _init(battle_world: Node3D) -> void:
	world = battle_world


## 機体 i に武器を付ける（parts.json の武器のID）。3Dでまだ動かない武器と、ないIDは付けずに返す
func set_weapons(i: int, ids: Array) -> PackedStringArray:
	var skipped := PackedStringArray()
	var list: Array[Slot] = []
	for id: Variant in ids:
		var def: GameData.PartDef = world.data.weapon_def(str(id))
		if def == null or not SUPPORTED.has(def.behavior) or (def.behavior == "strike" and not STRIKE_READY.has(def.id)):
			skipped.append(str(id))
			continue
		var s := Slot.new()
		s.def = def
		s.damage = Data3D.mid_stat(def, "damage")
		s.knockback = Data3D.mid_stat(def, "knockback")
		list.append(s)
	slots[i] = list
	reset_robot(i)
	return skipped


## 試合の始めに戻す（待ち時間と弾を満タンに、飛んでいる弾を消す）
func reset() -> void:
	rockets.clear()
	for i: int in slots.size():
		reset_robot(i)


func reset_robot(i: int) -> void:
	for s: Slot in slots[i]:
		s.cd = 0.0
		s.swing = -1.0
		s.ammo = int(s.def.get_fixed("ammo")) if s.def.behavior == "shoot" else -1


## 撃つ武器の残りの弾の合計。撃つ武器がなければ null（戦況の me.ammo と同じ形）
func ammo_total(i: int) -> Variant:
	var total: int = 0
	var any: bool = false
	for s: Slot in slots[i]:
		if s.ammo >= 0:
			any = true
			total += s.ammo
	return total if any else null


## 操縦士に渡す武器の説明（今のバトルの build_summary と同じ形）
func summary(i: int) -> Array:
	var out: Array = []
	for s: Slot in slots[i]:
		out.append({"name": s.def.name, "behavior": s.def.behavior, "damage": s.damage, "knockback": s.knockback})
	return out


func step(delta: float) -> void:
	for i: int in slots.size():
		for s: Slot in slots[i]:
			s.cd = maxf(0.0, s.cd - delta)
			# 振り上げたハンマーは、時間が来たら振り下ろす
			if s.swing >= 0.0:
				s.swing -= delta
				if s.swing < 0.0 and i < world.robots.size():
					_hammer_down(i, s)
	for i: int in mini(slots.size(), world.robots.size()):
		_fire(i)
	_update_rockets(delta)


# ---- 撃つ・持ち上げる ----

func _fire(i: int) -> void:
	if world.robots.size() < 2:
		return
	var me = world.robots[i]
	var en = world.robots[1 - i]
	if me.disabled or Observation3D.is_flipped(me) or world.has_fallen(i) or world.has_fallen(1 - i):
		return
	# 相手の位置を自分の向きで見る（+x が前、+y が上）
	var local: Vector3 = me.global_transform.affine_inverse() * en.global_position
	var flat_d: float = Vector2(local.x, local.z).length()
	var rel_deg: float = rad_to_deg(absf(atan2(local.z, local.x)))
	for s: Slot in slots[i]:
		if s.cd > 0.0 or rel_deg > s.def.get_fixed("arc_deg") * 0.5:
			continue
		match s.def.behavior:
			"lift":
				_try_lift(i, s, flat_d, en.global_position.y - me.global_position.y)
			"shoot":
				if s.ammo > 0 and flat_d <= s.def.get_fixed("range"):
					_try_shoot(i, s)
			"strike":
				if s.swing < 0.0 and _hammer_reaches(i, s):
					_hammer_up(i, s)


## リフター：届く所に同じ高さの相手がいたら、浮かせて、遠ざかる向きへ倒す（ひっくり返るかは物理しだい）
func _try_lift(i: int, s: Slot, flat_d: float, height_diff: float) -> void:
	var cfg: Dictionary = world.data.cfg["weapons"]["lift"]
	var me = world.robots[i]
	var en = world.robots[1 - i]
	var reach: float = me.size.x * 0.5 + float(cfg["enemy_radius"]) + s.def.get_fixed("reach")
	if flat_d > reach or absf(height_diff) > float(cfg["max_height_diff"]) or Observation3D.is_flipped(en):
		return
	s.cd = s.def.get_fixed("cooldown_sec")
	var away: Vector3 = _flat(me.global_transform.basis.x).normalized()
	var dmg: float = world.damage(1 - i, i, s.damage, me.global_position, s.def.name)
	en.linear_velocity += Vector3.UP * float(cfg["up_speed"]) + away * s.knockback / maxf(0.01, en.mass)
	en.angular_velocity += Vector3.UP.cross(away) * float(cfg["spin"])
	world.log.append({"type": "lift", "t": world.time, "robot": i, "target": 1 - i, "damage": dmg,
		"pos": en.global_position})


## ハンマー：相手が前の扇・届く距離・高さの差の中にいて、ひっくり返っていないか
func _hammer_reaches(i: int, s: Slot) -> bool:
	var cfg: Dictionary = world.data.cfg["weapons"]["hammer"]
	var me = world.robots[i]
	var en = world.robots[1 - i]
	if me.disabled or Observation3D.is_flipped(me) or world.has_fallen(i) or world.has_fallen(1 - i):
		return false
	var local: Vector3 = me.global_transform.affine_inverse() * en.global_position
	var flat_d: float = Vector2(local.x, local.z).length()
	var rel_deg: float = rad_to_deg(absf(atan2(local.z, local.x)))
	var reach: float = me.size.x * 0.5 + float(cfg["enemy_radius"]) + s.def.get_fixed("reach")
	return flat_d <= reach and rel_deg <= s.def.get_fixed("arc_deg") * 0.5 \
		and absf(en.global_position.y - me.global_position.y) <= float(cfg["max_height_diff"])


## ハンマー：振り上げる（windup_sec 後に振り下ろす）。待ち時間はここから数える
func _hammer_up(i: int, s: Slot) -> void:
	s.swing = float(world.data.cfg["weapons"]["hammer"]["windup_sec"])
	s.cd = s.def.get_fixed("cooldown_sec")
	world.log.append({"type": "swing", "t": world.time, "robot": i, "weapon": s.def.name, "windup": s.swing})


## ハンマー：振り下ろす。まだ届く所にいれば、ダメージと、押さえつけ（横の速さを消して下へ叩きつける）。離れていれば空振り
func _hammer_down(i: int, s: Slot) -> void:
	if world.robots.size() < 2:
		return
	var cfg: Dictionary = world.data.cfg["weapons"]["hammer"]
	var me = world.robots[i]
	var en = world.robots[1 - i]
	var hit: bool = _hammer_reaches(i, s) and not world.over
	var dmg: float = 0.0
	if hit:
		dmg = world.damage(1 - i, i, s.damage, me.global_position, s.def.name)
		var fwd: Vector3 = _flat(me.global_transform.basis.x).normalized()
		var v: Vector3 = en.linear_velocity
		var keep: float = 1.0 - clampf(float(cfg["pin"]), 0.0, 1.0)
		v = Vector3(v.x * keep, minf(v.y, -float(cfg["slam_speed"])), v.z * keep) + fwd * s.knockback / maxf(0.01, en.mass)
		en.linear_velocity = v
		en.angular_velocity *= keep
	world.log.append({"type": "strike", "t": world.time, "robot": i, "target": 1 - i, "weapon": s.def.name, "hit": hit,
		"damage": dmg, "pos": en.global_position if hit else me.global_position + _flat(me.global_transform.basis.x).normalized() * (me.size.x * 0.5 + s.def.get_fixed("reach"))})


## 撃つ武器：相手に届く打ち出しの角度（低い方）を求めて撃つ。届かなければ撃たない
func _try_shoot(i: int, s: Slot) -> void:
	var cfg: Dictionary = world.data.cfg["weapons"]["rocket"]
	var me = world.robots[i]
	var en = world.robots[1 - i]
	var fwd: Vector3 = _flat(me.global_transform.basis.x).normalized()
	var muzzle: Vector3 = me.global_position + fwd * (me.size.x * 0.5 + float(cfg["muzzle_forward"])) \
		+ Vector3.UP * float(cfg["muzzle_up"])
	var to_en: Vector3 = en.global_position - muzzle
	var x: float = _flat(to_en).dot(fwd)  # 前に向けて撃つので、前の向きの距離で狙う
	var speed: float = s.def.get_fixed("projectile_speed")
	var g: float = gravity()
	var elev: Variant = launch_angle(x, to_en.y, speed, g)
	if elev == null or float(elev) > deg_to_rad(float(cfg["max_elevation_deg"])):
		return
	s.cd = s.def.get_fixed("cooldown_sec")
	s.ammo -= 1
	var r := Rocket.new()
	r.id = _next_id
	_next_id += 1
	r.owner = i
	r.pos = muzzle
	r.vel = (fwd * cos(float(elev)) + Vector3.UP * sin(float(elev))) * speed
	r.damage = s.damage
	r.knockback = s.knockback
	r.life = s.def.get_fixed("range") / maxf(0.01, speed) * 2.0
	r.label = s.def.name
	rockets.append(r)
	world.log.append({"type": "shot", "t": world.time, "robot": i, "weapon": s.def.name, "id": r.id})
	if s.ammo == 0:
		var rr = world.rules[i]
		rr.trigger = "弾切れ"
		rr.notes.append("弾切れ:%s" % s.def.name)


## 弾にかかる重力
func gravity() -> float:
	return float(world.data.cfg["gravity"]) * float(world.data.cfg["weapons"]["rocket"]["gravity_scale"])


## 速さ speed で撃って、前へ x・上へ y の点に届く打ち出しの角度（ラジアン、低い方）。届かなければ null
static func launch_angle(x: float, y: float, speed: float, g: float) -> Variant:
	if x <= 0.0 or speed <= 0.0:
		return null
	if g <= 1e-6:
		return atan2(y, x)
	var v2: float = speed * speed
	var disc: float = v2 * v2 - g * (g * x * x + 2.0 * y * v2)
	if disc < 0.0:
		return null
	return atan2(v2 - sqrt(disc), g * x)


# ---- 飛んでいる弾 ----

func _update_rockets(delta: float) -> void:
	var cfg: Dictionary = world.data.cfg["weapons"]["rocket"]
	var g: float = gravity()
	var space: PhysicsDirectSpaceState3D = world.get_world_3d().direct_space_state
	for k: int in range(rockets.size() - 1, -1, -1):
		var r: Rocket = rockets[k]
		var prev: Vector3 = r.pos
		r.vel.y -= g * delta
		r.pos += r.vel * delta
		r.life -= delta
		var target = world.robots[1 - r.owner] if world.robots.size() > 1 else null
		var at: Variant = null
		var direct: bool = false
		if target != null:
			var c: Vector3 = Geometry3D.get_closest_point_to_segment(target.global_position, prev, r.pos)
			if c.distance_to(target.global_position) <= float(cfg["hit_radius"]):
				at = c
				direct = true
		if at == null:
			var hit: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(prev, r.pos, StageBuilder.LAYER_STAGE))
			if not hit.is_empty():
				at = hit["position"]
		if at != null:
			_explode(r, at, direct)
			rockets.remove_at(k)
		elif r.life <= 0.0 or r.pos.y < float(world.data.cfg["fall_y"]):
			rockets.remove_at(k)


## 爆発：相手が splash_radius 以内なら、近いほど強くダメージと吹き飛ばし（hit_radius 以内は全部）
func _explode(r: Rocket, at: Vector3, direct: bool) -> void:
	var cfg: Dictionary = world.data.cfg["weapons"]["rocket"]
	var dmg: float = 0.0
	if world.robots.size() > 1:
		var en = world.robots[1 - r.owner]
		var d: float = at.distance_to(en.global_position)
		var hit_r: float = float(cfg["hit_radius"])
		var splash: float = float(cfg["splash_radius"])
		var f: float = 1.0 if d <= hit_r else clampf(1.0 - (d - hit_r) / maxf(0.01, splash - hit_r), 0.0, 1.0)
		if f > 0.0:
			dmg = world.damage(1 - r.owner, r.owner, r.damage * f, at, r.label)
			var push: Vector3 = _flat(en.global_position - at)
			push = push.normalized() if push.length_squared() > 1e-4 else _flat(r.vel).normalized()
			en.linear_velocity += (push * r.knockback / maxf(0.01, en.mass) + Vector3.UP * float(cfg["pop"])) * f
	world.log.append({"type": "explode", "t": world.time, "robot": r.owner, "id": r.id, "pos": at, "direct": direct,
		"damage": dmg})


static func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0, v.z)
