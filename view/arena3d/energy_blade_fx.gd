# 暴走モードの双剣の光の刃のエフェクト（見た目だけ）。剣の半分（Half_A・Half_B）1本ぶん。
# 光の刃（Ext_Core：白く熱い芯、Ext_Aura：外の光の殻）に fx_energy_blade.gdshader を付け、刀身のまわりを赤く照らす光、
# 刀身から立ちのぼる火の粉、ときどき刀身を走る小さな電撃、刀身のまわりで景色が揺らぐ熱の陽炎（fx_distort.gdshader）を出す。
# 光は明るさ 1 を超える色で描き、画面の光のにじみに拾わせる。出の強さ level は光の刃の伸び具合に合わせて画面が入れる。
extends Node3D

const BladeTrail := preload("res://view/arena3d/blade_trail.gd")
const BLADE_SHADER := preload("res://view/shaders/fx/fx_energy_blade.gdshader")
const SPARK_SHADER := preload("res://view/shaders/fx/fx_spark.gdshader")
const SABER_SHADER := preload("res://view/shaders/fx/fx_saber.gdshader")
const VfxKit := preload("res://view/arena3d/vfx_kit.gd")

## 刀身を照らす光（強さ・届く距離 m）
const LIGHT_ENERGY: float = 0.8
const LIGHT_RANGE: float = 3.0
## 光の帯（カメラへ向ける板）の幅（m）と、光の刃の長さ（m。剣の m、刃先から）・結晶へ差し込む長さ
const SABER_WIDTH: float = 0.42
const EXT_LEN: float = 0.85
const EXT_BACK: float = 0.18
## 火の粉（同時に出ている数・残る秒数・上へ昇る速さ m/s）
const EMBERS: int = 26
const EMBER_LIFE: float = 0.7
const EMBER_RISE: float = 1.6
## 電撃：出る間（秒。最短〜最長）、光っている長さ（秒）、折れ目の数、横へぶれる幅（m）、太さ（m）
const ARC_GAP := Vector2(0.06, 0.22)
const ARC_LIFE: float = 0.07
const ARC_SEGMENTS: int = 7
const ARC_JITTER: float = 0.09
const ARC_WIDTH: float = 0.018
## 光の刃（芯・外の殻）・光の帯の明るさ
const CORE_INTENSITY: float = 4.6
const AURA_INTENSITY: float = 3.4
const SABER_INTENSITY: float = 3.4
## 陽炎の幅（m。剣の m）と、景色をずらす量（画面の幅に対する割合）
const HAZE_WIDTH: float = 0.9
const HAZE_STRENGTH: float = 0.018

var trail: BladeTrail
var level: float = 0.0
var color: Color = Color(1.0, 0.12, 0.04)
var _core_mat: ShaderMaterial
var _aura_mat: ShaderMaterial
var _light: OmniLight3D
var _embers: CPUParticles3D
var _saber: MeshInstance3D
var _saber_mat: ShaderMaterial
var _haze: MeshInstance3D
var _haze_mat: ShaderMaterial
var _arc_mesh: ImmediateMesh
var _arc: MeshInstance3D
## 電撃：[始まりの割合, 終わりの割合, 経った時間, 種]
var _arcs: Array = []
var _next_arc: float = 0.0
var _time: float = 0.0
var _seed: float = 0.0


## ext：光の刃の親（Energy_Ext_*）、blade_trail：その刃の軌跡（刀身の根元と先を測ってある）、seed：電撃の出方をずらす数
func setup(ext: Node3D, blade_trail: BladeTrail, seed: float) -> void:
	trail = blade_trail
	_seed = seed
	_core_mat = _blade_mat(true)
	_aura_mat = _blade_mat(false)
	if ext != null:
		for n: Node in ext.find_children("*", "MeshInstance3D", true, false):
			var mi := n as MeshInstance3D
			mi.material_override = _core_mat if String(mi.name).begins_with("Ext_Core") else _aura_mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.sorting_offset = 1.0 if String(mi.name).begins_with("Ext_Core") else 0.0
	_light = OmniLight3D.new()
	_light.shadow_enabled = false
	_light.omni_attenuation = 1.4
	_light.top_level = true
	_light.visible = false
	add_child(_light)
	_embers = CPUParticles3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.025, 0.09)
	q.center_offset = Vector3(0.0, -0.045, 0.0)
	_embers.mesh = q
	var sm := ShaderMaterial.new()
	sm.shader = SPARK_SHADER
	_embers.material_override = sm
	_embers.amount = EMBERS
	_embers.lifetime = EMBER_LIFE
	_embers.lifetime_randomness = 0.5
	_embers.local_coords = false
	_embers.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_embers.direction = Vector3.UP
	_embers.spread = 35.0
	_embers.initial_velocity_min = EMBER_RISE * 0.4
	_embers.initial_velocity_max = EMBER_RISE
	_embers.gravity = Vector3.UP * 1.2
	_embers.damping_min = 0.5
	_embers.damping_max = 1.5
	_embers.particle_flag_align_y = true
	_embers.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_embers.top_level = true
	_embers.emitting = false
	add_child(_embers)
	_saber_mat = ShaderMaterial.new()
	_saber_mat.shader = SABER_SHADER
	_saber_mat.set_shader_parameter("intensity", SABER_INTENSITY)
	var sq := QuadMesh.new()
	sq.size = Vector2.ONE
	_saber = MeshInstance3D.new()
	_saber.mesh = sq
	_saber.material_override = _saber_mat
	_saber.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_saber.top_level = true
	_saber.visible = false
	add_child(_saber)
	_haze_mat = VfxKit.distort_material(4, HAZE_STRENGTH, 2.0, 5.0)
	_haze = MeshInstance3D.new()
	_haze.mesh = sq
	_haze.material_override = _haze_mat
	_haze.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_haze.top_level = true
	_haze.visible = false
	add_child(_haze)
	_arc_mesh = ImmediateMesh.new()
	_arc = MeshInstance3D.new()
	_arc.mesh = _arc_mesh
	var am := StandardMaterial3D.new()
	am.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	am.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	am.cull_mode = BaseMaterial3D.CULL_DISABLED
	am.vertex_color_use_as_albedo = true
	am.no_depth_test = false
	am.disable_receive_shadows = true
	_arc.material_override = am
	_arc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_arc.top_level = true
	_arc.extra_cull_margin = 16384.0
	add_child(_arc)


func _process(delta: float) -> void:
	_time += delta
	var on: bool = level > 0.01 and trail != null and trail.weapon != null and trail.weapon.is_visible_in_tree()
	for m: ShaderMaterial in [_core_mat, _aura_mat]:
		m.set_shader_parameter("level", level)
		m.set_shader_parameter("glow_color", color)
	_light.visible = on
	_saber.visible = on
	_haze.visible = on
	_embers.emitting = on and level > 0.5
	if not on:
		_arcs.clear()
		_arc_mesh.clear_surfaces()
		return
	var ab: Array[Vector3] = trail.blade_world()
	var base: Vector3 = ab[0]
	var tip: Vector3 = ab[1]
	var mid: Vector3 = base.lerp(tip, 0.6)
	_light.global_position = mid
	_light.light_color = color
	_light.light_energy = LIGHT_ENERGY * level * (0.85 + 0.3 * _hash(floorf(_time * 30.0) + _seed))
	_light.omni_range = LIGHT_RANGE
	# 火の粉：刀身に沿った細い箱から
	var axis: Vector3 = (tip - base)
	var length: float = axis.length()
	if length > 0.01:
		var z: Vector3 = axis / length
		var ref: Vector3 = Vector3.UP if absf(z.y) < 0.9 else Vector3.RIGHT
		var x: Vector3 = ref.cross(z).normalized()
		var y: Vector3 = z.cross(x)
		_embers.global_transform = Transform3D(Basis(x, y, z), base.lerp(tip, 0.55))
		_embers.emission_box_extents = Vector3(0.03, 0.03, length * 0.45)
	var g := Gradient.new()
	g.colors = PackedColorArray([Color(1, 0.95, 0.8, 1), color, Color(color.r * 0.4, 0.0, 0.0, 0.0)])
	g.offsets = PackedFloat32Array([0.0, 0.3, 1.0])
	_embers.color_ramp = g
	_place_saber(base, tip)
	_update_arcs(delta, base, tip)


## 光の帯：刃先の少し手前から光の刃の先まで、刃の向きを軸にカメラへ向けて置く
func _place_saber(base: Vector3, tip: Vector3) -> void:
	var axis: Vector3 = tip - base
	var reach: float = axis.length()
	if reach < 0.01:
		_saber.visible = false
		return
	var z: Vector3 = axis / reach
	# blade_world の先は光の刃の先（tip_extra 込み）。その長さぶん戻った所が刃先
	var scale_k: float = reach / maxf((trail.blade_tip - trail.blade_base).length() + trail.tip_extra, 0.01)
	var ext_len: float = (trail.tip_extra + EXT_BACK) * scale_k
	var from: Vector3 = tip - z * ext_len
	var cam: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	var to_cam: Vector3 = (cam.global_position - (from + tip) * 0.5).normalized() if cam != null else Vector3.BACK
	var x: Vector3 = z.cross(to_cam)
	if x.length_squared() < 1e-6:
		x = z.cross(Vector3.UP)
	x = x.normalized()
	var n: Vector3 = x.cross(z)
	var width: float = SABER_WIDTH * scale_k * (0.6 + 0.4 * level)
	# 板（QuadMesh）は x が横、y が縦。縦を刃の向きにして、根元（UV.y = 0）を刃先側にする
	_saber.global_transform = Transform3D(Basis(x * width, -z * ext_len, n), (from + tip) * 0.5)
	_saber_mat.set_shader_parameter("level", level)
	_saber_mat.set_shader_parameter("glow_color", color)
	# 陽炎：刀身の根元から光の刃の先まで、光の帯より広く
	var hw: float = HAZE_WIDTH * scale_k
	_haze.global_transform = Transform3D(Basis(x * hw, -z * reach, n), (base + tip) * 0.5)
	_haze_mat.set_shader_parameter("fade", level)


## 電撃：ときどき刀身の 2 点の間に、折れ曲がった細い光を一瞬出す（カメラを向いた帯）
func _update_arcs(delta: float, base: Vector3, tip: Vector3) -> void:
	_next_arc -= delta
	if _next_arc <= 0.0 and level > 0.6:
		var h: float = _hash(_time * 7.31 + _seed)
		_next_arc = lerpf(ARC_GAP.x, ARC_GAP.y, h)
		var a: float = lerpf(0.05, 0.7, _hash(_time * 3.7 + _seed + 1.0))
		_arcs.append([a, minf(1.0, a + lerpf(0.2, 0.45, h)), 0.0, _time + _seed])
	for i: int in range(_arcs.size() - 1, -1, -1):
		_arcs[i][2] = float(_arcs[i][2]) + delta
		if float(_arcs[i][2]) > ARC_LIFE:
			_arcs.remove_at(i)
	_arc_mesh.clear_surfaces()
	if _arcs.is_empty():
		return
	var cam: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	var view: Vector3 = cam.global_transform.basis.z if cam != null else Vector3.BACK
	_arc_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for e: Array in _arcs:
		var fade: float = 1.0 - float(e[2]) / ARC_LIFE
		var pts: Array[Vector3] = []
		for k: int in ARC_SEGMENTS + 1:
			var t: float = lerpf(float(e[0]), float(e[1]), float(k) / ARC_SEGMENTS)
			var p: Vector3 = base.lerp(tip, t)
			if k > 0 and k < ARC_SEGMENTS:
				var s: float = float(e[3]) * 13.1 + k * 3.3
				p += Vector3(_hash(s) - 0.5, _hash(s + 1.7) - 0.5, _hash(s + 2.9) - 0.5) * 2.0 * ARC_JITTER
			pts.append(p)
		var c: Color = color.lerp(Color(1, 0.95, 0.9), 0.55) * (fade * 2.0)
		for k: int in ARC_SEGMENTS:
			var a: Vector3 = pts[k]
			var b: Vector3 = pts[k + 1]
			var side: Vector3 = (b - a).cross(view).normalized() * ARC_WIDTH
			for v: Vector3 in [a - side, a + side, b + side, a - side, b + side, b - side]:
				_arc_mesh.surface_set_color(c)
				_arc_mesh.surface_add_vertex(v)
	_arc_mesh.surface_end()


static func _hash(x: float) -> float:
	return fposmod(sin(x * 12.9898) * 43758.5453, 1.0)


func _blade_mat(core: bool) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = BLADE_SHADER
	m.set_shader_parameter("is_core", 1.0 if core else 0.0)
	m.set_shader_parameter("intensity", CORE_INTENSITY if core else AURA_INTENSITY)
	return m
