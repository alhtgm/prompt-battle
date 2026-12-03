# 見た目の調整値をまとめた場所（照明・色・画面効果・演出）。ゲームの計算には関わらない値だけを置く。
# 目標は薄暗く汚れた質感（企画メモ「技術構成」）。雰囲気を変えたいときはここだけ触る。
extends RefCounted

# ---- 低解像度で描いて拡大 ----
## 3Dのアリーナを何分の1の解像度で描くか（3 なら 1280x720 の画面に 427x240 で描いて拡大）
const PIXEL_SHRINK: int = 3

# ---- 画面効果（view/shaders/post_grime.gdshader） ----
## アリーナに重ねる強い効果：ざらつき、色の段数（少ないほど荒い）、ディザの強さ、周辺の暗さ、色味
const ARENA_POST: Dictionary = {
	"grain": 0.05, "levels": 16.0, "dither": 1.0, "vignette": 0.7, "tint": Color(1.0, 0.93, 0.82),
	"cell": 3.0,
}
## 画面全体（メニューを含む）に薄く重ねる効果
const SCREEN_POST: Dictionary = {
	"grain": 0.035, "levels": 64.0, "dither": 0.0, "vignette": 0.45, "tint": Color(1.0, 0.97, 0.92),
	"cell": 2.0,
}

# ---- 照明と空気 ----
const BACKGROUND := Color(0.012, 0.012, 0.014)
const AMBIENT := Color(0.32, 0.34, 0.38)
const AMBIENT_ENERGY: float = 0.5
const FOG_COLOR := Color(0.035, 0.035, 0.04)
const FOG_DENSITY: float = 0.015
## 真上から吊った裸電球のようなスポットライト
const LAMP_COLOR := Color(1.0, 0.86, 0.62)
const LAMP_ENERGY: float = 22.0
const LAMP_HEIGHT: float = 10.0
const LAMP_ANGLE_DEG: float = 70.0
## 斜めから弱く当てる冷たい光（影なし）
const FILL_COLOR := Color(0.55, 0.65, 0.85)
const FILL_ENERGY: float = 0.55
## 穴の縁を照らす赤い光
const PIT_LIGHT := Color(1.0, 0.18, 0.08)
const PIT_LIGHT_ENERGY: float = 3.0
## 壁の外に立てる松明（view/arena/torch.gd）。置く場所は四隅と各辺の真ん中（-1〜1 の割合 × 壁までの距離）
const TORCH_SPOTS: Array[Vector2] = [
	Vector2(-1, -1), Vector2(0, -1), Vector2(1, -1), Vector2(-1, 0),
	Vector2(1, 0), Vector2(-1, 1), Vector2(0, 1), Vector2(1, 1),
]
## 壁の外側へどれだけ離すか、柱の高さ
const TORCH_OUTSET: float = 0.9
const TORCH_HEIGHT: float = 2.0
## 火の色と光の色・明るさ・届く距離・減り方（明るすぎないよう、真ん中の電球より弱く、壁ぎわ数メートルだけ照らす）
const TORCH_FLAME_COLOR := Color(1.0, 0.6, 0.2)
const TORCH_LIGHT_COLOR := Color(1.0, 0.55, 0.22)
const TORCH_ENERGY: float = 6.0
const TORCH_RANGE: float = 10.0
const TORCH_ATTENUATION: float = 1.2
## 明るさの揺れの大きさ（0.2 なら ±20%）と、火の粉の数
const TORCH_FLICKER: float = 0.2
const TORCH_EMBERS: int = 6
## 床を何メートル四方のタイルに分けるか（1つの物を照らせる光は8つまでなので、
## 床を分けて、どのタイルにも近くの光だけが当たるようにする。Compatibility の制限）
const FLOOR_TILE: float = 5.0

# ---- 質感 ----
const FLOOR_COLOR := Color(0.36, 0.35, 0.33)
const WALL_COLOR := Color(0.42, 0.28, 0.18)
const PIT_RIM_COLOR := Color(0.75, 0.6, 0.12)
## 陣営の色（暗い中でも見分けられるよう、くすんだ地の色と光る目印の色）
const SIDE_BODY: Array[Color] = [Color(0.38, 0.52, 0.66), Color(0.72, 0.45, 0.26)]
const SIDE_GLOW: Array[Color] = [Color(0.35, 0.75, 1.0), Color(1.0, 0.55, 0.15)]

# ---- パーツの3Dモデル（view/arena/part_models.gd） ----
## 読み込んだモデルの大きさを機体に合わせて自動でそろえるか（false ならモデルの 1 = 1m のまま）
const MODEL_AUTO_FIT: bool = true
## フレームの一番長い辺（横から見た前後・左右）を、機体の当たり判定の直径の何倍にするか
const MODEL_FRAME_FOOTPRINT: float = 1.0
## 武器・撃つ武器・スキルのモデルの一番長い辺（m）
const MODEL_WEAPON_SIZE: float = 0.9
const MODEL_SHOOT_SIZE: float = 1.2
const MODEL_SKILL_SIZE: float = 0.6
## 荒い見た目になじませる：つやの最低値、金属らしさの最大値、陣営の色を混ぜる割合
const MODEL_ROUGHNESS_MIN: float = 0.75
const MODEL_METALLIC_MAX: float = 0.6
const MODEL_SIDE_TINT: float = 0.2
## モデルの機体の足もとに出す、陣営の色で光る輪の半径（当たり判定の半径の何倍か）
const MODEL_RING_RADIUS: float = 1.1

# ---- バリア（シールドのスキル。view/arena/shield_view.gd と view/shaders/shield.gdshader） ----
## 泡の色（紫）、縁の明るい色、表面を流れるもやの色（青み）、中を飛び交う光の筋の色
const SHIELD_COLOR := Color(0.62, 0.25, 1.0)
const SHIELD_RIM_COLOR := Color(1.0, 0.65, 1.0)
const SHIELD_WISP_COLOR := Color(0.4, 0.55, 1.0)
const SHIELD_STREAK_COLOR := Color(0.95, 0.9, 1.0)
## 中を飛び交う光の筋の数
const SHIELD_STREAKS: int = 36
## 泡の中心の高さ（包む高さの割合）と、泡の半径を包む高さの何倍以上にするか
const SHIELD_CENTER: float = 0.4
const SHIELD_SPHERE_FIT: float = 0.65
## 膜の横の半径（当たり判定の半径の何倍か）と、機体の高さに足す余り（m）
const SHIELD_RADIUS: float = 1.9
const SHIELD_HEIGHT_PAD: float = 0.7
## 展開と消滅にかける秒数、床の光の輪が広がりきる秒数
const SHIELD_OPEN_SEC: float = 0.35
const SHIELD_CLOSE_SEC: float = 0.45
const SHIELD_RING_SEC: float = 0.5
## 残り時間がこの割合を切ると、ちらついて不安定になる
const SHIELD_LOW_FRAC: float = 0.3
## 膜の明るさと、機体や床を照らす光の強さ
const SHIELD_INTENSITY: float = 1.0
const SHIELD_LIGHT_ENERGY: float = 1.2

# ---- シールド以外のスキルの見た目（view/arena/skill_fx_view.gd） ----
const BOOSTER_FLAME := Color(1.0, 0.6, 0.25)
const BOOSTER_TRAIL := Color(0.6, 0.8, 1.0)
## 噴射炎の長さ（m）
const BOOSTER_FLAME_LENGTH: float = 1.1
const OVERCLOCK_COLOR := Color(1.0, 0.2, 0.15)

# ---- 穴に落ちたときの演出（view/arena/fall_burst_view.gd）。光の柱が穴から空へ吹き上がる ----
## 光が吹き上がるまでの間（機体が沈んでいく時間）と、全体が消えるまでの秒数
const FALL_BURST_DELAY: float = 0.35
const FALL_BURST_SEC: float = 1.4
## 光の柱の高さと太さ（m）、放射状に飛ぶ光の筋の数と長さ（m）
const FALL_BURST_HEIGHT: float = 18.0
const FALL_BURST_WIDTH: float = 1.3
const FALL_BURST_STREAKS: int = 14
const FALL_BURST_STREAK_LEN: float = 6.0
## 閃光の強さと、画面を揺らす強さ
const FALL_BURST_FLASH: float = 12.0
const FALL_BURST_SHAKE: float = 1.1

# ---- 回復パック（view/arena/health_pack_view.gd） ----
## 箱の水色、十字の白、十字の縁の赤
const PACK_COLOR := Color(0.45, 0.85, 1.0)
const PACK_CROSS := Color(1.0, 1.0, 1.0)
const PACK_CROSS_EDGE := Color(0.85, 0.12, 0.1)
## 箱の大きさ（m。小と大）、浮かぶ高さ（m）、水色の光の強さ
const PACK_SIZE_SMALL: float = 0.5
const PACK_SIZE_BIG: float = 0.75
const PACK_HOVER: float = 0.9
const PACK_LIGHT: float = 1.6
## 回復した機体の演出（view/arena/heal_fx_view.gd）：緑の色、続く秒数（大は1.3倍）、周りを照らす緑の光の強さ
const HEAL_COLOR := Color(0.25, 1.0, 0.35)
const HEAL_FX_SEC: float = 1.3
const HEAL_LIGHT: float = 3.0

# ---- 火炎放射器（view/arena/flame_view.gd）と火傷で燃えている機体（view/arena/burn_fx_view.gd） ----
const FLAME_ORANGE := Color(1.0, 0.45, 0.1)
const FLAME_RED := Color(0.85, 0.08, 0.03)
## 黒い煙と、種火の青い根元
const FLAME_SMOKE := Color(0.05, 0.045, 0.04)
const FLAME_PILOT_BLUE := Color(0.3, 0.5, 1.0)
## 炎が照らす赤い光の強さと、銃口から光までの距離（m）、燃えている機体の光の強さ
const FLAME_LIGHT: float = 4.0
const FLAME_LIGHT_AHEAD: float = 2.5
const BURN_LIGHT: float = 2.2

# ---- ハープーンガン（view/arena/hook_view.gd）と効果音（view/sfx.gd） ----
const HOOK_CHAIN_COLOR := Color(0.42, 0.41, 0.4)
const HOOK_HEAD_COLOR := Color(0.5, 0.48, 0.45)
## 釣り針の先（熱で赤く光る）
const HOOK_HOT_COLOR := Color(1.0, 0.35, 0.1)
## 鎖の輪の大きさ（m）と、並べる輪の数の上限、飛んでいる間のたわみ（m）、巻き取り機の太鼓の半径（m）
const HOOK_LINK_SIZE: float = 0.16
const HOOK_MAX_LINKS: int = 110
const HOOK_SAG: float = 0.35
const HOOK_REEL_RADIUS: float = 0.14
## 引き寄せている相手の、釣り針が刺さる高さ（m）
const HOOK_TARGET_HEIGHT: float = 0.7
## 効果音の大きさ（0〜1）
const SFX_VOLUME: float = 0.8

# ---- 自爆装置（view/arena/robot_view.gd の点滅と、explosion_view.gd の大きな爆発） ----
const SELF_DESTRUCT_COLOR := Color(1.0, 0.12, 0.08)
## 点滅の速さ（1秒に何回）：導火線に火がついた直後と、自爆の直前
const SELF_DESTRUCT_BLINK_START_HZ: float = 2.0
const SELF_DESTRUCT_BLINK_END_HZ: float = 16.0
## 点滅に合わせて周りを照らす赤い光の強さ
const SELF_DESTRUCT_LIGHT: float = 3.0
## 自爆の爆発の大きさ（ふつうの爆発の何倍か）と、画面を揺らす強さ
const SELF_DESTRUCT_SIZE: float = 1.8
const SELF_DESTRUCT_SHAKE: float = 1.6

# ---- 機体が壊されたときの爆発（view/arena/explosion_view.gd） ----
const EXPLOSION_FIRE := Color(1.0, 0.55, 0.15)
const EXPLOSION_CORE := Color(1.0, 0.95, 0.75)
const EXPLOSION_SMOKE := Color(0.12, 0.11, 0.1)
## 部品が外へ飛ぶ速さ・上へ飛ぶ速さ（m/秒の範囲）、回る速さ（ラジアン/秒）
const EXPLOSION_SPEED_MIN: float = 3.0
const EXPLOSION_SPEED_MAX: float = 9.0
const EXPLOSION_UP_MIN: float = 4.0
const EXPLOSION_UP_MAX: float = 10.0
const EXPLOSION_SPIN: float = 18.0
## 部品にかかる重力、床で跳ねたときに残る勢い（上下）と、こすれて残る勢い（水平と回転）
const EXPLOSION_GRAVITY: float = 20.0
const EXPLOSION_BOUNCE: float = 0.35
const EXPLOSION_FRICTION: float = 0.6
## 火の玉の大きさ（機体の大きさの何倍か）と消えるまでの秒数、閃光の強さ
const EXPLOSION_FIREBALL_SIZE: float = 1.2
const EXPLOSION_FIREBALL_SEC: float = 0.6
const EXPLOSION_FLASH_ENERGY: float = 9.0
## 床を広がる衝撃の輪の最後の半径（m）と秒数
const EXPLOSION_RING_RADIUS: float = 5.0
const EXPLOSION_RING_SEC: float = 0.35
## 爆発で画面を揺らす強さ
const EXPLOSION_SHAKE: float = 0.9

# ---- 演出 ----
const SPARK_COLOR := Color(1.0, 0.75, 0.3)
## この量以上のダメージで画面を揺らす
const SHAKE_DAMAGE: float = 8.0
const SHAKE_AMOUNT: float = 0.35
const SHAKE_DECAY: float = 6.0

# ---- 機体の身ぶり（view/arena/motion_fx_view.gd） ----
## 加速・ブレーキで前後に傾く量（ラジアン / (m/秒²)）といちばん大きい傾き、曲がって外へ傾く量（ラジアン / (ラジアン/秒 × m/秒)）
const MOTION_PITCH_PER_ACCEL: float = 0.012
const MOTION_PITCH_MAX: float = 0.2
const MOTION_ROLL_PER_TURN: float = 0.025
const MOTION_ROLL_MAX: float = 0.18
## 傾きのなめらかさ（大きいほどすぐ傾く）
const MOTION_SMOOTH: float = 8.0
## 走っているときの上下の揺れ：速さ（1秒あたり）と大きさ（m）。脚のある機体は大きく揺れる
const MOTION_BOB_HZ: float = 9.0
const MOTION_BOB_AMP: float = 0.03
const MOTION_BOB_LEGS: float = 0.09
## 車輪の回る量（ラジアン / m）、脚の振れる角度（ラジアン）と一歩の長さ（m）
const WHEEL_SPIN_PER_M: float = 3.2
const LEG_SWING: float = 0.45
const LEG_STRIDE_M: float = 1.6
## 土ぼこり：この速さ（m/秒）より速いと出す。数と色
const DUST_SPEED: float = 2.5
const DUST_AMOUNT: int = 36
const DUST_COLOR := Color(0.42, 0.37, 0.3)
const EXHAUST_COLOR := Color(0.16, 0.15, 0.14)
## ライト：色・明るさ・届く距離・広がる角度（度）・下へ向ける量・高さ（車体の高さの割合）・レンズの半径
const HEADLIGHT_COLOR := Color(1.0, 0.9, 0.68)
const HEADLIGHT_ENERGY: float = 2.5
const HEADLIGHT_RANGE: float = 8.0
const HEADLIGHT_ANGLE_DEG: float = 32.0
const HEADLIGHT_TILT: float = 0.3
const HEADLIGHT_HEIGHT: float = 0.55
const HEADLIGHT_LENS: float = 0.07
## 傷んだときの煙：HPの割合がこれを切ると灰色の煙、さらに切ると黒煙と火花
const DAMAGE_SMOKE_HALF: float = 0.5
const DAMAGE_SMOKE_LOW: float = 0.25
const DAMAGE_SMOKE_GRAY := Color(0.4, 0.4, 0.4)
const DAMAGE_SMOKE_BLACK := Color(0.05, 0.05, 0.05)

# ---- 試合の演出（view/arena/battle_director.gd） ----
## カメラの画角（ふだん）
const CAMERA_FOV: float = 55.0
## 強い一撃でカメラを押し込む：近づく割合・画角を狭める度数・揺れの強さ・戻る速さ（1秒あたり）
const PUNCH_ZOOM: float = 0.12
const PUNCH_FOV: float = 7.0
const PUNCH_SHAKE: float = 0.25
const PUNCH_DECAY: float = 4.0
## 決着で負けた機体へ寄るカメラ：いちばん近づく割合と、移る速さ（1秒あたり）
const CINE_ZOOM_MAX: float = 0.5
const CINE_CAMERA_SPEED: float = 1.6
## 試合の始まり：名札が入る秒数、READY が出る時刻、FIGHT! が出る時刻、試合が動き出す時刻、全部が消える時刻
const INTRO_SLIDE_SEC: float = 0.35
## 画面ができたとき、試合がこの秒数より進んでいなければ始まりの演出を出す
const INTRO_MAX_START_SEC: float = 0.5
const INTRO_READY_AT: float = 0.95
const INTRO_FIGHT_AT: float = 1.55
const INTRO_GO_AT: float = 1.6
const INTRO_END_AT: float = 2.3
## ヒットストップ：小さい一撃・大きい一撃とみなすダメージ、止める秒数（実時間）、止めている間の時間の倍率
const HITSTOP_DAMAGE: float = 7.0
const HITSTOP_BIG_DAMAGE: float = 12.0
const HITSTOP_SEC: float = 0.055
const HITSTOP_BIG_SEC: float = 0.11
const HITSTOP_SCALE: float = 0.04
## ダメージの数字：続けて受けたダメージをまとめる秒数、浮かぶ秒数・高さ（画面の点）、大きい数字とみなす量
const DMG_POOL_SEC: float = 0.3
const DMG_POP_SEC: float = 0.9
const DMG_RISE: float = 46.0
const DMG_BIG: float = 12.0
const DMG_COLOR := Color(1.0, 0.86, 0.35)
const DMG_BIG_COLOR := Color(1.0, 0.36, 0.2)
const HEAL_NUMBER_COLOR := Color(0.45, 1.0, 0.55)
## 掛け声（BACKSTAB! など）：出ている秒数、同じ機体で次を出すまでの秒数、色
const CALLOUT_SEC: float = 1.0
const CALLOUT_GAP_SEC: float = 0.6
const CALLOUT_COLOR := Color(1.0, 0.78, 0.25)
const CALLOUT_HOT := Color(1.0, 0.35, 0.18)
const CALLOUT_COOL := Color(0.45, 0.9, 1.0)
## 決着：ゆっくりにする倍率と秒数（実時間）、上下の黒帯の太さ（画面の高さの割合）、看板を出す時刻
const KO_SLOWMO_SCALE: float = 0.18
const KO_SLOWMO_SEC: float = 1.5
const KO_BAR: float = 0.11
const KO_BANNER_AT: float = 0.15
## 白く光る画面の濃さ
const FLASH_ALPHA: float = 0.75

# ---- 撃つ武器の弾（view/arena/shot_fx.gd） ----
## 弾の高さ（床から）
const SHOT_HEIGHT: float = 0.9
## ロケットの見た目にする武器（パーツID）。ほかの撃つ武器は曳光弾
const ROCKET_WEAPONS: Array[String] = ["weapon_rocket"]
## 曳光弾：太さ、明るい芯の長さ、後ろへ伸びる薄い尾の長さと濃さ、色（低い解像度でも1画素以上に見える太さ）
const TRACER_WIDTH: float = 0.09
const TRACER_LENGTH: float = 0.8
const TRACER_TAIL_LENGTH: float = 1.4
const TRACER_TAIL_ALPHA: float = 0.35
const TRACER_COLOR := Color(1.0, 0.85, 0.45)
## 銃口の光：色、大きさ（半径）、消えるまでの秒数
const MUZZLE_COLOR := Color(1.0, 0.92, 0.7)
const MUZZLE_SIZE: float = 0.22
const MUZZLE_LIFE: float = 0.07
## 機関銃の弾が当たった所：火花の数・消えるまでの秒数・速さ・散らばる角度、光の大きさ
const BULLET_SPARK_AMOUNT: int = 14
const BULLET_SPARK_LIFE: float = 0.4
const BULLET_SPARK_SPEED: float = 7.0
const BULLET_SPARK_SPREAD_DEG: float = 40.0
const BULLET_HIT_FLASH_SIZE: float = 0.28
## 当たったかの見分け：最後に見た位置から何秒前までの道のりを見るか、機体の半径に足すゆとり、壁までの距離のゆとり
const SHOT_HIT_LOOKBACK_SEC: float = 0.08
const SHOT_HIT_MARGIN: float = 0.35
const SHOT_WALL_MARGIN: float = 0.8
## ロケット：太さ（半径）・長さ、筒と先の色、噴射炎の長さ・色・伸び縮み（±の割合）
const ROCKET_RADIUS: float = 0.14
const ROCKET_LENGTH: float = 0.85
const ROCKET_BODY_COLOR := Color(0.42, 0.43, 0.4)
const ROCKET_NOSE_COLOR := Color(0.7, 0.16, 0.1)
const ROCKET_FLAME_LENGTH: float = 0.75
const ROCKET_FLAME_COLOR := Color(1.0, 0.6, 0.2)
const ROCKET_FLAME_FLICKER: float = 0.25
## ロケットの煙の尾：出し続ける煙の数・消えるまでの秒数。煙の色
const ROCKET_TRAIL_AMOUNT: int = 50
const ROCKET_TRAIL_LIFE: float = 1.0
const SHOT_SMOKE_COLOR := Color(0.2, 0.19, 0.18)
## ロケットを撃った瞬間：光の大きさ・秒数、煙のひと吹きの数
const ROCKET_MUZZLE_SIZE: float = 0.45
const ROCKET_MUZZLE_LIFE: float = 0.14
const ROCKET_MUZZLE_SMOKE: int = 8
## ロケットの爆発：火の玉の大きさ（半径）・秒数・色、火花の数、煙の数（火の玉と光は機体に隠れないよう手前に重ねて描く）
const ROCKET_BLAST_SIZE: float = 1.3
const ROCKET_BLAST_LIFE: float = 0.5
const ROCKET_FIRE_COLOR := Color(1.0, 0.5, 0.15)
## 爆発の芯の色（火の玉の内側に重ねる明るい黄色）
const ROCKET_CORE_COLOR := Color(1.0, 0.85, 0.45)
const ROCKET_BLAST_SPARKS: int = 36
const ROCKET_BLAST_SMOKE: int = 16

# ---- 文字と板（画面の作り） ----
const UI_BG := Color(0.06, 0.06, 0.065)
const UI_PANEL := Color(0.09, 0.085, 0.08, 0.88)
const UI_BORDER := Color(0.42, 0.34, 0.2)
const UI_TEXT := Color(0.88, 0.85, 0.78)
const UI_ACCENT := Color(0.95, 0.72, 0.3)

# ---- フォント ----
## 全画面の文字（project.godot の gui/theme/custom_font と同じもの）
const UI_FONT_PATH: String = "res://assets/fonts/DotGothic16-Regular.ttf"
## タイトルの文字と、最初の画面のメニュー
const TITLE_FONT_PATH: String = "res://assets/fonts/3270-Regular.ttf"

# ---- 画面下部のキーガイド（view/key_guide.gd） ----
## 文字の大きさ、項目の間、説明の文字の色、キーの札の下地と枠
const KEY_GUIDE_FONT: int = 14
const KEY_GUIDE_GAP: int = 22
const KEY_GUIDE_TEXT := Color(0.62, 0.6, 0.55)
const KEY_GUIDE_CAP_BG := Color(0.1, 0.09, 0.08)
const KEY_GUIDE_CAP_BORDER := Color(0.42, 0.34, 0.2)

# ---- 組み立て画面のプロンプト欄（端末のコマンド入力風） ----
## 欄の下地と枠、先頭の「操縦士> 」の色、打った文字の色、カーソルの色と点滅の間隔（秒）
const TERM_BG := Color(0.02, 0.025, 0.02)
const TERM_BORDER := Color(0.42, 0.34, 0.2)
const TERM_BORDER_FOCUS := Color(0.95, 0.72, 0.3)
const TERM_PROMPT := Color(0.95, 0.72, 0.3)
const TERM_TEXT := Color(0.88, 0.85, 0.78)
const TERM_CARET := Color(0.95, 0.72, 0.3)
const TERM_BLINK_SEC: float = 0.5
const TERM_FONT: int = 18
## 「操縦士> 」を、入力の1行目の文字の高さにそろえるための下げ幅（px）
const TERM_HEAD_DROP: int = 2

# ---- 出撃ボタン（view/garage/sortie_button.gd）：黄と黒の警告ストライプ ----
const HAZARD_YELLOW := Color(0.98, 0.78, 0.1)
const HAZARD_BLACK := Color(0.06, 0.05, 0.04)
## 縞1本の太さ（絵の点の数）
const HAZARD_STRIPE_PX: int = 8
const SORTIE_SIZE := Vector2(200, 52)
const SORTIE_FONT: int = 26
const SORTIE_TEXT := Color(1.0, 0.98, 0.92)
const SORTIE_OUTLINE: int = 10
## 合わせたとき・押したときの明るさ（1.0 が基準）
const SORTIE_HOVER_LIGHT: float = 1.15
const SORTIE_PRESSED_LIGHT: float = 0.75

# ---- タイトル画面（view/title/） ----
## タイトルの文字の色（鈍い金色）と、くすんだ影
const TITLE_COLOR := Color(0.93, 0.68, 0.24)
const TITLE_SHADOW := Color(0.12, 0.05, 0.02, 0.85)
## タイトルの文字がときどき瞬く（古い看板のような）間隔の秒数と、暗くなる量
const TITLE_FLICKER_PERIOD: float = 7.0
const TITLE_FLICKER_DIM: float = 0.45
## 機体を置いたショールーム（タイトル）。カメラの位置・見る点・画角。
## カメラと見る点を機体より左（x が負）にずらすと、機体は画面の右に寄る（左はメニューの場所）
const TITLE_STAGE: Dictionary = {
	"camera": Vector3(-2.4, 2.6, 8.0), "target": Vector3(-2.4, 0.5, 0), "fov": 42.0,
	"spin_deg_per_sec": 30.0, "floor": true,
}

# ---- パーツの吹き出し（view/draft/part_tooltip.gd） ----
## 武器とスキルの見本を載せる台の機体（フレームの型のID）と、その地の色
const PREVIEW_BASE_FRAME: String = "frame_standard"
const PREVIEW_BASE_COLOR := Color(0.2, 0.2, 0.21)
## 見本のカメラ（機体を真ん中に大きく映す）
const PREVIEW_STAGE: Dictionary = {
	"camera": Vector3(0, 2.4, 4.4), "target": Vector3(0, 0.55, 0), "fov": 40.0,
	"spin_deg_per_sec": 40.0, "floor": false,
}
## 見本の大きさ（画面上の点）と、何分の1の解像度で描くか
const PREVIEW_SIZE := Vector2(300, 170)
const PREVIEW_SHRINK: int = 2
# ---- パーツ選び（view/draft/part_carousel.gd・build_preview.gd） ----
## 真ん中のカードの大きさ、両脇のカードの縮み具合と真ん中からのずれ（点）、暗さ
const DRAFT_CARD_SIZE := Vector2(300, 150)
## 組み立て画面の段のカード（段が多くても1画面に収まるよう、パーツ選びより小さくする）と見出しの文字の大きさ
const GARAGE_CARD_SIZE := Vector2(260, 112)
const GARAGE_HEADER_FONT: int = 18
## 組み立て画面の下の帯に、付けたパーツの詳しい性能を横に何個並べるか
const GARAGE_DETAIL_COLUMNS: int = 4
## 下の帯の説明文の行の間（負の値で詰める。DotGothic16 の 14px は1行 24px あり、そのままだと長い説明で画面からはみ出す）
const GARAGE_DETAIL_LINE_SPACING: int = -4
## 下の帯の説明文を何行まで出すか（超えた分は「…」にし、全文はマウスを乗せると出る。火炎放射器のような長い説明でも1画面に収めるため）
const GARAGE_DETAIL_DESC_MAX_LINES: int = 4
const DRAFT_SIDE_SCALE: float = 0.8
const DRAFT_SIDE_OFFSET: float = 210.0
const DRAFT_SIDE_DIM: float = 0.45
## カードを送るときに滑らせる秒数
const DRAFT_SLIDE_SEC: float = 0.18
## 種類の段を開く・閉じるのにかける秒数
const DRAFT_EXPAND_SEC: float = 0.22
## ◀▶の色と、ボタンの幅
const DRAFT_ARROW_COLOR := Color(0.75, 0.36, 0.05)
const DRAFT_ARROW_WIDTH: float = 44.0
## 右側の組んだ機体の見本：大きさ（点）・何分の1で描くか・カメラ
const DRAFT_PREVIEW_SIZE := Vector2(480, 180)
const DRAFT_PREVIEW_SHRINK: int = 2
const DRAFT_PREVIEW_STAGE: Dictionary = {
	"camera": Vector3(0, 2.0, 4.6), "target": Vector3(0, 0.55, 0), "fov": 38.0,
	"spin_deg_per_sec": 30.0, "floor": true,
}

## パーツの種類ごとの目印の色（カードの帯と吹き出しの札）
const KIND_COLORS: Dictionary = {
	"frame": Color(0.62, 0.66, 0.7), "weapon": Color(0.95, 0.45, 0.28), "skill": Color(0.35, 0.85, 0.95),
}

# ---- ラウンド結果（view/results/round_result_screen.gd） ----
## 勝ち負けのスタンプの色と、押したあとの傾き（度）・最初の大きさ・押し込む秒数。
## まっすぐ押し込み、少し置いてから傾く（STAMP_TILT_DELAY 秒待って、STAMP_TILT_SEC 秒で傾く）
const STAMP_WIN := Color(0.95, 0.72, 0.3)
const STAMP_LOSE := Color(0.92, 0.32, 0.25)
const STAMP_DRAW := Color(0.7, 0.68, 0.62)
const STAMP_TILT_DEG: float = -8.0
const STAMP_START_SCALE: float = 2.4
const STAMP_SEC: float = 0.25
const STAMP_TILT_DELAY: float = 0.15
const STAMP_TILT_SEC: float = 0.18
## WIN のスタンプの押したあとの動き："bounce"（弾む）か "shine"（光る）。見比べて決める
const WIN_STAMP_STYLE: String = "bounce"
## 弾む：ふくらむ大きさ（1回目。2回目からは小さくなる）、1回の秒数、回数
const STAMP_BOUNCE_SCALE: float = 1.15
const STAMP_BOUNCE_SEC: float = 0.13
const STAMP_BOUNCE_COUNT: int = 2
## 光る：光の筋が走る秒数と、パッと光る明るさ（1 より大きいほど白っぽく光る）
const STAMP_SHINE_SEC: float = 0.45
const STAMP_FLASH: float = 1.8
## 体力バー：減った分を赤く残す時間、縮む秒数、バーごとにずらす秒数
const HP_BAR_HOLD_SEC: float = 0.6
const HP_BAR_DRAIN_SEC: float = 0.8
const HP_BAR_STAGGER_SEC: float = 0.08
const HP_BAR_FILL := Color(0.78, 0.6, 0.28)
const HP_BAR_FILL_ME := Color(0.95, 0.75, 0.3)
const HP_BAR_LOST := Color(0.9, 0.25, 0.2)
const HP_BAR_BACK := Color(0.05, 0.05, 0.05)
const HP_BAR_OUT := Color(0.3, 0.29, 0.27)

# ---- バトル中のHPバー（view/arena/battle_hp_bar.gd） ----
## 大きさ（点）
const BATTLE_HP_SIZE := Vector2(340, 26)
## 削られた直後に白く光る秒数、赤い部分を残す秒数、赤い部分が満タン分を縮むのにかかる秒数
const BATTLE_HP_FLASH_SEC: float = 0.08
const BATTLE_HP_LAG_HOLD_SEC: float = 0.45
const BATTLE_HP_LAG_DRAIN_SEC: float = 1.2
## 揺れの最大の強さ（点）と、最大から止まるまでの秒数
const BATTLE_HP_SHAKE_MAX: float = 7.0
const BATTLE_HP_SHAKE_SEC: float = 0.35
## 残りがこの割合を切ると赤く脈打つ（1秒に何回）
const BATTLE_HP_LOW: float = 0.3
const BATTLE_HP_LOW_PULSE_HZ: float = 2.5
## 減った・増えた数を飛ばす秒数と文字の大きさ
const BATTLE_HP_POP_SEC: float = 0.9
const BATTLE_HP_POP_FONT: int = 20
const BATTLE_HP_LOST := Color(0.95, 0.22, 0.16)
const BATTLE_HP_HEAL := Color(0.45, 0.95, 0.45)
## 減った数の色（赤い部分の上に重ねても読めるよう明るくする）
const BATTLE_HP_POP_DAMAGE := Color(1.0, 0.96, 0.88)
## バトル画面の上の見出しの幅（左右の機体の板にかぶらない幅）
const BATTLE_HEADER_WIDTH: float = 480.0
## 自分の試合が終わったときの「FINISH」：文字の大きさと色、押し込む前の大きさ（倍）、押し込む・見せておく・消える秒数
const FINISH_FONT: int = 140
const FINISH_COLOR := Color(1.0, 0.82, 0.35)
const FINISH_START_SCALE: float = 3.0
const FINISH_SLAM_SEC: float = 0.3
const FINISH_HOLD_SEC: float = 1.6
const FINISH_FADE_SEC: float = 0.5

# ---- パーク選び（view/draft/perk_card.gd） ----
## パークの種類ごとの色。種類は効果の対象の先頭で決める（frame / weapon / skill / build は機体、prompt はプロンプト、pilot は操縦士）
const PERK_GROUP_COLORS: Dictionary = {
	"machine": Color(0.62, 0.66, 0.7), "prompt": Color(0.75, 0.55, 0.95), "pilot": Color(0.45, 0.85, 0.5),
}
const PERK_CARD_SIZE := Vector2(300, 250)
## 配られたパーツを1枚ずつ画面の中央に大きく見せてから、下の列の場所へ縮めて送る（view/draft/loot_screen.gd）
## 中央での大きさ（倍）、現れる・見せておく・列へ飛ぶ時間（秒）、後ろを暗くする濃さ
const LOOT_SHOW_SCALE: float = 1.8
const LOOT_POP_SEC: float = 0.25
const LOOT_HOLD_SEC: float = 0.5
const LOOT_FLY_SEC: float = 0.3
const LOOT_DIM_ALPHA: float = 0.6
## 残り時間の導火線（view/fuse_bar.gd）。この秒数を切ったら、先端が赤くなり、火花が増え、縄が震える
const FUSE_WARN_SEC: float = 5.0
## 縄の太さ（点）、縄の地の色と縞の色、焦げ跡の色
const FUSE_HEIGHT: float = 10.0
const FUSE_ROPE := Color(0.62, 0.48, 0.3)
const FUSE_ROPE_STRIPE := Color(0.4, 0.29, 0.17)
const FUSE_BURNT := Color(0.22, 0.18, 0.15)
## 先端の火の色（ふだん・残りわずか）と光の大きさ、火花の数、震えの大きさ（点）
const FUSE_TIP := Color(1.0, 0.62, 0.2)
const FUSE_TIP_WARN := Color(1.0, 0.3, 0.18)
const FUSE_GLOW_RADIUS: float = 11.0
const FUSE_SPARK_AMOUNT: int = 14
const FUSE_SHAKE_PX: float = 1.6

# ---- 最終順位の表彰台（view/results/final_screen.gd） ----
## 台の位置（x）と高さ（1位・2位・3位の順）
const PODIUM_X: Array[float] = [0.0, -3.7, 3.7]
const PODIUM_HEIGHT: Array[float] = [1.5, 1.0, 0.6]
const PODIUM_COLOR := Color(0.32, 0.27, 0.2)
const PODIUM_STAGE: Dictionary = {
	"camera": Vector3(0, 4.6, 11.0), "target": Vector3(0, 2.1, 0), "fov": 42.0,
	"spin_deg_per_sec": 30.0, "floor": true, "turntable": false,
}
## 順位が分からない（通信対戦で相手の機体が届かない）ときの機体の色
const PODIUM_UNKNOWN_BODY := Color(0.18, 0.18, 0.19)

# ---- 開発用のカメラ（view/arena/arena_view.gd、操作は view/arena/battle_screen.gd） ----
## 見下ろす角度の範囲（度）、見る点からの距離の範囲、見る点をアリーナの外へ出せる幅
const DEV_CAM_PITCH_MIN_DEG: float = 8.0
const DEV_CAM_PITCH_MAX_DEG: float = 85.0
const DEV_CAM_DIST_MIN: float = 3.0
const DEV_CAM_DIST_MAX: float = 45.0
const DEV_CAM_PAN_MARGIN: float = 6.0
## 操作の効き：マウス1点あたりの回る角度（ラジアン）と動く距離（見る点からの距離に比例）、ホイール1回の近づき方、WASD の速さ（毎秒、距離に比例）
const DEV_CAM_ORBIT_PER_PX: float = 0.006
const DEV_CAM_PAN_PER_PX: float = 0.0016
const DEV_CAM_ZOOM_STEP: float = 0.88
const DEV_CAM_KEY_PAN: float = 0.9

# ---- 出撃のシャッター（view/shutter.gd と view/shaders/shutter.gdshader、動かすのは view/main.gd） ----
# 動きの時間（合計はこの値どおり）
## 閉じる秒数（重く加速しながら一気に落ちる。跳ねない）
const SHUTTER_CLOSE_SEC: float = 0.55
## 閉じきったときの重い揺れ：秒数と、下へ沈む深さ（点）。沈んで戻る1回だけ（時間の関数で、乱数は使わない）
const SHUTTER_SHAKE_SEC: float = 0.3
const SHUTTER_SINK_PX: float = 7.0
## 閉じきって揺れが収まってから、開き始めるまで閉じたままでいる秒数（1人用。通信対戦は開始の時刻に合わせて開くので、
## data/rules.json の online.battle_start_delay_sec から閉じる・揺れ・開くの時間を引いた分だけ閉じている）
const SHUTTER_CLOSED_HOLD_SEC: float = 0.6
## 開く秒数。最初の SHUTTER_OPEN_ACCEL_RATIO（開く時間の割合）は重そうに加速し、そのあとは一定の速さで巻き上げる
const SHUTTER_OPEN_SEC: float = 0.7
const SHUTTER_OPEN_ACCEL_RATIO: float = 0.3
## 通信対戦で開始に間に合わないとき、閉じる・開くを速める倍率の上限
const SHUTTER_MAX_SPEED: float = 8.0
## 1フレームで進める動きの上限（秒）。画面の作り直しなどで1フレームが長くなっても、動きを飛ばさない
const SHUTTER_MAX_STEP_SEC: float = 1.0 / 30.0

# 板金（すべて低い解像度で描く。点の大きさは PIXEL_SHRINK）
## 地の鉄の色（くすんだ灰色）。全体の暗さはここと光の強さで決まる
const SHUTTER_STEEL := Color(0.17, 0.168, 0.16)
## 板1枚の高さの基準（点）と、板ごとの不ぞろいの幅（基準に対する割合）。幅は板の番号から決まる式で作る
const SHUTTER_SLAT_PX: float = 36.0
const SHUTTER_SLAT_VARY: float = 0.22
## 継ぎ目の溝の深さ（点）と暗さ（0〜1。1で真っ黒）、各板の上の縁のハイライトの強さ、板の下へ向かう陰り
const SHUTTER_GAP_PX: float = 4.0
const SHUTTER_GAP_DARK: float = 0.9
const SHUTTER_HIGHLIGHT: float = 0.35
const SHUTTER_SLAT_SHADE: float = 0.35
## 色むらの強さ（大きめのノイズ）
const SHUTTER_MOTTLE: float = 0.35
## 錆：色、強さ、出始めるしきい値（小さいほど広い）、板の下の縁から溜まる距離（点）
const SHUTTER_RUST := Color(0.3, 0.13, 0.06)
const SHUTTER_RUST_STRENGTH: float = 0.55
const SHUTTER_RUST_THRESHOLD: float = 0.76
const SHUTTER_RUST_EDGE_PX: float = 10.0
## こすれ傷（横に伸びた細い模様）：出るしきい値と明るさ
const SHUTTER_SCRATCH_THRESHOLD: float = 0.7
const SHUTTER_SCRATCH: float = 0.12
## 油じみ（暗い斑点）：出るしきい値（大きいほど少ない）と暗さ
const SHUTTER_OIL_THRESHOLD: float = 0.68
const SHUTTER_OIL_DARK: float = 0.55
## へこんだ板：[板の番号（下から 0）, 横の中心（画面幅の割合）, 広がり（画面幅の割合）, 強さ]
const SHUTTER_DENTS: Array = [[4, 0.3, 0.09, 1.0], [13, 0.77, 0.06, 0.75]]
## 継ぎ当ての板：[下の板の番号, 上の板の番号, 左端, 右端（画面幅の割合）]。色と四隅のリベットの大きさ（点）
const SHUTTER_PATCHES: Array = [[8, 9, 0.55, 0.69], [16, 16, 0.1, 0.21]]
const SHUTTER_PATCH_TINT := Color(1.6, 1.68, 1.78)
## へこみの陰影の強さと、継ぎ目の歪み（点）
const SHUTTER_DENT_SHADE: float = 3.2
const SHUTTER_DENT_WARP_PX: float = 5.0
const SHUTTER_RIVET_PX: float = 3.0

# 下枠（錆びた角材）と古びた警告の縞
## 下枠の高さ（点）と鉄の色
const SHUTTER_FRAME_PX: float = 48.0
const SHUTTER_FRAME_STEEL := Color(0.12, 0.105, 0.095)
## 縞の幅（点）、2色（黄色はくすんだ黄土色。UI_BORDER くらいの明るさで、UI_ACCENT より目立たない）、境目のかすれ（点）
const SHUTTER_STRIPE_PX: float = 26.0
const SHUTTER_STRIPE_A := Color(0.4, 0.31, 0.14)
const SHUTTER_STRIPE_B := Color(0.055, 0.05, 0.045)
const SHUTTER_STRIPE_FRAY_PX: float = 6.0
## 塗装のはげ：出るしきい値（小さいほど多くはげる）
const SHUTTER_PEEL_THRESHOLD: float = 0.6

# 光（上から電球1つ）
## 上の端・下の端の明るさ（倍）、左右の端の暗さ（0〜1）
const SHUTTER_LIGHT_TOP: float = 1.15
const SHUTTER_LIGHT_BOTTOM: float = 0.6
const SHUTTER_LIGHT_SIDE: float = 0.5

## シャッターにだけかけるざらつきとディザ（post_grime.gdshader と同じ計算。画面全体の SCREEN_POST より強く、ARENA_POST くらい）
const SHUTTER_POST: Dictionary = {
	"grain": 0.05, "levels": 16.0, "dither": 1.0, "tint": Color(1.0, 0.93, 0.82),
}
## 跳ねたり沈んだりしても上が空かないよう、上にはみ出して描く高さ（点）
const SHUTTER_OVERDRAW_PX: float = 24.0

# 閉じきったときのほこり（粒の位置と動きは番号から決まる式で作る）
## 粒の数、消えるまでの秒数、横へ広がる速さと上へ舞う速さ（点/秒）、勢いの落ち方、濃さ、色
const SHUTTER_DUST_COUNT: int = 36
const SHUTTER_DUST_SEC: float = 1.4
const SHUTTER_DUST_SPREAD: float = 260.0
const SHUTTER_DUST_RISE: float = 70.0
const SHUTTER_DUST_DRAG: float = 2.6
const SHUTTER_DUST_ALPHA: float = 0.45
const SHUTTER_DUST := Color(0.46, 0.44, 0.4)

## 待っている間の文字の大きさ
const SHUTTER_MESSAGE_FONT: int = 26
