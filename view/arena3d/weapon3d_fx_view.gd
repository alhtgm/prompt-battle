# 3D物理の実験の武器の見た目。飛んでいるロケット（BattleWorld.weapons.rockets を読む。撃った煙と煙の尾つき）と、
# 試合の記録の「体当たり」「ハンマーの当たり」「持ち上げ」「フックの命中」の火花、「爆発」の火の玉と煙（impact_fx.gd）を描く。
# チェーンフック（BattleWorld.hooks を読む）は、しまってあれば機体の前にフックだけ、出ていれば鎖でつないで描き、
# 引き寄せている間は引きずられる機体の足もとに火花を散らす。状態は書き換えない。
extends Node3D

const BattleWorld := preload("res://battle3d/battle_world.gd")
const Hook3D := preload("res://battle3d/hook_3d.gd")
const ImpactFx := preload("res://view/arena3d/impact_fx.gd")

## ロケットの胴・先と羽・噴射の色、噴射の光の強さと届く距離（m）
const ROCKET_COLOR := Color(0.85, 0.85, 0.8)
const ROCKET_TRIM_COLOR := Color(0.6, 0.12, 0.08)
const FLAME_COLOR := Color(1.0, 0.55, 0.15)
const ROCKET_LIGHT: float = 1.5
const ROCKET_LIGHT_RANGE: float = 2.5
## ロケットの尾（胴の中心から後ろへ m）。煙の尾はここから出る
const ROCKET_TAIL: float = 0.35
const LIFT_COLOR := Color(1.0, 0.85, 0.3)
## 持ち上げの光が広がって消えるまでの秒数と、最後の大きさ（m）
const LIFT_SEC: float = 0.3
const LIFT_SIZE: float = 1.6
## 火花の強さ（impact_fx.gd の power）：体当たりは これ + ぶつかった強さ（0〜1）、ほかは決まった強さ
const RAM_SPARK_MIN: float = 0.25
const STRIKE_SPARK: float = 1.0
const LIFT_SPARK: float = 0.5
const HOOK_SPARK: float = 0.6
## ハンマーの当たり・持ち上げで、当たった所のこれだけ下（m）に砂ぼこりを出す
const DUST_BELOW: float = 0.45
## チェーンフック：鎖の輪の色・間隔（m）・最大の数、フックの色
const CHAIN_COLOR := Color(0.32, 0.33, 0.35)
const LINK_SPACING: float = 0.2
const MAX_LINKS: int = 160
const HOOK_COLOR := Color(0.78, 0.74, 0.66)

var world: BattleWorld
## 火花・爆発・煙を出す係（impact_fx.gd）
var _impact: ImpactFx
## 機体ごとの {"chain": MultiMeshInstance3D, "head": Node3D, "drag": CPUParticles3D（引きずられる機体の足もとの火花）}
var _hook_views: Array[Dictionary] = []
var _rocket_views: Dictionary = {}
## ロケットごとの煙の尾（ロケットが消えても、出した煙が消えるまで _impact が預かる）
var _rocket_trails: Dictionary = {}
var _flashes: Array[Dictionary] = []
var _log_read: int = 0


func setup(target: BattleWorld) -> void:
	world = target
	_impact = ImpactFx.new()
	add_child(_impact)


func _process(delta: float) -> void:
	if world == null:
		return
	if _log_read > world.log.size():
		_log_read = 0  # やり直しで記録が消えた
	while _log_read < world.log.size():
		var e: Dictionary = world.log[_log_read]
		_log_read += 1
		if e["type"] == "explode":
			_impact.explosion(e["pos"])
		elif e["type"] == "ram":
			_impact.sparks(e["pos"], Vector3.UP, RAM_SPARK_MIN + float(e["power"]))
		elif e["type"] == "lift":
			_flash(e["pos"], LIFT_COLOR, LIFT_SEC, LIFT_SIZE)
			_impact.sparks(e["pos"], Vector3.UP, LIFT_SPARK)
			_impact.dust((e["pos"] as Vector3) + Vector3.DOWN * DUST_BELOW, LIFT_SPARK)
		elif e["type"] == "strike" and e["hit"]:
			_impact.sparks(e["pos"], Vector3.UP, STRIKE_SPARK)
			_impact.dust((e["pos"] as Vector3) + Vector3.DOWN * DUST_BELOW, STRIKE_SPARK)
		elif e["type"] == "hook" and e["hit"]:
			_impact.sparks(e["pos"], Vector3.UP, HOOK_SPARK)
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


## 飛んでいるロケットの数だけ見た目を置き、なくなったものは消す。撃った所に煙を出し、尾から煙を引く
func _update_rockets() -> void:
	var alive: Dictionary = {}
	var clock: float = float(Time.get_ticks_msec()) * 0.001
	for r in world.weapons.rockets:
		alive[r.id] = true
		var node: Node3D = _rocket_views.get(r.id)
		if node == null:
			node = _make_rocket()
			add_child(node)
			_rocket_views[r.id] = node
			var made: CPUParticles3D = _impact.make_trail()
			add_child(made)
			_rocket_trails[r.id] = made
			_impact.puff(r.pos, r.vel)
		node.global_position = r.pos
		if r.vel.length_squared() > 1e-4:
			node.look_at(r.pos + r.vel, Vector3.UP if absf(r.vel.normalized().y) < 0.99 else Vector3.RIGHT)
		(node.get_node("Flame") as Node3D).scale = Vector3(1.0, 0.8 + 0.25 * sin(clock * 61.0) * sin(clock * 37.0), 1.0)
		var trail: CPUParticles3D = _rocket_trails[r.id]
		trail.global_transform = node.global_transform.translated_local(Vector3(0, 0, ROCKET_TAIL))
		trail.emitting = true
	for id: Variant in _rocket_views.keys():
		if not alive.has(id):
			(_rocket_views[id] as Node3D).queue_free()
			_rocket_views.erase(id)
			var trail: CPUParticles3D = _rocket_trails[id]
			_rocket_trails.erase(id)
			trail.emitting = false
			_impact.keep(trail, trail.lifetime)


## ロケット：金属の胴、色の付いた先と4枚の羽、尾から後ろへ伸びる炎と小さな光。進む向きは -z
func _make_rocket() -> Node3D:
	var root := Node3D.new()
	var body := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = 0.11
	cap.height = 0.62
	body.mesh = cap
	body.rotation = Vector3(PI * 0.5, 0, 0)  # カプセルの長い向きを、進む向き（-z）にそろえる
	body.material_override = _metal(ROCKET_COLOR)
	root.add_child(body)
	var nose := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 0.105
	cone.height = 0.2
	nose.mesh = cone
	nose.rotation = Vector3(-PI * 0.5, 0, 0)  # 円すいの先（+y）を前（-z）へ
	nose.position = Vector3(0, 0, -0.36)
	nose.material_override = _metal(ROCKET_TRIM_COLOR)
	root.add_child(nose)
	for k: int in 4:
		var fin := MeshInstance3D.new()
		var fm := BoxMesh.new()
		fm.size = Vector3(0.02, 0.14, 0.16)
		fin.mesh = fm
		var a: float = PI * 0.5 * k
		fin.position = Vector3(sin(a) * 0.15, cos(a) * 0.15, 0.22)
		fin.rotation = Vector3(0, 0, -a)  # 羽の板を胴から外へ向ける
		fin.material_override = _metal(ROCKET_TRIM_COLOR)
		root.add_child(fin)
	var flame := MeshInstance3D.new()
	var fc := CylinderMesh.new()
	fc.top_radius = 0.0
	fc.bottom_radius = 0.09
	fc.height = 0.45
	flame.mesh = fc
	flame.name = "Flame"
	flame.rotation = Vector3(PI * 0.5, 0, 0)  # 円すいの先（+y）を後ろ（+z）へ
	flame.position = Vector3(0, 0, 0.31 + 0.225)
	flame.material_override = ImpactFx.glow(Color(FLAME_COLOR, 0.85))
	root.add_child(flame)
	var light := OmniLight3D.new()
	light.light_color = FLAME_COLOR
	light.light_energy = ROCKET_LIGHT
	light.omni_range = ROCKET_LIGHT_RANGE
	light.shadow_enabled = false
	light.position = Vector3(0, 0, 0.5)
	root.add_child(light)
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
		# 引き寄せている間は、引きずられる機体の足もとに火花
		var drag: CPUParticles3D = _hook_views[i]["drag"]
		drag.emitting = h.equipped and h.state == Hook3D.PULLING and h.target >= 0 and h.target < world.robots.size()
		if drag.emitting:
			var victim = world.robots[h.target]
			drag.global_position = victim.global_position + Vector3.DOWN * victim.size.y * 0.5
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
	var drag: CPUParticles3D = _impact.make_drag_sparks()
	add_child(drag)
	return {"chain": chain, "head": head, "drag": drag}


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
