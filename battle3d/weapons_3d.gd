# 3Dのバトルの武器（docs/design-3d.md「武器とダメージ」）。リフター・撃つ武器（ロケット・機関銃）・削る武器（ドリル・ノコギリ）・
# 突く武器（スパイク）・バンパー・火炎放射器と、火傷。ハンマーと銛は別のブランチで作るので、ここでは動かさない。
# 武器はすべて機体の前に付く。数値は data/parts.json（抽選するステータスは範囲の真ん中）と rules.json の battle3d.weapons。
extends RefCounted

const Data3D := preload("res://battle3d/data3d.gd")
const GameData := preload("res://core/game_data.gd")
const StageBuilder := preload("res://battle3d/stage_builder.gd")
const Observation3D := preload("res://battle3d/observation_3d.gd")

## 3Dで動く武器の動き方
const SUPPORTED: Array[String] = ["lift", "shoot", "grind", "strike", "ram", "flame"]
## 動き方は動いても、別のブランチ（feature/3d-hammer）で専用の動きを作っているので、ここでは付けない武器
const LEFT_TO_OTHER_BRANCHES: Array[String] = ["weapon_hammer"]


## 機体に付けた武器1つ
class Slot:
	var def: GameData.PartDef
	var damage: float = 0.0
	var knockback: float = 0.0
	var cd: float = 0.0
	## 残りの弾。-1 は弾を使わない武器
	var ammo: int = -1
	## 火炎放射器の残りの燃料（秒）
	var fuel: float = 0.0


## 飛んでいる弾（ロケット・機関銃の弾）
class Rocket:
	var id: int = 0
	var owner: int = 0
	var pos: Vector3 = Vector3.ZERO
	var vel: Vector3 = Vector3.ZERO
	var damage: float = 0.0
	var knockback: float = 0.0
	var life: float = 0.0
	var label: String = ""
	## rules.json の battle3d.weapons の、この弾の数値の名前（"rocket" か "mg"）。画面が見た目を選ぶのにも使う
	var kind: String = "rocket"


## BattleWorld（robots, rules, data, rng, damage(), log を使う）。循環して読み込まないよう型は Node3D にしておく
var world: Node3D
## 機体ごとの武器
var slots: Array = [[], []]
var rockets: Array[Rocket] = []
## この刻みに、削る武器が相手に当たっているか・火炎放射器を出しているか（画面が火花と炎を出すのに使う）
var grinding: Array[bool] = [false, false]
var flaming: Array[bool] = [false, false]
var _next_id: int = 1


func _init(battle_world: Node3D) -> void:
	world = battle_world


## 3Dで動く武器か（parts.json の武器のID）
func supports(id: String) -> bool:
	var def: GameData.PartDef = world.data.weapon_def(id)
	return def != null and SUPPORTED.has(def.behavior) and not LEFT_TO_OTHER_BRANCHES.has(def.id)


## 機体 i に武器を付ける（parts.json の武器のID）。3Dでまだ動かない武器と、ないIDは付けずに返す。
## stats は ids と同じ順の、抽選したステータス（{"damage", "knockback"}。本編のパーツの実物）。なければ範囲の真ん中
func set_weapons(i: int, ids: Array, stats: Array = []) -> PackedStringArray:
	var skipped := PackedStringArray()
	var list: Array[Slot] = []
	for k: int in ids.size():
		var id: String = str(ids[k])
		if not supports(id):
			skipped.append(id)
			continue
		var def: GameData.PartDef = world.data.weapon_def(id)
		var st: Dictionary = stats[k] if k < stats.size() and stats[k] is Dictionary else {}
		var s := Slot.new()
		s.def = def
		s.damage = float(st.get("damage", Data3D.mid_stat(def, "damage")))
		s.knockback = float(st.get("knockback", Data3D.mid_stat(def, "knockback")))
		list.append(s)
	slots[i] = list
	reset_robot(i)
	return skipped


## 試合の始めに戻す（待ち時間と弾と燃料を満タンに、飛んでいる弾を消す）
func reset() -> void:
	rockets.clear()
	for i: int in slots.size():
		reset_robot(i)


func reset_robot(i: int) -> void:
	grinding[i] = false
	flaming[i] = false
	for s: Slot in slots[i]:
		s.cd = 0.0
		s.ammo = int(s.def.get_fixed("ammo")) if s.def.behavior == "shoot" else -1
		s.fuel = s.def.get_fixed("fuel_sec")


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


## i 番が付けている火炎放射器（なければ null。画面が炎の届く距離を読むのに使う）
func flame_slot(i: int) -> Slot:
	for s: Slot in slots[i]:
		if s.def.behavior == "flame":
			return s
	return null


func step(delta: float) -> void:
	for i: int in slots.size():
		grinding[i] = false
		flaming[i] = false
		for s: Slot in slots[i]:
			s.cd = maxf(0.0, s.cd - delta)
	for i: int in mini(slots.size(), world.robots.size()):
		_fire(i, delta)
		for s: Slot in slots[i]:
			if s.def.behavior == "flame" and not flaming[i]:
				_refill(s, delta)
	_update_rockets(delta)
	for i: int in mini(2, world.robots.size()):
		_burn(i, delta)


# ---- 使う ----

func _fire(i: int, delta: float) -> void:
	if world.robots.size() < 2:
		return
	var me = world.robots[i]
	var en = world.robots[1 - i]
	var rr = world.rules[i]
	if me.disabled or rr.stun_t > 0.0 or rr.self_destructed or Observation3D.is_flipped(me) \
			or world.has_fallen(i) or world.has_fallen(1 - i) or world.rules[1 - i].self_destructed:
		return
	# 相手の位置を自分の向きで見る（+x が前、+y が上）
	var local: Vector3 = me.global_transform.affine_inverse() * en.global_position
	var flat_d: float = Vector2(local.x, local.z).length()
	var rel_deg: float = rad_to_deg(absf(atan2(local.z, local.x)))
	var height_diff: float = en.global_position.y - me.global_position.y
	for s: Slot in slots[i]:
		if rel_deg > s.def.get_fixed("arc_deg") * 0.5:
			continue
		match s.def.behavior:
			"lift":
				if s.cd <= 0.0:
					_try_lift(i, s, flat_d, height_diff)
			"shoot":
				if s.cd <= 0.0 and s.ammo > 0 and flat_d <= s.def.get_fixed("range"):
					_try_shoot(i, s)
			"grind":
				if _touch(i, s.def.get_fixed("reach"), flat_d, height_diff):
					grinding[i] = true
					world.damage(1 - i, i, s.damage * delta, me.global_position, s.def.name)
					en.linear_velocity += _away(me, en) * s.knockback * delta / maxf(0.01, en.mass)
			"strike":
				if s.cd <= 0.0 and _touch(i, s.def.get_fixed("reach"), flat_d, height_diff):
					s.cd = s.def.get_fixed("cooldown_sec")
					_hit(i, s, s.damage, float(world.data.cfg["weapons"]["strike"]["pop"]), "strike")
			"ram":
				var n: Vector3 = _away(me, en)
				var closing: float = (me.linear_velocity - en.linear_velocity).dot(n)
				var need: float = maxf(0.01, s.def.get_fixed("min_speed"))
				if s.cd <= 0.0 and closing >= need and _touch(i, s.def.get_fixed("reach"), flat_d, height_diff):
					s.cd = s.def.get_fixed("cooldown_sec")
					_hit(i, s, s.damage * clampf(closing / need, 1.0, 2.0), float(world.data.cfg["weapons"]["ram"]["pop"]),
						"bumper")
			"flame":
				if s.cd <= 0.0 and s.fuel > 0.0 and world.rules[1 - i].fuse_t < 0.0 \
						and _touch(i, s.def.get_fixed("range"), flat_d, height_diff):
					_flame(i, s, delta)


## 相手がぶつける武器の届く所（機体の前の端から reach、相手の大きさ enemy_radius を足す）にいて、高さが近いか
func _touch(i: int, reach: float, flat_d: float, height_diff: float) -> bool:
	var cfg: Dictionary = world.data.cfg["weapons"]["melee"]
	var me = world.robots[i]
	return flat_d <= me.size.x * 0.5 + float(cfg["enemy_radius"]) + reach \
		and absf(height_diff) <= float(cfg["max_height_diff"])


## 一度だけ当てる（スパイク・バンパー）：ダメージ、遠ざかる向きへ突き飛ばし、上へ pop
func _hit(i: int, s: Slot, amount: float, pop: float, kind: String) -> void:
	var me = world.robots[i]
	var en = world.robots[1 - i]
	var away: Vector3 = _away(me, en)
	var dmg: float = world.damage(1 - i, i, amount, me.global_position, s.def.name)
	en.linear_velocity += away * s.knockback / maxf(0.01, en.mass) + Vector3.UP * pop
	world.log.append({"type": kind, "t": world.time, "robot": i, "target": 1 - i, "damage": dmg,
		"pos": en.global_position - away * (en.size.x * 0.4), "weapon": s.def.name})


## 火炎放射器：燃料を使って浴びせ続け（ダメージは1秒あたり）、ときどき火傷にする
func _flame(i: int, s: Slot, delta: float) -> void:
	var me = world.robots[i]
	flaming[i] = true
	s.fuel -= delta
	world.damage(1 - i, i, s.damage * delta, me.global_position, s.def.name)
	_try_burn(i, s, delta)
	if s.fuel <= 0.0:
		s.fuel = 0.0
		s.cd = s.def.get_fixed("cooldown_sec")  # 燃料切れ：cooldown_sec 秒たつと満タンに戻る


## 撃っていない火炎放射器の燃料を戻す。燃料切れなら待ち時間のあと満タン、残っていれば cooldown_sec で満タンになる速さで
func _refill(s: Slot, delta: float) -> void:
	if s.cd > 0.0:
		return
	var full: float = s.def.get_fixed("fuel_sec")
	if s.fuel <= 0.0:
		s.fuel = full
	else:
		s.fuel = minf(full, s.fuel + full / maxf(0.01, s.def.get_fixed("cooldown_sec")) * delta)


## 炎に当たっている間、1秒あたり burn_chance の割合で相手を火傷にする。シールド中はならない。かかり直すと時間が戻る
func _try_burn(i: int, s: Slot, delta: float) -> void:
	var er = world.rules[1 - i]
	if world.skills != null and world.skills.is_active(1 - i, "shield"):
		return
	if not world.rng.chance(s.def.get_fixed("burn_chance") * delta):
		return
	var newly: bool = er.burn_t <= 0.0
	er.burn_t = s.def.get_fixed("burn_sec")
	er.burn_dps = s.def.get_fixed("burn_dps")
	er.burn_by = i
	if newly:
		er.trigger = "火傷した"
		er.notes.append("火傷")
		world.log.append({"type": "burn", "t": world.time, "robot": 1 - i, "by": i})


## 火傷のダメージを与え、時間を進める（シールドの軽減は damage でかかる）
func _burn(i: int, delta: float) -> void:
	var er = world.rules[i]
	if er.burn_t <= 0.0:
		return
	if world.has_fallen(i) or er.hp <= 0.0 or er.self_destructed:
		er.burn_t = 0.0
		return
	var by: int = er.burn_by if er.burn_by >= 0 else 1 - i
	world.damage(i, by, er.burn_dps * delta, world.robots[by].global_position, "火傷")
	er.burn_t = maxf(0.0, er.burn_t - delta)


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


## 撃つ武器の数値の名前（rules.json の battle3d.weapons にある、ID から weapon_ を除いたもの。なければ rocket）
func shoot_kind(def: GameData.PartDef) -> String:
	var k: String = def.id.trim_prefix("weapon_")
	return k if world.data.cfg["weapons"].has(k) else "rocket"


## 撃つ武器：前の扇（arc_deg）の中にいる相手の方へ向けて、届く打ち出しの角度（低い方）を求めて撃つ。届かなければ撃たない。
## spread_deg の範囲で左右にばらつく（前は機体の真正面へ撃っていたので、斜めの相手の横を弾が抜けていた）
func _try_shoot(i: int, s: Slot) -> void:
	var kind: String = shoot_kind(s.def)
	var cfg: Dictionary = world.data.cfg["weapons"][kind]
	var me = world.robots[i]
	var en = world.robots[1 - i]
	var fwd: Vector3 = _flat(me.global_transform.basis.x).normalized()
	var muzzle: Vector3 = me.global_position + fwd * (me.size.x * 0.5 + float(cfg["muzzle_forward"])) \
		+ Vector3.UP * float(cfg["muzzle_up"])
	var to_en: Vector3 = en.global_position - muzzle
	var aim: Vector3 = _flat(to_en)
	aim = aim.normalized() if aim.length_squared() > 1e-4 else fwd
	var x: float = _flat(to_en).dot(aim)
	var speed: float = s.def.get_fixed("projectile_speed")
	var g: float = gravity(kind)
	var elev: Variant = launch_angle(x, to_en.y, speed, g)
	if elev == null or float(elev) > deg_to_rad(float(cfg["max_elevation_deg"])):
		return
	s.cd = s.def.get_fixed("cooldown_sec")
	s.ammo -= 1
	var spread: float = deg_to_rad(s.def.get_fixed("spread_deg"))
	var dir: Vector3 = aim
	if spread > 0.0:
		dir = aim.rotated(Vector3.UP, world.rng.randf_range(-spread * 0.5, spread * 0.5))
	var r := Rocket.new()
	r.id = _next_id
	_next_id += 1
	r.owner = i
	r.pos = muzzle
	r.vel = (dir * cos(float(elev)) + Vector3.UP * sin(float(elev))) * speed
	r.damage = s.damage
	r.knockback = s.knockback
	r.life = s.def.get_fixed("range") / maxf(0.01, speed) * 2.0
	r.label = s.def.name
	r.kind = kind
	rockets.append(r)
	world.log.append({"type": "shot", "t": world.time, "robot": i, "weapon": s.def.name, "id": r.id, "kind": kind,
		"pos": muzzle, "dir": r.vel.normalized()})
	if s.ammo == 0:
		var rr = world.rules[i]
		rr.trigger = "弾切れ"
		rr.notes.append("弾切れ:%s" % s.def.name)


## 弾にかかる重力（kind は rules.json の battle3d.weapons の名前）
func gravity(kind: String = "rocket") -> float:
	return float(world.data.cfg["gravity"]) * float(world.data.cfg["weapons"][kind]["gravity_scale"])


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
	var space: PhysicsDirectSpaceState3D = world.get_world_3d().direct_space_state
	for k: int in range(rockets.size() - 1, -1, -1):
		var r: Rocket = rockets[k]
		var cfg: Dictionary = world.data.cfg["weapons"][r.kind]
		var prev: Vector3 = r.pos
		r.vel.y -= gravity(r.kind) * delta
		r.pos += r.vel * delta
		r.life -= delta
		var target = world.robots[1 - r.owner] if world.robots.size() > 1 else null
		var at: Variant = null
		var direct: bool = false
		# この刻みに進んだ線を、ステージと機体の本当の当たり判定（自分は除く）に当てる。先に当たった方で止まる
		var q := PhysicsRayQueryParameters3D.create(prev, r.pos,
			StageBuilder.LAYER_STAGE | StageBuilder.LAYER_ROBOT | StageBuilder.LAYER_PROP, [world.robots[r.owner].get_rid()])
		var hit: Dictionary = space.intersect_ray(q)
		var drum: int = -1
		if not hit.is_empty():
			at = hit["position"]
			direct = target != null and hit["collider"] == target
			drum = world.drums.index_of(hit["collider"]) if world.drums != null else -1
		# 爆発する弾（ロケット）は、機体のすぐ脇をかすめても直撃にする（hit_radius）
		if not direct and target != null and float(cfg["splash_radius"]) > 0.0:
			var end: Vector3 = at if at != null else r.pos
			var c: Vector3 = Geometry3D.get_closest_point_to_segment(target.global_position, prev, end)
			if c.distance_to(target.global_position) <= float(cfg["hit_radius"]):
				at = c
				direct = true
		if at != null:
			if float(cfg["splash_radius"]) > 0.0:
				_explode(r, at, direct)
				if world.drums != null:
					world.drums.splash(at, float(cfg["splash_radius"]), r.damage, r.owner)  # 爆風でドラム缶も削る
			else:
				_bullet_hit(r, at, direct)
				if drum >= 0:
					world.drums.hit(drum, r.damage, r.owner)  # 弾がドラム缶に当たった
			rockets.remove_at(k)
		elif r.life <= 0.0 or r.pos.y < float(world.data.cfg["fall_y"]):
			rockets.remove_at(k)


## 爆発しない弾（機関銃）：直撃したときだけダメージと押し。地形に当たれば火花だけ
func _bullet_hit(r: Rocket, at: Vector3, direct: bool) -> void:
	var dmg: float = 0.0
	if direct and world.robots.size() > 1:
		var en = world.robots[1 - r.owner]
		dmg = world.damage(1 - r.owner, r.owner, r.damage, at - r.vel.normalized(), r.label)
		en.linear_velocity += _flat(r.vel).normalized() * r.knockback / maxf(0.01, en.mass)
	world.log.append({"type": "bullet_hit", "t": world.time, "robot": r.owner, "id": r.id, "pos": at, "direct": direct,
		"damage": dmg, "dir": r.vel.normalized()})


## 爆発：相手が splash_radius 以内なら、近いほど強くダメージと吹き飛ばし（hit_radius 以内は全部）
func _explode(r: Rocket, at: Vector3, direct: bool) -> void:
	var cfg: Dictionary = world.data.cfg["weapons"][r.kind]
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


## me から en へ、上から見た向き（重なっていれば me の前）
static func _away(me: Node3D, en: Node3D) -> Vector3:
	var d: Vector3 = _flat(en.global_position - me.global_position)
	if d.length_squared() > 1e-4:
		return d.normalized()
	return _flat(me.global_transform.basis.x).normalized()


static func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0, v.z)
