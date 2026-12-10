# 噴射の炎（見た目だけ）。このノードの +z の向きへ噴く。人型メカのブースターと、背中の羽根（ビット）の噴射に使う。
# 外の青い炎・中の白く熱い芯（衝撃波の節＝ショックダイヤモンド入り、fx_thruster.gdshader）・噴射口の光・後ろへ飛ぶ火の粉・周りを照らす光・
# 炎の後ろの景色が揺れる陽炎（fx_distort.gdshader）を重ねる。炎は明るさ 1 を超える色で描き、画面の光のにじみに拾わせる。
# 出力（throttle）はなめらかに上げ下げし、点火した瞬間は炎が長く伸びて閃光と輪が出る。
extends Node3D

const VfxKit := preload("res://view/arena3d/vfx_kit.gd")
const THRUSTER_SHADER := preload("res://view/shaders/fx/fx_thruster.gdshader")
const FLARE_SHADER := preload("res://view/shaders/fx/fx_flare.gdshader")
const SPARK_SHADER := preload("res://view/shaders/fx/fx_spark.gdshader")

## 出力が上がる・下がる速さ（1秒あたり）
const RISE_RATE: float = 14.0
const FALL_RATE: float = 6.0
## 点火したときに炎を伸ばす割合と、それが収まる速さ（1秒あたり）
const IGNITE_KICK: float = 0.8
const KICK_DECAY: float = 5.0
## 炎の長さのちらつき（割合）と速さ
const FLICKER: float = 0.12
const FLICKER_SPEED: float = 31.0
## 芯の長さと太さ（外の炎に対する割合）
const CORE_LENGTH: float = 0.5
const CORE_RADIUS: float = 0.5
## 照明の強さ・届く距離（m、大きさ 1 のとき）
const LIGHT_ENERGY: float = 2.5
const LIGHT_RANGE: float = 5.0
const COLOR := Color(0.35, 0.8, 1.0)
## 炎の明るさ（外の炎・芯）
const PLUME_INTENSITY: float = 1.6
const CORE_INTENSITY: float = 3.0
## 陽炎：炎に対する太さ・長さの倍率と、景色をずらす量（画面の幅に対する割合）
const HAZE_WIDTH: float = 1.9
const HAZE_LENGTH: float = 1.5
const HAZE_STRENGTH: float = 0.014

## 目標の出力（0〜1。持ち主が毎フレーム入れる）
var throttle: float = 0.0
## 今の出力
var level: float = 0.0
## 炎の長さ（m）と噴射口の半径（m）、照明と火の粉を出すか
var length: float = 1.0
var radius: float = 0.12
var with_light: bool = true
var with_sparks: bool = true
## 点火の演出を出す部品箱（なければ出さない）
var kit: VfxKit
var _kick: float = 0.0
var _time: float = 0.0
var _plume: MeshInstance3D
var _core: MeshInstance3D
var _glow: MeshInstance3D
var _haze: MeshInstance3D
var _mat_haze: ShaderMaterial
var _mat_plume: ShaderMaterial
var _mat_core: ShaderMaterial
var _light: OmniLight3D
var _sparks: CPUParticles3D
var _phase: float = 0.0


## 炎の長さ・噴射口の半径・照明と火の粉の有無を決めて、部品を作る
func setup(flame_length: float, nozzle_radius: float, light_on: bool = true, sparks_on: bool = true, phase: float = 0.0) -> void:
	length = flame_length
	radius = nozzle_radius
	with_light = light_on
	with_sparks = sparks_on
	_phase = phase
	_mat_plume = _thruster_mat(PLUME_INTENSITY, 3.0, 0.5)
	_mat_core = _thruster_mat(CORE_INTENSITY, 4.0, 1.0)
	_mat_core.set_shader_parameter("glow_color", Color(0.55, 0.9, 1.0))
	_plume = _cone(radius, radius * 0.3, _mat_plume)
	_core = _cone(radius * CORE_RADIUS, radius * 0.08, _mat_core)
	_mat_haze = VfxKit.distort_material(2, HAZE_STRENGTH, 3.0, 5.0)
	_haze = _cone(radius * HAZE_WIDTH, radius * HAZE_WIDTH * 0.8, _mat_haze)
	var flare := ShaderMaterial.new()
	flare.shader = FLARE_SHADER
	flare.set_shader_parameter("tint", COLOR)
	flare.set_shader_parameter("rays", 0.0)
	flare.set_shader_parameter("intensity", 2.2)
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	_glow = MeshInstance3D.new()
	_glow.mesh = q
	_glow.material_override = flare
	_glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_glow)
	if with_light:
		_light = OmniLight3D.new()
		_light.light_color = COLOR
		_light.omni_range = LIGHT_RANGE
		_light.shadow_enabled = false
		_light.position = Vector3(0.0, 0.0, length * 0.4)
		add_child(_light)
	if with_sparks:
		_sparks = CPUParticles3D.new()
		var sm := QuadMesh.new()
		sm.size = Vector2(0.03, 0.35)
		sm.center_offset = Vector3(0.0, -0.175, 0.0)
		_sparks.mesh = sm
		var spm := ShaderMaterial.new()
		spm.shader = SPARK_SHADER
		_sparks.material_override = spm
		_sparks.amount = 24
		_sparks.lifetime = 0.3
		_sparks.local_coords = false
		_sparks.direction = Vector3(0.0, 0.0, 1.0)
		_sparks.spread = 10.0
		_sparks.initial_velocity_min = 8.0
		_sparks.initial_velocity_max = 16.0
		_sparks.gravity = Vector3.DOWN * 4.0
		_sparks.particle_flag_align_y = true
		_sparks.lifetime_randomness = 0.5
		_sparks.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		_sparks.emission_sphere_radius = radius * 0.5
		var g := Gradient.new()
		g.colors = PackedColorArray([Color(1, 1, 1, 1), COLOR, Color(0.1, 0.3, 1.0, 0.0)])
		g.offsets = PackedFloat32Array([0.0, 0.3, 1.0])
		_sparks.color_ramp = g
		_sparks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_sparks.emitting = false
		_sparks.position = Vector3(0.0, 0.0, length * 0.15)
		add_child(_sparks)
	_apply(0.0)


## 炎の色を変える（暴走モードの赤など）。color は外の炎の色、k は元の色からの変わり具合（0〜1）
func set_color(color: Color, k: float) -> void:
	var glow: Color = COLOR.lerp(color, k)
	_mat_plume.set_shader_parameter("glow_color", glow)
	_mat_plume.set_shader_parameter("tail_color", Color(0.1, 0.25, 1.0).lerp(color.darkened(0.5), k))
	_mat_core.set_shader_parameter("glow_color", Color(0.55, 0.9, 1.0).lerp(color.lightened(0.35), k))
	_mat_core.set_shader_parameter("tail_color", Color(0.1, 0.25, 1.0).lerp(color.darkened(0.5), k))
	(_glow.material_override as ShaderMaterial).set_shader_parameter("tint", glow)
	if _light != null:
		_light.light_color = glow
	if _sparks != null:
		_sparks.color_ramp.colors = PackedColorArray([Color(1, 1, 1, 1), glow, Color(glow.r * 0.3, glow.g * 0.3, glow.b * 0.6, 0.0)])


## 点火：炎を一瞬長く伸ばし、噴射口に閃光と輪を出す
func ignite() -> void:
	_kick = IGNITE_KICK
	if kit != null and is_inside_tree():
		var back: Vector3 = global_transform.basis.z.normalized()
		kit.flash(global_position + back * length * 0.2, radius * 14.0, COLOR, 0.22, 4.0, 0.8)
		kit.ring(global_position + back * length * 0.15, back, radius * 22.0, 0.35, COLOR)


func _process(delta: float) -> void:
	_time += delta
	var rate: float = RISE_RATE if throttle > level else FALL_RATE
	level = lerpf(level, throttle, 1.0 - exp(-rate * delta))
	_kick = maxf(0.0, _kick - KICK_DECAY * _kick * delta - 0.2 * delta)
	_apply(delta)


func _apply(_delta: float) -> void:
	var k: float = level
	var on: bool = k > 0.02
	_plume.visible = on
	_core.visible = on
	_glow.visible = on
	_haze.visible = on
	if _sparks != null:
		_sparks.emitting = k > 0.5
	if _light != null:
		_light.visible = on
		_light.light_energy = LIGHT_ENERGY * k * (0.85 + 0.3 * absf(sin(_time * 23.0 + _phase)))
	if not on:
		return
	var flick: float = 1.0 + FLICKER * (sin(_time * FLICKER_SPEED + _phase) * 0.6 + sin(_time * FLICKER_SPEED * 1.7 + _phase * 2.0) * 0.4)
	var l: float = length * (0.35 + 0.65 * k) * flick * (1.0 + _kick)
	var w: float = 0.6 + 0.4 * k
	_place_cone(_plume, l, w * (1.0 + _kick * 0.3))
	_place_cone(_core, l * CORE_LENGTH, w)
	_place_cone(_haze, l * HAZE_LENGTH, w)
	_mat_haze.set_shader_parameter("fade", k * (1.0 + _kick))
	_mat_plume.set_shader_parameter("throttle", k)
	_mat_core.set_shader_parameter("throttle", k)
	_glow.scale = Vector3.ONE * radius * 7.0 * (0.6 + 0.4 * k) * (1.0 + _kick)


## 円錐（CylinderMesh：高さ 1、上の端が噴射口）を作る
func _cone(top: float, bottom: float, mat: ShaderMaterial) -> MeshInstance3D:
	var c := CylinderMesh.new()
	c.top_radius = top
	c.bottom_radius = bottom
	c.height = 1.0
	c.radial_segments = 16
	c.rings = 6
	c.cap_top = false
	c.cap_bottom = false
	var mi := MeshInstance3D.new()
	mi.mesh = c
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


## 円錐の上の端（噴射口）を原点に、長さ l で +z へ伸ばす。w は太さの倍率
func _place_cone(mi: MeshInstance3D, l: float, w: float) -> void:
	# 円錐の +y（上の端）を -z へ向けると、上の端が手前・下の端が +z へ伸びる
	var b := Basis(Vector3.RIGHT, deg_to_rad(-90.0)) * Basis.from_scale(Vector3(w, l, w))
	mi.transform = Transform3D(b, Vector3(0.0, 0.0, l * 0.5))


func _thruster_mat(intensity: float, diamonds: float, diamond_strength: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = THRUSTER_SHADER
	m.set_shader_parameter("intensity", intensity)
	m.set_shader_parameter("diamonds", diamonds)
	m.set_shader_parameter("diamond_strength", diamond_strength)
	return m
