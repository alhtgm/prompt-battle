# 3Dのバトルの機体1体のルールの状態（HP・体当たりの待ち時間・与えたダメージ・ひっくり返っている時間・今の方針と考えるための記録）。
# 位置や速さは物理の体（robot_body.gd）が持つ。BattleWorld が書き換え、画面とテストは読むだけにする。
extends RefCounted

var hp: float = 1.0
var max_hp: float = 1.0
## 次に体当たりのダメージが入るまでの秒数
var ram_cd: float = 0.0
## 相手に与えたダメージの合計
var dealt: float = 0.0
## 傾きが起き上がりの角度を超えている時間（秒）
var flip_t: float = 0.0
## 乗り上げて（四隅が接地しないまま）止まっている時間（秒）
var beached_t: float = 0.0

# ---- 操縦士（CPU）----
## 今の方針と一言
var intent: String = "hold"
var say: String = ""
## 最後に戦況を渡した試合時間と、考え直す切っ掛け（空ならなし）
var last_think_t: float = -INF
var trigger: String = ""
## 前回考えてから起きたこと（戦況の events に入れる）と、受けたダメージの合計
var notes: Array[String] = []
var damage_since: float = 0.0
## 切っ掛けを「なった瞬間」だけ拾うための前回の様子
var was_flipped: bool = false
var enemy_was_near_pit: bool = false
var hp_was_low: bool = false


func reset(hp_max: float) -> void:
	max_hp = maxf(1.0, hp_max)
	hp = max_hp
	ram_cd = 0.0
	dealt = 0.0
	flip_t = 0.0
	beached_t = 0.0
	intent = "hold"
	say = ""
	last_think_t = -INF
	trigger = ""
	notes.clear()
	damage_since = 0.0
	was_flipped = false
	enemy_was_near_pit = false
	hp_was_low = false


func hp_ratio() -> float:
	return hp / max_hp
