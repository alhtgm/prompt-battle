# 3D物理の実験の武器の見た目。飛んでいるロケット（BattleWorld.weapons.rockets を読む）と、
# 試合の記録の「爆発」「持ち上げ」「ハンマーの当たり」から出す一瞬の光を描く。状態は書き換えない。
extends Node3D

const BattleWorld := preload("res://battle3d/battle_world.gd")

const ROCKET_COLOR := Color(0.85, 0.85, 0.8)
const FLAME_COLOR := Color(1.0, 0.55, 0.15)
const BLAST_COLOR := Color(1.0, 0.6, 0.2)
const LIFT_COLOR := Color(1.0, 0.85, 0.3)
## 爆発・持ち上げの光が広がって消えるまでの秒数と、最後の大きさ（m）
const BLAST_SEC: float = 0.45
const BLAST_SIZE: float = 3.0
const LIFT_SEC: float = 0.3
const LIFT_SIZE: float = 1.6
## ハンマーが当たったときの光（色・消えるまでの秒数・最後の大きさ m）
const STRIKE_COLOR := Color(1.0, 0.7, 0.35)
const STRIKE_SEC: float = 0.25
const STRIKE_SIZE: float = 2.0

var world: BattleWorld
var _rocket_views: Dictionary = {}
var _flashes: Array[Dictionary] = []
var _log_read: int = 0


func setup(target: BattleWorld) -> void:
	world = target


func _process(delta: float) -> void:
	if world == null:
		return
	if _log_read > world.log.size():
		_log_read = 0  # やり直しで記録が消えた
	while _log_read < world.log.size():
		var e: Dictionary = world.log[_log_read]
		_log_read += 1
		if e["type"] == "explode":
			_flash(e["pos"], BLAST_COLOR, BLAST_SEC, BLAST_SIZE)
		elif e["type"] == "lift":
			_flash(e["pos"], LIFT_COLOR, LIFT_SEC, LIFT_SIZE)
		elif e["type"] == "strike" and e["hit"]:
			_flash(e["pos"], STRIKE_COLOR, STRIKE_SEC, STRIKE_SIZE)
	_update_rockets()
	for k: int in range(_flashes.size() - 1, -1, -1):
		var fl: Dictionary = _flashes[k]
		fl["t"] = float(fl["t"]) + delta
		var u: float = float(fl["t"]) / float(fl["sec"])
		var mi: MeshInstance3D = fl["node"]
		if u >= 1.0:
			mi.queue_free()
			_flashes.remove_at(k)
			continue
		mi.scale = Vector3.ONE * lerpf(0.2, float(fl["size"]), sqrt(u))
		(mi.material_override as StandardMaterial3D).albedo_color.a = 1.0 - u


## 飛んでいるロケットの数だけ見た目を置き、なくなったものは消す
func _update_rockets() -> void:
	var alive: Dictionary = {}
	for r in world.weapons.rockets:
		alive[r.id] = true
		var node: Node3D = _rocket_views.get(r.id)
		if node == null:
			node = _make_rocket()
			add_child(node)
			_rocket_views[r.id] = node
		node.global_position = r.pos
		if r.vel.length_squared() > 1e-4:
			node.look_at(r.pos + r.vel, Vector3.UP if absf(r.vel.normalized().y) < 0.99 else Vector3.RIGHT)
	for id: Variant in _rocket_views.keys():
		if not alive.has(id):
			(_rocket_views[id] as Node3D).queue_free()
			_rocket_views.erase(id)


func _make_rocket() -> Node3D:
	var root := Node3D.new()
	var body := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = 0.12
	cap.height = 0.6
	body.mesh = cap
	body.rotation = Vector3(PI * 0.5, 0, 0)  # カプセルの長い向きを、進む向き（-z）にそろえる
	body.material_override = _unshaded(ROCKET_COLOR)
	root.add_child(body)
	var flame := MeshInstance3D.new()
	var sp := SphereMesh.new()
	sp.radius = 0.14
	sp.height = 0.28
	flame.mesh = sp
	flame.position = Vector3(0, 0, 0.35)
	flame.material_override = _unshaded(FLAME_COLOR)
	root.add_child(flame)
	return root


func _flash(pos: Vector3, color: Color, sec: float, size: float) -> void:
	var mi := MeshInstance3D.new()
	var sp := SphereMesh.new()
	sp.radius = 0.5
	sp.height = 1.0
	mi.mesh = sp
	var m := _unshaded(color)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mi.material_override = m
	add_child(mi)
	mi.global_position = pos
	_flashes.append({"node": mi, "t": 0.0, "sec": sec, "size": size})


static func _unshaded(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = color
	return m
