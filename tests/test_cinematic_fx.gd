# EXモードの映画のようなエフェクト（vfx_kit.gd のゆがみ・破片・残り火、噴射と刃の陽炎、cinematic_post.gd の画面の仕上げ）のテスト。
# 当たりの演出がゆがみ・破片・残り火まで出してから全部消えること、噴射の陽炎が出力に合わせて出ること、
# 試走場で EX 機体がいる間だけ画面の仕上げと環境の色の調子（ACES）がかかり、外すと元に戻ることを確かめる。
extends "res://tests/support/test_case.gd"

const VfxKit := preload("res://view/arena3d/vfx_kit.gd")
const ThrusterFx := preload("res://view/arena3d/thruster_fx.gd")
const CinematicPost := preload("res://view/arena3d/cinematic_post.gd")


func _kinds(kit: Node) -> Dictionary:
	var out: Dictionary = {}
	for e: Array in kit._timed:
		out[e[3]] = int(out.get(e[3], 0)) + 1
	return out


func test_impact_layers_and_cleanup() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var kit := VfxKit.new()
	tree.root.add_child(kit)
	kit.impact(Vector3(0, 1, 0), Vector3.UP, 1.0, true)
	var k: Dictionary = _kinds(kit)
	check(k.has("shock"), "衝撃波で空気がゆがむ輪が出る")
	check(k.has("haze"), "当たりの後に熱の揺らぎが残る")
	var debris: bool = false
	var streak: bool = false
	for c: Node in kit.get_children():
		if c is CPUParticles3D and (c as CPUParticles3D).mesh is BoxMesh:
			debris = true
		if c is CPUParticles3D and (c as CPUParticles3D).material_override is ShaderMaterial:
			var m := (c as CPUParticles3D).material_override as ShaderMaterial
			if m.get_shader_parameter("streak") != null and float(m.get_shader_parameter("streak")) > 0.0:
				streak = true
	check(debris, "焼けた破片が飛ぶ")
	check(streak, "閃光に横のレンズの光の筋が入る")
	var ok: bool = true
	for f: int in 240:
		await tree.process_frame
		for e: Array in kit._timed:
			if e[3] == "shock" and is_instance_valid(e[0]):
				var p: Variant = ((e[0] as MeshInstance3D).material_override as ShaderMaterial).get_shader_parameter("progress")
				if p == null or not is_finite(float(p)) or float(p) < 0.0 or float(p) > 1.0:
					ok = false
	check(ok, "ゆがみの輪の進みが 0〜1 に収まる")
	check_eq(kit.active_count(), 0, "演出は全部消える")
	kit.queue_free()


func test_thruster_heat_haze_follows_throttle() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var t := ThrusterFx.new()
	tree.root.add_child(t)
	t.setup(1.0, 0.12)
	for f: int in 3:
		await tree.process_frame
	check(not t._haze.visible, "止まっている間は陽炎がない")
	t.throttle = 1.0
	for f: int in 30:
		await tree.process_frame
	check(t._haze.visible, "噴射している間は陽炎が出る")
	var fade: float = float(t._mat_haze.get_shader_parameter("fade"))
	check(fade > 0.8 and is_finite(fade), "陽炎の強さは出力に合わせる（%.2f）" % fade)
	t.queue_free()


func test_post_only_while_ex_mech() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var sandbox: Node3D = (load("res://view/arena3d/sandbox_3d.tscn") as PackedScene).instantiate()
	tree.root.add_child(sandbox)
	await tree.process_frame
	await tree.process_frame
	var post: CinematicPost = sandbox.post
	var tone0: int = post.env.tonemap_mode
	check(not post.active, "EX 機体がいなければ画面の仕上げはかけない")
	sandbox._set_ex(0, true)
	for f: int in 3:
		await tree.process_frame
	check(post.active, "EX 機体がいる間は画面の仕上げをかける")
	check_eq(post.env.tonemap_mode, Environment.TONE_MAPPER_ACES, "色の調子を映画のように（ACES）")
	sandbox._shake = 1.0
	await tree.process_frame
	check(post.punch > 0.5, "強い揺れで色ずれ・ぶれが入る")
	for f: int in 90:
		await tree.process_frame
	check(post.punch < 0.1, "色ずれ・ぶれはすぐ引く")
	sandbox._set_ex(0, false)
	for f: int in 3:
		await tree.process_frame
	check(not post.active, "EX 機体を外すと仕上げを外す")
	check_eq(post.env.tonemap_mode, tone0, "環境の色の調子も元に戻る")
	sandbox.queue_free()
