# 3D物理の実験の武器とスキルの一瞬の見た目。飛んでいる弾（BattleWorld.weapons.rockets を読む。ロケットは弾体と炎、
# 機関銃は光る曳光弾）と、試合の記録から出す演出：爆発・持ち上げの光、スパイクとバンパーの当たりの閃光と火花、
# 機関銃の銃口の光と着弾の火花、衝撃波（空気のゆがみ・土の壁・地割れ・飛ぶ石）、EMP（電気の膜・稲妻・青い火花・点滅する光）。
# 衝撃波は「重い力が押し広がる」、EMP は「電気が走って止める」と、形・色・動きをはっきり分ける。状態は書き換えない。乱数は使わない。
# 明るさが 1 を超える色は、環境の光のにじみ（glow）で光が溢れて見える。
extends Node3D

const BattleWorld := preload("res://battle3d/battle_world.gd")
const VfxKit := preload("res://view/arena3d/vfx_kit.gd")
const EMP_SHADER := preload("res://view/shaders/fx/fx_emp.gdshader")

const ROCKET_COLOR := Color(0.85, 0.85, 0.8)
const FLAME_COLOR := Color(2.0, 1.1, 0.3)
const BLAST_COLOR := Color(1.0, 0.6, 0.2)
const LIFT_COLOR := Color(1.0, 0.85, 0.3)
const TRACER_COLOR := Color(3.0, 2.2, 0.9)
const MUZZLE_COLOR := Color(2.5, 1.8, 0.8)
const SPARK_COLOR := Color(2.4, 1.6, 0.6)
const IMPACT_COLOR := Color(2.0, 1.7, 1.2)
const SHOCK_COLOR := Color(0.9, 0.85, 0.75)
const DUST_COLOR := Color(0.46, 0.38, 0.28, 0.95)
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
const TRACER_LEN: float = 1.6
const TRACER_WIDTH: float = 0.05
## 曳光弾の外側のにじみ（太さと明るさ）
const TRACER_GLOW_WIDTH: float = 0.16
const TRACER_GLOW_COLOR := Color(1.4, 0.7, 0.2, 0.5)
## 弾の見た目を、見た目の銃口から撃った弾の通り道へ寄せ終えるまでの秒数（試合の弾は機体の前から出る）
const TRACER_CONVERGE_SEC: float = 0.12
## 機関銃の発射（ゲームの作り方にならって重ねる）：銃口の光の円錐（長さの幅 m）、星形の閃光（大きさの幅 m）、
## 秒数、照らす光、まれに出る火花の割合、煙、薬莢の速さ（m/s）と落ちるまでの秒数
const MUZZLE_SEC: float = 0.05
const MUZZLE_CONE := Vector2(0.35, 0.65)
const MUZZLE_CONE_RADIUS: float = 0.09
const MUZZLE_SIZE := Vector2(0.45, 0.75)
const MUZZLE_LIGHT: float = 0.8
const MUZZLE_SPARK_CHANCE: float = 0.3
const MUZZLE_SMOKE := Vector2(0.25, 0.55)
const CASING_SPEED := Vector2(2.0, 3.5)
const CASING_SEC: float = 0.9
const CASING_COLOR := Color(0.85, 0.6, 0.2)
## 撃っていると見なす、最後に撃ってからの秒数（ガトリングの銃身を回す）
const FIRE_HOLD_SEC: float = 0.3
## 着弾：機体（金属）は白い閃光・速い火花・遅れて舞う遅い火花・金属片。床や壁は土煙・土の破片・まれに跳ね返りの火花・弾の跡
const BULLET_SPARKS: int = 10
const SLOW_SPARKS: int = 6
const RICOCHET_CHANCE: float = 0.35
const DIRT_COLOR := Color(0.55, 0.48, 0.38)
const MARK_SIZE: float = 0.16
const MARK_SEC: float = 5.0
const MARK_MAX: int = 48
## ドラム缶の爆発：火の玉の大きさ（m）と秒数、黒煙の粒の数、破片の数、焦げ跡の大きさ（m）
const DRUM_FIREBALL: float = 2.6
const DRUM_FIREBALL_SEC: float = 0.35
const DRUM_SMOKE: int = 7
const DRUM_DEBRIS: int = 12
const DRUM_SCORCH: float = 2.6
const DRUM_FIRE_COLOR := Color(2.0, 0.85, 0.22)
## 衝撃波・EMP の輪と球が広がる秒数
const SHOCK_SEC: float = 0.5
const EMP_SEC: float = 0.55
## 衝撃波：空気のゆがみの強さ（画面の幅に対する割合）、地割れの本数と残る秒数、飛ぶ石の数、土の壁の粒の数
const SHOCK_DISTORT: float = 0.04
const CRACKS: int = 9
const CRACK_SEC: float = 1.4
const CRACK_COLOR := Color(0.12, 0.1, 0.08)
const SHOCK_DEBRIS: int = 16
const SHOCK_DUST: int = 36
## 土の塊が広がって消えるまでの秒数と、大きさ（始め・終わり m）
const SHOCK_DUST_SEC: float = 1.1
const SHOCK_DUST_SIZE := Vector2(1.2, 3.4)
## EMP：稲妻の本数・折れ目の数・太さ（m）・描き直す間隔（秒）、電気の膜がふくらむ秒数、光の点滅の速さ（1秒あたり）
const EMP_BOLTS: int = 9
const EMP_KINKS: int = 8
const EMP_BOLT_WIDTH: float = 0.07
const EMP_REDRAW: float = 0.05
const EMP_GROW: float = 0.12
const EMP_STROBE_HZ: float = 22.0
## 光（一瞬の照らす光）の届く距離と明るさ
const FLASH_LIGHT_RANGE: float = 6.0
const FLASH_LIGHT_ENERGY: float = 4.0

var world: BattleWorld
var _rocket_views: Dictionary = {}
## 広がって消える一瞬の見た目：{"node", "t", "sec", "size", "kind"（"flash" / "ring" / "shell" / "light" / "free"）}
var _flashes: Array[Dictionary] = []
var _log_read: int = 0
static var _spark_mesh: Mesh
## 人型メカと同じエフェクトの部品箱（空気のゆがみ・石・火花）
var kit: VfxKit
## 機体の見た目（Robot3DView。見た目の銃口と薬莢の出口を聞く）。なければ試合の弾の位置から出す
var robot_views: Array = []
## 機体ごとの、最後に撃った時刻（試合の時間）
var _last_shot: Array[float] = [-100.0, -100.0]
## 曳光弾の見た目のずれ（弾の ID → {"off": 見た目の銃口との差, "age": 経った秒数}）
var _tracer_off: Dictionary = {}
## 床や壁に残る弾の跡（古いものから消す）
var _marks: Array[Dictionary] = []
## EMP の稲妻：{"node", "t", "sec", "pos", "reach", "seed", "redraw"}
var _bolts: Array[Dictionary] = []


func setup(target: BattleWorld) -> void:
	world = target
	kit = VfxKit.new()
	add_child(kit)


func _process(delta: float) -> void:
	if world == null:
		return
	if _log_read > world.log.size():
		_log_read = 0  # やり直しで記録が消えた
	while _log_read < world.log.size():
		var e: Dictionary = world.log[_log_read]
		_log_read += 1
		_on_event(e)
	_update_rockets(delta)
	_update_marks(delta)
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
			"strobe":
				# EMP の光：ちかちかと点いたり消えたりしながら弱まる
				var on: float = 1.0 if sin(float(fl["t"]) * EMP_STROBE_HZ * TAU) > -0.2 else 0.15
				(node as OmniLight3D).light_energy = FLASH_LIGHT_ENERGY * size * on * (1.0 - u)
			"puff":
				# 土の塊：はじめに一気に外へ押し出され、ゆっくり止まりながらふくらんで薄れる
				var e: float = 1.0 - pow(1.0 - u, 4.0)
				node.global_position = (fl["from"] as Vector3).lerp(fl["to"], e)
				node.scale = Vector3.ONE * lerpf(SHOCK_DUST_SIZE.x, SHOCK_DUST_SIZE.y, sqrt(u))
				var pm := (node as MeshInstance3D).material_override as StandardMaterial3D
				pm.albedo_color.a = DUST_COLOR.a * minf(1.0, u * 10.0) * (1.0 - u)
			"fade":
				_fade(node, 1.0 - u)
			"crack":
				# 地割れ：一気に走り、しばらく残って薄れる
				node.scale = Vector3(clampf(u * 8.0, 0.001, 1.0), 1.0, 1.0)
				var cm := (node as MeshInstance3D).material_override as StandardMaterial3D
				cm.albedo_color.a = 0.85 * (1.0 - smoothstep(0.5, 1.0, u))
			"emp":
				# 電気の膜：すばやくふくらみ、保ってから、瞬きながら消える
				var grow: float = minf(1.0, float(fl["t"]) / EMP_GROW)
				node.scale = Vector3.ONE * size * (1.0 - pow(1.0 - grow, 3.0))
				var em := (node as MeshInstance3D).material_override as ShaderMaterial
				var blink: float = 1.0 if u < 0.6 or fposmod(float(fl["t"]) * 31.0, 1.0) > 0.45 else 0.1
				em.set_shader_parameter("fade", 1.0 - smoothstep(0.55, 1.0, u))
				em.set_shader_parameter("flicker", blink)
	_update_bolts(delta)


func _on_event(e: Dictionary) -> void:
	match str(e["type"]):
		"explode":
			_flash(e["pos"], BLAST_COLOR, BLAST_SEC, BLAST_SIZE)
			_light(e["pos"], BLAST_COLOR, BLAST_SEC, 1.5)
		"lift":
			_flash(e["pos"], LIFT_COLOR, LIFT_SEC, LIFT_SIZE)
		"drum_explode":
			_drum_blast(e)
		"strike", "bumper":
			var big: bool = str(e["type"]) == "bumper"
			_flash(e["pos"], IMPACT_COLOR, IMPACT_SEC, IMPACT_SIZE * (1.4 if big else 1.0))
			_sparks(e["pos"], Vector3.UP, IMPACT_SPARKS * (2 if big else 1), 80.0, 6.0, 13.0)
			_light(e["pos"], SPARK_COLOR, 0.2, 1.0)
		"shot":
			if str(e.get("kind", "rocket")) == "mg" and e.has("pos"):
				var who: int = int(e["robot"])
				if who >= 0 and who < _last_shot.size():
					_last_shot[who] = float(e["t"])
				_muzzle_fx(e)
		"bullet_hit":
			_bullet_impact(e)
		"skill":
			match str(e["behavior"]):
				"shockwave":
					_shockwave(e["pos"], float(e.get("range", 5.0)))
				"emp":
					_emp(e["pos"], float(e.get("range", 6.0)))


# ---- 飛んでいる弾 ----

## 飛んでいる弾の数だけ見た目を置き、なくなったものは消す
func _update_rockets(delta: float) -> void:
	var alive: Dictionary = {}
	for r in world.weapons.rockets:
		alive[r.id] = true
		var node: Node3D = _rocket_views.get(r.id)
		if node == null:
			node = _make_tracer() if r.kind == "mg" else _make_rocket()
			add_child(node)
			_rocket_views[r.id] = node
			var mz: Variant = _visual_muzzle(r.owner, r.kind)
			if mz != null:
				_tracer_off[r.id] = {"off": (mz as Vector3) - r.pos, "age": 0.0}
		var shown: Vector3 = r.pos
		if _tracer_off.has(r.id):
			var to: Dictionary = _tracer_off[r.id]
			to["age"] = float(to["age"]) + delta
			shown += (to["off"] as Vector3) * maxf(0.0, 1.0 - float(to["age"]) / TRACER_CONVERGE_SEC)
		node.global_position = shown
		if r.vel.length_squared() > 1e-4:
			node.look_at(r.pos + r.vel, Vector3.UP if absf(r.vel.normalized().y) < 0.99 else Vector3.RIGHT)
	for id: Variant in _rocket_views.keys():
		if not alive.has(id):
			(_rocket_views[id] as Node3D).queue_free()
			_rocket_views.erase(id)
			_tracer_off.erase(id)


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
## 曳光弾：白く熱い芯と、その周りの橙のにじみ（後ろへ伸びる）
func _make_tracer() -> Node3D:
	var root := Node3D.new()
	for layer: Array in [[TRACER_WIDTH, TRACER_COLOR, 1.0], [TRACER_GLOW_WIDTH, TRACER_GLOW_COLOR, 0.8]]:
		var mi := MeshInstance3D.new()
		var cap := CapsuleMesh.new()
		cap.radius = float(layer[0]) * 0.5
		cap.height = TRACER_LEN * float(layer[2])
		cap.radial_segments = 8
		cap.rings = 2
		mi.mesh = cap
		mi.rotation = Vector3(PI * 0.5, 0, 0)  # カプセルの長い向きを、進む向きの逆（+z、後ろ）へ
		mi.position = Vector3(0, 0, TRACER_LEN * float(layer[2]) * 0.5)
		mi.material_override = _glow(layer[1])
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)
	return root


## 見た目の銃口（世界の位置）。kind は "mg" か "rocket"。見た目がなければ null
func _visual_muzzle(robot: int, kind: String) -> Variant:
	if robot < 0 or robot >= robot_views.size() or robot_views[robot] == null or not is_instance_valid(robot_views[robot]):
		return null
	return robot_views[robot].muzzle_global("weapon_" + kind)


## 機体 i が今撃っているか（最後に撃ってから FIRE_HOLD_SEC 秒以内）
func firing(i: int) -> bool:
	return i >= 0 and i < _last_shot.size() and world != null and world.time - _last_shot[i] < FIRE_HOLD_SEC


# ---- 機関銃の発射と着弾 ----

## 発射：銃口から前へ伸びる光の円錐（毎回長さと向きの回りを変える）、星形の閃光、照らす光、閃光の後ろの煙、まれに火花、
## 横の出口から飛び出す薬莢
func _muzzle_fx(e: Dictionary) -> void:
	var id: float = float(e.get("id", 0))
	var dir: Vector3 = (e.get("dir", Vector3.FORWARD) as Vector3).normalized()
	var mz: Variant = _visual_muzzle(int(e["robot"]), "mg")
	var at: Vector3 = mz if mz != null else e["pos"]
	var cone := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	var length: float = lerpf(MUZZLE_CONE.x, MUZZLE_CONE.y, 0.5 + 0.5 * _hash(id, 1.0))
	cm.top_radius = 0.0
	cm.bottom_radius = MUZZLE_CONE_RADIUS * (0.8 + 0.4 * absf(_hash(id, 2.0)))
	cm.height = length
	cm.radial_segments = 5  # 角のある円錐にして、炎の筋に見せる
	cone.mesh = cm
	cone.material_override = _glow(MUZZLE_COLOR)
	cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(cone)
	var up: Vector3 = Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT
	var basis := Basis.looking_at(dir, up) * Basis(Vector3.RIGHT, -PI * 0.5)  # 円柱の上（細い先）を前へ
	basis = basis * Basis(Vector3.UP, _hash(id, 3.0) * PI)
	cone.global_transform = Transform3D(basis, at + dir * length * 0.5)
	_flashes.append({"node": cone, "t": 0.0, "sec": MUZZLE_SEC, "size": 1.0, "kind": "fade"})
	var rays: float = 4.0 + float(int(absf(_hash(id, 4.0)) * 3.0))
	kit.flash(at, lerpf(MUZZLE_SIZE.x, MUZZLE_SIZE.y, absf(_hash(id, 5.0))), Color(1.0, 0.75, 0.35), MUZZLE_SEC, rays, 0.35)
	_light(at, MUZZLE_COLOR, MUZZLE_SEC * 1.5, MUZZLE_LIGHT)
	kit.smoke(at + dir * 0.15, 1, MUZZLE_SMOKE, 0.9, Color(0.7, 0.68, 0.65))
	if absf(_hash(id, 6.0)) < MUZZLE_SPARK_CHANCE:
		kit.sparks(at, dir, 4, Vector2(8.0, 14.0), Color(1.0, 0.6, 0.2), 0.18, 25.0, 4.0, 0.02, 0.18)
	var ej: Variant = robot_views[int(e["robot"])].eject_global("weapon_mg") if mz != null else null
	if ej != null:
		_casing(ej, dir)


## 薬莢1つ：出口から横・上へ回りながら飛び出し、落ちる
func _casing(at: Vector3, fwd: Vector3) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.amount = 1
	p.lifetime = CASING_SEC
	p.explosiveness = 1.0
	p.local_coords = false
	var side: Vector3 = fwd.cross(Vector3.UP).normalized()
	p.direction = (side + Vector3.UP * 0.9 - fwd * 0.3).normalized()
	p.spread = 18.0
	p.initial_velocity_min = CASING_SPEED.x
	p.initial_velocity_max = CASING_SPEED.y
	p.gravity = Vector3(0, -9.8, 0)
	p.angular_velocity_min = 600.0
	p.angular_velocity_max = 1100.0
	p.particle_flag_rotate_y = true
	var c := CylinderMesh.new()
	c.top_radius = 0.014
	c.bottom_radius = 0.014
	c.height = 0.06
	c.radial_segments = 6
	var m := StandardMaterial3D.new()
	m.albedo_color = CASING_COLOR
	m.metallic = 1.0
	m.roughness = 0.3
	c.material = m
	p.mesh = c
	add_child(p)
	p.global_position = at
	p.emitting = true
	_flashes.append({"node": p, "t": 0.0, "sec": CASING_SEC + 0.2, "size": 1.0, "kind": "free"})


## 着弾：当たった物で変える。機体（金属）は白い閃光・速い火花・遅れて舞う遅い火花・金属片・照らす光。
## 床や壁は土煙・土の破片・まれに跳ね返りの火花と、しばらく残る弾の跡
func _bullet_impact(e: Dictionary) -> void:
	var pos: Vector3 = e["pos"]
	var dir: Vector3 = (e.get("dir", Vector3.FORWARD) as Vector3).normalized()
	var id: float = float(e.get("id", 0))
	var normal: Vector3 = _surface_normal(pos, dir)
	var bounce: Vector3 = dir.bounce(normal) if normal.length_squared() > 0.5 else -dir
	if bool(e.get("direct", false)):
		kit.flash(pos, 0.45, Color(1.0, 0.95, 0.85), 0.05, 4.0, 0.2)
		kit.sparks(pos, bounce + normal * 0.3, BULLET_SPARKS, Vector2(6.0, 14.0), Color(1.0, 0.55, 0.15), 0.25, 60.0, 12.0, 0.025, 0.22)
		kit.sparks(pos, normal + Vector3.UP * 0.5, SLOW_SPARKS, Vector2(1.5, 4.0), Color(1.0, 0.45, 0.1), 0.7, 90.0, 9.0, 0.02, 0.1)
		kit.debris(pos, bounce, 2, Vector2(3.0, 6.0))
		_light(pos, SPARK_COLOR, 0.06, 0.6)
		return
	var n: Vector3 = normal if normal.length_squared() > 0.5 else Vector3.UP
	kit.smoke(pos + n * 0.1, 2, Vector2(0.3, 0.7), 0.8, DIRT_COLOR)
	kit.debris(pos, n, 3, Vector2(2.0, 5.0))
	if absf(_hash(id, 7.0)) < RICOCHET_CHANCE:
		kit.sparks(pos, bounce, 4, Vector2(6.0, 12.0), Color(1.0, 0.6, 0.2), 0.2, 30.0, 8.0, 0.02, 0.18)
	_add_mark(pos, n, id)


## ドラム缶の爆発：白い閃光、ふくらむ火の玉、地面を走る衝撃のゆがみ、飛び散る火花と破片と火の粉、立ちのぼる黒煙、強い光、地面の焦げ跡
func _drum_blast(e: Dictionary) -> void:
	var pos: Vector3 = e["pos"]
	var r: float = float(e.get("radius", 4.0))
	kit.flash(pos, r * 0.7, Color(1.0, 0.8, 0.5), 0.1, 6.0, 0.5)
	_flash(pos, DRUM_FIRE_COLOR, DRUM_FIREBALL_SEC, DRUM_FIREBALL)
	_flash(pos + Vector3.UP * 0.7, BLAST_COLOR * 0.7, DRUM_FIREBALL_SEC * 1.3, DRUM_FIREBALL * 0.6)
	kit.sparks(pos, Vector3.UP, 30, Vector2(8.0, 18.0), Color(1.0, 0.6, 0.2), 0.5, 160.0, 9.0, 0.03, 0.3)
	kit.debris(pos, Vector3.UP, DRUM_DEBRIS, Vector2(5.0, 11.0))
	kit.embers(pos, 24, Color(1.0, 0.5, 0.15), 1.4)
	kit.smoke(pos + Vector3.UP * 0.8, DRUM_SMOKE, Vector2(1.2, 2.6), 2.6, Color(0.22, 0.2, 0.19))
	_light(pos, DRUM_FIRE_COLOR, 0.5, 2.0)
	var ground: Vector3 = _ground_below(pos)
	kit.shockwave(ground + Vector3.UP * 0.1, Vector3.UP, r * 1.6, 0.45)
	_add_mark(ground, Vector3.UP, float(e.get("drum", 0)) + 100.0, DRUM_SCORCH)


## 当たった面の外向き（弾の進む線の前後に光線を当てて調べる。見つからなければ 0）
func _surface_normal(pos: Vector3, dir: Vector3) -> Vector3:
	if not is_inside_tree():
		return Vector3.ZERO
	var q := PhysicsRayQueryParameters3D.create(pos - dir * 0.4, pos + dir * 0.4, 1 | 2)
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
	return hit["normal"] if not hit.is_empty() else Vector3.ZERO


## 弾の跡：面に貼り付く暗い丸。MARK_SEC 秒で薄れて消え、MARK_MAX を超えたら古いものから消す
func _add_mark(pos: Vector3, n: Vector3, id: float, size: float = MARK_SIZE) -> void:
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2.ONE * size * (0.8 + 0.4 * absf(_hash(id, 8.0)))
	mi.mesh = q
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_texture = _soft_dot()
	m.albedo_color = Color(0.05, 0.04, 0.03, 0.85)
	m.roughness = 1.0
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	var ref: Vector3 = Vector3.UP if absf(n.y) < 0.9 else Vector3.RIGHT
	var x: Vector3 = ref.cross(n).normalized()
	mi.global_transform = Transform3D(Basis(x, n.cross(x), n), pos + n * 0.01)
	_marks.append({"node": mi, "t": 0.0})
	while _marks.size() > MARK_MAX:
		(_marks[0]["node"] as Node3D).queue_free()
		_marks.remove_at(0)


func _update_marks(delta: float) -> void:
	for k: int in range(_marks.size() - 1, -1, -1):
		var mk: Dictionary = _marks[k]
		mk["t"] = float(mk["t"]) + delta
		var u: float = float(mk["t"]) / MARK_SEC
		if u >= 1.0:
			(mk["node"] as Node3D).queue_free()
			_marks.remove_at(k)
			continue
		var m := (mk["node"] as MeshInstance3D).material_override as StandardMaterial3D
		m.albedo_color.a = 0.85 * (1.0 - smoothstep(0.6, 1.0, u))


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


## 衝撃波：重い力が押し広がる。空気がゆがむ輪（光らない）、床をなめる土の壁、放射状の地割れ、飛ぶ石、低く広がる土の輪
func _shockwave(pos: Vector3, reach: float) -> void:
	var ground: Vector3 = _ground_below(pos)
	kit.shockwave(ground + Vector3.UP * 0.15, Vector3.UP, reach * 2.4, SHOCK_SEC * 1.3, SHOCK_DISTORT)
	kit.haze(pos, reach * 0.9, SHOCK_SEC * 0.7, SHOCK_DISTORT * 0.6)
	# 床に沿って広がる、光らない土色の輪
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.86
	torus.outer_radius = 1.0
	torus.rings = 48
	ring.mesh = torus
	var rm := StandardMaterial3D.new()
	rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rm.albedo_color = Color(SHOCK_COLOR.r, SHOCK_COLOR.g, SHOCK_COLOR.b, 0.9)
	rm.roughness = 1.0
	ring.material_override = rm
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ring)
	ring.global_position = ground
	_flashes.append({"node": ring, "t": 0.0, "sec": SHOCK_SEC, "size": reach, "kind": "ring"})
	_dust_wall(ground, reach)
	kit.debris(ground + Vector3.UP * 0.2, Vector3.UP, SHOCK_DEBRIS, Vector2(5.0, 11.0))
	kit.smoke(ground + Vector3.UP * 0.3, 10, Vector2(1.6, 3.0), 1.5, Color(0.62, 0.55, 0.46))
	kit.dust_ring(ground + Vector3.UP * 0.1, 0.6, 24, Color(0.6, 0.53, 0.44))
	for k: int in CRACKS:
		_crack(ground, k, reach)


## pos の真下の床の高さ（ステージの当たり判定へ光線を下ろす。見つからなければ pos の少し下）
func _ground_below(pos: Vector3) -> Vector3:
	if is_inside_tree():
		var q := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 0.5, pos + Vector3.DOWN * 6.0, 1)
		var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty():
			return hit["position"]
	return pos + Vector3.DOWN * 0.4


## 床をなめて外へ吹き飛ぶ、背の高い土ぼこりの壁（カメラを向く土の塊を輪に並べ、外へ押し広げながらふくらませて消す）
func _dust_wall(ground: Vector3, reach: float) -> void:
	for k: int in SHOCK_DUST:
		var ang: float = float(k) * TAU / float(SHOCK_DUST) + 0.4 * _hash(float(k), 1.0)
		var puff := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2.ONE
		puff.mesh = q
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		m.billboard_keep_scale = true
		m.albedo_texture = _soft_dot()
		var shade: float = 0.85 + 0.15 * _hash(float(k), 2.0)
		m.albedo_color = Color(DUST_COLOR.r * shade, DUST_COLOR.g * shade, DUST_COLOR.b * shade, 0.0)
		puff.material_override = m
		puff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(puff)
		puff.global_position = ground
		var dist: float = reach * (0.45 + 0.5 * absf(_hash(float(k), 3.0)))
		var rise: float = 0.3 + 0.9 * absf(_hash(float(k), 4.0))
		_flashes.append({"node": puff, "t": 0.0, "sec": SHOCK_DUST_SEC * (0.8 + 0.4 * absf(_hash(float(k), 5.0))), "size": 1.0,
			"kind": "puff", "from": ground, "to": ground + Vector3(cos(ang) * dist, rise, sin(ang) * dist)})


## 地割れ1本：中心から外へ、少し折れながら走る暗い筋（k 番目。向きと長さは k から決める）
func _crack(ground: Vector3, k: int, reach: float) -> void:
	var ang: float = float(k) * TAU / float(CRACKS) + 0.35 * sin(float(k) * 7.1)
	var length: float = reach * (0.45 + 0.25 * (0.5 + 0.5 * sin(float(k) * 3.7)))
	var root := Node3D.new()
	add_child(root)
	root.global_position = ground + Vector3.UP * 0.02
	root.rotation.y = ang
	var seg: int = 3
	var at := Vector3.ZERO
	var bend: float = 0.0
	for j: int in seg:
		var l: float = length / float(seg)
		bend += 0.35 * sin(float(k * 5 + j) * 2.3)
		var dir := Vector3(cos(bend), 0, sin(bend))
		var mi := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(l, 0.03, 0.16 * (1.0 - float(j) / float(seg + 1)))
		mi.mesh = box
		var m := StandardMaterial3D.new()
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color = Color(CRACK_COLOR, 0.0)
		m.roughness = 1.0
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)
		# 箱の根元を at に合わせ、dir の向きへ伸ばす（伸びる見た目は親ではなく各段で scale.x を使う）
		mi.position = at + dir * l * 0.5
		mi.rotation.y = -bend
		at += dir * l
		_flashes.append({"node": mi, "t": -0.04 * float(j), "sec": CRACK_SEC, "size": 1.0, "kind": "crack"})
	_flashes.append({"node": root, "t": 0.0, "sec": CRACK_SEC + 0.3, "size": 1.0, "kind": "free"})


## EMP：電気が走って止める。電気の膜（縁が光り、表面を筋が走り、瞬いて消える）、外へ走る稲妻、
## 床をはう細い青い輪、青白い火花、ちかちか点滅する青い光
func _emp(pos: Vector3, reach: float) -> void:
	var dome := MeshInstance3D.new()
	var sp := SphereMesh.new()
	sp.radius = 1.0
	sp.height = 2.0
	sp.radial_segments = 48
	sp.rings = 24
	dome.mesh = sp
	var dm := ShaderMaterial.new()
	dm.shader = EMP_SHADER
	dm.set_shader_parameter("tint", Color(EMP_COLOR.r / 2.6, EMP_COLOR.g / 2.6, 1.0))
	dm.set_shader_parameter("seed", fposmod(pos.x * 3.1 + pos.z * 1.7, 10.0))
	dome.material_override = dm
	dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(dome)
	dome.global_position = pos
	dome.scale = Vector3.ONE * 0.01
	_flashes.append({"node": dome, "t": 0.0, "sec": EMP_SEC, "size": reach, "kind": "emp"})
	for r: float in [1.0, 0.62]:
		var ring := MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = 0.97
		torus.outer_radius = 1.0
		torus.rings = 64
		ring.mesh = torus
		ring.material_override = _glow(EMP_COLOR)
		add_child(ring)
		ring.global_position = pos + Vector3.DOWN * 0.4
		_flashes.append({"node": ring, "t": 0.0, "sec": EMP_SEC * r, "size": reach * r, "kind": "ring"})
	for k: int in EMP_BOLTS:
		var bolt := MeshInstance3D.new()
		bolt.mesh = ImmediateMesh.new()
		bolt.material_override = _glow(EMP_COLOR * 1.4)
		bolt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(bolt)
		bolt.global_position = Vector3.ZERO
		_bolts.append({"node": bolt, "t": 0.0, "sec": EMP_SEC * (0.7 + 0.3 * float(k % 3) / 2.0), "pos": pos,
			"reach": reach, "seed": float(k), "redraw": 0.0})
	var strobe := OmniLight3D.new()
	strobe.light_color = Color(0.45, 0.7, 1.0)
	strobe.omni_range = reach * 2.0
	add_child(strobe)
	strobe.global_position = pos + Vector3.UP * 0.5
	_flashes.append({"node": strobe, "t": 0.0, "sec": EMP_SEC * 1.2, "size": 2.2, "kind": "strobe"})
	kit.sparks(pos, Vector3.UP, 36, Vector2(4.0, 11.0), Color(0.45, 0.75, 1.0), 0.45, 180.0, 6.0, 0.035, 0.3)
	kit.flash(pos, reach * 0.5, Color(0.5, 0.8, 1.0), 0.12, 6.0)


## EMP の稲妻を描き直す（決まった間隔で形を変え、ちらつかせる）。時間が来たら消す
func _update_bolts(delta: float) -> void:
	for k: int in range(_bolts.size() - 1, -1, -1):
		var b: Dictionary = _bolts[k]
		b["t"] = float(b["t"]) + delta
		var node: MeshInstance3D = b["node"]
		if float(b["t"]) >= float(b["sec"]):
			node.queue_free()
			_bolts.remove_at(k)
			continue
		b["redraw"] = float(b["redraw"]) - delta
		if float(b["redraw"]) > 0.0:
			continue
		b["redraw"] = EMP_REDRAW
		var step: int = int(float(b["t"]) / EMP_REDRAW)
		_draw_bolt(node.mesh as ImmediateMesh, b["pos"], float(b["reach"]), float(b["seed"]), step,
			1.0 - float(b["t"]) / float(b["sec"]))


## 稲妻1本：中心から外（少し下向き）へ、折れながら伸びる光の帯（縦と横の2枚の帯を重ね、どこから見ても細く見える）
func _draw_bolt(mesh: ImmediateMesh, from: Vector3, reach: float, seed: float, step: int, life: float) -> void:
	mesh.clear_surfaces()
	var ang: float = seed * TAU / float(EMP_BOLTS) + 0.6 * _hash(seed, float(step) * 0.37)
	var dir := Vector3(cos(ang), -0.15 + 0.3 * _hash(seed + 3.0, float(step)), sin(ang)).normalized()
	var side := dir.cross(Vector3.UP).normalized()
	var blen: float = reach * (0.55 + 0.4 * absf(_hash(seed + 9.0, float(step))))
	var pts: Array[Vector3] = [from]
	for j: int in range(1, EMP_KINKS + 1):
		var f: float = float(j) / float(EMP_KINKS)
		var off: float = 0.0 if j == EMP_KINKS else reach * 0.09
		pts.append(from + dir * blen * f + side * off * _hash(seed + float(j), float(step))
			+ Vector3.UP * off * _hash(seed - float(j), float(step) + 5.0))
	var w: float = EMP_BOLT_WIDTH * life
	for plane: Vector3 in [Vector3.UP, side]:
		mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
		for j: int in pts.size():
			var taper: float = 1.0 - float(j) / float(pts.size())
			mesh.surface_add_vertex(pts[j] + plane * w * taper)
			mesh.surface_add_vertex(pts[j] - plane * w * taper)
		mesh.surface_end()


## 決まった値から作る -1〜1 の数（乱数の代わり。同じ入力なら同じ値）
static func _hash(a: float, b: float) -> float:
	return fposmod(sin(a * 12.9898 + b * 78.233) * 43758.5453, 2.0) - 1.0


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


static var _dot: ImageTexture


## 中心が濃く、縁へ向かって消える丸（土ぼこり・煙の粒）。画素で直接描く
static func _soft_dot() -> ImageTexture:
	if _dot == null:
		var n: int = 64
		var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
		for y: int in n:
			for x: int in n:
				var d: float = Vector2(float(x) + 0.5 - n * 0.5, float(y) + 0.5 - n * 0.5).length() / (n * 0.5)
				var a: float = clampf(1.0 - d, 0.0, 1.0)
				img.set_pixel(x, y, Color(1, 1, 1, a * a * (3.0 - 2.0 * a)))
		_dot = ImageTexture.create_from_image(img)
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
