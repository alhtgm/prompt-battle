# 3D物理の実験の試走場（開発用。製品には出さない）。段丘ステージで、1体を手で運転し、もう1体はCPU（今の仮の頭脳）が動かす。
# WASD：画面の向きへ進む（W 奥・A 左・W+A 左奥）、Q/E：カメラを回す、Tab：運転する機体を替える、P：2体ともCPUにして見る、
# R：運転中の機体を出る位置に戻す、Enter：やり直す、C：カメラ。
extends Node3D

const Data3D := preload("res://battle3d/data3d.gd")
const BattleWorld := preload("res://battle3d/battle_world.gd")
const ManualInput := preload("res://battle3d/manual_input.gd")
const StageView := preload("res://view/arena3d/stage_view.gd")
const Robot3DView := preload("res://view/arena3d/robot3d_view.gd")
const RobotRules := preload("res://battle3d/robot_rules.gd")
const MockBrain := preload("res://agent/mock_brain.gd")
const Rng := preload("res://core/rng.gd")

const STAGE_ID: String = "terrace"
const ROBOT_COLORS: Array[Color] = [Color(0.85, 0.35, 0.15), Color(0.2, 0.45, 0.85)]
const ROBOT_NAMES: Array[String] = ["赤", "青"]
const REASON_TEXT: Dictionary = {"fall": "落下", "destroyed": "破壊", "time": "時間切れ"}
## CPUのプロンプト（今の仮の頭脳はキーワードで作風を決める）
const CPU_PROMPTS: Array[String] = ["相手が穴の近くに来たら穴に押し込め。それ以外は突撃しろ", "ガンガン攻めろ。相手が穴の近くなら押し込め"]
const INTENT_TEXT: Dictionary = {
	"charge": "突撃", "flank": "回り込み", "keep_distance": "距離をとる", "retreat": "下がる", "push_to_pit": "穴へ押し込む",
	"go_repair": "回復へ", "circle": "周回", "hold": "待つ", "take_high": "高台を取る",
}
## 体当たりの画面の揺れ（強さ 1 のときの幅 m）と、収まる速さ（1秒あたり）
const SHAKE_MAX: float = 0.35
const SHAKE_DECAY: float = 4.0
## 画面に出す出来事の行数
const LOG_LINES: int = 5
## 追いかけるカメラ：機体の後ろ・上への距離と、追いつく速さ（1秒あたり）。カメラの向きは機体に合わせて回さず、Q/E で回す
## （WASD を画面の向きにしたため。機体の向きに合わせて回すと、A を押し続けたとき画面ごと回り続ける）
const CHASE_BACK: float = 10.5
const CHASE_UP: float = 7.0
const CHASE_FOLLOW: float = 5.0
## 見下ろすカメラ：ステージの中心から後ろ・上への距離
const OVERVIEW_BACK: float = 27.0
const OVERVIEW_UP: float = 31.0
## Q/E でカメラを回す速さ（度/秒）
const CAMERA_TURN_DEG: float = 100.0
## 追いかけるカメラを、外周の壁からこれだけ外まで出してよい（高い所から見下ろすので、少しなら壁越しでも機体が見える）
const CAMERA_WALL_MARGIN: float = -3.0
var world: BattleWorld
var robot_views: Array[Robot3DView] = []
## 運転している機体の見た目（カメラが追う）
var robot_view: Robot3DView
var camera: Camera3D
var hud: Label
var input: ManualInput
var _chase: bool = true
var _keys_down: Dictionary = {}
var _shake: float = 0.0
var _log_read: int = 0
var _lines: Array[String] = []
## 2体ともCPUにして見ているか。カメラが追う機体の番号
var _watch: bool = false
var _followed: int = 0
var _seed: int = 0
## カメラが向いている水平の向き（+x から +z へ回る角度、ラジアン）
var _cam_yaw: float = 0.0


func _ready() -> void:
	var data := Data3D.new()
	if not data.load_dir():
		push_error("3Dのデータが読めない：%s" % ", ".join(data.errors))
		return
	world = BattleWorld.new()
	add_child(world)
	world.setup(data, STAGE_ID, 2)

	var stage_view := StageView.new()
	add_child(stage_view)
	stage_view.setup(world.stage, float(data.cfg["fall_y"]))
	for i: int in world.robots.size():
		var v := Robot3DView.new()
		add_child(v)
		v.setup(world.robots[i], ROBOT_COLORS[i])
		robot_views.append(v)
	robot_view = robot_views[0]

	input = ManualInput.new()
	add_child(input)
	input.setup(world, 0)
	_seed = Time.get_ticks_usec()
	_apply_pilots()

	_add_lights()
	camera = Camera3D.new()
	camera.fov = 60.0
	add_child(camera)
	_face_camera_to(_followed)
	camera.global_position = _overview_pos()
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
	if _pressed(KEY_C):
		_chase = not _chase
	if _pressed(KEY_TAB):
		_followed = 1 - _followed
		_apply_pilots()
	if _pressed(KEY_P):
		_watch = not _watch
		_apply_pilots()
	if _pressed(KEY_ENTER):
		world.restart()
		_log_read = 0
		_lines.clear()
		_face_camera_to(_followed)
	var turn: float = (1.0 if Input.is_physical_key_pressed(KEY_E) else 0.0) - (1.0 if Input.is_physical_key_pressed(KEY_Q) else 0.0)
	_cam_yaw = wrapf(_cam_yaw + turn * deg_to_rad(CAMERA_TURN_DEG) * delta, -PI, PI)
	input.view_forward = _cam_forward()
	_read_log()
	_shake = maxf(0.0, _shake - SHAKE_DECAY * delta)
	_update_camera(delta)
	_update_hud()


## 手で運転する機体（2体ともCPUなら、なし）を決め、それ以外をCPUに任せる。カメラは _followed を追う
func _apply_pilots() -> void:
	input.robot_index = -1 if _watch else _followed
	for i: int in world.robots.size():
		var manual: bool = i == input.robot_index
		if manual and world.brains[i] != null:
			world.set_brain(i, null)
		elif not manual and world.brains[i] == null:
			_seed += 1
			world.set_brain(i, MockBrain.new(Rng.new(_seed)), CPU_PROMPTS[i])
	robot_view = robot_views[_followed]


## キーが押された瞬間だけ true
func _pressed(key: Key) -> bool:
	var down: bool = Input.is_physical_key_pressed(key)
	var was: bool = _keys_down.get(key, false)
	_keys_down[key] = down
	return down and not was


## 試合の記録の増えた分を、画面の行と揺れにする
func _read_log() -> void:
	while _log_read < world.log.size():
		var e: Dictionary = world.log[_log_read]
		_log_read += 1
		match e["type"]:
			"ram":
				var dmg: Array = e["damage"]
				_lines.append("%5.1fs 体当たり！ 速さ %.1f　赤 -%.1f / 青 -%.1f" % [e["t"], e["speed"], dmg[0], dmg[1]])
				_shake = maxf(_shake, float(e["power"]))
			"self_right":
				_lines.append("%5.1fs %s が起き上がった" % [e["t"], ROBOT_NAMES[e["robot"]]])
			"unstick":
				_lines.append("%5.1fs 詰まったので押し離した" % e["t"])
			"rescue":
				_lines.append("%5.1fs %s が乗り上げたので戻した" % [e["t"], ROBOT_NAMES[e["robot"]]])
			"over":
				var w: int = e["winner"]
				_lines.append("%5.1fs 決着：%s（%s）" % [e["t"], "引き分け" if w < 0 else ROBOT_NAMES[w] + "の勝ち",
					REASON_TEXT.get(e["reason"], e["reason"])])
	while _lines.size() > LOG_LINES:
		_lines.pop_front()


func _update_hud() -> void:
	var lines: Array[String] = []
	lines.append("3D試走場（%s）　残り %.0f 秒" % [world.stage.get("name", STAGE_ID), world.time_left()])
	lines.append("WASD 画面の向きへ進む　Q/E カメラを回す　Tab 運転する機体を替える　P 2体ともCPU（%s）　R 戻す　Enter やり直す　C カメラ（%s）" % [
		"オン" if _watch else "オフ", "追いかける" if _chase else "見下ろす"])
	lines.append("")
	for i: int in world.robots.size():
		var rr: RobotRules = world.rules[i]
		var who: String = "手動" if world.brains[i] == null else "CPU %s「%s」" % [INTENT_TEXT.get(rr.intent, rr.intent), rr.say]
		lines.append("%s%s HP %.0f / %.0f　%s" % ["▶" if i == _followed else "　", ROBOT_NAMES[i], rr.hp, rr.max_hp, who])
	var r = world.robots[_followed]
	var v: Vector3 = r.linear_velocity
	lines.append("")
	lines.append("速さ %.1f m/s　高さ %.2f m　接地 %d/4　傾き %.0f°" % [Vector2(v.x, v.z).length(), r.global_position.y,
		roundi(r.ground_ratio * 4.0), rad_to_deg(acos(clampf(1.0 - r.tilt(), -1.0, 1.0)))])
	lines.append("")
	lines.append_array(_lines)
	if world.over:
		lines.append("")
		lines.append("Enter で次の試合")
	hud.text = "\n".join(lines)


func _update_camera(delta: float) -> void:
	var target: Vector3 = robot_view.global_position
	if not _chase:
		camera.global_position = camera.global_position.lerp(_overview_pos(), minf(1.0, CHASE_FOLLOW * delta))
		camera.look_at(target.lerp(Vector3.ZERO, 0.5))
		return
	var fwd: Vector3 = _cam_forward()
	var want: Vector3 = target - fwd * CHASE_BACK + Vector3.UP * CHASE_UP
	# 外周の壁から出すぎないように収める（遠くの壁の外から映すと、手前に壁が映り込む）
	var lim: float = float(world.stage["half_size"]) - CAMERA_WALL_MARGIN
	want.x = clampf(want.x, -lim, lim)
	want.z = clampf(want.z, -lim, lim)
	camera.global_position = camera.global_position.lerp(want, minf(1.0, CHASE_FOLLOW * delta))
	camera.look_at(target + Vector3(0, 0.8, 0))
	if _shake > 0.0:
		var t: float = float(Time.get_ticks_msec()) * 0.001
		camera.global_position += Vector3(sin(t * 61.0), sin(t * 47.0 + 1.0), sin(t * 53.0 + 2.0)) * _shake * SHAKE_MAX


## カメラの水平の向き（画面の奥）
func _cam_forward() -> Vector3:
	return Vector3(cos(_cam_yaw), 0, sin(_cam_yaw))


func _overview_pos() -> Vector3:
	return -_cam_forward() * OVERVIEW_BACK + Vector3.UP * OVERVIEW_UP


## カメラを、その機体の向いている向きの後ろへ回す（試合の始めに、W が機体の前になるように）
func _face_camera_to(i: int) -> void:
	var f: Vector3 = world.robots[i].global_transform.basis.x
	if Vector2(f.x, f.z).length_squared() > 1e-4:
		_cam_yaw = atan2(f.z, f.x)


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
