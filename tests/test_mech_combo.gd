# 人型メカの通常攻撃（view/arena3d/mech_combo.gd・mech_moves.gd）のテスト。押すと回転斬り → 回転連撃 → 水平斬りの順に出て（1回転ごとに当たり）、強攻撃は回転を打ち切って竜巻・突き払いを出し、
# 振っている途中の押しは覚えておいて次の段へつながり、間があくと1段目に戻り、3段目の後はスキで動けないことを確かめる。
# 姿勢の表から取り出した値が壊れない（NaN にならない）ことも確かめる。
extends "res://tests/support/test_case.gd"

const MechCombo := preload("res://view/arena3d/mech_combo.gd")
const MechMoves := preload("res://view/arena3d/mech_moves.gd")

const DT: float = 1.0 / 60.0


func _run(c: MechCombo, sec: float) -> void:
	var n: int = roundi(sec / DT)
	for k: int in n:
		c.update(DT)


func test_press_starts_first_step_and_chains_in_order() -> void:
	var c := MechCombo.new()
	check(c.press(), "止まっているときに押すと振る")
	check_eq(c.playing, MechCombo.VERTICAL, "1段目は回転斬り")
	# 振り始めてすぐの連打は捨てる
	check(not c.press(), "振り始めの直後の押しは受け付けない")
	_run(c, MechCombo.STEP_SEC[0] * 0.3)
	check(c.press(), "振っている途中の押しを覚える")
	_run(c, MechCombo.STEP_SEC[0] * 0.5)
	check_eq(c.playing, MechCombo.HORIZONTAL, "つなぎの時刻で2段目の回転連撃へ移る")
	_run(c, MechCombo.STEP_SEC[1] * 0.3)
	c.press()
	_run(c, MechCombo.STEP_SEC[1] * 0.5)
	check_eq(c.playing, MechCombo.SPIN, "3段目は水平斬り")
	check(not c.press(), "水平斬りの途中の押しは覚えない（最後まで振り切る）")


func test_each_step_reports_one_hit() -> void:
	var c := MechCombo.new()
	var seen: Array[int] = []
	for k: int in 240:
		c.press()
		c.update(DT)
		seen.append_array(c.hits)
		c.hits.clear()
	check_eq(seen.slice(0, 5), [0, 0, 1, 1, 2], "1回転ごとに当たりの合図が出る（回転斬り 2・回転連撃 2・水平斬り 1）")


func test_combo_resets_after_pause() -> void:
	var c := MechCombo.new()
	c.press()
	_run(c, MechCombo.STEP_SEC[0] + 0.05)
	check_eq(c.playing, -1, "押さなければ1段で終わる")
	check_eq(c.next_step, MechCombo.HORIZONTAL, "すぐ押せば次は回転連撃")
	_run(c, MechCombo.RESET_SEC * 0.5)
	c.press()
	check_eq(c.playing, MechCombo.HORIZONTAL, "間が短ければ2段目から続く")
	_run(c, MechCombo.STEP_SEC[1] + 0.05 + MechCombo.RESET_SEC + 0.05)
	check_eq(c.next_step, MechCombo.VERTICAL, "間があくと1段目に戻る")
	c.press()
	check_eq(c.playing, MechCombo.VERTICAL, "戻ったあとは回転斬りから")


func test_spin_leaves_recovery_lock() -> void:
	var c := MechCombo.new()
	var locked_sec: float = 0.0
	var pressed_in_lock: bool = false
	var spin_seen: bool = false
	for k: int in 240:
		var ok: bool = c.press()
		if c.locked() and ok:
			pressed_in_lock = true
		c.update(DT)
		spin_seen = spin_seen or c.playing == MechCombo.SPIN
		if c.locked():
			locked_sec += DT
		elif spin_seen and locked_sec > 0.0:
			break
	check(spin_seen, "押し続けると水平斬りまで出る")
	check(absf(locked_sec - MechCombo.RECOVER_SEC) < 0.05, "水平斬りの後にスキがある（%.2f 秒）" % locked_sec)
	check(not pressed_in_lock, "スキの間は攻撃を受け付けない")
	check_eq(c.next_step, MechCombo.VERTICAL, "スキの後は1段目から")
	check_eq(c.status_text(), "次：回転斬り", "計器の表示")


func test_hitstop_pauses_swing() -> void:
	var c := MechCombo.new()
	c.press()
	_run(c, 0.1)
	var t0: float = c.t
	c.hitstop(0.05)
	c.update(0.03)
	check_eq(c.t, t0, "ヒットストップの間は振りが止まる")
	c.update(0.03)
	check(c.t > t0, "ヒットストップが終わると振りが進む")


func test_pose_table_is_finite() -> void:
	var ok: bool = true
	for step: int in MechCombo.STEP_COUNT:
		for k: int in 41:
			var p = MechMoves.sample(step, k / 40.0, MechMoves.stance())
			for v: Vector3 in [p.hip, p.lfoot, p.rfoot, p.hand, p.tip, p.edge, p.elbow, p.larm]:
				if not (is_finite(v.x) and is_finite(v.y) and is_finite(v.z)):
					ok = false
			if not (is_finite(p.yaw) and is_finite(p.lean) and is_finite(p.root)):
				ok = false
			if absf(p.tip.length() - 1.0) > 1e-3:
				ok = false
	check(ok, "攻撃の姿勢の値が壊れない（剣の向きは長さ 1）")
	check(absf(MechMoves.sample(MechCombo.TORNADO, 1.0, MechMoves.stance()).root - 360.0) < 0.01, "竜巻は体ごと1回転する")
	var r = MechMoves.recover(MechMoves.end_pose(MechCombo.SPIN), MechMoves.stance(), 1.0)
	check(r.hand.distance_to(MechMoves.stance().hand) < 1e-3, "スキの終わりには構えに戻る")


func test_heavy_cancels_spin_and_recovers() -> void:
	var c := MechCombo.new()
	c.press()
	_run(c, MechCombo.STEP_SEC[0] * 0.5)
	check(c.press_heavy(MechCombo.TORNADO), "弱攻撃の回転の途中で強攻撃を押すと受け付ける")
	check_eq(c.playing, MechCombo.TORNADO, "回転を打ち切ってすぐ竜巻を出す")
	check(not c.press_heavy(MechCombo.THRUST), "強攻撃の途中は別の強攻撃を出さない")
	check(not c.press(), "強攻撃の途中の弱攻撃は覚えない")
	var hits: int = 0
	for k: int in 120:
		c.update(DT)
		hits += c.hits.size()
		c.hits.clear()
		if c.locked():
			break
	check_eq(hits, 3, "竜巻は3回当たる")
	check(c.locked() and absf(c.recover_total - MechCombo.TORNADO_RECOVER_SEC) < 1e-4, "竜巻の後はスキ")
	_run(c, MechCombo.TORNADO_RECOVER_SEC + 0.05)
	check(c.press_heavy(MechCombo.THRUST), "スキの後は突き払いを出せる")
	_run(c, MechCombo.STEP_SEC[MechCombo.THRUST] + 0.05)
	check(not c.locked() and c.playing == -1, "突き払いの後はスキがない")
