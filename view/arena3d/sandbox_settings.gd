# 3D試走場の設定（開発用）。キーの割り当て・感度・カメラ・機体のパーツ（フレーム・武器・ブースター・ジェットパック・チェーンフック）を持ち、user:// のファイルに保存して次に開いたときも使う。
# 画面は sandbox_settings_panel.gd、使うのは sandbox_3d.gd。手動運転のキーは battle3d/manual_input.gd の名前と同じにする。
extends RefCounted

const ManualInput := preload("res://battle3d/manual_input.gd")

const PATH: String = "user://sandbox3d_settings.cfg"
## 保存の形の版。3 で設定を開くのを Esc だけにし、やり直しを Enter に戻した。古い版のキーの割り当ては読まない
const SAVE_VERSION: int = 3
## 試走場だけで使うキー（操作の名前 → 物理キー）。手動運転のキーは ManualInput.DEFAULT_KEYS
const SANDBOX_KEYS: Dictionary = {
	"cam_left": KEY_Q, "cam_right": KEY_E, "cam_mode": KEY_V, "camera": KEY_C, "switch": KEY_TAB, "watch": KEY_P,
	"weapon": KEY_L, "booster": KEY_K, "stage": KEY_G, "restart": KEY_ENTER,
}
## 設定画面に並べる順番と、その呼び名。cam_left から下が試走場のキー
const ACTION_ORDER: Array[String] = [
	"forward", "back", "left", "right", "jet", "skill", "hook", "reset",
	"cam_left", "cam_right", "cam_mode", "camera", "switch", "watch", "weapon", "booster", "stage", "restart",
]
## 画面に出す呼び名。括弧を使わず短くする
const ACTION_TEXT: Dictionary = {
	"forward": "前進", "back": "後退", "left": "左", "right": "右",
	"jet": "ジェットパック 長押し", "skill": "ブースト", "hook": "チェーンフック", "reset": "スタート位置に戻る",
	"cam_left": "カメラ左回転", "cam_right": "カメラ右回転", "cam_mode": "カメラ操作の切り替え",
	"camera": "視点の切り替え", "switch": "操作する機体の切り替え", "watch": "CPU同士で観戦",
	"weapon": "武器の切り替え", "booster": "ブースターの付け外し", "stage": "ステージの切り替え", "restart": "やり直し",
}
## 割り当てられないキー。設定を開く・閉じるに使う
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
## 機体ごとのジェットパックの有無
var jetpack: Array[bool] = []
## 機体ごとのチェーンフックの有無
var hook: Array[bool] = []
## 機体ごとのフレームのID（parts.json）。3Dで使えるかは試走場が確かめる
var frame: Array[String] = []
var _first_frame: String = ""
## 試走場のはじめの装備（初期設定に戻すときに使う）
var _first_loadout: Array[int] = []
var _first_booster: Array[bool] = []


## first_frame ははじめのフレーム（rules.json の battle3d.frames.reference）
func _init(first_loadout: Array[int], first_booster: Array[bool], first_frame: String = "frame_spider") -> void:
	_first_loadout = first_loadout.duplicate()
	_first_booster = first_booster.duplicate()
	_first_frame = first_frame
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
	jetpack = []
	hook = []
	frame = []
	for i: int in _first_loadout.size():
		jetpack.append(true)
		hook.append(true)
		frame.append(_first_frame)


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


func _has_duplicate_keys() -> bool:
	var seen: Dictionary = {}
	for action: String in keys:
		if seen.has(keys[action]):
			return true
		seen[keys[action]] = true
	return false


static func key_text(key: Key) -> String:
	return OS.get_keycode_string(key) if key != KEY_NONE else "（なし）"


func save_file(path: String = PATH) -> Error:
	var cf := ConfigFile.new()
	cf.set_value("meta", "version", SAVE_VERSION)
	for action: String in keys:
		cf.set_value("keys", action, int(keys[action]))
	for name: String in values:
		cf.set_value("values", name, float(values[name]))
	cf.set_value("camera", "invert_y", invert_y)
	cf.set_value("camera", "mode", cam_mode)
	cf.set_value("camera", "chase", chase)
	cf.set_value("parts", "loadout", Array(loadout))
	cf.set_value("parts", "booster", Array(booster))
	cf.set_value("parts", "jetpack", Array(jetpack))
	cf.set_value("parts", "hook", Array(hook))
	cf.set_value("parts", "frame", Array(frame))
	return cf.save(path)


## 保存した設定を読む。ないとき・壊れているときは今の値のまま（読めた分だけ使う）。読めたら true。
## loadout_count / cam_mode_count は、武器の組み合わせとカメラの操作のモードの数（範囲の外を読まないように）
func load_file(path: String, loadout_count: int, cam_mode_count: int) -> bool:
	var cf := ConfigFile.new()
	if cf.load(path) != OK:
		return false
	if int(cf.get_value("meta", "version", 1)) >= SAVE_VERSION:
		for action: String in keys:
			var k: int = int(cf.get_value("keys", action, int(keys[action])))
			if k != KEY_NONE and k != RESERVED_KEY:
				keys[action] = k
		if _has_duplicate_keys():
			keys = ManualInput.DEFAULT_KEYS.duplicate()  # 壊れた割り当ては初めに戻す
			keys.merge(SANDBOX_KEYS)
	for name: String in values:
		set_value(name, float(cf.get_value("values", name, values[name])))
	invert_y = bool(cf.get_value("camera", "invert_y", invert_y))
	cam_mode = clampi(int(cf.get_value("camera", "mode", cam_mode)), 0, cam_mode_count - 1)
	chase = bool(cf.get_value("camera", "chase", chase))
	var lo: Variant = cf.get_value("parts", "loadout", [])
	var bo: Variant = cf.get_value("parts", "booster", [])
	var je: Variant = cf.get_value("parts", "jetpack", [])
	var ho: Variant = cf.get_value("parts", "hook", [])
	var fr: Variant = cf.get_value("parts", "frame", [])
	for i: int in loadout.size():
		if fr is Array and i < (fr as Array).size() and fr[i] is String:
			frame[i] = fr[i]
		if lo is Array and i < (lo as Array).size():
			loadout[i] = clampi(int(lo[i]), 0, loadout_count - 1)
		if bo is Array and i < (bo as Array).size():
			booster[i] = bool(bo[i])
		if je is Array and i < (je as Array).size():
			jetpack[i] = bool(je[i])
		if ho is Array and i < (ho as Array).size():
			hook[i] = bool(ho[i])
	return true
