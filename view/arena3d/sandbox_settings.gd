# 3D試走場の設定（開発用）。キーの割り当て・感度・カメラ・機体のパーツを持ち、user:// のファイルに保存して次に開いたときも使う。
# 画面は sandbox_settings_panel.gd、使うのは sandbox_3d.gd。手動運転のキーは battle3d/manual_input.gd の名前と同じにする。
extends RefCounted

const ManualInput := preload("res://battle3d/manual_input.gd")

const PATH: String = "user://sandbox3d_settings.cfg"
## 試走場だけで使うキー（操作の名前 → 物理キー）。手動運転のキーは ManualInput.DEFAULT_KEYS
const SANDBOX_KEYS: Dictionary = {
	"cam_left": KEY_Q, "cam_right": KEY_E, "cam_mode": KEY_V, "camera": KEY_C, "switch": KEY_TAB, "watch": KEY_P,
	"weapon": KEY_L, "booster": KEY_K, "stage": KEY_G, "restart": KEY_ENTER,
}
## 設定画面に並べる順番と、その呼び名
const ACTION_ORDER: Array[String] = [
	"forward", "back", "left", "right", "jet", "skill", "reset",
	"cam_left", "cam_right", "cam_mode", "camera", "switch", "watch", "weapon", "booster", "stage", "restart",
]
const ACTION_TEXT: Dictionary = {
	"forward": "奥へ進む（前の設定では前へ）", "back": "手前へ（バック）", "left": "左へ", "right": "右へ",
	"jet": "ジェットパック（長押し）", "skill": "ブースト", "reset": "出る位置に戻す",
	"cam_left": "カメラを左へ回す", "cam_right": "カメラを右へ回す", "cam_mode": "カメラの操作を替える",
	"camera": "追いかける／見下ろす", "switch": "運転する機体を替える", "watch": "2体ともCPUにする",
	"weapon": "武器を替える", "booster": "ブースターを付け外し", "stage": "ステージを替える", "restart": "やり直す",
}
## 割り当てられないキー（設定画面を開く・閉じるに使う）
const RESERVED_KEY: Key = KEY_ESCAPE

## 感度・カメラの数値：既定値と、スライダの [最小, 最大, 刻み]
const DEFAULTS: Dictionary = {
	"mouse_deg_per_pixel": 0.15, "cam_turn_deg": 100.0, "steer_gain": ManualInput.STEER_GAIN,
	"cam_distance": 1.0, "fov": 60.0,
}
const RANGES: Dictionary = {
	"mouse_deg_per_pixel": [0.03, 0.5, 0.01], "cam_turn_deg": [30.0, 250.0, 5.0], "steer_gain": [1.0, 5.0, 0.1],
	"cam_distance": [0.6, 1.6, 0.05], "fov": [45.0, 90.0, 1.0],
}

## 操作の名前 → 物理キー（手動運転のキーと試走場のキーの両方）
var keys: Dictionary = {}
## 感度・カメラの数値（DEFAULTS と同じ名前）
var values: Dictionary = {}
var invert_y: bool = false
## カメラの操作のモード（sandbox_3d.gd の CAM_*）と、追いかけるか（false なら見下ろす）
var cam_mode: int = 0
var chase: bool = true
## 機体ごとの武器（sandbox_3d.gd の LOADOUTS の番号）と、ブースターの有無
var loadout: Array[int] = []
var booster: Array[bool] = []
## 試走場のはじめの装備（初期設定に戻すときに使う）
var _first_loadout: Array[int] = []
var _first_booster: Array[bool] = []


func _init(first_loadout: Array[int], first_booster: Array[bool]) -> void:
	_first_loadout = first_loadout.duplicate()
	_first_booster = first_booster.duplicate()
	reset_defaults()


func reset_defaults() -> void:
	keys = ManualInput.DEFAULT_KEYS.duplicate()
	keys.merge(SANDBOX_KEYS)
	values = DEFAULTS.duplicate()
	invert_y = false
	cam_mode = 0
	chase = true
	loadout = _first_loadout.duplicate()
	booster = _first_booster.duplicate()


## 手動運転に渡すキー（ManualInput.DEFAULT_KEYS の名前だけ）
func manual_keys() -> Dictionary:
	var out: Dictionary = {}
	for action: String in ManualInput.DEFAULT_KEYS:
		out[action] = keys[action]
	return out


## action に key を割り当てる。ほかの操作が同じキーを使っていたら、その操作には action の前のキーを渡す（入れ替え）。
## 入れ替えた操作の名前を返す（なければ ""）。割り当てられないキーなら何もせず "-" を返す
func bind(action: String, key: Key) -> String:
	if key == RESERVED_KEY or key == KEY_NONE or not keys.has(action):
		return "-"
	var swapped: String = ""
	for other: String in keys:
		if other != action and keys[other] == key:
			keys[other] = keys[action]
			swapped = other
	keys[action] = key
	return swapped


func set_value(name: String, v: float) -> void:
	var r: Array = RANGES[name]
	values[name] = clampf(v, float(r[0]), float(r[1]))


static func key_text(key: Key) -> String:
	return OS.get_keycode_string(key) if key != KEY_NONE else "（なし）"


func save_file(path: String = PATH) -> Error:
	var cf := ConfigFile.new()
	for action: String in keys:
		cf.set_value("keys", action, int(keys[action]))
	for name: String in values:
		cf.set_value("values", name, float(values[name]))
	cf.set_value("camera", "invert_y", invert_y)
	cf.set_value("camera", "mode", cam_mode)
	cf.set_value("camera", "chase", chase)
	cf.set_value("parts", "loadout", Array(loadout))
	cf.set_value("parts", "booster", Array(booster))
	return cf.save(path)


## 保存した設定を読む。ないとき・壊れているときは今の値のまま（読めた分だけ使う）。読めたら true。
## loadout_count / cam_mode_count は、武器の組み合わせとカメラの操作のモードの数（範囲の外を読まないように）
func load_file(path: String, loadout_count: int, cam_mode_count: int) -> bool:
	var cf := ConfigFile.new()
	if cf.load(path) != OK:
		return false
	for action: String in keys:
		var k: int = int(cf.get_value("keys", action, int(keys[action])))
		if k != KEY_NONE and k != RESERVED_KEY:
			keys[action] = k
	for name: String in values:
		set_value(name, float(cf.get_value("values", name, values[name])))
	invert_y = bool(cf.get_value("camera", "invert_y", invert_y))
	cam_mode = clampi(int(cf.get_value("camera", "mode", cam_mode)), 0, cam_mode_count - 1)
	chase = bool(cf.get_value("camera", "chase", chase))
	var lo: Variant = cf.get_value("parts", "loadout", [])
	var bo: Variant = cf.get_value("parts", "booster", [])
	for i: int in loadout.size():
		if lo is Array and i < (lo as Array).size():
			loadout[i] = clampi(int(lo[i]), 0, loadout_count - 1)
		if bo is Array and i < (bo as Array).size():
			booster[i] = bool(bo[i])
	return true
