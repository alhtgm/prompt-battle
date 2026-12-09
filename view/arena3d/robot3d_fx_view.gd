# 3D試走場の、機体1体に付く武器とスキルの続く見た目。前のバトルの演出（view/arena/ のシールド・火炎放射器・火傷・
# オーバークロック・回復・爆発）をそのまま使い、3Dで足したもの（削る武器の火花、EMP で止められている間の電気、
# 自爆の導火線の赤い点滅）を加える。試合の状態（BattleWorld）を読むだけで、書き換えない。乱数は使わない。
extends Node3D

const Look := preload("res://view/look.gd")
const ShieldView := preload("res://view/arena/shield_view.gd")
const SkillFxView := preload("res://view/arena/skill_fx_view.gd")
const BurnFxView := preload("res://view/arena/burn_fx_view.gd")
const HealFxView := preload("res://view/arena/heal_fx_view.gd")
const FlameView := preload("res://view/arena/flame_view.gd")
const ExplosionView := preload("res://view/arena/explosion_view.gd")

## 削る武器の火花の色（明るさが 1 を超える分は光がにじむ）と、火花の光の明るさ
const SPARK_COLOR := Color(2.2, 1.5, 0.6)
const SPARK_LIGHT := Color(1.0, 0.7, 0.35)
const SPARK_LIGHT_ENERGY: float = 2.5
## 丸ノコの火花：刃の回る向き（前の端では上）へ、細い扇で勢いよく吹き上がる。ドリルの火花：刃の先の周りへ丸く散り、削りくずも落ちる
const SAW_SPARK_DIR := Vector3(-0.35, 1.0, 0.0)
const SAW_SPARK_SPREAD: float = 16.0
const SAW_SPARK_SPEED := Vector2(9.0, 16.0)
const DRILL_SPARK_DIR := Vector3(0.2, 0.25, 0.0)
const DRILL_SPARK_SPREAD: float = 100.0
const DRILL_SPARK_SPEED := Vector2(3.0, 8.0)
const CHIP_COLOR := Color(0.32, 0.3, 0.28)
## EMP で止められている間の電気の色・光の明るさ・稲妻の本数と折れ目の数
const STUN_COLOR := Color(0.55, 0.8, 2.4)
const STUN_LIGHT := Color(0.4, 0.65, 1.0)
const STUN_LIGHT_ENERGY: float = 2.0
const STUN_ARCS: int = 4
const STUN_KINKS: int = 7

var world: Node3D
var index: int = 0
## 機体の見た目（Robot3DView。武器の先の位置を聞く）
var robot_view: Node3D
## 重ね塗り（回復の緑、自爆の赤）をかける見た目の部品
var look_root: Node3D
var shield: Node3D
var skill_fx: Node3D
var burn_fx: Node3D
var heal_fx: Node3D
var flame_view: Node3D
var explosion: Node3D
var _size: Vector3 = Vector3.ONE
var _ground_y: float = 0.0
var _grind: CPUParticles3D
var _grind_light: OmniLight3D
## ドリルの削りくず（暗い金属の小片がくるくる落ちる）と、刃が当たっている所の白い光の点
var _chips: CPUParticles3D
var _contact: MeshInstance3D
var _stun_arcs: Array[MeshInstance3D] = []
var _stun_light: OmniLight3D
var _stun_mat: StandardMaterial3D
var _blink_mat: StandardMaterial3D
var _blink_light: OmniLight3D
var _blink_phase: float = 0.0
var _clock: float = 0.0
var _log_read: int = 0


## size：当たり判定の箱の大きさ（長さ・高さ・幅）、ground_y：このノードから見た地面の高さ
func setup(battle_world: Node3D, robot_index: int, view: Node3D, root: Node3D, size: Vector3, ground_y: float) -> void:
	world = battle_world
	index = robot_index
	robot_view = view
	look_root = root
	_size = size
	_ground_y = ground_y
	var radius: float = maxf(size.x, size.z) * 0.5
	var top: float = size.y * 0.5 - ground_y  # 地面から箱の上までの高さ
	# 前のバトルの演出は、地面を原点にして組む
	var base := Node3D.new()
	base.position = Vector3(0, ground_y, 0)
	add_child(base)
	shield = ShieldView.new()
	base.add_child(shield)
	shield.setup(radius * Look.SHIELD_RADIUS, top + Look.SHIELD_HEIGHT_PAD)
	skill_fx = SkillFxView.new()
	base.add_child(skill_fx)
	skill_fx.setup(size.x, top, radius)
	burn_fx = BurnFxView.new()
	base.add_child(burn_fx)
	burn_fx.setup(radius, top)
	heal_fx = HealFxView.new()
	base.add_child(heal_fx)
	heal_fx.setup(root, radius, top)
	_log_read = world.log.size()
	_make_grind()
	_make_stun()


## 火炎放射器を付けたら炎を作る（flame_range は炎の届く長さ m）。外したら消す
func set_flame(flame_range: float) -> void:
	if flame_view != null:
		flame_view.queue_free()
		flame_view = null
	if flame_range > 0.0:
		flame_view = FlameView.new()
		add_child(flame_view)
		flame_view.setup(flame_range)


func _process(delta: float) -> void:
	if world == null or not is_instance_valid(world) or index >= world.robots.size():
		return
	_clock += delta
	var rr = world.rules[index]
	var fell: bool = world.has_fallen(index)
	var fuse: bool = rr.fuse_t >= 0.0
	var destroyed: bool = rr.hp <= 0.0 and not fell and not fuse
	var alive: bool = not fell and not destroyed
	_read_log()
	# 続くスキル：シールドの膜、オーバークロックの赤い火花（ブースターの炎は boost_flame_view.gd が出す）
	var sk = world.skills
	shield.update(sk.is_active(index, "shield") and alive, sk.active_frac(index, "shield"), delta)
	skill_fx.update(false, sk.is_active(index, "overclock") and alive, delta)
	burn_fx.update(rr.burn_t > 0.0 and alive, delta)
	heal_fx.update(delta, _blink_mat == null and explosion == null)
	# 火炎放射器の炎（ノズルの先から機体の前へ）
	if flame_view != null and is_inside_tree():
		var tip: Vector3 = robot_view.weapon_tip("flame")
		flame_view.update(world.weapons.flaming[index] and alive, robot_view.to_global(tip), robot_view.global_basis.x,
			alive, delta)
	_update_grind(world.weapons.grinding[index] and alive)
	_update_stun(rr.stun_t > 0.0 and alive, delta)
	_update_fuse(rr.fuse_t, rr.fuse_total, delta)
	# HPが尽きたら爆発して部品が散らばる（落ちたときは爆発しない。導火線が燃えている間はまだ）
	if destroyed and explosion == null:
		_clear_blink()
		robot_view.on_destroyed()
		explosion = ExplosionView.new()
		add_child(explosion)
		var center := Vector3(0, 0, 0)
		var size: float = _size.x
		if rr.self_destructed:
			var sd = sk.self_destruct_slot(index)
			var reach: float = (sd.def.get_fixed("range") if sd != null else size * 2.0) + size * 0.5
			explosion.start(look_root, center, size * Look.SELF_DESTRUCT_SIZE, reach)
		else:
			explosion.start(look_root, center, size)
	if explosion != null:
		explosion.update(delta)


## 自分に起きた出来事：回復したら緑に光る、シールド中に攻撃を受けたら波紋
func _read_log() -> void:
	if _log_read > world.log.size():
		_log_read = 0
	while _log_read < world.log.size():
		var e: Dictionary = world.log[_log_read]
		_log_read += 1
		var t: String = str(e["type"])
		if t == "skill" and int(e["robot"]) == index and str(e["behavior"]) == "repair":
			heal_fx.play(true)
			continue
		var target: int = -1
		match t:
			"strike", "bumper", "lift":
				target = int(e["target"])
			"explode", "bullet_hit":
				target = 1 - int(e["robot"]) if bool(e.get("direct", false)) else -1
		if target == index and world.robots.size() > 1:
			shield.hit(world.robots[1 - index].global_position)


# ---- 削る武器の火花 ----

func _make_grind() -> void:
	_grind = CPUParticles3D.new()
	_grind.emitting = false
	_grind.amount = 90
	_grind.lifetime = 0.45
	_grind.local_coords = false
	_grind.direction = Vector3(-0.3, 1.0, 0.0)
	_grind.spread = 70.0
	_grind.initial_velocity_min = 4.0
	_grind.initial_velocity_max = 10.0
	_grind.gravity = Vector3(0, -16.0, 0)
	_grind.scale_amount_min = 0.5
	_grind.scale_amount_max = 1.2
	var q := BoxMesh.new()
	q.size = Vector3(0.03, 0.03, 0.22)  # 速く飛ぶ細長い火花
	q.material = _glow_mat(SPARK_COLOR)
	_grind.mesh = q
	_grind.particle_flag_align_y = true
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1, 1, 1, 1))
	ramp.set_color(1, Color(1.0, 0.4, 0.1, 0.0))
	_grind.color_ramp = ramp
	add_child(_grind)
	_chips = CPUParticles3D.new()
	_chips.emitting = false
	_chips.amount = 40
	_chips.lifetime = 0.9
	_chips.local_coords = false
	_chips.direction = Vector3(0.3, 0.6, 0.0)
	_chips.spread = 120.0
	_chips.initial_velocity_min = 1.5
	_chips.initial_velocity_max = 4.0
	_chips.gravity = Vector3(0, -14.0, 0)
	_chips.angular_velocity_min = -720.0
	_chips.angular_velocity_max = 720.0
	_chips.scale_amount_min = 0.6
	_chips.scale_amount_max = 1.4
	var chip := BoxMesh.new()
	chip.size = Vector3(0.06, 0.015, 0.04)
	var cm := StandardMaterial3D.new()
	cm.albedo_color = CHIP_COLOR
	cm.metallic = 0.9
	cm.roughness = 0.35
	chip.material = cm
	_chips.mesh = chip
	add_child(_chips)
	var dot := SphereMesh.new()
	dot.radius = 0.09
	dot.height = 0.18
	_contact = MeshInstance3D.new()
	_contact.mesh = dot
	_contact.material_override = _glow_mat(Color(4.0, 3.2, 2.2))
	_contact.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_contact.visible = false
	add_child(_contact)
	_grind_light = OmniLight3D.new()
	_grind_light.light_color = SPARK_LIGHT
	_grind_light.omni_range = maxf(_size.x, 2.0) * 1.5
	_grind_light.light_energy = 0.0
	add_child(_grind_light)


func _update_grind(on: bool) -> void:
	var tip: Vector3 = robot_view.weapon_tip("grind")
	_grind.position = tip
	_grind.emitting = on
	# 武器ごとに火花の出し方を変える（丸ノコは吹き上がる扇、ドリルは先の周りへ丸く。ドリルは削りくずも）
	var saw: bool = robot_view.grind_kind() == "saw"
	_grind.direction = SAW_SPARK_DIR if saw else DRILL_SPARK_DIR
	_grind.spread = SAW_SPARK_SPREAD if saw else DRILL_SPARK_SPREAD
	var speed: Vector2 = SAW_SPARK_SPEED if saw else DRILL_SPARK_SPEED
	_grind.initial_velocity_min = speed.x
	_grind.initial_velocity_max = speed.y
	_chips.position = tip
	_chips.emitting = on and not saw
	_contact.position = tip
	_contact.visible = on
	if on:
		_contact.scale = Vector3.ONE * (0.75 + 0.35 * absf(sin(_clock * 41.0) * sin(_clock * 23.0)))
	_grind_light.position = tip + Vector3(0, 0.3, 0)
	_grind_light.light_energy = SPARK_LIGHT_ENERGY * (0.7 + 0.3 * sin(_clock * 53.0) * sin(_clock * 31.0)) if on else 0.0


# ---- EMP で止められている間の電気 ----

func _make_stun() -> void:
	_stun_mat = _glow_mat(STUN_COLOR)
	for k: int in STUN_ARCS:
		var mi := MeshInstance3D.new()
		mi.mesh = ImmediateMesh.new()
		mi.material_override = _stun_mat
		mi.visible = false
		add_child(mi)
		_stun_arcs.append(mi)
	_stun_light = OmniLight3D.new()
	_stun_light.light_color = STUN_LIGHT
	_stun_light.omni_range = maxf(_size.x, 2.0) * 1.6
	_stun_light.light_energy = 0.0
	_stun_light.position = Vector3(0, _size.y * 0.6, 0)
	add_child(_stun_light)


## 体の表面のあちこちを結ぶ稲妻を、時間で形を変えながら描く（決まった式でばらつかせる）
func _update_stun(on: bool, delta: float) -> void:
	_stun_light.light_energy = STUN_LIGHT_ENERGY * (0.5 + 0.5 * absf(sin(_clock * 41.0))) if on else 0.0
	var frame: int = int(_clock * 24.0)  # 1秒に24回、形を変える
	var half: Vector3 = _size * 0.55
	for k: int in _stun_arcs.size():
		var mi: MeshInstance3D = _stun_arcs[k]
		mi.visible = on and _h(frame, k * 7 + 1) > 0.25
		if not mi.visible:
			continue
		var a := Vector3(_h(frame, k * 7 + 2) * 2.0 - 1.0, _h(frame, k * 7 + 3), _h(frame, k * 7 + 4) * 2.0 - 1.0) * half
		var b := Vector3(_h(frame, k * 7 + 5) * 2.0 - 1.0, _h(frame, k * 7 + 6), _h(frame, k * 7 + 9) * 2.0 - 1.0) * half
		var im := mi.mesh as ImmediateMesh
		im.clear_surfaces()
		im.surface_begin(Mesh.PRIMITIVE_LINES)
		var prev: Vector3 = a
		for j: int in range(1, STUN_KINKS + 1):
			var u: float = float(j) / float(STUN_KINKS)
			var p: Vector3 = a.lerp(b, u)
			if j < STUN_KINKS:
				p += Vector3(_h(frame + j, k), _h(frame + j, k + 11), _h(frame + j, k + 23)) * 0.5 - Vector3.ONE * 0.25
			im.surface_add_vertex(prev)
			im.surface_add_vertex(p)
			prev = p
		im.surface_end()


# ---- 自爆装置の導火線：赤く点滅し、爆発が近いほど速くなる ----

func _update_fuse(fuse: float, fuse_total: float, delta: float) -> void:
	if fuse < 0.0:
		if _blink_mat != null:
			_clear_blink()
		return
	if _blink_mat == null:
		_blink_mat = StandardMaterial3D.new()
		_blink_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_blink_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_blink_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_blink_mat.albedo_color = Color(Look.SELF_DESTRUCT_COLOR, 0.0)
		_set_overlay(look_root, _blink_mat)
		_blink_light = OmniLight3D.new()
		_blink_light.light_color = Look.SELF_DESTRUCT_COLOR
		_blink_light.omni_range = _size.x * 2.5
		_blink_light.position.y = _size.y * 0.7
		add_child(_blink_light)
		_blink_phase = 0.0
	var p: float = clampf(1.0 - fuse / maxf(0.001, fuse_total), 0.0, 1.0)
	var hz: float = lerpf(Look.SELF_DESTRUCT_BLINK_START_HZ, Look.SELF_DESTRUCT_BLINK_END_HZ, p * p)
	_blink_phase += hz * delta
	var on: bool = fmod(_blink_phase, 1.0) < 0.5
	_blink_mat.albedo_color = Color(Look.SELF_DESTRUCT_COLOR, 0.85 if on else 0.12 * p)
	_blink_light.light_energy = (Look.SELF_DESTRUCT_LIGHT * (0.6 + 0.6 * p)) if on else 0.0


func _clear_blink() -> void:
	if _blink_mat != null:
		_set_overlay(look_root, null)
		_blink_mat = null
	if _blink_light != null:
		_blink_light.queue_free()
		_blink_light = null


func _set_overlay(n: Node, mat: Material) -> void:
	if n == null:
		return
	for c: Node in n.get_children():
		if c is MeshInstance3D:
			(c as MeshInstance3D).material_overlay = mat
		_set_overlay(c, mat)


static func _glow_mat(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.vertex_color_use_as_albedo = true
	m.albedo_color = col
	return m


## 番号から作る 0〜1 の決まった値（乱数の代わり）
static func _h(i: int, k: int) -> float:
	return fposmod(sin(float(i) * 12.9898 + float(k) * 78.233) * 43758.5453, 1.0)
