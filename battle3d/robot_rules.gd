# 3Dのバトルの機体1体のルールの状態（HP・体当たりの待ち時間・与えたダメージ・ひっくり返っている時間）。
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


func reset(hp_max: float) -> void:
	max_hp = maxf(1.0, hp_max)
	hp = max_hp
	ram_cd = 0.0
	dealt = 0.0
	flip_t = 0.0


func hp_ratio() -> float:
	return hp / max_hp
