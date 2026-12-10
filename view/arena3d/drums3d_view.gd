# 押せて爆発するドラム缶（battle3d/drums_3d.gd）を描く。当たり判定の体の位置と向きを毎コマ写し、壊れたら隠す。
# 削られると赤く脈打ち（耐久が減るほど速く）、誘爆の火がつくと白く速く点滅する。状態は読むだけで書き換えない
extends Node3D

## 削られたときの脈の色と、脈の速さ（1秒あたり。耐久が 0 に近いほど max へ）、誘爆前の点滅の速さ
const WARN_COLOR := Color(1.6, 0.25, 0.05)
const WARN_HZ := Vector2(2.0, 9.0)
const FUSE_COLOR := Color(2.2, 1.8, 1.2)
const FUSE_HZ: float = 18.0

var world  # BattleWorld
## ドラム缶ごとの {"node": 見た目, "mat": 脈の色を重ねる材質}
var _views: Array[Dictionary] = []
var _clock: float = 0.0


func setup(target) -> void:
	world = target
	if world.drums == null:
		return
	for d in world.drums.drums:
		var node: Node3D = _make(d)
		add_child(node)
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.albedo_color = Color(0, 0, 0)
		for g: Node in node.find_children("*", "GeometryInstance3D", true, false):
			(g as GeometryInstance3D).material_overlay = m
		_views.append({"node": node, "mat": m})


## モデル（底が高さ0・高さ1）を height 倍して置く。読めなければ当たり判定と同じ円柱
func _make(d) -> Node3D:
	var holder := Node3D.new()
	var path: String = "res://assets/models/props/drum_hazard.glb"
	for p: Dictionary in world.stage.get("props", []):
		if bool(p.get("movable", false)):
			path = str(p["model"])
			break
	var scene: Variant = load(path) if ResourceLoader.exists(path) else null
	if scene is PackedScene:
		var model: Node3D = (scene as PackedScene).instantiate()
		model.scale = Vector3.ONE * float(d.height)
		holder.add_child(model)
	else:
		var mi := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = d.radius
		cyl.bottom_radius = d.radius
		cyl.height = d.height
		mi.mesh = cyl
		mi.position = Vector3(0, d.height * 0.5, 0)
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.6, 0.1, 0.08)
		mi.material_override = m
		holder.add_child(mi)
	return holder


func _process(delta: float) -> void:
	if world == null or world.drums == null:
		return
	_clock += delta
	var list: Array = world.drums.drums
	for k: int in mini(list.size(), _views.size()):
		var d = list[k]
		var node: Node3D = _views[k]["node"]
		node.visible = d.alive
		if not d.alive:
			continue
		node.global_transform = d.body.global_transform
		var glow := Color(0, 0, 0)
		if d.fuse_t >= 0.0:
			glow = FUSE_COLOR * (0.5 + 0.5 * sin(_clock * FUSE_HZ * TAU))
		elif d.hp < d.max_hp:
			var lost: float = 1.0 - d.hp / maxf(0.01, d.max_hp)
			var hz: float = lerpf(WARN_HZ.x, WARN_HZ.y, lost)
			glow = WARN_COLOR * (0.15 + 0.35 * lost) * (0.5 + 0.5 * sin(_clock * hz * TAU))
		(_views[k]["mat"] as StandardMaterial3D).albedo_color = glow
