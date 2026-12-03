# 手動運転（開発用。docs/design-3d.md「手動運転」）。キーボードを読んで、BattleWorld の操縦の入力に渡す。
# battle3d/ で Input を読むのはこのファイルだけにする。W/S：前後、A/D：曲がる、Space：スキル（ブースター）、R：出る位置に戻す。
extends Node

const BattleWorld := preload("res://battle3d/battle_world.gd")

var world: BattleWorld
## 運転する機体の番号（-1 なら運転しない）
var robot_index: int = 0
var _reset_was_down: bool = false
var _skill_was_down: bool = false


func setup(target: BattleWorld, index: int = 0) -> void:
	world = target
	robot_index = index


func _physics_process(_delta: float) -> void:
	if world == null or robot_index < 0 or robot_index >= world.robots.size():
		return
	var throttle: float = _axis(KEY_W, KEY_S)
	var steer: float = _axis(KEY_A, KEY_D)
	world.set_control(robot_index, steer, throttle)
	var skill_down: bool = Input.is_physical_key_pressed(KEY_SPACE)
	if skill_down and not _skill_was_down:
		world.use_skill(robot_index)
	_skill_was_down = skill_down
	var reset_down: bool = Input.is_physical_key_pressed(KEY_R)
	if reset_down and not _reset_was_down:
		world.reset_robot(robot_index)
	_reset_was_down = reset_down


static func _axis(plus: Key, minus: Key) -> float:
	return (1.0 if Input.is_physical_key_pressed(plus) else 0.0) - (1.0 if Input.is_physical_key_pressed(minus) else 0.0)
