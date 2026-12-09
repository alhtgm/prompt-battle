# 機体1体の物理（docs/design-3d.md「機体（アーケード式）」）。箱1つの剛体を、四隅から下へ飛ばす光線とバネで浮かせ、
# 接地しているときだけ「走る・曲がる・横滑りを止める」を効かせる。空中では物理のまま飛び、転がる。前は +x。
# ジェットパック（jet）を噴かしている間は、上限の高さまで上り、空中でも少しだけ操縦が効く。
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
## スキル（ブースター）で上がる、最高速度の倍率と、加速の倍率（BattleWorld のスキルが入れる。ふだんは 1）
var speed_mult: float = 1.0
var accel_mult: float = 1.0
## ジェットパックを噴かしているか（手動運転の Space 長押し。BattleWorld.set_jet が入れる）と、
## その数値（rules.json の battle3d.jetpack。空なら噴かせない）
var jet: bool = false
var jet_cfg: Dictionary = {}
## ジェットパックを付けているか。外していると噴かせない（BattleWorld.set_jetpack が入れる）
var has_jetpack: bool = true
## チェーンフックで引き寄せられている間は、操縦・ジェットパックを無視して pull_velocity で動く（hook_3d.gd が入れる）
var pulled: bool = false
var pull_velocity: Vector3 = Vector3.ZERO

## 直近の刻みで地面に届いた光線の割合（0〜1）と、地面の向きの平均
var ground_ratio: float = 0.0
var ground_normal: Vector3 = Vector3.UP

var size: Vector3 = Vector3.ONE
var _cfg: Dictionary = {}
## 当たり判定の形（フレームを替えると作り直す）
var _shape: CollisionShape3D = null
## 光線を出す四隅（機体の原点から見た位置）
var _ray_origins: Array[Vector3] = []
var _rest_len: float = 0.0
var _ray_len: float = 0.0
var _spring_k: float = 0.0
var _spring_c: float = 0.0


## cfg は rules.json の battle3d.robot（フレームの値を入れたもの。Data3D.robot_cfg_for）、gravity は battle3d.gravity
func setup(cfg: Dictionary, gravity: float) -> void:
	collision_layer = StageBuilder.LAYER_ROBOT
	collision_mask = StageBuilder.LAYER_STAGE | StageBuilder.LAYER_ROBOT
	continuous_cd = true
	can_sleep = false
	# 機体どうしの接触を BattleWorld が知るため（体当たり、詰まり）
	contact_monitor = true
	max_contacts_reported = 4
	var default_g: float = float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
	gravity_scale = gravity / maxf(default_g, 0.001)
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	apply_cfg(cfg)


## 機体の数値を入れ直す（フレームを替えたとき）。重さ・大きさ・重心・当たり判定の形・光線とバネを作り直す
func apply_cfg(cfg: Dictionary) -> void:
	_cfg = cfg
	var s: Array = cfg["size"]
	size = Vector3(float(s[0]), float(s[1]), float(s[2]))
	mass = float(cfg["mass"])
	angular_damp = float(cfg["angular_damp"])
	linear_damp = float(cfg["linear_damp"])
	center_of_mass = Vector3(0, -size.y * 0.5 + size.y * float(cfg["com_height_ratio"]), 0)
	var mat := PhysicsMaterial.new()
	mat.friction = float(cfg["friction"])
	mat.bounce = float(cfg["bounce"])
	physics_material_override = mat

	if _shape != null:
		remove_child(_shape)
		_shape.queue_free()
	_shape = CollisionShape3D.new()
	_shape.shape = _sled_shape(size, float(cfg["chamfer"]), float(cfg.get("wedge", 0.0)))
	add_child(_shape)

	_ray_origins.clear()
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


## 底の4辺を斜めに削った箱（そり形）。低い段差の角に当たっても、斜めの面で押し上げられて乗り上げる。
## wedge が 0 より大きいと、前の上の角を削って、上の真ん中から前の端へ下る斜面にする（くさび型。前の端の高さは 1 - wedge の割合）
static func _sled_shape(s: Vector3, chamfer: float, wedge: float = 0.0) -> ConvexPolygonShape3D:
	var hx: float = s.x * 0.5
	var hy: float = s.y * 0.5
	var hz: float = s.z * 0.5
	var c: float = clampf(chamfer, 0.0, minf(minf(hx, hz), s.y) * 0.9)
	var w: float = clampf(wedge, 0.0, 0.95)
	var pts := PackedVector3Array()
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			if sx > 0.0 and w > 0.0:
				pts.append(Vector3(hx, -hy + c + (s.y - c) * (1.0 - w), sz * hz))  # 斜面の下の端（前の端）
				pts.append(Vector3(0.0, hy, sz * hz))  # 斜面の上の端（上の真ん中）
			else:
				pts.append(Vector3(sx * hx, hy, sz * hz))
			pts.append(Vector3(sx * hx, -hy + c, sz * hz))
			pts.append(Vector3(sx * (hx - c), -hy, sz * (hz - c)))
	var shape := ConvexPolygonShape3D.new()
	shape.points = pts
	return shape


## 最高速度（フレームで違う。ブースターの倍率は入れない）
func top_speed() -> float:
	return float(_cfg["max_speed"])


## 付けているフレームのID（parts.json）
func frame_id() -> String:
	return str(_cfg.get("frame", ""))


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
	ground_normal = normal_sum.normalized() if hits > 0 else Vector3.UP
	if pulled:
		state.linear_velocity = pull_velocity  # 無理やり引き寄せる
		return
	if disabled:
		return  # 壊れた機体は動かない
	var jetting: bool = is_jetting()
	if jetting:
		_jet(state, xform, dt, hits == 0)
	if hits == 0 and not jetting:
		return  # 空中では操縦が効かない（ジェットパックを噴かしている間だけ air_control の割合で効く）
	var air: float = float(jet_cfg["air_control"]) if jetting else 0.0
	_drive(state, xform, dt, maxf(ground_ratio, air))


## ジェットパックを噴かしているか。外しているとき、数値がないとき、壊れたときは噴かない
func is_jetting() -> bool:
	return jet and has_jetpack and not disabled and not jet_cfg.is_empty()


## ジェットパック：上へ押し上げる。床（y = 0）から機体の中心までの高さが max_height に近づくほど上る速さを絞り、
## 上限で浮いたまま止まる（上限より上では押し上げない）。浮いている間は傾きを水平へ戻す
func _jet(state: PhysicsDirectBodyState3D, xform: Transform3D, dt: float, airborne: bool) -> void:
	var cap: float = float(jet_cfg["max_height"])
	var fade: float = maxf(float(jet_cfg["fade"]), 0.01)
	var target_vy: float = float(jet_cfg["climb_speed"]) * clampf((cap - xform.origin.y) / fade, -1.0, 1.0)
	var g: float = state.total_gravity.length()
	var vy: float = state.linear_velocity.y
	# 重さによらず同じ動きにするため、加速度で決めて重さを掛ける。下へは引かない（0 未満にしない）
	var a: float = clampf(g + (target_vy - vy) * float(jet_cfg["response"]), 0.0, g + float(jet_cfg["thrust_accel"]))
	state.apply_central_force(Vector3.UP * a * mass)
	if not airborne:
		return
	var av: Vector3 = state.angular_velocity
	var up: Vector3 = xform.basis.y.normalized()
	var yaw: Vector3 = Vector3.UP * av.dot(Vector3.UP)
	var want: Vector3 = up.cross(Vector3.UP) * float(jet_cfg["level_rate"])  # 水平へ戻る向きの回転
	state.angular_velocity = yaw + (av - yaw).lerp(want, minf(1.0, float(jet_cfg["level_response"]) * dt))


## 接地の割合（ジェットパックで浮いているときは air_control）に応じて、走る・横滑りを止める・曲がるを
## 速さに直接効かせる（重さによらず同じ手触りにするため）
func _drive(state: PhysicsDirectBodyState3D, xform: Transform3D, dt: float, control: float) -> void:
	var g: float = control * (slide_control if slide_t > 0.0 else 1.0)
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
