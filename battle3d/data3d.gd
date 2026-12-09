# 3D物理の実験の数値（rules.json の battle3d）とステージ（stages3d.json）を読み込み、検査して保持する。
# ノードを使わない。読めなかった理由は errors に日本語で入る。
extends RefCounted

## 登る向きに使える角度（坂の模様と経路探索をそろえるため、4方向だけにする）
const RAMP_DIRS: Array[int] = [0, 90, 180, 270]
const GameData := preload("res://core/game_data.gd")

## battle3d.robot に必要な数値と、その下限
const ROBOT_NUMBERS: Dictionary = {
	"mass": 0.01, "com_height_ratio": 0.0, "ride_height": 0.01, "chamfer": 0.0, "ray_inset": 0.0, "ray_extra": 0.0,
	"ray_spread": 0.1, "spring_hz": 0.1, "spring_damping": 0.0, "max_speed": 0.1, "reverse_mult": 0.0,
	"drive_response": 0.0, "max_accel": 0.0, "grip": 0.0, "turn_rate_deg": 0.0, "turn_response": 0.0,
	"angular_damp": 0.0, "linear_damp": 0.0, "friction": 0.0, "bounce": 0.0, "overspeed_drag": 0.0,
	"max_hp": 1.0,
}
## battle3d.ram に必要な数値と、その下限
const RAM_NUMBERS: Dictionary = {
	"min_speed": 0.0, "damage_coef": 0.0, "cooldown_sec": 0.0, "self_share": 0.0, "impact_full_speed": 0.01,
	"chaos.knock": 0.0, "chaos.pop": 0.0, "chaos.tumble": 0.0, "chaos.spin_coef": 0.0, "chaos.recoil": 0.0,
	"chaos.slide_sec": 0.0, "chaos.slide_control": 0.0,
}
## battle3d.hit に必要な数値と、その下限
const HIT_NUMBERS: Dictionary = {"damage_scale": 0.0, "back_angle_deg": 0.0, "back_mult": 0.0}
## battle3d.weapons に必要な数値と、その下限
const WEAPON_NUMBERS: Dictionary = {
	"lift.enemy_radius": 0.0, "lift.max_height_diff": 0.0, "lift.up_speed": 0.0, "lift.spin": 0.0,
	"rocket.gravity_scale": 0.0, "rocket.max_elevation_deg": 0.0, "rocket.muzzle_forward": 0.0,
	"rocket.muzzle_up": 0.0, "rocket.hit_radius": 0.01, "rocket.splash_radius": 0.01, "rocket.pop": 0.0,
	"hammer.enemy_radius": 0.0, "hammer.max_height_diff": 0.0, "hammer.windup_sec": 0.0, "hammer.slam_speed": 0.0,
	"hammer.pin": 0.0,
}
## battle3d.skills に必要な数値と、その下限
const SKILL_NUMBERS: Dictionary = {"booster.kick_speed": 0.0, "booster.accel_mult": 0.0}
## battle3d.jetpack に必要な数値と、その下限
const JETPACK_NUMBERS: Dictionary = {
	"max_height": 0.1, "fade": 0.01, "climb_speed": 0.0, "thrust_accel": 0.0, "response": 0.0,
	"air_control": 0.0, "level_rate": 0.0, "level_response": 0.0,
}
## battle3d.hook（チェーンフック）に必要な数値と、その下限
const HOOK_NUMBERS: Dictionary = {
	"cooldown_sec": 0.0, "range": 0.1, "speed": 0.1, "return_speed": 0.1, "hit_radius": 0.01, "muzzle_forward": 0.0,
	"muzzle_up": 0.0, "damage": 0.0, "pull_speed": 0.1, "gap": 0.0, "arrive_dist": 0.01, "max_pull_sec": 0.01,
}
## battle3d.frames.shapes の各フレームに必要な数値と、その下限（size は別に確かめる）
const FRAME_SHAPE_NUMBERS: Dictionary = {
	"com_height_ratio": 0.0, "jet_climb": 0.0, "jet_height": 0.1, "wedge": 0.0, "scoop": 1.0,
}
## くさびの割合の上限（1 にすると前の面がなくなり、当たり判定の形が崩れる）
const MAX_WEDGE: float = 0.95
## battle3d.match に必要な数値と、その下限（"self_right.sec" は match.self_right.sec）
const MATCH_NUMBERS: Dictionary = {
	"time_limit_sec": 1.0, "draw_hp_ratio_diff": 0.0,
	"self_right.angle_deg": 1.0, "self_right.sec": 0.0, "self_right.lift": 0.0,
	"stuck.speed": 0.0, "stuck.sec": 0.1, "stuck.push_speed": 0.0, "rescue.speed": 0.0, "rescue.sec": 0.1,
}

## battle3d.nav に必要な数値と、その下限
const NAV_NUMBERS: Dictionary = {
	"cell_size": 0.01, "cell_height": 0.01, "agent_radius": 0.0, "agent_height": 0.01, "max_climb": 0.0,
	"max_slope_deg": 0.0,
}
## battle3d.driver に必要な数値と、その下限
const DRIVER_NUMBERS: Dictionary = {
	"waypoint_reach": 0.01, "repath_sec": 0.0, "repath_move": 0.0, "steer_gain": 0.0, "sharp_turn_deg": 0.0,
	"sharp_turn_throttle": 0.0, "arrive_dist": 0.0, "corner_min_speed": 0.0, "corner_brake_sec": 0.0, "lookahead": 0.0, "lookahead_per_speed": 0.0,
	"lethal_drop": 0.1, "stuck_speed": 0.0, "stuck_sec": 0.1, "stuck_turn_deg": 0.0, "unstuck_sec": 0.0, "near_pit_dist": 0.0,
	"high_min_top": 0.0, "high_min_size": 0.0,
	"intent.keep_distance": 0.0, "intent.keep_distance_band": 0.0, "intent.circle_radius": 0.0,
	"intent.circle_side": 0.0, "intent.retreat_dist": 0.0, "intent.wall_margin": 0.0,
	"intent.flank_behind_deg": 0.0, "intent.flank_side": 0.0, "intent.flank_back": 0.0,
	"intent.push_behind": 0.0, "intent.push_lined_dot": -1.0,
}

var errors: PackedStringArray = PackedStringArray()
## パーツの定義（data/ の4ファイル。武器の数値を parts.json から読む）
var game_data: GameData
## rules.json の中身まるごと（操縦士の begin に渡す。考える間隔などは agent から読む）
var rules_all: Dictionary = {}
## rules.json の battle3d（_notes を除く）
var cfg: Dictionary = {}
## ステージ（stages3d.json の順）と、ID からの引き当て
var stages: Array[Dictionary] = []
var stages_by_id: Dictionary = {}


func load_dir(dir: String = "res://data") -> bool:
	var rules: Variant = _read_json(dir.path_join("rules.json"))
	var stages_json: Variant = _read_json(dir.path_join("stages3d.json"))
	if not errors.is_empty():
		return false
	var b3: Variant = (rules as Dictionary).get("battle3d") if rules is Dictionary else null
	var ok: bool = load_from_values(b3, stages_json)
	rules_all = (rules as Dictionary).duplicate(true) if rules is Dictionary else {}
	game_data = GameData.new()
	if not game_data.load_dir(dir):
		errors.append_array(game_data.errors)
		ok = false
	elif ok:
		for id: String in frame_ids():
			if frame_def(id) == null:
				errors.append("rules.json：battle3d.frames.shapes の %s が parts.json のフレームにない" % id)
				ok = false
	return ok


## 武器の型（parts.json）。なければ null
func weapon_def(id: String) -> GameData.PartDef:
	if game_data == null:
		return null
	var d: GameData.PartDef = game_data.get_part(id)
	return d if d != null and d.kind == "weapon" else null


## スキルの型（parts.json）。なければ null
func skill_def(id: String) -> GameData.PartDef:
	if game_data == null:
		return null
	var d: GameData.PartDef = game_data.get_part(id)
	return d if d != null and d.kind == "skill" else null


## フレームの型（parts.json）。なければ null
func frame_def(id: String) -> GameData.PartDef:
	if game_data == null:
		return null
	var d: GameData.PartDef = game_data.get_part(id)
	return d if d != null and d.kind == "frame" else null


## 3Dで使えるフレームのID（rules.json の battle3d.frames.shapes の順）
func frame_ids() -> Array[String]:
	var out: Array[String] = []
	for id: Variant in _frames().get("shapes", {}):
		out.append(str(id))
	return out


## 基準のフレーム（battle3d.robot の値そのままの機体）
func reference_frame() -> String:
	return str(_frames().get("reference", ""))


## フレームの3Dだけの値（battle3d.frames.shapes）。知らない id なら基準のフレームのもの
func frame_shape(id: String) -> Dictionary:
	var shapes: Dictionary = _frames().get("shapes", {})
	return shapes.get(id, shapes.get(reference_frame(), {}))


## フレーム id の機体の数値。battle3d.robot に、parts.json の重さ・曲がる速さ・HP・速度の低下を基準のフレームとの比で入れ、
## 大きさ・重心の高さ・くさびの割合を frames.shapes から入れる。知らない id なら基準のフレーム
func robot_cfg_for(id: String) -> Dictionary:
	var base: Dictionary = robot_cfg()
	var out: Dictionary = base.duplicate(true)
	if not frame_ids().has(id):
		id = reference_frame()
	var ref: GameData.PartDef = frame_def(reference_frame())
	var fd: GameData.PartDef = frame_def(id)
	if ref != null and fd != null:
		out["mass"] = float(base["mass"]) * fd.get_fixed("mass", 1.0) / maxf(ref.get_fixed("mass", 1.0), 0.01)
		out["turn_rate_deg"] = float(base["turn_rate_deg"]) * fd.get_fixed("turn_rate_deg", 1.0) \
			/ maxf(ref.get_fixed("turn_rate_deg", 1.0), 0.01)
		out["max_speed"] = float(base["max_speed"]) * (1.0 - mid_stat(fd, "speed_penalty")) \
			/ maxf(1.0 - mid_stat(ref, "speed_penalty"), 0.01)
		out["max_hp"] = float(base["max_hp"]) * mid_stat(fd, "hp") / maxf(mid_stat(ref, "hp"), 0.01)
	var shape: Dictionary = frame_shape(id)
	if not shape.is_empty():
		var s: Array = base["size"]
		var m: Array = shape["size"]
		out["size"] = [float(s[0]) * float(m[0]), float(s[1]) * float(m[1]), float(s[2]) * float(m[2])]
		out["com_height_ratio"] = float(shape["com_height_ratio"])
		out["wedge"] = float(shape["wedge"])
	out["frame"] = id
	return out


## フレーム id のジェットパックの数値（上る速さ・押し上げる強さ・高さの上限に、フレームの倍率をかけたもの）
func jet_cfg_for(id: String) -> Dictionary:
	var out: Dictionary = cfg.get("jetpack", {}).duplicate()
	var shape: Dictionary = frame_shape(id)
	if out.is_empty() or shape.is_empty():
		return out
	out["climb_speed"] = float(out["climb_speed"]) * float(shape["jet_climb"])
	out["thrust_accel"] = float(out["thrust_accel"]) * float(shape["jet_climb"])
	out["max_height"] = float(out["max_height"]) * float(shape["jet_height"])
	return out


func _frames() -> Dictionary:
	return cfg.get("frames", {})


## 抽選するステータスの真ん中の値（3D物理の実験では抽選しない）
static func mid_stat(def: GameData.PartDef, stat: String) -> float:
	if not def.stats.has(stat):
		return 0.0
	var r: GameData.StatRange = def.stats[stat]
	return (r.min_value + r.max_value) * 0.5


func load_from_values(battle3d: Variant, stages_json: Variant) -> bool:
	errors.clear()
	cfg = {}
	stages.clear()
	stages_by_id.clear()
	_load_cfg(battle3d)
	_load_stages(stages_json)
	return errors.is_empty()


func get_stage(id: String) -> Dictionary:
	return stages_by_id.get(id, {})


func robot_cfg() -> Dictionary:
	return cfg.get("robot", {})


func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		errors.append("%s がない" % path)
		return null
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed == null:
		errors.append("%s が JSON として読めない" % path)
	return parsed


func _load_cfg(battle3d: Variant) -> void:
	if not (battle3d is Dictionary):
		errors.append("rules.json：battle3d を { } で書く")
		return
	cfg = (battle3d as Dictionary).duplicate(true)
	cfg.erase("_notes")
	_check_number(cfg, "gravity", 0.0, "battle3d")
	_check_number(cfg, "fall_y", -INF, "battle3d")
	var robot: Variant = cfg.get("robot")
	if not (robot is Dictionary):
		errors.append("rules.json：battle3d.robot を { } で書く")
		return
	for key: String in ROBOT_NUMBERS:
		_check_number(robot, key, float(ROBOT_NUMBERS[key]), "battle3d.robot")
	_check_group("hit", HIT_NUMBERS)
	_check_group("ram", RAM_NUMBERS)
	_check_group("weapons", WEAPON_NUMBERS)
	_check_group("skills", SKILL_NUMBERS)
	_check_group("jetpack", JETPACK_NUMBERS)
	_check_group("hook", HOOK_NUMBERS)
	_check_frames()
	_check_group("match", MATCH_NUMBERS)
	_check_group("nav", NAV_NUMBERS)
	_check_group("driver", DRIVER_NUMBERS)
	var size: Variant = robot.get("size")
	if not _is_vec(size, 3, 0.01):
		errors.append("rules.json：battle3d.robot.size は 0.01 以上の数3つ [長さ, 高さ, 幅] にする")


## battle3d.frames：基準のフレーム、すくい上げの角度、フレームごとの3Dの値
func _check_frames() -> void:
	var f: Variant = cfg.get("frames")
	if not (f is Dictionary):
		errors.append("rules.json：battle3d.frames を { } で書く")
		return
	_check_number(f, "scoop_arc_deg", 0.0, "battle3d.frames")
	var shapes: Variant = (f as Dictionary).get("shapes")
	if not (shapes is Dictionary) or (shapes as Dictionary).is_empty():
		errors.append("rules.json：battle3d.frames.shapes にフレームを1つ以上書く")
		return
	if not (shapes as Dictionary).has(str((f as Dictionary).get("reference", ""))):
		errors.append("rules.json：battle3d.frames.reference は shapes にあるフレームにする")
	for id: Variant in shapes:
		var where: String = "battle3d.frames.shapes.%s" % str(id)
		var s: Variant = shapes[id]
		if not (s is Dictionary):
			errors.append("rules.json：%s を { } で書く" % where)
			continue
		if not _is_vec((s as Dictionary).get("size"), 3, 0.1):
			errors.append("rules.json：%s.size は 0.1 以上の数3つ [長さ, 高さ, 幅] にする" % where)
		for key: String in FRAME_SHAPE_NUMBERS:
			_check_number(s, key, float(FRAME_SHAPE_NUMBERS[key]), where)
		if _is_finite_number((s as Dictionary).get("wedge")) and float(s["wedge"]) > MAX_WEDGE:
			errors.append("rules.json：%s.wedge は %.2f 以下にする" % [where, MAX_WEDGE])


func _load_stages(stages_json: Variant) -> void:
	if not (stages_json is Dictionary) or not ((stages_json as Dictionary).get("stages") is Array) \
			or ((stages_json as Dictionary)["stages"] as Array).is_empty():
		errors.append("stages3d.json：{ \"stages\": [ ... ] } の形にし、ステージを1つ以上書く")
		return
	for raw: Variant in stages_json["stages"]:
		if not (raw is Dictionary):
			errors.append("stages3d.json：ステージは { } にする")
			continue
		var s: Dictionary = (raw as Dictionary).duplicate(true)
		var id: String = str(s.get("id", ""))
		var where: String = "stages3d.json：%s" % (id if not id.is_empty() else "（IDなし）")
		var before: int = errors.size()
		if id.is_empty():
			errors.append("%s：id がない" % where)
		elif stages_by_id.has(id):
			errors.append("%s：id が重なっている" % where)
		_check_number(s, "half_size", 1.0, where)
		_check_list(s, "boxes", where, true, _check_box)
		_check_list(s, "ramps", where, false, _check_ramp)
		_check_list(s, "pits", where, false, _check_pit)
		_check_list(s, "spawns", where, true, _check_spawn)
		if s.get("spawns") is Array and (s["spawns"] as Array).size() != 2:
			errors.append("%s：spawns は2つにする" % where)
		if errors.size() == before:
			stages.append(s)
			stages_by_id[id] = s


func _check_box(e: Dictionary, w: String) -> void:
	if not _is_vec(e.get("pos"), 3, -INF):
		errors.append("%s：pos は数3つにする" % w)
	if not _is_vec(e.get("size"), 3, 0.01):
		errors.append("%s：size は 0.01 以上の数3つにする" % w)


func _check_ramp(e: Dictionary, w: String) -> void:
	if not _is_vec(e.get("pos"), 3, -INF):
		errors.append("%s：pos は数3つにする" % w)
	if not _is_vec(e.get("size"), 3, 0.01):
		errors.append("%s：size は 0.01 以上の数3つ [長さ, 高さ, 幅] にする" % w)
	var d: Variant = e.get("dir_deg")
	if not _is_finite_number(d) or float(d) != floorf(float(d)) or not RAMP_DIRS.has(int(d)):
		errors.append("%s：dir_deg は 0・90・180・270 のどれかにする" % w)


func _check_pit(e: Dictionary, w: String) -> void:
	if not _is_vec(e.get("pos"), 2, -INF):
		errors.append("%s：pos は数2つ [x, z] にする" % w)
	if not _is_vec(e.get("size"), 2, 0.01):
		errors.append("%s：size は 0.01 以上の数2つにする" % w)


func _check_spawn(e: Dictionary, w: String) -> void:
	for k: String in ["x", "z", "facing_deg"]:
		if not _is_finite_number(e.get(k)):
			errors.append("%s：%s は数にする" % [w, k])
	if e.has("y") and not _is_finite_number(e["y"]):
		errors.append("%s：y は数にする" % w)


## 一覧の項目を1つずつ検査する。must なら1つ以上必要
func _check_list(s: Dictionary, key: String, where: String, must: bool, check_one: Callable) -> void:
	var list: Variant = s.get(key, [] if not must else null)
	if not (list is Array) or (must and (list as Array).is_empty()):
		errors.append("%s：%s は [ ] にする%s" % [where, key, "（1つ以上）" if must else ""])
		return
	for i: int in (list as Array).size():
		var e: Variant = list[i]
		var w: String = "%s：%s[%d]" % [where, key, i]
		if not (e is Dictionary):
			errors.append("%s は { } にする" % w)
			continue
		check_one.call(e, w)


## battle3d.<group> の数値を調べる。キーの "a.b" は入れ子の { a: { b } }
func _check_group(group: String, numbers: Dictionary) -> void:
	var g: Variant = cfg.get(group)
	if not (g is Dictionary):
		errors.append("rules.json：battle3d.%s を { } で書く" % group)
		return
	for path: String in numbers:
		var parts: PackedStringArray = path.split(".")
		var d: Variant = g
		var where: String = "battle3d.%s" % group
		for k: int in parts.size() - 1:
			where += "." + parts[k]
			d = (d as Dictionary).get(parts[k]) if d is Dictionary else null
		if not (d is Dictionary):
			errors.append("rules.json：%s を { } で書く" % where)
			continue
		_check_number(d, parts[parts.size() - 1], float(numbers[path]), where)


func _check_number(d: Dictionary, key: String, lower: float, where: String) -> void:
	var v: Variant = d.get(key)
	if not _is_finite_number(v):
		errors.append("%s.%s は数にする（今は %s）" % [where, key, str(v)])
	elif float(v) < lower:
		errors.append("%s.%s は %s 以上にする（今は %s）" % [where, key, str(lower), str(v)])


static func _is_vec(v: Variant, n: int, lower: float) -> bool:
	if not (v is Array) or (v as Array).size() != n:
		return false
	for x: Variant in v:
		if not _is_finite_number(x) or float(x) < lower:
			return false
	return true


static func _is_finite_number(v: Variant) -> bool:
	return (v is float or v is int) and is_finite(float(v))


## [x, y, z] の配列を Vector3 にする
static func vec3(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))
