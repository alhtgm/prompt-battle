# 人型メカの姿勢の表（見た目だけ）。構え・走り・ブースト、通常攻撃3段（縦切り・横切り・回転切り）とスキを、
# 「右手の位置・剣の向き・胴のひねり・腰と足の位置」で書き、時刻で混ぜて取り出す。骨への当てはめは mech3d_view.gd がする。
# 座標はメカのモデルの座標（前 +z、上 +y、機体の左 +x、倍率をかける前の m）。右手と剣の向きは胸の座標（胸と一緒に回る）。
extends RefCounted

const MechCombo := preload("res://view/arena3d/mech_combo.gd")


## 1つの姿勢
class Pose:
	## 腰（骨 pelvis）を休みの位置から動かす量。y を負にすると沈む
	var hip: Vector3 = Vector3.ZERO
	## 足首の位置を、立ちの位置から動かす量（左・右）
	var lfoot: Vector3 = Vector3.ZERO
	var rfoot: Vector3 = Vector3.ZERO
	## 胴のひねり（度。正で胸が左を向く＝右肩が前へ出る）と前傾（度）
	var yaw: float = 0.0
	var lean: float = 0.0
	## 体全体の向き（度。回転切りで1回転する）
	var root: float = 0.0
	## 右手の位置（右肩の休みの位置から。胸の座標）
	var hand: Vector3 = Vector3.ZERO
	## 剣の先の向きと、刃（剣の +y）の向き（胸の座標）
	var tip: Vector3 = Vector3.FORWARD
	var edge: Vector3 = Vector3.UP
	## 右肘を張り出す向き（胸の座標）
	var elbow: Vector3 = Vector3(-1.0, -0.5, -0.3)
	## 左腕：前へ振る・外へ開く・肘を曲げる（度）
	var larm: Vector3 = Vector3.ZERO

	func copy() -> Pose:
		var p := Pose.new()
		p.hip = hip
		p.lfoot = lfoot
		p.rfoot = rfoot
		p.yaw = yaw
		p.lean = lean
		p.root = root
		p.hand = hand
		p.tip = tip
		p.edge = edge
		p.elbow = elbow
		p.larm = larm
		return p

	## a と b を k（0〜1）で混ぜる。向きは混ぜてから長さを 1 に戻す
	static func mix(a: Pose, b: Pose, k: float) -> Pose:
		var p := Pose.new()
		p.hip = a.hip.lerp(b.hip, k)
		p.lfoot = a.lfoot.lerp(b.lfoot, k)
		p.rfoot = a.rfoot.lerp(b.rfoot, k)
		p.yaw = lerpf(a.yaw, b.yaw, k)
		p.lean = lerpf(a.lean, b.lean, k)
		p.root = lerpf(a.root, b.root, k)
		p.hand = a.hand.lerp(b.hand, k)
		p.tip = _nlerp(a.tip, b.tip, k)
		p.edge = _nlerp(a.edge, b.edge, k)
		p.elbow = _nlerp(a.elbow, b.elbow, k)
		p.larm = a.larm.lerp(b.larm, k)
		return p

	static func _nlerp(a: Vector3, b: Vector3, k: float) -> Vector3:
		var v: Vector3 = a.lerp(b, k)
		return v.normalized() if v.length_squared() > 1e-6 else b


## 区間の速さの付け方：なめらか（ゆっくり出てゆっくり止まる）・速く出る（振り抜き）・だんだん速く（振りかぶりから振り下ろしへ）・一定
const EASE_SMOOTH: int = 0
const EASE_OUT: int = 1
const EASE_IN: int = 2
const EASE_LINEAR: int = 3

## 構え（待機と歩き）：右手を腹の前に、剣先を少し上げて前へ向ける中段の構え。右足を前に半身、膝を少し曲げて腰を落とす
const STANCE: Dictionary = {
	"hip": Vector3(0.0, -0.1, 0.0), "lfoot": Vector3(0.0, 0.0, -0.16), "rfoot": Vector3(0.0, 0.0, 0.2),
	"yaw": 10.0, "lean": 6.0, "hand": Vector3(0.22, -0.4, 0.42), "tip": Vector3(0.22, 0.42, 1.0), "edge": Vector3(0.0, 1.0, -0.3),
	"elbow": Vector3(-1.0, -0.6, -0.3), "larm": Vector3(28.0, -12.0, 70.0),
}
## 速く走るとき：腰を落として前へ突っ込み、剣を右の腰へ下げて剣先を後ろ下へ流す。左腕は肘を直角に曲げて大きく振る
const RUN: Dictionary = {
	"hip": Vector3(0.0, -0.16, 0.06), "lfoot": Vector3.ZERO, "rfoot": Vector3.ZERO,
	"yaw": 0.0, "lean": 12.0, "hand": Vector3(0.08, -0.5, 0.12), "tip": Vector3(-0.25, -0.45, -0.85), "edge": Vector3(0.0, -0.85, 0.45),
	"elbow": Vector3(-1.0, -0.1, -0.7), "larm": Vector3(0.0, -5.0, 88.0),
}
## ブースト：前へのめり、剣を後ろへ引き、左腕も後ろへ
const DASH: Dictionary = {
	"yaw": -6.0, "lean": 8.0, "hand": Vector3(0.0, -0.45, -0.25), "tip": Vector3(-0.2, -0.3, -1.0), "edge": Vector3(0.0, 1.0, -0.3),
	"elbow": Vector3(-1.0, 0.2, -0.4), "larm": Vector3(-40.0, 15.0, 40.0),
}

## 攻撃の段ごとの区切り：[段の長さに対する割合, その区切りまでの速さの付け方, 姿勢（書いていない値は構えのまま）]。
## 最初の区切り（0）は振り始めたときの姿勢に置き換える（前の段の終わりから続けて振るため）。
## 重く力強く見せるため、どの段も「大きく振りかぶる → 一瞬溜める → 一気に振る（短い） → 体ごと深く振り抜く → 重さで沈んで止まる」の順にする
const MOVES: Array = [
	# 縦切り：体を反らせて剣を頭の後ろまで振りかぶり、溜めてから、右足を大きく踏み込んで真上から叩きつける
	[
		[0.0, EASE_SMOOTH, {}],
		[0.34, EASE_OUT, {"hip": Vector3(0.0, -0.05, -0.08), "lfoot": Vector3(0.0, 0.0, -0.2), "rfoot": Vector3(0.0, 0.0, 0.12),
			"yaw": 4.0, "lean": -14.0, "hand": Vector3(0.28, 0.4, 0.0), "tip": Vector3(0.05, 0.35, -0.94), "edge": Vector3(0.0, 0.94, 0.35),
			"elbow": Vector3(-1.0, 0.5, -0.4), "larm": Vector3(55.0, -5.0, 70.0)}],
		[0.44, EASE_SMOOTH, {"hip": Vector3(0.0, -0.07, -0.1), "lfoot": Vector3(0.0, 0.0, -0.2), "rfoot": Vector3(0.0, 0.0, 0.12),
			"yaw": 2.0, "lean": -17.0, "hand": Vector3(0.27, 0.42, -0.04), "tip": Vector3(0.05, 0.2, -0.98), "edge": Vector3(0.0, 0.98, 0.2),
			"elbow": Vector3(-1.0, 0.55, -0.4), "larm": Vector3(60.0, -5.0, 75.0)}],
		[0.5, EASE_IN, {"hip": Vector3(0.0, -0.1, 0.02), "lfoot": Vector3(0.0, 0.0, -0.24), "rfoot": Vector3(0.0, 0.0, 0.32),
			"yaw": 8.0, "lean": 0.0, "hand": Vector3(0.32, 0.34, 0.28), "tip": Vector3(0.05, 1.0, 0.1), "edge": Vector3(0.0, -0.1, 1.0),
			"elbow": Vector3(-1.0, 0.1, -0.3), "larm": Vector3(30.0, -5.0, 60.0)}],
		[0.56, EASE_LINEAR, {"hip": Vector3(0.0, -0.24, 0.14), "lfoot": Vector3(0.0, 0.0, -0.3), "rfoot": Vector3(0.0, 0.0, 0.5),
			"yaw": 12.0, "lean": 20.0, "hand": Vector3(0.3, 0.0, 0.5), "tip": Vector3(0.08, -0.25, 1.0), "edge": Vector3(0.0, -1.0, -0.25),
			"elbow": Vector3(-1.0, -0.4, -0.2), "larm": Vector3(-5.0, 10.0, 50.0)}],
		[0.7, EASE_OUT, {"hip": Vector3(0.0, -0.34, 0.18), "lfoot": Vector3(0.0, 0.0, -0.32), "rfoot": Vector3(0.0, 0.0, 0.52),
			"yaw": 12.0, "lean": 30.0, "hand": Vector3(0.24, -0.42, 0.42), "tip": Vector3(0.05, -0.85, 0.5), "edge": Vector3(0.0, -0.5, -0.85),
			"elbow": Vector3(-1.0, -0.6, -0.2), "larm": Vector3(-25.0, 15.0, 45.0)}],
		[1.0, EASE_SMOOTH, {"hip": Vector3(0.0, -0.29, 0.15), "lfoot": Vector3(0.0, 0.0, -0.32), "rfoot": Vector3(0.0, 0.0, 0.52),
			"yaw": 10.0, "lean": 24.0, "hand": Vector3(0.24, -0.38, 0.44), "tip": Vector3(0.1, -0.7, 0.7), "edge": Vector3(0.0, -0.7, -0.7),
			"elbow": Vector3(-1.0, -0.6, -0.2), "larm": Vector3(-10.0, 10.0, 50.0)}],
	],
	# 横切り：胴を右へ深くひねって後ろ足に体重を溜め、左足を踏み込みながら胸の高さで右から左へ大きく薙ぎ払い、胴が左へ回り切るまで振り抜く
	[
		[0.0, EASE_SMOOTH, {}],
		[0.36, EASE_OUT, {"hip": Vector3(0.0, -0.2, -0.05), "lfoot": Vector3(0.0, 0.0, 0.08), "rfoot": Vector3(0.0, 0.0, 0.0),
			"yaw": -60.0, "lean": 8.0, "hand": Vector3(-0.15, -0.08, 0.25), "tip": Vector3(-0.95, 0.12, -0.3), "edge": Vector3(-0.3, 0.0, 1.0),
			"elbow": Vector3(-1.0, -0.2, -0.6), "larm": Vector3(55.0, -20.0, 70.0)}],
		[0.46, EASE_SMOOTH, {"hip": Vector3(0.0, -0.22, -0.07), "lfoot": Vector3(0.0, 0.0, 0.1), "rfoot": Vector3(0.0, 0.0, 0.0),
			"yaw": -66.0, "lean": 9.0, "hand": Vector3(-0.17, -0.07, 0.22), "tip": Vector3(-0.9, 0.14, -0.42), "edge": Vector3(-0.42, 0.0, 0.9),
			"elbow": Vector3(-1.0, -0.2, -0.6), "larm": Vector3(60.0, -20.0, 72.0)}],
		[0.53, EASE_IN, {"hip": Vector3(0.0, -0.22, 0.04), "lfoot": Vector3(0.0, 0.0, 0.36), "rfoot": Vector3(0.0, 0.0, -0.08),
			"yaw": -22.0, "lean": 12.0, "hand": Vector3(0.05, -0.15, 0.5), "tip": Vector3(-0.6, 0.0, 0.8), "edge": Vector3(0.8, 0.0, 0.6),
			"elbow": Vector3(-1.0, -0.4, -0.3), "larm": Vector3(30.0, -5.0, 55.0)}],
		[0.58, EASE_LINEAR, {"hip": Vector3(0.0, -0.26, 0.1), "lfoot": Vector3(0.0, 0.0, 0.42), "rfoot": Vector3(0.0, 0.0, -0.14),
			"yaw": 15.0, "lean": 15.0, "hand": Vector3(0.27, -0.16, 0.5), "tip": Vector3(0.1, -0.05, 1.0), "edge": Vector3(1.0, 0.0, -0.1),
			"elbow": Vector3(-0.8, -0.6, 0.0), "larm": Vector3(0.0, 15.0, 50.0)}],
		[0.72, EASE_OUT, {"hip": Vector3(0.0, -0.3, 0.12), "lfoot": Vector3(0.0, 0.0, 0.44), "rfoot": Vector3(0.0, 0.0, -0.16),
			"yaw": 62.0, "lean": 18.0, "hand": Vector3(0.5, -0.2, 0.3), "tip": Vector3(0.9, -0.12, 0.4), "edge": Vector3(0.4, 0.0, -0.9),
			"elbow": Vector3(-0.3, -0.7, 0.6), "larm": Vector3(-30.0, 25.0, 40.0)}],
		[1.0, EASE_SMOOTH, {"hip": Vector3(0.0, -0.27, 0.1), "lfoot": Vector3(0.0, 0.0, 0.44), "rfoot": Vector3(0.0, 0.0, -0.16),
			"yaw": 60.0, "lean": 14.0, "hand": Vector3(0.45, -0.28, 0.3), "tip": Vector3(0.8, -0.3, -0.45), "edge": Vector3(-0.45, 0.0, -0.8),
			"elbow": Vector3(-0.3, -0.7, 0.6), "larm": Vector3(-25.0, 25.0, 45.0)}],
	],
	# 回転切り：深く沈んで胴を右へ限界までひねって溜め、剣を右へ伸ばしたまま体ごと1回転して周りを薙ぐ。
	# 勢いで少し回り過ぎてから戻り、前へ叩きつけるように大きく振り抜いて沈み込む
	[
		[0.0, EASE_SMOOTH, {}],
		[0.3, EASE_OUT, {"hip": Vector3(0.0, -0.4, -0.04), "lfoot": Vector3(0.05, 0.0, 0.38), "rfoot": Vector3(-0.05, 0.0, -0.28),
			"yaw": -70.0, "lean": 16.0, "hand": Vector3(-0.05, -0.42, 0.12), "tip": Vector3(-0.8, -0.3, -0.5), "edge": Vector3(-0.55, 0.0, 0.8),
			"elbow": Vector3(-1.0, 0.0, -0.5), "larm": Vector3(60.0, -25.0, 75.0)}],
		[0.4, EASE_SMOOTH, {"hip": Vector3(0.0, -0.43, -0.05), "lfoot": Vector3(0.05, 0.0, 0.38), "rfoot": Vector3(-0.05, 0.0, -0.28),
			"yaw": -76.0, "lean": 18.0, "hand": Vector3(-0.06, -0.43, 0.1), "tip": Vector3(-0.75, -0.32, -0.58), "edge": Vector3(-0.6, 0.0, 0.78),
			"elbow": Vector3(-1.0, 0.0, -0.5), "larm": Vector3(65.0, -25.0, 78.0)}],
		[0.47, EASE_IN, {"hip": Vector3(0.0, -0.3, 0.0), "lfoot": Vector3(0.05, 0.0, 0.32), "rfoot": Vector3(-0.05, 0.0, -0.22),
			"yaw": -40.0, "lean": 8.0, "root": 50.0, "hand": Vector3(-0.5, -0.2, 0.2), "tip": Vector3(-1.0, 0.05, 0.2), "edge": Vector3(0.2, 0.0, 1.0),
			"elbow": Vector3(-0.3, 1.0, -0.3), "larm": Vector3(20.0, 35.0, 40.0)}],
		[0.7, EASE_LINEAR, {"hip": Vector3(0.0, -0.26, 0.0), "lfoot": Vector3(0.05, 0.0, 0.32), "rfoot": Vector3(-0.05, 0.0, -0.22),
			"yaw": -20.0, "lean": 5.0, "root": 290.0, "hand": Vector3(-0.5, -0.18, 0.2), "tip": Vector3(-1.0, 0.08, 0.15), "edge": Vector3(0.15, 0.0, 1.0),
			"elbow": Vector3(-0.3, 1.0, -0.3), "larm": Vector3(10.0, 45.0, 30.0)}],
		[0.84, EASE_OUT, {"hip": Vector3(0.0, -0.38, 0.1), "lfoot": Vector3(0.05, 0.0, 0.38), "rfoot": Vector3(-0.05, 0.0, -0.24),
			"yaw": 40.0, "lean": 24.0, "root": 375.0, "hand": Vector3(0.3, -0.25, 0.45), "tip": Vector3(0.7, -0.25, 0.65), "edge": Vector3(0.7, 0.0, -0.7),
			"elbow": Vector3(-0.5, -0.7, 0.4), "larm": Vector3(-35.0, 30.0, 40.0)}],
		[1.0, EASE_SMOOTH, {"hip": Vector3(0.0, -0.4, 0.08), "lfoot": Vector3(0.05, 0.0, 0.38), "rfoot": Vector3(-0.05, 0.0, -0.24),
			"yaw": 44.0, "lean": 28.0, "root": 360.0, "hand": Vector3(0.35, -0.42, 0.35), "tip": Vector3(0.6, -0.6, 0.5), "edge": Vector3(0.6, 0.3, -0.7),
			"elbow": Vector3(-0.5, -0.7, 0.4), "larm": Vector3(-35.0, 30.0, 35.0)}],
	],
]
## 回転切りの後のスキ：振り抜いた姿勢のまま肩で息をして沈み込み、後半で構えへ戻る。戻り始める割合と、沈む量
const RECOVER_BACK_AT: float = 0.65
const RECOVER_SAG := Vector3(0.0, -0.06, 0.0)
const RECOVER_LEAN: float = 8.0
## 剣を振っている（刃の軌跡を出す）区間。各段の長さに対する割合
const ACTIVE: Array = [[0.45, 0.74], [0.47, 0.76], [0.42, 0.9]]
## 踏み込みで足を上げる高さ（足の前後の動き 1 m あたり）と上限
const STEP_LIFT_PER_M: float = 0.6
const STEP_LIFT_MAX: float = 0.16

static var _cache: Dictionary = {}


## 構え・走り・ブーストの姿勢
static func stance() -> Pose:
	return _pose_of("stance", STANCE)


static func run() -> Pose:
	return _pose_of("run", RUN)


static func dash() -> Pose:
	return _pose_of("dash", DASH)


## 段 step を進み u（0〜1）で振っている姿勢。from は振り始めたときの姿勢
static func sample(step: int, u: float, from: Pose) -> Pose:
	var keys: Array = MOVES[step]
	var prev: Pose = from
	var prev_u: float = 0.0
	for k: int in range(1, keys.size()):
		var key: Array = keys[k]
		var cur: Pose = _pose_of("m%d_%d" % [step, k], key[2])
		var ku: float = key[0]
		if u <= ku or k == keys.size() - 1:
			var w: float = clampf((u - prev_u) / maxf(ku - prev_u, 1e-4), 0.0, 1.0)
			var p: Pose = Pose.mix(prev, cur, _ease(w, key[1]))
			# 踏み込み：足が前後に動く区間では、その足を少し上げる
			var arc: float = sin(PI * w)
			p.lfoot.y += minf(STEP_LIFT_MAX, absf(cur.lfoot.z - prev.lfoot.z) * STEP_LIFT_PER_M) * arc
			p.rfoot.y += minf(STEP_LIFT_MAX, absf(cur.rfoot.z - prev.rfoot.z) * STEP_LIFT_PER_M) * arc
			return p
		prev = cur
		prev_u = ku
	return prev.copy()


## 回転切りの後のスキの姿勢（k は 0〜1 の進み）。振り抜いた姿勢 end から沈み込み、後半で構え rest へ戻る
static func recover(end: Pose, rest: Pose, k: float) -> Pose:
	var sag: Pose = end.copy()
	sag.root = 0.0
	sag.hip += RECOVER_SAG
	sag.lean += RECOVER_LEAN
	if k < RECOVER_BACK_AT:
		var w: float = smoothstep(0.0, 1.0, k / RECOVER_BACK_AT)
		var start: Pose = end.copy()
		start.root = 0.0
		return Pose.mix(start, sag, w)
	return Pose.mix(sag, rest, smoothstep(RECOVER_BACK_AT, 1.0, k))


## 段 step の最後の姿勢
static func end_pose(step: int) -> Pose:
	var keys: Array = MOVES[step]
	return _pose_of("m%d_%d" % [step, keys.size() - 1], keys[keys.size() - 1][2])


## 段 step の進み u が、剣を振っている区間か
static func is_active(step: int, u: float) -> bool:
	var a: Array = ACTIVE[step]
	return u >= float(a[0]) and u <= float(a[1])


static func _ease(w: float, kind: int) -> float:
	match kind:
		EASE_OUT:
			return 1.0 - (1.0 - w) * (1.0 - w)
		EASE_IN:
			return w * w
		EASE_LINEAR:
			return w
	return smoothstep(0.0, 1.0, w)


## 辞書から姿勢を作る（書いていない値は構えのまま）。一度作ったものは覚えておく
static func _pose_of(id: String, d: Dictionary) -> Pose:
	if _cache.has(id):
		return _cache[id]
	var p := Pose.new()
	if id != "stance":
		p = _pose_of("stance", STANCE).copy()
	for key: String in d:
		p.set(key, d[key])
	p.tip = p.tip.normalized()
	p.edge = p.edge.normalized()
	p.elbow = p.elbow.normalized()
	_cache[id] = p
	return p
