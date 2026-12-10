# 危険マークのドラム缶（stages3d.json の prop_types で movable: true の障害物）。機体で押すと動き、武器で耐久がなくなると爆発して、
# 近くの機体（敵味方を問わず）と他のドラム缶にダメージと吹き飛ばしを与える。数値は rules.json の battle3d.gimmicks.drum
extends RefCounted

const Data3D := preload("res://battle3d/data3d.gd")
const StageBuilder := preload("res://battle3d/stage_builder.gd")

## 近づく武器（前の扇の届く所のドラム缶を削る）と、その届く距離の数値の名前（parts.json の fixed）
const MELEE_REACH: Dictionary = {"grind": "reach", "strike": "reach", "lift": "reach", "ram": "reach", "flame": "range"}


class Drum:
	extends RefCounted
	## 当たり判定（LAYER_PROP の RigidBody3D）
	var body: RigidBody3D
	## 置いた所（底面の中心と向き。試合をやり直すとここへ戻る）
	var home: Transform3D
	var height: float = 1.0
	var radius: float = 0.4
	var hp: float = 0.0
	var max_hp: float = 0.0
	## まだ壊れていない
	var alive: bool = true
	## 誘爆までの秒数（-1 なら火がついていない）
	var fuse_t: float = -1.0
	## 最後に削った機体（-1 ならだれでもない）。爆発のダメージはこの機体が与えたことにする
	var last_by: int = -1


var world  # BattleWorld
var drums: Array[Drum] = []


func _init(target) -> void:
	world = target
	for p: Dictionary in world.stage.get("props", []):
		if bool(p.get("movable", false)):
			_add(p)


func _cfg() -> Dictionary:
	return world.data.cfg["gimmicks"]["drum"]


func _add(p: Dictionary) -> void:
	var d := Drum.new()
	d.height = float(p["height"])
	d.radius = float(p["radius"])
	d.home = StageBuilder.prop_transform(p)
	var b := RigidBody3D.new()
	b.name = "Drum%d" % drums.size()
	b.collision_layer = StageBuilder.LAYER_PROP
	b.collision_mask = StageBuilder.LAYER_STAGE | StageBuilder.LAYER_ROBOT | StageBuilder.LAYER_PROP
	b.mass = float(_cfg()["mass"])
	var pm := PhysicsMaterial.new()
	pm.friction = 0.6
	pm.bounce = 0.1
	b.physics_material_override = pm
	var cs := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = d.radius
	shape.height = d.height
	cs.shape = shape
	cs.position = Vector3(0, d.height * 0.5, 0)  # 体の原点は底面の中心（見た目のモデルと同じ）
	b.add_child(cs)
	b.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	b.center_of_mass = Vector3(0, d.height * 0.5, 0)
	d.body = b
	world.add_child(b)
	drums.append(d)
	_restore(d)


## 試合のやり直し：全部のドラム缶を置いた所へ戻し、耐久を満タンにする
func reset() -> void:
	for d: Drum in drums:
		_restore(d)


func _restore(d: Drum) -> void:
	d.max_hp = float(_cfg()["hp"])
	d.hp = d.max_hp
	d.alive = true
	d.fuse_t = -1.0
	d.last_by = -1
	d.body.collision_layer = StageBuilder.LAYER_PROP
	d.body.collision_mask = StageBuilder.LAYER_STAGE | StageBuilder.LAYER_ROBOT | StageBuilder.LAYER_PROP
	d.body.freeze = false
	d.body.transform = d.home  # 世界の原点から見た位置（world の子）
	d.body.linear_velocity = Vector3.ZERO
	d.body.angular_velocity = Vector3.ZERO


## 1刻み：近づく武器で削り、火のついたドラム缶を誘爆させ、落ちたものを消す
func step(delta: float) -> void:
	if drums.is_empty():
		return
	for i: int in mini(world.robots.size(), world.weapons.slots.size()):
		_melee(i, delta)
	for k: int in drums.size():
		var d: Drum = drums[k]
		if not d.alive:
			continue
		if d.fuse_t >= 0.0:
			d.fuse_t -= delta
			if d.fuse_t <= 0.0:
				explode(k)
		elif d.body.global_position.y < float(world.data.cfg["fall_y"]):
			_remove(d)


## 機体 i の近づく武器：前の扇（arc_deg）の中で、届く所（機体の前の端から reach、ドラム缶の半径を足す）にあるドラム缶を削る
func _melee(i: int, delta: float) -> void:
	var me = world.robots[i]
	var rr = world.rules[i]
	if me.disabled or rr.stun_t > 0.0 or rr.self_destructed or world.has_fallen(i):
		return
	var max_dy: float = float(world.data.cfg["weapons"]["melee"]["max_height_diff"])
	for s in world.weapons.slots[i]:
		var key: String = MELEE_REACH.get(s.def.behavior, "")
		if key.is_empty():
			continue
		if s.def.behavior == "flame" and s.fuel <= 0.0:
			continue
		for k: int in drums.size():
			var d: Drum = drums[k]
			if not d.alive:
				continue
			var c: Vector3 = d.body.global_transform * Vector3(0, d.height * 0.5, 0)
			var local: Vector3 = me.global_transform.affine_inverse() * c
			var flat: float = Vector2(local.x, local.z).length()
			if flat > me.size.x * 0.5 + d.radius + s.def.get_fixed(key) or absf(local.y) > max_dy + d.height * 0.5:
				continue
			if rad_to_deg(absf(atan2(local.z, local.x))) > s.def.get_fixed("arc_deg") * 0.5:
				continue
			hit(k, float(_cfg()["melee_dps"]) * delta, i)


## 当たり判定の体が、ドラム缶の何番か（ドラム缶でなければ -1）
func index_of(body: Object) -> int:
	for k: int in drums.size():
		if drums[k].body == body:
			return k
	return -1


## k 番のドラム缶を amount 削る（by は削った機体、-1 ならだれでもない）。耐久がなくなったら、delay 秒あとに爆発する（0 ならすぐ）
func hit(k: int, amount: float, by: int, delay: float = 0.0) -> void:
	var d: Drum = drums[k]
	if not d.alive or amount <= 0.0:
		return
	if by >= 0:
		d.last_by = by
	if d.fuse_t >= 0.0:
		return  # もう火がついている
	d.hp -= amount
	if d.hp <= 0.0:
		d.hp = 0.0
		if delay <= 0.0:
			explode(k)
		else:
			d.fuse_t = delay


## 爆風（at から radius）の中のドラム缶を、近いほど強く amount 削る（ロケットの爆発など）
func splash(at: Vector3, radius: float, amount: float, by: int) -> void:
	for k: int in drums.size():
		var d: Drum = drums[k]
		if not d.alive or radius <= 0.0:
			continue
		var dist: float = d.body.global_transform.origin.distance_to(at) - d.radius
		if dist <= radius:
			hit(k, amount * clampf(1.0 - maxf(0.0, dist) / radius, 0.25, 1.0), by)


## k 番のドラム缶が爆発する：半径の中の機体に（敵味方を問わず）ダメージと外向き・上向きの吹き飛ばし。ほかのドラム缶も削って誘爆させ、押す
func explode(k: int) -> void:
	var d: Drum = drums[k]
	if not d.alive:
		return
	var cfg: Dictionary = _cfg()
	var at: Vector3 = d.body.global_transform * Vector3(0, d.height * 0.5, 0)
	_remove(d)
	var radius: float = float(cfg["radius"])
	var full: float = float(cfg["full_radius"])
	var dmg_out: Array[float] = []
	for i: int in mini(2, world.robots.size()):
		var r = world.robots[i]
		var dist: float = at.distance_to(r.global_position)
		var f: float = _falloff(dist, full, radius)
		var dmg: float = 0.0
		if f > 0.0 and not world.has_fallen(i):
			dmg = world.damage(i, d.last_by, float(cfg["damage"]) * f, at, "ドラム缶の爆発")
			var away: Vector3 = Vector3(r.global_position.x - at.x, 0, r.global_position.z - at.z)
			away = away.normalized() if away.length_squared() > 1e-4 else Vector3.RIGHT
			r.linear_velocity += (away * float(cfg["knockback"]) / maxf(0.01, r.mass) + Vector3.UP * float(cfg["pop"])) * f
			r.angular_velocity += Vector3.UP.cross(away) * 3.0 * f
		dmg_out.append(dmg)
	for j: int in drums.size():
		var o: Drum = drums[j]
		if not o.alive:
			continue
		var oc: Vector3 = o.body.global_transform * Vector3(0, o.height * 0.5, 0)
		var f2: float = _falloff(at.distance_to(oc), full, radius)
		if f2 <= 0.0:
			continue
		var push: Vector3 = (oc - at).normalized() if oc.distance_squared_to(at) > 1e-4 else Vector3.UP
		o.body.linear_velocity += (push * float(cfg["knockback"]) + Vector3.UP * float(cfg["pop"])) * f2
		hit(j, float(cfg["damage"]) * f2, d.last_by, float(cfg["chain_delay_sec"]))
	world.log.append({"type": "drum_explode", "t": world.time, "pos": at, "drum": k, "robot": d.last_by,
		"damage": dmg_out, "radius": radius})


## 近いほど強い割合（full 以内は 1、radius より外は 0）
static func _falloff(dist: float, full: float, radius: float) -> float:
	if dist <= full:
		return 1.0
	if dist >= radius:
		return 0.0
	return 1.0 - (dist - full) / maxf(0.01, radius - full)


## 壊れた・落ちたドラム缶を、当たり判定ごと止めて隠す（やり直すと戻る）
func _remove(d: Drum) -> void:
	d.alive = false
	d.fuse_t = -1.0
	d.body.collision_layer = 0
	d.body.collision_mask = 0
	d.body.linear_velocity = Vector3.ZERO
	d.body.angular_velocity = Vector3.ZERO
	d.body.set_deferred("freeze", true)
