# 人型メカの剣を振ったときの光（見た目だけ）。刀身の通った跡を残す刃の軌跡と、当たったときの閃光と輪を出す。
# 剣のモデルから刀身の根元と先を測り、振っている間だけ毎フレーム跡を足して、古い跡ほど薄くする。
extends Node3D

## 跡が残る長さ（秒）と、跡を描く刀身の範囲（根元 0 〜 先 1）
const TRAIL_SEC: float = 0.18
const TRAIL_FROM: float = 0.2
## 跡の色（先ほど明るく、根元側は薄く）
const TRAIL_COLOR := Color(0.45, 0.9, 1.0)
const TRAIL_INNER_ALPHA: float = 0.15
## 当たったときの閃光と輪：残る長さ（秒）と大きさ（m）
const FLASH_SEC: float = 0.22
const FLASH_SIZE: float = 1.3
const RING_SEC: float = 0.3
const RING_SIZE: float = 2.6
const FLASH_COLOR := Color(0.75, 0.95, 1.0)

## 刀身の根元と先（剣のモデルの座標）。測れなければ跡を出さない
var blade_base: Vector3 = Vector3.ZERO
var blade_tip: Vector3 = Vector3.ZERO
var weapon: Node3D
## 跡を足すか（振っている間だけ true にする）
var emitting: bool = false
## 跡：[根元, 先, 経った時間]
var _samples: Array = []
var _mesh: ImmediateMesh
var _trail: MeshInstance3D
var _glow: StandardMaterial3D
## 当たったときの光：[ノード, 経った時間, 残る時間, 大きさ]
var _fx: Array = []


## 剣のモデルを渡す。刀身の部品（Blade_Root の下）の大きさから、根元と先を測る
func setup(w: Node3D) -> void:
	weapon = w
	_glow = StandardMaterial3D.new()
	_glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_glow.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_glow.cull_mode = BaseMaterial3D.CULL_DISABLED
	_glow.vertex_color_use_as_albedo = true
	_glow.no_depth_test = false
	_mesh = ImmediateMesh.new()
	_trail = MeshInstance3D.new()
	_trail.mesh = _mesh
	_trail.material_override = _glow
	_trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_trail.top_level = true
	add_child(_trail)
	if w == null:
		return
	var root: Node = w.find_child("Blade_Root", true, false)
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


## 刀身の今の根元と先（世界の座標）
func blade_world() -> Array[Vector3]:
	var xf: Transform3D = weapon.global_transform
	var a: Vector3 = xf * blade_base
	var b: Vector3 = xf * blade_tip
	return [a, b]


## 当たった位置に閃光と輪を出す。normal は輪の面の向き（剣を振る面）
func impact(pos: Vector3, normal: Vector3) -> void:
	var flash := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.5
	sphere.height = 1.0
	sphere.radial_segments = 12
	sphere.rings = 6
	flash.mesh = sphere
	flash.material_override = _solid_glow(FLASH_COLOR)
	flash.top_level = true
	flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(flash)
	flash.global_position = pos
	flash.scale = Vector3.ONE * 0.01
	_fx.append([flash, 0.0, FLASH_SEC, FLASH_SIZE])
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.42
	torus.outer_radius = 0.5
	torus.rings = 24
	torus.ring_segments = 6
	ring.mesh = torus
	ring.material_override = _solid_glow(TRAIL_COLOR)
	ring.top_level = true
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ring)
	var n: Vector3 = normal.normalized() if normal.length_squared() > 1e-6 else Vector3.UP
	var ref: Vector3 = Vector3.RIGHT if absf(n.x) < 0.9 else Vector3.FORWARD
	var x: Vector3 = ref.cross(n).normalized()
	ring.global_transform = Transform3D(Basis(x, n, x.cross(n)), pos)
	ring.scale = Vector3.ONE * 0.01
	_fx.append([ring, 0.0, RING_SEC, -RING_SIZE])


func _process(delta: float) -> void:
	for s: Array in _samples:
		s[2] = float(s[2]) + delta
	while not _samples.is_empty() and float(_samples[0][2]) > TRAIL_SEC:
		_samples.pop_front()
	if emitting and weapon != null and is_instance_valid(weapon) and blade_tip != blade_base and weapon.is_inside_tree():
		var ab: Array[Vector3] = blade_world()
		_samples.append([ab[0].lerp(ab[1], TRAIL_FROM), ab[1], 0.0])
	_draw_trail()
	_update_fx(delta)


func _draw_trail() -> void:
	_mesh.clear_surfaces()
	if _samples.size() < 2:
		return
	_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for s: Array in _samples:
		var a: float = clampf(1.0 - float(s[2]) / TRAIL_SEC, 0.0, 1.0)
		a = a * a
		_mesh.surface_set_color(Color(TRAIL_COLOR, a * TRAIL_INNER_ALPHA))
		_mesh.surface_add_vertex(s[0])
		_mesh.surface_set_color(Color(TRAIL_COLOR, a))
		_mesh.surface_add_vertex(s[1])
	_mesh.surface_end()


## 閃光はふくらんでから消え、輪は広がりながら薄くなる（大きさが負のものが輪）
func _update_fx(delta: float) -> void:
	for i: int in range(_fx.size() - 1, -1, -1):
		var f: Array = _fx[i]
		var mi: MeshInstance3D = f[0]
		f[1] = float(f[1]) + delta
		var k: float = float(f[1]) / float(f[2])
		if k >= 1.0:
			mi.queue_free()
			_fx.remove_at(i)
			continue
		var size: float = float(f[3])
		var s: float
		if size > 0.0:
			s = size * sin(k * PI) + 0.01
		else:
			s = -size * (1.0 - (1.0 - k) * (1.0 - k)) + 0.01
			var m := mi.material_override as StandardMaterial3D
			m.albedo_color.a = 1.0 - k
		var xf: Transform3D = mi.global_transform
		mi.global_transform = Transform3D(xf.basis.orthonormalized().scaled_local(Vector3.ONE * s), xf.origin)


func _solid_glow(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = c
	return m


static func _relative_to(root: Node3D, node: Node3D) -> Transform3D:
	var t: Transform3D = Transform3D.IDENTITY
	var n: Node = node
	while n != null and n != root:
		if n is Node3D:
			t = (n as Node3D).transform * t
		n = n.get_parent()
	return t
