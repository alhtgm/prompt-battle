# 3D物理の実験の武器の見た目。飛んでいるロケット（BattleWorld.weapons.rockets を読む）と、
# 試合の記録の「爆発」「持ち上げ」「ハンマーの当たり」「フックの命中」から出す一瞬の光を描く。
# チェーンフック（BattleWorld.hooks を読む）は、しまってあれば機体の前にフックだけ、出ていれば鎖でつないで描く。状態は書き換えない。
extends Node3D

const BattleWorld := preload("res://battle3d/battle_world.gd")
const Hook3D := preload("res://battle3d/hook_3d.gd")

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
## チェーンフック：鎖の輪の色・間隔（m）・最大の数、フックの色、命中の光
const CHAIN_COLOR := Color(0.32, 0.33, 0.35)
const LINK_SPACING: float = 0.2
const MAX_LINKS: int = 160
const HOOK_COLOR := Color(0.78, 0.74, 0.66)
const HOOK_HIT_COLOR := Color(1.0, 0.9, 0.5)
const HOOK_HIT_SEC: float = 0.2
const HOOK_HIT_SIZE: float = 1.4

var world: BattleWorld
## 機体ごとの {"chain": MultiMeshInstance3D, "head": Node3D}
var _hook_views: Array[Dictionary] = []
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
		elif e["type"] == "hook" and e["hit"]:
			_flash(e["pos"], HOOK_HIT_COLOR, HOOK_HIT_SEC, HOOK_HIT_SIZE)
	_update_rockets()
	_update_hooks()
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


## チェーンフック：外していれば隠す。しまってあれば機体の前にフックだけ、出ていれば出口から先まで鎖を並べる
func _update_hooks() -> void:
	if world.hooks == null:
		return
	while _hook_views.size() < world.hooks.hooks.size():
		_hook_views.append(_make_hook_view())
	for i: int in mini(world.hooks.hooks.size(), world.robots.size()):
		var h = world.hooks.hooks[i]
		var chain: MultiMeshInstance3D = _hook_views[i]["chain"]
		var head: Node3D = _hook_views[i]["head"]
		head.visible = h.equipped
		chain.visible = h.equipped and h.state != Hook3D.IDLE
		if not h.equipped:
			continue
		var from: Vector3 = world.hooks.muzzle(i)
		var fwd: Vector3 = Hook3D._forward(world.robots[i])
		if h.state == Hook3D.IDLE:
			_point(head, from, fwd)
			continue
		var span: Vector3 = h.tip - from
		var d: Vector3 = span.normalized() if span.length_squared() > 1e-4 else fwd
		_point(head, h.tip, d)
		var mm: MultiMesh = chain.multimesh
		var n: int = mini(int(span.length() / LINK_SPACING), MAX_LINKS)
		mm.visible_instance_count = n
		# 輪の面が鎖の向きを含むように置き、1つおきに鎖の向きのまわりで 90° 回す
		var side: Vector3 = d.cross(Vector3.UP)
		side = side.normalized() if side.length_squared() > 1e-4 else Vector3.FORWARD
		var up: Vector3 = side.cross(d).normalized()
		for k: int in n:
			var y: Vector3 = up if k % 2 == 0 else side
			var b := Basis(d * 1.5, y, d.cross(y))
			mm.set_instance_transform(k, Transform3D(b, from + d * (LINK_SPACING * (k + 0.5))))


## フックを pos に置き、先を dir へ向ける（フックの先は -z）
static func _point(node: Node3D, pos: Vector3, dir: Vector3) -> void:
	node.global_position = pos
	if dir.length_squared() > 1e-4:
		node.look_at(pos + dir, Vector3.UP if absf(dir.normalized().y) < 0.99 else Vector3.RIGHT)


func _make_hook_view() -> Dictionary:
	var chain := MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var link := TorusMesh.new()
	link.inner_radius = 0.045
	link.outer_radius = 0.1
	link.rings = 12
	link.ring_segments = 6
	mm.mesh = link
	mm.instance_count = MAX_LINKS
	mm.visible_instance_count = 0
	chain.multimesh = mm
	chain.material_override = _metal(CHAIN_COLOR)
	add_child(chain)
	var head := Node3D.new()
	# 根元の輪と軸、とがった先、後ろへ反った2本のかえし
	var shank := MeshInstance3D.new()
	var shank_mesh := BoxMesh.new()
	shank_mesh.size = Vector3(0.09, 0.09, 0.4)
	shank.mesh = shank_mesh
	shank.material_override = _metal(HOOK_COLOR)
	head.add_child(shank)
	var tip := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 0.13
	cone.height = 0.28
	tip.mesh = cone
	tip.rotation = Vector3(-PI * 0.5, 0, 0)  # 円すいの先（+y）を前（-z）へ
	tip.position = Vector3(0, 0, -0.32)
	tip.material_override = _metal(HOOK_COLOR)
	head.add_child(tip)
	for s: float in [-1.0, 1.0]:
		var barb := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.06, 0.06, 0.3)
		barb.mesh = bm
		barb.rotation = Vector3(0, s * deg_to_rad(35.0), 0)
		barb.position = Vector3(s * 0.1, 0, -0.12)
		barb.material_override = _metal(HOOK_COLOR)
		head.add_child(barb)
	add_child(head)
	return {"chain": chain, "head": head}


static func _metal(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.metallic = 0.7
	m.roughness = 0.4
	return m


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
