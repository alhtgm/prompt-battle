# 試走場の EXモード（人型メカ）を手で運転するときの機敏な操作の決まり（rules.json の battle3d.ex_agile）。ノードを使わないので画面なしで試せる。
# スタミナを持ち、ダッシュ（Shift を押している間）は毎秒減り、跳ぶ（Space）と一度に減る。足りなければダッシュも跳ぶこともできない。
# 使い終わってから少し待つと、だんだん戻る。空中では決まった回数だけもう一度跳べる（着地で戻る）。
extends RefCounted

var cfg: Dictionary = {}
var stamina: float = 0.0
## ダッシュしているか（update が決める）
var dashing: bool = false
## 空中で跳んだ回数
var air_jumps_used: int = 0
## 使ってから戻り始めるまでの残り（秒）
var _regen_wait: float = 0.0


func _init(agile_cfg: Dictionary) -> void:
	cfg = agile_cfg
	stamina = float(cfg["stamina_max"])


## 時間を進める。want_dash：Shift を押していて動こうとしているか、grounded：地面に着いているか
func update(delta: float, want_dash: bool, grounded: bool) -> void:
	if grounded:
		air_jumps_used = 0
	if want_dash and (dashing or stamina >= float(cfg["dash_min"])) and stamina > 0.0:
		dashing = true
		stamina = maxf(0.0, stamina - float(cfg["dash_drain"]) * delta)
		_regen_wait = float(cfg["regen_delay"])
		if stamina <= 0.0:
			dashing = false
		return
	dashing = false
	if _regen_wait > 0.0:
		_regen_wait = maxf(0.0, _regen_wait - delta)
		return
	stamina = minf(float(cfg["stamina_max"]), stamina + float(cfg["regen_rate"]) * delta)


## 跳ぶ。跳べたら上向きの速さ（m/s）、跳べなければ 0。地面からは jump_cost、空中では air_jump_cost のスタミナを使う
func try_jump(grounded: bool) -> float:
	if grounded:
		if stamina < float(cfg["jump_cost"]):
			return 0.0
		_use(float(cfg["jump_cost"]))
		return float(cfg["jump_speed"])
	if air_jumps_used >= int(cfg["air_jumps"]) or stamina < float(cfg["air_jump_cost"]):
		return 0.0
	air_jumps_used += 1
	_use(float(cfg["air_jump_cost"]))
	return float(cfg["air_jump_speed"])


## スタミナの割合（0〜1。計器に出す）
func ratio() -> float:
	return stamina / float(cfg["stamina_max"])


func reset() -> void:
	stamina = float(cfg["stamina_max"])
	dashing = false
	air_jumps_used = 0
	_regen_wait = 0.0


func _use(amount: float) -> void:
	stamina = maxf(0.0, stamina - amount)
	_regen_wait = float(cfg["regen_delay"])
