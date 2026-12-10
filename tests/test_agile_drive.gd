# 試走場の EXモードの機敏な操作の決まり（battle3d/agile_drive.gd）のテスト。ダッシュでスタミナが減り、足りなければダッシュも跳ぶこともできず、
# 少し待つと戻ること、空中では決まった回数だけもう一度跳べること、押した向きの計算を確かめる。
extends "res://tests/support/test_case.gd"

const AgileDrive := preload("res://battle3d/agile_drive.gd")
const ManualInput := preload("res://battle3d/manual_input.gd")
const DT: float = 1.0 / 60.0


func _cfg() -> Dictionary:
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
	return d["battle3d"]["ex_agile"]


func _run(a: AgileDrive, sec: float, dash: bool, grounded: bool = true) -> void:
	for k: int in roundi(sec / DT):
		a.update(DT, dash, grounded)


func test_dash_drains_and_regenerates() -> void:
	var cfg: Dictionary = _cfg()
	var a := AgileDrive.new(cfg)
	_run(a, 0.5, true)
	check(a.dashing, "Shift を押して動くとダッシュする")
	check(absf(a.stamina - (float(cfg["stamina_max"]) - float(cfg["dash_drain"]) * 0.5)) < 1.0, "ダッシュ中はスタミナが減る（%.1f）" % a.stamina)
	for k: int in 1000:
		a.update(DT, true, true)
		if a.stamina <= 0.0:
			break
	check(not a.dashing and a.stamina <= 0.0, "スタミナが尽きるとダッシュが止まる")
	_run(a, 0.2, true)
	check(not a.dashing, "尽きた後は、少し戻るまでダッシュできない")
	check_eq(a.try_jump(true), 0.0, "スタミナが足りないと跳べない")
	var before: float = a.stamina
	_run(a, float(cfg["regen_delay"]) * 0.5, false)
	check_eq(a.stamina, before, "使い終わってすぐは戻らない")
	_run(a, float(cfg["regen_delay"]) + 1.0, false)
	check(a.stamina > before + 10.0, "少し待つとだんだん戻る")
	_run(a, 10.0, false)
	check_eq(a.stamina, float(cfg["stamina_max"]), "最大まで戻る")


func test_jump_and_air_jump() -> void:
	var cfg: Dictionary = _cfg()
	var a := AgileDrive.new(cfg)
	check_eq(a.try_jump(true), float(cfg["jump_speed"]), "地面から跳べる")
	check_eq(a.try_jump(false), float(cfg["air_jump_speed"]), "空中でもう一度跳べる")
	check_eq(a.try_jump(false), 0.0, "空中で跳べる回数には限りがある")
	a.update(DT, false, true)
	check_eq(a.air_jumps_used, 0, "着地すると空中で跳べる回数が戻る")
	check(a.stamina < float(cfg["stamina_max"]) - float(cfg["jump_cost"]) - float(cfg["air_jump_cost"]) + 1.0, "跳ぶとスタミナを使う")


func test_agile_direction_follows_view() -> void:
	var fwd := Vector3(0, 0, -1)
	check(ManualInput.agile_dir(fwd, 1.0, 0.0).distance_to(Vector3(0, 0, -1)) < 1e-4, "W で画面の奥へ")
	check(ManualInput.agile_dir(fwd, 0.0, 1.0).distance_to(Vector3(1, 0, 0)) < 1e-4, "D で画面の右へ")
	check(absf(ManualInput.agile_dir(fwd, 1.0, 1.0).length() - 1.0) < 1e-4, "斜めでも速さは同じ")
	check_eq(ManualInput.agile_dir(fwd, 0.0, 0.0), Vector3.ZERO, "離すと止まる")
