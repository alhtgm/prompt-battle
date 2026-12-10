# 3D試走場の EXモード（Shift+1 で見た目を人型メカに替える）のテスト。
# 人型メカが読めて体に付いていくこと、元の見た目が隠れること、剣 PHOTON EDGE を右手に持つこと、歩くと骨が動き数値が壊れないこと、
# 背中の羽根（ビット）が飛び立ってビームを撃ち、翼に戻ることを確かめる。
# 打たれて吹き飛ぶと傾いて手足が流れ、倒れたら寝て、起こされたら手をついて起き上がることも確かめる。
# 暴走モード（4→5→4→5）で剣が双剣に割れて左手に移り、赤く光り、操縦を奪って相手へ突撃し、オーバーヒートで剣を戻して止まることも確かめる。
extends "res://tests/support/test_case.gd"

const Mech3DView := preload("res://view/arena3d/mech3d_view.gd")
const BattleWorld := preload("res://battle3d/battle_world.gd")


func test_ex_mode_swaps_to_mech_and_walks() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var sandbox: Node3D = (load("res://view/arena3d/sandbox_3d.tscn") as PackedScene).instantiate()
	tree.root.add_child(sandbox)
	sandbox._set_ex(0, true)
	var mech: Mech3DView = sandbox.mech_views[0]
	check(mech != null and mech.uses_model, "人型メカのモデルが読める")
	if mech == null or not mech.uses_model:
		sandbox._set_ex(0, false)
		sandbox.queue_free()
		return
	check(mech.bone_count() == 24, "骨が24本ある（%d）" % mech.bone_count())
	# 右手の剣 PHOTON EDGE：読めて、元の剣は隠れ、握る位置が右手の取り付け口に合う
	check(mech.weapon != null, "剣 PHOTON EDGE が読める")
	for mi: Node in mech.model.find_children(Mech3DView.BUILTIN_WEAPON + "*", "MeshInstance3D", true, false):
		check(not (mi as MeshInstance3D).visible, "元の剣は隠す")
	if mech.weapon != null:
		await tree.process_frame
		var socket: int = mech.skeleton.find_bone("weapon_socket")
		var hand: Vector3 = (mech.skeleton.global_transform * mech.skeleton.get_bone_global_pose(socket)).origin
		var grip: Vector3 = (mech.weapon.find_child("Grip_Point", true, false) as Node3D).global_position
		check(grip.distance_to(hand) < 0.05, "剣の握る位置が右手にある（%.3f m）" % grip.distance_to(hand))
		check(mech.weapon.find_child("Blade_Energy*", true, false) != null, "刀身の発光部分が別の部品になっている")
		check(mech.half_a != null and mech.half_b != null, "両刃の剣が持ち手の真ん中で前後（右手の Half_A・左手へ移る Half_B）に分かれている")
		check(mech.ext_a != null and mech.ext_b != null and not mech.ext_a.visible, "暴走で伸びる光の刃があり、ふだんは隠れている")
		check(mech._blade_reach() * 2.0 > 2.8, "真ん中の持ち手から前後へ刃が伸びる（全長 %.1f m）" % (mech._blade_reach() * 2.0))
	check(not sandbox.robot_views[0].is_visible_in_tree(), "EXモードでは元の見た目を隠す")
	var legs: Node3D = sandbox.robot_views[0].legs
	check(legs == null or not legs.is_visible_in_tree(), "蟻型の脚も隠れる（蟻型でない機体は脚がない）")
	check(mech.is_visible_in_tree(), "人型メカが見える")
	# 2体ともCPUにして歩かせる
	sandbox._watch = true
	sandbox._apply_pilots()
	var body: Node3D = sandbox.world.robots[0]
	var thigh: int = mech.skeleton.find_bone("thigh_L")
	var rest: Quaternion = mech.skeleton.get_bone_rest(thigh).basis.get_rotation_quaternion()
	var max_swing: float = 0.0
	var ok: bool = true
	mech.attack()
	for k: int in 180:
		await tree.physics_frame
		await tree.process_frame
		var q: Quaternion = mech.skeleton.get_bone_pose_rotation(thigh)
		max_swing = maxf(max_swing, rest.angle_to(q))
		for i: int in mech.bone_count():
			var p: Quaternion = mech.skeleton.get_bone_pose_rotation(i)
			if not (is_finite(p.x) and is_finite(p.y) and is_finite(p.z) and is_finite(p.w)):
				ok = false
		var g: Vector3 = mech.global_position
		if not (is_finite(g.x) and is_finite(g.y) and is_finite(g.z)):
			ok = false
	check(ok, "骨の回転と位置が NaN にならない")
	check(max_swing > deg_to_rad(5.0), "歩くと腿が振れる（最大 %.1f°）" % rad_to_deg(max_swing))
	var flat := Vector2(mech.global_position.x - body.global_position.x, mech.global_position.z - body.global_position.z)
	# 立っているときは体の真下。傾いたときは見た目も一緒に倒すので、横へずれてよい。速いときは描画の補間の分だけ遅れる
	var upright: bool = body.global_transform.basis.y.dot(Vector3.UP) > 0.9
	var lim: float = (0.6 if upright else 1.1) + (body as RigidBody3D).linear_velocity.length() / 60.0
	check(flat.length() < lim, "人型メカが体の真下にいる（%.2f m、上限 %.2f m）" % [flat.length(), lim])
	var bottom: float = body.global_position.y - body.size.y * 0.5
	check(absf(mech.global_position.y - bottom) < 1.3, "足元が体の底の近くにある（%.2f m）" % (mech.global_position.y - bottom))
	check(sandbox.hud.text.contains("EX"), "計器に EX と出る")
	# 切ると元に戻る
	sandbox._set_ex(0, false)
	check(sandbox.robot_views[0].is_visible_in_tree(), "EXモードを切ると元の見た目に戻る")
	check(not mech.is_visible_in_tree(), "EXモードを切ると人型メカは隠れる")
	sandbox.queue_free()


func test_wing_bits_launch_attack_and_return() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var sandbox: Node3D = (load("res://view/arena3d/sandbox_3d.tscn") as PackedScene).instantiate()
	tree.root.add_child(sandbox)
	sandbox._set_ex(0, true)
	var mech: Mech3DView = sandbox.mech_views[0]
	check(mech != null and mech.bits != null, "背中の羽根（ビット）が作れる")
	if mech == null or mech.bits == null:
		sandbox._set_ex(0, false)
		sandbox.queue_free()
		return
	var bits = mech.bits
	check(bits.bits.size() == 6, "羽根は左右 3 枚ずつ（%d 枚）" % bits.bits.size())
	for mi: Node in mech.model.find_children(Mech3DView.BUILTIN_WINGS + "*", "MeshInstance3D", true, false):
		check(not (mi as MeshInstance3D).visible, "元の翼は隠す")
	await tree.process_frame
	await tree.process_frame
	check(bits.bits_away() == 0, "はじめは羽根が翼に付いている（離れている羽根 %d 枚）" % bits.bits_away())
	check(sandbox._launch_bits(0), "羽根を飛ばせる")
	check(not bits.can_launch(), "飛んでいる間はもう一度飛ばせない")
	var target: Node3D = sandbox.robot_views[1]
	var ok: bool = true
	var near: int = 0
	var hits: Array[int] = [0]
	var max_fx: int = 0
	var flames_on: bool = false
	bits.beam_hit.connect(func(_p: Vector3) -> void: hits[0] += 1)
	for k: int in 210:
		await tree.physics_frame
		await tree.process_frame
		max_fx = maxi(max_fx, bits.kit.active_count())
		flames_on = flames_on or bits.bits[0].flame._plume.visible
		for b in bits.bits:
			var p: Vector3 = b.node.global_position
			if not (is_finite(p.x) and is_finite(p.y) and is_finite(p.z)):
				ok = false
	for b in bits.bits:
		if b.node.global_position.distance_to(target.global_position) < bits.ORBIT_RADIUS + bits.ORBIT_HEIGHT + 2.0:
			near += 1
	check(ok, "羽根の位置が NaN にならない")
	check(bits.bits_away() == 6, "攻撃中は羽根が翼から離れている（%d 枚）" % bits.bits_away())
	check(near == 6, "羽根が相手のまわりにいる（%d 枚）" % near)
	check(bits.beams_fired > 0, "ビームを撃つ（%d 発）" % bits.beams_fired)
	check(hits[0] > 0, "ビームが相手まで伸びて当たる（%d 回）" % hits[0])
	check(max_fx >= 5, "当たった所に閃光・火花・輪・煙・照明を出す（最大 %d）" % max_fx)
	check(flames_on, "飛んでいる羽根は後ろへ噴射する")
	check(sandbox.hud.text.contains("攻撃中"), "計器に攻撃中と出る")
	# 攻撃が終わると翼に戻る
	for k: int in 900:
		await tree.process_frame
		if bits.state == bits.State.DOCKED:
			break
	await tree.process_frame
	check(bits.state == bits.State.DOCKED, "時間が来たら翼に戻る")
	check(bits.bits_away() == 0, "戻ると羽根が翼に付く（離れている羽根 %d 枚）" % bits.bits_away())
	check(not bits.can_launch(), "戻ってしばらくは飛ばせない")
	# EXモードを切ると、羽根も隠れる
	sandbox._set_ex(0, false)
	check(not bits.bits[0].node.is_visible_in_tree(), "EXモードを切ると羽根も隠れる")
	sandbox.queue_free()


func test_sword_combo_in_sandbox() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var sandbox: Node3D = (load("res://view/arena3d/sandbox_3d.tscn") as PackedScene).instantiate()
	tree.root.add_child(sandbox)
	sandbox._set_ex(0, true)
	var mech: Mech3DView = sandbox.mech_views[0]
	if mech == null or not mech.uses_model:
		check(false, "人型メカのモデルが読める")
		sandbox.queue_free()
		return
	sandbox.world.set_brain(1, null)
	await tree.process_frame
	check(sandbox.hud.text.contains("J／左クリック"), "計器に剣の攻撃の操作が出る")
	check(sandbox._attack(0), "運転中の EX 機体は剣を振れる")
	check(not sandbox._attack(1), "運転していない機体は手では振れない")
	# 押し続けて3段を出し切る。スキの間は運転が止まり、機体がほとんど動かない
	var steps: Dictionary = {}
	var held: bool = false
	var held_speed: float = 0.0
	var ok: bool = true
	var hand: int = mech.skeleton.find_bone("hand_R")
	var hand_moved: float = 0.0
	var hand0: Vector3 = mech.skeleton.get_bone_global_pose(hand).origin
	var both_trails: bool = false
	var disc_seen: bool = false
	for k: int in 200:
		sandbox._attack(0)
		await tree.physics_frame
		await tree.process_frame
		if mech.combo.playing >= 0:
			steps[mech.combo.playing] = true
		both_trails = both_trails or (mech.trail.emitting and mech.trail_b.emitting)
		disc_seen = disc_seen or mech._disc.visible
		if sandbox.input.hold:
			held = true
			var v: Vector3 = sandbox.world.robots[0].linear_velocity
			held_speed = maxf(held_speed, Vector2(v.x, v.z).length())
		hand_moved = maxf(hand_moved, mech.skeleton.get_bone_global_pose(hand).origin.distance_to(hand0))
		for i: int in mech.bone_count():
			var q: Quaternion = mech.skeleton.get_bone_pose_rotation(i)
			if not (is_finite(q.x) and is_finite(q.y) and is_finite(q.z) and is_finite(q.w)):
				ok = false
	check(steps.size() == 3, "回転斬り・回転連撃・水平斬りの3段が出る（%s）" % str(steps.keys()))
	check(both_trails, "両刃の剣は前後どちらの刃にも軌跡が出る")
	check(disc_seen, "剣を回している間、剣の回る面に光の円盤が出る")
	check(held, "3段目の後のスキの間は、手の運転を止める")
	check(held_speed < 1.0, "スキの間は機体がほとんど動かない（%.2f m/s）" % held_speed)
	check(hand_moved > 0.3, "剣を振ると右手が大きく動く（%.2f）" % hand_moved)
	check(ok, "骨の回転が NaN にならない")
	# 当たりの演出：振りが一瞬止まり、光が出る
	var fx_before: int = mech.trail.kit.active_count()
	mech.confirm_hit(0, mech.global_position + Vector3.UP * 2.0)
	check(mech.combo.stop_left > 0.0, "当たると振りを一瞬止める")
	check(mech.trail.kit.active_count() >= fx_before + 5, "当たった所に閃光・火花・輪・煙・照明を出す（%d）" % (mech.trail.kit.active_count() - fx_before))
	# ブースト：噴射の炎が2つあり、ブーストすると出力が上がって炎が見え、やめると消える
	check(mech._thrusters.size() == 2, "背中に噴射の炎が2つある")
	sandbox.world.use_skill(0)
	for k: int in 20:
		await tree.process_frame
	var on: bool = true
	for t in mech._thrusters:
		on = on and t.level > 0.8 and t._plume.visible
	check(on, "ブーストすると噴射の炎が出る")
	check(not mech._glow_mats.is_empty(), "装甲・関節の発光の材質を集める（刀身は除く）")
	var glow_boost: float = mech.glow_level()
	for k: int in 400:
		await tree.process_frame
		if not mech.boosting:
			break
	for k: int in 60:
		await tree.process_frame
	var glow_rest: float = mech.glow_level()
	check(glow_boost > glow_rest + 0.3, "ブースト中は発光が強まる（%.2f → %.2f）" % [glow_rest, glow_boost])
	check(glow_rest > 0.5 and glow_rest < 1.5, "ふだんの発光は脈打つ程度（%.2f）" % glow_rest)
	var off: bool = true
	for t in mech._thrusters:
		off = off and not t._plume.visible
	check(off, "ブーストをやめると噴射の炎が消える")
	# やり直すと最初に戻る
	mech.reset_combo()
	check(mech.combo.playing == -1 and not mech.locked() and mech.combo.next_step == 0, "やり直すと1段目に戻る")
	check(sandbox._heavy_attack(0) and mech.combo.playing == Mech3DView.MechCombo.TORNADO, "止まっていれば強攻撃は竜巻")
	mech.reset_combo()
	sandbox._set_ex(0, false)
	sandbox.queue_free()


func test_berserk_mode_in_sandbox() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var sandbox: Node3D = (load("res://view/arena3d/sandbox_3d.tscn") as PackedScene).instantiate()
	tree.root.add_child(sandbox)
	sandbox._set_ex(0, true)
	var mech: Mech3DView = sandbox.mech_views[0]
	if mech == null or not mech.uses_model or mech.half_b == null:
		check(false, "人型メカと割れる剣が読める")
		sandbox.queue_free()
		return
	sandbox.world.set_brain(1, null)
	await tree.process_frame
	check(sandbox.hud.text.contains("4→5→4→5"), "計器に暴走のコマンドが出る")
	var red0: float = mech.heat_shown()
	for key: int in [4, 5, 4, 5]:
		mech.berserk_key(key)
	check_eq(mech.berserk.state, Mech3DView.MechBerserk.ROAR, "4→5→4→5 で暴走し、咆哮する")
	var robots: Array = sandbox.world.robots
	var hand_l: int = mech.skeleton.find_bone("hand_L")
	var ok: bool = true
	var hold_seen: bool = false
	for k: int in 70:
		await tree.physics_frame
		await tree.process_frame
		hold_seen = hold_seen or sandbox.input.hold
	check(hold_seen, "咆哮の間は運転を止める")
	check(mech.berserk.raging(), "咆哮の後は突撃する")
	check(mech.heat_shown() > 0.95 and red0 < 0.05, "体の光が赤くなる（%.2f）" % mech.heat_shown())
	var red_ok: bool = false
	for e: Array in mech._tint:
		var c: Color = (e[0] as BaseMaterial3D).emission
		red_ok = red_ok or c.r > c.b * 3.0
	check(red_ok, "発光の材質の色が赤い")
	var lh: Vector3 = mech.skeleton.global_transform * mech.skeleton.get_bone_global_pose(hand_l).origin
	check(mech.half_b.global_position.distance_to(lh) < 0.6, "割れた剣の片方を左手に持つ（%.2f m）" % mech.half_b.global_position.distance_to(lh))
	check(mech.half_a.global_position.distance_to(mech.half_b.global_position) > 0.6, "2本の剣が離れている")
	check(sandbox.input.auto_intent == "charge", "操縦を奪って相手へ突撃させる")
	var rage_speed: float = float(sandbox.world.data.cfg["ex_agile"]["rage_speed"])
	var agile_all: bool = true
	var instant: bool = false
	var d0: float = robots[0].global_position.distance_to(robots[1].global_position)
	var twin_steps: Dictionary = {}
	var left_trail: bool = false
	var dmin: float = d0
	for k: int in 420:
		await tree.physics_frame
		await tree.process_frame
		dmin = minf(dmin, robots[0].global_position.distance_to(robots[1].global_position))
		agile_all = agile_all and robots[0].agile
		var hv: Vector3 = robots[0].linear_velocity
		if robots[0].move_dir != Vector3.ZERO and robots[0].ground_ratio > 0.0 and absf(Vector2(hv.x, hv.z).length() - rage_speed) < 0.5:
			instant = true
		if mech.twin.playing >= 0:
			twin_steps[mech.twin.playing] = true
		left_trail = left_trail or mech.trail_b.emitting
		for i: int in mech.bone_count():
			var q: Quaternion = mech.skeleton.get_bone_pose_rotation(i)
			if not (is_finite(q.x) and is_finite(q.y) and is_finite(q.z) and is_finite(q.w)):
				ok = false
		if not mech.berserk.raging():
			break
	check(agile_all, "暴走中も機敏な操作のまま（加速なし）")
	check(instant, "暴走中は突撃の速さですぐ動く")
	check(dmin < d0 - 2.0, "相手へ近づく（%.1f m → %.1f m）" % [d0, dmin])
	check(twin_steps.size() >= 3, "相手に届くと双剣で連撃する（%d 種類の段）" % twin_steps.size())
	check(left_trail, "左手の剣にも刃の軌跡が出る")
	check(mech.ext_a.visible and mech.ext_b.visible and mech.trail.tip_extra > 0.5, "外れた2本の刃先から光の刃が伸びている")
	check(mech.half_a.position.distance_to(mech._half_a_rest - mech._grip_a) < 0.01, "右手の剣は自分の握る位置まで滑っている")
	check(ok, "暴走中も骨の回転の値が壊れない")
	check(sandbox.hud.text.contains("暴走"), "計器に暴走の様子が出る")
	# 時間切れまで早送り：オーバーヒートで止まり、剣を1本に戻す
	mech.berserk.rage_t = Mech3DView.MechBerserk.RAGE_SEC - 0.05
	for k: int in 10:
		await tree.process_frame
	check_eq(mech.berserk.state, Mech3DView.MechBerserk.OVERHEAT, "時間切れでオーバーヒートする")
	await tree.process_frame
	check(sandbox.input.hold and sandbox.input.auto_intent == "", "オーバーヒートの間は止まる")
	for k: int in 60:
		await tree.process_frame
	check(mech.half_a.global_position.distance_to(mech.half_b.global_position) < 0.05, "双剣を1本に戻す")
	for k: int in 90:
		await tree.process_frame
	check_eq(mech.berserk.state, Mech3DView.MechBerserk.COOLDOWN, "オーバーヒートの後は待ち")
	check(mech.heat_shown() < 0.05, "赤い光が冷める")
	check(not sandbox.input.hold, "また操縦できる")
	mech.reset_combo()
	check_eq(mech.berserk.state, Mech3DView.MechBerserk.IDLE, "やり直すと暴走も最初に戻る")
	sandbox._set_ex(0, false)
	sandbox.queue_free()


func test_agile_controls_for_ex_mech() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var sandbox: Node3D = (load("res://view/arena3d/sandbox_3d.tscn") as PackedScene).instantiate()
	tree.root.add_child(sandbox)
	sandbox._set_ex(0, true)
	sandbox.world.set_brain(1, null)
	for k: int in 30:
		await tree.physics_frame
	await tree.process_frame
	check(sandbox.input.agile, "EXモードを手で運転するときは機敏な操作になる")
	check(sandbox.hud.text.contains("スタミナ"), "計器にスタミナが出る")
	var r = sandbox.world.robots[0]
	var cfg: Dictionary = sandbox.world.data.cfg["ex_agile"]
	# 押した向きへすぐ動く（加速なし）
	sandbox.input.agile_dir_override = Vector3(0, 0, 1)
	await tree.physics_frame
	await tree.physics_frame
	var v: Vector3 = r.linear_velocity
	check(r.agile and absf(Vector2(v.x, v.z).length() - float(cfg["move_speed"])) < 0.5, "押した向きへすぐ最高の速さで動く（%.1f m/s）" % Vector2(v.x, v.z).length())
	# 離すとすぐ止まる
	sandbox.input.agile_dir_override = Vector3.ZERO
	await tree.physics_frame
	await tree.physics_frame
	v = r.linear_velocity
	check(Vector2(v.x, v.z).length() < 0.5, "離すとすぐ止まる（%.2f m/s）" % Vector2(v.x, v.z).length())
	# 跳ぶ
	for k: int in 20:
		await tree.physics_frame
	var y0: float = r.global_position.y
	var jv: float = sandbox.input.agile_drive.try_jump(true)
	r.agile_jump(jv)
	var top: float = y0
	for k: int in 40:
		await tree.physics_frame
		top = maxf(top, r.global_position.y)
	check(top > y0 + 1.5, "跳べる（%.1f m 上がる）" % (top - y0))
	# EXモードを切ると元の操縦に戻る
	sandbox._set_ex(0, false)
	await tree.process_frame
	await tree.physics_frame
	await tree.physics_frame
	check(not sandbox.input.agile and not r.agile, "EXモードを切ると元の操縦に戻る")
	sandbox.queue_free()


func test_plunge_attack_from_the_air() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var sandbox: Node3D = (load("res://view/arena3d/sandbox_3d.tscn") as PackedScene).instantiate()
	tree.root.add_child(sandbox)
	sandbox._set_ex(0, true)
	sandbox.world.set_brain(1, null)
	for k: int in 30:
		await tree.physics_frame
	var mech = sandbox.mech_views[0]
	var r = sandbox.world.robots[0]
	var landed: Array[Vector3] = []
	mech.plunge_landed.connect(func(p: Vector3) -> void: landed.append(p))
	check(not mech.plunge(), "地面にいるときは急降下突きを出さない")
	r.agile_jump(sandbox.input.agile_drive.try_jump(true))
	for k: int in 10:
		await tree.physics_frame
	check(r.ground_ratio <= 0.0, "跳んで空中にいる")
	check(sandbox._attack(0), "空中で攻撃すると急降下突きを出す")
	check(mech.plunging() and mech.locked(), "降りている間は急降下突きの最中で、ほかの技は出ない")
	check(r.linear_velocity.y < -10.0, "真下へ一気に降りる（%.1f m/s）" % r.linear_velocity.y)
	for k: int in 60:
		await tree.physics_frame
		if not landed.is_empty():
			break
	check(landed.size() == 1, "地面に着いたら着地の一撃を1回出す")
	for k: int in 40:
		await tree.physics_frame
	check(mech.plunge_state == 0 and not mech.locked(), "払いきったら元に戻る")
	sandbox.queue_free()


## 吹き飛ばされると、飛ぶ向きへ傾いて手足を取り残し、倒れたら寝て、ルールで起こされたら手をついて起き上がる
func test_mech_is_blown_back_and_gets_up() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var sandbox: Node3D = (load("res://view/arena3d/sandbox_3d.tscn") as PackedScene).instantiate()
	tree.root.add_child(sandbox)
	sandbox._set_ex(0, true)
	# 手で運転していると機敏な操作が横の速さを決めてしまうので、CPU（頭脳なし）にしてどちらも動かさない
	sandbox._watch = true
	sandbox._apply_pilots()
	sandbox.world.set_brain(0, null)
	sandbox.world.set_brain(1, null)
	var mech = sandbox.mech_views[0]
	if mech == null or not mech.uses_model:
		check(false, "人型メカのモデルが読める")
		sandbox.queue_free()
		return
	for k: int in 40:
		await tree.physics_frame
	var r = sandbox.world.robots[0]
	check(not mech.knocked() and not mech.lying() and not mech.getting_up(), "ふだんは吹き飛び・寝ている・起き上がりのどれでもない")
	var chest: int = mech.skeleton.find_bone("chest")
	var before: Quaternion = mech.skeleton.get_bone_pose_rotation(chest)
	# 機体の後ろへ強く打ち上げる（ルールの側の吹き飛ばしと同じく、速さを書き換える）
	var back: Vector3 = -r.global_transform.basis.x
	r.linear_velocity += back * 9.0 + Vector3.UP * 5.0
	var tilt_max: float = 0.0
	var chest_max: float = 0.0
	var ok: bool = true
	for k: int in 20:
		await tree.physics_frame
		await tree.process_frame
		tilt_max = maxf(tilt_max, rad_to_deg(mech.global_transform.basis.y.normalized().angle_to(Vector3.UP)))
		chest_max = maxf(chest_max, rad_to_deg(before.angle_to(mech.skeleton.get_bone_pose_rotation(chest))))
		for i: int in mech.bone_count():
			var q: Quaternion = mech.skeleton.get_bone_pose_rotation(i)
			if not (is_finite(q.x) and is_finite(q.y) and is_finite(q.z) and is_finite(q.w)):
				ok = false
	check(mech.knocked(), "急に打たれて飛ぶと、吹き飛んでいる")
	check(tilt_max > 20.0, "胸から飛ぶ向きへ傾く（最大 %.0f°）" % tilt_max)
	check(chest_max > 10.0, "胴がのけぞる（胸の骨が最大 %.0f° 回る。背骨と分けて曲げる）" % chest_max)
	check(ok, "吹き飛んでいる間も骨の回転が NaN にならない")
	var landed: bool = false
	for k: int in 180:
		await tree.physics_frame
		if not mech.knocked():
			landed = true
			break
	check(landed, "着地すると吹き飛びが終わる")
	# 仰向けにひっくり返す → 寝る → ルールの起き上がりで体がまっすぐに戻る → 手をついて起き上がる
	var p: Vector3 = r.global_position
	BattleWorld._teleport(r, Transform3D(Basis(r.global_transform.basis.z, deg_to_rad(150.0)) * Basis(Vector3.UP, 0.3), p + Vector3.UP * 1.0))
	var lay: bool = false
	var rose: bool = false
	var stood: bool = false
	for k: int in 420:
		await tree.physics_frame
		await tree.process_frame
		lay = lay or mech.lying()
		if lay and mech.getting_up():
			rose = true
		if rose and not mech.getting_up():
			stood = true
			break
	check(lay, "ひっくり返ると寝る")
	check(rose, "ルールで起こされたら、起き上がりの動きをする")
	check(stood, "起き上がりの動きが終わる")
	check(mech.global_transform.basis.y.normalized().dot(Vector3.UP) > 0.95, "起き上がったらまっすぐ立つ")
	sandbox._set_ex(0, false)
	sandbox.queue_free()
