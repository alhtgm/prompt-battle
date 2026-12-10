# 3D物理の実験の数値（rules.json の battle3d）とステージ（stages3d.json）を読み込み、検査して保持する。
# ノードを使わない。読めなかった理由は errors に日本語で入る。
extends RefCounted

## 登る向きに使える角度（坂の模様と経路探索をそろえるため、4方向だけにする）
const RAMP_DIRS: Array[int] = [0, 90, 180, 270]
const GameData := preload("res://core/game_data.gd")
const Chassis3D := preload("res://battle3d/chassis3d.gd")
const Terrain3D := preload("res://battle3d/terrain3d.gd")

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
	"mg.gravity_scale": 0.0, "mg.max_elevation_deg": 0.0, "mg.muzzle_forward": 0.0, "mg.muzzle_up": 0.0,
	"mg.hit_radius": 0.01, "mg.splash_radius": 0.0, "mg.pop": 0.0,
	"melee.enemy_radius": 0.0, "melee.max_height_diff": 0.0, "strike.pop": 0.0, "ram.pop": 0.0,
	"flame.muzzle_forward": 0.0,
}
## battle3d.skills に必要な数値と、その下限
const SKILL_NUMBERS: Dictionary = {
	"booster.kick_speed": 0.0, "booster.accel_mult": 0.0, "shockwave.enemy_radius": 0.0, "shockwave.pop": 0.0,
	"emp.enemy_radius": 0.0, "self_destruct.enemy_radius": 0.0, "self_destruct.pop": 0.0,
	"self_destruct.accel_mult": 0.0,
}
## battle3d.gimmicks に必要な数値と、その下限
const GIMMICK_NUMBERS: Dictionary = {
	"boost.jump_height": 0.0, "boost.jump_distance": 0.0, "boost.min_distance": 0.0, "boost.min_entry_speed": 0.0,
	"boost.jump_gravity_mult": 0.1,
	"boost.takeoff_sec": 0.0, "boost.cooldown_sec": 0.0, "boost.height_tolerance": 0.0,
	"sudden_death.start_left_sec": 0.0, "sudden_death.warn_sec": 0.0, "sudden_death.interval_sec": 0.1,
	"sudden_death.step": 0.01, "sudden_death.min_half": 0.0, "sudden_death.keep_in": 0.0,
	"drum.mass": 0.01, "drum.hp": 0.1, "drum.melee_dps": 0.0, "drum.radius": 0.1, "drum.full_radius": 0.0,
	"drum.damage": 0.0, "drum.knockback": 0.0, "drum.pop": 0.0, "drum.chain_delay_sec": 0.0,
}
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
## ステージの外の景色（stages3d.json の horizon）
const HORIZONS: Array[String] = ["wasteland", "meadow"]
## battle3d.barrier（マップを区切る光の障壁）に必要な数値と、その下限
const BARRIER_NUMBERS: Dictionary = {"margin": 0.0, "height": 1.0, "depth": 0.0, "thickness": 0.05}
## battle3d.driver に必要な数値と、その下限
## 試走場の EXモードの機敏な操作（battle3d.ex_agile）。書いてある数が最小
const AGILE_NUMBERS: Dictionary = {
	"move_speed": 0.1, "dash_speed": 0.1, "rage_speed": 0.1, "turn_rate_deg": 1.0, "turn_gain": 0.1, "air_response": 0.0,
	"jump_speed": 0.0, "air_jump_speed": 0.0, "air_jumps": 0.0, "stamina_max": 1.0, "dash_drain": 0.0, "dash_min": 0.0,
	"jump_cost": 0.0, "air_jump_cost": 0.0, "regen_rate": 0.0, "regen_delay": 0.0,
}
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
## 人型でない機体の胴体と足回り（chassis3d.json。_notes を除く。ファイルがなければ空で、機体はみな蟻型）
var chassis: Dictionary = {}
## 障害物の種類（stages3d.json の prop_types。ステージを読むときに使う）
var _prop_types: Variant = {}


func load_dir(dir: String = "res://data") -> bool:
	var rules: Variant = _read_json(dir.path_join("rules.json"))
	var stages_json: Variant = _read_json(dir.path_join("stages3d.json"))
	if not errors.is_empty():
		return false
	var b3: Variant = (rules as Dictionary).get("battle3d") if rules is Dictionary else null
	var ok: bool = load_from_values(b3, stages_json)
	rules_all = (rules as Dictionary).duplicate(true) if rules is Dictionary else {}
	var ch_path: String = dir.path_join("chassis3d.json")
	if FileAccess.file_exists(ch_path):
		var ch: Variant = _read_json(ch_path)
		if ch is Dictionary:
			chassis = (ch as Dictionary).duplicate(true)
			chassis.erase("_notes")
			var ch_errs: PackedStringArray = Chassis3D.validate(chassis)
			if not ch_errs.is_empty():
				errors.append_array(ch_errs)
				ok = false
		else:
			ok = false
	game_data = GameData.new()
	if not game_data.load_dir(dir):
		errors.append_array(game_data.errors)
		ok = false
	var mg_errs: PackedStringArray = check_main_game()
	if not mg_errs.is_empty():
		errors.append_array(mg_errs)
		ok = false
	return ok


## 本編で3Dのバトルを使う設定（battle3d.main_game）。書いていなければ空
func main_game() -> Dictionary:
	var mg: Variant = cfg.get("main_game", {})
	return mg if mg is Dictionary else {}


## battle3d.main_game を確かめる（書いていなければ何もしない）。ステージ・胴体・足回り・フレームの ID がそろっているか
func check_main_game() -> PackedStringArray:
	var errs := PackedStringArray()
	if not cfg.has("main_game"):
		return errs
	var mg: Variant = cfg["main_game"]
	if not (mg is Dictionary):
		errs.append("rules.json：battle3d.main_game を { } で書く")
		return errs
	var st: Variant = (mg as Dictionary).get("stages")
	if not (st is Array) or (st as Array).is_empty():
		errs.append("rules.json：battle3d.main_game.stages にステージの ID を1つ以上書く")
	else:
		for id: Variant in st:
			if not stages_by_id.has(str(id)):
				errs.append("rules.json：battle3d.main_game.stages の %s が stages3d.json にない" % str(id))
	for key: String in ["hp_ref"]:
		if not _is_finite_number((mg as Dictionary).get(key)) or float(mg[key]) <= 0.0:
			errs.append("rules.json：battle3d.main_game.%s は 0 より大きい数にする" % key)
	var pen: Variant = (mg as Dictionary).get("speed_penalty_ref")
	if not _is_finite_number(pen) or float(pen) < 0.0 or float(pen) >= 1.0:
		errs.append("rules.json：battle3d.main_game.speed_penalty_ref は 0 以上 1 未満の数にする")
	var frames: Variant = (mg as Dictionary).get("frames", {})
	if not (frames is Dictionary):
		errs.append("rules.json：battle3d.main_game.frames を { } で書く")
		return errs
	for fid: Variant in frames:
		var f: Variant = frames[fid]
		if game_data != null and game_data.get_part(str(fid)) == null:
			errs.append("rules.json：battle3d.main_game.frames の %s が parts.json にない" % str(fid))
		if not (f is Dictionary):
			errs.append("rules.json：battle3d.main_game.frames.%s を { } で書く" % str(fid))
			continue
		var body: String = str((f as Dictionary).get("body", ""))
		var loco: String = str((f as Dictionary).get("loco", ""))
		if body.is_empty() != loco.is_empty():
			errs.append("rules.json：battle3d.main_game.frames.%s は body と loco を両方書くか、両方空にする（蟻型）" % str(fid))
		elif not body.is_empty() and (Chassis3D.find(chassis, "bodies", body).is_empty() or Chassis3D.find(chassis, "locos", loco).is_empty()):
			errs.append("rules.json：battle3d.main_game.frames.%s の胴体か足回りが chassis3d.json にない" % str(fid))
	return errs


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
	_check_group("gimmicks", GIMMICK_NUMBERS)
	_check_group("match", MATCH_NUMBERS)
	_check_group("nav", NAV_NUMBERS)
	_check_group("barrier", BARRIER_NUMBERS)
	_check_group("driver", DRIVER_NUMBERS)
	_check_group("ex_agile", AGILE_NUMBERS)
	var size: Variant = robot.get("size")
	if not _is_vec(size, 3, 0.01):
		errors.append("rules.json：battle3d.robot.size は 0.01 以上の数3つ [長さ, 高さ, 幅] にする")


func _load_stages(stages_json: Variant) -> void:
	if not (stages_json is Dictionary) or not ((stages_json as Dictionary).get("stages") is Array) \
			or ((stages_json as Dictionary)["stages"] as Array).is_empty():
		errors.append("stages3d.json：{ \"stages\": [ ... ] } の形にし、ステージを1つ以上書く")
		return
	var prop_types: Variant = (stages_json as Dictionary).get("prop_types", {})
	if not (prop_types is Dictionary):
		errors.append("stages3d.json：prop_types は { } にする")
		prop_types = {}
	for t: String in (prop_types as Dictionary):
		_check_prop_type((prop_types as Dictionary)[t], "stages3d.json：prop_types.%s" % t)
	_prop_types = prop_types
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
		_check_list(s, "boost_pads", where, false, _check_boost_pad)
		_check_list(s, "props", where, false, _check_prop)
		if s.has("terrain"):
			_check_terrain(s["terrain"], where)
		if s.has("horizon") and not (str(s["horizon"]) in HORIZONS):
			errors.append("%s：horizon は %s のどれかにする" % [where, ", ".join(HORIZONS)])
		if s.has("barrier_margin"):
			_check_number(s, "barrier_margin", 0.0, where)
		if s.has("sudden_death") and not (s["sudden_death"] is bool):
			errors.append("%s：sudden_death は true か false にする" % where)
		if s.get("spawns") is Array and (s["spawns"] as Array).size() != 2:
			errors.append("%s：spawns は2つにする" % where)
		if errors.size() == before:
			_resolve_props(s)
			_fit_to_terrain(s)
			stages.append(s)
			stages_by_id[id] = s


## 起伏のある地面 { half: 格子の半分の大きさ（m。1 m おきの格子）, hills: [{ pos: [x, z], radius, height }],
## rim: { width, height }（外周の土手。省略できる）, ripple: 細かいうねりの高さ（省略で 0） }
func _check_terrain(t: Variant, where: String) -> void:
	var w: String = "%s：terrain" % where
	if not (t is Dictionary):
		errors.append("%s は { } にする" % w)
		return
	var d: Dictionary = t
	_check_number(d, "half", 2.0, w)
	if _is_finite_number(d.get("half")) and float(d["half"]) != floorf(float(d["half"])):
		errors.append("%s：half は整数（m）にする" % w)
	if d.has("ripple"):
		_check_number(d, "ripple", 0.0, w)
	if d.has("rim"):
		if not (d["rim"] is Dictionary):
			errors.append("%s：rim は { width, height } にする" % w)
		else:
			_check_number(d["rim"], "width", 0.1, w + ".rim")
			_check_number(d["rim"], "height", 0.0, w + ".rim")
	var hills: Variant = d.get("hills", [])
	if not (hills is Array):
		errors.append("%s：hills は [ ] にする" % w)
		return
	for i: int in (hills as Array).size():
		var h: Variant = hills[i]
		var hw: String = "%s.hills[%d]" % [w, i]
		if not (h is Dictionary) or not _is_vec((h as Dictionary).get("pos"), 2, -INF):
			errors.append("%s：pos は数2つ [x, z] にする" % hw)
			continue
		_check_number(h, "radius", 0.1, hw)
		_check_number(h, "height", -INF, hw)


## 起伏のある地面のステージで、出る位置の高さ（y）を地面に合わせ、障害物の底を地面に少し埋める（坂に置いても浮かないように）
func _fit_to_terrain(s: Dictionary) -> void:
	var t: Variant = s.get("terrain")
	if not (t is Dictionary):
		return
	for sp: Dictionary in s["spawns"]:
		sp["y"] = Terrain3D.height(t, float(sp["x"]), float(sp["z"]))
	for p: Dictionary in s.get("props", []):
		var pos: Array = p["pos"]
		pos[1] = Terrain3D.lowest_under(t, float(pos[0]), float(pos[2]), float(p["radius"])) - 0.15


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


func _check_boost_pad(e: Dictionary, w: String) -> void:
	if not _is_vec(e.get("pos"), 3, -INF):
		errors.append("%s：pos は数3つ [x, 板の高さ, z] にする" % w)
	if not _is_vec(e.get("size"), 2, 0.01):
		errors.append("%s：size は 0.01 以上の数2つ [x, z] にする" % w)


## 障害物の種類を調べる
func _check_prop_type(t: Variant, w: String) -> void:
	if not (t is Dictionary):
		errors.append("%s は { } にする" % w)
		return
	var d: Dictionary = t
	if not (d.get("model") is String) or str(d["model"]).is_empty():
		errors.append("%s：model は3Dモデルの場所（文字）にする" % w)
	_check_number(d, "height", 0.01, w)
	_check_number(d, "radius", 0.01, w)
	if d.has("movable") and not (d["movable"] is bool):
		errors.append("%s：movable は true か false にする" % w)


func _check_prop(e: Dictionary, w: String) -> void:
	if not _is_vec(e.get("pos"), 3, -INF):
		errors.append("%s：pos は数3つ [x, 底の高さ, z] にする" % w)
	var t: Variant = e.get("type")
	if not (t is String) or not (_prop_types as Dictionary).has(t) or not ((_prop_types as Dictionary)[t] is Dictionary):
		errors.append("%s：type は prop_types にある名前にする" % w)
	if e.has("yaw_deg") and not _is_finite_number(e["yaw_deg"]):
		errors.append("%s：yaw_deg は数にする" % w)


## 障害物に種類の値（model・height・radius）を写す。組み立てと見た目がステージだけで扱えるように
func _resolve_props(s: Dictionary) -> void:
	for e: Dictionary in s.get("props", []):
		var t: Dictionary = (_prop_types as Dictionary)[e["type"]]
		e["model"] = str(t["model"])
		e["height"] = float(t["height"])
		e["radius"] = float(t["radius"])
		e["movable"] = bool(t.get("movable", false))
		e["yaw_deg"] = float(e.get("yaw_deg", 0.0))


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
