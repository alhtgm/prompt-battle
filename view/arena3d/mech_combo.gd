# 人型メカの通常攻撃の進み方を決める（見た目だけ。ノードを使わないので画面なしで試せる）。
# ダークソウル2のツインブレードの両手持ちにならう：弱攻撃（J）は剣をその場で回し続けて1回転ごとに当てる連撃で、最後は水平斬りで締める
# （回転斬り → 回転の続き → 水平斬り）。押すと次の段を振り、振っている途中の押しは覚えておいてつなぎの時刻で次の段へ移る。間があくと1段目に戻る。
# 強攻撃（press_heavy）は弱攻撃の回転の途中でも出せて、回転を打ち切ってすぐ出る：止まっていれば竜巻（体ごと回る回転のこぎり）、走っていれば突き＋払い。
# 水平斬りと竜巻の後はスキ（動けない）。暴走モードの双剣の5連撃（左右の乱打 → 交差斬り）も、表を替えて同じ仕組みで進める（twin()）。
extends RefCounted

## 段の番号（弱攻撃 0〜2、強攻撃 3・4）。名前の VERTICAL などは初めの剣の技の名残
const VERTICAL: int = 0
const HORIZONTAL: int = 1
const SPIN: int = 2
const TORNADO: int = 3
const THRUST: int = 4
const STEP_COUNT: int = 5
const STEP_NAMES: Array[String] = ["回転斬り", "回転連撃", "水平斬り", "竜巻", "突き払い"]
## 各段を振る長さ（秒）
const STEP_SEC: Array[float] = [0.5, 0.45, 0.6, 0.95, 0.6]
## 水平斬り（弱攻撃の締め）の後のスキ（秒）と、竜巻の後のスキ（秒）。この間は動けず、次の攻撃も出せない
const RECOVER_SEC: float = 0.45
const TORNADO_RECOVER_SEC: float = 0.6
## 次の段へ移れる時刻（各段の長さに対する割合）
const CHAIN_AT: Array[float] = [0.72, 0.72, 1.0, 1.0, 1.0]
## 押したのを覚えておける時刻（各段の長さに対する割合）。これより早く押したのは連打しすぎとして捨てる
const BUFFER_FROM: Array[float] = [0.2, 0.2, 1.1, 1.1, 1.1]
## 剣が相手の位置を通る時刻（各段の長さに対する割合。1回転ごとに当てるので段に複数ある）。ここで当たりの演出を出す
const HIT_AT: Array = [[0.5, 0.66], [0.3, 0.56], [0.53], [0.55, 0.66, 0.77], [0.42, 0.72]]
## 段を振り終えてから、これだけ押さなければ1段目に戻る（秒）
const RESET_SEC: float = 0.55

## 暴走モードの双剣の5連撃：右・左・右・左と素早く打ち込み、最後に両手を交差させて切り裂く。表の意味は上と同じ
const TWIN_RIGHT_1: int = 0
const TWIN_LEFT_1: int = 1
const TWIN_RIGHT_2: int = 2
const TWIN_LEFT_2: int = 3
const TWIN_CROSS: int = 4
const TWIN_STEP_COUNT: int = 5
const TWIN_STEP_NAMES: Array[String] = ["右の斬り下ろし", "左の斬り下ろし", "右の薙ぎ", "左の斬り上げ", "交差斬り"]
const TWIN_STEP_SEC: Array[float] = [0.3, 0.3, 0.32, 0.32, 0.62]
const TWIN_RECOVER_SEC: float = 0.3
const TWIN_CHAIN_AT: Array[float] = [0.66, 0.66, 0.68, 0.68, 1.0]
const TWIN_BUFFER_FROM: Array[float] = [0.12, 0.12, 0.12, 0.12, 1.1]
const TWIN_HIT_AT: Array = [[0.48], [0.48], [0.5], [0.5], [0.6]]
const TWIN_RESET_SEC: float = 0.45

## この連撃の表（作るときに上の表から写す）
var step_names: Array[String] = STEP_NAMES
var step_sec: Array[float] = STEP_SEC
var chain_at: Array[float] = CHAIN_AT
var buffer_from: Array[float] = BUFFER_FROM
var hit_at: Array = HIT_AT
var reset_sec: float = RESET_SEC
## 弱攻撃の最後の段（ここまでを順につなぐ）
var last_step: int = SPIN
## 振り終えたらスキになる段 → スキの長さ（秒）
var recover_after: Dictionary = {SPIN: RECOVER_SEC, TORNADO: TORNADO_RECOVER_SEC}

## 振っている段（振っていなければ -1）と、その段の経過時間（秒）
var playing: int = -1
var t: float = 0.0
## 次に弱攻撃を押したら出る段
var next_step: int = VERTICAL
## スキの残り（秒。スキでなければ 0）と、スキの長さ・スキのもとになった段
var recover_left: float = 0.0
var recover_total: float = RECOVER_SEC
var recover_step: int = SPIN
## 振り終えてから経った時間（秒。振っている間とスキの間は 0）
var idle_t: float = 0.0
## 振っている間に押されて、次の段を待っているか
var queued: bool = false
## ヒットストップの残り（秒）。この間は振りの時間を進めない
var stop_left: float = 0.0
## 今の段で出した当たりの数
var _hits_done: int = 0
## 前の update から今回までに、剣が相手の位置を通った段（画面が読んで消す）
var hits: Array[int] = []


## 弱攻撃のボタンを押した。受け付けたら true（すぐ振る、または次の段として覚えた）
func press() -> bool:
	if recover_left > 0.0:
		return false
	if playing < 0:
		_start(next_step)
		return true
	if playing < last_step and t >= step_sec[playing] * buffer_from[playing]:
		queued = true
		return true
	return false


## 強攻撃のボタンを押した（step は TORNADO か THRUST）。弱攻撃の途中でも回転を打ち切ってすぐ出す。出したら true
func press_heavy(step: int) -> bool:
	if recover_left > 0.0 or playing > last_step:
		return false
	_start(step)
	return true


## 時間を進める
func update(delta: float) -> void:
	if stop_left > 0.0:
		var used: float = minf(stop_left, delta)
		stop_left -= used
		delta -= used
	if recover_left > 0.0:
		recover_left = maxf(0.0, recover_left - delta)
		return
	if playing < 0:
		idle_t += delta
		if idle_t >= reset_sec:
			next_step = VERTICAL
		return
	t += delta
	var dur: float = step_sec[playing]
	var at: Array = hit_at[playing]
	while _hits_done < at.size() and t >= dur * float(at[_hits_done]):
		_hits_done += 1
		hits.append(playing)
	if queued and t >= dur * chain_at[playing]:
		_start(playing + 1)
		return
	if t >= dur:
		if recover_after.has(playing):
			recover_total = float(recover_after[playing])
			recover_left = recover_total
			recover_step = playing
			next_step = VERTICAL
		elif playing < last_step:
			next_step = playing + 1
		else:
			next_step = VERTICAL
		playing = -1
		t = 0.0
		idle_t = 0.0


## 当たったときに振りを一瞬止める（見た目の手応え）
func hitstop(sec: float) -> void:
	stop_left = maxf(stop_left, sec)


## スキで動けないか
func locked() -> bool:
	return recover_left > 0.0


## 振っている段の進み（0〜1）。振っていなければ 0
func progress() -> float:
	return clampf(t / step_sec[playing], 0.0, 1.0) if playing >= 0 else 0.0


## スキの進み（0〜1。スキでなければ 1）
func recover_progress() -> float:
	return 1.0 - recover_left / recover_total


## 最初の状態に戻す（やり直し）
func reset() -> void:
	playing = -1
	t = 0.0
	next_step = VERTICAL
	recover_left = 0.0
	idle_t = reset_sec
	queued = false
	stop_left = 0.0
	hits.clear()


## 計器に出す今の様子
func status_text() -> String:
	if recover_left > 0.0:
		return "スキ"
	if playing >= 0:
		return step_names[playing]
	return "次：" + step_names[next_step]


## 暴走モードの双剣の5連撃
static func twin() -> RefCounted:
	var c = load("res://view/arena3d/mech_combo.gd").new()
	c.step_names = TWIN_STEP_NAMES
	c.step_sec = TWIN_STEP_SEC
	c.chain_at = TWIN_CHAIN_AT
	c.buffer_from = TWIN_BUFFER_FROM
	c.hit_at = TWIN_HIT_AT
	c.reset_sec = TWIN_RESET_SEC
	c.last_step = TWIN_CROSS
	c.recover_after = {TWIN_CROSS: TWIN_RECOVER_SEC}
	c.recover_total = TWIN_RECOVER_SEC
	c.recover_step = TWIN_CROSS
	c.idle_t = TWIN_RESET_SEC
	return c


## 段の数
func step_count() -> int:
	return step_sec.size()


func _start(step: int) -> void:
	playing = step
	t = 0.0
	queued = false
	idle_t = 0.0
	_hits_done = 0
