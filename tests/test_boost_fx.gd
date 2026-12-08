# ブースターの見た目と演出（view/arena3d/boost_flame_view.gd、speed_lines_view.gd、robot3d_view.gd のブースター）のテスト。
# 噴射はブースト中だけつき、止めると消える。風の線はブースト中だけ出る。ブースターを付けると噴射口ごとに炎ができる。
extends "res://tests/support/test_case.gd"

const BoostFlameView := preload("res://view/arena3d/boost_flame_view.gd")
const SpeedLinesView := preload("res://view/arena3d/speed_lines_view.gd")
const Robot3DView := preload("res://view/arena3d/robot3d_view.gd")
const Data3D := preload("res://battle3d/data3d.gd")
const BattleWorld := preload("res://battle3d/battle_world.gd")


func _tree() -> SceneTree:
	return Engine.get_main_loop() as SceneTree


func test_flame_turns_on_and_off() -> void:
	var f := BoostFlameView.new()
	_tree().root.add_child(f)
	f.setup(0.2)
	check(f.power == 0.0, "はじめは消えている")
	f.active = true
	# process_frame はノードの _process より先に来るので、2回待つと1回分進んでいる
	await _tree().process_frame
	await _tree().process_frame
	check(f.flash > 0.8, "点火した瞬間は強く光る（%.2f）" % f.flash)
	for k: int in 20:
		await _tree().process_frame
	check(f.power > 0.99, "ブースト中はすぐ全開になる（%.2f）" % f.power)
	var visible_meshes: int = 0
	for c: Node in f.get_children():
		if c is MeshInstance3D and (c as MeshInstance3D).visible:
			visible_meshes += 1
			check((c as MeshInstance3D).transform.basis.determinant() != 0.0 and (c as Node3D).position.is_finite(),
				"炎の形の数値が壊れない")
	check(visible_meshes >= 4, "芯・外側の炎、陽炎、噴射口の光が見える（%d）" % visible_meshes)
	check(f._light.visible and f._light.light_energy > 0.0, "噴射中は炎が周りを照らす")
	for mi: MeshInstance3D in [f._core, f._outer, f._haze]:
		var sm := mi.material_override as ShaderMaterial
		check(sm != null and sm.shader != null and float(sm.get_shader_parameter("power")) > 0.99,
			"炎・陽炎のシェーダーに今の強さが渡る")
	check(f.flash < 0.8, "点火の光はすぐ弱まる（%.2f）" % f.flash)
	f.active = false
	for k: int in 60:
		await _tree().process_frame
	check(f.power < 0.01, "止めると消える（%.2f）" % f.power)
	check(not f._light.visible, "止めると光も消える")
	f.queue_free()


func test_speed_lines_only_while_boosting() -> void:
	var s := SpeedLinesView.new()
	_tree().root.add_child(s)
	await _tree().process_frame
	check(s.power == 0.0, "はじめは出ていない")
	s.active = true
	for k: int in 30:
		await _tree().process_frame
	check(s.power > 0.9, "ブースト中は風の線が出る（%.2f）" % s.power)
	s.active = false
	for k: int in 60:
		await _tree().process_frame
	check(s.power < 0.01, "ブーストが終わると消える（%.2f）" % s.power)
	s.queue_free()


func test_booster_has_a_flame_per_nozzle() -> void:
	var d := Data3D.new()
	d.load_dir()
	var w := BattleWorld.new()
	_tree().root.add_child(w)
	w.setup(d, "terrace", 1)
	for look: Array in [["", ""], ["body_brick", "loco_wheel"], ["body_disc", "loco_hover"]]:
		w.set_chassis(0, look[0], look[1])
		var v := Robot3DView.new()
		w.add_child(v)
		v.setup(w.robots[0], Color.RED, look[0], look[1])
		v.set_skills(["skill_booster"])
		check(v._boost_flames.size() >= 2, "%s：ブースターの噴射口ごとに炎がある（%d）" % [look, v._boost_flames.size()])
		for fl: BoostFlameView in v._boost_flames:
			check(v.to_local(fl.global_position).x < 0.0, "%s：噴射口は機体の中心より後ろ" % [look])
		v.set_skills([])
		check(v._boost_flames.is_empty(), "%s：外すと炎もなくなる" % [look])
		v.queue_free()
	w.queue_free()
