# 人型メカの通常攻撃（両刃の剣の3段：斬り上げ → 後ろの刃の振り下ろし → 風車回転）の進み方を決める（見た目だけ。ノードを使わないので画面なしで試せる）。
# 押すと次の段を振る。振っている途中で押すと覚えておき、つなぎの時刻で次の段へ移る。間があくと1段目に戻る。最後の段の後はスキ（動けない）。
# 暴走モードの双剣の5連撃（左右の乱打 → 交差斬り）も、表を替えて同じ仕組みで進める（twin()）。
extends RefCounted

## 段の番号（名前は初めの剣の技の名残。0：斬り上げ、1：後ろの刃の振り下ろし、2：風車回転）
const VERTICAL: int = 0
const HORIZONTAL: int = 1
const SPIN: int = 2
const STEP_COUNT: int = 3
const STEP_NAMES: Array[String] = ["斬り上げ", "振り下ろし", "風車回転"]
## 各段を振る長さ（秒）。重く力強い振り：振りかぶって一瞬溜め、一気に振り下ろして深く振り抜く
const STEP_SEC: Array[float] = [0.5, 0.55, 0.95]
## 3段目の後のスキ（秒）。この間は動けず、次の攻撃も出せない
const RECOVER_SEC: float = 0.6
## 次の段へ移れる時刻（各段の長さに対する割合）。剣が振り抜けた後のフォロースルーを切り上げて次へつなぐ
const CHAIN_AT: Array[float] = [0.72, 0.74, 1.0]
## 押したのを覚えておける時刻（各段の長さに対する割合）。これより早く押したのは連打しすぎとして捨てる
const BUFFER_FROM: Array[float] = [0.25, 0.25, 1.1]
## 剣が相手の位置を通る時刻（各段の長さに対する割合）。ここで当たりの演出（ヒットストップ・火花）を出す
const HIT_AT: Array[float] = [0.55, 0.57, 0.62]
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
const TWIN_HIT_AT: Array[float] = [0.48, 0.48, 0.5, 0.5, 0.6]
const TWIN_RESET_SEC: float = 0.45

## この連撃の表（作るときに上の表から写す）
var step_names: Array[String] = STEP_NAMES
var step_sec: Array[float] = STEP_SEC
var recover_sec: float = RECOVER_SEC
var chain_at: Array[float] = CHAIN_AT
var buffer_from: Array[float] = BUFFER_FROM
var hit_at: Array[float] = HIT_AT
var reset_sec: float = RESET_SEC
## 最後の段（振り切ったらスキ）
var last_step: int = SPIN

## 振っている段（振っていなければ -1）と、その段の経過時間（秒）
var playing: int = -1
var t: float = 0.0
## 次に押したら出る段
var next_step: int = VERTICAL
## 3段目の後のスキの残り（秒。スキでなければ 0）
var recover_left: float = 0.0
## 振り終えてから経った時間（秒。振っている間とスキの間は 0）
var idle_t: float = 0.0
## 振っている間に押されて、次の段を待っているか
var queued: bool = false
## ヒットストップの残り（秒）。この間は振りの時間を進めない
var stop_left: float = 0.0
## 今の段で当たりの演出を出したか
var _hit_done: bool = false
## 前の update から今回までに、剣が相手の位置を通った段（画面が読んで消す）
var hits: Array[int] = []


## 攻撃のボタンを押した。受け付けたら true（すぐ振る、または次の段として覚えた）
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
	if not _hit_done and t >= dur * hit_at[playing]:
		_hit_done = true
		hits.append(playing)
	if queued and t >= dur * chain_at[playing]:
		_start(playing + 1)
		return
	if t >= dur:
		if playing == last_step:
			recover_left = recover_sec
			next_step = VERTICAL
		else:
			next_step = playing + 1
		playing = -1
		t = 0.0
		idle_t = 0.0


## 当たったときに振りを一瞬止める（見た目の手応え）
func hitstop(sec: float) -> void:
	stop_left = maxf(stop_left, sec)


## 3段目の後のスキで動けないか
func locked() -> bool:
	return recover_left > 0.0


## 振っている段の進み（0〜1）。振っていなければ 0
func progress() -> float:
	return clampf(t / step_sec[playing], 0.0, 1.0) if playing >= 0 else 0.0


## スキの進み（0〜1。スキでなければ 1）
func recover_progress() -> float:
	return 1.0 - recover_left / recover_sec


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
	c.recover_sec = TWIN_RECOVER_SEC
	c.chain_at = TWIN_CHAIN_AT
	c.buffer_from = TWIN_BUFFER_FROM
	c.hit_at = TWIN_HIT_AT
	c.reset_sec = TWIN_RESET_SEC
	c.last_step = TWIN_CROSS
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
	_hit_done = false
