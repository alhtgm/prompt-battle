# 3D物理の実験の試走場（開発用。製品には出さない）。段丘ステージで、1体を手で運転し、もう1体はCPU（今の仮の頭脳）が動かす。
# WASD：画面の向きへ進む（W 奥・A 左・W+A 左奥）、Q/E：カメラを回す、V：カメラの操作を替える（Q/E・マウス・前の設定）、
# 行きたい向きが機体の後ろ寄りなら振り向かずにバックする。Space 長押し：ジェットパック（上限の高さまで上る）、
# Shift：ブースト（ブースターを付けているとき）、F：チェーンフック（当たった相手を自分の前へ引き寄せる。待ち時間 8 秒）、
# Tab：運転する機体を替える、P：2体ともCPUにして見る、L：見ている機体の武器を替える（赤のはじめはハンマー）、K：ブースターを付け外し、G：ステージを替える、
# R：運転中の機体を出る位置に戻す、Enter：やり直す、C：カメラ。武器は前の扇に相手が入ると自動で使う。
# 右上の歯車ボタンか Esc で設定画面（キーの割り当て・感度・カメラ・機体のフレームとパーツ）を開く。上のキーは初めの割り当てで、
# 設定は user:// に保存して次に開いたときも使う（画面なしで動かすテストでは読み書きしない）。
extends Node3D

const Data3D := preload("res://battle3d/data3d.gd")
const BattleWorld := preload("res://battle3d/battle_world.gd")
const ManualInput := preload("res://battle3d/manual_input.gd")
const StageView := preload("res://view/arena3d/stage_view.gd")
const Robot3DView := preload("res://view/arena3d/robot3d_view.gd")
const RobotRules := preload("res://battle3d/robot_rules.gd")
const Weapon3DFxView := preload("res://view/arena3d/weapon3d_fx_view.gd")
const MockBrain := preload("res://agent/mock_brain.gd")
const Rng := preload("res://core/rng.gd")
const Settings := preload("res://view/arena3d/sandbox_settings.gd")
const SettingsPanel := preload("res://view/arena3d/sandbox_settings_panel.gd")

## G で順に替えるステージ（stages3d.json のID）。替えるときはシーンを読み直すので、番号は static で残す
const STAGE_IDS: Array[String] = ["terrace", "bowl"]
static var _stage_index: int = 0
const ROBOT_COLORS: Array[Color] = [Color(0.85, 0.35, 0.15), Color(0.2, 0.45, 0.85)]
const ROBOT_NAMES: Array[String] = ["赤", "青"]
const REASON_TEXT: Dictionary = {"fall": "落下", "destroyed": "破壊", "time": "時間切れ"}
## CPUのプロンプト（今の仮の頭脳はキーワードで作風を決める）
const CPU_PROMPTS: Array[String] = ["相手が穴の近くに来たら穴に押し込め。それ以外は突撃しろ", "ガンガン攻めろ。相手が穴の近くなら押し込め"]
## L で順に替える武器の組み合わせ（parts.json の武器のID）と、その呼び名
## （多脚フレームの武器の枠は2つなので、2つまでの組み合わせ。「武器なし」は最後に置く）
const LOADOUTS: Array = [["weapon_lifter"], ["weapon_rocket"], ["weapon_lifter", "weapon_rocket"], ["weapon_hammer"],
	["weapon_hammer", "weapon_rocket"], ["weapon_lifter", "weapon_hammer"], []]
const LOADOUT_TEXT: Array[String] = ["リフター", "ロケット", "リフター＋ロケット", "ハンマー", "ハンマー＋ロケット",
	"リフター＋ハンマー", "武器なし"]
## はじめにブースターを付けておくか（赤、青）
const FIRST_BOOSTER: Array[bool] = [true, true]
## はじめの武器（赤、青）。LOADOUTS の番号
const FIRST_LOADOUTS: Array[int] = [3, 1]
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
## 追いかけるカメラを、外周の壁からこれだけ外まで出してよい（高い所から見下ろすので、少しなら壁越しでも機体が見える）
const CAMERA_WALL_MARGIN: float = -3.0

# ---- カメラの操作のモード（V で順に替える。ステージを替えても残す） ----
## 今の設定：WASD は画面の向き、Q/E でカメラを回す
const CAM_KEYS: int = 0
## マウス：WASD は画面の向き、マウスでカメラを回す（左右で向き、上下で見下ろす角度、ホイールで寄る・引く）
const CAM_MOUSE: int = 1
## 前の設定：W/S で前後、A/D で曲がる。カメラは機体の真後ろを追う
const CAM_CLASSIC: int = 2
const CAM_MODE_TEXT: Array[String] = ["キーで回す", "マウスで回す", "機体の後ろを追う"]
static var _cam_mode: int = CAM_KEYS
## マウス：見下ろす角度の範囲（度）、寄る・引く距離の範囲と、ホイール1段の倍率（回る速さは設定の mouse_deg_per_pixel）
const PITCH_MIN_DEG: float = 8.0
const PITCH_MAX_DEG: float = 80.0
const ZOOM_MIN: float = 5.0
const ZOOM_MAX: float = 30.0
const ZOOM_STEP: float = 1.1
## 前の設定：追いかけるカメラの後ろ・上への距離、壁から内側へ収める余白、見下ろすカメラの位置（Nagi114514 さんの変更の前の値）
const CLASSIC_BACK: float = 7.5
const CLASSIC_UP: float = 4.0
const CLASSIC_WALL_MARGIN: float = 0.6
const CLASSIC_OVERVIEW_POS := Vector3(0, 26, 24)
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
## 機体ごとの今の武器（LOADOUTS の番号）
var _loadout: Array[int] = []
## 機体ごとのブースターの有無
var _booster: Array[bool] = []
## カメラが向いている水平の向き（+x から +z へ回る角度、ラジアン）
var _cam_yaw: float = 0.0
## マウスのモードの、見下ろす角度（度）と、機体からの距離
var _cam_pitch_deg: float = rad_to_deg(atan2(CHASE_UP, CHASE_BACK))
var _cam_dist: float = Vector2(CHASE_BACK, CHASE_UP).length()
## 設定（キー・感度・カメラ・パーツ）と、その画面、右上の歯車ボタン
var settings: Settings
var settings_panel: SettingsPanel
var gear_button: Button


func _ready() -> void:
	var data := Data3D.new()
	if not data.load_dir():
		push_error("3Dのデータが読めない：%s" % ", ".join(data.errors))
		return
	world = BattleWorld.new()
	add_child(world)
	world.setup(data, STAGE_IDS[_stage_index % STAGE_IDS.size()], 2)
	settings = Settings.new(FIRST_LOADOUTS, FIRST_BOOSTER, data.reference_frame())
	settings.cam_mode = _cam_mode  # 保存した設定がなければ、今のモードのまま（ステージを替えても残す）
	if _persist():
		settings.load_file(Settings.PATH, LOADOUTS.size(), CAM_MODE_TEXT.size())
	_cam_mode = settings.cam_mode
	_chase = settings.chase

	var stage_view := StageView.new()
	add_child(stage_view)
	stage_view.setup(world.stage, float(data.cfg["fall_y"]))
	for i: int in world.robots.size():
		if not world.set_frame(i, settings.frame[i]):
			settings.frame[i] = world.frames[i]  # 3Dで使えないフレームなら基準のまま
		robot_views.append(_make_robot_view(i))
		_loadout.append(settings.loadout[i])
		_booster.append(settings.booster[i])
		world.set_jetpack(i, settings.jetpack[i])
		world.set_hook(i, settings.hook[i])
		_apply_loadout(i)
	robot_view = robot_views[0]
	var fx := Weapon3DFxView.new()
	add_child(fx)
	fx.setup(world)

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
	_apply_cam_mode()

	var layer := CanvasLayer.new()
	add_child(layer)
	hud = Label.new()
	hud.position = Vector2(12, 8)
	hud.add_theme_font_size_override("font_size", 16)
	hud.add_theme_color_override("font_outline_color", Color.BLACK)
	hud.add_theme_constant_override("outline_size", 4)
	layer.add_child(hud)
	_add_settings_ui(layer)
	_apply_settings()


# ---- 設定 ----

## 設定をファイルに読み書きするか（画面なしで動かすテストでは、手元の保存に左右されないよう読み書きしない）
static func _persist() -> bool:
	return DisplayServer.get_name() != "headless"


## 右上の歯車ボタンと設定画面。試合を止めている間も動くようにする
func _add_settings_ui(layer: CanvasLayer) -> void:
	gear_button = Button.new()
	gear_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	gear_button.offset_left = -60
	gear_button.offset_top = 10
	gear_button.offset_right = -12
	gear_button.offset_bottom = 58
	gear_button.tooltip_text = "設定　Esc"
	gear_button.focus_mode = Control.FOCUS_NONE  # Space や Enter でボタンが押されないように
	gear_button.process_mode = Node.PROCESS_MODE_ALWAYS
	var icon := SettingsPanel.GearIcon.new()
	icon.set_anchors_preset(Control.PRESET_FULL_RECT)
	icon.offset_left = 8
	icon.offset_top = 8
	icon.offset_right = -8
	icon.offset_bottom = -8
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gear_button.add_child(icon)
	gear_button.pressed.connect(func() -> void:
		if settings_panel.is_open():
			settings_panel.close()
		else:
			open_settings())
	settings_panel = SettingsPanel.new()
	settings_panel.process_mode = Node.PROCESS_MODE_ALWAYS
	layer.add_child(settings_panel)
	var frame_ids: Array[String] = world.data.frame_ids()
	var frame_names: Array[String] = []
	for id: String in frame_ids:
		frame_names.append(_frame_name(id))
	settings_panel.setup(settings, CAM_MODE_TEXT, LOADOUT_TEXT, ROBOT_NAMES, ROBOT_COLORS, frame_ids, frame_names)
	settings_panel.changed.connect(_on_settings_changed)
	settings_panel.closed.connect(_on_settings_closed)
	layer.add_child(gear_button)  # 設定画面より手前に置く（開いている間も押して閉じられる）


func open_settings() -> void:
	if settings_panel.is_open():
		return
	_store_settings()
	settings_panel.open()
	get_tree().paused = true  # 試合（物理と手動運転）を止める
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _on_settings_closed() -> void:
	get_tree().paused = false
	if _cam_mode == CAM_MOUSE:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	# 設定画面で押したままのキーを、戻った瞬間に「押した」と数えない
	input.release_held()
	for action: String in settings.keys:
		var k: Key = settings.keys[action] as Key
		_keys_down[k] = Input.is_physical_key_pressed(k)
	_save_settings()


## 設定画面で値が変わった：カメラ・パーツ・キー・感度に反映して保存する
func _on_settings_changed() -> void:
	if settings.cam_mode != _cam_mode:
		_cam_mode = settings.cam_mode
		_apply_cam_mode()
	_chase = settings.chase
	for i: int in world.robots.size():
		if world.frames[i] != settings.frame[i]:
			_swap_frame(i)
		world.set_jetpack(i, settings.jetpack[i])
		if world.hooks.is_equipped(i) != settings.hook[i]:
			world.set_hook(i, settings.hook[i])
			_apply_hook_view(i)
		if _loadout[i] != settings.loadout[i] or _booster[i] != settings.booster[i]:
			_loadout[i] = settings.loadout[i]
			_booster[i] = settings.booster[i]
			_apply_loadout(i)
	_apply_settings()
	_save_settings()


## キーとハンドルの効きを手動運転へ、視野角をカメラへ渡す
func _apply_settings() -> void:
	input.keys = settings.manual_keys()
	input.steer_gain = float(settings.values["steer_gain"])
	camera.fov = float(settings.values["fov"])


## 今の装備・カメラを設定へ写す（キーで替えた分も設定画面に出るように）
func _store_settings() -> void:
	settings.loadout = _loadout.duplicate()
	settings.booster = _booster.duplicate()
	settings.cam_mode = _cam_mode
	settings.chase = _chase


func _save_settings() -> void:
	_store_settings()
	if _persist():
		settings.save_file(Settings.PATH)


## 操作の名前（Settings.ACTION_ORDER）に今割り当てているキー
func _k(action: String) -> Key:
	return settings.keys[action] as Key


func _kt(action: String) -> String:
	return Settings.key_text(_k(action))


func _process(delta: float) -> void:
	if world == null:
		return
	if _pressed(_k("camera")):
		_chase = not _chase
		_save_settings()
	if _pressed(_k("switch")):
		_followed = 1 - _followed
		_apply_pilots()
	if _pressed(_k("watch")):
		_watch = not _watch
		_apply_pilots()
	if _pressed(_k("stage")):
		_stage_index = (_stage_index + 1) % STAGE_IDS.size()
		get_tree().reload_current_scene()
		return
	if _pressed(_k("booster")):
		_booster[_followed] = not _booster[_followed]
		_apply_loadout(_followed)
		_save_settings()
	if _pressed(_k("weapon")):
		_loadout[_followed] = (_loadout[_followed] + 1) % LOADOUTS.size()
		_apply_loadout(_followed)
		_save_settings()
	if _pressed(_k("restart")):
		world.restart()
		_log_read = 0
		_lines.clear()
		_face_camera_to(_followed)
	if _pressed(_k("cam_mode")):
		_cam_mode = (_cam_mode + 1) % CAM_MODE_TEXT.size()
		_apply_cam_mode()
		_save_settings()
	if _cam_mode == CAM_KEYS:
		var turn: float = (1.0 if Input.is_physical_key_pressed(_k("cam_right")) else 0.0) \
			- (1.0 if Input.is_physical_key_pressed(_k("cam_left")) else 0.0)
		_cam_yaw = wrapf(_cam_yaw + turn * deg_to_rad(float(settings.values["cam_turn_deg"])) * delta, -PI, PI)
	input.view_forward = _cam_forward()
	_read_log()
	for i: int in robot_views.size():
		robot_views[i].boosting = world.skills.boosting(i)
		robot_views[i].jetting = world.robots[i].is_jetting()
	_shake = maxf(0.0, _shake - SHAKE_DECAY * delta)
	_update_camera(delta)
	_update_hud()


## Esc で設定画面を開く（カーソルも出る）。マウスのモード：マウスでカメラを回し、ホイールで寄る・引く。クリックでカーソルを閉じ込める
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo \
			and (event as InputEventKey).physical_keycode == Settings.RESERVED_KEY:
		open_settings()
		return
	if _cam_mode != CAM_MOUSE:
		return
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_cam_dist = maxf(ZOOM_MIN, _cam_dist / ZOOM_STEP)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_cam_dist = minf(ZOOM_MAX, _cam_dist * ZOOM_STEP)
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var rel: Vector2 = (event as InputEventMouseMotion).relative
		var sens: float = float(settings.values["mouse_deg_per_pixel"])
		_cam_yaw = wrapf(_cam_yaw + deg_to_rad(rel.x * sens), -PI, PI)  # 右へ動かすと右を向く
		var dy: float = -rel.y if settings.invert_y else rel.y
		_cam_pitch_deg = clampf(_cam_pitch_deg + dy * sens, PITCH_MIN_DEG, PITCH_MAX_DEG)


## カメラの操作のモードに合わせて、カーソルと手動運転の操作を切り替える
func _apply_cam_mode() -> void:
	var panel_open: bool = settings_panel != null and settings_panel.is_open()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if _cam_mode == CAM_MOUSE and not panel_open else Input.MOUSE_MODE_VISIBLE
	input.tank_controls = _cam_mode == CAM_CLASSIC
	if _cam_mode != CAM_CLASSIC:
		_face_camera_to(_followed)  # 画面の向きで進むモードに入ったら、W が機体の前になるように


func _exit_tree() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE  # シーンを替えるときに、カーソルを閉じ込めたままにしない
	if is_inside_tree() and get_tree().paused:
		get_tree().paused = false  # 設定画面を開いたまま消えても、止めたままにしない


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


## 機体 i の見た目を、今のフレームで作る（多脚は蟻型の脚、ほかは parts.json のモデル）
func _make_robot_view(i: int) -> Robot3DView:
	var v := Robot3DView.new()
	add_child(v)
	var fd = world.data.frame_def(world.frames[i])
	var model: String = fd.model if fd != null and not fd.model.is_empty() else Robot3DView.MODEL_PATH
	v.setup(world.robots[i], ROBOT_COLORS[i], model)
	return v


## 設定のフレームに替える。体を作り直して出る位置へ戻し、見た目も作り直して武器とスキルを付け直す
func _swap_frame(i: int) -> void:
	if not world.set_frame(i, settings.frame[i]):
		settings.frame[i] = world.frames[i]
		return
	var old: Robot3DView = robot_views[i]
	robot_views[i] = _make_robot_view(i)
	old.queue_free()
	_apply_loadout(i)
	robot_view = robot_views[_followed]
	_lines.append("%s のフレームを %s にした" % [ROBOT_NAMES[i], _frame_name(world.frames[i])])


func _frame_name(id: String) -> String:
	var fd = world.data.frame_def(id)
	return fd.name if fd != null else id


func _apply_loadout(i: int) -> void:
	world.set_weapons(i, LOADOUTS[_loadout[i]])
	robot_views[i].set_weapons(LOADOUTS[_loadout[i]])
	var sk: Array = ["skill_booster"] if _booster[i] else []
	world.set_skills(i, sk)
	robot_views[i].set_skills(sk)
	_apply_hook_view(i)


## チェーンフックの発射機の見た目を、付けているかに合わせる。先は Hook3D の撃ち出す位置（機体の前 muzzle_forward・上 muzzle_up）
func _apply_hook_view(i: int) -> void:
	var hc: Dictionary = world.hooks.cfg()
	var tip := Vector3(world.robots[i].size.x * 0.5 + float(hc["muzzle_forward"]), float(hc["muzzle_up"]), 0)
	robot_views[i].set_hook(world.hooks.is_equipped(i), tip)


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
			"lift":
				_lines.append("%5.1fs %s がリフターで持ち上げた %.1f" % [e["t"], ROBOT_NAMES[e["robot"]], e["damage"]])
				_shake = maxf(_shake, 0.5)
			"swing":
				robot_views[e["robot"]].swing_hammer(float(e["windup"]))
			"strike":
				if e["hit"]:
					_lines.append("%5.1fs %s がハンマーで叩きつけた %.1f" % [e["t"], ROBOT_NAMES[e["robot"]], e["damage"]])
					_shake = maxf(_shake, 0.7)
				else:
					_lines.append("%5.1fs %s のハンマーが空振り" % [e["t"], ROBOT_NAMES[e["robot"]]])
					_shake = maxf(_shake, 0.15)
			"explode":
				if float(e["damage"]) > 0.0:
					_lines.append("%5.1fs %s のロケット%s %.1f" % [e["t"], ROBOT_NAMES[e["robot"]],
						"が直撃" if e["direct"] else "の爆風", e["damage"]])
				_shake = maxf(_shake, 0.4 if float(e["damage"]) > 0.0 else 0.15)
			"skill":
				_lines.append("%5.1fs %s が%sを使った" % [e["t"], ROBOT_NAMES[e["robot"]], e["name"]])
			"hook":
				if e["hit"]:
					_lines.append("%5.1fs %s のフックが命中 引き寄せた %.1f" % [e["t"], ROBOT_NAMES[e["robot"]], e["damage"]])
					_shake = maxf(_shake, 0.4)
				else:
					_lines.append("%5.1fs %s のフックが外れた" % [e["t"], ROBOT_NAMES[e["robot"]]])
			"rescue":
				_lines.append("%5.1fs %s が乗り上げたので戻した" % [e["t"], ROBOT_NAMES[e["robot"]]])
			"over":
				var w: int = e["winner"]
				_lines.append("%5.1fs 決着 %s %s" % [e["t"], "引き分け" if w < 0 else ROBOT_NAMES[w] + "の勝ち",
					REASON_TEXT.get(e["reason"], e["reason"])])
	while _lines.size() > LOG_LINES:
		_lines.pop_front()


func _update_hud() -> void:
	var lines: Array[String] = []
	lines.append("3D試走場 %s　残り %.0f 秒" % [world.stage.get("name", ""), world.time_left()])
	var move: String = "%s%s%s%s" % [_kt("forward"), _kt("left"), _kt("back"), _kt("right")]
	match _cam_mode:
		CAM_MOUSE:
			lines.append("%s 移動　マウス カメラ回転　ホイール 距離　クリック カーソル固定" % move)
		CAM_CLASSIC:
			lines.append("%s/%s 前後　%s/%s 旋回" % [_kt("forward"), _kt("back"), _kt("left"),
				_kt("right")])
		_:
			lines.append("%s 移動　%s/%s カメラ回転" % [move, _kt("cam_left"), _kt("cam_right")])
	lines.append("%s カメラ操作 %s　%s長押し ジェット　%s ブースト　%s フック　%s 機体切替　%s 観戦 %s　%s 武器　%s ブースター" % [
		_kt("cam_mode"), CAM_MODE_TEXT[_cam_mode], _kt("jet"), _kt("skill"), _kt("hook"), _kt("switch"), _kt("watch"),
		"オン" if _watch else "オフ", _kt("weapon"), _kt("booster")])
	lines.append("%s ステージ　%s 戻る　%s やり直し　%s 視点 %s　%s 設定" % [_kt("stage"), _kt("reset"),
		_kt("restart"), _kt("camera"), "追いかける" if _chase else "見下ろす", Settings.key_text(Settings.RESERVED_KEY)])
	lines.append("")
	for i: int in world.robots.size():
		var rr: RobotRules = world.rules[i]
		var who: String = "手動" if world.brains[i] == null else "CPU %s　%s" % [INTENT_TEXT.get(rr.intent, rr.intent), rr.say]
		var ammo: Variant = world.weapons.ammo_total(i)
		var boost: String = ""
		var sk: Array = world.skills.observation(i)
		if not sk.is_empty():
			boost = "　ブースター %s" % ("使用可" if sk[0]["ready"] else ("噴射中" if world.skills.boosting(i) else "待機"))
		if not world.robots[i].has_jetpack:
			boost += "　ジェット OFF"
		if not world.hooks.is_equipped(i):
			boost += "　フック OFF"
		elif world.hooks.is_ready(i):
			boost += "　フック 使用可"
		elif world.hooks.hooks[i].cd > 0.0:
			boost += "　フック 待機 %.0f秒" % ceilf(world.hooks.hooks[i].cd)
		lines.append("%s%s %s HP %.0f / %.0f　%s%s%s　%s" % ["▶" if i == _followed else "　", ROBOT_NAMES[i],
			_frame_name(world.frames[i]), rr.hp, rr.max_hp,
			LOADOUT_TEXT[_loadout[i]], "" if ammo == null else " 弾 %d" % int(ammo), boost, who])
	var r = world.robots[_followed]
	var v: Vector3 = r.linear_velocity
	lines.append("")
	lines.append("速さ %.1f m/s　高さ %.2f m　上限 %.1f m%s　接地 %d/4　傾き %.0f°" % [
		Vector2(v.x, v.z).length(), r.global_position.y, float(r.jet_cfg.get("max_height", 0.0)),
		"　噴射中" if r.is_jetting() else "", roundi(r.ground_ratio * 4.0), rad_to_deg(acos(clampf(1.0 - r.tilt(), -1.0, 1.0)))])
	lines.append("")
	lines.append_array(_lines)
	if world.over:
		lines.append("")
		lines.append("%s で次の試合" % _kt("restart"))
	hud.text = "\n".join(lines)


func _update_camera(delta: float) -> void:
	var target: Vector3 = robot_view.global_position
	if not _chase:
		var over: Vector3 = CLASSIC_OVERVIEW_POS if _cam_mode == CAM_CLASSIC else _overview_pos()
		camera.global_position = camera.global_position.lerp(over, minf(1.0, CHASE_FOLLOW * delta))
		camera.look_at(target.lerp(Vector3.ZERO, 0.5))
		return
	var fwd: Vector3 = _cam_forward()
	var dist: float = float(settings.values["cam_distance"])  # 設定の「カメラの距離」（マウスのときはホイールで決める）
	var back: float = CHASE_BACK * dist
	var up: float = CHASE_UP * dist
	var margin: float = CAMERA_WALL_MARGIN
	match _cam_mode:
		CAM_MOUSE:
			back = _cam_dist * cos(deg_to_rad(_cam_pitch_deg))
			up = _cam_dist * sin(deg_to_rad(_cam_pitch_deg))
		CAM_CLASSIC:
			# 機体の真後ろを追う（機体が曲がるとカメラも回る）
			var rf: Vector3 = robot_view.global_transform.basis.x
			rf = Vector3(rf.x, 0, rf.z)
			fwd = rf.normalized() if rf.length_squared() > 1e-4 else fwd
			_cam_yaw = atan2(fwd.z, fwd.x)
			back = CLASSIC_BACK * dist
			up = CLASSIC_UP * dist
			margin = CLASSIC_WALL_MARGIN
	var want: Vector3 = target - fwd * back + Vector3.UP * up
	# 外周の壁から出すぎないように収める（遠くの壁の外から映すと、手前に壁が映り込む）
	var lim: float = float(world.stage["half_size"]) - margin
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
