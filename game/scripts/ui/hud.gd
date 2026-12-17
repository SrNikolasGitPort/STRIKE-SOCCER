extends CanvasLayer
## HUD da partida: placar, cronômetro, stamina, força do chute, Flow, Despertar,
## 6 slots de skill (3 normais + 3 de Despertar, clicáveis/tocáveis), avisos e FPS.

signal pause_requested

var _score: Label
var _score_plate: Panel
var _blue_name: Label
var _red_name: Label
var _time: Label
var _message: Label
var _fps: Label
var _stamina_bar: ProgressBar
var _power_bar: ProgressBar
var _flow_bar: ProgressBar
var _awake_label: Label
var _toast_box: VBoxContainer
var _msg_tween: Tween
var _slots: Array[Dictionary] = []
var _player: Node = null
var _names: Array[String] = ["AZUL", "VERMELHO"]
var _last_score: Array[int] = [0, 0]
var _root: Control
var _elev_bar: ProgressBar
var _ball_arrow: Polygon2D = null
var _cross: Label
const KitScript = preload("res://scripts/ui/ui_kit.gd")


func _ready() -> void:
	layer = 10
	var root: Control = Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_root = root
	KitScript.apply_safe(root)

	var plate: Panel = Panel.new()
	_score_plate = plate
	_place(plate, Control.PRESET_CENTER_TOP, Vector2(-212, 16), Vector2(424, 62))
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var frame: StyleBoxFlat = StyleBoxFlat.new()
	frame.bg_color = Color(0.024, 0.045, 0.078, 0.94)
	frame.border_color = Color(0.42, 0.64, 0.75, 0.55)
	frame.set_border_width_all(1)
	frame.set_corner_radius_all(6)
	plate.add_theme_stylebox_override("panel", frame)
	root.add_child(plate)
	_blue_name = _label(root, 18, Control.PRESET_CENTER_TOP, Vector2(-199, 20), Vector2(119, 52))
	_blue_name.add_theme_color_override("font_color", Color("#79DCFF"))
	_blue_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_red_name = _label(root, 18, Control.PRESET_CENTER_TOP, Vector2(80, 20), Vector2(119, 52))
	_red_name.add_theme_color_override("font_color", Color("#FFA98B"))
	_red_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_score = _label(root, 33, Control.PRESET_CENTER_TOP, Vector2(-80, 15), Vector2(160, 40))
	_time = _label(root, 15, Control.PRESET_CENTER_TOP, Vector2(-80, 52), Vector2(160, 19))
	_time.add_theme_color_override("font_color", Color("#AFC5D7"))
	_fps = _label(root, 16, Control.PRESET_TOP_RIGHT, Vector2(-190.0, 10.0), Vector2(110.0, 24.0))
	_fps.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_message = _label(root, 88, Control.PRESET_CENTER, Vector2(-520.0, -90.0), Vector2(1040.0, 130.0))
	_message.visible = false

	_stamina_bar = _bar(root, Control.PRESET_TOP_LEFT, Vector2(20.0, 20.0), Vector2(220.0, 14.0), Color(0.3, 0.85, 1.0))
	_build_flow(root)
	_power_bar = _bar(root, Control.PRESET_CENTER_BOTTOM, Vector2(-130.0, -210.0), Vector2(260.0, 14.0), Color(1.0, 0.75, 0.2))
	_power_bar.visible = false
	_elev_bar = _bar(root, Control.PRESET_CENTER_BOTTOM, Vector2(-130.0, -232.0), Vector2(260.0, 10.0), Color(0.4, 0.95, 1.0))
	_elev_bar.visible = false
	_cross = _label(root, 34, Control.PRESET_CENTER, Vector2(-20.0, -20.0), Vector2(40.0, 40.0))
	_cross.text = "+"
	_cross.visible = false

	_toast_box = VBoxContainer.new()
	_place(_toast_box, Control.PRESET_TOP_RIGHT, Vector2(-380.0, 44.0), Vector2(360.0, 200.0))
	_toast_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_toast_box)

	var pause: Button = Button.new()
	pause.text = "II"
	_place(pause, Control.PRESET_TOP_RIGHT, Vector2(-70.0, 8.0), Vector2(56.0, 40.0))
	pause.pressed.connect(func() -> void: pause_requested.emit())
	pause.focus_mode = Control.FOCUS_NONE
	root.add_child(pause)

	for i: int in range(8):
		_make_slot(root, i)

	set_score(0, 0)
	set_time(0.0)


func _is_touch() -> bool:
	return OS.has_feature("mobile") or DisplayServer.is_touchscreen_available()


## No toque, as skills ficam entre o joystick (esquerda) e os botões (direita), sem sobrepor.
func _slot_size(cnt: int = 6) -> float:
	var w: float = get_viewport().get_visible_rect().size.x
	if _is_touch():
		return clampf((w - 810.0 - 52.0) / float(cnt), 40.0, 70.0)
	return clampf(w / (float(cnt) * 2.5), 48.0, 88.0)


func _slot_shift() -> float:
	return -75.0 if _is_touch() else 0.0


func _build_flow(root: Control) -> void:
	var size: float = _slot_size()
	var total: float = 6.0 * size + 5.0 * 6.0 + 22.0
	_flow_bar = _bar(root, Control.PRESET_CENTER_BOTTOM, Vector2(-total / 2.0 + _slot_shift(), -size - 52.0), Vector2(total, 24.0), Color(0.6, 0.4, 1.0))
	_flow_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	_flow_bar.gui_input.connect(_flow_input)
	_awake_label = _label(root, 15, Control.PRESET_CENTER_BOTTOM, Vector2(-total / 2.0 + _slot_shift(), -size - 52.0), Vector2(total, 24.0))
	_awake_label.add_theme_constant_override("outline_size", 5)


func _flow_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		Input.action_press("awaken")
		get_tree().create_timer(0.12).timeout.connect(func() -> void: Input.action_release("awaken"))


func _make_slot(root: Control, i: int) -> void:
	var size: float = _slot_size()
	var gap: float = 6.0
	var group_gap: float = 22.0 if i >= 3 else 0.0
	var total: float = 6.0 * size + 5.0 * gap + 22.0
	var x: float = -total / 2.0 + float(i) * (size + gap) + group_gap + _slot_shift()
	var panel: Panel = Panel.new()
	_place(panel, Control.PRESET_CENTER_BOTTOM, Vector2(x, -size - 14.0), Vector2(size, size))
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.05, 0.12, 0.82)
	sb.set_corner_radius_all(6)
	sb.set_border_width_all(2)
	sb.border_color = Color(1.0, 0.82, 0.2) if i >= 3 else Color(0.4, 0.7, 1.0)
	panel.add_theme_stylebox_override("panel", sb)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(panel)
	var icon: TextureRect = TextureRect.new()
	icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	icon.offset_left = 8.0
	icon.offset_top = 6.0
	icon.offset_right = -8.0
	icon.offset_bottom = -size * 0.36
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(icon)
	var nm: Label = Label.new()
	nm.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	nm.offset_top = -size * 0.36
	nm.offset_left = 2.0
	nm.offset_right = -2.0
	nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nm.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	nm.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	nm.clip_text = true
	nm.add_theme_font_size_override("font_size", int(clampf(size * 0.15, 9.0, 13.0)))
	nm.add_theme_constant_override("outline_size", 3)
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(nm)
	var cd: Label = Label.new()
	cd.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cd.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cd.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cd.add_theme_font_size_override("font_size", int(size * 0.4))
	cd.add_theme_color_override("font_outline_color", Color.BLACK)
	cd.add_theme_constant_override("outline_size", 6)
	cd.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(cd)
	var key: Label = Label.new()
	key.text = str(i + 1)
	key.position = Vector2(5.0, 1.0)
	key.add_theme_font_size_override("font_size", 14)
	key.add_theme_constant_override("outline_size", 4)
	key.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(key)
	var action: String = "skill_%d" % (i + 1)
	panel.gui_input.connect(_slot_input.bind(action))
	_slots.append({"panel": panel, "icon": icon, "cd": cd, "sb": sb, "sid": "", "name": nm})


func _slot_input(ev: InputEvent, action: String) -> void:
	if ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		Input.action_press(action)
		get_tree().create_timer(0.12).timeout.connect(func() -> void: Input.action_release(action))


func _place(c: Control, preset: int, offset: Vector2, size: Vector2) -> void:
	c.set_anchors_preset(preset)
	c.offset_left = offset.x
	c.offset_top = offset.y
	c.offset_right = offset.x + size.x
	c.offset_bottom = offset.y + size.y


func _label(parent: Control, font_size: int, preset: int, offset: Vector2, size: Vector2) -> Label:
	var l: Label = Label.new()
	_place(l, preset, offset, size)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", Color.WHITE)
	l.add_theme_color_override("font_outline_color", Color(0.02, 0.03, 0.08))
	l.add_theme_constant_override("outline_size", 8)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


func _bar(parent: Control, preset: int, offset: Vector2, size: Vector2, color: Color) -> ProgressBar:
	var b: ProgressBar = ProgressBar.new()
	_place(b, preset, offset, size)
	b.min_value = 0.0
	b.max_value = 1.0
	b.step = 0.001
	b.show_percentage = false
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fill: StyleBoxFlat = StyleBoxFlat.new()
	fill.bg_color = color
	fill.set_corner_radius_all(6)
	var back: StyleBoxFlat = StyleBoxFlat.new()
	back.bg_color = Color(0.0, 0.0, 0.0, 0.5)
	back.set_corner_radius_all(6)
	b.add_theme_stylebox_override("fill", fill)
	b.add_theme_stylebox_override("background", back)
	parent.add_child(b)
	return b


## Mantém a pausa e os controles de habilidade disponíveis durante a cena.
func set_cinematic(active: bool) -> void:
	var alpha: float = 0.0 if active else 1.0
	for control: Control in [_score_plate, _score, _time, _blue_name, _red_name, _message, _cross, _awake_label, _stamina_bar, _flow_bar]:
		control.self_modulate.a = alpha


func set_team_names(a: String, b: String) -> void:
	_names = [a, b]
	set_score(_last_score[0], _last_score[1])


func set_score(blue: int, red: int) -> void:
	_last_score = [blue, red]
	_blue_name.text = _names[0]
	_red_name.text = _names[1]
	_score.text = "%d  :  %d" % [blue, red]


@warning_ignore("integer_division")
func set_time(seconds_left: float) -> void:
	if seconds_left > 3000.0:
		_time.text = "∞"
		return
	var s: int = int(ceilf(maxf(seconds_left, 0.0)))
	_time.text = "%d:%02d" % [s / 60, s % 60]


func bind_player(p: Node) -> void:
	_player = p
	for i: int in range(8):
		_slots[i]["sid"] = "?"
	_layout_slots(int((p.get("skill_ids") as Array).size()), int((p.get("awake_ids") as Array).size()))


## Reposiciona os slots conforme o personagem (3+3 normal; 4+4 Classe Admin).
func _layout_slots(n: int, na: int) -> void:
	var cnt: int = clampi(n + na, 1, 8)
	var size: float = _slot_size(cnt)
	var gap: float = 6.0
	var total: float = float(cnt) * size + float(cnt - 1) * gap + 22.0
	for i: int in range(_slots.size()):
		var panel: Panel = _slots[i]["panel"]
		var gg: float = 22.0 if i >= n else 0.0
		var x: float = -total / 2.0 + float(i) * (size + gap) + gg + _slot_shift()
		_place(panel, Control.PRESET_CENTER_BOTTOM, Vector2(x, -size - 14.0), Vector2(size, size))
	if _flow_bar != null:
		_place(_flow_bar, Control.PRESET_CENTER_BOTTOM, Vector2(-total / 2.0 + _slot_shift(), -size - 52.0), Vector2(total, 24.0))
	if _awake_label != null:
		_place(_awake_label, Control.PRESET_CENTER_BOTTOM, Vector2(-total / 2.0 + _slot_shift(), -size - 52.0), Vector2(total, 24.0))


func set_locked(on: bool) -> void:
	_cross.visible = on
	toast(Game.t("Trava de mira: ON", "Aim lock: ON") if on else Game.t("Trava de mira: OFF", "Aim lock: OFF"), Color(0.5, 0.9, 1.0))


## Seta na borda da tela apontando para a bola quando ela está fora da câmera.
func _update_ball_arrow() -> void:
	if _root == null or _player == null:
		return
	if _ball_arrow == null:
		_ball_arrow = Polygon2D.new()
		_ball_arrow.polygon = PackedVector2Array([Vector2(0, -20), Vector2(15, 14), Vector2(0, 7), Vector2(-15, 14)])
		_ball_arrow.color = Color(1.0, 0.85, 0.3, 0.9)
		_ball_arrow.visible = false
		_root.add_child(_ball_arrow)
	var cam: Camera3D = get_viewport().get_camera_3d()
	var ball: Node = _player.get("ball")
	if cam == null or ball == null or not bool(Game.settings.get("ball_arrow", true)):
		_ball_arrow.visible = false
		return
	var wp: Vector3 = (ball as Node3D).global_position
	var view: Vector2 = get_viewport().get_visible_rect().size
	var behind: bool = cam.is_position_behind(wp)
	var sp: Vector2 = cam.unproject_position(wp)
	var margin: float = 70.0
	if not behind and sp.x > margin and sp.x < view.x - margin and sp.y > margin and sp.y < view.y - margin:
		_ball_arrow.visible = false
		return
	var center: Vector2 = view * 0.5
	var dir: Vector2 = sp - center
	if behind:
		dir = -dir
	if dir.length() < 1.0:
		dir = Vector2(0.0, 1.0)
	dir = dir.normalized()
	var half: Vector2 = view * 0.5 - Vector2(margin, margin)
	var k: float = minf(half.x / maxf(absf(dir.x), 0.001), half.y / maxf(absf(dir.y), 0.001))
	_ball_arrow.position = center + dir * k
	_ball_arrow.rotation = dir.angle() + PI / 2.0
	_ball_arrow.visible = true


func update_bars(stamina_ratio: float, charge: float, charging: bool) -> void:
	if _root != null:
		KitScript.apply_safe(_root)
	if _player != null and is_instance_valid(_player):
		_elev_bar.visible = false
		_update_ball_arrow()
	_stamina_bar.value = stamina_ratio
	_stamina_bar.modulate = Color(1.0, 0.45, 0.35) if stamina_ratio < 0.25 else Color.WHITE
	_power_bar.visible = charging
	_power_bar.value = charge
	_fps.visible = bool(Game.settings.get("show_fps", false)) or OS.is_debug_build()
	_fps.text = "%d FPS" % Engine.get_frames_per_second()
	if _player == null or not is_instance_valid(_player):
		return
	var awake: bool = bool(_player.get("awakened"))
	var fmax: float = Config.f("flow.max")
	var is_ready: bool = bool(_player.call("awaken_ready"))
	if awake:
		_flow_bar.value = float(_player.get("awake_left")) / Config.f("awakening.duration_s")
		_awake_label.text = Game.t("DESPERTAR!", "AWAKENING!")
		_set_fill(_flow_bar, Color(1.0, 0.82, 0.2))
	elif is_ready:
		_flow_bar.value = 1.0
		var pulse: float = 0.5 + 0.5 * sin(Time.get_ticks_msec() / 140.0)
		_set_fill(_flow_bar, Color(1.0, 0.82, 0.2).lerp(Color(1.0, 1.0, 0.7), pulse))
		_awake_label.text = Game.t("DESPERTAR [G]", "AWAKEN [G]")
	else:
		_flow_bar.value = float(_player.get("flow")) / fmax
		_set_fill(_flow_bar, Color(0.6, 0.4, 1.0))
		_awake_label.text = "%s %d%%" % [Game.t("FLUXO", "FLOW"), int(float(_player.get("flow")) / fmax * 100.0)]
	var n_norm: int = int((_player.get("skill_ids") as Array).size())
	for i: int in range(8):
		_update_slot(i, awake, n_norm)


func _set_fill(bar: ProgressBar, color: Color) -> void:
	var sb: StyleBox = bar.get_theme_stylebox("fill")
	if sb is StyleBoxFlat:
		(sb as StyleBoxFlat).bg_color = color


func _update_slot(i: int, awake: bool, n_norm: int) -> void:
	var slot: Dictionary = _slots[i]
	var sid: String = String(_player.call("skill_at", i))
	var panel: Panel = slot["panel"]
	if sid != String(slot["sid"]):
		slot["sid"] = sid
		var icon: TextureRect = slot["icon"]
		(slot["name"] as Label).text = Game.skill_name(sid) if sid != "" else ""
		if sid == "":
			icon.texture = null
		else:
			var eff: String = String(Game.skill(sid).get("effect", "shot"))
			icon.texture = load("res://assets/textures/icons/skill_" + eff + ".png")
	panel.visible = sid != "" or i < n_norm
	var left: float = float(_player.call("cooldown_left", i))
	var cd: Label = slot["cd"]
	var locked: bool = sid != "" and i >= n_norm and not awake
	var usable: bool = sid != "" and not locked
	if locked:
		cd.text = Game.t("FLUXO", "FLOW")
	else:
		cd.text = "%.0f" % ceilf(left) if left > 0.05 and usable else ""
	var text_size: int = 12 if locked else int(panel.size.x * 0.4)
	if cd.get_theme_font_size("font_size") != text_size:
		cd.add_theme_font_size_override("font_size", text_size)
	var text_color: Color = Color(1.0, 0.9, 0.45) if locked else Color.WHITE
	if cd.get_theme_color("font_color") != text_color:
		cd.add_theme_color_override("font_color", text_color)
	panel.modulate = Color(1, 1, 1, 0.75 if locked else (1.0 if usable and left <= 0.05 else 0.45))


func toast(text: String, color: Color = Color.WHITE) -> void:
	var l: Label = Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 20)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 6)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_box.add_child(l)
	var tw: Tween = l.create_tween()
	tw.tween_interval(3.5)
	tw.tween_property(l, "modulate:a", 0.0, 0.4)
	tw.tween_callback(l.queue_free)


## Mensagem grande no centro. duration <= 0 mantém até a próxima mensagem.
func show_message(text: String, color: Color, duration: float) -> void:
	if _msg_tween != null:
		_msg_tween.kill()
	_message.text = text
	_message.add_theme_color_override("font_color", color)
	_message.visible = true
	_message.modulate = Color.WHITE
	_message.pivot_offset = _message.size / 2.0
	_message.scale = Vector2(1.6, 1.6)
	_msg_tween = create_tween()
	_msg_tween.tween_property(_message, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if duration > 0.0:
		_msg_tween.tween_interval(duration)
		_msg_tween.tween_property(_message, "modulate:a", 0.0, 0.3)
		_msg_tween.tween_callback(func() -> void: _message.visible = false)


func hide_message() -> void:
	if _msg_tween != null:
		_msg_tween.kill()
	_message.visible = false
