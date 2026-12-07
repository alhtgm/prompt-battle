# 人型メカの剣を振ったときの光（見た目だけ）。刀身の通った跡を残す刃の軌跡と、当たったときの演出（vfx_kit.gd）を出す。
# 軌跡は刀身の根元と先を毎フレーム記録した帯で、先頭の縁が白く熱く、後ろはシアンから深い青になってノイズで崩れて消える（fx_trail.gdshader）。
# 振っている間は刀身の発光も強める。
extends Node3D

const VfxKit := preload("res://view/arena3d/vfx_kit.gd")
const TRAIL_SHADER := preload("res://view/shaders/fx/fx_trail.gdshader")

## 跡が残る長さ（秒）と、跡を描く刀身の範囲（根元 0 〜 先 1）、先の外へ少し伸ばす割合（刃先の風を切る光）
const TRAIL_SEC: float = 0.2
const TRAIL_FROM: float = 0.3
const TRAIL_OVERSHOOT: float = 0.06
## 跡を細かく分ける：前の記録との間を、この長さ（m）ごとに曲線で埋める（速く振ってもカクカクしない）
const TRAIL_STEP: float = 0.25
const TRAIL_MAX_SUB: int = 6
## 振っている間の刀身の発光の倍率と、なじむ速さ（1秒あたり）
const BLADE_GLOW_MAX: float = 2.6
const BLADE_GLOW_RATE: float = 14.0
## 当たったときの、当たりの演出の大きさ（段ごと：縦切り・横切り・回転切り）
const IMPACT_SIZE: Array[float] = [1.0, 1.0, 1.4]
## 軌跡の色：ふだん（芯・光・奥）と、暴走モード（赤）
const CORE_COLOR := Color(0.9, 0.98, 1.0)
const GLOW_COLOR := Color(0.2, 0.78, 1.0)
const DEEP_COLOR := Color(0.05, 0.18, 0.85)
const RAGE_CORE := Color(1.0, 0.92, 0.85)
const RAGE_GLOW := Color(1.0, 0.16, 0.06)
const RAGE_DEEP := Color(0.55, 0.0, 0.04)

## 刀身の根元と先（剣のモデルの座標）。測れなければ跡を出さない
var blade_base: Vector3 = Vector3.ZERO
var blade_tip: Vector3 = Vector3.ZERO
var weapon: Node3D
## 跡を足すか（振っている間だけ true にする）
var emitting: bool = false
## 跡の強さ（段ごとに変える。回転切りは強く）
var strength: float = 1.0
var kit: VfxKit
var _mat: ShaderMaterial
## 跡：[根元, 先, 経った時間]
var _samples: Array = []
var _mesh: ImmediateMesh
var _trail: MeshInstance3D
## 刀身の発光の材質と、もとの強さ
var _blade_mats: Array[BaseMaterial3D] = []
var _blade_base_energy: Array[float] = []
var _glow: float = 0.0


## 剣のモデルを渡す。刀身の部品（Blade_Root の下）の大きさから、根元と先を測る
func setup(w: Node3D) -> void:
	weapon = w
	kit = VfxKit.new()
	kit.name = "VfxKit"
	add_child(kit)
	var mat := ShaderMaterial.new()
	mat.shader = TRAIL_SHADER
	_mat = mat
	_mesh = ImmediateMesh.new()
	_trail = MeshInstance3D.new()
	_trail.mesh = _mesh
	_trail.material_override = mat
	_trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_trail.top_level = true
	_trail.extra_cull_margin = 16384.0
	add_child(_trail)
	if w == null:
		return
	var root: Node = w.find_child("Blade_Root*", true, false)
	if not root is Node3D:
		return
	var base_xf: Transform3D = _relative_to(w, root as Node3D)
	var tip_z: float = 0.0
	for n: Node in (root as Node3D).find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		var xf: Transform3D = _relative_to(w, mi)
		var box: AABB = xf * mi.get_aabb()
		tip_z = minf(tip_z, box.position.z)
	blade_base = base_xf.origin
	blade_tip = Vector3(blade_base.x, blade_base.y, tip_z)


## 刀身の発光の材質を集める（材質を写したあとに呼ぶ。写した材質は機体ごとなので、変えても他の機体に移らない）
func collect_blade_glow() -> void:
	_blade_mats.clear()
	_blade_base_energy.clear()
	if weapon == null:
		return
	var energy: Node = weapon.find_child("Blade_Energy*", true, false)
	if energy == null:
		return
	var meshes: Array[Node] = energy.find_children("*", "MeshInstance3D", true, false)
	if energy is MeshInstance3D:
		meshes.append(energy)
	for n: Node in meshes:
		var mi := n as MeshInstance3D
		if mi.mesh == null:
			continue
		for i: int in mi.mesh.get_surface_count():
			var m: Material = mi.get_surface_override_material(i)
			if m is BaseMaterial3D and (m as BaseMaterial3D).emission_enabled and not _blade_mats.has(m):
				_blade_mats.append(m as BaseMaterial3D)
				_blade_base_energy.append((m as BaseMaterial3D).emission_energy_multiplier)


## 暴走の赤さ k（0〜1）に合わせて、軌跡と当たりの光の色を変える
func set_heat(k: float) -> void:
	if _mat != null:
		_mat.set_shader_parameter("core_color", CORE_COLOR.lerp(RAGE_CORE, k))
		_mat.set_shader_parameter("glow_color", GLOW_COLOR.lerp(RAGE_GLOW, k))
		_mat.set_shader_parameter("deep_color", DEEP_COLOR.lerp(RAGE_DEEP, k))
	if kit != null:
		kit.energy_color = VfxKit.ENERGY_COLOR.lerp(RAGE_GLOW.lerp(Color(1.0, 0.5, 0.3), 0.25), k)


## 刀身の今の根元と先（世界の座標）
func blade_world() -> Array[Vector3]:
	var xf: Transform3D = weapon.global_transform
	var a: Vector3 = xf * blade_base
	var b: Vector3 = xf * blade_tip
	return [a, b]


## 当たった位置に演出を出す。normal は飛び散る向き、step は段（大きさが変わる）
func impact(pos: Vector3, normal: Vector3, step: int = 0) -> void:
	kit.impact(pos, normal, IMPACT_SIZE[clampi(step, 0, IMPACT_SIZE.size() - 1)])


func _process(delta: float) -> void:
	for s: Array in _samples:
		s[2] = float(s[2]) + delta
	while not _samples.is_empty() and float(_samples[0][2]) > TRAIL_SEC:
		_samples.pop_front()
	var can: bool = weapon != null and is_instance_valid(weapon) and blade_tip != blade_base and weapon.is_inside_tree()
	if emitting and can:
		var ab: Array[Vector3] = blade_world()
		var base: Vector3 = ab[0].lerp(ab[1], TRAIL_FROM)
		var tip: Vector3 = ab[1] + (ab[1] - ab[0]) * TRAIL_OVERSHOOT
		_add_sample(base, tip)
	_glow = lerpf(_glow, 1.0 if emitting else 0.0, 1.0 - exp(-BLADE_GLOW_RATE * delta))
	for i: int in _blade_mats.size():
		_blade_mats[i].emission_energy_multiplier = _blade_base_energy[i] * (1.0 + (BLADE_GLOW_MAX - 1.0) * _glow)
	_draw_trail()


## 前の記録との間が離れていたら、前後の記録を通るなめらかな曲線（Catmull-Rom）で間を埋めて足す
func _add_sample(base: Vector3, tip: Vector3) -> void:
	if _samples.size() >= 2:
		var last: Array = _samples[_samples.size() - 1]
		var prev: Array = _samples[_samples.size() - 2]
		var gap: float = tip.distance_to(last[1])
		var sub: int = mini(TRAIL_MAX_SUB, int(gap / TRAIL_STEP))
		for k: int in range(1, sub + 1):
			var t: float = float(k) / float(sub + 1)
			var lb: Vector3 = last[0]
			var lt: Vector3 = last[1]
			var b: Vector3 = lb.cubic_interpolate(base, prev[0], base + (base - lb), t)
			var p: Vector3 = lt.cubic_interpolate(tip, prev[1], tip + (tip - lt), t)
			_samples.append([b, p, float(last[2]) * (1.0 - t)])
	_samples.append([base, tip, 0.0])


func _draw_trail() -> void:
	_mesh.clear_surfaces()
	if _samples.size() < 2:
		return
	_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for s: Array in _samples:
		var age: float = clampf(float(s[2]) / TRAIL_SEC, 0.0, 1.0)
		_mesh.surface_set_color(Color(1, 1, 1, strength))
		_mesh.surface_set_uv(Vector2(age, 0.0))
		_mesh.surface_add_vertex(s[0])
		_mesh.surface_set_color(Color(1, 1, 1, strength))
		_mesh.surface_set_uv(Vector2(age, 1.0))
		_mesh.surface_add_vertex(s[1])
	_mesh.surface_end()


static func _relative_to(root: Node3D, node: Node3D) -> Transform3D:
	var t: Transform3D = Transform3D.IDENTITY
	var n: Node = node
	while n != null and n != root:
		if n is Node3D:
			t = (n as Node3D).transform * t
		n = n.get_parent()
	return t
