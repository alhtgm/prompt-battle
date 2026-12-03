# 3D物理の実験の試走場（開発用。製品には出さない）。段丘ステージで機体を手で運転して、走りの手触りと段差・坂を確かめる。
# W/S：前後、A/D：曲がる、R：出る位置に戻す、C：カメラ（追いかける／見下ろす）。落ちたら少し待って自動で戻る。
extends Node3D

const Data3D := preload("res://battle3d/data3d.gd")
const BattleWorld := preload("res://battle3d/battle_world.gd")
const ManualInput := preload("res://battle3d/manual_input.gd")
const StageView := preload("res://view/arena3d/stage_view.gd")
const Robot3DView := preload("res://view/arena3d/robot3d_view.gd")

const STAGE_ID: String = "terrace"
const ROBOT_COLOR := Color(0.85, 0.35, 0.15)
## 追いかけるカメラ：機体の後ろ・上への距離と、追いつく速さ（1秒あたり）
const CHASE_BACK: float = 7.5
const CHASE_UP: float = 4.0
const CHASE_FOLLOW: float = 5.0
const OVERVIEW_POS := Vector3(0, 26, 24)
## 追いかけるカメラを、外周の壁からこれだけ内側に収める
const CAMERA_WALL_MARGIN: float = 0.6
## 落ちてから自動で戻るまでの秒数
const FALL_RESET_SEC: float = 1.5

var world: BattleWorld
var robot_view: Robot3DView
var camera: Camera3D
var hud: Label
var _chase: bool = true
var _c_was_down: bool = false
var _fallen_for: float = 0.0


func _ready() -> void:
	var data := Data3D.new()
	if not data.load_dir():
		push_error("3Dのデータが読めない：%s" % ", ".join(data.errors))
		return
	world = BattleWorld.new()
	add_child(world)
	world.setup(data, STAGE_ID, 1)

	var stage_view := StageView.new()
	add_child(stage_view)
	stage_view.setup(world.stage, float(data.cfg["fall_y"]))
	robot_view = Robot3DView.new()
	add_child(robot_view)
	robot_view.setup(world.robots[0], ROBOT_COLOR)

	var input := ManualInput.new()
	add_child(input)
	input.setup(world, 0)

	_add_lights()
	camera = Camera3D.new()
	camera.fov = 60.0
	add_child(camera)
	camera.global_position = OVERVIEW_POS
	camera.look_at(Vector3.ZERO)

	var layer := CanvasLayer.new()
	add_child(layer)
	hud = Label.new()
	hud.position = Vector2(12, 8)
	hud.add_theme_font_size_override("font_size", 16)
	hud.add_theme_color_override("font_outline_color", Color.BLACK)
	hud.add_theme_constant_override("outline_size", 4)
	layer.add_child(hud)


func _process(delta: float) -> void:
	if world == null:
		return
	var c_down: bool = Input.is_physical_key_pressed(KEY_C)
	if c_down and not _c_was_down:
		_chase = not _chase
	_c_was_down = c_down
	_update_camera(delta)

	var r = world.robots[0]
	if world.has_fallen(0):
		_fallen_for += delta
		if _fallen_for >= FALL_RESET_SEC:
			world.reset_robot(0)
			_fallen_for = 0.0
	else:
		_fallen_for = 0.0
	var v: Vector3 = r.linear_velocity
	hud.text = "3D試走場（%s）\nW/S 前後　A/D 曲がる　R 戻す　C カメラ（%s）\n\n速さ %.1f m/s　高さ %.2f m　接地 %d/4　傾き %.0f°%s" % [
		world.stage.get("name", STAGE_ID), "追いかける" if _chase else "見下ろす",
		Vector2(v.x, v.z).length(), r.global_position.y, roundi(r.ground_ratio * 4.0),
		rad_to_deg(acos(clampf(1.0 - r.tilt(), -1.0, 1.0))),
		"\n\n落ちた！" if world.has_fallen(0) else ""]


func _update_camera(delta: float) -> void:
	var target: Vector3 = robot_view.global_position
	if not _chase:
		camera.global_position = camera.global_position.lerp(OVERVIEW_POS, minf(1.0, CHASE_FOLLOW * delta))
		camera.look_at(target.lerp(Vector3.ZERO, 0.5))
		return
	var fwd: Vector3 = robot_view.global_transform.basis.x
	fwd = Vector3(fwd.x, 0, fwd.z)
	fwd = fwd.normalized() if fwd.length_squared() > 1e-4 else Vector3.RIGHT
	var want: Vector3 = target - fwd * CHASE_BACK + Vector3.UP * CHASE_UP
	# 外周の壁の内側に収める（壁の外から映すと、手前に壁が映り込む）
	var lim: float = float(world.stage["half_size"]) - CAMERA_WALL_MARGIN
	want.x = clampf(want.x, -lim, lim)
	want.z = clampf(want.z, -lim, lim)
	camera.global_position = camera.global_position.lerp(want, minf(1.0, CHASE_FOLLOW * delta))
	camera.look_at(target + Vector3(0, 0.8, 0))


func _add_lights() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.1, 0.11, 0.13)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.58, 0.65)
	env.ambient_light_energy = 0.6
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 35, 0)
	sun.light_energy = 1.1
	sun.shadow_enabled = true
	add_child(sun)
