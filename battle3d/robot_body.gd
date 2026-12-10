# 機体1体の物理（docs/design-3d.md「機体（アーケード式）」）。箱1つの剛体を、四隅から下へ飛ばす光線とバネで浮かせ、
# 接地しているときだけ「走る・曲がる・横滑りを止める」を効かせる。空中では物理のまま飛び、転がる。前は +x。
# 機敏な操作（agile。試走場の EXモードを手で運転するときだけ）では、加速なしで move_dir の向きへすぐ動き、体を進む向きへすばやく向け、
# 離すとすぐ止まる。空中でも押した向きへ動かせ、跳ぶ（agile_jump）ことができる。
extends RigidBody3D

const StageBuilder := preload("res://battle3d/stage_builder.gd")

## 操縦の入力。steer は +1 で左（上から見て反時計回り）、throttle は +1 で前・-1 で後ろ
var steer: float = 0.0
var throttle: float = 0.0
## 壊れた・試合が終わったなどで、操縦が効かない
var disabled: bool = false
## 体当たりを受けたあと滑る残り秒数と、その間に操縦と横滑りの止め方が効く割合（BattleWorld が入れる）
var slide_t: float = 0.0
var slide_control: float = 1.0
## 跳ね板で跳んでいる間だけ、重力にかける倍率（同じ放物線を速く描かせる。着地したら 1 に戻る）
var jump_gravity_mult: float = 1.0
var _base_gravity_scale: float = 1.0
var _jump_airborne: bool = false
## スキル（ブースター）で上がる、最高速度の倍率と、加速の倍率（BattleWorld のスキルが入れる。ふだんは 1）
var speed_mult: float = 1.0
var accel_mult: float = 1.0
## 機敏な操作（手で運転する側が毎刻み入れる）：使うか、動きたい向きと強さ（水平、長さ 0〜1）、速さ（m/s）、
## 向きを変える速さの上限（ラジアン/秒）と倍率、空中で押した向きの速さへ近づく割合（1秒あたり）
var agile: bool = false
var move_dir: Vector3 = Vector3.ZERO
var agile_speed: float = 0.0
var agile_turn_rate: float = 0.0
var agile_turn_gain: float = 0.0
var agile_air_response: float = 0.0

## 直近の刻みで地面に届いた光線の割合（0〜1）と、地面の向きの平均
var ground_ratio: float = 0.0
var ground_normal: Vector3 = Vector3.UP

var size: Vector3 = Vector3.ONE
var _cfg: Dictionary = {}
## 光線を出す四隅（機体の原点から見た位置）
var _ray_origins: Array[Vector3] = []
var _rest_len: float = 0.0
var _ray_len: float = 0.0
var _spring_k: float = 0.0
var _spring_c: float = 0.0


## cfg は rules.json の battle3d.robot、gravity は battle3d.gravity
## 試走場で胴体と足回りを替えたときは、もう一度呼んで作り直す（前の当たり判定と光線は捨てる）
func setup(cfg: Dictionary, gravity: float) -> void:
	_cfg = cfg
	for c: Node in get_children():
		if c is CollisionShape3D:
			remove_child(c)
			c.free()
	_ray_origins.clear()
	var s: Array = cfg["size"]
	size = Vector3(float(s[0]), float(s[1]), float(s[2]))
	mass = float(cfg["mass"])
	collision_layer = StageBuilder.LAYER_ROBOT
	collision_mask = StageBuilder.LAYER_STAGE | StageBuilder.LAYER_ROBOT | StageBuilder.LAYER_PROP
	continuous_cd = true
	can_sleep = false
	# 機体どうしの接触を BattleWorld が知るため（体当たり、詰まり）
	contact_monitor = true
	max_contacts_reported = 4
	angular_damp = float(cfg["angular_damp"])
	linear_damp = float(cfg["linear_damp"])
	var default_g: float = float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
	gravity_scale = gravity / maxf(default_g, 0.001)
	_base_gravity_scale = gravity_scale
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0, -size.y * 0.5 + size.y * float(cfg["com_height_ratio"]), 0)
	var mat := PhysicsMaterial.new()
	mat.friction = float(cfg["friction"])
	mat.bounce = float(cfg["bounce"])
	physics_material_override = mat

	var cs := CollisionShape3D.new()
	cs.shape = _sled_shape(size, float(cfg["chamfer"]))
	add_child(cs)

	var spread: float = float(cfg["ray_spread"])
	var inset: float = float(cfg["ray_inset"])
	var y0: float = -size.y * 0.5 + inset
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_ray_origins.append(Vector3(sx * size.x * 0.5 * spread, y0, sz * size.z * 0.5 * spread))
	_rest_len = inset + float(cfg["ride_height"])
	_ray_len = _rest_len + float(cfg["ray_extra"])
	# バネ4本で重さを支える。揺れの速さと減衰の割合から、重さによらない固さを決める
	var omega: float = TAU * float(cfg["spring_hz"])
	_spring_k = mass * omega * omega / 4.0
	_spring_c = 2.0 * float(cfg["spring_damping"]) * mass * omega / 4.0


## 底の4辺を斜めに削った箱（そり形）。低い段差の角に当たっても、斜めの面で押し上げられて乗り上げる
static func _sled_shape(s: Vector3, chamfer: float) -> ConvexPolygonShape3D:
	var hx: float = s.x * 0.5
	var hy: float = s.y * 0.5
	var hz: float = s.z * 0.5
	var c: float = clampf(chamfer, 0.0, minf(minf(hx, hz), s.y) * 0.9)
	var pts := PackedVector3Array()
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			pts.append(Vector3(sx * hx, hy, sz * hz))
			pts.append(Vector3(sx * hx, -hy + c, sz * hz))
			pts.append(Vector3(sx * (hx - c), -hy, sz * (hz - c)))
	var shape := ConvexPolygonShape3D.new()
	shape.points = pts
	return shape


## 跳ね板で跳ぶ：着地するまで重力を mult 倍にする
func start_jump(mult: float) -> void:
	jump_gravity_mult = maxf(mult, 0.01)
	gravity_scale = _base_gravity_scale * jump_gravity_mult
	_jump_airborne = false


## 跳んでいる間：一度地面を離れてから、また地面に着いたら重力を戻す
func _update_jump(hits: int) -> void:
	if jump_gravity_mult == 1.0:
		return
	if hits == 0:
		_jump_airborne = true
	elif _jump_airborne:
		jump_gravity_mult = 1.0
		gravity_scale = _base_gravity_scale
		_jump_airborne = false


## 今の性能の値（battle3d.robot に胴体と足回りの倍率をかけたもの）
func cfg() -> Dictionary:
	return _cfg


## 機敏な操作で跳ぶ：上向きの速さを speed にする（重さによらず同じ高さまで跳ぶ）
func agile_jump(speed: float) -> void:
	var v: Vector3 = linear_velocity
	v.y = maxf(v.y, 0.0) * 0.3 + speed
	linear_velocity = v


## 地面に置いたときの、機体の中心の高さ（地面からの）
func rest_height() -> float:
	return size.y * 0.5 + float(_cfg["ride_height"])


## 上の向きが真上からどれだけ傾いているか（0 が水平、1 が真横、2 が真っ逆さま）
func tilt() -> float:
	return 1.0 - global_transform.basis.y.normalized().dot(Vector3.UP)


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	var dt: float = state.step
	slide_t = maxf(0.0, slide_t - dt)
	var xform: Transform3D = state.transform
	var up: Vector3 = xform.basis.y.normalized()
	var space: PhysicsDirectSpaceState3D = state.get_space_state()
	var hits: int = 0
	var normal_sum := Vector3.ZERO
	for o: Vector3 in _ray_origins:
		var from: Vector3 = xform * o
		var to: Vector3 = from - up * _ray_len
		var q := PhysicsRayQueryParameters3D.create(from, to, StageBuilder.LAYER_STAGE, [get_rid()])
		var hit: Dictionary = space.intersect_ray(q)
		if hit.is_empty():
			continue
		hits += 1
		normal_sum += hit["normal"]
		var dist: float = from.distance_to(hit["position"])
		var compression: float = _rest_len - dist
		if compression <= 0.0:
			continue  # 光線は届いたが、バネは伸びきっている（押し上げない）
		var offset: Vector3 = from - xform.origin
		var v_point: Vector3 = state.linear_velocity + state.angular_velocity.cross(offset)
		var f: float = _spring_k * compression - _spring_c * v_point.dot(up)
		if f > 0.0:
			state.apply_force(up * f, offset)
	ground_ratio = float(hits) / float(_ray_origins.size())
	_update_jump(hits)
	ground_normal = normal_sum.normalized() if hits > 0 else Vector3.UP
	if disabled:
		return  # 壊れた機体は動かない
	if agile:
		_agile(state, xform, dt, hits > 0)
		return
	if hits == 0:
		return  # 空中では操縦が効かない
	_drive(state, xform, dt)


## 機敏な操作：水平の速さを、押した向き × 速さへすぐ合わせる（地上）か、だんだん近づける（空中）。体は進む向きへすばやく向ける
func _agile(state: PhysicsDirectBodyState3D, xform: Transform3D, dt: float, grounded: bool) -> void:
	var lin: Vector3 = state.linear_velocity
	var want: Vector3 = Vector3(move_dir.x, 0.0, move_dir.z) * agile_speed
	if grounded and slide_t <= 0.0:
		lin.x = want.x
		lin.z = want.z
	else:
		var k: float = minf(1.0, agile_air_response * dt)
		lin.x = lerpf(lin.x, want.x, k)
		lin.z = lerpf(lin.z, want.z, k)
	state.linear_velocity = lin
	var av: Vector3 = state.angular_velocity
	var target_yaw: float = 0.0
	var flat := Vector3(move_dir.x, 0.0, move_dir.z)
	if flat.length_squared() > 1e-4:
		var fwd := Vector3(xform.basis.x.x, 0.0, xform.basis.x.z)
		if fwd.length_squared() > 1e-6:
			fwd = fwd.normalized()
			var ang: float = atan2(fwd.cross(flat.normalized()).y, fwd.dot(flat.normalized()))
			target_yaw = clampf(ang * agile_turn_gain, -agile_turn_rate, agile_turn_rate)
	av.y = target_yaw
	if grounded:
		# 傾きの揺れはすぐ止める（ぶれずに機敏に）
		av.x *= 0.5
		av.z *= 0.5
	state.angular_velocity = av


## 接地の割合に応じて、走る・横滑りを止める・曲がるを速さに直接効かせる（重さによらず同じ手触りにするため）
func _drive(state: PhysicsDirectBodyState3D, xform: Transform3D, dt: float) -> void:
	var g: float = ground_ratio * (slide_control if slide_t > 0.0 else 1.0)
	var n: Vector3 = ground_normal
	var fwd: Vector3 = xform.basis.x
	fwd = (fwd - n * fwd.dot(n))
	if fwd.length_squared() < 1e-6:
		return  # 鼻先が地面に垂直（立っている）
	fwd = fwd.normalized()
	var side: Vector3 = n.cross(fwd).normalized()
	var lin: Vector3 = state.linear_velocity

	var t: float = clampf(throttle, -1.0, 1.0)
	var max_speed: float = float(_cfg["max_speed"]) * speed_mult
	var target: float = t * max_speed * (float(_cfg["reverse_mult"]) if t < 0.0 else 1.0)
	var v_f: float = lin.dot(fwd)
	var dv: float = 0.0
	if t != 0.0 and v_f * target > 0.0 and absf(v_f) > absf(target):
		# 坂を下るなどで、踏んでいる向きに最高速度を超えた分は、ゆっくりしか落とさない（勢いを体当たりに使えるように）
		dv = -(v_f - target) * minf(1.0, float(_cfg["overspeed_drag"]) * dt)
	else:
		var step_max: float = float(_cfg["max_accel"]) * accel_mult * dt
		dv = clampf((target - v_f) * minf(1.0, float(_cfg["drive_response"]) * accel_mult * dt), -step_max, step_max)
	lin += fwd * dv * g

	var v_s: float = lin.dot(side)
	lin -= side * v_s * minf(1.0, float(_cfg["grip"]) * dt) * g
	state.linear_velocity = lin

	var av: Vector3 = state.angular_velocity
	var yaw: float = av.dot(n)
	var target_yaw: float = clampf(steer, -1.0, 1.0) * deg_to_rad(float(_cfg["turn_rate_deg"]))
	av += n * (target_yaw - yaw) * minf(1.0, float(_cfg["turn_response"]) * dt) * g
	state.angular_velocity = av
