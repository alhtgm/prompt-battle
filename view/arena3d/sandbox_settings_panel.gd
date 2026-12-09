# 3D試走場の設定画面（開発用）。右上の歯車ボタンか Esc で開き、操作キー・感度・カメラ・機体のパーツを選ぶ。
# 値は sandbox_settings.gd に入れ、変わるたびに changed を出す（試走場が反映して保存する）。開いている間、試走場は試合を止める。
extends Control

const Settings := preload("res://view/arena3d/sandbox_settings.gd")

## 値が変わった（試走場が反映して保存する）
signal changed
## 閉じた
signal closed

const PANEL_SIZE := Vector2(780, 580)
const BG_COLOR := Color(0.11, 0.115, 0.13, 0.97)
const EDGE_COLOR := Color(0.85, 0.5, 0.2)
const DIM_COLOR := Color(0, 0, 0, 0.45)
const FONT_SIZE: int = 16
const NOTE_COLOR := Color(0.7, 0.7, 0.72)
const WAIT_TEXT: String = "キー入力待ち　Escで取消"


## 歯車の絵（右上のボタンに重ねる。フォントに⚙がなくても出るように線で描く）
class GearIcon extends Control:
	var color: Color = Color(0.92, 0.9, 0.85)
	var hole: Color = Color(0.12, 0.12, 0.14)

	func _draw() -> void:
		var c: Vector2 = size * 0.5
		var r: float = minf(size.x, size.y) * 0.5
		var teeth: int = 8
		var pts := PackedVector2Array()
		for k: int in teeth * 4:
			var a: float = TAU * (float(k) + 0.5) / float(teeth * 4)
			var rr: float = r if k % 4 == 1 or k % 4 == 2 else r * 0.74
			pts.append(c + Vector2(cos(a), sin(a)) * rr)
		draw_colored_polygon(pts, color)
		draw_circle(c, r * 0.32, hole)


var settings: Settings
## 待っている操作の名前（キーを押すと割り当てる。"" なら待っていない）
var _waiting: String = ""
var _key_buttons: Dictionary = {}
var _sliders: Dictionary = {}
var _slider_labels: Dictionary = {}
var _invert_check: CheckBox
var _cam_mode_opt: OptionButton
var _chase_opt: OptionButton
var _loadout_opts: Array[OptionButton] = []
var _booster_checks: Array[CheckBox] = []
var _jetpack_checks: Array[CheckBox] = []
var _hook_checks: Array[CheckBox] = []
var _frame_opts: Array[OptionButton] = []
var _frame_ids: Array[String] = []
var _message: Label
var tabs: TabContainer


## cam_mode_text / loadout_text は選べるものの呼び名、robot_names / robot_colors は機体の呼び名と色、
## frame_ids / frame_names は選べるフレームのID（parts.json）と呼び名
func setup(target: Settings, cam_mode_text: Array[String], loadout_text: Array[String],
		robot_names: Array[String], robot_colors: Array[Color],
		frame_ids: Array[String] = [], frame_names: Array[String] = []) -> void:
	settings = target
	_frame_ids = frame_ids.duplicate()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = DIM_COLOR
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = PANEL_SIZE
	var sb := StyleBoxFlat.new()
	sb.bg_color = BG_COLOR
	sb.border_color = EDGE_COLOR
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(16)
	panel.add_theme_stylebox_override("panel", sb)
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)

	var title := _label("設定", 22)
	box.add_child(title)
	tabs = TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tabs.add_theme_font_size_override("font_size", FONT_SIZE)
	box.add_child(tabs)
	tabs.add_child(_build_keys_tab())
	tabs.add_child(_build_sensitivity_tab())
	tabs.add_child(_build_camera_tab(cam_mode_text))
	tabs.add_child(_build_parts_tab(loadout_text, robot_names, robot_colors, frame_names))

	_message = _label("", FONT_SIZE, NOTE_COLOR)
	box.add_child(_message)
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_END
	buttons.add_theme_constant_override("separation", 12)
	box.add_child(buttons)
	var reset := _button("初期設定に戻す")
	reset.pressed.connect(_on_reset)
	buttons.add_child(reset)
	var close_b := _button("閉じる")
	close_b.pressed.connect(close)
	buttons.add_child(close_b)
	visible = false
	refresh()


func open() -> void:
	_waiting = ""
	_message.text = ""
	refresh()
	visible = true


func close() -> void:
	if not visible:
		return
	_waiting = ""
	visible = false
	closed.emit()


func is_open() -> bool:
	return visible


## 設定の値を画面の部品へ写す（値が変わったときの知らせは出さない）
func refresh() -> void:
	for action: String in _key_buttons:
		var b: Button = _key_buttons[action]
		b.text = WAIT_TEXT if action == _waiting else Settings.key_text(settings.keys[action] as Key)
	for name: String in _sliders:
		(_sliders[name] as HSlider).set_value_no_signal(float(settings.values[name]))
		_update_slider_label(name)
	_invert_check.set_pressed_no_signal(settings.invert_y)
	_cam_mode_opt.select(settings.cam_mode)
	_chase_opt.select(0 if settings.chase else 1)
	for i: int in _frame_opts.size():
		_frame_opts[i].select(maxi(0, _frame_ids.find(settings.frame[i])))
	for i: int in _loadout_opts.size():
		_loadout_opts[i].select(settings.loadout[i])
		_booster_checks[i].set_pressed_no_signal(settings.booster[i])
		_jetpack_checks[i].set_pressed_no_signal(settings.jetpack[i])
		_hook_checks[i].set_pressed_no_signal(settings.hook[i])


## キーを待っている間はそのキーを割り当てる。待っていないときは Esc で閉じる
func _input(event: InputEvent) -> void:
	if not visible or not (event is InputEventKey):
		return
	var ek := event as InputEventKey
	if not ek.pressed or ek.echo:
		return
	var key: Key = ek.physical_keycode if ek.physical_keycode != KEY_NONE else ek.keycode
	if _waiting != "":
		if key == Settings.RESERVED_KEY:
			_message.text = "取り消しました"
		else:
			bind_key(_waiting, key)
		_waiting = ""
		refresh()
		get_viewport().set_input_as_handled()
	elif key == Settings.RESERVED_KEY:
		close()
		get_viewport().set_input_as_handled()


## action に key を割り当て、画面の知らせを出す（テストからも呼ぶ）
func bind_key(action: String, key: Key) -> void:
	var swapped: String = settings.bind(action, key)
	if swapped == "-":
		_message.text = "%s は使えません" % Settings.key_text(key)
		return
	var text: String = "%s を %s にしました" % [Settings.ACTION_TEXT[action], Settings.key_text(key)]
	if swapped != "":
		text += "　%s は %s に入れ替えました" % [Settings.ACTION_TEXT[swapped],
			Settings.key_text(settings.keys[swapped] as Key)]
	_message.text = text
	refresh()
	changed.emit()


func _on_reset() -> void:
	settings.reset_defaults()
	_waiting = ""
	_message.text = "初期設定に戻しました"
	refresh()
	changed.emit()


# ---- タブ ----

func _build_keys_tab() -> Control:
	var scroll := ScrollContainer.new()
	scroll.name = "操作キー"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(box)
	box.add_child(_label("ボタンを押して新しいキーを入力します。重なったキーは入れ替わります。設定は Esc で開閉します。",
		14, NOTE_COLOR, true))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 24)
	grid.add_theme_constant_override("v_separation", 4)
	box.add_child(grid)
	for action: String in Settings.ACTION_ORDER:
		if action == "cam_left":
			grid.add_child(_label("試走場", 14, NOTE_COLOR))
			grid.add_child(Control.new())
		var l := _label(Settings.ACTION_TEXT[action])
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(l)
		var b := _button("")
		b.custom_minimum_size = Vector2(240, 0)
		b.pressed.connect(_on_key_button.bind(action))
		grid.add_child(b)
		_key_buttons[action] = b
	return scroll


func _on_key_button(action: String) -> void:
	_waiting = action
	_message.text = "%s に使うキーを押してください" % Settings.ACTION_TEXT[action]
	refresh()


func _build_sensitivity_tab() -> Control:
	var box := _tab_box("感度")
	_add_slider(box, "mouse_deg_per_pixel", "マウス感度", "%.2f 度/px")
	_add_slider(box, "cam_turn_deg", "キーでのカメラ回転速度", "%.0f 度/秒")
	_add_slider(box, "steer_gain", "ハンドルの効き", "%.1f")
	_invert_check = CheckBox.new()
	_invert_check.text = "マウスの上下を反転"
	_invert_check.add_theme_font_size_override("font_size", FONT_SIZE)
	_invert_check.toggled.connect(func(on: bool) -> void:
		settings.invert_y = on
		changed.emit())
	box.add_child(_invert_check)
	return box


func _build_camera_tab(cam_mode_text: Array[String]) -> Control:
	var box := _tab_box("カメラ")
	box.add_child(_label("カメラ操作"))
	_cam_mode_opt = _option(cam_mode_text)
	_cam_mode_opt.item_selected.connect(func(index: int) -> void:
		settings.cam_mode = index
		changed.emit())
	box.add_child(_cam_mode_opt)
	box.add_child(_label("視点"))
	_chase_opt = _option(["追いかける", "見下ろす"])
	_chase_opt.item_selected.connect(func(index: int) -> void:
		settings.chase = index == 0
		changed.emit())
	box.add_child(_chase_opt)
	_add_slider(box, "cam_distance", "カメラの距離", "×%.2f")
	_add_slider(box, "fov", "視野角", "%.0f 度")
	return box


func _build_parts_tab(loadout_text: Array[String], robot_names: Array[String], robot_colors: Array[Color],
		frame_names: Array[String]) -> Control:
	var box := _tab_box("機体のパーツ")
	for i: int in settings.loadout.size():
		# 1段目：フレームと武器。2段目：付け外しするパーツ
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 16)
		var name_l := _label(robot_names[i], 18, robot_colors[i])
		name_l.custom_minimum_size = Vector2(48, 0)
		row.add_child(name_l)
		if not frame_names.is_empty():
			row.add_child(_label("フレーム"))
			var fopt := _option(frame_names)
			fopt.custom_minimum_size = Vector2(200, 0)
			fopt.item_selected.connect(func(index: int) -> void:
				settings.frame[i] = _frame_ids[index]
				changed.emit())
			row.add_child(fopt)
			_frame_opts.append(fopt)
		row.add_child(_label("武器"))
		var opt := _option(loadout_text)
		opt.custom_minimum_size = Vector2(240, 0)
		opt.item_selected.connect(func(index: int) -> void:
			settings.loadout[i] = index
			changed.emit())
		row.add_child(opt)
		_loadout_opts.append(opt)
		box.add_child(row)
		row = HBoxContainer.new()
		row.add_theme_constant_override("separation", 16)
		var indent := Control.new()
		indent.custom_minimum_size = Vector2(48, 0)
		row.add_child(indent)
		var chk := CheckBox.new()
		chk.text = "ブースター"
		chk.add_theme_font_size_override("font_size", FONT_SIZE)
		chk.toggled.connect(func(on: bool) -> void:
			settings.booster[i] = on
			changed.emit())
		row.add_child(chk)
		_booster_checks.append(chk)
		var jet := CheckBox.new()
		jet.text = "ジェットパック"
		jet.add_theme_font_size_override("font_size", FONT_SIZE)
		jet.toggled.connect(func(on: bool) -> void:
			settings.jetpack[i] = on
			changed.emit())
		row.add_child(jet)
		_jetpack_checks.append(jet)
		var hk := CheckBox.new()
		hk.text = "チェーンフック"
		hk.add_theme_font_size_override("font_size", FONT_SIZE)
		hk.toggled.connect(func(on: bool) -> void:
			settings.hook[i] = on
			changed.emit())
		row.add_child(hk)
		_hook_checks.append(hk)
		box.add_child(row)
	box.add_child(_label("フレームを替えると、その機体はHP満タンで出る位置に戻ります。", 14, NOTE_COLOR, true))
	box.add_child(_label("3Dで使える武器はリフター、ロケット、ハンマーです。", 14, NOTE_COLOR, true))
	box.add_child(_label("武器は相手が前方に入ると自動で使います。変更はすぐ反映されます。", 14, NOTE_COLOR, true))
	box.add_child(_label("チェーンフックは武器とは別に付けられます。手動運転のときだけ使えます。", 14, NOTE_COLOR, true))
	return box


# ---- 部品 ----

func _tab_box(tab_name: String) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.name = tab_name
	box.add_theme_constant_override("separation", 10)
	return box


func _add_slider(box: VBoxContainer, name: String, text: String, fmt: String) -> void:
	var head := HBoxContainer.new()
	var l := _label(text)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(l)
	var v := _label("")
	v.set_meta("fmt", fmt)
	head.add_child(v)
	box.add_child(head)
	var r: Array = Settings.RANGES[name]
	var s := HSlider.new()
	s.min_value = float(r[0])
	s.max_value = float(r[1])
	s.step = float(r[2])
	s.custom_minimum_size = Vector2(0, 24)
	s.value_changed.connect(func(value: float) -> void:
		settings.set_value(name, value)
		_update_slider_label(name)
		changed.emit())
	box.add_child(s)
	_sliders[name] = s
	_slider_labels[name] = v


func _update_slider_label(name: String) -> void:
	var v: Label = _slider_labels[name]
	v.text = str(v.get_meta("fmt")) % float(settings.values[name])


func _label(text: String, font_size: int = FONT_SIZE, color: Color = Color(0.92, 0.92, 0.9), wrap: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size = Vector2(PANEL_SIZE.x - 60, 0)
	return l


func _button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", FONT_SIZE)
	return b


func _option(items: Array) -> OptionButton:
	var o := OptionButton.new()
	o.add_theme_font_size_override("font_size", FONT_SIZE)
	for t: Variant in items:
		o.add_item(str(t))
	return o
