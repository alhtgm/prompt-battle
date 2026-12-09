# 3Dのバトルの、前のバトルから移した武器（ドリル・ノコギリ・スパイク・バンパー・機関銃・火炎放射器）とスキル（シールド・
# リペア・衝撃波・EMP・オーバークロック・自爆装置）のテスト（battle3d/weapons_3d.gd、skills_3d.gd）。
# 当たる・効く・待ち時間を守る・数値が壊れない・CPUどうしの試合が決着することを確かめる。同じ結果になることは確かめない。
extends "res://tests/support/test_case.gd"

const Data3D := preload("res://battle3d/data3d.gd")
const BattleWorld := preload("res://battle3d/battle_world.gd")
const MockBrain := preload("res://agent/mock_brain.gd")
const Rng := preload("res://core/rng.gd")

const STAGE: String = "terrace"
## 平らな所の、向き合わせる2体の位置（0番は +x を向き、1番は横を向けて止まっている）
const A := Vector3(-7, 0, -12)


func _data() -> Data3D:
	var d := Data3D.new()
	d.load_dir()
	return d


func _world(robot_count: int = 2) -> BattleWorld:
	var w := BattleWorld.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(w)
	w.setup(_data(), STAGE, robot_count)
	w.set_seed(7)
	w.time_limit = 1000.0
	return w


func _wait_physics(frames: int) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	for k: int in frames:
		await tree.physics_frame


## 0番の前の端から gap だけ空けて、1番を横向きに置く
func _face_off(w: BattleWorld, gap: float) -> void:
	w.place_robot(0, A, 0)
	var dist: float = w.robots[0].size.x * 0.5 + w.robots[1].size.z * 0.5 + gap
	w.place_robot(1, A + Vector3(dist, 0, 0), 90)


func _count(w: BattleWorld, type: String) -> int:
	return w.log.filter(func(e: Dictionary) -> bool: return e["type"] == type).size()


func test_new_parts_are_supported_in_3d() -> void:
	var w := _world()
	var skipped: PackedStringArray = w.set_weapons(0, ["weapon_drill", "weapon_saw", "weapon_spike", "weapon_bumper",
		"weapon_mg", "weapon_flamethrower", "weapon_hammer", "weapon_harpoon"])
	check_eq(Array(skipped), ["weapon_hammer", "weapon_harpoon"], "ハンマーと銛だけは別のブランチで作るので付けない")
	skipped = w.set_skills(0, ["skill_shield", "skill_repair", "skill_shockwave", "skill_emp", "skill_overclock",
		"skill_self_destruct"])
	check(skipped.is_empty(), "スキルはすべて付く（%s）" % [skipped])
	w.queue_free()


func test_drill_grinds_while_touching() -> void:
	var w := _world()
	w.set_weapons(0, ["weapon_drill"])
	_face_off(w, 0.3)
	await _wait_physics(10)
	var seen: bool = false
	for k: int in 60:
		await _wait_physics(1)
		seen = seen or w.weapons.grinding[0]
	check(seen, "触れている間は削る")
	var lost: float = w.rules[1].max_hp - w.rules[1].hp
	# 1秒あたり 13 × 全体の倍率 0.5（後ろからではない）。押されて離れることもあるので、1秒分の半分以上
	check(lost > 13.0 * 0.5 * 0.5 and lost < 13.0 * 1.5 * 1.2, "1秒でおよそ damage × 倍率のダメージ（%.1f）" % lost)
	w.queue_free()


func test_drill_does_nothing_from_far() -> void:
	var w := _world()
	w.set_weapons(0, ["weapon_drill"])
	_face_off(w, 4.0)
	await _wait_physics(60)
	check_eq(w.rules[1].hp, w.rules[1].max_hp, "届かない所の相手は削れない")
	w.queue_free()


func test_spike_strikes_on_cooldown() -> void:
	var w := _world()
	w.set_weapons(0, ["weapon_spike"])
	_face_off(w, 0.3)
	await _wait_physics(10)
	for k: int in 180:
		w.set_control(0, 0.0, 0.6)  # 突き飛ばした相手を追いかける
		await _wait_physics(1)
	var n: int = _count(w, "strike")
	check(n >= 2, "追いかけると何度も突く（%d 回）" % n)
	check(n <= int(3.0 / 0.8) + 1, "待ち時間 0.8 秒より速くは突かない（%d 回）" % n)
	check(w.rules[1].hp < w.rules[1].max_hp, "突かれるとダメージ")
	w.queue_free()


func test_bumper_needs_speed() -> void:
	var w := _world()
	w.set_weapons(0, ["weapon_bumper"])
	_face_off(w, 0.1)
	await _wait_physics(60)
	check_eq(_count(w, "bumper"), 0, "止まったまま触れているだけでは当たらない")
	_face_off(w, 6.0)
	await _wait_physics(5)
	for k: int in 120:
		w.set_control(0, 0.0, 1.0)
		await _wait_physics(1)
		if _count(w, "bumper") > 0:
			break
	check(_count(w, "bumper") > 0, "勢いをつけてぶつかると当たる")
	var e: Dictionary = w.log.filter(func(x: Dictionary) -> bool: return x["type"] == "bumper").front()
	check(float(e["damage"]) > 0.0, "バンパーのダメージが入る（%.1f）" % float(e["damage"]))
	w.queue_free()


func test_machine_gun_fires_and_hits() -> void:
	var w := _world()
	w.set_weapons(0, ["weapon_mg"])
	_face_off(w, 8.0)
	var ammo0: int = w.weapons.ammo_total(0)
	await _wait_physics(90)
	var shots: int = _count(w, "shot")
	check(shots >= 5, "1.5秒で何発も撃つ（%d 発）" % shots)
	check_eq(int(w.weapons.ammo_total(0)), ammo0 - shots, "撃った分だけ弾が減る")
	var hits: int = w.log.filter(func(e: Dictionary) -> bool: return e["type"] == "bullet_hit" and e["direct"]).size()
	check(hits > 0, "前の相手に当たる（%d 発）" % hits)
	check(w.rules[1].hp < w.rules[1].max_hp, "当たるとダメージ")
	for r in w.weapons.rockets:
		check(r.pos.is_finite() and r.vel.is_finite(), "弾の数値が壊れない")
	w.queue_free()


func test_machine_gun_aims_at_target_off_axis_and_hits_its_body() -> void:
	# 相手が真正面から 8° ずれた所（前の扇 ±10° の中）にいても、弾は相手の方へ飛んで機体に当たる
	var w := _world()
	w.set_weapons(0, ["weapon_mg"])
	w.place_robot(0, A, 0)
	var dist: float = 10.0
	var ang: float = deg_to_rad(8.0)
	w.place_robot(1, A + Vector3(cos(ang), 0, sin(ang)) * dist, 90)
	await _wait_physics(150)
	var shots: int = _count(w, "shot")
	var hits: Array = w.log.filter(func(e: Dictionary) -> bool: return e["type"] == "bullet_hit" and e["direct"])
	check(shots >= 5, "撃つ（%d 発）" % shots)
	check(hits.size() >= shots * 0.6, "斜めの相手にもほとんど当たる（%d / %d 発）" % [hits.size(), shots])
	# 当たった所は相手の当たり判定の箱の表面（中心から離れた球ではない）
	var en = w.robots[1]
	for e: Dictionary in hits:
		var local: Vector3 = en.global_transform.affine_inverse() * (e["pos"] as Vector3)
		var half: Vector3 = en.size * 0.5 + Vector3.ONE * 0.15
		check(absf(local.x) <= half.x and absf(local.y) <= half.y and absf(local.z) <= half.z,
			"当たった所が機体の形の上にある（%s）" % [local])
		break
	w.queue_free()


func test_flamethrower_burns_fuel_and_refills() -> void:
	var w := _world()
	w.set_weapons(0, ["weapon_flamethrower"])
	_face_off(w, 3.0)
	await _wait_physics(5)
	var slot = w.weapons.flame_slot(0)
	var seen: bool = false
	for k: int in 60:
		await _wait_physics(1)
		seen = seen or w.weapons.flaming[0]
	check(seen, "前の相手に炎を浴びせる")
	check(slot.fuel < slot.def.get_fixed("fuel_sec"), "燃料が減る（%.2f）" % slot.fuel)
	check(w.rules[1].hp < w.rules[1].max_hp, "炎でダメージ")
	# 相手を遠ざけると燃料が戻る
	w.place_robot(1, A + Vector3(20, 0, 0), 90)
	await _wait_physics(60 * 4)
	check(is_equal_approx(slot.fuel, slot.def.get_fixed("fuel_sec")), "撃たないでいると燃料が満タンに戻る（%.2f）" % slot.fuel)
	w.queue_free()


func test_burn_hurts_over_time() -> void:
	var w := _world()
	_face_off(w, 6.0)
	await _wait_physics(5)
	w.rules[1].burn_t = 1.0
	w.rules[1].burn_dps = 6.0
	w.rules[1].burn_by = 0
	await _wait_physics(90)
	var lost: float = w.rules[1].max_hp - w.rules[1].hp
	check(lost > 6.0 * 0.5 * 0.8 and lost < 6.0 * 1.5 * 1.1, "火傷は burn_sec の間だけ1秒あたり burn_dps（%.1f）" % lost)
	check_eq(w.rules[1].burn_t, 0.0, "時間がたつと火傷が消える")
	w.queue_free()


func test_shield_cuts_and_overclock_boosts_damage() -> void:
	var w := _world()
	_face_off(w, 6.0)
	w.set_skills(0, ["skill_overclock"])
	w.set_skills(1, ["skill_shield"])
	await _wait_physics(5)
	var from: Vector3 = w.robots[0].global_position
	var base: float = w.damage(1, 0, 10.0, from, "試し")
	w.use_skill(1)
	await _wait_physics(2)
	check(w.skills.is_active(1, "shield"), "シールドを張った")
	var shielded: float = w.damage(1, 0, 10.0, from, "試し")
	check(is_equal_approx(shielded, base * 0.5), "シールド中は damage_cut の分だけ減る（%.2f → %.2f）" % [base, shielded])
	w.use_skill(0)
	await _wait_physics(2)
	var both: float = w.damage(1, 0, 10.0, from, "試し")
	check(is_equal_approx(both, base * 0.5 * 1.3), "オーバークロック中は与えるダメージが増える（%.2f）" % both)
	await _wait_physics(60 * 4)
	check(not w.skills.is_active(1, "shield"), "続く時間が過ぎると消える")
	w.use_skill(1)
	await _wait_physics(2)
	check(not w.skills.is_active(1, "shield"), "待ち時間の間はまた使えない")
	w.queue_free()


func test_repair_heals_up_to_max_and_runs_out() -> void:
	var w := _world()  # ルールは2体のときだけ進む
	w.set_skills(0, ["skill_repair"])
	w.rules[0].hp = 30.0
	w.use_skill(0)
	await _wait_physics(2)
	check(is_equal_approx(w.rules[0].hp, 55.0), "HP が heal だけ戻る（%.1f）" % w.rules[0].hp)
	var s = w.skills.slots[0][0]
	s.cd = 0.0
	w.use_skill(0)
	await _wait_physics(2)
	check(is_equal_approx(w.rules[0].hp, 80.0), "最大HPより上には戻らない（%.1f）" % w.rules[0].hp)
	s.cd = 0.0
	w.rules[0].hp = 10.0
	w.use_skill(0)
	await _wait_physics(2)
	check(is_equal_approx(w.rules[0].hp, 10.0), "charges 回使うと、もう使えない")
	w.queue_free()


func test_shockwave_blows_away_only_in_range() -> void:
	var w := _world()
	w.set_skills(0, ["skill_shockwave"])
	_face_off(w, 2.0)
	await _wait_physics(20)
	var before: Vector3 = w.robots[1].global_position
	w.use_skill(0)
	await _wait_physics(30)
	var moved: Vector3 = w.robots[1].global_position - before
	check(moved.x > 1.0, "近くの相手は外へ吹き飛ぶ（%.2f m）" % moved.x)
	var e: Dictionary = w.log.filter(func(x: Dictionary) -> bool: return x["type"] == "skill").back()
	check(bool(e["hit"]), "当たったと記録する")
	# 遠くの相手には届かない
	w.skills.slots[0][0].cd = 0.0
	w.place_robot(1, A + Vector3(18, 0, 0), 90)
	await _wait_physics(20)
	before = w.robots[1].global_position
	w.use_skill(0)
	await _wait_physics(20)
	check(w.robots[1].global_position.distance_to(before) < 0.2, "遠くの相手は動かない")
	w.queue_free()


func test_emp_stops_the_enemy() -> void:
	var w := _world()
	w.set_skills(0, ["skill_emp"])
	w.set_weapons(1, ["weapon_mg"])
	w.place_robot(0, A, 0)
	w.place_robot(1, A + Vector3(5, 0, 0), 180)  # 1番は0番を向いて機関銃を撃てる
	await _wait_physics(5)
	w.use_skill(0)
	await _wait_physics(2)
	check(w.rules[1].stun_t > 0.0, "近くの相手を止める")
	var shots: int = _count(w, "shot")
	for k: int in 40:
		w.set_control(1, 0.0, 1.0)
		await _wait_physics(1)
	check_eq(w.robots[1].throttle, 0.0, "止められている間は操縦が効かない")
	check_eq(_count(w, "shot"), shots, "止められている間は撃てない")
	await _wait_physics(90)
	w.set_control(1, 0.0, 1.0)
	check_eq(w.robots[1].throttle, 1.0, "時間がたつとまた動ける")
	w.queue_free()


func test_self_destruct_drags_the_enemy_along() -> void:
	var w := _world()
	w.set_skills(1, ["skill_self_destruct"])
	_face_off(w, 1.0)
	await _wait_physics(5)
	w.use_skill(1)
	await _wait_physics(2)
	check_eq(w.rules[1].fuse_t, -1.0, "自爆装置は自分では使えない")
	w.damage(1, 0, 1000.0, w.robots[0].global_position, "試し")
	check(w.rules[1].fuse_t > 0.0, "HP が 0 になると導火線に火がつく")
	await _wait_physics(10)
	check(not w.over, "導火線が燃えている間は決着しない")
	check_eq(w.damage(1, 0, 10.0, w.robots[0].global_position, "試し"), 0.0, "導火線が燃えている間はダメージを受けない")
	check(w.robots[1].speed_mult > 1.0, "導火線が燃えている間は速くなる")
	await _wait_physics(60 * 4)
	check_eq(_count(w, "self_destruct"), 1, "燃え尽きると爆発する")
	check(w.over, "爆発すると決着する")
	check_eq(w.result["reason"], BattleWorld.REASON_SELF_DESTRUCT, "近くの相手も壊れて道連れ（%s）" % w.result["reason"])
	check_eq(int(w.result["winner"]), -1, "道連れは引き分け")
	w.queue_free()


func test_cpu_matches_with_new_parts_finish() -> void:
	# CPUどうしで、新しい武器とスキルを付けた試合を同時に回す。どれも決着し、数値が壊れない
	var tree := Engine.get_main_loop() as SceneTree
	var sets: Array = [
		[["weapon_drill", "weapon_mg"], ["skill_shield"], ["weapon_flamethrower"], ["skill_emp"]],
		[["weapon_saw"], ["skill_shockwave"], ["weapon_bumper", "weapon_rocket"], ["skill_overclock"]],
		[["weapon_spike"], ["skill_self_destruct"], ["weapon_mg"], ["skill_repair"]],
		[["weapon_flamethrower", "weapon_mg"], ["skill_booster"], ["weapon_drill"], ["skill_self_destruct"]],
	]
	var holders: Array[SubViewport] = []
	var worlds: Array[BattleWorld] = []
	for k: int in sets.size():
		var vp := SubViewport.new()
		vp.own_world_3d = true
		tree.root.add_child(vp)
		holders.append(vp)
		var w := BattleWorld.new()
		vp.add_child(w)
		w.setup(_data(), STAGE, 2)
		w.set_seed(100 + k)
		w.set_weapons(0, sets[k][0])
		w.set_skills(0, sets[k][1])
		w.set_weapons(1, sets[k][2])
		w.set_skills(1, sets[k][3])
		w.set_brain(0, MockBrain.new(Rng.new(200 + k)), "ガンガン攻めろ")
		w.set_brain(1, MockBrain.new(Rng.new(300 + k)), "相手が穴の近くに来たら押し込め。それ以外は突撃しろ")
		worlds.append(w)
	var limit: int = int(worlds[0].time_limit * 60.0) + 600
	for f: int in limit:
		await tree.physics_frame
		if worlds.all(func(x: BattleWorld) -> bool: return x.over):
			break
	for k: int in worlds.size():
		var w: BattleWorld = worlds[k]
		check(w.over, "試合 %d は決着する" % k)
		for i: int in 2:
			check(w.robots[i].global_position.is_finite() and is_finite(w.rules[i].hp), "試合 %d の数値が壊れない" % k)
			check(w.rules[i].hp >= 0.0 and w.rules[i].hp <= w.rules[i].max_hp, "試合 %d の HP は範囲の中" % k)
	for vp: SubViewport in holders:
		vp.queue_free()
