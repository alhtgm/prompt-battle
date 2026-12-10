# 本編のバトル画面で、3D物理の試合（battle3d/battle3d_sim.gd）を映すアリーナ。試合の SubViewport の中（物理と同じ世界）に置き、
# ステージ・地平線・ドラム缶・機体とエフェクトの見た目、明かり、カメラを足す。試合の状態は読むだけ。
# バトル画面（view/arena/battle_screen.gd）と演出（battle_director.gd）からは、平面のアリーナ（view/arena/arena_view.gd）と
# 同じ名前（camera / robot_views / punch / set_cinematic / dev_* など）で使える。
extends Node3D

const ArenaView := preload("res://view/arena/arena_view.gd")
const Look := preload("res://view/look.gd")
const StageView := preload("res://view/arena3d/stage_view.gd")
const HorizonView := preload("res://view/arena3d/horizon_view.gd")
const DrumsView := preload("res://view/arena3d/drums3d_view.gd")
const Robot3DView := preload("res://view/arena3d/robot3d_view.gd")
const Robot3DFxView := preload("res://view/arena3d/robot3d_fx_view.gd")
const Weapon3DFxView := preload("res://view/arena3d/weapon3d_fx_view.gd")
const CinematicPost := preload("res://view/arena3d/cinematic_post.gd")

## 機体の色（左・右の陣営。バトル画面の文字の色に合わせる）
const ROBOT_COLORS: Array[Color] = [Color(0.3, 0.6, 0.95), Color(0.95, 0.5, 0.18)]
## いつものカメラ：2体の中ほどを、この向きと距離から見下ろす（ステージの半分の大きさに比例）
const CAMERA_DIR := Vector3(0.0, 0.78, 0.63)
const CAMERA_DIST_PER_HALF: float = 1.05
const CAMERA_DIST_MIN: float = 14.0
## 2体が離れているほど引く（離れた距離あたり）
const CAMERA_SPREAD_PULL: float = 0.55
const CAMERA_FOLLOW: float = 3.0
## 見る点を中心から離しすぎない（ステージの半分の大きさに対する割合）
const CAMERA_LIMIT_RATIO: float = 0.6
const CAMERA_FOV: float = 55.0
## 頭上の名前の高さ（機体の中心から）
const LABEL_LIFT: float = 2.0
const GLOW_INTENSITY: float = 0.9
const GLOW_THRESHOLD: float = 0.92
const GLOW_LEVELS: Array[int] = [1, 2, 3, 4]
const SHAKE_DECAY: float = 4.0
const SHAKE_MAX: float = 0.35


## 頭上の名前と一言の置き場所（バトル画面が2Dで重ねる。平面のアリーナの robot_view と同じ label と label_position を持つ）
class Tag:
	extends Node3D
	var proxy: RefCounted
	var label := Label3D.new()

	func label_position() -> Vector3:
		return proxy.position() + Vector3.UP * LABEL_LIFT

	func refresh() -> void:
		label.text = proxy.name if proxy.say.is_empty() else "%s「%s」" % [proxy.name, proxy.say]


var sim: RefCounted = null
var world: Node3D = null
var stage: Dictionary = {}
var camera: Camera3D
## バトル画面の吹き出しが読む（Tag）
var robot_views: Array[Node3D] = []
## 機体の見た目（Robot3DView）とエフェクト
var bodies: Array = []
var fx_views: Array = []
var weapon_fx: Node3D
var post: Node

var camera_mode: int = ArenaView.CameraMode.FOLLOW
var track_index: int = 0
var cam_pivot := Vector3.ZERO
var cam_yaw: float = 0.0
var cam_pitch: float = 0.0
var cam_dist: float = 20.0
## 平面のアリーナと同じ名前の項目（3Dでは物理そのものを止め・遅くするので、見た目には使わない）
var paused: bool = false
var time_scale: float = 1.0

var _look_at := Vector3.ZERO
var _cine_focus := Vector3.ZERO
var _cine_w: float = 0.0
var _cine_z: float = 0.0
var _cine_target_w: float = 0.0
var _cine_target_z: float = 0.0
var _punch: float = 0.0
var _shake: float = 0.0
var _time: float = 0.0
var _log_read: int = 0


## 試合の SubViewport の中で呼ぶ。data3d は battle3d/data3d.gd
func setup(battle: RefCounted, data3d: RefCounted) -> void:
	sim = battle
	world = battle.world
	stage = world.stage
	var stage_view := StageView.new()
	add_child(stage_view)
	stage_view.setup(stage, float(data3d.cfg["fall_y"]))
	stage_view.follow(world)
	var horizon := HorizonView.new()
	add_child(horizon)
	horizon.setup(stage, data3d.cfg)
	horizon.follow(world)
	var drums_view := DrumsView.new()
	add_child(drums_view)
	drums_view.setup(world)
	for i: int in 2:
		var ids: Array = world.chassis_ids[i]
		var v := Robot3DView.new()
		add_child(v)
		v.setup(world.robots[i], ROBOT_COLORS[i], str(ids[0]), str(ids[1]))
		var weapons: Array = []
		for s: Variant in world.weapons.slots[i]:
			weapons.append(s.def.id)
		var skills: Array = []
		for s: Variant in world.skills.slots[i]:
			skills.append(s.def.id)
		v.set_weapons(weapons)
		v.set_skills(skills)
		var fx := Robot3DFxView.new()
		v.add_child(fx)
		fx.setup(world, i, v, v.look, world.robots[i].size, -world.robots[i].rest_height())
		var flame = world.weapons.flame_slot(i)
		fx.set_flame(flame.def.get_fixed("range") if flame != null else 0.0)
		bodies.append(v)
		fx_views.append(fx)
		var tag := Tag.new()
		tag.proxy = battle.robots[i]
		tag.label.visible = false  # 文字は画面側（battle_screen）が2Dで重ねる
		tag.add_child(tag.label)
		add_child(tag)
		robot_views.append(tag)
	weapon_fx = Weapon3DFxView.new()
	add_child(weapon_fx)
	weapon_fx.setup(world)
	weapon_fx.robot_views = bodies
	_add_lights()
	camera = Camera3D.new()
	camera.fov = CAMERA_FOV
	camera.current = true
	add_child(camera)
	_log_read = world.log.size()
	_look_at = _midpoint()
	_update_camera(0.0)


func _process(delta: float) -> void:
	if world == null:
		return
	_time += delta
	for i: int in 2:
		bodies[i].boosting = world.skills.boosting(i)
		bodies[i].spinning = world.weapons.grinding[i]
		bodies[i].firing = weapon_fx.firing(i)
		robot_views[i].refresh()
	_read_log()
	_shake = maxf(0.0, _shake - SHAKE_DECAY * delta)
	if post != null:
		post.step(delta, _shake, 0.0)
	_update_camera(delta)


## 揺れの切っ掛けになる出来事を読む
func _read_log() -> void:
	while _log_read < world.log.size():
		var e: Dictionary = world.log[_log_read]
		_log_read += 1
		match str(e.get("type", "")):
			"ram":
				_shake = maxf(_shake, float(e.get("power", 0.0)))
			"lift", "strike":
				_shake = maxf(_shake, 0.4)
			"bumper":
				_shake = maxf(_shake, 0.45)
			"explode":
				_shake = maxf(_shake, 0.4 if float(e.get("damage", 0.0)) > 0.0 else 0.15)
			"self_destruct", "drum_explode":
				_shake = maxf(_shake, 1.0)
			"collapse":
				_shake = maxf(_shake, 0.6)


func _update_camera(delta: float) -> void:
	var half: float = float(stage.get("half_size", 15.0))
	_look_at = _look_at.lerp(_midpoint(), minf(1.0, CAMERA_FOLLOW * delta)) if delta > 0.0 else _midpoint()
	if camera_mode != ArenaView.CameraMode.FOLLOW:
		_sync_dev_camera(delta)
		return
	_cine_w = move_toward(_cine_w, _cine_target_w, delta * Look.CINE_CAMERA_SPEED)
	_cine_z = move_toward(_cine_z, _cine_target_z, delta * Look.CINE_CAMERA_SPEED)
	_punch = maxf(0.0, _punch - delta * Look.PUNCH_DECAY)
	var spread: float = Vector2(sim.robots[0].x - sim.robots[1].x, sim.robots[0].z - sim.robots[1].z).length()
	var dist: float = maxf(CAMERA_DIST_MIN, half * CAMERA_DIST_PER_HALF) + spread * CAMERA_SPREAD_PULL
	cam_dist = dist
	var target: Vector3 = _look_at.lerp(_cine_focus, _cine_w)
	var k: float = 1.0 - Look.CINE_ZOOM_MAX * _cine_z - Look.PUNCH_ZOOM * _punch
	var wobble := Vector3(sin(_time * 53.0), cos(_time * 47.0), sin(_time * 61.0)) \
		* (_shake * SHAKE_MAX + _punch * Look.PUNCH_SHAKE)
	camera.position = target + CAMERA_DIR * dist * k + wobble
	camera.look_at(target + wobble * 0.5)
	camera.fov = CAMERA_FOV - Look.PUNCH_FOV * _punch


func _midpoint() -> Vector3:
	var lim: float = float(stage.get("half_size", 15.0)) * CAMERA_LIMIT_RATIO
	var a: RefCounted = sim.robots[0]
	var b: RefCounted = sim.robots[1]
	var y: float = clampf((a.position().y + b.position().y) * 0.5, -2.0, 6.0)
	return Vector3(clampf((a.x + b.x) * 0.5, -lim, lim), y, clampf((a.z + b.z) * 0.5, -lim, lim))


func _add_lights() -> void:
	var env := Environment.new()
	HorizonView.configure_environment(env, HorizonView.theme(stage))
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.58, 0.65)
	env.ambient_light_energy = 0.6
	env.glow_enabled = true
	env.glow_intensity = GLOW_INTENSITY
	env.glow_strength = 1.0
	env.glow_bloom = 0.0
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	env.glow_hdr_threshold = GLOW_THRESHOLD
	for lv: int in 7:
		env.set_glow_level(lv, 1.0 if lv in GLOW_LEVELS else 0.0)
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	post = CinematicPost.new()
	post.env = env
	add_child(post)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 35, 0)
	sun.light_energy = 1.1
	sun.shadow_enabled = true
	add_child(sun)


# ---- 演出のカメラ（battle_director.gd が使う） ----

func set_cinematic(focus: Vector3, weight: float, zoom: float) -> void:
	_cine_focus = focus
	_cine_target_w = clampf(weight, 0.0, 1.0)
	_cine_target_z = clampf(zoom, 0.0, 1.0)


func clear_cinematic() -> void:
	_cine_target_w = 0.0
	_cine_target_z = 0.0


func punch(strength: float) -> void:
	_punch = maxf(_punch, clampf(strength, 0.0, 1.0))


# ---- 開発用のカメラ（平面のアリーナと同じ操作） ----

func dev_free_camera() -> void:
	if camera_mode == ArenaView.CameraMode.FOLLOW:
		cam_pivot = _look_at
		cam_yaw = atan2(CAMERA_DIR.x, CAMERA_DIR.z)
		cam_pitch = asin(clampf(CAMERA_DIR.normalized().y, -1.0, 1.0))
	camera_mode = ArenaView.CameraMode.FREE


func dev_orbit(dx: float, dy: float) -> void:
	dev_free_camera_keep_track()
	cam_yaw = wrapf(cam_yaw - dx, -PI, PI)
	cam_pitch = clampf(cam_pitch + dy, deg_to_rad(Look.DEV_CAM_PITCH_MIN_DEG), deg_to_rad(Look.DEV_CAM_PITCH_MAX_DEG))


func dev_pan(right: float, forward: float) -> void:
	dev_free_camera()
	var r := Vector3(cos(cam_yaw), 0.0, -sin(cam_yaw))
	var f := Vector3(-sin(cam_yaw), 0.0, -cos(cam_yaw))
	var lim: float = float(stage.get("half_size", 15.0)) + Look.DEV_CAM_PAN_MARGIN
	cam_pivot += r * right + f * forward
	cam_pivot.x = clampf(cam_pivot.x, -lim, lim)
	cam_pivot.z = clampf(cam_pivot.z, -lim, lim)


func dev_zoom(factor: float) -> void:
	dev_free_camera_keep_track()
	cam_dist = clampf(cam_dist * factor, Look.DEV_CAM_DIST_MIN, Look.DEV_CAM_DIST_MAX * 2.0)


func dev_track(i: int) -> void:
	dev_free_camera()
	track_index = clampi(i, 0, 1)
	camera_mode = ArenaView.CameraMode.TRACK


func dev_reset_camera() -> void:
	camera_mode = ArenaView.CameraMode.FOLLOW


func dev_free_camera_keep_track() -> void:
	if camera_mode == ArenaView.CameraMode.FOLLOW:
		dev_free_camera()


func _sync_dev_camera(delta: float) -> void:
	if camera_mode == ArenaView.CameraMode.TRACK:
		cam_pivot = cam_pivot.lerp(sim.robots[track_index].position(), minf(1.0, CAMERA_FOLLOW * 2.0 * delta))
	var dir := Vector3(sin(cam_yaw) * cos(cam_pitch), sin(cam_pitch), cos(cam_yaw) * cos(cam_pitch))
	camera.position = cam_pivot + dir * cam_dist
	camera.look_at(cam_pivot)
