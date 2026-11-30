extends Control
## Controles de toque: joystick flutuante (metade esquerda da tela) e
## botões virtuais à direita. Injeta as MESMAS ações do teclado/gamepad
## (move_*, sprint, shoot, pass, jump, lock, reset_ball). Só aparece em dispositivos
## com tela de toque. Editor de posição/tamanho dos botões entra no M2.

const KitScript = preload("res://scripts/ui/ui_kit.gd")

var enabled: bool = false
var _shoot_y0: float = 0.0
var _shoot_p0: Vector2 = Vector2.ZERO
var _shoot_drag: Vector2 = Vector2.ZERO   # arrasto analógico do botão CHUTE (px)

var _idle_t: float = 0.0
var _redraw_t: float = 0.0
var _last_view: Vector2 = Vector2.ZERO

var _joy_id: int = -1
var _joy_origin: Vector2 = Vector2.ZERO
var _joy_pos: Vector2 = Vector2.ZERO
var _joy_strength: Vector2 = Vector2.ZERO

# nome -> { action, label, center, radius, finger }
var _buttons: Dictionary = {}


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	enabled = OS.has_feature("mobile") or DisplayServer.is_touchscreen_available()
	visible = enabled
	_buttons = {
		"shoot": {"col": Color(1.0, 0.78, 0.2), "action": "shoot", "label": "CHUTE", "center": Vector2.ZERO, "radius": Config.f("touch.button_big_radius"), "finger": -1},
		"pass": {"col": Color(0.3, 0.9, 0.5), "action": "pass", "label": "PASSE", "center": Vector2.ZERO, "radius": Config.f("touch.button_small_radius"), "finger": -1},
		"jump": {"col": Color(0.85, 0.92, 1.0), "action": "jump", "label": "PULO", "center": Vector2.ZERO, "radius": Config.f("touch.button_small_radius"), "finger": -1},
		"lock": {"col": Color(0.45, 0.85, 1.0), "action": "lock", "label": "MIRA", "center": Vector2.ZERO, "radius": Config.f("touch.button_small_radius") * 0.8, "finger": -1},
		"dribble": {"col": Color(0.75, 0.5, 1.0), "action": "dribble", "label": "DRIBLE", "center": Vector2.ZERO, "radius": Config.f("touch.button_small_radius"), "finger": -1},
		"tackle": {"col": Color(1.0, 0.35, 0.4), "action": "tackle", "label": "CARRINHO", "center": Vector2.ZERO, "radius": Config.f("touch.button_small_radius"), "finger": -1},
		"awaken": {"col": Color(1.0, 0.85, 0.3), "action": "awaken", "label": "DESPERTAR", "center": Vector2.ZERO, "radius": Config.f("touch.button_small_radius"), "finger": -1},
		"reset": {"col": Color(0.7, 0.7, 0.8), "action": "reset_ball", "label": "R", "center": Vector2.ZERO, "radius": Config.f("touch.button_small_radius") * 0.55, "finger": -1},
	}


## Verdadeiro se o dedo está controlando joystick ou botão (senão gira a câmera).
func claims(index: int) -> bool:
	if index == _joy_id:
		return true
	for key: String in _buttons.keys():
		if int((_buttons[key] as Dictionary)["finger"]) == index:
			return true
	return false


func _layout() -> void:
	var view: Vector2 = get_viewport_rect().size
	var inset: Vector4 = KitScript.safe_inset(get_viewport())
	var m: float = Config.f("touch.margin")
	var sc: float = clampf(float(Game.settings.get("touch_scale", 1.0)), 0.7, 1.4)
	var big: float = Config.f("touch.button_big_radius") * sc
	var small: float = Config.f("touch.button_small_radius") * sc
	var gap: float = 14.0
	for rk: String in ["pass", "jump", "dribble", "tackle", "awaken"]:
		_buttons[rk]["radius"] = small
	_buttons["shoot"]["radius"] = big
	_buttons["lock"]["radius"] = small * 0.8
	_buttons["reset"]["radius"] = small * 0.55
	var shoot: Vector2 = Vector2(view.x - inset.z - m * 0.6 - big, view.y - inset.w - m * 0.6 - big)
	_buttons["shoot"]["center"] = shoot
	# Botões em arco ao redor do CHUTE (alcance natural do polegar): anel 1 = ações frequentes,
	# anel 2 = desarme e Despertar. Sem botão de sprint (a corrida é automática).
	var r1: float = big + small + gap
	var r2: float = r1 + small * 2.0 + gap
	_buttons["pass"]["center"] = shoot + _arc(r1, 180.0)
	_buttons["dribble"]["center"] = shoot + _arc(r1, 134.0)
	_buttons["jump"]["center"] = shoot + _arc(r1, 88.0)
	_buttons["tackle"]["center"] = shoot + _arc(r2, 168.0)
	_buttons["awaken"]["center"] = shoot + _arc(r2, 128.0)
	_buttons["lock"]["center"] = Vector2(view.x - inset.z - 50.0, 130.0 + inset.y)
	_buttons["reset"]["center"] = Vector2(view.x - inset.z - 50.0, 215.0 + inset.y)
	for key: String in _buttons.keys():
		var c: Vector2 = _buttons[key]["center"]
		var r: float = float(_buttons[key]["radius"])
		_buttons[key]["center"] = Vector2(clampf(c.x, inset.x + r, view.x - inset.z - r), clampf(c.y, inset.y + r, view.y - inset.w - r))


func _arc(radius: float, deg: float) -> Vector2:
	return Vector2(cos(deg_to_rad(deg)), -sin(deg_to_rad(deg))) * radius


func _process(delta: float) -> void:
	if not enabled:
		return
	# Economia de CPU em celulares fracos: o layout só é recalculado de vez em quando e a tela
	# de toque só redesenha todo quadro enquanto há dedo em algum controle (parado: ~8x/s).
	_idle_t += delta
	var view: Vector2 = get_viewport_rect().size
	if view != _last_view or _idle_t >= 0.5:
		_last_view = view
		_layout()
	var touched: bool = _joy_id != -1
	if not touched:
		for key: String in _buttons.keys():
			if int((_buttons[key] as Dictionary)["finger"]) != -1:
				touched = true
				break
	_redraw_t += delta
	if touched or _redraw_t >= 0.12:
		_redraw_t = 0.0
		queue_redraw()
	if _idle_t >= 0.5:
		_idle_t = 0.0


func _input(event: InputEvent) -> void:
	if not enabled:
		return
	if event is InputEventScreenTouch:
		var touch: InputEventScreenTouch = event
		if touch.pressed:
			_on_press(touch.index, touch.position)
		else:
			_on_release(touch.index)
	elif event is InputEventScreenDrag:
		var drag: InputEventScreenDrag = event
		if drag.index == _joy_id:
			_joy_pos = drag.position
			_update_stick()
		elif int((_buttons["shoot"] as Dictionary)["finger"]) == drag.index:
			# CHUTE ANALÓGICO: arrastar o botão mira o chute. Horizontal = direção (até ±50°),
			# vertical = altura (quanto mais arrasta pra cima, mais alto).
			_shoot_drag = drag.position - _shoot_p0
			var ax: float = clampf(_shoot_drag.x / 110.0, -1.0, 1.0)
			if absf(_shoot_drag.x) > 10.0:
				Input.action_press("aim_right" if ax > 0.0 else "aim_left", clampf(absf(ax), 0.05, 0.98))
				Input.action_release("aim_left" if ax > 0.0 else "aim_right")
			else:
				Input.action_release("aim_left")
				Input.action_release("aim_right")
			var dy: float = -_shoot_drag.y
			if dy > 12.0:
				Input.action_press("aim_up", clampf(dy / 110.0, 0.05, 0.98))
				Input.action_release("aim_down")
			else:
				Input.action_release("aim_up")
				Input.action_release("aim_down")


func _on_press(index: int, pos: Vector2) -> void:
	for key: String in _buttons.keys():
		var b: Dictionary = _buttons[key]
		if pos.distance_to(b["center"]) <= float(b["radius"]) * 1.15:
			b["finger"] = index
			Input.action_press(String(b["action"]))
			if key == "shoot":
				_shoot_y0 = pos.y
				_shoot_p0 = pos
				_shoot_drag = Vector2.ZERO
			return
	var view: Vector2 = get_viewport_rect().size
	if _joy_id == -1 and pos.x < view.x * Config.f("touch.joystick_zone_fraction"):
		_joy_id = index
		_joy_origin = pos
		_joy_pos = pos
		_update_stick()


func _on_release(index: int) -> void:
	for key: String in _buttons.keys():
		var b: Dictionary = _buttons[key]
		if int(b["finger"]) == index:
			b["finger"] = -1
			Input.action_release(String(b["action"]))
			if key == "shoot":
				Input.action_release("aim_up")
				Input.action_release("aim_down")
				Input.action_release("aim_left")
				Input.action_release("aim_right")
				_shoot_drag = Vector2.ZERO
	if index == _joy_id:
		_joy_id = -1
		_joy_strength = Vector2.ZERO
		_apply_stick()


func _update_stick() -> void:
	var radius: float = Config.f("touch.joystick_radius")
	var delta: Vector2 = (_joy_pos - _joy_origin).limit_length(radius)
	var s: Vector2 = delta / radius
	if s.length() < Config.f("touch.deadzone"):
		s = Vector2.ZERO
	_joy_strength = s
	_apply_stick()


func _apply_stick() -> void:
	_set_axis("move_right", "move_left", _joy_strength.x)
	_set_axis("move_back", "move_forward", _joy_strength.y)


func _set_axis(positive: String, negative: String, value: float) -> void:
	if value > 0.0:
		Input.action_press(positive, value)
		Input.action_release(negative)
	elif value < 0.0:
		Input.action_press(negative, -value)
		Input.action_release(positive)
	else:
		Input.action_release(positive)
		Input.action_release(negative)


func _awaken_state() -> Vector2:
	## x = fluxo 0..1, y = 1 se pronto/ativo
	var arena: Node = get_parent()
	var pl: Node = arena.get("player") if arena != null else null
	if pl == null or not is_instance_valid(pl):
		return Vector2.ZERO
	if bool(pl.get("awakened")):
		return Vector2(1.0, 1.0)
	return Vector2(clampf(float(pl.get("flow")) / Config.f("flow.max"), 0.0, 1.0), 1.0 if bool(pl.call("awaken_ready")) else 0.0)


func _draw() -> void:
	if not enabled:
		return
	_draw_aim_hint()
	var opacity: float = clampf(float(Game.settings.get("touch_opacity", Config.f("touch.opacity"))), 0.15, 1.0)
	var radius: float = Config.f("touch.joystick_radius")
	var view: Vector2 = get_viewport_rect().size
	var tms: float = float(Time.get_ticks_msec()) / 1000.0
	var base: Vector2 = _joy_origin if _joy_id != -1 else Vector2(Config.f("touch.margin") + radius * 1.2, view.y - Config.f("touch.margin") - radius * 1.2)
	var thumb: Vector2 = base + (_joy_strength * radius if _joy_id != -1 else Vector2.ZERO)
	# joystick: base com sombra, marcadores de direção e botão que se acende ao puxar
	var pull: float = _joy_strength.length()
	draw_circle(base + Vector2(0, 4), radius, Color(0, 0, 0, opacity * 0.25))
	draw_circle(base, radius, Color(1.0, 1.0, 1.0, opacity * 0.16))
	draw_arc(base, radius, 0.0, TAU, 56, Color(1.0, 1.0, 1.0, opacity * (0.7 + 0.3 * pull)), 3.0)
	draw_arc(base, radius * 0.62, 0.0, TAU, 40, Color(1.0, 1.0, 1.0, opacity * 0.25), 2.0)
	for i: int in range(4):
		var ang: float = float(i) * PI / 2.0
		var tip: Vector2 = base + Vector2(cos(ang), sin(ang)) * radius * 0.82
		draw_circle(tip, 4.0, Color(1.0, 1.0, 1.0, opacity * 0.55))
	if _joy_id != -1:
		draw_line(base, thumb, Color(0.5, 0.9, 1.0, opacity * 0.5), 5.0)
	draw_circle(thumb + Vector2(0, 3), radius * 0.42, Color(0, 0, 0, opacity * 0.3))
	draw_circle(thumb, radius * 0.42, Color(0.9, 0.97, 1.0, opacity * (0.55 + 0.35 * pull)))
	draw_circle(thumb - Vector2(radius * 0.1, radius * 0.1), radius * 0.16, Color(1.0, 1.0, 1.0, opacity * 0.5))

	var font: Font = ThemeDB.fallback_font
	var aw: Vector2 = _awaken_state()
	for key: String in _buttons.keys():
		var b: Dictionary = _buttons[key]
		var pressed: bool = int(b["finger"]) != -1
		var c: Vector2 = b["center"]
		var col: Color = b["col"]
		var r: float = float(b["radius"]) * (1.08 if pressed else 1.0)
		var a_fill: float = opacity * (1.5 if pressed else 0.5)
		var dim: float = 1.0
		if key == "awaken":
			dim = 1.0 if aw.y > 0.5 else 0.45
			if aw.y > 0.5:
				var pulse: float = 0.5 + 0.5 * sin(tms * 6.0)
				draw_circle(c, r * (1.2 + 0.12 * pulse), Color(col.r, col.g, col.b, 0.22 * pulse))
		draw_circle(c + Vector2(0, 4), r, Color(0, 0, 0, opacity * 0.3 * dim))
		draw_circle(c, r, Color(col.r * 0.35, col.g * 0.35, col.b * 0.35, a_fill * dim))
		draw_circle(c - Vector2(0, r * 0.18), r * 0.78, Color(col.r, col.g, col.b, a_fill * 0.55 * dim))
		if key == "awaken":
			draw_arc(c, r + 5.0, -PI / 2.0, -PI / 2.0 + TAU * aw.x, 48, Color(1.0, 0.9, 0.4, 0.95), 5.0)
		draw_arc(c, r, 0.0, TAU, 44, Color(col.r, col.g, col.b, minf(opacity + 0.35, 1.0) * dim), 3.5 if pressed else 2.5)
		var fs: int = int(r * 0.34)
		var label: String = String(b["label"])
		var tw: float = font.get_string_size(label, HORIZONTAL_ALIGNMENT_CENTER, -1, fs).x
		if tw > r * 1.8:
			fs = int(float(fs) * r * 1.8 / tw)
		var tpos: Vector2 = c + Vector2(-r, float(fs) * 0.35)
		draw_string_outline(font, tpos, label, HORIZONTAL_ALIGNMENT_CENTER, r * 2.0, fs, 6, Color(0, 0, 0, 0.8 * dim))
		draw_string(font, tpos, label, HORIZONTAL_ALIGNMENT_CENTER, r * 2.0, fs, Color(1.0, 1.0, 1.0, minf(opacity + 0.45, 1.0) * dim))


## Seta de mira do chute analógico: mostra para onde (e quão alto) o chute vai enquanto arrasta.
func _draw_aim_hint() -> void:
	if int((_buttons["shoot"] as Dictionary)["finger"]) == -1:
		return
	var c: Vector2 = (_buttons["shoot"] as Dictionary)["center"]
	var v: Vector2 = _shoot_drag.limit_length(110.0)
	var col: Color = Color(1.0, 0.9, 0.35, 0.9)
	draw_arc(c, float((_buttons["shoot"] as Dictionary)["radius"]) * 1.25, 0.0, TAU, 40, Color(1.0, 0.9, 0.35, 0.35), 3.0)
	if v.length() > 8.0:
		draw_line(c, c + v, col, 5.0)
		draw_circle(c + v, 11.0, col)
