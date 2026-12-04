# 3D物理の実験のステージの見た目。stages3d.json の部品（箱・坂）を、当たり判定と同じ形で描く。
# 当たり判定は battle3d/stage_builder.gd が作る。ここは描くだけ。速さが分かるよう、床に市松模様を貼る。
extends Node3D

const StageBuilder := preload("res://battle3d/stage_builder.gd")
const Data3D := preload("res://battle3d/data3d.gd")

const FLOOR_COLOR := Color(0.36, 0.36, 0.38)
const RAISED_COLOR := Color(0.55, 0.47, 0.36)
const RAMP_COLOR := Color(0.62, 0.52, 0.3)
const ABYSS_COLOR := Color(0.06, 0.02, 0.02)
## 加速板の板と矢印の色（光って見えるよう、陰をつけない）
const PAD_COLOR := Color(0.1, 0.45, 0.55)
const PAD_ARROW_COLOR := Color(0.55, 1.0, 1.0)
## 市松模様の1マスの大きさ（m）
const TILE: float = 1.0


func setup(stage: Dictionary, fall_y: float) -> void:
	var checker: Texture2D = _checker_texture()
	for b: Dictionary in stage.get("boxes", []):
		var mesh := BoxMesh.new()
		mesh.size = Data3D.vec3(b["size"])
		var top: float = float(b["pos"][1]) + float(b["size"][1]) * 0.5
		var color: Color = FLOOR_COLOR if top <= 0.01 else RAISED_COLOR
		_add(mesh, Transform3D(Basis.IDENTITY, Data3D.vec3(b["pos"])), _material(color, checker))
	for r: Dictionary in stage.get("ramps", []):
		var prism := PrismMesh.new()
		var size: Array = r["size"]
		prism.size = Vector3(float(size[0]), float(size[1]), float(size[2]))
		prism.left_to_right = 1.0  # 高い側が +x（StageBuilder.ramp_points と同じ形）
		var local := Transform3D(Basis.IDENTITY, Vector3(0, float(size[1]) * 0.5, 0))
		_add(prism, StageBuilder.ramp_transform(r) * local, _material(RAMP_COLOR, checker))
	for pad: Dictionary in stage.get("boost_pads", []):
		_add_boost_pad(pad)
	# 穴の底の代わりに、落下線より下に暗い面を敷く
	var abyss := PlaneMesh.new()
	abyss.size = Vector2(200, 200)
	var dark := StandardMaterial3D.new()
	dark.albedo_color = ABYSS_COLOR
	_add(abyss, Transform3D(Basis.IDENTITY, Vector3(0, fall_y - 1.0, 0)), dark)


## 加速板：薄い板と、打ち出す向きを指す山形の矢印3つ
func _add_boost_pad(pad: Dictionary) -> void:
	var pos: Array = pad["pos"]
	var size: Array = pad["size"]
	var center := Vector3(float(pos[0]), float(pos[1]), float(pos[2]))
	var plate := BoxMesh.new()
	plate.size = Vector3(float(size[0]), 0.04, float(size[1]))
	_add(plate, Transform3D(Basis.IDENTITY, center + Vector3(0, 0.02, 0)), _glow(PAD_COLOR))
	# 板の向きの座標（+x が打ち出す向き）で矢印を並べる
	var dir_basis := Basis(Vector3.UP, -deg_to_rad(float(pad["dir_deg"])))
	var along: float = float(size[0]) if int(pad["dir_deg"]) % 180 == 0 else float(size[1])
	var across: float = float(size[1]) if int(pad["dir_deg"]) % 180 == 0 else float(size[0])
	var arm := BoxMesh.new()
	arm.size = Vector3(across * 0.45, 0.03, 0.18)
	for k: int in 3:
		var x: float = (float(k) - 1.0) * along * 0.28
		for side: float in [-1.0, 1.0]:
			# 「>」の上と下の線。先が +x を指す
			var b := dir_basis * Basis(Vector3.UP, side * deg_to_rad(35.0))
			var local := Vector3(x - across * 0.09, 0.05, side * across * 0.13)
			_add(arm, Transform3D(b, center + dir_basis * local), _glow(PAD_ARROW_COLOR))


func _glow(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = color
	return m


func _add(mesh: Mesh, xform: Transform3D, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.transform = xform
	mi.material_override = mat
	add_child(mi)


func _material(color: Color, checker: Texture2D) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.albedo_texture = checker
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE / (TILE * 2.0)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	m.roughness = 0.9
	return m


static func _checker_texture() -> Texture2D:
	var img := Image.create(2, 2, false, Image.FORMAT_RGB8)
	img.set_pixel(0, 0, Color(1, 1, 1))
	img.set_pixel(1, 1, Color(1, 1, 1))
	img.set_pixel(1, 0, Color(0.82, 0.82, 0.82))
	img.set_pixel(0, 1, Color(0.82, 0.82, 0.82))
	return ImageTexture.create_from_image(img)
