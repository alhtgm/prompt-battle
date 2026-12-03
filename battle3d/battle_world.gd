# 3Dのバトル1試合の世界（docs/design-3d.md「全体構成」）。ステージの当たり判定と機体を置き、操縦の入力を受け取る。
# 段階1では地形と機体だけ。HP・武器・決着は段階2から足す。画面は持たない（view/arena3d/ が読んで描く）。
extends Node3D

const Data3D := preload("res://battle3d/data3d.gd")
const StageBuilder := preload("res://battle3d/stage_builder.gd")
const RobotBody := preload("res://battle3d/robot_body.gd")

var data: Data3D
var stage: Dictionary = {}
var robots: Array[RobotBody] = []
var stage_bodies: Array[StaticBody3D] = []


## ステージを組み立て、出る位置に robot_count 体の機体を置く（最大2体）
func setup(game_data: Data3D, stage_id: String, robot_count: int = 2) -> void:
	data = game_data
	stage = data.get_stage(stage_id)
	assert(not stage.is_empty(), "stages3d.json にないステージ：%s" % stage_id)
	stage_bodies = StageBuilder.build(self, stage)
	var spawns: Array = stage["spawns"]
	for i: int in clampi(robot_count, 0, spawns.size()):
		var r := RobotBody.new()
		r.name = "Robot%d" % i
		r.setup(data.robot_cfg(), float(data.cfg["gravity"]))
		add_child(r)
		robots.append(r)
		reset_robot(i)


## 操縦の入力を入れる（手動運転もCPUもここを通す）
func set_control(i: int, steer: float, throttle: float) -> void:
	robots[i].steer = clampf(steer, -1.0, 1.0)
	robots[i].throttle = clampf(throttle, -1.0, 1.0)


## 機体を出る位置へ戻す（止めて、まっすぐにする）
func reset_robot(i: int) -> void:
	var s: Dictionary = stage["spawns"][i]
	place_robot(i, Vector3(float(s["x"]), float(s.get("y", 0.0)), float(s["z"])), float(s["facing_deg"]))


## 機体を地面の高さ ground に置く。facing_deg は +x から +z へ回る向き（stages3d.json と同じ）
func place_robot(i: int, ground: Vector3, facing_deg: float) -> void:
	var r: RobotBody = robots[i]
	var xform := Transform3D(Basis(Vector3.UP, -deg_to_rad(facing_deg)),
		ground + Vector3(0, r.rest_height(), 0))
	r.global_transform = xform
	r.linear_velocity = Vector3.ZERO
	r.angular_velocity = Vector3.ZERO
	r.steer = 0.0
	r.throttle = 0.0
	# 物理の側の位置もすぐに合わせる（次の刻みを待たずに置き直す）
	PhysicsServer3D.body_set_state(r.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, xform)
	PhysicsServer3D.body_set_state(r.get_rid(), PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.ZERO)
	PhysicsServer3D.body_set_state(r.get_rid(), PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3.ZERO)


## 機体が落下線より下にいるか
func has_fallen(i: int) -> bool:
	return robots[i].global_position.y < float(data.cfg["fall_y"])
