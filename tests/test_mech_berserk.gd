# 人型メカの暴走モード（view/arena3d/mech_berserk.gd）と、双剣の5連撃（mech_combo.gd の twin()・mech_moves.gd）のテスト。
# 4→5→4→5 を続けて押すと暴走し、咆哮 → 暴走 → オーバーヒート → 待ち → また暴走できる、の順に進むこと、
# 双剣の5連撃が順につながって段ごとに当たりの合図が出ること、暴走の姿勢の値が壊れないことを確かめる。
extends "res://tests/support/test_case.gd"

const MechBerserk := preload("res://view/arena3d/mech_berserk.gd")
const MechCombo := preload("res://view/arena3d/mech_combo.gd")
const MechMoves := preload("res://view/arena3d/mech_moves.gd")

const DT: float = 1.0 / 60.0


func _run(b: MechBerserk, sec: float) -> void:
	for k: int in roundi(sec / DT):
		b.update(DT)


func _command(b: MechBerserk, keys: Array, start: float, gap: float) -> bool:
	var ok: bool = false
	for i: int in keys.size():
		ok = b.press(int(keys[i]), start + gap * i)
	return ok


func test_command_starts_berserk() -> void:
	var b := MechBerserk.new()
	check(not b.press(4, 0.0) and not b.press(5, 0.2) and not b.press(4, 0.4), "途中までではまだ暴走しない")
	check(b.press(5, 0.6), "4→5→4→5 を続けて押すと暴走する")
	check_eq(b.state, MechBerserk.ROAR, "まず咆哮する")
	check(b.uncontrolled() and b.locked(), "咆哮の間は操縦できず、その場から動かない")
	check(b.events.has("roar"), "咆哮の合図が出る")


func test_slow_or_wrong_command_does_nothing() -> void:
	var b := MechBerserk.new()
	check(not _command(b, [4, 5, 4, 5], 0.0, MechBerserk.COMMAND_GAP + 0.1), "押す間があきすぎると暴走しない")
	check(not _command(b, [4, 5, 5, 4], 10.0, 0.2), "順番が違うと暴走しない")
	check(not _command(b, [5, 4, 4, 5], 20.0, 0.2), "5 から始めても暴走しない")
	check(_command(b, [4, 4, 5, 4, 5], 30.0, 0.2), "押し間違えても、そこから 4→5→4→5 になれば暴走する")


func test_rage_overheat_cooldown_cycle() -> void:
	var b := MechBerserk.new()
	_command(b, [4, 5, 4, 5], 0.0, 0.1)
	b.events.clear()
	_run(b, MechBerserk.ROAR_SEC * MechBerserk.SPLIT_FROM + 0.02)
	check(b.events.has("split"), "咆哮の途中で剣が割れる合図が出る")
	_run(b, MechBerserk.ROAR_SEC)
	check(b.raging(), "咆哮の後は突撃する")
	check(b.uncontrolled() and not b.locked(), "突撃の間は操縦できないが、動く")
	check_eq(b.heat(), 1.0, "突撃の間は真っ赤に光る")
	check_eq(b.split(), 1.0, "突撃の間は双剣")
	_run(b, MechBerserk.RAGE_SEC - MechBerserk.ROAR_SEC * 2.0 - 0.1)
	check(b.raging(), "暴走は約10秒続く")
	_run(b, MechBerserk.ROAR_SEC)
	check_eq(b.state, MechBerserk.OVERHEAT, "時間切れでオーバーヒートする")
	check(b.locked(), "オーバーヒートの間は動けない")
	_run(b, MechBerserk.OVERHEAT_SEC * MechBerserk.JOIN_TO + 0.05)
	check_eq(b.split(), 0.0, "オーバーヒートの初めに双剣を1本に戻す")
	check(b.events.has("join"), "剣を戻す合図が出る")
	_run(b, MechBerserk.OVERHEAT_SEC)
	check_eq(b.state, MechBerserk.COOLDOWN, "オーバーヒートの後は待ち")
	check(not b.uncontrolled(), "待ちの間は操縦できる")
	check_eq(b.heat(), 0.0, "赤い光は冷める")
	check(not _command(b, [4, 5, 4, 5], 100.0, 0.1), "待ちの間は暴走できない")
	_run(b, MechBerserk.COOLDOWN_SEC + 0.1)
	check_eq(b.state, MechBerserk.IDLE, "約20秒待つと、また暴走できる")
	check(b.events.has("ready"), "また暴走できる合図が出る")
	check(_command(b, [4, 5, 4, 5], 200.0, 0.1), "もう一度暴走できる")
	check_eq(b.status_text(), "暴走！", "計器の表示")


func test_twin_combo_chains_five_steps() -> void:
	var c = MechCombo.twin()
	var seen: Array[int] = []
	var hits: Array[int] = []
	for k: int in 240:
		c.press()
		c.update(DT)
		if c.playing >= 0 and (seen.is_empty() or seen[seen.size() - 1] != c.playing):
			seen.append(c.playing)
		hits.append_array(c.hits)
		c.hits.clear()
	check_eq(seen.slice(0, 5), [0, 1, 2, 3, 4], "右・左・右・左と打ち込み、最後に交差斬り")
	check_eq(hits.slice(0, 5), [0, 1, 2, 3, 4], "どの段も当たりの合図が1回ずつ出る")
	var total: float = 0.0
	for sec: float in MechCombo.TWIN_STEP_SEC:
		total += sec
	var normal: float = 0.0
	for sec: float in MechCombo.STEP_SEC:
		normal += sec
	check(total / 5.0 < normal / 3.0 * 0.6, "双剣の1段は通常の剣よりずっと速い")


func test_berserk_poses_are_finite() -> void:
	var ok: bool = true
	var poses: Array = [MechMoves.beast(), MechMoves.beast_run()]
	for k: int in 21:
		var u: float = k / 20.0
		poses.append(MechMoves.roar(u, MechMoves.stance()))
		poses.append(MechMoves.overheat(u, MechMoves.beast()))
		for step: int in MechCombo.TWIN_STEP_COUNT:
			poses.append(MechMoves.twin_sample(step, u, MechMoves.beast()))
	for p in poses:
		for v: Vector3 in [p.hip, p.lfoot, p.rfoot, p.hand, p.tip, p.edge, p.elbow, p.lhand, p.ltip, p.ledge, p.lelbow, p.larm]:
			if not (is_finite(v.x) and is_finite(v.y) and is_finite(v.z)):
				ok = false
		if absf(p.tip.length() - 1.0) > 1e-3 or absf(p.ltip.length() - 1.0) > 1e-3:
			ok = false
		if not (is_finite(p.yaw) and is_finite(p.lean) and is_finite(p.twin)):
			ok = false
	check(ok, "暴走の姿勢の値が壊れない（剣の向きは長さ 1）")
	check_eq(MechMoves.beast().twin, 1.0, "暴走の構えは左手にも剣を持つ")
	check_eq(MechMoves.overheat(1.0, MechMoves.beast()).twin, 0.0, "オーバーヒートの終わりには左手は剣を放している")
	# 左の斬り下ろしは、右の斬り下ろしを左右反転したもの
	var r = MechMoves.twin_sample(MechCombo.TWIN_RIGHT_1, 0.55, MechMoves.beast())
	var l = MechMoves.twin_sample(MechCombo.TWIN_LEFT_1, 0.55, MechMoves.beast())
	check(l.lhand.distance_to(r.hand * Vector3(-1, 1, 1)) < 1e-3, "左の段は右の段の左右反転")
	check(absf(l.yaw + r.yaw) < 1e-3, "左の段は胴を逆へひねる")
	check_eq(MechMoves.twin_active_hands(MechCombo.TWIN_CROSS, 0.6), 3, "交差斬りは両手で振る")
