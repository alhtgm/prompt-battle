# 3D物理の実験の試走場（開発用。製品には出さない）。段丘ステージで、1体を手で運転し、もう1体はCPU（今の仮の頭脳）が動かす。
# WASD：画面の向きへ進む（W 奥・A 左・W+A 左奥）、Q/E：カメラを回す、V：カメラの操作を替える（Q/E・マウス・前の設定・主観）、
# Space：ブースト（ブースターを付けているとき）、
# Tab：運転する機体を替える、P：2体ともCPUにして見る、L：見ている機体の武器を替える、K：ブースターを付け外し、G：ステージを替える、
# R：運転中の機体を出る位置に戻す、Enter：やり直す、C：カメラ。武器は前の扇に相手が入ると自動で使う。
# Shift+1：EXモード（見ている機体の見た目を人型メカ MECH_Vanguard に替える。物理の体と性能は同じ）。
# F：EXモードで運転中なら、背中の羽根（ビット）を飛ばして相手をビームで攻撃する（見た目だけ。CPUの EX 機体は射程に入ると自動）。
# J／左クリック：EXモードで運転中なら、剣で弱攻撃（回転斬り → 回転連撃 → 水平斬りの3段）。U／右クリック：強攻撃（竜巻、走りながらなら突き払い。
# 弱攻撃の途中でも回転を打ち切って出る）。見た目だけで、水平斬りと竜巻の後のスキの間は動けない。
# CPUの EX 機体は相手が近いと自動で振る）。
extends Node3D

const Data3D := preload("res://battle3d/data3d.gd")
const BattleWorld := preload("res://battle3d/battle_world.gd")
const ManualInput := preload("res://battle3d/manual_input.gd")
const StageView := preload("res://view/arena3d/stage_view.gd")
const Robot3DView := preload("res://view/arena3d/robot3d_view.gd")
const Mech3DView := preload("res://view/arena3d/mech3d_view.gd")
const WingBits := preload("res://view/arena3d/wing_bits.gd")
const MechCombo := preload("res://view/arena3d/mech_combo.gd")
const RobotRules := preload("res://battle3d/robot_rules.gd")
const Weapon3DFxView := preload("res://view/arena3d/weapon3d_fx_view.gd")
const MockBrain := preload("res://agent/mock_brain.gd")
const Rng := preload("res://core/rng.gd")

## G で順に替えるステージ（stages3d.json のID）。替えるときはシーンを読み直すので、番号は static で残す
const STAGE_IDS: Array[String] = ["terrace", "bowl", "boost"]
static var _stage_index: int = 0
const ROBOT_COLORS: Array[Color] = [Color(0.85, 0.35, 0.15), Color(0.2, 0.45, 0.85)]
const ROBOT_NAMES: Array[String] = ["赤", "青"]
const REASON_TEXT: Dictionary = {"fall": "落下", "destroyed": "破壊", "time": "時間切れ"}
## CPUのプロンプト（今の仮の頭脳はキーワードで作風を決める）
const CPU_PROMPTS: Array[String] = ["相手が穴の近くに来たら穴に押し込め。それ以外は突撃しろ", "ガンガン攻めろ。相手が穴の近くなら押し込め"]
## L で順に替える武器の組み合わせ（parts.json の武器のID）と、その呼び名
const LOADOUTS: Array = [["weapon_lifter"], ["weapon_rocket"], ["weapon_lifter", "weapon_rocket"], []]
const LOADOUT_TEXT: Array[String] = ["リフター", "ロケット", "リフター＋ロケット", "武器なし"]
## はじめにブースターを付けておくか（赤、青）
const FIRST_BOOSTER: Array[bool] = [true, true]
## はじめの武器（赤、青）。LOADOUTS の番号
const FIRST_LOADOUTS: Array[int] = [0, 1]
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

# ---- カメラの操作のモード（V で順に替える。ステージを替えても残す） ----
## 今の設定：WASD は画面の向き、Q/E でカメラを回す
const CAM_KEYS: int = 0
## マウス：WASD は画面の向き、マウスでカメラを回す（左右で向き、上下で見下ろす角度、ホイールで寄る・引く）
const CAM_MOUSE: int = 1
## 前の設定：W/S で前後、A/D で曲がる。カメラは機体の真後ろを追う
const CAM_CLASSIC: int = 2
## 主観：機体の目線で見る。W/S で前後、A/D で曲がる。自分の機体の体は映さない（EXモードの剣と、剣の軌跡・飛ばす羽根など体から離れて動く効果は映す）
const CAM_FIRST: int = 3
const CAM_MODE_TEXT: Array[String] = ["今の設定（Q/E で回す）", "マウス", "前の設定（機体の後ろを追う）", "主観（機体の目線）"]
static var _cam_mode: int = CAM_KEYS
## マウス：1ピクセル動かしたときに回る角度、見下ろす角度の範囲（度）、寄る・引く距離の範囲と、ホイール1段の倍率
const MOUSE_DEG_PER_PIXEL: float = 0.15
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
## 主観：目の位置（機体の中心から上・前・右へ）。EXモードの人型は、背が高いのと、両手で胸の前に構えた剣が画面に入るように、
## 頭の後ろ・左に置く（剣が画面の真ん中の相手を隠さないように）
const FPV_EYE_UP: float = 0.9
const FPV_EYE_FWD: float = 0.5
const FPV_EX_EYE_UP: float = 2.0
const FPV_EX_EYE_FWD: float = -1.3
const FPV_EX_EYE_SIDE: float = -0.45
## 主観の視野角（度）。ほかのカメラは CAMERA_FOV。切り替えたときに寄せる速さ（1秒あたり）
const CAMERA_FOV: float = 60.0
const FPV_FOV: float = 75.0
const FOV_FOLLOW: float = 8.0
## 主観：機体の向きに追いつく速さ（1秒あたり）。機体の傾き（坂の上り下り・横の傾き）を写す割合と、追いつく速さ
## （体当たりで機体が暴れても画面ごと回って酔わないように、傾きは弱めて滑らかにつなぐ）
const FPV_TURN_FOLLOW: float = 12.0
const FPV_TILT_RATIO: float = 0.4
const FPV_TILT_FOLLOW: float = 6.0
## 主観：機体がひっくり返ったら（機体の上の向きと真上の内積がこれ未満）か、試合が決着したら（落下を含む）、後ろ・上へ引いて機体を映す。引く距離と、引く・戻る速さ
const FPV_OUT_UP_DOT: float = 0.5
const FPV_OUT_BACK: float = 5.0
const FPV_OUT_UP: float = 3.0
const FPV_OUT_FOLLOW: float = 4.0
## 主観：引いている割合がこれ以上なら、自分の機体の体を映す（引いた所から見て、転んだ・落ちた様子が分かるように。
## 引き始めはまだ体の中にカメラがあるので、少し離れてから映す）
const FPV_SHOW_BODY_OUT: float = 0.3
## 主観の画面の揺れの倍率（目線は近いので弱める）
const FPV_SHAKE_RATIO: float = 0.3
## 主観で自分の機体の体を描かないための描画レイヤー（20番。カメラはこのレイヤーを映さない）
const FPV_HIDDEN_LAYER: int = 1 << 19
const DEFAULT_LAYER: int = 1
## EXモード（Shift+1）：機体ごとに、見た目を人型メカにしているか。ステージを替えても残す
static var _ex: Array[bool] = [false, false]
## 光のにじみ（グロー）：にじみ始める明るさと、にじみの強さ
const GLOW_THRESHOLD: float = 0.95
const GLOW_INTENSITY: float = 0.7
## CPU の EX 機体が背中の羽根を自動で飛ばす、相手までの距離（m）。羽根のビームが当たったときの画面の揺れ
const BIT_AUTO_RANGE: float = 16.0
const BIT_HIT_SHAKE: float = 0.12
## 剣が届いたときの画面の揺れ（段ごと）と、CPU の EX 機体が剣を振り始める相手までの距離（m）
const SWORD_HIT_SHAKE: Array[float] = [0.12, 0.12, 0.35, 0.3, 0.3]
const SWORD_AUTO_RANGE: float = 4.2
## EXモードの暴走：画面の揺れ（咆哮・剣が割れる・双剣が当たる・オーバーヒート）と、自動で双剣を振り始める距離（m）
const BERSERK_SHAKE: Dictionary = {"roar": 0.25, "split": 0.45, "overheat": 0.2}
const TWIN_HIT_SHAKE: Array[float] = [0.14, 0.14, 0.16, 0.16, 0.5]
const RAGE_ATTACK_RANGE: float = 4.6
var world: BattleWorld
var robot_views: Array[Robot3DView] = []
## 運転している機体の見た目（カメラが追う）
var robot_view: Robot3DView
## EXモードの人型メカの見た目（機体ごと。初めて EX にしたときに作る）
var mech_views: Array[Mech3DView] = []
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
## 主観：今の傾き（カメラの上の向き）と前の上下の角度（ラジアン）、ひっくり返って引いている割合（0〜1）
var _fpv_up: Vector3 = Vector3.UP
var _fpv_pitch: float = 0.0
var _fpv_out: float = 0.0
## 主観で体を隠している機体の番号（-1 ならなし）。次のコマで向き・傾きを滑らかにせず合わせるか
var _fpv_hidden: int = -1
var _fpv_snap: bool = true


func _ready() -> void:
	var data := Data3D.new()
	if not data.load_dir():
		push_error("3Dのデータが読めない：%s" % ", ".join(data.errors))
		return
	world = BattleWorld.new()
	add_child(world)
	world.setup(data, STAGE_IDS[_stage_index % STAGE_IDS.size()], 2)

	var stage_view := StageView.new()
	add_child(stage_view)
	stage_view.setup(world.stage, float(data.cfg["fall_y"]))
	stage_view.follow(world)
	for i: int in world.robots.size():
		var v := Robot3DView.new()
		add_child(v)
		v.setup(world.robots[i], ROBOT_COLORS[i])
		robot_views.append(v)
		_loadout.append(FIRST_LOADOUTS[i])
		_booster.append(FIRST_BOOSTER[i])
		_apply_loadout(i)
	robot_view = robot_views[0]
	mech_views.resize(world.robots.size())
	for i: int in world.robots.size():
		if _ex[i]:
			_set_ex(i, true)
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
	camera.fov = CAMERA_FOV
	camera.cull_mask &= ~FPV_HIDDEN_LAYER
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
	if _pressed(KEY_G):
		_stage_index = (_stage_index + 1) % STAGE_IDS.size()
		get_tree().reload_current_scene()
		return
	if _pressed(KEY_K):
		_booster[_followed] = not _booster[_followed]
		_apply_loadout(_followed)
	if _pressed(KEY_L):
		_loadout[_followed] = (_loadout[_followed] + 1) % LOADOUTS.size()
		_apply_loadout(_followed)
	if _pressed(KEY_ENTER):
		world.restart()
		for m: Mech3DView in mech_views:
			if m != null and m.bits != null:
				m.bits.dock_now()
			if m != null:
				m.reset_combo()
		_log_read = 0
		_lines.clear()
		_face_camera_to(_followed)
		_fpv_snap = true
	var key_1: bool = _pressed(KEY_1)
	if key_1 and Input.is_physical_key_pressed(KEY_SHIFT):
		_set_ex(_followed, not _ex[_followed])
	if _pressed(KEY_F) and input.robot_index == _followed:
		_launch_bits(_followed)
	if _pressed(KEY_J):
		_attack(_followed)
	if _pressed(KEY_U):
		_heavy_attack(_followed)
	# 暴走のコマンド（4→5→4→5）
	var key_4: bool = _pressed(KEY_4)
	var key_5: bool = _pressed(KEY_5)
	if _ex[_followed] and mech_views[_followed] != null and not world.over:
		if key_4:
			mech_views[_followed].berserk_key(4)
		if key_5:
			mech_views[_followed].berserk_key(5)
	_auto_bits()
	_auto_sword()
	_rage_control()
	if _pressed(KEY_V):
		_cam_mode = (_cam_mode + 1) % CAM_MODE_TEXT.size()
		_apply_cam_mode()
	if _cam_mode == CAM_KEYS:
		var turn: float = (1.0 if Input.is_physical_key_pressed(KEY_E) else 0.0) \
			- (1.0 if Input.is_physical_key_pressed(KEY_Q) else 0.0)
		_cam_yaw = wrapf(_cam_yaw + turn * deg_to_rad(CAMERA_TURN_DEG) * delta, -PI, PI)
	input.view_forward = _cam_forward()
	_read_log()
	for i: int in robot_views.size():
		robot_views[i].boosting = world.skills.boosting(i)
		if mech_views[i] != null:
			mech_views[i].boosting = robot_views[i].boosting
	_shake = maxf(0.0, _shake - SHAKE_DECAY * delta)
	_update_camera(delta)
	_update_hud()


## マウスのモード：マウスでカメラを回し、ホイールで寄る・引く。Esc でカーソルを出し、クリックでまた閉じ込める
func _unhandled_input(event: InputEvent) -> void:
	# 左クリックで剣を振る（マウスのモードでカーソルを閉じ込める最初のクリックは除く）
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed 			and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT 			and (_cam_mode != CAM_MOUSE or Input.mouse_mode == Input.MOUSE_MODE_CAPTURED):
		_attack(_followed)
		return
	# 右クリックで強攻撃
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_RIGHT:
		_heavy_attack(_followed)
		return
	if _cam_mode != CAM_MOUSE:
		return
	if event is InputEventKey and (event as InputEventKey).pressed and (event as InputEventKey).physical_keycode == KEY_ESCAPE:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_cam_dist = maxf(ZOOM_MIN, _cam_dist / ZOOM_STEP)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_cam_dist = minf(ZOOM_MAX, _cam_dist * ZOOM_STEP)
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var rel: Vector2 = (event as InputEventMouseMotion).relative
		_cam_yaw = wrapf(_cam_yaw + deg_to_rad(rel.x * MOUSE_DEG_PER_PIXEL), -PI, PI)  # 右へ動かすと右を向く
		_cam_pitch_deg = clampf(_cam_pitch_deg + rel.y * MOUSE_DEG_PER_PIXEL, PITCH_MIN_DEG, PITCH_MAX_DEG)


## カメラの操作のモードに合わせて、カーソルと手動運転の操作を切り替える
func _apply_cam_mode() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if _cam_mode == CAM_MOUSE else Input.MOUSE_MODE_VISIBLE
	input.tank_controls = _cam_mode == CAM_CLASSIC or _cam_mode == CAM_FIRST
	if _cam_mode != CAM_CLASSIC:
		_face_camera_to(_followed)  # 画面の向きで進むモードに入ったら、W が機体の前になるように
	_fpv_snap = true


func _exit_tree() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE  # シーンを替えるときに、カーソルを閉じ込めたままにしない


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
	_fpv_snap = true


func _apply_loadout(i: int) -> void:
	world.set_weapons(i, LOADOUTS[_loadout[i]])
	robot_views[i].set_weapons(LOADOUTS[_loadout[i]])
	var sk: Array = ["skill_booster"] if _booster[i] else []
	world.set_skills(i, sk)
	robot_views[i].set_skills(sk)


## EXモードを入れる・切る：見た目を人型メカと元の機体で入れ替える（物理の体・武器・性能は変えない）
func _set_ex(i: int, on: bool) -> void:
	if on and mech_views[i] == null:
		var m := Mech3DView.new()
		add_child(m)
		m.setup(world.robots[i], robot_views[i])
		if not m.uses_model:
			push_warning("EXモードの機体のモデルが読めない：%s" % Mech3DView.MODEL_PATH)
			m.queue_free()
			return
		mech_views[i] = m
		if m.bits != null:
			m.bits.beam_hit.connect(_on_beam_hit)
		m.swing_hit.connect(_on_swing_hit.bind(i))
		m.berserk_event.connect(_on_berserk_event)
	_ex[i] = on
	if not on and mech_views[i] != null and mech_views[i].bits != null:
		mech_views[i].bits.dock_now()
	if not on and mech_views[i] != null:
		mech_views[i].reset_combo()
	robot_views[i].visible = not on
	if mech_views[i] != null:
		mech_views[i].visible = on


## EXモードの機体 i の背中の羽根を、相手へ飛ばす。飛ばせたら true
func _launch_bits(i: int) -> bool:
	if world.over or not _ex[i] or mech_views[i] == null or mech_views[i].bits == null:
		return false
	return mech_views[i].bits.launch(robot_views[1 - i])


## CPU が動かしている EX 機体は、相手が近づいたら羽根を自動で飛ばす
func _auto_bits() -> void:
	for i: int in world.robots.size():
		if world.brains[i] == null or not _ex[i] or mech_views[i] == null or mech_views[i].bits == null:
			continue
		if mech_views[i].bits.can_launch() and world.robots[i].global_position.distance_to(world.robots[1 - i].global_position) < BIT_AUTO_RANGE:
			_launch_bits(i)


func _on_beam_hit(_pos: Vector3) -> void:
	_shake = maxf(_shake, BIT_HIT_SHAKE)


## 手で運転している EX 機体 i に、剣の通常攻撃の次の段を振らせる。振れたら true
func _attack(i: int) -> bool:
	if world.over or i != input.robot_index or not _ex[i] or mech_views[i] == null:
		return false
	return mech_views[i].attack()


## 手で運転している EX 機体 i に、剣の強攻撃を出させる。出せたら true
func _heavy_attack(i: int) -> bool:
	if world.over or i != input.robot_index or not _ex[i] or mech_views[i] == null:
		return false
	return mech_views[i].heavy_attack()


## CPU が動かしている EX 機体は、相手が近くて前にいれば剣を振り続ける（3段つながる）
func _auto_sword() -> void:
	if world.over:
		return
	for i: int in world.robots.size():
		if world.brains[i] != null and _ex[i] and mech_views[i] != null 				and world.robots[i].global_position.distance_to(world.robots[1 - i].global_position) < SWORD_AUTO_RANGE 				and mech_views[i].reaches(MechCombo.VERTICAL, world.robots[1 - i].global_position):
			mech_views[i].attack()


## 暴走：手で運転している EX 機体は操縦を奪われ、CPUの実行役が相手へ突撃させる（壁は回り込み、落ちる縁では止まる。咆哮・オーバーヒートの間とスキの間は止まる）。
## 暴走している EX 機体は、相手に届けば双剣を振り続ける
func _rage_control() -> void:
	var r: int = input.robot_index
	var m: Mech3DView = mech_views[r] if r >= 0 and _ex[r] else null
	input.hold = m != null and m.locked()
	input.auto_intent = "charge" if m != null and m.berserk.raging() and not world.over else ""
	if world.over:
		return
	for i: int in world.robots.size():
		var mv: Mech3DView = mech_views[i]
		if not _ex[i] or mv == null or not mv.berserk.raging():
			continue
		var target: Vector3 = world.robots[1 - i].global_position
		if world.robots[i].global_position.distance_to(target) < RAGE_ATTACK_RANGE and mv.reaches(0, target):
			mv.attack()


## 暴走の咆哮・剣が割れる・オーバーヒートで画面を揺らす
func _on_berserk_event(ev: String) -> void:
	_shake = maxf(_shake, float(BERSERK_SHAKE.get(ev, 0.0)))


## EX 機体 i の剣が相手のいる向きを通った：届いていれば、当たりの演出（振りを一瞬止める・光・画面の揺れ）を出す
func _on_swing_hit(step: int, i: int) -> void:
	var other: Node3D = robot_views[1 - i]
	var pos: Vector3 = other.global_position + Vector3.UP * 0.6
	if not mech_views[i].reaches(step, pos):
		return
	mech_views[i].confirm_hit(step, pos)
	var shakes: Array[float] = TWIN_HIT_SHAKE if mech_views[i].berserk.raging() else SWORD_HIT_SHAKE
	_shake = maxf(_shake, shakes[clampi(step, 0, shakes.size() - 1)])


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
				_lines.append("%5.1fs %s がリフターで持ち上げた（%.1f）" % [e["t"], ROBOT_NAMES[e["robot"]], e["damage"]])
				_shake = maxf(_shake, 0.5)
			"explode":
				if float(e["damage"]) > 0.0:
					_lines.append("%5.1fs %s のロケット%s（%.1f）" % [e["t"], ROBOT_NAMES[e["robot"]],
						"が直撃" if e["direct"] else "の爆風", e["damage"]])
				_shake = maxf(_shake, 0.4 if float(e["damage"]) > 0.0 else 0.15)
			"skill":
				_lines.append("%5.1fs %s が%sを使った" % [e["t"], ROBOT_NAMES[e["robot"]], e["name"]])
			"collapse_warn":
				_lines.append("%5.1fs 床が崩れる！（%.0f 秒後）" % [e["t"], float(e["at"]) - float(e["t"])])
			"collapse":
				_lines.append("%5.1fs 外周の床が崩れた" % e["t"])
				_shake = maxf(_shake, 0.6)
			"boost_pad":
				_lines.append("%5.1fs %s が跳ね板で跳んだ" % [e["t"], ROBOT_NAMES[e["robot"]]])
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
	lines.append("3D試走場（%s）　残り %.0f 秒" % [world.stage.get("name", ""), world.time_left()])
	match _cam_mode:
		CAM_MOUSE:
			lines.append("WASD 画面の向きへ進む　マウス カメラを回す（ホイールで寄る・引く、Esc でカーソルを出す、クリックで戻す）")
		CAM_CLASSIC:
			lines.append("W/S 前後　A/D 曲がる（カメラは機体の後ろを追う）")
		CAM_FIRST:
			lines.append("W/S 前後　A/D 曲がる（機体の目線で見る）")
		_:
			lines.append("WASD 画面の向きへ進む　Q/E カメラを回す")
	lines.append("V カメラの操作：%s　Space ブースト　Tab 機体を替える　P 2体ともCPU（%s）　L 武器　K ブースター" % [
		CAM_MODE_TEXT[_cam_mode], "オン" if _watch else "オフ"])
	lines.append("G ステージ　R 戻す　Enter やり直す　C カメラ（%s）　Shift+1 EXモード（%s）" % [
		"追いかける" if _chase else "見下ろす", "人型メカ" if _ex[_followed] else "オフ"])
	if _ex[_followed] and mech_views[_followed] != null and mech_views[_followed].bits != null:
		lines.append("F 背中のビットを飛ばす（%s）" % mech_views[_followed].bits.status_text())
	if _ex[_followed] and mech_views[_followed] != null:
		var mv: Mech3DView = mech_views[_followed]
		if mv.berserk.raging():
			lines.append("双剣で連撃（%s）　制御不能！" % mv.twin.status_text())
		else:
			lines.append("J／左クリック 回転連撃　U／右クリック 強攻撃（竜巻・走りながら突き払い）（%s）" % mv.combo.status_text())
		lines.append("4→5→4→5 暴走モード（%s）" % mv.berserk.status_text())
	lines.append("")
	for i: int in world.robots.size():
		var rr: RobotRules = world.rules[i]
		var who: String = "手動" if world.brains[i] == null else "CPU %s「%s」" % [INTENT_TEXT.get(rr.intent, rr.intent), rr.say]
		var ammo: Variant = world.weapons.ammo_total(i)
		var boost: String = ""
		var sk: Array = world.skills.observation(i)
		if not sk.is_empty():
			boost = "　ブースター%s" % ("（使える）" if sk[0]["ready"] else ("（噴射中）" if world.skills.boosting(i) else "（待ち）"))
		lines.append("%s%s%s HP %.0f / %.0f　%s%s%s　%s" % ["▶" if i == _followed else "　", ROBOT_NAMES[i], "［EX］" if _ex[i] else "", rr.hp, rr.max_hp,
			LOADOUT_TEXT[_loadout[i]], "" if ammo == null else "（弾 %d）" % int(ammo), boost, who])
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
	var first: bool = _chase and _cam_mode == CAM_FIRST
	camera.fov = lerpf(camera.fov, FPV_FOV if first else CAMERA_FOV, minf(1.0, FOV_FOLLOW * delta))
	if first:
		_update_first_person(delta)
	# 主観で目線にいる間だけ、自分の機体の体を隠す（転んだ・落ちたで引いている間は映す）
	_update_fpv_hide(_followed if first and _fpv_out < FPV_SHOW_BODY_OUT else -1)
	if first:
		return
	var target: Vector3 = robot_view.global_position
	if not _chase:
		var over: Vector3 = CLASSIC_OVERVIEW_POS if _cam_mode == CAM_CLASSIC else _overview_pos()
		camera.global_position = camera.global_position.lerp(over, minf(1.0, CHASE_FOLLOW * delta))
		camera.look_at(target.lerp(Vector3.ZERO, 0.5))
		return
	var fwd: Vector3 = _cam_forward()
	var back: float = CHASE_BACK
	var up: float = CHASE_UP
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
			back = CLASSIC_BACK
			up = CLASSIC_UP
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


## 主観：カメラを機体の目の位置に置き、機体の前を向かせる。向きは素早く、傾きは弱めて滑らかに追う。
## ひっくり返ったか決着したら（落下を含む）、後ろ・上へ引いて機体を映す（起き上がったら目線に戻る）
func _update_first_person(delta: float) -> void:
	var xf: Transform3D = robot_view.global_transform
	var fwd: Vector3 = xf.basis.x.normalized()
	var up: Vector3 = xf.basis.y.normalized()
	var snap: bool = _fpv_snap or delta <= 0.0
	_fpv_snap = false
	var k_turn: float = 1.0 if snap else minf(1.0, FPV_TURN_FOLLOW * delta)
	var k_tilt: float = 1.0 if snap else minf(1.0, FPV_TILT_FOLLOW * delta)
	var k_out: float = 1.0 if snap else minf(1.0, FPV_OUT_FOLLOW * delta)
	if Vector2(fwd.x, fwd.z).length_squared() > 0.09:  # 前がほぼ真上・真下のときは向きを変えない
		_cam_yaw = lerp_angle(_cam_yaw, atan2(fwd.z, fwd.x), k_turn)
	var yaw_fwd: Vector3 = _cam_forward()
	var upright: bool = up.dot(Vector3.UP) >= FPV_OUT_UP_DOT
	var pull_out: bool = not upright or world.over
	# 傾き：坂の上り下りは前の上下の角度、横の傾きはカメラの上の向きで写す（どちらも FPV_TILT_RATIO だけ）
	var want_pitch: float = asin(clampf(fwd.y, -1.0, 1.0)) * FPV_TILT_RATIO if upright else 0.0
	var want_up: Vector3 = Vector3.UP.lerp(up, FPV_TILT_RATIO).normalized() if upright else Vector3.UP
	_fpv_pitch = lerpf(_fpv_pitch, want_pitch, k_tilt)
	_fpv_up = _fpv_up.lerp(want_up, k_tilt).normalized()
	_fpv_out = lerpf(_fpv_out, 1.0 if pull_out else 0.0, k_out)
	var ex: bool = _ex[_followed] and mech_views[_followed] != null
	var center: Vector3 = xf.origin
	var side: Vector3 = yaw_fwd.cross(Vector3.UP)
	var eye: Vector3 = center + Vector3.UP * (FPV_EX_EYE_UP if ex else FPV_EYE_UP) + yaw_fwd * (FPV_EX_EYE_FWD if ex else FPV_EYE_FWD)
	eye += side * (FPV_EX_EYE_SIDE if ex else 0.0)
	var look: Vector3 = yaw_fwd * cos(_fpv_pitch) + Vector3.UP * sin(_fpv_pitch)
	var eye_q := Quaternion(Basis.looking_at(look, _fpv_up))
	var pos: Vector3 = eye
	var q: Quaternion = eye_q
	if _fpv_out > 0.001:
		var out: Vector3 = center - yaw_fwd * FPV_OUT_BACK + Vector3.UP * FPV_OUT_UP
		pos = eye.lerp(out, _fpv_out)
		q = eye_q.slerp(Quaternion(Basis.looking_at(center - out, Vector3.UP)), _fpv_out)
	camera.global_transform = Transform3D(Basis(q), pos)
	if _shake > 0.0:
		var t: float = float(Time.get_ticks_msec()) * 0.001
		camera.global_position += Vector3(sin(t * 61.0), sin(t * 47.0 + 1.0), sin(t * 53.0 + 2.0)) * _shake * SHAKE_MAX * FPV_SHAKE_RATIO


## 主観で目線にしている機体 i（-1 ならなし）の体を、カメラに映さない描画レイヤーへ移す。前に隠していた機体は戻す。
## 武器の付け替えなどで後から足された部品も隠すよう、毎コマ当て直す
func _update_fpv_hide(i: int) -> void:
	if _fpv_hidden >= 0 and _fpv_hidden != i:
		_set_body_layers(_fpv_hidden, DEFAULT_LAYER)
	_fpv_hidden = i
	if i >= 0:
		_set_body_layers(i, FPV_HIDDEN_LAYER)


## 機体 i の見た目（元の機体と、EXモードの人型）の体の部品の描画レイヤーを替える。EXモードの剣は替えない（主観でも剣は見せる）。
## 背中の羽根は、背中に付いている間だけ体として扱う（飛び立ったら映す）
func _set_body_layers(i: int, layers: int) -> void:
	_set_layers_rec(robot_views[i], layers, null)
	var m: Mech3DView = mech_views[i]
	if m == null:
		return
	_set_layers_rec(m, layers, m.weapon)
	if m.bits != null:
		var bit_layers: int = layers if m.bits.state == WingBits.State.DOCKED else DEFAULT_LAYER
		for b: WingBits.Bit in m.bits.bits:
			_set_layers_rec(b.node, bit_layers, null)


## 体から離れて動く効果（top_level の部品：剣の軌跡・飛ばす羽根・当たりの火花など）と、keep（剣）と、その下は替えない
static func _set_layers_rec(n: Node, layers: int, keep: Node) -> void:
	if n is GeometryInstance3D:
		(n as GeometryInstance3D).layers = layers
	for c: Node in n.get_children():
		if c == keep or (c is Node3D and (c as Node3D).top_level):
			continue
		_set_layers_rec(c, layers, keep)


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
	# 光のにじみ（グロー）：明るさが GLOW_THRESHOLD を超えた所（剣やビームや噴射の光）だけをにじませる
	env.glow_enabled = true
	env.glow_hdr_threshold = GLOW_THRESHOLD
	env.glow_intensity = GLOW_INTENSITY
	env.glow_strength = 1.0
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	for lv: int in 7:
		env.set_glow_level(lv, lv >= 1 and lv <= 5)
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 35, 0)
	sun.light_energy = 1.1
	sun.shadow_enabled = true
	add_child(sun)
