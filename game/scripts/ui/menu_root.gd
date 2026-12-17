extends Control
## Raiz dos menus: principal, seleção de modo, seleção de personagem, multiplayer
## e configurações. Cada tela é construída por código (sem .tscn manual).

const Kit = preload("res://scripts/ui/ui_kit.gd")
const CharSelectScript = preload("res://scripts/ui/char_select.gd")
const OnlineMenuScript = preload("res://scripts/ui/online_menu.gd")
const ProfileScript = preload("res://scripts/ui/profile_menu.gd")

var _current: Control = null
var _pending_mode: String = ""


func _ready() -> void:
	theme = Kit.make_theme()
	Kit.full(self)
	Sfx.music("menu_theme")
	Sfx.crowd(false)
	Engine.time_scale = 1.0
	get_tree().paused = false
	if Net.role != "" and Net.m == null:
		_go("online")
	else:
		_go("main")


func _go(screen: String) -> void:
	if screen == "main":
		_pending_mode = ""
	if _current != null:
		_current.queue_free()
		_current = null
	match screen:
		"mode":
			_current = _build_modes()
		"settings":
			_current = _build_settings()
		"online":
			_current = _build_online()
		"select":
			_current = _build_select(false)
		"profile":
			_current = _build_profile_screen()
		"lobby_pick":
			_current = _build_select(true)
		_:
			_current = _build_main()
	add_child(_current)
	_current.modulate.a = 0.0
	create_tween().tween_property(_current, "modulate:a", 1.0, 0.25)
	for ch: Node in _current.get_children():
		if ch is VBoxContainer:
			Kit.animate_in(ch)


# ------------------------------------------------------------------ principal
func _build_main() -> Control:
	var c: Control = Control.new()
	Kit.full(c)
	Kit.background(c)
	var margin: MarginContainer = MarginContainer.new()
	Kit.safe_full(margin)
	for side: String in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 48)
	for side: String in ["top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 32)
	c.add_child(margin)
	var layout: HBoxContainer = HBoxContainer.new()
	layout.add_theme_constant_override("separation", 48)
	margin.add_child(layout)

	var left: VBoxContainer = VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.15
	left.alignment = BoxContainer.ALIGNMENT_CENTER
	left.add_theme_constant_override("separation", 10)
	layout.add_child(left)
	left.add_child(Kit.label("STRIKE  /  SOCCER    •    01", 17, Kit.ACCENT))
	var headline: Label = Kit.label(Game.t("ARENA\nNOTURNA", "NIGHT\nARENA"), 64, Color.WHITE)
	headline.add_theme_constant_override("line_spacing", -8)
	left.add_child(headline)
	left.add_child(Kit.label(Game.t("Domine a bola. Libere seu Despertar.", "Control the ball. Unleash your Awakening."), 17, Color(0.67, 0.78, 0.85)))
	var info: Label = Kit.label("%s   /   %s %d   /   %d %s" % [Game.player_name, Game.t("NÍVEL", "LEVEL"), Game.level(), Game.coins, Game.t("MOEDAS", "COINS")], 17, Kit.GOLD)
	info.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	left.add_child(info)
	var play: Button = _main_button(Game.t("JOGAR  →", "PLAY  →"), "mode", Vector2(0, 64), 26)
	play.add_theme_stylebox_override("normal", Kit.box(Color(0.095, 0.39, 0.71), 4, Color(0.52, 0.78, 1.0), 1))
	left.add_child(play)
	for row_data: Array in [
		[[Game.t("PERSONAGENS", "CHARACTERS"), "select"], ["MULTIPLAYER", "online"]],
		[[Game.t("PERFIL", "PROFILE"), "profile"], [Game.t("CONFIGURAÇÕES", "SETTINGS"), "settings"]],
	]:
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		left.add_child(row)
		for entry: Array in row_data:
			var button: Button = _main_button(String(entry[0]), String(entry[1]), Vector2(0, 54), 18)
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(button)
	if not OS.has_feature("mobile") and not OS.has_feature("web"):
		left.add_child(Kit.button(Game.t("SAIR", "QUIT"), _on_quit, Vector2(0, 42), 16))

	var selected: Dictionary = Game.character(Game.selected_char)
	var hero: PanelContainer = PanelContainer.new()
	hero.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hero.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hero.size_flags_stretch_ratio = 0.85
	hero.add_theme_stylebox_override("panel", Kit.box(Color(0.025, 0.07, 0.13, 0.74), 5, Color(0.41, 0.66, 1.0, 0.54), 1))
	layout.add_child(hero)
	var hero_content: VBoxContainer = VBoxContainer.new()
	hero_content.add_theme_constant_override("separation", 6)
	hero.add_child(hero_content)
	hero_content.add_child(Kit.label(Game.t("ESCALAÇÃO  /  TITULAR", "LINEUP  /  STARTER"), 15, Kit.ACCENT))
	var portrait_holder: CenterContainer = CenterContainer.new()
	portrait_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hero_content.add_child(portrait_holder)
	var portrait: TextureRect = TextureRect.new()
	portrait.texture = Kit.portrait(Game.selected_char)
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.custom_minimum_size = Vector2(256, 320)
	portrait_holder.add_child(portrait)
	var name: Label = Kit.label(String(selected.get("full_name", selected.get("name", Game.selected_char))).to_upper(), 28)
	name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	hero_content.add_child(name)
	var rarity: String = String(selected.get("rarity", "raro"))
	hero_content.add_child(Kit.label("%s  /  #%02d" % [String(selected.get("position", "")), int(selected.get("number", 0))], 17, Config.rarity_color(rarity)))
	var stats: Dictionary = selected.get("stats", {})
	hero_content.add_child(Kit.label("%s %d   /   %s %d   /   %s %d" % [Game.t("CHUTE", "SHOT"), int(stats.get("chute", 0)), Game.t("VEL", "SPD"), int(stats.get("velocidade", 0)), Game.t("VISÃO", "VISION"), int(stats.get("visao", 0))], 14, Color(0.7, 0.84, 0.9)))
	hero_content.add_child(_main_button(Game.t("TROCAR PERSONAGEM", "CHANGE CHARACTER"), "select", Vector2(0, 50), 16))
	var ver: Label = Kit.label("v" + Config.VERSION + "  •  Fan game não oficial", 12, Color(0.6, 0.7, 0.8, 0.8), HORIZONTAL_ALIGNMENT_RIGHT)
	ver.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	ver.offset_left = -320.0
	ver.offset_top = -25.0
	ver.offset_right = -12.0
	ver.offset_bottom = -4.0
	c.add_child(ver)
	return c


func _main_button(text: String, screen: String, min_size: Vector2, font_size: int) -> Button:
	return Kit.button(text, _on_nav.bind(screen), min_size, font_size)


func _on_nav(screen: String) -> void:
	_go(screen)


func _on_quit() -> void:
	Game.save_game()
	get_tree().quit()


# ------------------------------------------------------------------- modos
func _build_modes() -> Control:
	var c: Control = Control.new()
	Kit.full(c)
	Kit.background(c)
	var margin: MarginContainer = MarginContainer.new()
	Kit.safe_full(margin)
	for side: String in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 60)
	for side: String in ["top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 36)
	c.add_child(margin)
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	margin.add_child(box)
	box.add_child(Kit.label("STRIKE  /  SOCCER", 16, Kit.ACCENT))
	box.add_child(Kit.label(Game.t("ESCOLHA SEU CAMPO", "CHOOSE YOUR PITCH"), 40))
	box.add_child(Kit.label(Game.t("Selecione como quer jogar.", "Choose how you want to play."), 18, Color(0.7, 0.8, 0.87)))
	var grid: GridContainer = GridContainer.new()
	grid.columns = 2
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 14)
	box.add_child(grid)
	var modes: Array = [
		["2v2", "2 VS 2", Game.t("Partida rápida de dupla contra bots", "Quick duo match against bots")],
		["4v4", "4 VS 4", Game.t("Partida em equipe com quatro jogadores", "Team match with four players")],
		["training", Game.t("TREINAMENTO", "TRAINING"), Game.t("Pratique chutes e habilidades contra o goleiro", "Practice shots and skills against the keeper")],
		["online", "MULTIPLAYER", Game.t("Salas online, amigos e ranking", "Online rooms, friends and ranking")],
	]
	for m: Array in modes:
		var card: Button = Kit.button("", _on_mode.bind(String(m[0])), Vector2(0, 120), 20)
		card.tooltip_text = String(m[1])
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.size_flags_vertical = Control.SIZE_EXPAND_FILL
		grid.add_child(card)
		var watermark: Label = Kit.label({"2v2": "02", "4v4": "04", "training": "01", "online": "∞"}.get(String(m[0]), ""), 76, Color(0.38, 0.78, 0.95, 0.12), HORIZONTAL_ALIGNMENT_RIGHT)
		watermark.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
		watermark.offset_left = -190.0
		watermark.offset_top = -115.0
		watermark.offset_right = -22.0
		watermark.offset_bottom = -10.0
		card.add_child(watermark)
		var contents: VBoxContainer = VBoxContainer.new()
		contents.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		contents.offset_left = 24.0
		contents.offset_top = 18.0
		contents.offset_right = -24.0
		contents.offset_bottom = -18.0
		contents.mouse_filter = Control.MOUSE_FILTER_IGNORE
		contents.add_theme_constant_override("separation", 8)
		card.add_child(contents)
		contents.add_child(Kit.label(String(m[1]), 26, Color.WHITE))
		var desc: Label = Kit.label(String(m[2]), 16, Color(0.68, 0.82, 0.9))
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		contents.add_child(desc)
		var space: Control = Control.new()
		space.size_flags_vertical = Control.SIZE_EXPAND_FILL
		space.mouse_filter = Control.MOUSE_FILTER_IGNORE
		contents.add_child(space)
		contents.add_child(Kit.label(Game.t("SELECIONAR  →", "SELECT  →"), 14, Kit.ACCENT))
	box.add_child(Kit.button("◀ " + Game.t("Voltar", "Back"), _on_nav.bind("main"), Vector2(180, 48), 18))
	return c


func _on_mode(mode: String) -> void:
	if mode == "online":
		_go("online")
		return
	_pending_mode = mode
	_go("select")


func _build_select(for_lobby: bool) -> Control:
	var cs: Control = CharSelectScript.new()
	cs.set("play_label", Game.t("CONFIRMAR", "CONFIRM") if for_lobby else (Game.t("JOGAR", "PLAY") if _pending_mode != "" else Game.t("SELECIONAR", "SELECT")))
	cs.connect("back", _on_nav.bind("online" if for_lobby else ("mode" if _pending_mode != "" else "main")))
	cs.connect("chosen", _on_chosen.bind(for_lobby))
	return cs


func _on_chosen(char_id: String, for_lobby: bool) -> void:
	if for_lobby:
		Net.set_my_char(char_id)
		_go("online")
		return
	if _pending_mode == "":
		_go("main")
		return
	Game.mode = _pending_mode
	Game.online_role = ""
	Game.selected_char = char_id
	Game.save_game()
	get_tree().change_scene_to_file("res://scenes/match/Match.tscn")


# ------------------------------------------------------------------ online
func _build_profile_screen() -> Control:
	var o: Control = ProfileScript.new()
	o.connect("back", _on_nav.bind("main"))
	return o


func _build_online() -> Control:
	var o: Control = OnlineMenuScript.new()
	o.connect("back", _on_nav.bind("main"))
	o.connect("open_profile", _on_nav.bind("profile"))
	o.connect("pick_character", _on_pick_lobby)
	return o


func _on_pick_lobby() -> void:
	_pending_mode = ""
	_go("lobby_pick")


# ------------------------------------------------------------ configurações
func _build_settings() -> Control:
	var c: Control = Control.new()
	Kit.full(c)
	Kit.background(c)
	var margin: MarginContainer = MarginContainer.new()
	Kit.safe_full(margin)
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 24)
	c.add_child(margin)
	var root: VBoxContainer = VBoxContainer.new()
	root.add_theme_constant_override("separation", 12)
	margin.add_child(root)
	var top: HBoxContainer = HBoxContainer.new()
	root.add_child(top)
	top.add_child(Kit.button("◀ " + Game.t("Voltar", "Back"), _on_settings_back, Vector2(150, 48), 20))
	top.add_child(Kit.label("  " + Game.t("CONFIGURAÇÕES", "SETTINGS"), 34, Kit.GOLD))
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)
	var panel: PanelContainer = PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(panel)
	var v: VBoxContainer = VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	panel.add_child(v)

	var lang_row: HBoxContainer = HBoxContainer.new()
	lang_row.add_child(Kit.label(Game.t("Idioma: ", "Language: "), 22))
	lang_row.add_child(Kit.button("Português", _set_lang.bind("pt"), Vector2(160, 44), 20))
	lang_row.add_child(Kit.button("English", _set_lang.bind("en"), Vector2(160, 44), 20))
	v.add_child(lang_row)

	for entry: Array in [["vol_master", "Volume geral", "Master volume"], ["vol_music", "Música", "Music"], ["vol_sfx", "Efeitos", "Effects"]]:
		var row: HBoxContainer = HBoxContainer.new()
		var l: Label = Kit.label(Game.t(String(entry[1]), String(entry[2])), 20)
		l.custom_minimum_size = Vector2(200, 0)
		row.add_child(l)
		var sl: HSlider = HSlider.new()
		sl.min_value = 0.0
		sl.max_value = 1.0
		sl.step = 0.05
		sl.value = float(Game.settings[String(entry[0])])
		sl.custom_minimum_size = Vector2(320, 30)
		sl.value_changed.connect(_on_volume.bind(String(entry[0])))
		row.add_child(sl)
		v.add_child(row)

	v.add_child(Kit.label(Game.t("Controles e câmera", "Controls and camera"), 22, Color(1.0, 0.9, 0.5)))
	for e2: Array in [["touch_scale", "Tamanho dos botões", "Button size", 0.7, 1.4], ["touch_opacity", "Opacidade dos botões", "Button opacity", 0.2, 1.0], ["cam_sens", "Sensibilidade da câmera", "Camera sensitivity", 0.5, 2.0]]:
		var row2: HBoxContainer = HBoxContainer.new()
		var l2: Label = Kit.label(Game.t(String(e2[1]), String(e2[2])), 20)
		l2.custom_minimum_size = Vector2(260, 0)
		row2.add_child(l2)
		var sl2: HSlider = HSlider.new()
		sl2.min_value = float(e2[3])
		sl2.max_value = float(e2[4])
		sl2.step = 0.05
		sl2.value = float(Game.settings.get(String(e2[0]), 1.0))
		sl2.custom_minimum_size = Vector2(320, 30)
		sl2.value_changed.connect(_on_setting.bind(String(e2[0])))
		row2.add_child(sl2)
		v.add_child(row2)
	for t2: Array in [["pass_marker", "Marcador do alvo do passe", "Pass target marker", true], ["ball_arrow", "Seta apontando a bola fora da tela", "Off-screen ball arrow", true], ["cam_shake", "Tremor de câmera nos chutes", "Camera shake on kicks", true], ["auto_pause", "Pausar sozinho ao sair do app", "Auto-pause when leaving the app", true], ["dyn_res", "Resolução dinâmica (mantém o FPS)", "Dynamic resolution (keeps FPS)", true]]:
		var tg: CheckButton = CheckButton.new()
		tg.text = Game.t(String(t2[1]), String(t2[2]))
		tg.button_pressed = bool(Game.settings.get(String(t2[0]), bool(t2[3])))
		tg.toggled.connect(_on_toggle.bind(String(t2[0])))
		v.add_child(tg)

	var q_row: HBoxContainer = HBoxContainer.new()
	q_row.add_child(Kit.label(Game.t("Qualidade gráfica: ", "Graphics quality: "), 22))
	var q_names: Array = [Game.t("Auto", "Auto"), Game.t("Baixa", "Low"), Game.t("Média", "Medium"), Game.t("Alta", "High")]
	for i: int in range(4):
		q_row.add_child(Kit.button(String(q_names[i]), _set_quality.bind(i - 1), Vector2(110, 44), 18))
	v.add_child(q_row)

	var cut: CheckButton = CheckButton.new()
	cut.text = Game.t("Reduzir cutscenes de skill (sem câmera lenta/letterbox)", "Reduce skill cutscenes (no slow-mo/letterbox)")
	cut.button_pressed = bool(Game.settings.get("reduce_cutscenes", false))
	cut.toggled.connect(_on_toggle.bind("reduce_cutscenes"))
	v.add_child(cut)
	var fps: CheckButton = CheckButton.new()
	fps.text = Game.t("Mostrar FPS", "Show FPS")
	fps.button_pressed = bool(Game.settings.get("show_fps", false))
	fps.toggled.connect(_on_toggle.bind("show_fps"))
	v.add_child(fps)

	v.add_child(Kit.label(Game.t("Controles (PC): WASD mover • botão direito do mouse/setas girar câmera • Shift (ou Tab) trava a mira • roda zoom • corrida automática (usa stamina) • Espaço chute (segure; X/C mira lado, F/Z altura = chute analógico) • bola alta: segure Chute/Passe para cabecear • E passe • F passe alto • Q drible • C desarme • 1-3 skills • G despertar (barra de Fluxo cheia) • 4-6 skills de Despertar • T enche o Fluxo (treino) • Esc pausa", "Controls (PC): WASD move • right mouse/arrows rotate camera • Shift (or Tab) locks aim • wheel zoom • auto-run (uses stamina) • Space shoot (hold; X/C aim sideways, F/Z height = analog shot) • high ball: hold Shoot/Pass to head it • E pass • F lob • Q dribble • C tackle • 1-3 skills • G awaken (Flow bar full) • 4-6 Awakening skills • T fill Flow (training) • Esc pause"), 16, Color(0.8, 0.9, 1.0)))
	v.add_child(Kit.button(Game.t("Apagar progresso", "Reset progress"), _on_reset, Vector2(260, 44), 18))
	var cred: Label = Kit.label("Strike Soccer v%s — fan game não oficial de Blue Lock (obra de Muneyuki Kaneshiro e Kota Nomura). Sem fins lucrativos. Fonte Inter (OFL). Veja CREDITS.md." % Config.VERSION, 14, Color(0.7, 0.8, 1.0))
	cred.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cred.custom_minimum_size = Vector2(500, 0)
	v.add_child(cred)
	return c


func _on_settings_back() -> void:
	Game.save_game()
	_go("main")


func _set_lang(l: String) -> void:
	Game.settings["lang"] = l
	Game.save_game()
	_go("settings")


func _on_setting(value: float, key: String) -> void:
	Game.settings[key] = value
	Game.save_game()


func _on_volume(value: float, key: String) -> void:
	Game.settings[key] = value
	Sfx.apply_volumes()


func _set_quality(level: int) -> void:
	Game.settings["quality"] = level
	Game.settings.erase("perf_level")   # escolha manual zera o piso aprendido pelo governador
	if level >= 0:
		Config.quality_level = level
	else:
		Config.quality_level = Config.auto_level()
	Game.save_game()


func _on_toggle(on: bool, key: String) -> void:
	Game.settings[key] = on
	Game.save_game()


func _on_reset() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Game.SAVE_PATH))
	Game.coins = 300
	Game.xp = 0
	Game.unlocked = {}
	Game.quest_progress = {}
	Game.quest_done = {}
	Game.friends = []
	Game.google_user = {}
	for cid: String in Game.STARTERS:
		Game.unlocked[cid] = true
	Game.selected_char = "isagi"
	Game.save_game()
	_go("main")
