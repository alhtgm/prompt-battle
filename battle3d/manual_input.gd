# 手動運転（開発用。docs/design-3d.md「手動運転」）。キーボードを読んで、BattleWorld の操縦の入力に渡す。
# battle3d/ で Input を読むのはこのファイルだけにする。WASD は画面の向き（W 奥・S 手前・A 左・D 右、W+A で左奥）へ進む。
# tank_controls のときは機体から見た操作（W/S 前後、A/D 曲がる）。Space：スキル（ブースター）、R：出る位置に戻す。
extends Node

const BattleWorld := preload("res://battle3d/battle_world.gd")

## 行きたい向きと機体の向きのずれ（ラジアン）から、ハンドルへの倍率
const STEER_GAIN: float = 2.5
## ずれがこれより大きいときは、前に進まずにその場で向きを変える
const TURN_IN_PLACE_DEG: float = 75.0

var world: BattleWorld
## 運転する機体の番号（-1 なら運転しない）
var robot_index: int = 0
## 画面の奥の向き（水平）。画面を持つ側（試走場）がカメラに合わせて入れる
var view_forward: Vector3 = Vector3.FORWARD
## 機体から見た操作にするか（W/S で前後、A/D で曲がる。カメラが機体の真後ろを追う「前の設定」で使う）
var tank_controls: bool = false
## 止めておくか（画面の演出で動けない間。試走場の EXモードで、剣の3段目の後のスキに使う）。止めている間は操縦を 0 にし、スキルも使わない
var hold: bool = false
## 自動で走らせる方針（空でなければキーを読まず、CPUの実行役 driver_3d.gd がこの方針で走らせる。壁は回り込み、落ちる縁では止まる）。
## 試走場の EXモードの暴走で "charge"（相手へ突撃）に使う。自動の間はスキルも使わない
var auto_intent: String = ""
var _auto_was: String = ""
var _reset_was_down: bool = false
var _skill_was_down: bool = false


func setup(target: BattleWorld, index: int = 0) -> void:
	world = target
	robot_index = index


func _physics_process(delta: float) -> void:
	if world == null or robot_index < 0 or robot_index >= world.robots.size():
		return
	var ahead: float = _axis(KEY_W, KEY_S)
	var right: float = _axis(KEY_D, KEY_A)
	var robot_fwd: Vector3 = world.robots[robot_index].global_transform.basis.x
	var c: Vector2 = tank_control(ahead, right) if tank_controls else control_for(robot_fwd, view_forward, ahead, right)
	var charging: bool = auto_intent != ""
	if charging:
		if _auto_was == "":
			world.drivers[robot_index].reset()  # 前に引いた道を捨てて、今の位置から道を引き直す
		var d: Dictionary = world.drivers[robot_index].drive(delta, auto_intent)
		c = Vector2(float(d["steer"]), float(d["throttle"]))
	_auto_was = auto_intent
	if hold:
		c = Vector2.ZERO
	world.set_control(robot_index, c.x, c.y)
	var skill_down: bool = Input.is_physical_key_pressed(KEY_SPACE)
	if skill_down and not _skill_was_down and not hold and not charging:
		world.use_skill(robot_index)
	_skill_was_down = skill_down
	var reset_down: bool = Input.is_physical_key_pressed(KEY_R)
	if reset_down and not _reset_was_down:
		world.reset_robot(robot_index)
	_reset_was_down = reset_down


## 機体から見た操作（ahead：前へ +1、right：右へ +1）を、ハンドルとアクセルに直す。返す値：(steer, throttle)。steer の +1 は左
static func tank_control(ahead: float, right: float) -> Vector2:
	return Vector2(-right, ahead)


## 画面の向きの入力（ahead：奥へ +1、right：右へ +1）を、機体のハンドルとアクセルに直す。返す値：(steer, throttle)
## 行きたい向きへ機体を回し、向きが合ってくるほど前へ進む（大きくずれているときはその場で回る）
static func control_for(robot_fwd: Vector3, view_fwd: Vector3, ahead: float, right: float) -> Vector2:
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
	var steer: float = clampf(ang * STEER_GAIN, -1.0, 1.0)
	var lim: float = deg_to_rad(TURN_IN_PLACE_DEG)
	var throttle: float = 0.0 if absf(ang) >= lim else cos(ang / lim * PI * 0.5)
	return Vector2(steer, throttle)


static func _axis(plus: Key, minus: Key) -> float:
	return (1.0 if Input.is_physical_key_pressed(plus) else 0.0) - (1.0 if Input.is_physical_key_pressed(minus) else 0.0)
