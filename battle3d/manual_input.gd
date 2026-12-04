# 手動運転（開発用。docs/design-3d.md「手動運転」）。キーボードを読んで、BattleWorld の操縦の入力に渡す。
# battle3d/ で Input を読むのはこのファイルだけにする。WASD は画面の向き（W 奥・S 手前・A 左・D 右、W+A で左奥）へ進む。
# 行きたい向きが機体の後ろ寄りなら、向きを変えずにそのままバックで下がる。
# tank_controls のときは機体から見た操作（W/S 前後、A/D 曲がる）。
# Space 長押し：ジェットパック（上限の高さまで上る）、Shift：スキル（ブースター）、F：チェーンフック、R：出る位置に戻す。
# キーの割り当て（keys）とハンドルの効き（steer_gain）は、画面を持つ側（試走場の設定）が差し替えられる。
extends Node

const BattleWorld := preload("res://battle3d/battle_world.gd")

## 行きたい向きと機体の向きのずれ（ラジアン）から、ハンドルへの倍率
const STEER_GAIN: float = 2.5
## ずれがこれより大きいときは、前に進まずにその場で向きを変える
const TURN_IN_PLACE_DEG: float = 75.0
## ずれがこれより大きい（行きたい向きが後ろ寄り）ときは、向きを変えずにバックで下がる。
## 真横（90°）はその場で回るまま残すため、90° より少し大きくする
const REVERSE_DEG: float = 110.0
## はじめのキーの割り当て（操作の名前 → 物理キー）
const DEFAULT_KEYS: Dictionary = {
	"forward": KEY_W, "back": KEY_S, "left": KEY_A, "right": KEY_D, "jet": KEY_SPACE, "skill": KEY_SHIFT, "hook": KEY_F,
	"reset": KEY_R,
}

var world: BattleWorld
## 今のキーの割り当て（DEFAULT_KEYS と同じ名前）と、ずれ（ラジアン）からハンドルへの倍率
var keys: Dictionary = DEFAULT_KEYS.duplicate()
var steer_gain: float = STEER_GAIN
## 運転する機体の番号（-1 なら運転しない）
var robot_index: int = 0
## 画面の奥の向き（水平）。画面を持つ側（試走場）がカメラに合わせて入れる
var view_forward: Vector3 = Vector3.FORWARD
## 機体から見た操作にするか（W/S で前後、A/D で曲がる。カメラが機体の真後ろを追う「前の設定」で使う）
var tank_controls: bool = false
var _reset_was_down: bool = false
var _skill_was_down: bool = false
var _hook_was_down: bool = false


func setup(target: BattleWorld, index: int = 0) -> void:
	world = target
	robot_index = index


func _physics_process(_delta: float) -> void:
	if world == null or robot_index < 0 or robot_index >= world.robots.size():
		return
	var ahead: float = _axis(_key("forward"), _key("back"))
	var right: float = _axis(_key("right"), _key("left"))
	var robot_fwd: Vector3 = world.robots[robot_index].global_transform.basis.x
	var c: Vector2 = tank_control(ahead, right) if tank_controls \
		else control_for(robot_fwd, view_forward, ahead, right, steer_gain)
	world.set_control(robot_index, c.x, c.y)
	world.set_jet(robot_index, Input.is_physical_key_pressed(_key("jet")))
	var skill_down: bool = Input.is_physical_key_pressed(_key("skill"))
	if skill_down and not _skill_was_down:
		world.use_skill(robot_index)
	_skill_was_down = skill_down
	var hook_down: bool = Input.is_physical_key_pressed(_key("hook"))
	if hook_down and not _hook_was_down:
		world.fire_hook(robot_index)
	_hook_was_down = hook_down
	var reset_down: bool = Input.is_physical_key_pressed(_key("reset"))
	if reset_down and not _reset_was_down:
		world.reset_robot(robot_index)
	_reset_was_down = reset_down


## 押しっぱなしのキーを「押した瞬間」と数えないようにする（設定画面から戻った直後に、スキルや戻すが出ないように）
func release_held() -> void:
	_skill_was_down = true
	_hook_was_down = true
	_reset_was_down = true


func _key(action: String) -> Key:
	return keys.get(action, DEFAULT_KEYS[action]) as Key


## 機体から見た操作（ahead：前へ +1、right：右へ +1）を、ハンドルとアクセルに直す。返す値：(steer, throttle)。steer の +1 は左
static func tank_control(ahead: float, right: float) -> Vector2:
	return Vector2(-right, ahead)


## 画面の向きの入力（ahead：奥へ +1、right：右へ +1）を、機体のハンドルとアクセルに直す。返す値：(steer, throttle)
## 行きたい向きへ機体を回し、向きが合ってくるほど前へ進む（大きくずれているときはその場で回る）。
## 行きたい向きが後ろ寄り（REVERSE_DEG より大きくずれる）なら、振り向かずに、お尻を行きたい向きへ合わせながらバックする
static func control_for(robot_fwd: Vector3, view_fwd: Vector3, ahead: float, right: float,
		gain: float = STEER_GAIN) -> Vector2:
	var f := Vector3(view_fwd.x, 0, view_fwd.z)
	if f.length_squared() < 1e-6 or (ahead == 0.0 and right == 0.0):
		return Vector2.ZERO
	f = f.normalized()
	var r: Vector3 = f.cross(Vector3.UP)  # 画面の右
	var want: Vector3 = (f * ahead + r * right).normalized()
	var fwd := Vector3(robot_fwd.x, 0, robot_fwd.z)
	if fwd.length_squared() < 1e-6:
		return Vector2.ZERO
	fwd = fwd.normalized()
	# 上から見て反時計回りが正（steer の +1 は左）
	var ang: float = atan2(fwd.cross(want).y, fwd.dot(want))
	var rev: float = deg_to_rad(REVERSE_DEG)
	if absf(ang) > rev:
		# 後ろの向きから見たずれ。機体を反時計回りに回すと後ろも反時計回りに回るので、ハンドルの向きは前と同じに決まる
		var back: Vector3 = -fwd
		var ang_b: float = atan2(back.cross(want).y, back.dot(want))
		var steer_b: float = clampf(ang_b * gain, -1.0, 1.0)
		return Vector2(steer_b, -cos(ang_b / (PI - rev) * PI * 0.5))
	var steer: float = clampf(ang * gain, -1.0, 1.0)
	var lim: float = deg_to_rad(TURN_IN_PLACE_DEG)
	var throttle: float = 0.0 if absf(ang) >= lim else cos(ang / lim * PI * 0.5)
	return Vector2(steer, throttle)


static func _axis(plus: Key, minus: Key) -> float:
	return (1.0 if Input.is_physical_key_pressed(plus) else 0.0) - (1.0 if Input.is_physical_key_pressed(minus) else 0.0)
