# 3Dのバトルの機体1体のルールの状態（HP・体当たりの待ち時間・与えたダメージ・ひっくり返っている時間・止められている時間・火傷・
# 自爆の導火線・今の方針と考えるための記録）。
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
## 加速板：次に打ち出されるまでの秒数と、打ち出されたあと板から出たか（出るまで true で、また打ち出されない）
var boost_cd: float = 0.0
var boost_lock: bool = false
## 最後に相手と触れていた試合時間と、最後にダメージを受けた試合時間（自分で落ちたかを見分けるため。まだなら -INF）
var last_touch_t: float = -INF
var last_hit_t: float = -INF
## EMP で止められている残りの秒数（操縦・武器・スキルが効かない）
var stun_t: float = 0.0
## 火傷：残りの秒数、1秒あたりのダメージ、火傷にした機体の番号
var burn_t: float = 0.0
var burn_dps: float = 0.0
var burn_by: int = -1
## 自爆装置の導火線の残りの秒数（-1 は火がついていない）と、はじめの長さ。自爆し終えたか
var fuse_t: float = -1.0
var fuse_total: float = 0.0
var self_destructed: bool = false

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
## サドンデスの予告を伝えた、崩れる時刻（同じ予告で何度も考え直さないように）
var warned_for: float = -INF


func reset(hp_max: float) -> void:
	max_hp = maxf(1.0, hp_max)
	hp = max_hp
	ram_cd = 0.0
	dealt = 0.0
	flip_t = 0.0
	beached_t = 0.0
	boost_cd = 0.0
	boost_lock = false
	last_touch_t = -INF
	last_hit_t = -INF
	stun_t = 0.0
	burn_t = 0.0
	burn_dps = 0.0
	burn_by = -1
	fuse_t = -1.0
	fuse_total = 0.0
	self_destructed = false
	intent = "hold"
	say = ""
	last_think_t = -INF
	trigger = ""
	notes.clear()
	damage_since = 0.0
	was_flipped = false
	enemy_was_near_pit = false
	hp_was_low = false
	warned_for = -INF


func hp_ratio() -> float:
	return hp / max_hp
