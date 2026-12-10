# 3D物理の実験のCPUどうしの試合を、別々の世界（SubViewport）で何試合も同時に回して数える（docs/design-3d.md「テスト」）。
# tests/test_battle3d.gd と tools/battle3d_balance.gd が使う。物理の刻みを待つので、--fixed-fps 60 で回すと実時間を待たない。
extends RefCounted

const Data3D := preload("res://battle3d/data3d.gd")
const BattleWorld := preload("res://battle3d/battle_world.gd")
const MockBrain := preload("res://agent/mock_brain.gd")
const Rng := preload("res://core/rng.gd")

## 試合ごとに順に使う武器の組み合わせと、その呼び名
const LOADOUTS: Array = [["weapon_lifter"], ["weapon_rocket"], ["weapon_lifter", "weapon_rocket"], []]
const LOADOUT_NAMES: Array[String] = ["リフター", "ロケット", "リフター＋ロケット", "武器なし"]
## 試合ごとに順に使うスキルの組み合わせ（ブースターなし・あり）
const SKILLSETS: Array = [[], ["skill_booster"]]
const SKILLSET_NAMES: Array[String] = ["ブースターなし", "ブースターあり"]
## 試合ごとに順に使うプロンプト（今の仮の頭脳はキーワードで作風を決める）
const PROMPTS: Array[String] = [
	"相手が穴の近くに来たら穴に押し込め。それ以外は突撃しろ",
	"とにかく突撃して殴れ",
	"相手の後ろに回り込んで攻めろ",
	"慎重に戦え。HPが減ったら修理に行け",
	"距離をとって撃ちまくれ。弾が切れたら突っ込め。HPが減ったら修理に行け",
	"ガンガン攻めろ。相手が穴の近くなら押し込め",
]

## 落ちる前にこの秒数、相手と触れずダメージも受けていなければ「自分で落ちた」と数える
const SELF_FALL_SEC: float = 3.0

## 試合数、同時に回す数、種の始まり、ステージ、制限時間と機体のHP（0 なら rules.json のまま）
var matches: int = 50
var parallel: int = 25
var seed_base: int = 1000
var stage_id: String = "terrace"
var time_limit: float = 0.0
var max_hp: float = 0.0


## 全試合を回して、試合ごとの結果の配列を返す。各試合は辞書（_collect を参照）
func run(tree: SceneTree) -> Array[Dictionary]:
	var data := Data3D.new()
	if not data.load_dir():
		push_error("3Dのデータが読めない：%s" % ", ".join(data.errors))
		return []
	if max_hp > 0.0:
		data.robot_cfg()["max_hp"] = max_hp
	var out: Array[Dictionary] = []
	var k: int = 0
	while k < matches:
		var n: int = mini(parallel, matches - k)
		var holders: Array[SubViewport] = []
		var worlds: Array[BattleWorld] = []
		var setups: Array[Dictionary] = []
		for j: int in n:
			var vp := SubViewport.new()
			vp.own_world_3d = true
			tree.root.add_child(vp)
			var w := BattleWorld.new()
			vp.add_child(w)
			w.setup(data, stage_id, 2)
			if time_limit > 0.0:
				w.time_limit = time_limit
			var setup: Dictionary = _match_setup(k + j)
			for i: int in 2:
				w.set_weapons(i, LOADOUTS[setup["loadout"][i]])
				w.set_skills(i, SKILLSETS[setup["skillset"][i]])
				w.set_brain(i, MockBrain.new(Rng.new(seed_base + (k + j) * 2 + i)), PROMPTS[setup["prompt"][i]])
			holders.append(vp)
			worlds.append(w)
			setups.append(setup)
		var broken: Array[bool] = []
		broken.resize(n)
		broken.fill(false)
		var limit_frames: int = int((worlds[0].time_limit + 5.0) * 60.0)
		for f: int in limit_frames:
			await tree.physics_frame
			var all_over: bool = true
			for j: int in n:
				var w: BattleWorld = worlds[j]
				all_over = all_over and w.over
				for r in w.robots:
					if not (_finite(r.global_position) and _finite(r.linear_velocity) and _finite(r.angular_velocity)):
						broken[j] = true
			if all_over:
				break
		for j: int in n:
			out.append(_collect(k + j, worlds[j], setups[j], broken[j]))
		for vp: SubViewport in holders:
			vp.queue_free()
		await tree.process_frame  # 消した世界を片付けてから次へ
		k += n
	return out


## 試合 k の武器・スキル・プロンプトの組み合わせ（武器は4×4の16通りを順に回し、ブースターは16試合ごとに組み合わせを替える）
func _match_setup(k: int) -> Dictionary:
	var nl: int = LOADOUTS.size()
	var ns: int = SKILLSETS.size()
	var block: int = k / (nl * nl)
	return {
		"loadout": [k % nl, (k / nl + k) % nl],
		"skillset": [block % ns, (block / ns + block) % ns],
		"prompt": [(k * 2) % PROMPTS.size(), (k * 2 + 1) % PROMPTS.size()],
	}


## 試合1つの結果
func _collect(k: int, w: BattleWorld, setup: Dictionary, broken: bool) -> Dictionary:
	var count: Dictionary = {}
	var hits: int = 0
	for e: Dictionary in w.log:
		count[e["type"]] = int(count.get(e["type"], 0)) + 1
		if e["type"] == "explode" and float(e["damage"]) > 0.0:
			hits += 1
	# 自分で落ちた：落ちた側が、落ちる前の SELF_FALL_SEC 秒に相手と触れておらず、ダメージも受けていない
	var self_fall: bool = false
	if w.result.get("reason", "") == BattleWorld.REASON_FALL and int(w.result.get("winner", -1)) >= 0:
		var loser = w.rules[1 - int(w.result["winner"])]
		self_fall = maxf(loser.last_touch_t, loser.last_hit_t) < float(w.result["t"]) - SELF_FALL_SEC
	return {
		"index": k,
		"over": w.over,
		"reason": str(w.result.get("reason", "")),
		"winner": int(w.result.get("winner", -1)),
		"t": float(w.result.get("t", w.time)),
		"hp": [w.rules[0].hp_ratio(), w.rules[1].hp_ratio()],
		"loadout": setup["loadout"],
		"skillset": setup["skillset"],
		"broken": broken,
		"boosts": int(count.get("skill", 0)),
		"pads": int(count.get("boost_pad", 0)),
		"self_fall": self_fall,
		"fall_info": _fall_info(w),
		"rams": int(count.get("ram", 0)),
		"lifts": int(count.get("lift", 0)),
		"shots": int(count.get("shot", 0)),
		"hits": hits,
		"self_rights": int(count.get("self_right", 0)),
		"rescues": int(count.get("rescue", 0)),
		"unsticks": int(count.get("unstick", 0)),
		"stuck": [w.drivers[0].stuck_count, w.drivers[1].stuck_count],
	}


## 落ちた側の様子（落ちた場所、最後の方針、最後に乗った加速板とその時刻）。落下でなければ空
func _fall_info(w: BattleWorld) -> Dictionary:
	if w.result.get("reason", "") != BattleWorld.REASON_FALL or int(w.result.get("winner", -1)) < 0:
		return {}
	var loser: int = 1 - int(w.result["winner"])
	var pad: Dictionary = {}
	for e: Dictionary in w.log:
		if e["type"] == "boost_pad" and e["robot"] == loser:
			pad = e
	var p: Vector3 = w.robots[loser].global_position
	for e: Dictionary in w.log:
		if e["type"] == "over":
			p = e["pos"][loser]  # 決着したとき（落下線を越えたとき）の位置
	var collapse_t: float = -1.0
	for e: Dictionary in w.log:
		if e["type"] == "collapse":
			collapse_t = float(e["t"])
	return {"t": snappedf(float(w.result["t"]), 0.1), "pos": [snappedf(p.x, 0.1), snappedf(p.z, 0.1)],
		"intent": w.rules[loser].intent, "last_pad": pad.get("pad", -1), "pad_t": snappedf(float(pad.get("t", -1.0)), 0.1),
		"last_collapse_t": snappedf(collapse_t, 0.1), "flipped_wait": snappedf(w.rules[loser].flip_t, 0.1)}


## 結果の配列をまとめる。返す辞書：試合数、決着の内訳、引き分け、先に置かれた側（0番）の勝率、平均の試合時間、
## 武器の組み合わせごとの勝率、ロケットの命中率、1試合あたりの体当たり・持ち上げ・起き上がり・救出・抜け出しの回数
static func summarize(results: Array[Dictionary]) -> Dictionary:
	var n: int = results.size()
	var reasons: Dictionary = {}
	var draws: int = 0
	var wins0: int = 0
	var decided: int = 0
	var t_sum: float = 0.0
	var per_loadout: Dictionary = {}
	var per_skillset: Dictionary = {}
	var shots: int = 0
	var hits: int = 0
	var sums: Dictionary = {"rams": 0, "lifts": 0, "self_rights": 0, "rescues": 0, "unsticks": 0, "stuck": 0, "boosts": 0,
		"pads": 0}
	var self_falls: int = 0
	var broken: int = 0
	var unfinished: int = 0
	for r: Dictionary in results:
		reasons[r["reason"]] = int(reasons.get(r["reason"], 0)) + 1
		var w: int = r["winner"]
		if w < 0:
			draws += 1
		else:
			decided += 1
			if w == 0:
				wins0 += 1
		t_sum += float(r["t"])
		for i: int in 2:
			var name: String = LOADOUT_NAMES[r["loadout"][i]]
			var rec: Dictionary = per_loadout.get(name, {"games": 0, "wins": 0})
			rec["games"] = int(rec["games"]) + 1
			if w == i:
				rec["wins"] = int(rec["wins"]) + 1
			per_loadout[name] = rec
			var sname: String = SKILLSET_NAMES[r["skillset"][i]]
			var srec: Dictionary = per_skillset.get(sname, {"games": 0, "wins": 0})
			srec["games"] = int(srec["games"]) + 1
			if w == i:
				srec["wins"] = int(srec["wins"]) + 1
			per_skillset[sname] = srec
		shots += int(r["shots"])
		hits += int(r["hits"])
		if r["self_fall"]:
			self_falls += 1
		for key: String in ["rams", "lifts", "self_rights", "rescues", "unsticks", "boosts", "pads"]:
			sums[key] = int(sums[key]) + int(r[key])
		sums["stuck"] = int(sums["stuck"]) + int(r["stuck"][0]) + int(r["stuck"][1])
		if r["broken"]:
			broken += 1
		if not r["over"]:
			unfinished += 1
	var per_match: Dictionary = {}
	for key: String in sums:
		per_match[key] = float(sums[key]) / maxf(1.0, float(n))
	return {
		"matches": n,
		"unfinished": unfinished,
		"broken": broken,
		"reasons": reasons,
		"draws": draws,
		"side0_win_rate": float(wins0) / maxf(1.0, float(decided)),
		"avg_t": t_sum / maxf(1.0, float(n)),
		"per_loadout": per_loadout,
		"per_skillset": per_skillset,
		"self_falls": self_falls,
		"rocket_hit_rate": float(hits) / maxf(1.0, float(shots)),
		"per_match": per_match,
	}


## まとめを人が読める行にする
static func report_lines(s: Dictionary, wall_sec: float) -> PackedStringArray:
	var lines := PackedStringArray()
	var n: int = s["matches"]
	lines.append("試合数 %d（決着しなかった %d、数値が壊れた %d）　実時間 %.1f 秒（1試合あたり %.2f 秒）" % [n, s["unfinished"],
		s["broken"], wall_sec, wall_sec / maxf(1.0, float(n))])
	var parts := PackedStringArray()
	for reason: String in ["fall", "destroyed", "time"]:
		var c: int = int(s["reasons"].get(reason, 0))
		parts.append("%s %d（%.0f%%）" % [{"fall": "落下", "destroyed": "破壊", "time": "時間切れ"}[reason], c,
			100.0 * float(c) / maxf(1.0, float(n))])
	lines.append("決着：" + "　".join(parts) + "　引き分け %d　（落下のうち自分で落ちた %d）" % [s["draws"], s["self_falls"]])
	lines.append("先に置かれた側の勝率 %.0f%%　平均の試合時間 %.1f 秒" % [100.0 * float(s["side0_win_rate"]), s["avg_t"]])
	var lo := PackedStringArray()
	for name: String in LOADOUT_NAMES:
		var rec: Dictionary = s["per_loadout"].get(name, {"games": 0, "wins": 0})
		lo.append("%s %.0f%%（%d戦）" % [name, 100.0 * float(rec["wins"]) / maxf(1.0, float(rec["games"])), rec["games"]])
	lines.append("武器ごとの勝率：" + "　".join(lo))
	var so := PackedStringArray()
	for name: String in SKILLSET_NAMES:
		var rec: Dictionary = s["per_skillset"].get(name, {"games": 0, "wins": 0})
		so.append("%s %.0f%%（%d戦）" % [name, 100.0 * float(rec["wins"]) / maxf(1.0, float(rec["games"])), rec["games"]])
	lines.append("スキルごとの勝率：" + "　".join(so))
	var pm: Dictionary = s["per_match"]
	lines.append("1試合あたり：加速板 %.1f　ブースト %.1f　体当たり %.1f　持ち上げ %.1f　起き上がり %.1f　救出 %.2f　押し離し %.2f　段差の抜け出し %.1f　ロケットの命中率 %.0f%%" % [
		pm["pads"], pm["boosts"], pm["rams"], pm["lifts"], pm["self_rights"], pm["rescues"], pm["unsticks"], pm["stuck"],
		100.0 * float(s["rocket_hit_rate"])])
	return lines


static func _finite(v: Vector3) -> bool:
	return is_finite(v.x) and is_finite(v.y) and is_finite(v.z)
