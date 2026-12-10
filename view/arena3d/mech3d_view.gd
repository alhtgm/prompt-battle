# EXモードの機体の見た目（人型メカ MECH_Vanguard）。物理の体（箱）はそのままで、見た目だけを人型に替える。
# 体の位置と向きを読んで写し、骨を動かす：剣を構えて歩く・走る・ブーストで前へのめる・着地で沈む・その場で向きを変えるときに足踏みする。
# 弱攻撃は3段（ダークソウル2のツインブレードにならい、体の右横で剣を回し続けて1回転ごとに当てる：回転斬り・回転連撃・水平斬り）、強攻撃は竜巻・突き払い。構えは両手持ち。mech_combo.gd と mech_moves.gd）。
# 右手と脚は目標の位置へ骨を合わせる（2本の骨の逆運動学）。前後どちらの刃にも軌跡を出し、剣が速く回る間は光の円盤、竜巻では足元から風を出す。
# 右手には両刃の剣 PHOTON TWINBLADE（真ん中に持ち手、前後に刃）を持たせ、背中の翼は飛ばせる羽根（ビット、wing_bits.gd）と取り付け台に替える。
# 暴走モード（mech_berserk.gd）：咆哮して剣を持ち手の真ん中で外し、片刃の剣2本（双剣）にする。刃先から赤い光の刃が伸びる。
# 獣のように前のめりで走り、双剣の5連撃を振る。体の光・剣・軌跡・当たりの光・噴射は赤くなり、羽根は背中で大きく広がる。
# 時間切れでオーバーヒートし、双剣を1本に戻して力尽きる。
# 吹き飛ばされると、飛ぶ向きへ胸から傾いて手足を取り残し、倒れたら手足を投げ出して寝る。起き上がるときは手をついて片膝立ちから立つ。
extends Node3D

const RobotBody := preload("res://battle3d/robot_body.gd")
const StageBuilder := preload("res://battle3d/stage_builder.gd")
const PartModels := preload("res://view/arena/part_models.gd")
const WingBits := preload("res://view/arena3d/wing_bits.gd")
const MechCombo := preload("res://view/arena3d/mech_combo.gd")
const MechMoves := preload("res://view/arena3d/mech_moves.gd")
const BladeTrail := preload("res://view/arena3d/blade_trail.gd")
const ThrusterFx := preload("res://view/arena3d/thruster_fx.gd")
const BEAM_SHADER := preload("res://view/shaders/fx/fx_beam.gdshader")
const DISC_SHADER := preload("res://view/shaders/fx/fx_disc.gdshader")
const EnergyBladeFx := preload("res://view/arena3d/energy_blade_fx.gd")
const MechBerserk := preload("res://view/arena3d/mech_berserk.gd")
const Pose := MechMoves.Pose

## 人型メカのモデル。前は +z、上は +y、機体の左は +x、身長約 3 m、足の裏が原点の高さ（art_source/mecha_vanguard）
const MODEL_PATH: String = "res://assets/models/mecha/mech_vanguard.glb"
## 右手に持たせる両刃の剣（art_source/photon_twinblade の PHOTON TWINBLADE）。前の刃の先が -z、刃の上側が +y、原点が持ち手の真ん中（Grip_Point）。
## 持ち手の真ん中で前後に外れる（Half_A：前の刃。右手に残る。Half_B：後ろの刃。前の刃を 180 度回した形で、暴走で左手へ）
const WEAPON_PATH: String = "res://assets/models/mecha/photon_twinblade.glb"
const HALF_A: String = "Half_A"
const HALF_B: String = "Half_B"
## 片刃の剣として持つときの握る位置（Half_A の中）と、暴走で伸びる光の刃（刃先に付いた部品。原点が刃先）
const GRIP_A: String = "Grip_Point_A"
const EXT_A: String = "Energy_Ext_A"
const EXT_B: String = "Energy_Ext_B"
## 光の刃の長さ（剣の m）と、伸び始める所（剣の外れ具合 0〜1 のうち）
const EXT_LEN: float = 0.85
const EXT_FROM: float = 0.7
## 人型メカのモデルに付いている元の剣（剣を持ち替えたら隠す）
const BUILTIN_WEAPON: String = "WEAPON_EnergyBlade"
## 骨の休みの姿勢で剣が向く向き（モデルの座標：前へ傾けて下へ）と、刃の向き（左右）。元の剣と同じ向きにする
const WEAPON_DIR := Vector3(0.0, -0.866, 0.5)
const WEAPON_EDGE := Vector3(1.0, 0.0, 0.0)
## 背中の翼の取り付け台（左。右は左右を反転して使う）。空 Mount_A / Mount_B / Mount_C に羽根を付ける
const RACK_PATH: String = "res://assets/models/mecha/wing_rack_l.glb"
const RACK_MOUNTS: Array[String] = ["Mount_A", "Mount_B", "Mount_C"]
## 人型メカのモデルに付いている元の翼（羽根に替えたら隠す）
const BUILTIN_WINGS: String = "BACKPACK_Wing_"
## モデルにかける倍率（当たり判定の箱 2.4 m に対して、身長約 3.3 m）
const MODEL_SCALE: float = 1.1

# ---- 歩き（足の滑りを減らす：1周期で進む距離を速さに合わせ、地面に着いている足は体の速さでちょうど後ろへ動かす） ----
## 1周期（左右1歩ずつ）で進む距離（m）：ゆっくりのとき・この速さ（m/s）以上のとき
const GAIT_MIN: float = 1.3
const GAIT_LENGTH: float = 3.8
const FULL_SWING_SPEED: float = 8.0
## その場で向きを変えるとき、回る速さ（ラジアン/秒）にこの半径（m）をかけた速さで足踏みする
const TURN_STEP_RADIUS: float = 0.8
## これより遅ければ（足踏みの速さ m/s）止まって構える
const MOVE_MIN: float = 0.3
## 歩きの大きさが目標に寄る速さ（1秒あたり）
const AMP_RATE: float = 7.0
## 足を上げる高さ：1周期の距離 1 m あたりと、上限・下限（m）
const LIFT_PER_M: float = 0.07
const LIFT_MIN: float = 0.08
const LIFT_MAX: float = 0.3
## 走るときに足す足の高さ（m）と、足が一番高くなる位置（振り出しの割合。歩きは 0.5）、蹴った踵を後ろに残す割合
const RUN_LIFT: float = 0.26
const RUN_LIFT_PEAK: float = 0.4
const RUN_HEEL_HOLD: float = 0.22
## 足首の立ちの位置（モデルの座標、左足。右は x を反転）：構え・歩き
const FOOT_STANCE := Vector3(0.38, 0.23, 0.03)
const FOOT_WALK_X: float = 0.3
const FOOT_RUN_X: float = 0.24
## 歩くときの腰の上下（m）、腰のひねり（度）、左腕の振り（度）
const BOB: float = 0.06
const HIP_SWAY_DEG: float = 7.0
const ARM_SWING_DEG: float = 26.0
## 走るとき：腰の上下（m）、左腕の振り（度）、腰と逆へ肩をひねる量（度）、剣を持つ右手を前後に振る幅（モデルの m）、腰の前傾（全体の前傾に対する割合）
const RUN_BOB: float = 0.11
const RUN_ARM_SWING_DEG: float = 62.0
const RUN_SHOULDER_SWAY_DEG: float = 12.0
const RUN_HAND_SWING: float = 0.2
const RUN_PELVIS_TILT: float = 0.15
## 構えから走りの姿勢へ移る速さ（m/s）
const RUN_FROM: float = 2.5
const RUN_TO: float = 5.5

# ---- 体重移動 ----
## 速さ 1 m/s あたりの前傾（度）と上限（走ると大きく前へ傾く）
const LEAN_PER_SPEED: float = 3.0
const LEAN_MAX: float = 24.0
## 加速（m/s²）1 あたりの前傾（度。減速では後ろへ反る）と上限、なじむ速さ
const ACCEL_LEAN: float = 0.8
const ACCEL_LEAN_MAX: float = 12.0
const ACCEL_RATE: float = 6.0
## 曲がるときに内へ傾ける量（回る速さ × 速さ あたりの度）と上限
const BANK_PER: float = 1.4
const BANK_MAX: float = 12.0

# ---- ブーストと空中、着地 ----
## ブースト中に足す前傾（度）と、ブーストの姿勢へ移る速さ
const BOOST_LEAN: float = 24.0
const BOOST_RATE: float = 7.0
## 空中の足（左・右の足首を立ちの位置から動かす量）：膝を抱える・ブーストで後ろへ流す
const AIR_FOOT_L := Vector3(0.0, 0.45, 0.3)
const AIR_FOOT_R := Vector3(0.0, 0.25, -0.05)
const DASH_FOOT_L := Vector3(0.0, 0.2, 0.15)
const DASH_FOOT_R := Vector3(0.0, 0.4, -0.5)
## 着地：これより長く空中にいたら沈み込む（秒）。沈む深さ（m、落ちる速さ 1 m/s あたりと上限）と、沈んでから戻る長さ（秒）
const LAND_MIN_AIR: float = 0.2
const LAND_DROP_PER_SPEED: float = 0.04
const LAND_DROP_MAX: float = 0.32
const LAND_SEC: float = 0.38

# ---- 置き方 ----
## 体の上と真上の内積がこれ未満（大きく傾いた・ひっくり返った）なら、見た目も体と一緒に倒す。それまでは坂にこの割合だけ沿わせる
const FALL_DOT: float = 0.6
const SLOPE_FOLLOW: float = 0.3
## 足元：体の真上から下へ飛ばす光線。体の底から地面までがこれ以下なら地面に立たせ、離れていれば空中の姿勢にする
const RAY_UP: float = 0.5
const RAY_LEN: float = 6.0
const GROUND_GAP_MAX: float = 1.1
## 地面が見つからないときの、体の底から足の裏までの距離
const HOVER_FALLBACK: float = 0.35
## 足元の高さが寄る速さ（1秒あたり）
const FOOT_FOLLOW: float = 14.0
## 足ごとの地面の高さ合わせ：足の上から下へ飛ばす光線の長さ、合わせる上限（m、モデルの座標）、なじむ速さ
const FOOT_RAY_UP: float = 1.0
const FOOT_RAY_LEN: float = 2.4
const FOOT_ADJUST_MAX: float = 0.6
const FOOT_ADJUST_RATE: float = 16.0

# ---- 吹き飛びと起き上がり ----
## 吹き飛ばされたと見なす：物理の1刻みで横の速さがこれ以上変わり（m/s）、変わったあとの横の速さがこれ以上で、変わった向きへ進んでいる
## （自分のブースト・ダッシュ・急降下の間は見ない。壁や相手に当たって止まったときは、変わった向きと進む向きが合わないので外れる）
const KNOCK_DV: float = 3.0
const KNOCK_SPEED: float = 3.5
## 吹き飛びの姿勢を保つ最短の時間（秒）と長くても（秒）。入る速さと、着地して抜ける速さ（1秒あたり）
const KNOCK_MIN_SEC: float = 0.35
const KNOCK_MAX_SEC: float = 3.0
const KNOCK_IN_RATE: float = 18.0
const KNOCK_OUT_RATE: float = 5.0
## 体を飛ぶ向きへ傾ける角度（度。胸から先に飛び、足が残る）。横から打たれたときに胴をひねる角度（度）
const KNOCK_TILT_DEG: float = 35.0
const KNOCK_TWIST_DEG: float = 25.0
## 宙で手足がばたつく大きさ（腕は度、足は m）と速さ（1秒あたりのラジアン）
const FLAIL_DEG: float = 14.0
const FLAIL_FOOT: float = 0.08
const FLAIL_RATE: float = 11.0
## 倒れて寝ている姿勢へ移る速さ（1秒あたり）。寝ていると見なす、体の中心から地面までの高さ（体の対角の長さに対する割合）
const DOWN_RATE: float = 6.0
const DOWN_NEAR: float = 0.6
## 寝ている置き方：仰向けで、頭を体の傾いた向きへ。足元から腰までの長さ（m。腰を体の中心に置く）と、背中の厚み（m）
const LIE_HIP: float = 1.1
const LIE_BACK: float = 0.3
## 起き上がり：これより長く寝ていたら起き上がりの動きをする（秒）。動きの長さ（秒）と、体を起こし始める・起こし終わる進み
const GETUP_MIN_DOWN: float = 0.25
const GETUP_SEC: float = 1.1
const GETUP_ROT := Vector2(0.12, 0.7)

# ---- 攻撃 ----
## 攻撃をやめたあと構えへ戻る速さ（1秒あたり）
const RETURN_RATE: float = 9.0
## 当たったときに振りを止める長さ（秒。段ごと）
const HITSTOP_SEC: Array[float] = [0.05, 0.05, 0.12, 0.09, 0.1]
## 刃の軌跡の強さ（段ごと）
const TRAIL_STRENGTH: Array[float] = [1.0, 1.05, 1.2, 1.25, 1.15]
## 当たりの届く距離（m、体の中心どうし）と、縦切り・横切りで相手が前にいるとみなす向きの内積（回転切りは全周）
const REACH: float = 4.6
const REACH_FRONT_DOT: float = 0.2

## 材質：金属らしさの上限と粗さの下限（試走場には映り込む空がないので、金属のままだと白銀の装甲が黒く見える）
const METALLIC_MAX: float = 0.25
const ROUGHNESS_MIN: float = 0.4
## ブーストの噴射炎：噴射口の位置（モデルの座標、右側。左は x を反転）、炎の長さと噴射口の半径（モデルの m）、下へ向ける角度（度）
const THRUSTER_POS := Vector3(0.22, -0.1, -0.5)
const THRUSTER_LENGTH: float = 1.5
const THRUSTER_RADIUS: float = 0.13
const THRUSTER_DOWN_DEG: float = 12.0
## 装甲・関節・羽根のシアンの発光：ゆっくり脈打つ（周期 秒、明るさの揺れ幅）。ブーストと攻撃の間は強く光り、当たった瞬間はもう一段光る
const GLOW_PERIOD: float = 2.4
const GLOW_PULSE: float = 0.22
const GLOW_SURGE: float = 0.9
const GLOW_HIT: float = 1.2
const GLOW_RISE: float = 10.0
const GLOW_FALL: float = 3.0

# ---- 暴走モード ----
## 双剣の段ごとの、当たって振りを止める長さ（秒）・軌跡の強さ・当たりの演出の大きさ
## 急降下突き（空中で攻撃）：降りている間は突き払いの構え（STEP の進み PLUNGE_HOLD_U）で保ち、着いたら払いきる
## （PLUNGE_STRIKE_U の範囲を PLUNGE_IMPACT_SEC 秒で）。着地の衝撃波の大きさ（m）・空気のゆがみ・土ぼこりの数・破片の数・画面の光
const PLUNGE_HOLD_U: float = 0.42
const PLUNGE_STRIKE_U := Vector2(0.45, 0.8)
const PLUNGE_IMPACT_SEC: float = 0.45
const PLUNGE_MIN_AIR_SEC: float = 0.05
const PLUNGE_SHOCK: float = 8.0
const PLUNGE_DISTORT: float = 0.035
const PLUNGE_DUST: int = 36
const PLUNGE_DEBRIS: int = 18
const PLUNGE_FLASH: float = 3.0
const TWIN_HITSTOP_SEC: Array[float] = [0.05, 0.05, 0.05, 0.05, 0.12]
const TWIN_TRAIL_STRENGTH: Array[float] = [1.1, 1.1, 1.1, 1.1, 1.45]
const TWIN_IMPACT: Array[float] = [0.9, 0.9, 1.0, 1.0, 1.6]
## 双剣で、相手が前にいるとみなす向きの内積（がむしゃらに振るので広め）
const TWIN_REACH_FRONT_DOT: float = -0.1
## 暴走の赤（光の線・関節・剣）と、シアンの画像の発光を赤に見せるための掛ける色（画像の色 0.25, 0.78, 1.0 を赤へ）
const RAGE_COLOR := Color(1.0, 0.1, 0.04)
const RAGE_TEX_TINT := Color(4.0, 0.16, 0.05)
const RAGE_ALBEDO := Color(0.55, 0.03, 0.02)
## 暴走の構えになじむ速さ（1秒あたり）、羽根を広げる角度（度：外へ・上へ）、突撃中の噴射の強さ
const BEAST_RATE: float = 6.0
const WING_RAGE_DEG: float = 40.0
const WING_RAGE_LIFT_DEG: float = 18.0
const RAGE_THRUST: float = 0.55
## 剣が外れるとき、左手へ飛ぶ剣が外へふくらむ量（m）と、外れた口どうしをつなぐ光の糸の太さ（m）
const SPLIT_ARC: float = 0.35
const TETHER_WIDTH: float = 0.025
## 風車回転：光の円盤の明るさ、砂ぼこりの風を出す間（秒）と、出す輪の半径（m）
const DISC_ALPHA: float = 0.85
const DUST_EVERY: float = 0.1
const DUST_RADIUS: float = 1.6
## 咆哮の衝撃波（空気がゆがむ輪）の大きさ（m）
const ROAR_SHOCK: float = 7.0
## 剣の切り口の発光の強さ（割れると見える面。強すぎると刀身全体が光の板に見える）
const SEAM_MATERIAL: String = "M_Energy_Seam"
const SEAM_ENERGY: float = 0.9
## オーバーヒートの排熱の湯気を出す間（秒）と、出す所（モデルの座標：背中・両肩）
const STEAM_EVERY: float = 0.09
const STEAM_POINTS: Array[Vector3] = [Vector3(0.0, 2.25, -0.45), Vector3(0.55, 2.45, -0.1), Vector3(-0.55, 2.45, -0.1)]

## 剣が相手のいる向きを通った（段の番号）。画面が届くかを確かめて、当たりの演出を返す
signal swing_hit(step: int)
## 急降下突きで地面に着いた（着いた所の地面の位置）
signal plunge_landed(pos: Vector3)
## 暴走モードで起きたこと（"roar" "split" "rage" "overheat" "join" "ready"）。画面が揺れなどを返す
signal berserk_event(name: String)

var body: RobotBody
## 刻みの間をなめらかにつないだ体の位置と向き（蟻型の見た目 Robot3DView を渡す。なければ体を直接読む）
var follow: Node3D
var model: Node3D
var skeleton: Skeleton3D
## モデルが読めたか（読めなければ何も描かない）
var uses_model: bool = false
## ブースターが効いているか（画面が毎フレーム入れる）
var boosting: bool = false
## 通常攻撃の進み方
var combo := MechCombo.new()
## 右手に持たせた剣（読めなければ null で、元の剣のまま）
var weapon: Node3D
## 背中の羽根（読めなければ null で、元の翼のまま）
var bits: WingBits
## 刃の軌跡と当たりの光（trail は右手の剣、trail_b は暴走で左手に持つ剣）
var trail: BladeTrail
## 急降下突きの段階（0：していない、1：降りている、2：着いて払っている）と、その段階に入ってからの秒数
var plunge_state: int = 0
var _plunge_t: float = 0.0
var trail_b: BladeTrail
## 暴走モードの進み方と、双剣の5連撃の進み方
var berserk := MechBerserk.new()
var twin = MechCombo.twin()
## 割れる剣の2枚（右手の Half_A、左手へ移る Half_B）
var half_a: Node3D
var half_b: Node3D

## 骨の名前 → 番号、番号 → 休みの回転と、モデルの x・y・z 軸を骨の向きで表したもの
var _bones: Dictionary = {}
var _rest: Dictionary = {}
var _axes: Dictionary = {}
## 歩きの位相（ラジアン）、歩きの大きさ（0〜1）、片足が前後に動く幅（モデルの m）、足を上げる高さ
var _phase: float = 0.0
var _amp: float = 0.0
var _stride: float = 0.0
var _lift: float = 0.0
## 空中の度合い（0〜1）、ブーストの度合い（0〜1）、走りの剣の持ち方の度合い（0〜1）
var _air: float = 0.0
var _boost: float = 0.0
var _run: float = 0.0
## 体重移動：加速の前傾（度）と曲がるときの傾き（度）、前向きの速さ（加速を測るため）
var _acc_lean: float = 0.0
var _bank: float = 0.0
var _prev_fwd_speed: float = 0.0
## 着地：空中にいた時間、空中で一番速く落ちた速さ、沈み込む深さと経った時間
var _air_time: float = 0.0
var _fall_speed: float = 0.0
var _land_drop: float = 0.0
var _land_t: float = 99.0
## 大きく傾いて、見た目も一緒に倒しているか
var _fallen: bool = false
## 吹き飛び：姿勢の重み（0〜1）、吹き飛んでいる最中か、始まってからの時間（秒）、飛ぶ向き（世界の水平）、前の刻みの速さ
var _knock: float = 0.0
var _knocked: bool = false
var _knock_t: float = 99.0
var _knock_dir: Vector3 = Vector3.ZERO
var _prev_vel: Vector3 = Vector3.ZERO
var _vel_ready: bool = false
## 寝ている姿勢の重み（0〜1）と、寝ている時間（秒）。寝ていたときの見た目の向き（起き上がりの始まり）
var _down: float = 0.0
var _down_time: float = 0.0
var _down_basis: Basis = Basis.IDENTITY
var _down_pos: Vector3 = Vector3.ZERO
var _lying: bool = false
## 起き上がり：始まってからの時間（秒。負なら起き上がっていない）と、始めたときの姿勢
var _getup_t: float = -1.0
var _getup_from: Pose
## 吹き飛び・寝ている・起き上がりの重み（歩きや速さの前傾を止める）
var _react: float = 0.0
## 光線で見つけた地面の高さ（物理の刻みで更新）と、見つかったか
var _ground_y: float = 0.0
var _ground_hit: bool = false
var _foot_y: float = 0.0
var _foot_ready: bool = false
## 足ごとの地面の高さのずれ（モデルの m。左・右）
var _foot_adj: Array[float] = [0.0, 0.0]
var _foot_adj_want: Array[float] = [0.0, 0.0]
var _time: float = 0.0
var _thrusters: Array[ThrusterFx] = []
var _was_boosting: bool = false
## 発光の材質ともとの強さ（刀身は blade_trail.gd が受け持つので入れない）
var _glow_mats: Array[BaseMaterial3D] = []
var _glow_base: Array[float] = []
var _surge: float = 0.0
var _hit_flash: float = 0.0
## 剣を持つ向き（骨の休みの姿勢での、握りの向き。モデルの座標）。左手は左右を反転した向き
var _grip_rest: Basis = Basis.IDENTITY
var _grip_rest_l: Basis = Basis.IDENTITY
## Half_B：合わせているときの置き場所（剣の中）と、左手の骨から見た置き場所
var _half_b_rest: Transform3D = Transform3D.IDENTITY
var _left_offset: Transform3D = Transform3D.IDENTITY
## Half_A：合わせているときの位置（剣の中）と、片刃で持つときの握る位置（Half_A の中）
var _half_a_rest: Vector3 = Vector3.ZERO
var _grip_a: Vector3 = Vector3.ZERO
## 暴走で伸びる光の刃（前の刃・後ろの刃）と、伸び具合
var ext_a: Node3D
var ext_b: Node3D
var _ext: float = 0.0
## 外れた口どうしをつなぐ光の糸、風車回転の光の円盤、砂ぼこりの間
var _tether: MeshInstance3D
var _tether_mat: ShaderMaterial
var _disc: MeshInstance3D
var _disc_mat: ShaderMaterial
var _dust_t: float = 0.0
## 暴走の光の刃のエフェクト（前の刃・後ろの刃）
var blade_fx: Array = []
## いま見せている上半身の姿勢、動きの区切りを始めたときの姿勢、いま再生している区切りの名前
var _cur: Pose
var _from: Pose
var _seg: String = ""
## 暴走の構えの度合い（0〜1）、いま付けている赤さ、湯気の間
var _beast: float = 0.0
var _heat_shown: float = -1.0
var _steam_t: float = 0.0
## 赤くする材質：[材質, もとの発光の色, もとの地の色, 画像で光るか]
var _tint: Array = []


func setup(target: RobotBody, follow_view: Node3D = null) -> void:
	body = target
	follow = follow_view
	model = PartModels.instantiate(MODEL_PATH)
	if model == null:
		return
	var found: Array[Node] = model.find_children("*", "Skeleton3D", true, false)
	if found.is_empty():
		model.free()
		model = null
		return
	skeleton = found[0] as Skeleton3D
	model.scale = Vector3.ONE * MODEL_SCALE
	add_child(model)
	# 骨ごとに、モデルの軸を骨の休みの向きで表しておく（骨の軸の決め方に左右されずに「前へ振る」などを書ける）
	for i: int in skeleton.get_bone_count():
		_bones[skeleton.get_bone_name(i)] = i
		_rest[i] = skeleton.get_bone_rest(i).basis.get_rotation_quaternion()
		var inv: Basis = skeleton.get_bone_global_rest(i).basis.orthonormalized().inverse()
		_axes[i] = [(inv * Vector3.RIGHT).normalized(), (inv * Vector3.UP).normalized(), (inv * Vector3.BACK).normalized()]
	# 置いてある待機ポーズの動き（AnimationPlayer）は使わず、骨は毎フレームここで決める
	for ap: Node in model.find_children("*", "AnimationPlayer", true, false):
		(ap as AnimationPlayer).stop()
	var d: Vector3 = WEAPON_DIR.normalized()
	var e: Vector3 = (WEAPON_EDGE - d * WEAPON_EDGE.dot(d)).normalized()
	_grip_rest = Basis(e.cross(-d), e, -d)
	var m := Vector3(-1.0, 1.0, 1.0)
	_grip_rest_l = Basis((e * m).cross(-d * m), e * m, -d * m)
	_hold_weapon()
	_add_wing_bits()
	var toned: Dictionary = {}
	_tone_materials(model, toned)
	if bits != null:
		_tone_materials(bits, toned)
	# 左手へ移る剣は、刀身の光を右手の剣と別々に強められるように材質を分ける
	if half_b != null:
		_tone_materials(half_b, {})
	_add_flames()
	trail = BladeTrail.new()
	trail.name = "BladeTrail"
	add_child(trail)
	trail.setup(half_a if half_a != null else weapon)
	trail.collect_blade_glow()
	if half_b != null:
		trail_b = BladeTrail.new()
		trail_b.name = "BladeTrailB"
		add_child(trail_b)
		trail_b.setup(half_b)
		trail_b.collect_blade_glow()
		trail_b.phase = PI  # 前後の刃で明滅を互い違いにする
	_collect_glow(toned)
	_collect_tint()
	_make_spin_fx()
	for pair: Array in [[ext_a, trail, 0.0], [ext_b, trail_b, 7.0]]:
		if pair[0] != null and pair[1] != null:
			var fx := EnergyBladeFx.new()
			add_child(fx)
			fx.setup(pair[0], pair[1], pair[2])
			blade_fx.append(fx)
	for t: ThrusterFx in _thrusters:
		t.kit = trail.kit
	_cur = MechMoves.stance().copy()
	_from = _cur.copy()
	uses_model = true
	_place(0.0, 0.0)


## 通常攻撃のボタンを押した（受け付けたら true）。暴走中は双剣の5連撃を振る
func attack() -> bool:
	if not uses_model or berserk.locked():
		return false
	if berserk.raging():
		return twin.press()
	return combo.press()


## 空中でもう一度跳んだ：背中の噴射を一瞬強く吹かす
func burst() -> void:
	for t: ThrusterFx in _thrusters:
		if visible:
			t.ignite()


## 強攻撃のボタンを押した（受け付けたら true）。走っていれば突き払い、止まっていれば竜巻。弱攻撃の回転の途中でも打ち切って出す。
## 暴走中は双剣の連撃を振る
func heavy_attack() -> bool:
	if not uses_model or berserk.locked():
		return false
	if berserk.raging():
		return twin.press()
	return combo.press_heavy(MechCombo.THRUST if _run > 0.5 else MechCombo.TORNADO)


## 3段目の後のスキ・暴走の咆哮・オーバーヒートで動けないか
func locked() -> bool:
	return combo.locked() or berserk.locked() or plunge_state != 0


## 空中で攻撃：急降下突きを始める。地面にいる・暴走中・技の途中なら出さない（出せたら true）
func plunge() -> bool:
	if not uses_model or plunge_state != 0 or berserk.locked() or berserk.raging() or combo.playing >= 0 or combo.locked():
		return false
	if body.ground_ratio > 0.0:
		return false
	plunge_state = 1
	_plunge_t = 0.0
	burst()
	return true


## 急降下突きで降りている途中か（背中の噴射を吹かす）
func plunging() -> bool:
	return plunge_state == 1


## 急降下突きを進める：降りている間に地面に着いたら、着地の演出を出して払いきり、終わったら元に戻る
func _update_plunge(delta: float) -> void:
	if plunge_state == 0:
		return
	_plunge_t += delta
	if plunge_state == 1:
		if body.ground_ratio > 0.0 and _plunge_t > PLUNGE_MIN_AIR_SEC:
			plunge_state = 2
			_plunge_t = 0.0
			_plunge_impact()
	elif _plunge_t >= PLUNGE_IMPACT_SEC:
		plunge_state = 0


## 着地の一撃：剣先の光の閃光、地面を走る光の輪と空気のゆがみ、土ぼこりの輪、飛ぶ破片、強い照明
func _plunge_impact() -> void:
	var ground := Vector3(body.global_position.x, _ground_y if _ground_hit else body.global_position.y, body.global_position.z)
	var kit = trail.kit if trail != null else null
	if kit != null:
		var col: Color = kit.energy_color
		kit.flash(ground + Vector3.UP * 0.6, PLUNGE_FLASH, col, 0.18, 6.0, 0.9)
		kit.ring(ground + Vector3.UP * 0.05, Vector3.UP, PLUNGE_SHOCK, 0.55, col)
		kit.shockwave(ground + Vector3.UP * 0.1, Vector3.UP, PLUNGE_SHOCK * 1.3, 0.7, PLUNGE_DISTORT)
		kit.dust_ring(ground + Vector3.UP * 0.1, 0.8, PLUNGE_DUST)
		kit.debris(ground + Vector3.UP * 0.2, Vector3.UP, PLUNGE_DEBRIS, Vector2(5.0, 11.0))
		kit.sparks(ground + Vector3.UP * 0.3, Vector3.UP, 30, Vector2(6.0, 14.0), col, 0.5, 70.0, 10.0, 0.04, 0.35)
		kit.light(ground + Vector3.UP * 1.0, col, 6.0, PLUNGE_SHOCK * 1.2, 0.35)
	plunge_landed.emit(ground)


## 暴走のコマンドの数字のキー（4 か 5）を押した。暴走に入ったら true
func berserk_key(key: int) -> bool:
	return uses_model and berserk.press(key, _time)


## いま振っている連撃（暴走中は双剣）
func active_combo() -> RefCounted:
	return twin if berserk.raging() else combo


## 剣が相手に届いたとき（画面が swing_hit を受けて、届くと決めたら呼ぶ）。振りを一瞬止め、当たった所を光らせる
func confirm_hit(step: int, pos: Vector3) -> void:
	_hit_flash = 1.0
	var out: Vector3 = pos - body.global_position if is_instance_valid(body) else Vector3.UP
	out.y = 0.0
	var n: Vector3 = (out.normalized() + Vector3.UP * 0.35).normalized()
	if berserk.raging():
		var k: int = clampi(step, 0, TWIN_HITSTOP_SEC.size() - 1)
		twin.hitstop(TWIN_HITSTOP_SEC[k])
		if trail != null:
			trail.kit.impact(pos, n, TWIN_IMPACT[k])
		return
	combo.hitstop(HITSTOP_SEC[clampi(step, 0, HITSTOP_SEC.size() - 1)])
	if trail != null:
		trail.impact(pos, n, step)


## 段 step の剣が、この位置の相手に届くか（体の中心どうしの距離と向き）
func reaches(step: int, pos: Vector3) -> bool:
	if not is_instance_valid(body):
		return false
	var to: Vector3 = pos - body.global_position
	to.y = 0.0
	if to.length() > REACH:
		return false
	var fwd: Vector3 = body.global_transform.basis.x
	fwd.y = 0.0
	if berserk.raging():
		return to.normalized().dot(fwd.normalized()) > TWIN_REACH_FRONT_DOT
	if step == MechCombo.TORNADO:
		return true
	if step == MechCombo.SPIN:
		return to.normalized().dot(fwd.normalized()) > -0.2
	return to.normalized().dot(fwd.normalized()) > REACH_FRONT_DOT


## 攻撃を最初に戻す（やり直し）
func reset_combo() -> void:
	plunge_state = 0
	_knocked = false
	_knock = 0.0
	_vel_ready = false
	_down = 0.0
	_down_time = 0.0
	_getup_t = -1.0
	_react = 0.0
	combo.reset()
	twin.reset()
	berserk.reset()
	_seg = ""
	if trail != null:
		trail.emitting = false
	if trail_b != null:
		trail_b.emitting = false


## 骨の数（テスト用）
func bone_count() -> int:
	return skeleton.get_bone_count() if skeleton != null else 0


func _physics_process(delta: float) -> void:
	if not uses_model or not is_instance_valid(body) or not is_inside_tree():
		return
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var from: Vector3 = body.global_position + Vector3.UP * RAY_UP
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * RAY_LEN, StageBuilder.LAYER_STAGE)
	var hit: Dictionary = space.intersect_ray(q)
	_ground_hit = not hit.is_empty()
	if _ground_hit:
		_ground_y = (hit["position"] as Vector3).y
	# 足ごとの地面の高さ（坂や段で、足の裏を地面に合わせる）
	for k: int in 2:
		var bi: int = _bones.get("foot_L" if k == 0 else "foot_R", -1)
		_foot_adj_want[k] = 0.0
		if bi < 0 or _fallen or _air > 0.5:
			continue
		var fp: Vector3 = skeleton.global_transform * skeleton.get_bone_global_pose(bi).origin
		var fq := PhysicsRayQueryParameters3D.create(Vector3(fp.x, _foot_y + FOOT_RAY_UP, fp.z),
			Vector3(fp.x, _foot_y + FOOT_RAY_UP - FOOT_RAY_LEN, fp.z), StageBuilder.LAYER_STAGE)
		var fh: Dictionary = space.intersect_ray(fq)
		if not fh.is_empty():
			_foot_adj_want[k] = clampf(((fh["position"] as Vector3).y - _foot_y) / MODEL_SCALE, -FOOT_ADJUST_MAX, FOOT_ADJUST_MAX)
	# 加速の体重移動（物理の刻みで速さが変わるので、ここで測る）
	var fwd: Vector3 = body.global_transform.basis.x
	var fwd_speed: float = body.linear_velocity.dot(Vector3(fwd.x, 0.0, fwd.z).normalized()) if absf(fwd.y) < 0.95 else 0.0
	var acc: float = (fwd_speed - _prev_fwd_speed) / maxf(delta, 1e-4)
	_prev_fwd_speed = fwd_speed
	var want_lean: float = clampf(acc * ACCEL_LEAN, -ACCEL_LEAN_MAX, ACCEL_LEAN_MAX) * (1.0 - _air)
	_acc_lean = lerpf(_acc_lean, want_lean, 1.0 - exp(-ACCEL_RATE * delta))
	_update_plunge(delta)
	_detect_knock()


## 横の速さが急に、その向きへ変わったら吹き飛ばされたと見なす（ルールの側は速さを書き換えて吹き飛ばすので、見た目の側で見分ける）
func _detect_knock() -> void:
	var v: Vector3 = body.linear_velocity
	if _vel_ready and not boosting and plunge_state == 0:
		var dv := Vector3(v.x - _prev_vel.x, 0.0, v.z - _prev_vel.z)
		var hv := Vector3(v.x, 0.0, v.z)
		if dv.length() >= KNOCK_DV and hv.length() >= KNOCK_SPEED and dv.dot(hv) > 0.5 * dv.length() * hv.length():
			knock(dv)
	_prev_vel = v
	_vel_ready = true


## 吹き飛ばされた見た目を始める。dir は飛ぶ向き（世界の座標。水平にして使う）。振っている技は打ち切る
func knock(dir: Vector3) -> void:
	var flat := Vector3(dir.x, 0.0, dir.z)
	if flat.length_squared() < 1e-6:
		flat = -global_transform.basis.z
		flat.y = 0.0
	_knock_dir = flat.normalized() if flat.length_squared() > 1e-6 else Vector3.BACK
	_knocked = true
	_knock_t = 0.0
	_getup_t = -1.0
	if combo.playing >= 0 or combo.locked() or twin.playing >= 0 or twin.locked():
		combo.reset()
		twin.reset()
		_seg = ""
		if trail != null:
			trail.emitting = false
		if trail_b != null:
			trail_b.emitting = false


## 吹き飛んでいるか・寝ているか・起き上がっている最中か（テスト用）
func knocked() -> bool:
	return _knocked


func lying() -> bool:
	return _lying


func getting_up() -> bool:
	return _getup_t >= 0.0


## 吹き飛び・寝ている・起き上がりを進める。体が倒れているか（_fallen）は先に決めておく
func _update_reaction(delta: float) -> void:
	_knock_t += delta
	if _knocked and ((_knock_t >= KNOCK_MIN_SEC and (_air < 0.3 or _lying)) or _knock_t >= KNOCK_MAX_SEC):
		_knocked = false
	var want: float = 1.0 if _knocked else 0.0
	_knock = lerpf(_knock, want, 1.0 - exp(-(KNOCK_IN_RATE if want > _knock else KNOCK_OUT_RATE) * delta)) if delta > 0.0 else want
	if _lying:
		_down_time += delta
		_getup_t = -1.0
	else:
		if _down_time >= GETUP_MIN_DOWN:
			# 寝ていたのが起きた（ルールの起き上がりで、体がまっすぐに戻った）：手をついて起き上がる
			_getup_t = 0.0
			_getup_from = Pose.mix(_cur, MechMoves.down(), _down)
			_land_t = 99.0
		_down_time = 0.0
	_down = lerpf(_down, 1.0 if _lying else 0.0, 1.0 - exp(-DOWN_RATE * delta)) if not _lying or delta > 0.0 else 1.0
	if _getup_t >= 0.0:
		_getup_t += delta
		_down = 0.0
		if _getup_t >= GETUP_SEC:
			_getup_t = -1.0
	_react = maxf(maxf(_knock, _down), 1.0 if _getup_t >= 0.0 else 0.0)


## 吹き飛び・寝ている・起き上がりの姿勢を、ふだんの姿勢 p に重ねる
func _reaction_pose(p: Pose) -> Pose:
	if _getup_t >= 0.0:
		return MechMoves.get_up(clampf(_getup_t / GETUP_SEC, 0.0, 1.0), _getup_from)
	var out: Pose = p
	if _down > 0.001:
		out = Pose.mix(out, MechMoves.down(), _down)
	if _knock > 0.001:
		var local: Vector3 = global_transform.basis.orthonormalized().inverse() * _knock_dir
		var b: Pose = MechMoves.blown(0.5 - 0.5 * local.z).copy()
		# 横から打たれたら胴をひねる。宙で手足をばたつかせる
		b.yaw += -local.x * KNOCK_TWIST_DEG
		b.larm += Vector3(sin(_time * FLAIL_RATE), 0.0, cos(_time * FLAIL_RATE * 1.3)) * FLAIL_DEG
		b.hand.y += sin(_time * FLAIL_RATE * 0.9 + 1.0) * 0.05
		b.lfoot.y += FLAIL_FOOT * sin(_time * FLAIL_RATE * 0.8)
		b.rfoot.y += FLAIL_FOOT * sin(_time * FLAIL_RATE * 0.8 + 2.0)
		b.root = 0.0
		out = Pose.mix(out, b, _knock)
	return out


func _process(delta: float) -> void:
	if not uses_model or not is_instance_valid(body):
		return
	_time += delta
	var was_raging: bool = berserk.raging()
	berserk.update(delta)
	for ev: String in berserk.events:
		_on_berserk(ev)
		berserk_event.emit(ev)
	berserk.events.clear()
	if was_raging and not berserk.raging():
		twin.reset()
	combo.update(delta)
	twin.update(delta)
	for step: int in combo.hits:
		swing_hit.emit(step)
	combo.hits.clear()
	for step: int in twin.hits:
		swing_hit.emit(step)
	twin.hits.clear()
	var loco: Pose = _locomotion_pose(delta)
	var upper: Pose = _upper_pose(loco, delta)
	_lying = _is_lying()
	_update_reaction(delta)
	var shown: Pose = _reaction_pose(upper)
	_place(delta, shown.root)
	_gait(delta)
	_apply(shown)
	_place_half_b()
	_update_spin_fx(delta)
	if trail != null:
		if berserk.raging() and twin.playing >= 0:
			var hands: int = MechMoves.twin_active_hands(twin.playing, twin.progress())
			trail.emitting = hands & 1 != 0
			trail.strength = TWIN_TRAIL_STRENGTH[twin.playing]
			if trail_b != null:
				trail_b.emitting = hands & 2 != 0
				trail_b.strength = trail.strength
		else:
			# 両刃の剣：前後どちらの刃にも軌跡を出す
			trail.emitting = combo.playing >= 0 and MechMoves.is_active(combo.playing, combo.progress())
			trail.strength = TRAIL_STRENGTH[combo.playing] if combo.playing >= 0 else trail.strength
			if trail_b != null:
				trail_b.emitting = trail.emitting
				trail_b.strength = trail.strength
	var moving: bool = Vector2(body.linear_velocity.x, body.linear_velocity.z).length() > 2.0
	for t: ThrusterFx in _thrusters:
		var thr: float = 1.0 if boosting else (RAGE_THRUST if berserk.raging() and moving else 0.0)
		t.throttle = thr if visible else 0.0
		if boosting and not _was_boosting and visible:
			t.ignite()
	_was_boosting = boosting
	_update_heat(delta)
	_update_glow(delta)


## 写した材質のうち発光するもの（刀身を除く）を集める
func _collect_glow(toned: Dictionary) -> void:
	_glow_mats.clear()
	_glow_base.clear()
	for m: Variant in toned.values():
		var bm := m as BaseMaterial3D
		if bm == null or not bm.emission_enabled or trail._blade_mats.has(bm) or bm.resource_name == SEAM_MATERIAL:
			continue
		_glow_mats.append(bm)
		_glow_base.append(bm.emission_energy_multiplier)


## 発光を脈打たせ、ブースト・攻撃の間と当たった瞬間は強める
func _update_glow(delta: float) -> void:
	var want: float = 1.0 if boosting or combo.playing >= 0 or berserk.raging() else 0.0
	_surge = lerpf(_surge, want, 1.0 - exp(-(GLOW_RISE if want > _surge else GLOW_FALL) * delta))
	_hit_flash = maxf(0.0, _hit_flash - delta * 4.0)
	var pulse: float = 1.0 + GLOW_PULSE * sin(_time * TAU / GLOW_PERIOD)
	var k: float = pulse + GLOW_SURGE * _surge + GLOW_HIT * _hit_flash
	if berserk.state == MechBerserk.OVERHEAT:
		# 力尽きかけて、明かりがちらつきながら落ちていく
		k *= 0.55 + 0.45 * absf(sin(_time * 23.0) * sin(_time * 7.3))
	for i: int in _glow_mats.size():
		_glow_mats[i].emission_energy_multiplier = _glow_base[i] * k


## 今の発光の倍率（テスト用）
func glow_level() -> float:
	if _glow_mats.is_empty() or _glow_base[0] <= 0.0:
		return 0.0
	return _glow_mats[0].emission_energy_multiplier / _glow_base[0]


## 攻撃していないときの姿勢：構え → 速く走ると剣を腰へ下げる → ブーストで後ろへ引く
func _locomotion_pose(delta: float) -> Pose:
	var v: Vector3 = body.linear_velocity
	var flat: float = Vector2(v.x, v.z).length()
	_run = lerpf(_run, smoothstep(RUN_FROM, RUN_TO, flat) * (1.0 - _air), 1.0 - exp(-4.0 * delta))
	_boost = lerpf(_boost, 1.0 if boosting else 0.0, 1.0 - exp(-BOOST_RATE * delta))
	var p: Pose = Pose.mix(MechMoves.stance(), MechMoves.run(), _run)
	p = Pose.mix(p, MechMoves.dash(), _boost * (1.0 - _beast))
	# 暴走：獣の構え・走り（左手にも剣）
	var beast_on: bool = berserk.state == MechBerserk.ROAR or berserk.raging()
	_beast = lerpf(_beast, 1.0 if beast_on else 0.0, 1.0 - exp(-BEAST_RATE * delta))
	if _beast > 0.001:
		p = Pose.mix(p, Pose.mix(MechMoves.beast(), MechMoves.beast_run(), _run), _beast)
	return p


## 上半身の姿勢：暴走の咆哮・オーバーヒート、攻撃の段を振っている・スキ・攻撃のあと構えへ戻る
func _upper_pose(loco: Pose, delta: float) -> Pose:
	var seg: String = ""
	if plunge_state != 0:
		seg = "p%d" % plunge_state
	elif berserk.state == MechBerserk.ROAR:
		seg = "roar"
	elif berserk.state == MechBerserk.OVERHEAT:
		seg = "heat"
	elif berserk.raging() and twin.playing >= 0:
		seg = "t%d" % twin.playing
	elif not berserk.raging() and combo.playing >= 0:
		seg = "m%d" % combo.playing
	if seg != "":
		if seg != _seg:
			# 新しい区切りを始めた：今の姿勢から続ける（回転切りの後の 1 回転は 0 に戻しておく）
			_from = _cur.copy()
			_from.root = wrapf(_from.root, -180.0, 180.0)
			# 通常攻撃の段どうしは剣の回しを続ける。それ以外（暴走）に入るときは、回しを一番近い向きに直す
			if not seg.begins_with("m") or seg == "m%d" % MechCombo.TORNADO or seg == "m%d" % MechCombo.THRUST:
				_from.twirl = wrapf(_from.twirl, -180.0, 180.0)
			_seg = seg
		match seg:
			"roar":
				_cur = MechMoves.roar(berserk.roar_progress(), _from)
			"heat":
				_cur = MechMoves.overheat(berserk.overheat_progress(), _from)
			"p1":
				_cur = MechMoves.sample(MechCombo.THRUST, PLUNGE_HOLD_U, _from)
			"p2":
				var u: float = clampf(_plunge_t / PLUNGE_IMPACT_SEC, 0.0, 1.0)
				_cur = MechMoves.sample(MechCombo.THRUST, lerpf(PLUNGE_STRIKE_U.x, PLUNGE_STRIKE_U.y, u), _from)
			_:
				if seg.begins_with("t"):
					_cur = MechMoves.twin_sample(twin.playing, twin.progress(), _from)
				else:
					_cur = MechMoves.sample(combo.playing, combo.progress(), _from)
		return _cur
	_seg = ""
	if berserk.raging() and twin.locked():
		_cur = MechMoves.recover(MechMoves.twin_end_pose(MechCombo.TWIN_CROSS), loco, twin.recover_progress())
	elif combo.locked():
		_cur = MechMoves.recover(MechMoves.end_pose(combo.recover_step), loco, combo.recover_progress())
	else:
		_cur.root = wrapf(_cur.root, -180.0, 180.0)
		_cur.twirl = loco.twirl + wrapf(_cur.twirl - loco.twirl, -180.0, 180.0)
		_cur = Pose.mix(_cur, loco, 1.0 - exp(-RETURN_RATE * delta)) if delta > 0.0 else loco.copy()
	return _cur


## 体が倒れて地面の近くに寝ているか
func _is_lying() -> bool:
	var xf: Transform3D = follow.global_transform if is_instance_valid(follow) else body.global_transform
	if xf.basis.y.normalized().dot(Vector3.UP) >= FALL_DOT:
		return false
	return _ground_hit and xf.origin.y - _ground_y < body.size.length() * DOWN_NEAR


## 体の位置と向きから、見た目の置き場所を決める。立っているときは真上を向けて足を地面に置く。spin_deg は回転切りで体ごと回す角度
func _place(delta: float, spin_deg: float) -> void:
	var xf: Transform3D = follow.global_transform if is_instance_valid(follow) else body.global_transform
	var body_up: Vector3 = xf.basis.y.normalized()
	_fallen = body_up.dot(Vector3.UP) < FALL_DOT
	var up: Vector3 = body_up if _fallen else Vector3.UP.lerp(body_up, SLOPE_FOLLOW).normalized()
	var fwd: Vector3 = xf.basis.x - up * xf.basis.x.dot(up)
	if fwd.length_squared() < 1e-6:
		fwd = up.cross(Vector3.RIGHT)
	fwd = fwd.normalized()
	var bottom: float = xf.origin.y - body.size.y * 0.5
	var on_ground: bool = not _fallen and _ground_hit and bottom - _ground_y < GROUND_GAP_MAX
	var target_air: float = 0.0 if on_ground or _fallen else 1.0
	_air = target_air if delta <= 0.0 else lerpf(_air, target_air, 1.0 - exp(-8.0 * delta))
	# 着地：しばらく空中にいてから地面に着いたら、落ちた速さに合わせて沈み込む
	if not on_ground and not _fallen:
		_air_time += delta
		_fall_speed = maxf(_fall_speed, -body.linear_velocity.y)
	else:
		if _air_time > LAND_MIN_AIR and on_ground:
			_land_drop = minf(LAND_DROP_MAX, _fall_speed * LAND_DROP_PER_SPEED + 0.06)
			_land_t = 0.0
		_air_time = 0.0
		_fall_speed = 0.0
	_land_t += delta
	var pos: Vector3
	if on_ground:
		var want_y: float = _ground_y
		_foot_y = want_y if not _foot_ready or delta <= 0.0 else lerpf(_foot_y, want_y, 1.0 - exp(-FOOT_FOLLOW * delta))
		_foot_ready = true
		pos = Vector3(xf.origin.x, _foot_y, xf.origin.z)
	else:
		_foot_ready = false
		pos = xf.origin - up * (body.size.y * 0.5 + HOVER_FALLBACK)
	# 前は +z（モデルの前）、上は up。回転切りでは体ごと up のまわりに回す
	var b := Basis(up.cross(fwd), up, fwd)
	if spin_deg != 0.0:
		b = Basis(up, deg_to_rad(spin_deg)) * b
	if _lying:
		# 仰向けに寝かせる：頭は体の上が傾いた向き（真下を向いていれば鼻先の向き）、胸は真上。腰を体の中心の下に置く
		var h := Vector3(body_up.x, 0.0, body_up.z)
		if h.length_squared() < 0.04:
			h = Vector3(xf.basis.x.x, 0.0, xf.basis.x.z)
		h = h.normalized() if h.length_squared() > 1e-6 else Vector3.FORWARD
		b = Basis(h.cross(Vector3.UP), h, Vector3.UP)
		var gy: float = _ground_y if _ground_hit else xf.origin.y - body.size.y * 0.5
		pos = Vector3(xf.origin.x, gy + LIE_BACK, xf.origin.z) - h * LIE_HIP
		_down_basis = b
		_down_pos = pos
	# 吹き飛び：体の中心のまわりに、胸から飛ぶ向きへ傾ける
	if _knock > 0.001 and _knock_dir != Vector3.ZERO:
		var axis: Vector3 = Vector3.UP.cross(_knock_dir)
		if axis.length_squared() > 1e-6:
			var r := Basis(axis.normalized(), deg_to_rad(KNOCK_TILT_DEG * _knock))
			b = r * b
			pos = xf.origin + r * (pos - xf.origin)
	# 起き上がり：寝ていた向きから、足元を支点にまっすぐへ起こす
	if _getup_t >= 0.0:
		var k: float = smoothstep(GETUP_ROT.x, GETUP_ROT.y, _getup_t / GETUP_SEC)
		b = Basis(_down_basis.get_rotation_quaternion().slerp(b.get_rotation_quaternion(), k))
		pos = _down_pos.lerp(pos, k)
	global_transform = Transform3D(b, pos)


## 歩きの進み：速さ（とその場で回る速さ）に合わせて位相を進め、1周期の距離・足の前後の幅・足を上げる高さを決める
func _gait(delta: float) -> void:
	var v: Vector3 = body.linear_velocity
	var flat: float = Vector2(v.x, v.z).length()
	var yaw_rate: float = body.angular_velocity.y
	var gait_speed: float = flat + absf(yaw_rate) * TURN_STEP_RADIUS
	var cycle: float = lerpf(GAIT_MIN, GAIT_LENGTH, clampf(gait_speed / FULL_SWING_SPEED, 0.0, 1.0))
	var fwd: Vector3 = body.global_transform.basis.x
	var dir_sign: float = signf(v.dot(fwd)) if flat > 0.3 else 1.0
	_phase = fposmod(_phase + dir_sign * gait_speed / cycle * TAU * delta, TAU)
	var moving: bool = gait_speed > MOVE_MIN and _air < 0.5 and not _fallen
	_amp = lerpf(_amp, 1.0 if moving else 0.0, 1.0 - exp(-AMP_RATE * delta))
	# 地面に着いている足は、半周期で体が進む距離（1周期の半分）だけ後ろへ動く → 前後の幅は ±1周期/4
	_stride = cycle * 0.25 / MODEL_SCALE * (flat / maxf(gait_speed, 0.01))
	_lift = (clampf(LIFT_MIN + LIFT_PER_M * cycle, LIFT_MIN, LIFT_MAX) + RUN_LIFT * _run) / MODEL_SCALE
	var want_bank: float = clampf(yaw_rate * flat * BANK_PER, -BANK_MAX, BANK_MAX) * (1.0 - _air)
	_bank = lerpf(_bank, want_bank, 1.0 - exp(-ACCEL_RATE * delta))
	for k: int in 2:
		_foot_adj[k] = lerpf(_foot_adj[k], _foot_adj_want[k], 1.0 - exp(-FOOT_ADJUST_RATE * delta))


## 片足の、歩きの位相 ph での前後（x）と上がる高さ（y）。前半は地面を一定の速さで後ろへ、後半は上げながら前へ戻す。
## 走るほど、蹴った足の踵を後ろに残したまま高く跳ね上げ、膝から前へ振り出す
func _foot_cycle(ph: float) -> Vector2:
	ph = fposmod(ph, TAU)
	if ph < PI:
		return Vector2(_stride * (1.0 - 2.0 * ph / PI), 0.0)
	var w: float = (ph - PI) / PI
	# 足が一番高くなる位置：歩きは振りの真ん中、走りは RUN_LIFT_PEAK（w^k = 0.5 になる k を使う）
	var k: float = lerpf(1.0, log(0.5) / log(RUN_LIFT_PEAK), _run)
	var y: float = _lift * sin(PI * pow(w, k))
	var z: float = _stride * (-1.0 + 2.0 * smoothstep(RUN_HEEL_HOLD * _run, 1.0, w))
	return Vector2(z, y)


## 姿勢を骨に当てはめる：胴（前傾・ひねり・傾き）→ 左腕 → 右腕と剣（逆運動学）→ 脚（逆運動学）→ 翼
func _apply(p: Pose) -> void:
	var v: Vector3 = body.linear_velocity
	var flat: float = Vector2(v.x, v.z).length()
	var ground: float = 1.0 - _air
	var a: float = _amp * (1.0 - _react)
	var fl: Vector2 = _foot_cycle(_phase)
	var fr: Vector2 = _foot_cycle(_phase + PI)
	var swing: float = (fl.x - fr.x) / maxf(2.0 * _stride, 0.01)  # 左足が前で +1
	var breathe: float = sin(_time * 1.7) * 1.2 * (1.0 - a)
	if combo.locked() or twin.locked():
		breathe = sin(_time * 9.0) * 3.0  # スキ：肩で息をする
	if berserk.state == MechBerserk.OVERHEAT:
		breathe = sin(_time * 7.0) * 4.5  # 力尽きて、大きく肩で息をする
	elif berserk.raging():
		breathe += sin(_time * 13.0) * 1.5  # 荒い息
	var lean: float = p.lean + ((minf(LEAN_MAX, flat * LEAN_PER_SPEED) + _acc_lean) * ground + BOOST_LEAN * _boost) * (1.0 - _react)
	# 腰：沈み（構え・攻撃・歩きの上下・着地）と前後
	var land: float = 0.0
	if _land_t < LAND_SEC:
		var lk: float = _land_t / LAND_SEC
		land = _land_drop * (lk / 0.2 if lk < 0.2 else (1.0 - smoothstep(0.2, 1.0, lk)))
	var foot_low: float = maxf(0.0, -minf(_foot_adj[0], _foot_adj[1]))
	var bob: float = lerpf(BOB, RUN_BOB, _run) * a * (0.5 + 0.5 * cos(2.0 * _phase)) / MODEL_SCALE
	var hip: Vector3 = Vector3(p.hip.x, p.hip.y * lerpf(1.0, 0.6, a), p.hip.z * (1.0 - a)) * maxf(ground, _react)
	hip.y -= bob + land / MODEL_SCALE + foot_low
	var pelvis: int = _bones.get("pelvis", -1)
	if pelvis >= 0:
		var root_g: Transform3D = skeleton.get_bone_global_rest(skeleton.get_bone_parent(pelvis))
		skeleton.set_bone_pose_position(pelvis, root_g.affine_inverse() * (skeleton.get_bone_global_rest(pelvis).origin + hip))
	# 走るときは腰と逆へ肩をひねる（左足が前なら右肩が前）
	var loco_k: float = 0.0 if combo.playing >= 0 or combo.locked() or twin.playing >= 0 or berserk.locked() else 1.0
	var shoulder: float = RUN_SHOULDER_SWAY_DEG * a * swing * _run * loco_k
	_rot("pelvis", -lean * RUN_PELVIS_TILT * _run, p.yaw * 0.25 - HIP_SWAY_DEG * a * swing, -_bank * 0.3)
	_rot("spine", -lean * 0.45 + breathe * 0.4, p.yaw * 0.35 + shoulder * 0.4, -_bank * 0.35)
	_rot("chest", -lean * 0.45 + breathe, p.yaw * 0.4 + shoulder * 0.6, -_bank * 0.35)
	_rot("neck", lean * 0.3)
	_rot("head", lean * 0.5, -p.yaw * 0.6)
	# 左腕：脚と逆に振る
	var larm: Vector3 = p.larm
	larm.x -= lerpf(ARM_SWING_DEG, RUN_ARM_SWING_DEG, _run * loco_k) * a * swing * (1.0 - _boost)
	_rot("upper_arm_L", larm.x, 0.0, larm.y)
	_rot("forearm_L", larm.z)
	_rot("hand_L", 10.0)
	if p.twin > 0.001:
		_left_arm(p)
	# 走るときは剣を持つ右手も、左腕と逆に前後へ振る
	var rp: Pose = p
	if loco_k > 0.0 and _run * a > 0.0:
		rp = p.copy()
		rp.hand.z += RUN_HAND_SWING * swing * _run * a * (1.0 - _boost)
		rp.hand.y += RUN_HAND_SWING * 0.3 * absf(swing) * _run * a * (1.0 - _boost)
	_right_arm(rp)
	_left_grip(p.lgrip * (1.0 - berserk.split()))
	_legs(p, fl, fr, ground, a)
	# 翼：ブースト中は広げる
	# 暴走中は、獣が毛を逆立てるように大きく広げて持ち上げる
	var heat: float = berserk.heat()
	var wing: float = 14.0 * _boost * (1.0 - heat) + WING_RAGE_DEG * heat
	var lift: float = WING_RAGE_LIFT_DEG * heat
	_rot("wing_L", -lift, 0.0, wing)
	_rot("wing_R", -lift, 0.0, -wing)


## 右腕：胸の座標で書いた右手の位置と剣の向きを、今の胸の向きで読み替え、腕を伸ばして合わせる
func _right_arm(p: Pose) -> void:
	var chest: int = _bones.get("chest", -1)
	var upper: int = _bones.get("upper_arm_R", -1)
	var lower: int = _bones.get("forearm_R", -1)
	var hand: int = _bones.get("hand_R", -1)
	if chest < 0 or upper < 0 or lower < 0 or hand < 0:
		return
	var chest_delta: Transform3D = skeleton.get_bone_global_pose(chest) * skeleton.get_bone_global_rest(chest).affine_inverse()
	var cb: Basis = chest_delta.basis.orthonormalized()
	var target: Vector3 = chest_delta * (skeleton.get_bone_global_rest(upper).origin + p.hand)
	var fore: Basis = _two_bone(upper, lower, hand, target, cb * p.elbow)
	# 剣の向き（先 -z、刃 +y）から手の向きを決める
	var d: Vector3 = (cb * p.tip).normalized()
	var e: Vector3 = cb * p.edge
	e = e - d * e.dot(d)
	if e.length_squared() < 1e-6:
		e = Vector3.UP - d * d.y
	e = e.normalized()
	var sword := Basis(e.cross(-d), e, -d)
	if p.twirl != 0.0:
		sword = sword * Basis(Vector3.RIGHT, deg_to_rad(p.twirl))
	var hand_g: Basis = sword * _grip_rest.inverse() * skeleton.get_bone_global_rest(hand).basis.orthonormalized()
	skeleton.set_bone_pose_rotation(hand, (fore.inverse() * hand_g).get_rotation_quaternion())


## 左腕：左手で剣を持つ姿勢（twin）へ合わせる。右腕と同じく胸の座標の位置と剣の向きに腕を伸ばし、
## 腕を振る姿勢（larm）とは twin の度合いで混ぜる
func _left_arm(p: Pose) -> void:
	var chest: int = _bones.get("chest", -1)
	var upper: int = _bones.get("upper_arm_L", -1)
	var lower: int = _bones.get("forearm_L", -1)
	var hand: int = _bones.get("hand_L", -1)
	if chest < 0 or upper < 0 or lower < 0 or hand < 0:
		return
	var fk: Array[Quaternion] = [skeleton.get_bone_pose_rotation(upper), skeleton.get_bone_pose_rotation(lower), skeleton.get_bone_pose_rotation(hand)]
	var chest_delta: Transform3D = skeleton.get_bone_global_pose(chest) * skeleton.get_bone_global_rest(chest).affine_inverse()
	var cb: Basis = chest_delta.basis.orthonormalized()
	var target: Vector3 = chest_delta * (skeleton.get_bone_global_rest(upper).origin + p.lhand)
	var fore: Basis = _two_bone(upper, lower, hand, target, cb * p.lelbow)
	var d: Vector3 = (cb * p.ltip).normalized()
	var e: Vector3 = cb * p.ledge
	e = e - d * e.dot(d)
	if e.length_squared() < 1e-6:
		e = Vector3.UP - d * d.y
	e = e.normalized()
	var sword := Basis(e.cross(-d), e, -d)
	var hand_g: Basis = sword * _grip_rest_l.inverse() * skeleton.get_bone_global_rest(hand).basis.orthonormalized()
	skeleton.set_bone_pose_rotation(hand, (fore.inverse() * hand_g).get_rotation_quaternion())
	var k: float = clampf(p.twin, 0.0, 1.0)
	if k < 0.999:
		var bones: Array[int] = [upper, lower, hand]
		for i: int in 3:
			skeleton.set_bone_pose_rotation(bones[i], fk[i].slerp(skeleton.get_bone_pose_rotation(bones[i]), k))


## 左手で両刃の剣の後ろ側の持ち手（Grip_Point_B）を握る（構えの両手持ち）。右手で置いた剣の後ろの半分の置き場所から、
## 左手に持つときの握り（_left_offset）を逆にたどって左手の位置と向きを決め、腕を伸ばして合わせる。k は握る度合い
func _left_grip(k: float) -> void:
	if k <= 0.001 or half_b == null or weapon == null:
		return
	var socket: int = _bones.get("weapon_socket", -1)
	var upper: int = _bones.get("upper_arm_L", -1)
	var lower: int = _bones.get("forearm_L", -1)
	var hand: int = _bones.get("hand_L", -1)
	var chest: int = _bones.get("chest", -1)
	if socket < 0 or upper < 0 or lower < 0 or hand < 0 or chest < 0:
		return
	var before: Array[Quaternion] = [skeleton.get_bone_pose_rotation(upper), skeleton.get_bone_pose_rotation(lower), skeleton.get_bone_pose_rotation(hand)]
	var b_joined: Transform3D = skeleton.get_bone_global_pose(socket) * weapon.transform * _half_b_rest
	var want: Transform3D = b_joined * _left_offset.affine_inverse()
	var cb: Basis = (skeleton.get_bone_global_pose(chest) * skeleton.get_bone_global_rest(chest).affine_inverse()).basis.orthonormalized()
	var fore: Basis = _two_bone(upper, lower, hand, want.origin, cb * Vector3(1.0, -0.8, -0.2))
	skeleton.set_bone_pose_rotation(hand, (fore.inverse() * want.basis.orthonormalized()).get_rotation_quaternion())
	if k < 0.999:
		var bones: Array[int] = [upper, lower, hand]
		for i: int in 3:
			skeleton.set_bone_pose_rotation(bones[i], before[i].slerp(skeleton.get_bone_pose_rotation(bones[i]), k))


## 両刃の剣を外す・戻す：Half_A は右手の中で自分の握る位置へ滑り、Half_B は回って刃を前へ向け、外へ弧を描いて左手の握りへ飛ぶ。
## 外れる間は外れた口どうしを光の糸がつなぎ、外れ終わると刃先から光の刃が伸びる
func _place_half_b() -> void:
	if half_b == null or weapon == null:
		return
	var socket: int = _bones.get("weapon_socket", -1)
	var hand: int = _bones.get("hand_L", -1)
	if socket < 0 or hand < 0:
		return
	var s: float = berserk.split()
	half_a.position = _half_a_rest - _grip_a * smoothstep(0.0, 0.6, s)
	var sk: Transform3D = skeleton.global_transform
	var joined: Transform3D = sk * skeleton.get_bone_global_pose(socket) * weapon.transform * _half_b_rest
	var held: Transform3D = sk * skeleton.get_bone_global_pose(hand) * _left_offset
	if s <= 0.0:
		half_b.global_transform = joined
	elif s >= 1.0:
		half_b.global_transform = held
	else:
		var scale_v: Vector3 = joined.basis.get_scale()
		var q: Quaternion = joined.basis.orthonormalized().get_rotation_quaternion().slerp(held.basis.orthonormalized().get_rotation_quaternion(), s)
		var pos: Vector3 = joined.origin.lerp(held.origin, s)
		# 外れた瞬間に外（機体の左）へはじける
		var out: Vector3 = (sk.basis * Vector3.RIGHT).normalized() * SPLIT_ARC * sin(PI * s)
		half_b.global_transform = Transform3D(Basis(q).scaled_local(scale_v), pos + out)
	# 刃先から伸びる光の刃
	_ext = smoothstep(EXT_FROM, 1.0, s)
	for e: Node3D in [ext_a, ext_b]:
		if e == null:
			continue
		e.visible = _ext > 0.01
		var w: float = lerpf(0.25, 1.0, _ext)
		e.scale = Vector3(w, w, maxf(_ext, 0.001))
	for tr: BladeTrail in [trail, trail_b]:
		if tr != null:
			tr.tip_extra = EXT_LEN * _ext
	for fx in blade_fx:
		fx.level = _ext
		fx.color = RAGE_COLOR
	# 光の糸（外れた口どうし。どちらの半分も、原点が持ち手の真ん中の口）
	if _tether != null:
		var k: float = sin(PI * clampf(s, 0.0, 1.0))
		var a: Vector3 = half_a.global_position
		var b: Vector3 = half_b.global_position
		_tether.visible = k > 0.02 and s < 1.0 and a.distance_to(b) > 0.02 and visible
		if _tether.visible:
			WingBits._place_beam(_tether, a, b, TETHER_WIDTH * (0.5 + k))
			_tether_mat.set_shader_parameter("fade", k)
			_tether_mat.set_shader_parameter("length_m", a.distance_to(b))


## 光の糸と、風車回転の光の円盤を作る
func _make_spin_fx() -> void:
	_tether_mat = ShaderMaterial.new()
	_tether_mat.shader = BEAM_SHADER
	_tether_mat.set_shader_parameter("glow_color", RAGE_COLOR)
	_tether_mat.set_shader_parameter("core_color", Color(1.0, 0.85, 0.75))
	_tether_mat.set_shader_parameter("intensity", 3.0)
	var cyl := CylinderMesh.new()
	cyl.top_radius = 1.0
	cyl.bottom_radius = 1.0
	cyl.height = 1.0
	cyl.radial_segments = 8
	cyl.rings = 1
	_tether = MeshInstance3D.new()
	_tether.mesh = cyl
	_tether.material_override = _tether_mat
	_tether.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_tether.top_level = true
	_tether.visible = false
	add_child(_tether)
	_disc_mat = ShaderMaterial.new()
	_disc_mat.shader = DISC_SHADER
	var q := QuadMesh.new()
	q.size = Vector2.ONE * 2.0
	_disc = MeshInstance3D.new()
	_disc.mesh = q
	_disc.material_override = _disc_mat
	_disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_disc.top_level = true
	_disc.visible = false
	add_child(_disc)


## 風車回転：剣が回っている間、剣の回る面に光の円盤を出し、足元から周りへ砂ぼこりの風を吹かせる
func _update_spin_fx(delta: float) -> void:
	if _disc == null or weapon == null:
		return
	var on: float = 0.0
	if not berserk.raging() and combo.playing >= 0:
		var u: float = combo.progress()
		var win: Array = MechMoves.DISC_WINDOWS[combo.playing]
		var a: float = win[0]
		var b: float = win[1]
		on = smoothstep(a, a + 0.06, u) * (1.0 - smoothstep(b - 0.08, b, u))
	_disc.visible = on > 0.01 and visible
	if not _disc.visible:
		_dust_t = 0.0
		return
	var xf: Transform3D = weapon.global_transform
	var n: Vector3 = xf.basis.x.normalized()
	var r: float = _blade_reach() * xf.basis.get_scale().z
	var ref: Vector3 = Vector3.UP if absf(n.y) < 0.9 else Vector3.FORWARD
	var x: Vector3 = ref.cross(n).normalized()
	var y: Vector3 = n.cross(x)
	_disc.global_transform = Transform3D(Basis(x * r, y * r, n), xf.origin)
	_disc_mat.set_shader_parameter("alpha", on * DISC_ALPHA)
	_disc_mat.set_shader_parameter("tint", trail.kit.energy_color if trail != null else Color(0.3, 0.82, 1.0))
	_dust_t -= delta
	if _dust_t <= 0.0 and trail != null and combo.playing == MechCombo.TORNADO:
		_dust_t = DUST_EVERY
		trail.kit.dust_ring(Vector3(global_position.x, _foot_y + 0.1, global_position.z), DUST_RADIUS, 10)


## 剣の真ん中から刃先までの長さ（剣の m）
func _blade_reach() -> float:
	if trail != null and trail.blade_tip != trail.blade_base:
		return (_relative_to(weapon, half_a) * trail.blade_tip).length() if half_a != null else trail.blade_tip.length()
	return 1.5


## 暴走モードで起きたことの演出
func _on_berserk(ev: String) -> void:
	var kit = trail.kit if trail != null else null
	var chest: Vector3 = global_transform * (Vector3(0.0, 2.2, 0.2) * MODEL_SCALE)
	match ev:
		"roar":
			combo.reset()
			twin.reset()
			_seg = ""
			if bits != null and bits.state != WingBits.State.DOCKED:
				bits.recall()
			if kit != null:
				kit.flash(chest, 2.4, RAGE_COLOR, 0.35, 8.0, 1.0)
				# 咆哮の圧：空気が大きくゆがむ衝撃波が胸と足元から広がり、足元の砂を吹き飛ばす
				var feet := Vector3(global_position.x, _foot_y + 0.15, global_position.z)
				var cam: Camera3D = get_viewport().get_camera_3d()
				kit.shockwave(chest, cam.global_position - chest if cam != null else Vector3.BACK, ROAR_SHOCK, 0.7, 0.022)
				kit.shockwave(feet, Vector3.UP, ROAR_SHOCK * 1.3, 0.8, 0.018)
				kit.dust_ring(feet, DUST_RADIUS, 18)
				kit.haze(chest, 3.0, 1.2, 0.008)
				kit.light(chest, RAGE_COLOR, 6.0, 9.0, 0.6)
		"split":
			if kit != null and weapon != null:
				# 持ち手の真ん中（継ぎ目）から赤い閃光と火花
				var at: Vector3 = weapon.global_position
				kit.flash(at, 2.8, RAGE_COLOR, 0.3, 6.0, 1.0)
				kit.flash(at, 1.2, Color(1.0, 0.9, 0.8), 0.12, 8.0)
				kit.embers(at, 24, RAGE_COLOR, 1.5)
				kit.sparks(at, Vector3.UP, 48, Vector2(4.0, 12.0), RAGE_COLOR, 0.5, 180.0, 8.0, 0.04, 0.4)
				kit.ring(chest, global_transform.basis.y, 5.0, 0.45, RAGE_COLOR)
				kit.light(chest, RAGE_COLOR, 8.0, 8.0, 0.5)
		"overheat":
			if kit != null:
				kit.smoke(chest, 14, Vector2(0.8, 1.6), 1.6, Color(0.95, 0.95, 1.0))
				# 焼けた装甲から熱が噴き出す：体を包む陽炎と、下へこぼれる赤い火花
				kit.haze(chest, 4.0, MechBerserk.OVERHEAT_SEC, 0.01)
				kit.sparks(chest, Vector3.DOWN, 30, Vector2(1.0, 4.0), RAGE_COLOR, 0.8, 120.0, 9.0, 0.03, 0.25)
		"join":
			if kit != null and weapon != null:
				kit.flash(weapon.global_position, 1.4, Color(1.0, 0.6, 0.4), 0.2, 4.0)


## 暴走の赤さを、体の光・剣・軌跡・当たりの光・噴射へ付ける。オーバーヒートの間は排熱の湯気を出す
func _update_heat(delta: float) -> void:
	var k: float = berserk.heat()
	if absf(k - _heat_shown) > 0.004:
		_heat_shown = k
		for e: Array in _tint:
			var mat := e[0] as BaseMaterial3D
			var red: Color = RAGE_TEX_TINT if e[3] else RAGE_COLOR
			mat.emission = (e[1] as Color).lerp(red, k)
			if not e[3]:
				mat.albedo_color = (e[2] as Color).lerp(RAGE_ALBEDO, k)
		for tr: BladeTrail in [trail, trail_b]:
			if tr != null:
				tr.set_heat(k)
		for t: ThrusterFx in _thrusters:
			t.set_color(RAGE_COLOR, k)
		if bits != null:
			for b in bits.bits:
				if b.flame != null:
					b.flame.set_color(RAGE_COLOR, k)
	if berserk.state == MechBerserk.OVERHEAT and trail != null:
		_steam_t -= delta
		if _steam_t <= 0.0:
			_steam_t = STEAM_EVERY
			for pt: Vector3 in STEAM_POINTS:
				trail.kit.smoke(global_transform * (pt * MODEL_SCALE), 1, Vector2(0.35, 0.7), 0.9, Color(0.92, 0.94, 1.0))


## 赤くする材質を集める：発光する材質（体・関節・羽根・2枚の剣）
func _collect_tint() -> void:
	_tint.clear()
	var seen: Dictionary = {}
	for root: Node in [model, bits, half_b]:
		if root == null:
			continue
		for n: Node in root.find_children("*", "MeshInstance3D", true, false):
			var mi := n as MeshInstance3D
			if mi.mesh == null:
				continue
			for i: int in mi.mesh.get_surface_count():
				var mat := mi.get_active_material(i) as BaseMaterial3D
				if mat == null or not mat.emission_enabled or seen.has(mat):
					continue
				seen[mat] = true
				if mat.resource_name == SEAM_MATERIAL:
					mat.emission_energy_multiplier = SEAM_ENERGY
				var textured: bool = mat.emission_texture != null
				if textured and mat.emission_operator == BaseMaterial3D.EMISSION_OP_ADD:
					# 画像で光る材質（装甲の発光線）は、色を画像に掛けて赤くする（足すと装甲の全体が光ってしまう）。
					# 黒を足すのと白を掛けるのは同じ見た目なので、ふだんの見た目は変わらない
					mat.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
					mat.emission = mat.emission + Color(1.0, 1.0, 1.0, 0.0)
				_tint.append([mat, mat.emission, mat.albedo_color, textured])


## 赤くしている材質の数と、今の赤さ（テスト用）
func heat_shown() -> float:
	return _heat_shown


## 脚：足首を、立ちの位置＋構えや踏み込みの位置＋歩きの動き＋地面の高さ合わせ の所へ置く。空中では膝を抱える
func _legs(p: Pose, fl: Vector2, fr: Vector2, ground: float, a: float) -> void:
	var hold: float = 1.0 - a  # 止まっているほど、構えや攻撃の足の位置を使う
	var air: float = _air * (1.0 - _react)  # 吹き飛び・寝ている・起き上がりの間は、空中の足ではなく姿勢の足を使う
	var width: float = lerpf(FOOT_STANCE.x, lerpf(FOOT_WALK_X, FOOT_RUN_X, _run), a)
	for k: int in 2:
		var side: float = 1.0 if k == 0 else -1.0
		var lr: String = "_L" if k == 0 else "_R"
		var thigh: int = _bones.get("thigh" + lr, -1)
		var shin: int = _bones.get("shin" + lr, -1)
		var foot: int = _bones.get("foot" + lr, -1)
		if thigh < 0 or shin < 0 or foot < 0:
			continue
		var pose_off: Vector3 = p.lfoot if k == 0 else p.rfoot
		var cyc: Vector2 = fl if k == 0 else fr
		var t := Vector3(side * width, FOOT_STANCE.y, FOOT_STANCE.z) + pose_off * hold + Vector3(0.0, cyc.y, cyc.x) * a
		var air_off: Vector3 = (AIR_FOOT_L if k == 0 else AIR_FOOT_R).lerp(DASH_FOOT_L if k == 0 else DASH_FOOT_R, _boost)
		t = t.lerp(Vector3(side * FOOT_STANCE.x, FOOT_STANCE.y, FOOT_STANCE.z) + air_off, air)
		t.y += _foot_adj[k] * ground
		var shin_g: Basis = _two_bone(thigh, shin, foot, t, Vector3(side * 0.25, 0.0, 1.0))
		# 足の裏は地面と平らに。上げている間はつま先を少し下げる
		var toe: float = deg_to_rad(-25.0 * (cyc.y / maxf(_lift, 1e-3)) * a - 30.0 * air)
		var foot_g: Basis = Basis(Vector3.RIGHT, -toe) * skeleton.get_bone_global_rest(foot).basis.orthonormalized()
		skeleton.set_bone_pose_rotation(foot, (shin_g.inverse() * foot_g).get_rotation_quaternion())


## 2本の骨（上 upper・下 lower）を曲げて、その先の骨 end の付け根を target（骨格の座標）へ届かせる。
## 曲がる関節（肘・膝）は pole の向きへ張り出す。返す値は下の骨の新しい向き（骨格の座標）
func _two_bone(upper: int, lower: int, end_bone: int, target: Vector3, pole: Vector3) -> Basis:
	skeleton.set_bone_pose_rotation(upper, _rest[upper])
	skeleton.set_bone_pose_rotation(lower, _rest[lower])
	var parent_b: Basis = skeleton.get_bone_global_pose(skeleton.get_bone_parent(upper)).basis.orthonormalized()
	var u_g: Transform3D = skeleton.get_bone_global_pose(upper)
	var u_basis: Basis = u_g.basis.orthonormalized()
	var lower_local: Vector3 = skeleton.get_bone_pose_position(lower)
	var end_local: Vector3 = skeleton.get_bone_pose_position(end_bone)
	var la: float = lower_local.length()
	var lb: float = end_local.length()
	var s: Vector3 = u_g.origin
	var to_t: Vector3 = target - s
	if to_t.length_squared() < 1e-8:
		return u_basis * Basis(_rest[lower])
	var n: Vector3 = to_t.normalized()
	var c: float = clampf(to_t.length(), absf(la - lb) + 0.01, la + lb - 0.001)
	var pv: Vector3 = pole - n * pole.dot(n)
	if pv.length_squared() < 1e-6:
		pv = n.cross(Vector3.RIGHT if absf(n.x) < 0.9 else Vector3.UP)
	pv = pv.normalized()
	var cos_a: float = clampf((la * la + c * c - lb * lb) / (2.0 * la * c), -1.0, 1.0)
	var joint: Vector3 = s + n * (la * cos_a) + pv * (la * sqrt(1.0 - cos_a * cos_a))
	var reach: Vector3 = s + n * c
	var u_new: Basis = Basis(_arc((u_basis * lower_local).normalized(), (joint - s).normalized())) * u_basis
	skeleton.set_bone_pose_rotation(upper, (parent_b.inverse() * u_new).get_rotation_quaternion())
	var l_basis: Basis = u_new * Basis(_rest[lower])
	var l_new: Basis = Basis(_arc((l_basis * end_local).normalized(), (reach - joint).normalized())) * l_basis
	skeleton.set_bone_pose_rotation(lower, (u_new.inverse() * l_new).get_rotation_quaternion())
	return l_new


## a の向きを b の向きへ回す一番小さな回転
static func _arc(a: Vector3, b: Vector3) -> Quaternion:
	var dot: float = a.dot(b)
	if dot > 0.99999:
		return Quaternion.IDENTITY
	if dot < -0.99999:
		var axis: Vector3 = a.cross(Vector3.RIGHT if absf(a.x) < 0.9 else Vector3.UP).normalized()
		return Quaternion(axis, PI)
	return Quaternion(a.cross(b).normalized(), acos(clampf(dot, -1.0, 1.0)))


## 骨を、モデルの x 軸（左右）・y 軸（上）・z 軸（前）まわりに回す（度）。
## x 軸まわりは「前へ振る」を正にする（下を向いた手足が前へ出る向き。上を向いた胴は負で前へ傾く）
func _rot(bone_name: String, fwd_deg: float, yaw_deg: float = 0.0, roll_deg: float = 0.0) -> void:
	var i: int = _bones.get(bone_name, -1)
	if i < 0:
		return
	var ax: Array = _axes[i]
	var q: Quaternion = _rest[i]
	if fwd_deg != 0.0:
		q = q * Quaternion(ax[0], deg_to_rad(-fwd_deg))
	if yaw_deg != 0.0:
		q = q * Quaternion(ax[1], deg_to_rad(yaw_deg))
	if roll_deg != 0.0:
		q = q * Quaternion(ax[2], deg_to_rad(roll_deg))
	skeleton.set_bone_pose_rotation(i, q.normalized())


## 右手の取り付け口（骨 weapon_socket）に剣を付け、元の剣を隠す。剣の Grip_Point を取り付け口に合わせる
func _hold_weapon() -> void:
	var i: int = _bones.get("weapon_socket", -1)
	if i < 0:
		return
	var w: Node3D = PartModels.instantiate(WEAPON_PATH)
	if w == null:
		return
	var att := BoneAttachment3D.new()
	att.bone_name = "weapon_socket"
	att.name = "WeaponSocket"
	skeleton.add_child(att)
	att.add_child(w)
	# 待機の姿勢で、刀身の先（剣の -z）が WEAPON_DIR、刃の上側（剣の +y）が WEAPON_EDGE を向くように
	var d: Vector3 = WEAPON_DIR.normalized()
	var e: Vector3 = (WEAPON_EDGE - d * WEAPON_EDGE.dot(d)).normalized()
	var want := Transform3D(Basis(e.cross(-d), e, -d), skeleton.get_bone_global_rest(i).origin)
	var grip: Transform3D = Transform3D.IDENTITY
	var gp: Node = w.find_child("Grip_Point", true, false)
	if gp is Node3D:
		grip = _relative_to(w, gp as Node3D)
	w.transform = skeleton.get_bone_global_rest(i).affine_inverse() * want * grip.affine_inverse()
	weapon = w
	half_a = w.find_child(HALF_A, true, false) as Node3D
	half_b = w.find_child(HALF_B, true, false) as Node3D
	var hl: int = _bones.get("hand_L", -1)
	if half_a != null and half_b != null and hl >= 0:
		_half_b_rest = _relative_to(w, half_b)
		_half_a_rest = half_a.position
		var ga: Node = half_a.find_child(GRIP_A, true, false)
		_grip_a = (ga as Node3D).position if ga is Node3D else Vector3.ZERO
		ext_a = half_a.find_child(EXT_A, true, false) as Node3D
		ext_b = half_b.find_child(EXT_B, true, false) as Node3D
		for ext: Node3D in [ext_a, ext_b]:
			if ext != null:
				ext.visible = false  # 暴走で伸びる光の刃は、ふだん隠れている（最初の更新を待たずに隠す）
		# 左手の握り：片刃で右手に持った Half_A の置き場所（骨格の座標）を左右反転し、
		# Half_B（Half_A を刃の上側の軸まわりに 180 度回した形）を前の刃の形へ戻して重ねる。それを左手の骨から見た置き場所にする
		var r: Transform3D = skeleton.get_bone_global_rest(i) * w.transform * _relative_to(w, half_a) * Transform3D(Basis.IDENTITY, -_grip_a)
		var mb := Basis.from_scale(Vector3(-1.0, 1.0, 1.0))
		var mirrored := Transform3D(mb * r.basis * mb, mb * r.origin)
		_left_offset = skeleton.get_bone_global_rest(hl).affine_inverse() * mirrored * Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO)
		half_b.top_level = true
	else:
		half_b = null
	for mi: Node in model.find_children(BUILTIN_WEAPON + "*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).visible = false


## 背中の翼を、取り付け台と羽根（ビット）に替える。台は翼の骨に付けるので、ブーストで翼を広げると一緒に動く
func _add_wing_bits() -> void:
	var mounts: Array[Node3D] = []
	for side: Array in [["wing_L", 1.0], ["wing_R", -1.0]]:
		var i: int = _bones.get(side[0], -1)
		if i < 0:
			return
		var rack: Node3D = PartModels.instantiate(RACK_PATH)
		if rack == null:
			return
		var att := BoneAttachment3D.new()
		att.bone_name = side[0]
		att.name = "Rack_" + str(side[0])
		skeleton.add_child(att)
		att.add_child(rack)
		# 台はメカの座標で作ってあるので、骨の休みの位置を打ち消して置く（右は左右を反転）
		var mirror := Transform3D(Basis.from_scale(Vector3(float(side[1]), 1.0, 1.0)), Vector3.ZERO)
		rack.transform = skeleton.get_bone_global_rest(i).affine_inverse() * mirror
		for m_name: String in RACK_MOUNTS:
			var m: Node = rack.find_child(m_name, true, false)
			if m is Node3D:
				mounts.append(m as Node3D)
	bits = WingBits.new()
	bits.name = "WingBits"
	add_child(bits)
	bits.setup(mounts)
	if bits.bits.is_empty():
		bits.queue_free()
		bits = null
		return
	for mi: Node in model.find_children(BUILTIN_WINGS + "*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).visible = false


## 子孫のノードの、root から見た変形（木に入る前でも使えるように、親をたどって掛け合わせる）
static func _relative_to(root: Node3D, node: Node3D) -> Transform3D:
	var t: Transform3D = Transform3D.IDENTITY
	var n: Node = node
	while n != null and n != root:
		if n is Node3D:
			t = (n as Node3D).transform * t
		n = n.get_parent()
	return t


## 材質を写して、金属らしさを抑える（同じ材質は1度だけ写す）
func _tone_materials(node: Node, done: Dictionary) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			for i: int in mi.mesh.get_surface_count():
				var src: Material = mi.get_active_material(i)
				if src is BaseMaterial3D:
					if not done.has(src):
						var m := src.duplicate() as BaseMaterial3D
						m.metallic = minf(m.metallic, METALLIC_MAX)
						m.roughness = maxf(m.roughness, ROUGHNESS_MIN)
						done[src] = m
					mi.set_surface_override_material(i, done[src])
	for c: Node in node.get_children():
		_tone_materials(c, done)


## ブースターの噴射炎：背中のユニットの後ろに2つ（骨に付けて、体と一緒に動く。thruster_fx.gd）
func _add_flames() -> void:
	var i: int = _bones.get("backpack", -1)
	if i < 0:
		return
	var att := BoneAttachment3D.new()
	att.bone_name = "backpack"
	skeleton.add_child(att)
	var inv: Basis = skeleton.get_bone_global_rest(i).basis.orthonormalized().inverse()
	for side: float in [-1.0, 1.0]:
		var t := ThrusterFx.new()
		# モデルの座標で、背中の後ろ（-z）・少し下に、後ろ（-z）へ噴くように置く
		t.position = inv * (THRUSTER_POS * Vector3(side, 1.0, 1.0))
		t.basis = inv * Basis(Vector3.UP, PI) * Basis(Vector3.RIGHT, deg_to_rad(THRUSTER_DOWN_DEG))
		att.add_child(t)
		t.setup(THRUSTER_LENGTH, THRUSTER_RADIUS, true, true, side * 1.7)
		_thrusters.append(t)
