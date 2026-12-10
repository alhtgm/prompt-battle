# 人型メカの姿勢の表（見た目だけ）。構え・走り・ブースト、通常攻撃3段（両刃の剣：斬り上げ・後ろの刃の振り下ろし・風車回転）とスキを、
# 「右手の位置・剣の向き・胴のひねり・腰と足の位置」で書き、時刻で混ぜて取り出す。骨への当てはめは mech3d_view.gd がする。
# 座標はメカのモデルの座標（前 +z、上 +y、機体の左 +x、倍率をかける前の m）。右手と剣の向きは胸の座標（胸と一緒に回る）。
# 暴走モードの姿勢（獣のような前のめりの構えと走り・咆哮・オーバーヒート）と、双剣の5連撃もここに書く。双剣のときは左手も剣を持つ（twin = 1）。
# 吹き飛ばされた姿勢（後ろへ・前へ）、倒れて寝ている姿勢、手をついて起き上がる動きもここに書く。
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
	## 両刃の剣を、平らな面の向き（剣の x 軸）を軸に回す角度（度）。正で剣の先が刃の上側（edge）の向きへ回る。
	## 剣の先を下（tip）・刃を前（edge）にしておくと、0 で前の刃が下、90 で前、180 で上、270 で後ろを向く（体の右横で車輪のように回る）
	var twirl: float = 0.0
	## 左手で両刃の剣の後ろ側の持ち手を握る度合い（0〜1。構えで両手持ちにする）
	var lgrip: float = 0.0
	## 左腕：前へ振る・外へ開く・肘を曲げる（度）。剣を持たないとき（twin = 0）に使う
	var larm: Vector3 = Vector3.ZERO
	## 左手で剣を持つとき：左手の位置（左肩の休みの位置から。胸の座標）、剣の先と刃の向き、左肘を張り出す向き
	var lhand: Vector3 = Vector3(-0.22, -0.4, 0.42)
	var ltip: Vector3 = Vector3.FORWARD
	var ledge: Vector3 = Vector3.UP
	var lelbow: Vector3 = Vector3(1.0, -0.5, -0.3)
	## 左腕を、左手の剣の位置へ合わせる度合い（0：larm で振る → 1：左手で剣を持つ）
	var twin: float = 0.0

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
		p.twirl = twirl
		p.lgrip = lgrip
		p.larm = larm
		p.lhand = lhand
		p.ltip = ltip
		p.ledge = ledge
		p.lelbow = lelbow
		p.twin = twin
		return p

	## 左右を入れ替えた姿勢（右の技から左の技を作る）
	func mirrored() -> Pose:
		var p := copy()
		var m := Vector3(-1.0, 1.0, 1.0)
		p.hip = hip * m
		p.lfoot = rfoot * m
		p.rfoot = lfoot * m
		p.yaw = -yaw
		p.root = -root
		p.hand = lhand * m
		p.lhand = hand * m
		p.tip = ltip * m
		p.ltip = tip * m
		p.edge = ledge * m
		p.ledge = edge * m
		p.elbow = lelbow * m
		p.lelbow = elbow * m
		p.twirl = -twirl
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
		p.twirl = lerpf(a.twirl, b.twirl, k)
		p.lgrip = lerpf(a.lgrip, b.lgrip, k)
		p.larm = a.larm.lerp(b.larm, k)
		p.lhand = a.lhand.lerp(b.lhand, k)
		p.ltip = _nlerp(a.ltip, b.ltip, k)
		p.ledge = _nlerp(a.ledge, b.ledge, k)
		p.lelbow = _nlerp(a.lelbow, b.lelbow, k)
		p.twin = lerpf(a.twin, b.twin, k)
		return p

	static func _nlerp(a: Vector3, b: Vector3, k: float) -> Vector3:
		var v: Vector3 = a.lerp(b, k)
		return v.normalized() if v.length_squared() > 1e-6 else b


## 区間の速さの付け方：なめらか（ゆっくり出てゆっくり止まる）・速く出る（振り抜き）・だんだん速く（振りかぶりから振り下ろしへ）・一定
const EASE_SMOOTH: int = 0
const EASE_OUT: int = 1
const EASE_IN: int = 2
const EASE_LINEAR: int = 3

## 両刃の剣を車輪のように回す向きの基準：剣の先を真下、刃の上側を前。剣の回る面は体の右横の縦の面（twirl の角度で回す）
const WHEEL_TIP := Vector3(0.08, -1.0, 0.0)
const WHEEL_EDGE := Vector3(0.0, 0.0, 1.0)

## 構え（待機と歩き）：両刃の剣の持ち手を両手で握り、体の前で斜めに構える（前の刃は右下、後ろの刃は左上。ツインブレードの基本の構え）。
## 右足を前に半身、膝を少し曲げて腰を落とす
const STANCE: Dictionary = {
	"hip": Vector3(0.0, -0.12, 0.0), "lfoot": Vector3(0.0, 0.0, -0.16), "rfoot": Vector3(0.0, 0.0, 0.2),
	"yaw": 8.0, "lean": 6.0, "hand": Vector3(0.39, -0.17, 0.33), "tip": Vector3(-0.5, -0.84, 0.2), "edge": Vector3(-0.84, 0.5, 0.0), "twirl": 0.0,
	"elbow": Vector3(-1.0, -0.7, -0.2), "larm": Vector3(28.0, -12.0, 70.0), "lgrip": 1.0,
	"lhand": Vector3(-0.22, -0.4, 0.42), "ltip": Vector3(-0.22, 0.42, 1.0), "ledge": Vector3(0.0, 1.0, -0.3), "lelbow": Vector3(1.0, -0.6, -0.3),
}
## 速く走るとき：腰を落として前へ突っ込み、両刃の剣を体の右横で水平に近く持つ（前の刃は前、後ろの刃は後ろ）。左腕は肘を直角に曲げて大きく振る
const RUN: Dictionary = {
	"hip": Vector3(0.0, -0.16, 0.06), "lfoot": Vector3.ZERO, "rfoot": Vector3.ZERO,
	"yaw": 0.0, "lean": 12.0, "hand": Vector3(-0.22, -0.5, 0.1), "tip": WHEEL_TIP, "edge": WHEEL_EDGE, "twirl": 78.0,
	"elbow": Vector3(-1.0, -0.1, -0.7), "larm": Vector3(0.0, -5.0, 88.0),
}
## ブースト：前へのめり、剣を上へ回して後ろへ倒す（前の刃は後ろ下、後ろの刃は前上へ流れる）。左腕も後ろへ
const DASH: Dictionary = {
	"yaw": -6.0, "lean": 8.0, "hand": Vector3(-0.24, -0.45, -0.1), "tip": WHEEL_TIP, "edge": WHEEL_EDGE, "twirl": 278.0,
	"elbow": Vector3(-1.0, 0.2, -0.4), "larm": Vector3(-40.0, 15.0, 40.0),
}

## 暴走の構え：腰を深く落として大きく前へのめり、両手の剣を低く前へ突き出す獣の構え
const BEAST: Dictionary = {
	"hip": Vector3(0.0, -0.32, 0.06), "lfoot": Vector3(0.05, 0.0, -0.14), "rfoot": Vector3(-0.05, 0.0, 0.16),
	"yaw": 0.0, "lean": 30.0, "hand": Vector3(-0.12, -0.42, 0.24), "tip": Vector3(-0.35, -0.3, 0.88), "edge": Vector3(0.0, 1.0, 0.35),
	"elbow": Vector3(-1.0, 0.35, -0.4), "lhand": Vector3(0.12, -0.42, 0.24), "ltip": Vector3(0.35, -0.3, 0.88), "ledge": Vector3(0.0, 1.0, 0.35),
	"lelbow": Vector3(1.0, 0.35, -0.4), "twin": 1.0,
}
## 暴走の走り：さらに前へ突っ込み、両手の剣を後ろへ流して低く走る
const BEAST_RUN: Dictionary = {
	"hip": Vector3(0.0, -0.26, 0.12), "lfoot": Vector3.ZERO, "rfoot": Vector3.ZERO,
	"yaw": 0.0, "lean": 26.0, "hand": Vector3(-0.16, -0.5, -0.16), "tip": Vector3(-0.3, -0.3, -0.9), "edge": Vector3(0.0, 1.0, -0.3),
	"elbow": Vector3(-1.0, 0.25, -0.3), "lhand": Vector3(0.16, -0.5, -0.16), "ltip": Vector3(0.3, -0.3, -0.9), "ledge": Vector3(0.0, 1.0, -0.3),
	"lelbow": Vector3(1.0, 0.25, -0.3), "twin": 1.0,
}
## 咆哮（暴走に入る）：剣を立てて左手で後ろの刃の持ち手を掴み → 両手を左右へ振り広げて持ち手の真ん中で外し、胸を反らせて吼え → 獣の構えへ沈む。roar_progress で進める
const ROAR_KEYS: Array = [
	[0.0, EASE_SMOOTH, {}],
	[0.3, EASE_OUT, {"hip": Vector3(0.0, -0.12, 0.0), "lean": -4.0, "yaw": 0.0,
		"hand": Vector3(0.34, -0.12, 0.42), "tip": Vector3(0.0, 1.0, 0.12), "edge": Vector3(0.0, 0.0, 1.0), "elbow": Vector3(-1.0, -0.3, -0.2),
		"lhand": Vector3(-0.46, -0.31, 0.44), "ltip": Vector3(0.0, 1.0, 0.12), "ledge": Vector3(0.0, 0.0, 1.0), "lelbow": Vector3(1.0, -0.3, -0.2), "twin": 1.0}],
	[0.38, EASE_SMOOTH, {"hip": Vector3(0.0, -0.16, 0.0), "lean": -8.0, "yaw": 0.0,
		"hand": Vector3(0.33, -0.1, 0.4), "tip": Vector3(0.0, 1.0, 0.1), "edge": Vector3(0.0, 0.0, 1.0), "elbow": Vector3(-1.0, -0.3, -0.2),
		"lhand": Vector3(-0.45, -0.29, 0.42), "ltip": Vector3(0.0, 1.0, 0.1), "ledge": Vector3(0.0, 0.0, 1.0), "lelbow": Vector3(1.0, -0.3, -0.2), "twin": 1.0}],
	[0.55, EASE_OUT, {"hip": Vector3(0.0, -0.22, -0.04), "lean": -22.0, "yaw": 0.0, "lfoot": Vector3(0.08, 0.0, -0.1), "rfoot": Vector3(-0.08, 0.0, 0.1),
		"hand": Vector3(-0.5, 0.12, 0.12), "tip": Vector3(-0.9, 0.35, 0.25), "edge": Vector3(0.0, 1.0, 0.0), "elbow": Vector3(-0.3, -1.0, -0.2),
		"lhand": Vector3(0.5, 0.12, 0.12), "ltip": Vector3(0.9, 0.35, 0.25), "ledge": Vector3(0.0, 1.0, 0.0), "lelbow": Vector3(0.3, -1.0, -0.2), "twin": 1.0}],
	[0.78, EASE_SMOOTH, {"hip": Vector3(0.0, -0.24, -0.05), "lean": -26.0, "yaw": 0.0, "lfoot": Vector3(0.08, 0.0, -0.1), "rfoot": Vector3(-0.08, 0.0, 0.1),
		"hand": Vector3(-0.5, 0.2, 0.1), "tip": Vector3(-0.85, 0.5, 0.2), "edge": Vector3(0.0, 1.0, 0.0), "elbow": Vector3(-0.3, -1.0, -0.2),
		"lhand": Vector3(0.5, 0.2, 0.1), "ltip": Vector3(0.85, 0.5, 0.2), "ledge": Vector3(0.0, 1.0, 0.0), "lelbow": Vector3(0.3, -1.0, -0.2), "twin": 1.0}],
	[1.0, EASE_IN, BEAST],
]
## オーバーヒート：両手を合わせて双剣を1本に戻し → 左手を放し、剣先を地面へ垂らして前のめりに力尽きる。overheat_progress で進める
const OVERHEAT_KEYS: Array = [
	[0.0, EASE_SMOOTH, {}],
	[0.3, EASE_SMOOTH, {"hip": Vector3(0.0, -0.2, 0.0), "lean": 8.0, "yaw": 0.0,
		"hand": Vector3(0.34, -0.25, 0.42), "tip": Vector3(0.0, 0.9, 0.4), "edge": Vector3(0.0, -0.4, 0.9), "elbow": Vector3(-1.0, -0.3, -0.2),
		"lhand": Vector3(-0.46, -0.42, 0.4), "ltip": Vector3(0.0, 0.9, 0.4), "ledge": Vector3(0.0, -0.4, 0.9), "lelbow": Vector3(1.0, -0.3, -0.2), "twin": 1.0}],
	[0.5, EASE_SMOOTH, {"hip": Vector3(0.0, -0.36, 0.04), "lean": 34.0, "yaw": 6.0, "lfoot": Vector3(0.06, 0.0, -0.1), "rfoot": Vector3(-0.04, 0.0, 0.14),
		"hand": Vector3(0.12, -0.52, 0.32), "tip": Vector3(0.08, -0.85, 0.5), "edge": Vector3(0.0, 0.5, 0.85), "elbow": Vector3(-1.0, -0.4, -0.2),
		"larm": Vector3(12.0, -4.0, 18.0), "twin": 0.0}],
	[1.0, EASE_SMOOTH, {"hip": Vector3(0.0, -0.42, 0.05), "lean": 40.0, "yaw": 6.0, "lfoot": Vector3(0.06, 0.0, -0.1), "rfoot": Vector3(-0.04, 0.0, 0.14),
		"hand": Vector3(0.12, -0.55, 0.3), "tip": Vector3(0.08, -0.9, 0.42), "edge": Vector3(0.0, 0.42, 0.9), "elbow": Vector3(-1.0, -0.4, -0.2),
		"larm": Vector3(8.0, -2.0, 12.0), "twin": 0.0}],
]

## 吹き飛ばされたとき（前から打たれて後ろへ飛ぶ）：胸から先に飛んでのけぞり、手足と剣は打たれた側（前）へ取り残される
const BLOWN_BACK: Dictionary = {
	"hip": Vector3(0.0, -0.06, -0.08), "lfoot": Vector3(0.06, 0.34, 0.42), "rfoot": Vector3(-0.04, 0.16, 0.3),
	"yaw": 0.0, "lean": -30.0, "hand": Vector3(0.3, 0.1, 0.5), "tip": Vector3(0.1, 0.75, 0.65), "edge": Vector3(0.0, 0.65, -0.75),
	"elbow": Vector3(-1.0, -0.2, 0.0), "larm": Vector3(70.0, -35.0, 25.0), "lgrip": 0.0,
}
## 後ろから打たれて前へ飛ぶ：体を丸めて前へのめり、手足と剣は後ろへ流れる
const BLOWN_FRONT: Dictionary = {
	"hip": Vector3(0.0, -0.1, 0.08), "lfoot": Vector3(0.06, 0.3, -0.4), "rfoot": Vector3(-0.04, 0.42, -0.25),
	"yaw": 0.0, "lean": 32.0, "hand": Vector3(0.1, -0.15, -0.35), "tip": Vector3(0.2, -0.3, -0.93), "edge": Vector3(0.0, 1.0, -0.3),
	"elbow": Vector3(-1.0, 0.3, 0.2), "larm": Vector3(-55.0, -30.0, 20.0), "lgrip": 0.0,
}
## 倒れて寝ている：力が抜けて、手足と剣を投げ出す
const DOWN: Dictionary = {
	"hip": Vector3(0.0, -0.2, 0.0), "lfoot": Vector3(0.12, 0.18, 0.22), "rfoot": Vector3(-0.1, 0.05, -0.06),
	"yaw": 6.0, "lean": 8.0, "hand": Vector3(0.55, -0.15, 0.15), "tip": Vector3(0.6, -0.2, 0.77), "edge": Vector3(0.0, 1.0, 0.0),
	"elbow": Vector3(-1.0, -0.6, 0.0), "larm": Vector3(15.0, -60.0, 25.0), "lgrip": 0.0,
}
## 起き上がり：寝ている → 左手と剣を地面について上体を起こし、片膝立ちになる → 腰を落としたまま立ち上がる → 構える。進み u（0〜1）
const GETUP_KEYS: Array = [
	[0.0, EASE_SMOOTH, {}],
	[0.32, EASE_OUT, {"hip": Vector3(0.0, -0.5, -0.05), "lean": 40.0, "yaw": 0.0, "lfoot": Vector3(0.04, 0.0, 0.3), "rfoot": Vector3(-0.04, 0.12, -0.3),
		"hand": Vector3(0.35, -0.6, 0.35), "tip": Vector3(0.1, -0.95, 0.3), "edge": Vector3(0.0, 0.3, 0.95), "elbow": Vector3(-1.0, 0.0, -0.3),
		"larm": Vector3(55.0, -15.0, 10.0), "lgrip": 0.0}],
	[0.62, EASE_SMOOTH, {"hip": Vector3(0.0, -0.32, 0.0), "lean": 22.0, "yaw": 4.0, "lfoot": Vector3(0.02, 0.0, 0.12), "rfoot": Vector3(-0.02, 0.0, -0.1),
		"hand": Vector3(0.38, -0.3, 0.35), "tip": Vector3(-0.3, -0.9, 0.3), "edge": Vector3(-0.9, 0.4, 0.0), "elbow": Vector3(-1.0, -0.6, -0.2),
		"larm": Vector3(30.0, -20.0, 50.0), "lgrip": 0.0}],
	[1.0, EASE_SMOOTH, STANCE],
]

## 双剣の技（右手で振る形で書き、左手の技はこれを左右反転して使う）
## 右の斬り下ろし：右上から左下へ、体ごと叩き斬る。左の剣は低く前に構えたまま
const TWIN_R_DOWN: Array = [
	[0.0, EASE_SMOOTH, {}],
	[0.3, EASE_OUT, {"yaw": -28.0, "lean": 24.0, "hip": Vector3(0.0, -0.28, 0.0), "lfoot": Vector3(0.05, 0.0, -0.06), "rfoot": Vector3(-0.05, 0.0, 0.04),
		"hand": Vector3(-0.2, 0.3, 0.1), "tip": Vector3(-0.4, 0.85, -0.35), "edge": Vector3(-0.3, 0.0, 1.0), "elbow": Vector3(-1.0, 0.7, -0.2),
		"lhand": Vector3(0.02, -0.36, 0.34), "ltip": Vector3(0.35, -0.25, 0.9), "ledge": Vector3(0.0, 1.0, 0.3), "lelbow": Vector3(1.0, 0.2, -0.4), "twin": 1.0}],
	[0.55, EASE_LINEAR, {"yaw": 20.0, "lean": 38.0, "hip": Vector3(0.0, -0.36, 0.1), "lfoot": Vector3(0.05, 0.0, -0.12), "rfoot": Vector3(-0.05, 0.0, 0.3),
		"hand": Vector3(0.3, -0.3, 0.5), "tip": Vector3(0.5, -0.75, 0.45), "edge": Vector3(0.5, 0.3, -0.8), "elbow": Vector3(-1.0, -0.4, -0.1),
		"lhand": Vector3(0.15, -0.42, 0.12), "ltip": Vector3(0.5, -0.35, -0.75), "ledge": Vector3(0.0, 1.0, -0.3), "lelbow": Vector3(1.0, 0.3, -0.3), "twin": 1.0}],
	[1.0, EASE_SMOOTH, {"yaw": 24.0, "lean": 34.0, "hip": Vector3(0.0, -0.34, 0.08), "lfoot": Vector3(0.05, 0.0, -0.12), "rfoot": Vector3(-0.05, 0.0, 0.3),
		"hand": Vector3(0.35, -0.42, 0.3), "tip": Vector3(0.6, -0.6, -0.4), "edge": Vector3(0.3, 0.6, 0.6), "elbow": Vector3(-0.8, -0.6, 0.2),
		"lhand": Vector3(0.15, -0.42, 0.12), "ltip": Vector3(0.5, -0.35, -0.75), "ledge": Vector3(0.0, 1.0, -0.3), "lelbow": Vector3(1.0, 0.3, -0.3), "twin": 1.0}],
]
## 右の薙ぎ：胴を右へひねって剣を後ろへ引き、胸の高さで右から左へ薙ぎ払う
const TWIN_R_SWEEP: Array = [
	[0.0, EASE_SMOOTH, {}],
	[0.3, EASE_OUT, {"yaw": -45.0, "lean": 26.0, "hip": Vector3(0.0, -0.3, 0.0),
		"hand": Vector3(-0.42, -0.08, 0.08), "tip": Vector3(-0.95, 0.05, -0.25), "edge": Vector3(-0.25, 0.0, 1.0), "elbow": Vector3(-0.8, 0.3, -0.5),
		"lhand": Vector3(0.05, -0.38, 0.32), "ltip": Vector3(0.4, -0.2, 0.9), "ledge": Vector3(0.0, 1.0, 0.2), "lelbow": Vector3(1.0, 0.2, -0.4), "twin": 1.0}],
	[0.58, EASE_LINEAR, {"yaw": 38.0, "lean": 32.0, "hip": Vector3(0.0, -0.34, 0.08), "rfoot": Vector3(-0.05, 0.0, 0.24),
		"hand": Vector3(0.28, -0.15, 0.5), "tip": Vector3(0.65, 0.0, 0.75), "edge": Vector3(0.75, 0.0, -0.65), "elbow": Vector3(-0.9, -0.4, -0.1),
		"lhand": Vector3(0.2, -0.4, 0.08), "ltip": Vector3(0.55, -0.3, -0.75), "ledge": Vector3(0.0, 1.0, -0.3), "lelbow": Vector3(1.0, 0.3, -0.3), "twin": 1.0}],
	[1.0, EASE_SMOOTH, {"yaw": 48.0, "lean": 30.0, "hip": Vector3(0.0, -0.32, 0.06), "rfoot": Vector3(-0.05, 0.0, 0.24),
		"hand": Vector3(0.45, -0.22, 0.25), "tip": Vector3(0.9, -0.15, -0.35), "edge": Vector3(-0.35, 0.0, -0.9), "elbow": Vector3(-0.4, -0.7, 0.5),
		"lhand": Vector3(0.2, -0.4, 0.08), "ltip": Vector3(0.55, -0.3, -0.75), "ledge": Vector3(0.0, 1.0, -0.3), "lelbow": Vector3(1.0, 0.3, -0.3), "twin": 1.0}],
]
## 右の斬り上げ：剣を右下の後ろへ下げ、低い位置から左上へ跳ね上げる
const TWIN_R_RISE: Array = [
	[0.0, EASE_SMOOTH, {}],
	[0.3, EASE_OUT, {"yaw": -30.0, "lean": 36.0, "hip": Vector3(0.0, -0.4, 0.04),
		"hand": Vector3(-0.25, -0.5, -0.05), "tip": Vector3(-0.45, -0.6, -0.65), "edge": Vector3(0.0, -0.7, 0.7), "elbow": Vector3(-1.0, 0.3, -0.4),
		"lhand": Vector3(0.05, -0.38, 0.32), "ltip": Vector3(0.4, -0.2, 0.9), "ledge": Vector3(0.0, 1.0, 0.2), "lelbow": Vector3(1.0, 0.2, -0.4), "twin": 1.0}],
	[0.58, EASE_LINEAR, {"yaw": 22.0, "lean": 18.0, "hip": Vector3(0.0, -0.26, 0.08), "rfoot": Vector3(-0.05, 0.0, 0.22),
		"hand": Vector3(0.22, 0.12, 0.45), "tip": Vector3(0.4, 0.85, 0.35), "edge": Vector3(0.2, -0.3, 0.9), "elbow": Vector3(-1.0, -0.3, -0.2),
		"lhand": Vector3(0.18, -0.42, 0.1), "ltip": Vector3(0.5, -0.3, -0.8), "ledge": Vector3(0.0, 1.0, -0.3), "lelbow": Vector3(1.0, 0.3, -0.3), "twin": 1.0}],
	[1.0, EASE_SMOOTH, {"yaw": 26.0, "lean": 14.0, "hip": Vector3(0.0, -0.24, 0.06), "rfoot": Vector3(-0.05, 0.0, 0.22),
		"hand": Vector3(0.25, 0.3, 0.3), "tip": Vector3(0.35, 0.8, -0.5), "edge": Vector3(0.0, 0.5, 0.85), "elbow": Vector3(-1.0, 0.4, -0.2),
		"lhand": Vector3(0.18, -0.42, 0.1), "ltip": Vector3(0.5, -0.3, -0.8), "ledge": Vector3(0.0, 1.0, -0.3), "lelbow": Vector3(1.0, 0.3, -0.3), "twin": 1.0}],
]
## 交差斬り：両手を頭の上で交差させて溜め、一気に左右の外下へ切り裂いて「×」を刻み、深く沈み込む
const TWIN_X_CROSS: Array = [
	[0.0, EASE_SMOOTH, {}],
	[0.3, EASE_OUT, {"yaw": 0.0, "lean": -10.0, "hip": Vector3(0.0, -0.2, -0.05), "lfoot": Vector3(0.06, 0.0, -0.1), "rfoot": Vector3(-0.06, 0.0, 0.1),
		"hand": Vector3(0.26, 0.36, 0.06), "tip": Vector3(0.55, 0.6, -0.58), "edge": Vector3(0.0, 0.7, 0.7), "elbow": Vector3(-1.0, 0.6, 0.1),
		"lhand": Vector3(-0.26, 0.4, 0.08), "ltip": Vector3(-0.55, 0.6, -0.58), "ledge": Vector3(0.0, 0.7, 0.7), "lelbow": Vector3(1.0, 0.6, 0.1), "twin": 1.0}],
	[0.45, EASE_SMOOTH, {"yaw": 0.0, "lean": -14.0, "hip": Vector3(0.0, -0.16, -0.07), "lfoot": Vector3(0.06, 0.0, -0.1), "rfoot": Vector3(-0.06, 0.0, 0.1),
		"hand": Vector3(0.26, 0.42, 0.02), "tip": Vector3(0.55, 0.65, -0.52), "edge": Vector3(0.0, 0.7, 0.7), "elbow": Vector3(-1.0, 0.6, 0.1),
		"lhand": Vector3(-0.26, 0.46, 0.04), "ltip": Vector3(-0.55, 0.65, -0.52), "ledge": Vector3(0.0, 0.7, 0.7), "lelbow": Vector3(1.0, 0.6, 0.1), "twin": 1.0}],
	[0.6, EASE_LINEAR, {"yaw": 0.0, "lean": 40.0, "hip": Vector3(0.0, -0.45, 0.15), "lfoot": Vector3(0.08, 0.0, -0.3), "rfoot": Vector3(-0.08, 0.0, 0.4),
		"hand": Vector3(-0.28, -0.36, 0.46), "tip": Vector3(-0.6, -0.6, 0.55), "edge": Vector3(-0.6, 0.2, -0.75), "elbow": Vector3(-1.0, -0.2, -0.2),
		"lhand": Vector3(0.28, -0.36, 0.46), "ltip": Vector3(0.6, -0.6, 0.55), "ledge": Vector3(0.6, 0.2, -0.75), "lelbow": Vector3(1.0, -0.2, -0.2), "twin": 1.0}],
	[0.8, EASE_OUT, {"yaw": 0.0, "lean": 44.0, "hip": Vector3(0.0, -0.5, 0.16), "lfoot": Vector3(0.08, 0.0, -0.3), "rfoot": Vector3(-0.08, 0.0, 0.4),
		"hand": Vector3(-0.45, -0.45, 0.1), "tip": Vector3(-0.8, -0.4, -0.45), "edge": Vector3(-0.3, 0.6, -0.7), "elbow": Vector3(-0.6, -0.8, 0.2),
		"lhand": Vector3(0.45, -0.45, 0.1), "ltip": Vector3(0.8, -0.4, -0.45), "ledge": Vector3(0.3, 0.6, -0.7), "lelbow": Vector3(0.6, -0.8, 0.2), "twin": 1.0}],
	[1.0, EASE_SMOOTH, {"yaw": 0.0, "lean": 40.0, "hip": Vector3(0.0, -0.46, 0.14), "lfoot": Vector3(0.08, 0.0, -0.3), "rfoot": Vector3(-0.08, 0.0, 0.4),
		"hand": Vector3(-0.42, -0.45, 0.12), "tip": Vector3(-0.8, -0.45, -0.4), "edge": Vector3(-0.3, 0.6, -0.7), "elbow": Vector3(-0.6, -0.8, 0.2),
		"lhand": Vector3(0.42, -0.45, 0.12), "ltip": Vector3(0.8, -0.45, -0.4), "ledge": Vector3(0.3, 0.6, -0.7), "lelbow": Vector3(0.6, -0.8, 0.2), "twin": 1.0}],
]
## 双剣の5連撃の各段：[技の表, 左右を反転するか]
const TWIN_MOVES: Array = [
	[TWIN_R_DOWN, false], [TWIN_R_DOWN, true], [TWIN_R_SWEEP, false], [TWIN_R_RISE, true], [TWIN_X_CROSS, false],
]
## 双剣の各段で剣を振っている区間（段の長さに対する割合）と、振る手（1：右、2：左、3：両方）
const TWIN_ACTIVE: Array = [[0.3, 0.62], [0.3, 0.62], [0.3, 0.64], [0.3, 0.64], [0.45, 0.82]]
const TWIN_HANDS: Array[int] = [1, 2, 1, 2, 3]

## 攻撃の段ごとの区切り：[段の長さに対する割合, その区切りまでの速さの付け方, 姿勢（書いていない値は構えのまま）]。
## 最初の区切り（0）は振り始めたときの姿勢に置き換える（前の段の終わりから続けて振るため）。
## 両刃の剣は体の右横の縦の面で車輪のように回す（twirl）。ほかのゲームのツインブレード（体の横で縦に小さく速く回す多段攻撃・体ごと回るスピン）にならい、
## ダークソウル2のツインブレードの両手持ちにならい、弱攻撃は剣を回し続けて1回転ごとに当て、水平斬りで締める。強攻撃は竜巻（止まっているとき）と突き払い（走っているとき）。重く力強く見せるため、どの段も「振りかぶる → 一瞬溜める → 一気に回す → 深く振り抜く → 沈んで止まる」の順にする
const MOVES: Array = [
	# 回転斬り：剣を右後ろ下へ引いて沈み、体の右横で剣を縦に速く回し始める。1回転ごとに前の刃・後ろの刃が続けて前を通って当たる
	[
		[0.0, EASE_SMOOTH, {}],
		[0.22, EASE_OUT, {"hip": Vector3(0.0, -0.22, -0.04), "lfoot": Vector3(0.0, 0.0, -0.16), "rfoot": Vector3(0.0, 0.0, 0.06),
			"yaw": -22.0, "lean": 16.0, "hand": Vector3(-0.3, -0.48, -0.08), "tip": WHEEL_TIP, "edge": WHEEL_EDGE, "twirl": -30.0,
			"elbow": Vector3(-1.0, -0.2, -0.5), "larm": Vector3(45.0, -10.0, 70.0)}],
		[0.34, EASE_SMOOTH, {"hip": Vector3(0.0, -0.24, -0.05), "lfoot": Vector3(0.0, 0.0, -0.16), "rfoot": Vector3(0.0, 0.0, 0.06),
			"yaw": -25.0, "lean": 18.0, "hand": Vector3(-0.31, -0.5, -0.1), "tip": WHEEL_TIP, "edge": WHEEL_EDGE, "twirl": -40.0,
			"elbow": Vector3(-1.0, -0.2, -0.5), "larm": Vector3(50.0, -10.0, 72.0)}],
		[0.44, EASE_IN, {"hip": Vector3(0.0, -0.2, 0.04), "lfoot": Vector3(0.0, 0.0, -0.2), "rfoot": Vector3(0.0, 0.0, 0.24),
			"yaw": -8.0, "lean": 12.0, "hand": Vector3(-0.27, -0.32, 0.26), "tip": WHEEL_TIP, "edge": WHEEL_EDGE, "twirl": 60.0,
			"elbow": Vector3(-1.0, -0.3, -0.3), "larm": Vector3(30.0, -5.0, 60.0)}],
		[0.72, EASE_LINEAR, {"hip": Vector3(0.0, -0.18, 0.08), "lfoot": Vector3(0.0, 0.0, -0.24), "rfoot": Vector3(0.0, 0.0, 0.36),
			"yaw": 8.0, "lean": 10.0, "hand": Vector3(-0.25, -0.22, 0.4), "tip": WHEEL_TIP, "edge": WHEEL_EDGE, "twirl": 470.0,
			"elbow": Vector3(-1.0, -0.3, -0.2), "larm": Vector3(10.0, 5.0, 55.0)}],
		[1.0, EASE_LINEAR, {"hip": Vector3(0.0, -0.18, 0.08), "lfoot": Vector3(0.0, 0.0, -0.24), "rfoot": Vector3(0.0, 0.0, 0.36),
			"yaw": 10.0, "lean": 10.0, "hand": Vector3(-0.25, -0.22, 0.4), "tip": WHEEL_TIP, "edge": WHEEL_EDGE, "twirl": 620.0,
			"elbow": Vector3(-1.0, -0.3, -0.2), "larm": Vector3(10.0, 5.0, 55.0)}],
	],
	# 回転連撃：止まらずに剣を回し続け、半歩ずつ踏み込みながらさらに1回転半。前の刃・後ろの刃が続けて前を通る
	[
		[0.0, EASE_SMOOTH, {}],
		[0.5, EASE_LINEAR, {"hip": Vector3(0.0, -0.2, 0.1), "lfoot": Vector3(0.0, 0.0, 0.1), "rfoot": Vector3(0.0, 0.0, 0.3),
			"yaw": 2.0, "lean": 14.0, "hand": Vector3(-0.26, -0.2, 0.44), "tip": WHEEL_TIP, "edge": WHEEL_EDGE, "twirl": 900.0,
			"elbow": Vector3(-1.0, -0.3, -0.2), "larm": Vector3(15.0, 5.0, 55.0)}],
		[0.8, EASE_OUT, {"hip": Vector3(0.0, -0.22, 0.12), "lfoot": Vector3(0.0, 0.0, 0.16), "rfoot": Vector3(0.0, 0.0, 0.34),
			"yaw": -4.0, "lean": 15.0, "hand": Vector3(-0.27, -0.22, 0.42), "tip": WHEEL_TIP, "edge": WHEEL_EDGE, "twirl": 1030.0,
			"elbow": Vector3(-1.0, -0.3, -0.2), "larm": Vector3(20.0, 0.0, 58.0)}],
		[1.0, EASE_SMOOTH, {"hip": Vector3(0.0, -0.22, 0.12), "lfoot": Vector3(0.0, 0.0, 0.16), "rfoot": Vector3(0.0, 0.0, 0.34),
			"yaw": -6.0, "lean": 15.0, "hand": Vector3(-0.28, -0.24, 0.4), "tip": WHEEL_TIP, "edge": WHEEL_EDGE, "twirl": 1050.0,
			"elbow": Vector3(-1.0, -0.3, -0.2), "larm": Vector3(20.0, 0.0, 58.0)}],
	],
	# 水平斬り（締め）：回転の勢いのまま剣を前へ水平に倒し、胴を右へ深くひねって溜めてから、左足を踏み込んで胸の高さで右から左へ大きく薙ぐ
	[
		[0.0, EASE_SMOOTH, {}],
		[0.3, EASE_OUT, {"hip": Vector3(0.0, -0.22, -0.05), "lfoot": Vector3(0.0, 0.0, 0.08), "rfoot": Vector3(0.0, 0.0, 0.0),
			"yaw": -62.0, "lean": 8.0, "hand": Vector3(-0.42, -0.14, 0.02), "tip": WHEEL_TIP, "edge": WHEEL_EDGE, "twirl": 1160.0,
			"elbow": Vector3(-0.9, 0.3, -0.5), "larm": Vector3(55.0, -20.0, 70.0)}],
		[0.42, EASE_SMOOTH, {"hip": Vector3(0.0, -0.24, -0.06), "lfoot": Vector3(0.0, 0.0, 0.1), "rfoot": Vector3(0.0, 0.0, 0.0),
			"yaw": -68.0, "lean": 9.0, "hand": Vector3(-0.43, -0.13, -0.02), "tip": WHEEL_TIP, "edge": WHEEL_EDGE, "twirl": 1162.0,
			"elbow": Vector3(-0.9, 0.3, -0.5), "larm": Vector3(60.0, -20.0, 72.0)}],
		[0.58, EASE_LINEAR, {"hip": Vector3(0.0, -0.28, 0.1), "lfoot": Vector3(0.0, 0.0, 0.42), "rfoot": Vector3(0.0, 0.0, -0.14),
			"yaw": 40.0, "lean": 15.0, "hand": Vector3(-0.15, -0.16, 0.52), "tip": WHEEL_TIP, "edge": WHEEL_EDGE, "twirl": 1165.0,
			"elbow": Vector3(-0.9, -0.5, -0.1), "larm": Vector3(0.0, 15.0, 50.0)}],
		[0.74, EASE_OUT, {"hip": Vector3(0.0, -0.3, 0.12), "lfoot": Vector3(0.0, 0.0, 0.44), "rfoot": Vector3(0.0, 0.0, -0.16),
			"yaw": 66.0, "lean": 18.0, "hand": Vector3(-0.1, -0.2, 0.45), "tip": WHEEL_TIP, "edge": WHEEL_EDGE, "twirl": 1170.0,
			"elbow": Vector3(-0.5, -0.8, 0.3), "larm": Vector3(-30.0, 25.0, 40.0)}],
		[1.0, EASE_SMOOTH, {"hip": Vector3(0.0, -0.27, 0.1), "lfoot": Vector3(0.0, 0.0, 0.44), "rfoot": Vector3(0.0, 0.0, -0.16),
			"yaw": 62.0, "lean": 14.0, "hand": Vector3(-0.14, -0.26, 0.42), "tip": WHEEL_TIP, "edge": WHEEL_EDGE, "twirl": 1165.0,
			"elbow": Vector3(-0.5, -0.8, 0.3), "larm": Vector3(-25.0, 25.0, 45.0)}],
	],
	# 竜巻（強攻撃）：深く沈んで胴を右へひねって溜め、体の右横で剣を3回転させながら体ごと1回転して周りを切り刻む（回転のこぎり）。
	# 勢いで少し回り過ぎてから戻り、前の刃を前下へ叩きつけて沈み込む
	[
		[0.0, EASE_SMOOTH, {}],
		[0.3, EASE_OUT, {"hip": Vector3(0.0, -0.38, -0.04), "lfoot": Vector3(0.05, 0.0, 0.38), "rfoot": Vector3(-0.05, 0.0, -0.28),
			"yaw": -60.0, "lean": 14.0, "hand": Vector3(-0.3, -0.35, 0.0), "tip": WHEEL_TIP, "edge": WHEEL_EDGE, "twirl": 110.0,
			"elbow": Vector3(-1.0, 0.0, -0.5), "larm": Vector3(60.0, -25.0, 75.0)}],
		[0.4, EASE_SMOOTH, {"hip": Vector3(0.0, -0.42, -0.05), "lfoot": Vector3(0.05, 0.0, 0.38), "rfoot": Vector3(-0.05, 0.0, -0.28),
			"yaw": -66.0, "lean": 16.0, "hand": Vector3(-0.31, -0.37, -0.02), "tip": WHEEL_TIP, "edge": WHEEL_EDGE, "twirl": 95.0,
			"elbow": Vector3(-1.0, 0.0, -0.5), "larm": Vector3(65.0, -25.0, 78.0)}],
		[0.47, EASE_IN, {"hip": Vector3(0.0, -0.3, 0.0), "lfoot": Vector3(0.05, 0.0, 0.32), "rfoot": Vector3(-0.05, 0.0, -0.22),
			"yaw": -30.0, "lean": 8.0, "root": 50.0, "hand": Vector3(-0.4, -0.1, 0.25), "tip": WHEEL_TIP, "edge": WHEEL_EDGE, "twirl": 260.0,
			"elbow": Vector3(-1.0, 0.3, -0.3), "larm": Vector3(20.0, 35.0, 40.0)}],
		[0.7, EASE_LINEAR, {"hip": Vector3(0.0, -0.26, 0.0), "lfoot": Vector3(0.05, 0.0, 0.32), "rfoot": Vector3(-0.05, 0.0, -0.22),
			"yaw": -10.0, "lean": 5.0, "root": 290.0, "hand": Vector3(-0.4, -0.08, 0.25), "tip": WHEEL_TIP, "edge": WHEEL_EDGE, "twirl": 900.0,
			"elbow": Vector3(-1.0, 0.3, -0.3), "larm": Vector3(10.0, 45.0, 30.0)}],
		[0.84, EASE_OUT, {"hip": Vector3(0.0, -0.38, 0.1), "lfoot": Vector3(0.05, 0.0, 0.38), "rfoot": Vector3(-0.05, 0.0, -0.24),
			"yaw": 30.0, "lean": 24.0, "root": 375.0, "hand": Vector3(-0.25, -0.3, 0.45), "tip": WHEEL_TIP, "edge": WHEEL_EDGE, "twirl": 1150.0,
			"elbow": Vector3(-1.0, -0.5, -0.2), "larm": Vector3(-35.0, 30.0, 40.0)}],
		[1.0, EASE_SMOOTH, {"hip": Vector3(0.0, -0.4, 0.08), "lfoot": Vector3(0.05, 0.0, 0.38), "rfoot": Vector3(-0.05, 0.0, -0.24),
			"yaw": 34.0, "lean": 26.0, "root": 360.0, "hand": Vector3(-0.25, -0.4, 0.4), "tip": WHEEL_TIP, "edge": WHEEL_EDGE, "twirl": 1130.0,
			"elbow": Vector3(-1.0, -0.6, -0.2), "larm": Vector3(-35.0, 30.0, 35.0)}],
	],
	# 突き払い（走りながらの強攻撃）：剣を前へ水平に倒して右手を引き、踏み込んで前の刃で鋭く突き、そのまま右へ払う
	[
		[0.0, EASE_SMOOTH, {}],
		[0.22, EASE_OUT, {"hip": Vector3(0.0, -0.18, -0.04), "lfoot": Vector3(0.0, 0.0, 0.1), "rfoot": Vector3(0.0, 0.0, -0.1),
			"yaw": -20.0, "lean": 6.0, "hand": Vector3(-0.3, -0.26, -0.12), "tip": WHEEL_TIP, "edge": WHEEL_EDGE, "twirl": 92.0,
			"elbow": Vector3(-1.0, 0.1, -0.5), "larm": Vector3(40.0, -10.0, 70.0)}],
		[0.4, EASE_IN, {"hip": Vector3(0.0, -0.28, 0.16), "lfoot": Vector3(0.0, 0.0, -0.2), "rfoot": Vector3(0.0, 0.0, 0.46),
			"yaw": 10.0, "lean": 24.0, "hand": Vector3(-0.12, -0.16, 0.6), "tip": WHEEL_TIP, "edge": WHEEL_EDGE, "twirl": 92.0,
			"elbow": Vector3(-1.0, -0.4, -0.2), "larm": Vector3(-30.0, 10.0, 40.0)}],
		[0.55, EASE_SMOOTH, {"hip": Vector3(0.0, -0.29, 0.17), "lfoot": Vector3(0.0, 0.0, -0.2), "rfoot": Vector3(0.0, 0.0, 0.46),
			"yaw": 8.0, "lean": 25.0, "hand": Vector3(-0.12, -0.16, 0.6), "tip": WHEEL_TIP, "edge": WHEEL_EDGE, "twirl": 92.0,
			"elbow": Vector3(-1.0, -0.4, -0.2), "larm": Vector3(-30.0, 10.0, 40.0)}],
		[0.75, EASE_OUT, {"hip": Vector3(0.0, -0.26, 0.12), "lfoot": Vector3(0.0, 0.0, -0.2), "rfoot": Vector3(0.0, 0.0, 0.42),
			"yaw": -48.0, "lean": 18.0, "hand": Vector3(-0.5, -0.22, 0.22), "tip": WHEEL_TIP, "edge": WHEEL_EDGE, "twirl": 70.0,
			"elbow": Vector3(-0.7, -0.3, -0.6), "larm": Vector3(20.0, -10.0, 60.0)}],
		[1.0, EASE_SMOOTH, {"hip": Vector3(0.0, -0.22, 0.1), "lfoot": Vector3(0.0, 0.0, -0.2), "rfoot": Vector3(0.0, 0.0, 0.42),
			"yaw": -42.0, "lean": 14.0, "hand": Vector3(-0.46, -0.26, 0.24), "tip": WHEEL_TIP, "edge": WHEEL_EDGE, "twirl": 72.0,
			"elbow": Vector3(-0.7, -0.3, -0.6), "larm": Vector3(20.0, -10.0, 60.0)}],
	],
]
## 回転切りの後のスキ：振り抜いた姿勢のまま肩で息をして沈み込み、後半で構えへ戻る。戻り始める割合と、沈む量
const RECOVER_BACK_AT: float = 0.65
const RECOVER_SAG := Vector3(0.0, -0.06, 0.0)
const RECOVER_LEAN: float = 8.0
## 剣を振っている（刃の軌跡を出す）区間。各段の長さに対する割合
const ACTIVE: Array = [[0.44, 1.0], [0.0, 0.82], [0.44, 0.76], [0.44, 0.88], [0.34, 0.8]]
## 剣が速く回っている区間（剣の回る面に光の円盤を出す。段ごと）
const DISC_WINDOWS: Array = [[0.46, 1.0], [0.0, 0.84], [2.0, 2.0], [0.45, 0.86], [2.0, 2.0]]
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
	return _sample_keys(MOVES[step], "m%d" % step, false, u, from)


## 暴走モードの双剣の段 step を進み u で振っている姿勢
static func twin_sample(step: int, u: float, from: Pose) -> Pose:
	var mv: Array = TWIN_MOVES[step]
	return _sample_keys(mv[0], "t%d" % step, mv[1], u, from)


## 咆哮・オーバーヒートの姿勢（進み u）
static func roar(u: float, from: Pose) -> Pose:
	return _sample_keys(ROAR_KEYS, "roar", false, u, from)


static func overheat(u: float, from: Pose) -> Pose:
	return _sample_keys(OVERHEAT_KEYS, "heat", false, u, from)


## 吹き飛ばされた姿勢。back は後ろへ飛ばされている度合い（0：前へ飛ぶ → 1：後ろへ飛ぶ）
static func blown(back: float) -> Pose:
	return Pose.mix(_pose_of("blown_front", BLOWN_FRONT), _pose_of("blown_back", BLOWN_BACK), clampf(back, 0.0, 1.0))


## 倒れて寝ている姿勢
static func down() -> Pose:
	return _pose_of("down", DOWN)


## 起き上がりの姿勢（進み u）。from は起き上がり始めたときの姿勢
static func get_up(u: float, from: Pose) -> Pose:
	return _sample_keys(GETUP_KEYS, "getup", false, u, from)


## 暴走の構え・走り
static func beast() -> Pose:
	return _pose_of("beast", BEAST)


static func beast_run() -> Pose:
	return _pose_of("beast_run", BEAST_RUN)


## 双剣の段 step の最後の姿勢
static func twin_end_pose(step: int) -> Pose:
	var mv: Array = TWIN_MOVES[step]
	var keys: Array = mv[0]
	return _pose_of("t%d_%d" % [step, keys.size() - 1], keys[keys.size() - 1][2], mv[1])


## 双剣の段 step の進み u で、振っている手（1：右、2：左、3：両方、0：振っていない）
static func twin_active_hands(step: int, u: float) -> int:
	var a: Array = TWIN_ACTIVE[step]
	return TWIN_HANDS[step] if u >= float(a[0]) and u <= float(a[1]) else 0


## 区切りの表 keys を進み u でたどる。id は覚えておく名前、mirror で左右を反転する
static func _sample_keys(keys: Array, id: String, mirror: bool, u: float, from: Pose) -> Pose:
	var prev: Pose = from
	var prev_u: float = 0.0
	for k: int in range(1, keys.size()):
		var key: Array = keys[k]
		var cur: Pose = _pose_of("%s_%d" % [id, k], key[2], mirror)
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
	sag.twirl = rest.twirl + wrapf(end.twirl - rest.twirl, -180.0, 180.0)
	sag.hip += RECOVER_SAG
	sag.lean += RECOVER_LEAN
	if k < RECOVER_BACK_AT:
		var w: float = smoothstep(0.0, 1.0, k / RECOVER_BACK_AT)
		var start: Pose = end.copy()
		start.root = 0.0
		start.twirl = sag.twirl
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


## 辞書から姿勢を作る（書いていない値は構えのまま）。mirror で左右を反転する。一度作ったものは覚えておく
static func _pose_of(id: String, d: Dictionary, mirror: bool = false) -> Pose:
	if _cache.has(id):
		return _cache[id]
	var p := Pose.new()
	if id != "stance":
		p = _pose_of("stance", STANCE).copy()
	for key: String in d:
		p.set(key, d[key])
	# 剣の向きを直接書いた姿勢（暴走の構え・双剣の技など）は、車輪の回しをかけない
	if d.has("tip") and not d.has("twirl"):
		p.twirl = 0.0
	# 暴走の姿勢（左手に剣を持つ・持ちかえる）は、両手持ちにしない
	if d.has("twin") and not d.has("lgrip"):
		p.lgrip = 0.0
	p.tip = p.tip.normalized()
	p.edge = p.edge.normalized()
	p.elbow = p.elbow.normalized()
	p.ltip = p.ltip.normalized()
	p.ledge = p.ledge.normalized()
	p.lelbow = p.lelbow.normalized()
	if mirror:
		p = p.mirrored()
	_cache[id] = p
	return p
