# 本編（ひとり用の6人戦）のバトルを3D物理で作る役（docs/design-3d.md「本編への組み込み」）。
# 試合の進行役（core/match_session.gd）の battle_backend に渡すと、ラウンドごとのステージ選びと、試合ごとの世界づくりを引き受ける。
# 同じラウンドの試合は、それぞれ別の SubViewport（別の物理の世界と経路探索の網）で同時に進める。
# 自分は画面を持たない。画面（view/arena3d/arena3d_view.gd）は試合の SubViewport の中に見た目を足して映す。
extends Node

const Data3D := preload("res://battle3d/data3d.gd")
const BattleWorld := preload("res://battle3d/battle_world.gd")
const Battle3DSim := preload("res://battle3d/battle3d_sim.gd")
const Weapons3D := preload("res://battle3d/weapons_3d.gd")
const Skills3D := preload("res://battle3d/skills_3d.gd")
const GameData := preload("res://core/game_data.gd")
const Rng := preload("res://core/rng.gd")

## 試合の世界の絵の大きさ（映さない試合は描かない。映す試合は画面が大きさを合わせる）
const VIEWPORT_SIZE := Vector2i(640, 360)
## 物理の刻みの基本（project.godot と同じ）
const BASE_TICKS: int = 60
## 1コマで進める物理の刻みの上限の基本（Godot の初期値）
const BASE_MAX_STEPS: int = 8
## 速さの倍率がこれ以下なら、物理を止める（演出の一瞬の停止・開発用の一時停止）
const PAUSE_BELOW: float = 0.05

var data3d: Data3D
## 今のラウンドの試合（make_battle で作った順）
var battles: Array = []
## 物理を止めているか
var paused: bool = false
## 今の速さの倍率
var speed: float = 1.0
## 試合の制限時間を上書きする（0 なら rules.json のまま。テスト用）
var time_limit_override: float = 0.0


## 3Dのデータを読む。読めなければ false（errors は data3d.errors）
func setup(data: Data3D = null) -> bool:
	if data != null:
		data3d = data
		return true
	data3d = Data3D.new()
	return data3d.load_dir()


## rules.json の battle3d.main_game.single_player（ひとり用の本編を3Dで遊ぶか）
static func enabled_for_single_player(data: Data3D) -> bool:
	return data != null and bool(data.main_game().get("single_player", false))


## 3Dでまだ動かないパーツの型の ID（本編の抽選から外す）
static func unsupported_part_ids(game_data: GameData) -> Array[String]:
	var out: Array[String] = []
	for d: GameData.PartDef in game_data.parts:
		if d.kind == GameData.KIND_WEAPON and (not Weapons3D.SUPPORTED.has(d.behavior) or Weapons3D.LEFT_TO_OTHER_BRANCHES.has(d.id)):
			out.append(d.id)
		elif d.kind == GameData.KIND_SKILL and not Skills3D.SUPPORTED.has(d.behavior):
			out.append(d.id)
	return out


## ラウンドのステージを選ぶ（battle3d.main_game.stages から。2ラウンド目からは直前と違うものを種から選ぶ）
func pick_stage(rng: Rng, round_no: int, last_id: String) -> Dictionary:
	var ids: Array = data3d.main_game().get("stages", [])
	if ids.is_empty():
		return data3d.stages[0]
	if round_no <= 1 or ids.size() <= 1:
		return data3d.get_stage(str(ids[0]))
	var choices: Array = []
	for id: Variant in ids:
		if str(id) != last_id:
			choices.append(str(id))
	return data3d.get_stage(str(choices[rng.randi_range(0, choices.size() - 1)]))


## 試合を1つ作る。index が 0 なら前のラウンドの試合を片付けてから作る。
## builds は2体の組み立て（core/build.gd）、brains は2つの頭脳（agent/agent_brain.gd の形）
func make_battle(builds: Array, brains: Array, prompts: Array, names: Array, rng: Rng, stage: Dictionary,
		index: int) -> Battle3DSim:
	if index == 0:
		release()
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.size = VIEWPORT_SIZE
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED  # 映すときだけ画面が描かせる
	vp.name = "Battle%d" % index
	add_child(vp)
	var w := BattleWorld.new()
	vp.add_child(w)
	w.setup(data3d, str(stage.get("id", "")), 2)
	if time_limit_override > 0.0:
		w.time_limit = time_limit_override
	w.set_seed(rng.randi_range(1, 0x7fffffff))
	for side: int in 2:
		w.set_build(side, builds[side])  # 頭脳より先に組む（組み直すたびに頭脳へ説明を渡し直さないように）
	for side: int in 2:
		w.set_brain(side, brains[side], str(prompts[side]))
	if time_limit_override > 0.0:
		w.time_limit = time_limit_override
	if paused:
		_pause_world(vp, w, true)
	var sim := Battle3DSim.new(w, vp, names, builds)
	battles.append(sim)
	return sim


## 今の試合をすべて片付ける
func release() -> void:
	for b: Battle3DSim in battles:
		if is_instance_valid(b.viewport):
			b.viewport.queue_free()
	battles.clear()


## 試合の速さの倍率（1 がふつう。PAUSE_BELOW 以下なら止める）。倍率は Engine.time_scale で物理の刻みごと速くし、
## 刻みの数も増やして1刻みの長さ（1/60 秒）を保つ。遅くするときは刻みを短くする
func set_speed(s: float) -> void:
	speed = s
	var stop: bool = s <= PAUSE_BELOW
	if stop != paused:
		paused = stop
		for b: Battle3DSim in battles:
			if is_instance_valid(b.viewport):
				_pause_world(b.viewport, b.world, stop)
	var scale: float = 1.0 if stop else s
	if not is_equal_approx(Engine.time_scale, scale):
		Engine.time_scale = scale
		Engine.physics_ticks_per_second = maxi(BASE_TICKS, roundi(BASE_TICKS * scale))
		# 早送りで1コマに要る刻みが増えても追いつけるように（1コマ 1/30 秒までの遅れを取り戻す）
		Engine.max_physics_steps_per_frame = maxi(BASE_MAX_STEPS, ceili(Engine.physics_ticks_per_second / 30.0))


## 速さと物理の刻みをふつうに戻す
func reset_speed() -> void:
	set_speed(1.0)


func _exit_tree() -> void:
	Engine.time_scale = 1.0
	Engine.physics_ticks_per_second = BASE_TICKS
	Engine.max_physics_steps_per_frame = BASE_MAX_STEPS


func _pause_world(vp: SubViewport, w: BattleWorld, on: bool) -> void:
	var space: RID = vp.find_world_3d().space
	PhysicsServer3D.space_set_active(space, not on)
	w.set_physics_process(not on)
