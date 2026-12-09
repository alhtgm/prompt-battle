# 人型メカの暴走モードの進み方（見た目と操縦だけ。ノードを使わないので画面なしで試せる）。
# 4→5→4→5 と続けて押すと暴走する：咆哮して剣が双剣に割れ（ROAR）→ 敵へがむしゃらに突撃する（RAGE）→ 時間切れでオーバーヒートして動けない（OVERHEAT）→ 次に暴走できるまで待つ（COOLDOWN）。
extends RefCounted

## 状態
const IDLE: int = 0
const ROAR: int = 1
const RAGE: int = 2
const OVERHEAT: int = 3
const COOLDOWN: int = 4

## 発動のコマンド（数字のキー）と、1つ押してから次を押すまでの最大の間（秒）
const COMMAND: Array[int] = [4, 5, 4, 5]
const COMMAND_GAP: float = 0.6
## 咆哮して剣が割れる長さ（秒）。この間は動かない
const ROAR_SEC: float = 0.9
## 暴走の長さ（秒。咆哮を含む）
const RAGE_SEC: float = 10.0
## オーバーヒートで動けない長さ（秒）。初めのうちに双剣を1本に戻す
const OVERHEAT_SEC: float = 2.0
## もう一度暴走できるまで待つ長さ（秒。オーバーヒートの後から数える）
const COOLDOWN_SEC: float = 20.0
## 咆哮の中で剣が割れる時刻と、割れ終わる時刻（咆哮の長さに対する割合）
const SPLIT_FROM: float = 0.38
const SPLIT_TO: float = 0.55
## オーバーヒートの中で双剣を戻し終える時刻（オーバーヒートの長さに対する割合）
const JOIN_FROM: float = 0.0
const JOIN_TO: float = 0.3

var state: int = IDLE
## 今の状態に入ってから経った時間（秒）
var t: float = 0.0
## 暴走に入ってから経った時間（秒。咆哮を含む）
var rage_t: float = 0.0
## 待ちの残り（秒）
var cooldown_left: float = 0.0
## 打ち込んだコマンドの数と、最後に押した時刻
var _matched: int = 0
var _last_press: float = -99.0
## 前の update から今回までに起きたこと（画面が読んで消す）："roar" "split" "rage" "overheat" "join" "ready"
var events: Array[String] = []


## 数字のキー key を時刻 now（秒）に押した。コマンドがそろって暴走に入ったら true
func press(key: int, now: float) -> bool:
	if now - _last_press > COMMAND_GAP:
		_matched = 0
	_last_press = now
	if key == COMMAND[_matched]:
		_matched += 1
	else:
		_matched = 1 if key == COMMAND[0] else 0
	if _matched < COMMAND.size():
		return false
	_matched = 0
	if state != IDLE:
		return false
	_enter(ROAR)
	rage_t = 0.0
	events.append("roar")
	return true


## 時間を進める
func update(delta: float) -> void:
	t += delta
	match state:
		ROAR, RAGE:
			var before: float = rage_t
			rage_t += delta
			if state == ROAR and before < ROAR_SEC * SPLIT_FROM and rage_t >= ROAR_SEC * SPLIT_FROM:
				events.append("split")
			if state == ROAR and rage_t >= ROAR_SEC:
				_enter(RAGE)
				events.append("rage")
			if rage_t >= RAGE_SEC:
				_enter(OVERHEAT)
				events.append("overheat")
		OVERHEAT:
			if t - delta < OVERHEAT_SEC * JOIN_TO and t >= OVERHEAT_SEC * JOIN_TO:
				events.append("join")
			if t >= OVERHEAT_SEC:
				_enter(COOLDOWN)
				cooldown_left = COOLDOWN_SEC
		COOLDOWN:
			cooldown_left = maxf(0.0, cooldown_left - delta)
			if cooldown_left <= 0.0:
				_enter(IDLE)
				events.append("ready")


## 操縦できないか（咆哮・暴走・オーバーヒートの間）
func uncontrolled() -> bool:
	return state == ROAR or state == RAGE or state == OVERHEAT


## その場から動けないか（咆哮とオーバーヒートの間）
func locked() -> bool:
	return state == ROAR or state == OVERHEAT


## 敵へ突撃しているか
func raging() -> bool:
	return state == RAGE


## 赤く光る強さ（0〜1）：咆哮で一気に上がり、オーバーヒートでだんだん冷める
func heat() -> float:
	match state:
		ROAR:
			return smoothstep(0.0, ROAR_SEC * SPLIT_FROM, rage_t)
		RAGE:
			return 1.0
		OVERHEAT:
			return 1.0 - smoothstep(0.0, OVERHEAT_SEC, t)
	return 0.0


## 剣の割れ具合（0：1本 → 1：双剣）
func split() -> float:
	match state:
		ROAR:
			return smoothstep(ROAR_SEC * SPLIT_FROM, ROAR_SEC * SPLIT_TO, rage_t)
		RAGE:
			return 1.0
		OVERHEAT:
			return 1.0 - smoothstep(OVERHEAT_SEC * JOIN_FROM, OVERHEAT_SEC * JOIN_TO, t)
	return 0.0


## 咆哮の進み（0〜1）
func roar_progress() -> float:
	return clampf(rage_t / ROAR_SEC, 0.0, 1.0) if state == ROAR else 1.0


## オーバーヒートの進み（0〜1）
func overheat_progress() -> float:
	return clampf(t / OVERHEAT_SEC, 0.0, 1.0) if state == OVERHEAT else 0.0


## 暴走の残り（秒）
func rage_left() -> float:
	return maxf(0.0, RAGE_SEC - rage_t) if state == ROAR or state == RAGE else 0.0


## 最初の状態に戻す（やり直し）
func reset() -> void:
	_enter(IDLE)
	rage_t = 0.0
	cooldown_left = 0.0
	_matched = 0
	_last_press = -99.0
	events.clear()


## 計器に出す今の様子
func status_text() -> String:
	match state:
		ROAR:
			return "暴走！"
		RAGE:
			return "暴走中 %.1f秒" % rage_left()
		OVERHEAT:
			return "オーバーヒート"
		COOLDOWN:
			return "暴走まで %.0f秒" % ceilf(cooldown_left)
	return "4→5→4→5 で暴走"


func _enter(s: int) -> void:
	state = s
	t = 0.0
