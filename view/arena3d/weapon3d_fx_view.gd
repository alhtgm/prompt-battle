# 3D物理の実験の武器とスキルの一瞬の見た目。飛んでいる弾（BattleWorld.weapons.rockets を読む。ロケットは弾体と炎、
# 機関銃は光る曳光弾）と、試合の記録から出す演出：爆発・持ち上げの光、スパイクとバンパーの当たりの閃光と火花、
# 機関銃の銃口の光と着弾の火花、衝撃波の広がる輪と土ぼこり、EMP の青い電気の球。状態は書き換えない。乱数は使わない。
# 明るさが 1 を超える色は、環境の光のにじみ（glow）で光が溢れて見える。
extends Node3D

const BattleWorld := preload("res://battle3d/battle_world.gd")

const ROCKET_COLOR := Color(0.85, 0.85, 0.8)
const FLAME_COLOR := Color(2.0, 1.1, 0.3)
const BLAST_COLOR := Color(1.0, 0.6, 0.2)
const LIFT_COLOR := Color(1.0, 0.85, 0.3)
const TRACER_COLOR := Color(3.0, 2.2, 0.9)
const MUZZLE_COLOR := Color(2.5, 1.8, 0.8)
const SPARK_COLOR := Color(2.4, 1.6, 0.6)
const IMPACT_COLOR := Color(2.0, 1.7, 1.2)
const SHOCK_COLOR := Color(0.9, 0.85, 0.75)
const DUST_COLOR := Color(0.55, 0.5, 0.42, 0.55)
const EMP_COLOR := Color(0.5, 0.8, 2.6)
## 爆発・持ち上げの光が広がって消えるまでの秒数と、最後の大きさ（m）
const BLAST_SEC: float = 0.45
const BLAST_SIZE: float = 3.0
const LIFT_SEC: float = 0.3
const LIFT_SIZE: float = 1.6
## 当たり（スパイク・バンパー）の閃光の秒数と大きさ、火花の数
const IMPACT_SEC: float = 0.18
const IMPACT_SIZE: float = 1.4
const IMPACT_SPARKS: int = 40
## 機関銃：曳光弾の長さと太さ、銃口の光の秒数と大きさ、着弾の火花の数
const TRACER_LEN: float = 1.4
const TRACER_WIDTH: float = 0.07
const MUZZLE_SEC: float = 0.06
const MUZZLE_SIZE: float = 0.55
const BULLET_SPARKS: int = 10
## 衝撃波・EMP の輪と球が広がる秒数
const SHOCK_SEC: float = 0.5
const EMP_SEC: float = 0.55
## 光（一瞬の照らす光）の届く距離と明るさ
const FLASH_LIGHT_RANGE: float = 6.0
const FLASH_LIGHT_ENERGY: float = 4.0

var world: BattleWorld
var _rocket_views: Dictionary = {}
## 広がって消える一瞬の見た目：{"node", "t", "sec", "size", "kind"（"flash" / "ring" / "shell" / "light" / "free"）}
var _flashes: Array[Dictionary] = []
var _log_read: int = 0
static var _spark_mesh: Mesh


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
		_on_event(e)
	_update_rockets()
	for k: int in range(_flashes.size() - 1, -1, -1):
		var fl: Dictionary = _flashes[k]
		fl["t"] = float(fl["t"]) + delta
		var u: float = float(fl["t"]) / float(fl["sec"])
		var node: Node3D = fl["node"]
		if u >= 1.0:
			node.queue_free()
			_flashes.remove_at(k)
			continue
		var size: float = float(fl["size"])
		match str(fl["kind"]):
			"flash":
				node.scale = Vector3.ONE * lerpf(0.2, size, sqrt(u))
				_fade(node, 1.0 - u)
			"ring":
				var r: float = lerpf(0.3, size, 1.0 - pow(1.0 - u, 3.0))
				node.scale = Vector3(r, 1.0 + 2.0 * (1.0 - u), r)
				_fade(node, 1.0 - u)
			"shell":
				node.scale = Vector3.ONE * lerpf(0.3, size, 1.0 - pow(1.0 - u, 2.0))
				_fade(node, (1.0 - u) * (1.0 - u))
			"light":
				(node as OmniLight3D).light_energy = FLASH_LIGHT_ENERGY * size * (1.0 - u) * (1.0 - u)


func _on_event(e: Dictionary) -> void:
	match str(e["type"]):
		"explode":
			_flash(e["pos"], BLAST_COLOR, BLAST_SEC, BLAST_SIZE)
			_light(e["pos"], BLAST_COLOR, BLAST_SEC, 1.5)
		"lift":
			_flash(e["pos"], LIFT_COLOR, LIFT_SEC, LIFT_SIZE)
		"strike", "bumper":
			var big: bool = str(e["type"]) == "bumper"
			_flash(e["pos"], IMPACT_COLOR, IMPACT_SEC, IMPACT_SIZE * (1.4 if big else 1.0))
			_sparks(e["pos"], Vector3.UP, IMPACT_SPARKS * (2 if big else 1), 80.0, 6.0, 13.0)
			_light(e["pos"], SPARK_COLOR, 0.2, 1.0)
		"shot":
			if str(e.get("kind", "rocket")) == "mg" and e.has("pos"):
				_flash(e["pos"], MUZZLE_COLOR, MUZZLE_SEC, MUZZLE_SIZE)
		"bullet_hit":
			var dir: Vector3 = e.get("dir", Vector3.FORWARD)
			_sparks(e["pos"], -dir + Vector3.UP * 0.5, BULLET_SPARKS, 50.0, 3.0, 8.0)
			if bool(e.get("direct", false)):
				_flash(e["pos"], IMPACT_COLOR, 0.08, 0.6)
		"skill":
			match str(e["behavior"]):
				"shockwave":
					_shockwave(e["pos"], float(e.get("range", 5.0)))
				"emp":
					_emp(e["pos"], float(e.get("range", 6.0)))


# ---- 飛んでいる弾 ----

## 飛んでいる弾の数だけ見た目を置き、なくなったものは消す
func _update_rockets() -> void:
	var alive: Dictionary = {}
	for r in world.weapons.rockets:
		alive[r.id] = true
		var node: Node3D = _rocket_views.get(r.id)
		if node == null:
			node = _make_tracer() if r.kind == "mg" else _make_rocket()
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
	flame.material_override = _glow(FLAME_COLOR)
	root.add_child(flame)
	return root


## 機関銃の弾：進む向き（-z）に細長く光る棒。先が明るく、後ろへ尾を引く
func _make_tracer() -> Node3D:
	var root := Node3D.new()
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(TRACER_WIDTH, TRACER_WIDTH, TRACER_LEN)
	mi.mesh = box
	mi.position = Vector3(0, 0, TRACER_LEN * 0.5)
	mi.material_override = _glow(TRACER_COLOR)
	root.add_child(mi)
	return root


# ---- 一瞬の見た目 ----

func _flash(pos: Vector3, color: Color, sec: float, size: float) -> void:
	var mi := MeshInstance3D.new()
	var sp := SphereMesh.new()
	sp.radius = 0.5
	sp.height = 1.0
	mi.mesh = sp
	mi.material_override = _glow(color)
	add_child(mi)
	mi.global_position = pos
	_flashes.append({"node": mi, "t": 0.0, "sec": sec, "size": size, "kind": "flash"})


## 一瞬だけ周りを照らす光（strength は明るさの倍率）
func _light(pos: Vector3, color: Color, sec: float, strength: float) -> void:
	var l := OmniLight3D.new()
	l.light_color = Color(color.r, color.g, color.b).clamp()
	l.omni_range = FLASH_LIGHT_RANGE
	l.light_energy = FLASH_LIGHT_ENERGY * strength
	add_child(l)
	l.global_position = pos + Vector3.UP * 0.5
	_flashes.append({"node": l, "t": 0.0, "sec": sec, "size": strength, "kind": "light"})


## 火花を一度だけ散らす（dir の向きへ、spread 度の広がり）
func _sparks(pos: Vector3, dir: Vector3, amount: int, spread: float, vmin: float, vmax: float) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.amount = amount
	p.lifetime = 0.5
	p.explosiveness = 1.0
	p.local_coords = false
	p.direction = dir.normalized() if dir.length_squared() > 1e-4 else Vector3.UP
	p.spread = spread
	p.initial_velocity_min = vmin
	p.initial_velocity_max = vmax
	p.gravity = Vector3(0, -18, 0)
	p.particle_flag_align_y = true
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.2
	p.mesh = _spark()
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1, 1, 1, 1))
	ramp.set_color(1, Color(1.0, 0.35, 0.1, 0.0))
	p.color_ramp = ramp
	add_child(p)
	p.global_position = pos
	p.emitting = true
	_flashes.append({"node": p, "t": 0.0, "sec": p.lifetime + 0.3, "size": 1.0, "kind": "free"})


## 衝撃波：床を広がる白い輪、外へ吹き飛ぶ土ぼこり、膨らんで消える薄い膜
func _shockwave(pos: Vector3, reach: float) -> void:
	var ground: Vector3 = pos + Vector3.DOWN * 0.4
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.9
	torus.outer_radius = 1.0
	torus.rings = 48
	ring.mesh = torus
	ring.material_override = _glow(SHOCK_COLOR * 2.0)
	add_child(ring)
	ring.global_position = ground
	_flashes.append({"node": ring, "t": 0.0, "sec": SHOCK_SEC, "size": reach, "kind": "ring"})
	_shell(pos, SHOCK_COLOR * 0.6, SHOCK_SEC * 0.8, reach * 2.0)
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.amount = 64
	p.lifetime = 0.9
	p.explosiveness = 1.0
	p.local_coords = false
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	p.emission_ring_axis = Vector3.UP
	p.emission_ring_radius = 0.8
	p.emission_ring_inner_radius = 0.6
	p.emission_ring_height = 0.1
	p.direction = Vector3(1, 0.15, 0)
	p.spread = 180.0
	p.flatness = 0.9
	p.initial_velocity_min = reach * 1.6
	p.initial_velocity_max = reach * 2.4
	p.damping_min = reach * 1.5
	p.damping_max = reach * 2.0
	p.gravity = Vector3(0, 0.5, 0)
	var q := QuadMesh.new()
	q.size = Vector2.ONE * 0.9
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = _soft_dot()
	q.material = m
	p.mesh = q
	var size := Curve.new()
	size.add_point(Vector2(0, 0.6))
	size.add_point(Vector2(1, 2.5))
	p.scale_amount_curve = size
	var ramp := Gradient.new()
	ramp.set_color(0, DUST_COLOR)
	ramp.set_color(1, Color(DUST_COLOR.r, DUST_COLOR.g, DUST_COLOR.b, 0.0))
	p.color_ramp = ramp
	add_child(p)
	p.global_position = ground
	p.emitting = true
	_flashes.append({"node": p, "t": 0.0, "sec": p.lifetime + 0.3, "size": 1.0, "kind": "free"})


## EMP：青い電気の球が広がり、床に青い輪、青い光と火花
func _emp(pos: Vector3, reach: float) -> void:
	_shell(pos, EMP_COLOR, EMP_SEC, reach * 2.0)
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.92
	torus.outer_radius = 1.0
	torus.rings = 48
	ring.mesh = torus
	ring.material_override = _glow(EMP_COLOR)
	add_child(ring)
	ring.global_position = pos + Vector3.DOWN * 0.4
	_flashes.append({"node": ring, "t": 0.0, "sec": EMP_SEC, "size": reach, "kind": "ring"})
	_light(pos, EMP_COLOR, EMP_SEC, 2.0)
	_sparks(pos, Vector3.UP, 50, 180.0, 4.0, 10.0)


## 膨らんで消える、縁ほど濃い球の膜（衝撃波・EMP）
func _shell(pos: Vector3, color: Color, sec: float, diameter: float) -> void:
	var mi := MeshInstance3D.new()
	var sp := SphereMesh.new()
	sp.radius = 0.5
	sp.height = 1.0
	sp.radial_segments = 32
	sp.rings = 16
	mi.mesh = sp
	var m := _glow(color)
	m.rim_enabled = false
	mi.material_override = m
	add_child(mi)
	mi.global_position = pos
	_flashes.append({"node": mi, "t": 0.0, "sec": sec, "size": diameter, "kind": "shell"})


## 見た目の濃さを a（0〜1）にする（足し合わせの材質は、色を暗くすると薄く見える）
static func _fade(node: Node3D, a: float) -> void:
	if node is MeshInstance3D:
		var m := (node as MeshInstance3D).material_override as StandardMaterial3D
		if m != null:
			m.albedo_color.a = clampf(a, 0.0, 1.0)


static func _spark() -> Mesh:
	if _spark_mesh == null:
		var b := BoxMesh.new()
		b.size = Vector3(0.035, 0.035, 0.2)
		b.material = _glow(SPARK_COLOR)
		_spark_mesh = b
	return _spark_mesh


static var _dot: GradientTexture2D


static func _soft_dot() -> GradientTexture2D:
	if _dot == null:
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		_dot = GradientTexture2D.new()
		_dot.gradient = g
		_dot.fill = GradientTexture2D.FILL_RADIAL
		_dot.fill_from = Vector2(0.5, 0.5)
		_dot.fill_to = Vector2(1.0, 0.5)
		_dot.width = 64
		_dot.height = 64
	return _dot


## 足し合わせで光る、影なしの材質（明るさが 1 を超える色も使える）
static func _glow(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.vertex_color_use_as_albedo = true
	m.albedo_color = color
	return m


static func _unshaded(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = color
	return m
