# 人型メカの通常攻撃（3段：縦切り → 横切り → 回転切り）の進み方を決める（見た目だけ。ノードを使わないので画面なしで試せる）。
# 押すと次の段を振る。振っている途中で押すと覚えておき、つなぎの時刻で次の段へ移る。間があくと1段目に戻る。3段目の後はスキ（動けない）。
extends RefCounted

## 段の番号
const VERTICAL: int = 0
const HORIZONTAL: int = 1
const SPIN: int = 2
const STEP_COUNT: int = 3
const STEP_NAMES: Array[String] = ["縦切り", "横切り", "回転切り"]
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
	if playing < SPIN and t >= STEP_SEC[playing] * BUFFER_FROM[playing]:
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
		if idle_t >= RESET_SEC:
			next_step = VERTICAL
		return
	t += delta
	var dur: float = STEP_SEC[playing]
	if not _hit_done and t >= dur * HIT_AT[playing]:
		_hit_done = true
		hits.append(playing)
	if queued and t >= dur * CHAIN_AT[playing]:
		_start(playing + 1)
		return
	if t >= dur:
		if playing == SPIN:
			recover_left = RECOVER_SEC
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
	return clampf(t / STEP_SEC[playing], 0.0, 1.0) if playing >= 0 else 0.0


## スキの進み（0〜1。スキでなければ 1）
func recover_progress() -> float:
	return 1.0 - recover_left / RECOVER_SEC


## 最初の状態に戻す（やり直し）
func reset() -> void:
	playing = -1
	t = 0.0
	next_step = VERTICAL
	recover_left = 0.0
	idle_t = RESET_SEC
	queued = false
	stop_left = 0.0
	hits.clear()


## 計器に出す今の様子
func status_text() -> String:
	if recover_left > 0.0:
		return "スキ"
	if playing >= 0:
		return STEP_NAMES[playing]
	return "次：" + STEP_NAMES[next_step]


func _start(step: int) -> void:
	playing = step
	t = 0.0
	queued = false
	idle_t = 0.0
	_hit_done = false
