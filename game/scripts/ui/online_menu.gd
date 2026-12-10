extends Control
## Menu Multiplayer (simples): JOGAR (criar sala pública/privada, entrar por código, lista de salas),
## AMIGOS (buscar e adicionar), RANKING e CONTA (usuário + senha, e-mail com código). Lobby da sala no fim.

signal back
signal pick_character
signal open_profile

const Kit = preload("res://scripts/ui/ui_kit.gd")

var _body: VBoxContainer
var _msg: Label
var _tab: String = ""
var _name_edit: LineEdit
var _code_edit: LineEdit
var _room_name: LineEdit
var _public: bool = true
var _size: int = 2
var _rooms_box: VBoxContainer
var _acc_user: LineEdit
var _acc_pass: LineEdit
var _url_edit: LineEdit
var _code_label: Label
var _email_edit: LineEdit
var _vcode_edit: LineEdit
var _reset_user: LineEdit
var _reset_email: LineEdit
var _reset_code: LineEdit
var _reset_pass: LineEdit
var _show_reset: bool = false
var _rank_box: VBoxContainer
var _search_edit: LineEdit
var _search_box: VBoxContainer


func _ready() -> void:
	Kit.full(self)
	Kit.background(self)
	Net.lobby_changed.connect(_refresh)
	Net.status.connect(_say)
	Net.join_failed.connect(_on_join_failed)
	Net.rooms_updated.connect(_fill_rooms)
	Account.finished.connect(_on_account_finished)
	Account.flags_changed.connect(_refresh)
	_tab = "play" if Account.logged_in() else "account"
	Net.fetch_public_rooms()
	Account.refresh_flags()
	var margin: MarginContainer = MarginContainer.new()
	Kit.safe_full(margin)
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 22)
	add_child(margin)
	var root: VBoxContainer = VBoxContainer.new()
	root.add_theme_constant_override("separation", 12)
	margin.add_child(root)
	var top: HBoxContainer = HBoxContainer.new()
	top.add_theme_constant_override("separation", 12)
	root.add_child(top)
	top.add_child(Kit.button("◀ " + Game.t("Voltar", "Back"), _on_back, Vector2(150, 48), 20))
	top.add_child(Kit.label("MULTIPLAYER", 34, Kit.GOLD))
	_msg = Kit.label("", 18, Color(1.0, 0.9, 0.6))
	_msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_msg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_child(_msg)
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)
	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 12)
	scroll.add_child(_body)
	_refresh()


func _say(t: String) -> void:
	if _msg != null and is_instance_valid(_msg):
		_msg.text = t


func _on_back() -> void:
	if Net.role != "":
		Net.leave()
	back.emit()


func _panel(title: String) -> VBoxContainer:
	var p: PanelContainer = PanelContainer.new()
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_child(p)
	var v: VBoxContainer = VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	p.add_child(v)
	if title != "":
		v.add_child(Kit.label(title, 24, Kit.GOLD))
	return v


func _note(v: Control, text: String) -> void:
	var l: Label = Kit.label(text, 15, Color(0.7, 0.8, 0.95))
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(l)


func _edit(placeholder: String, width: float, secret: bool = false, max_len: int = 0) -> LineEdit:
	var e: LineEdit = LineEdit.new()
	e.placeholder_text = placeholder
	e.secret = secret
	e.custom_minimum_size = Vector2(width, 42)
	if max_len > 0:
		e.max_length = max_len
	return e


func _refresh() -> void:
	if _body == null or not is_instance_valid(_body):
		return
	for c: Node in _body.get_children():
		c.queue_free()
	if Net.role != "":
		_build_lobby()
		return
	var tabs: HBoxContainer = HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 8)
	_body.add_child(tabs)
	for t: Array in [["play", Game.t("JOGAR", "PLAY")], ["friends", Game.t("AMIGOS", "FRIENDS")], ["rank", Game.t("RANKING", "RANKING")], ["account", Game.t("CONTA", "ACCOUNT")]]:
		var b: Button = Kit.button(String(t[1]), _set_tab.bind(String(t[0])), Vector2(170, 46), 20)
		b.disabled = String(t[0]) == _tab
		tabs.add_child(b)
	match _tab:
		"friends":
			_build_friends()
		"rank":
			_build_rank()
		"account":
			_build_account()
		_:
			_build_play()


func _set_tab(tid: String) -> void:
	_tab = tid
	_refresh()


func _need_login() -> bool:
	if Account.logged_in():
		return false
	_say(Game.t("Entre na sua conta para jogar online (aba CONTA).", "Sign in to play online (ACCOUNT tab)."))
	_set_tab("account")
	return true


# ------------------------------------------------------------------ jogar
func _build_play() -> void:
	if not Account.has_server():
		var w: VBoxContainer = _panel(Game.t("Servidor não configurado", "Server not configured"))
		_note(w, Game.t("Este build ainda não tem o endereço do servidor online. Cole o endereço na aba CONTA.", "This build has no online server address yet. Paste it in the ACCOUNT tab."))
	var cv: VBoxContainer = _panel(Game.t("Criar sala", "Create room"))
	var ne: HBoxContainer = HBoxContainer.new()
	ne.add_theme_constant_override("separation", 8)
	cv.add_child(ne)
	ne.add_child(Kit.label(Game.t("Nome: ", "Name: "), 18))
	_room_name = _edit("", 300, false, 24)
	_room_name.text = Game.t("Sala de ", "Room of ") + (Account.account_name() if Account.logged_in() else Game.player_name)
	ne.add_child(_room_name)
	var opt: HFlowContainer = HFlowContainer.new()
	opt.add_theme_constant_override("h_separation", 8)
	cv.add_child(opt)
	var g1: ButtonGroup = ButtonGroup.new()
	for o: Array in [[true, Game.t("🌐 Pública", "🌐 Public")], [false, Game.t("🔒 Privada", "🔒 Private")]]:
		var b: Button = Kit.button(String(o[1]), _set_public.bind(bool(o[0])), Vector2(170, 46), 19)
		b.toggle_mode = true
		b.button_group = g1
		b.button_pressed = bool(o[0]) == _public
		opt.add_child(b)
	var g2: ButtonGroup = ButtonGroup.new()
	for n: int in [2, 4]:
		var b2: Button = Kit.button("%dv%d" % [n, n], _pick_size.bind(n), Vector2(100, 46), 19)
		b2.toggle_mode = true
		b2.button_group = g2
		b2.button_pressed = n == _size
		opt.add_child(b2)
	cv.add_child(Kit.button(Game.t("CRIAR SALA", "CREATE ROOM"), _create_room, Vector2(260, 54), 22))
	_note(cv, Game.t("O código da sala é gerado sozinho. Pública aparece na lista; privada só entra com o código.", "The room code is generated automatically. Public rooms are listed; private ones need the code."))

	var jv: VBoxContainer = _panel(Game.t("Entrar com código", "Join with code"))
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	jv.add_child(row)
	_code_edit = _edit("ABC123", 220, false, 7)
	_code_edit.text_changed.connect(func(t: String) -> void:
		var up: String = t.to_upper()
		if up != t:
			var cp: int = _code_edit.caret_column
			_code_edit.text = up
			_code_edit.caret_column = cp)
	_code_edit.text_submitted.connect(func(t: String) -> void: _join_code(t))
	row.add_child(_code_edit)
	row.add_child(Kit.button(Game.t("Entrar", "Join"), func() -> void: _join_code(_code_edit.text), Vector2(150, 46), 21))

	var rv: VBoxContainer = _panel(Game.t("Salas públicas", "Public rooms"))
	rv.add_child(Kit.button(Game.t("Atualizar", "Refresh"), func() -> void: Net.fetch_public_rooms(), Vector2(160, 40), 18))
	_rooms_box = VBoxContainer.new()
	_rooms_box.add_theme_constant_override("separation", 6)
	rv.add_child(_rooms_box)
	_fill_rooms()


func _set_public(v: bool) -> void:
	_public = v


func _pick_size(n: int) -> void:
	_size = n


func _create_room() -> void:
	if _need_login():
		return
	var nm: String = _room_name.text.strip_edges()
	if nm == "":
		nm = Game.t("Sala de ", "Room of ") + Account.account_name()
	var err: int = Net.host_room(nm, _public, _size)
	if err != OK:
		_say(Game.t("Não foi possível criar a sala. Confira o servidor (aba CONTA).", "Could not create the room. Check the server (ACCOUNT tab)."))


func _join_code(t: String) -> void:
	if _need_login():
		return
	var c: String = t.strip_edges().to_upper().replace("-", "")
	if c.length() != 6:
		_say(Game.t("O código tem 6 letras/números.", "The code has 6 letters/digits."))
		return
	if not Net.join_relay(c):
		_say(Game.t("Não foi possível entrar. Confira o servidor (aba CONTA).", "Could not join. Check the server (ACCOUNT tab)."))


func _friend_users() -> Array:
	var out: Array = []
	for f: Variant in Game.friends:
		var u: String = String((f as Dictionary).get("user", ""))
		if u != "":
			out.append(u)
	return out


func _fill_rooms() -> void:
	if _rooms_box == null or not is_instance_valid(_rooms_box):
		return
	for c: Node in _rooms_box.get_children():
		c.queue_free()
	var mine: Array = _friend_users()
	var any: bool = false
	for k: Variant in Net.found_rooms:
		var d: Dictionary = Net.found_rooms[k]
		if not bool(d.get("relay", false)):
			continue
		any = true
		var star: bool = mine.has(String(d.get("u", "")))
		var sz: int = int(d.get("s", 2))
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		var l: Label = Kit.label("%s%s — %s  (%d/%d)  %dv%d" % ["★ " if star else "", String(d.get("n", "?")), String(d.get("h", "?")), int(d.get("c", 1)), sz * 2, sz, sz], 18)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(l)
		var rcode: String = String(d.get("code", ""))
		var jb: Button = Kit.button(Game.t("Entrar", "Join"), func() -> void:
			if not _need_login():
				Net.join_relay(rcode), Vector2(120, 40), 18)
		jb.disabled = bool(d.get("locked", false))
		row.add_child(jb)
		_rooms_box.add_child(row)
	if not any:
		_rooms_box.add_child(Kit.label(Game.t("Nenhuma sala pública agora. Crie a sua!", "No public rooms right now. Create yours!"), 16, Color(0.7, 0.8, 1.0)))


# ----------------------------------------------------------------- amigos
func _build_friends() -> void:
	if _need_login():
		return
	var v: VBoxContainer = _panel(Game.t("Procurar jogador", "Find a player"))
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	v.add_child(row)
	_search_edit = _edit(Game.t("usuário ou apelido (2+ letras)", "username or nickname (2+ letters)"), 300, false, 16)
	_search_edit.text_submitted.connect(func(_t: String) -> void: _do_search())
	row.add_child(_search_edit)
	row.add_child(Kit.button(Game.t("Buscar", "Search"), _do_search, Vector2(140, 46), 20))
	_search_box = VBoxContainer.new()
	_search_box.add_theme_constant_override("separation", 6)
	v.add_child(_search_box)

	var fv: VBoxContainer = _panel(Game.t("Meus amigos", "My friends"))
	var open_rooms: Dictionary = {}
	for k: Variant in Net.found_rooms:
		var d: Dictionary = Net.found_rooms[k]
		if bool(d.get("relay", false)) and String(d.get("u", "")) != "":
			open_rooms[String(d["u"])] = d
	if Game.friends.is_empty():
		_note(fv, Game.t("Nenhum amigo ainda. Busque pelo nome de usuário e toque em Adicionar. Quando um amigo cria sala pública, aparece aqui para você entrar.", "No friends yet. Search by username and tap Add. When a friend opens a public room it shows up here."))
	for i: int in range(Game.friends.size()):
		var fd: Dictionary = Game.friends[i]
		var u: String = String(fd.get("user", ""))
		if u == "":
			continue   # amigos antigos (por código de IP) não valem mais
		var fr: HBoxContainer = HBoxContainer.new()
		fr.add_theme_constant_override("separation", 10)
		fv.add_child(fr)
		var room: Dictionary = open_rooms.get(u, {})
		var txt: String = "%s  (@%s)" % [String(fd.get("name", u)), u]
		if not room.is_empty():
			txt += "   🟢 " + Game.t("em sala: ", "in room: ") + String(room.get("n", ""))
		var l: Label = Kit.label(txt, 18)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		fr.add_child(l)
		if not room.is_empty():
			var rc: String = String(room.get("code", ""))
			fr.add_child(Kit.button(Game.t("Entrar", "Join"), func() -> void: Net.join_relay(rc), Vector2(120, 40), 18))
		fr.add_child(Kit.button(Game.t("Remover", "Remove"), _remove_friend.bind(i), Vector2(130, 40), 16))
	fv.add_child(Kit.button(Game.t("Atualizar salas", "Refresh rooms"), func() -> void: Net.fetch_public_rooms(), Vector2(200, 40), 16))


func _do_search() -> void:
	if _search_edit == null:
		return
	var q: String = _search_edit.text.strip_edges()
	if q.length() < 2:
		_say(Game.t("Digite pelo menos 2 letras.", "Type at least 2 letters."))
		return
	Account.api("/search?q=" + q.uri_encode(), null, false, _on_search)


func _on_search(ok: bool, code: int, data: Variant) -> void:
	if _search_box == null or not is_instance_valid(_search_box):
		return
	for c: Node in _search_box.get_children():
		c.queue_free()
	if not ok or code != 200 or not (data is Array):
		_say(Account.error_text(ok, code, data))
		return
	var mine: Array = _friend_users()
	var me: String = String(Game.account.get("user", ""))
	var n: int = 0
	for r: Variant in data:
		var d: Dictionary = r
		var u: String = String(d.get("user", ""))
		if u == me:
			continue
		n += 1
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		var l: Label = Kit.label("%s  (@%s)  Nv %d" % [String(d.get("name", u)), u, int(d.get("level", 1))], 18)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(l)
		var nm: String = String(d.get("name", u))
		var b: Button = Kit.button(Game.t("✓ Amigo", "✓ Friend") if mine.has(u) else Game.t("Adicionar", "Add"), func() -> void: _add_friend(u, nm), Vector2(150, 40), 18)
		b.disabled = mine.has(u)
		row.add_child(b)
		_search_box.add_child(row)
	if n == 0:
		_search_box.add_child(Kit.label(Game.t("Ninguém encontrado.", "Nobody found."), 16, Color(0.7, 0.8, 1.0)))


func _add_friend(u: String, nm: String) -> void:
	for f: Variant in Game.friends:
		if String((f as Dictionary).get("user", "")) == u:
			return
	Game.friends.append({"user": u, "name": nm})
	Game.save_game()
	_say(Game.t("%s adicionado aos amigos!", "%s added to friends!") % nm)
	_refresh()


func _remove_friend(i: int) -> void:
	if i >= 0 and i < Game.friends.size():
		Game.friends.remove_at(i)
		Game.save_game()
	_refresh()


# ----------------------------------------------------------------- ranking
func _build_rank() -> void:
	var v: VBoxContainer = _panel(Game.t("Ranking online", "Online ranking"))
	_note(v, Game.t("Vitória = 3 pontos, empate = 1. Só contam partidas online entre contas logadas, nos dois times.", "Win = 3 points, draw = 1. Only online matches between signed-in accounts on both teams count."))
	_rank_box = VBoxContainer.new()
	_rank_box.add_theme_constant_override("separation", 4)
	v.add_child(_rank_box)
	_rank_box.add_child(Kit.label(Game.t("Carregando...", "Loading..."), 16, Color(0.7, 0.8, 1.0)))
	Account.api("/lb", null, false, _on_rank)


func _on_rank(ok: bool, code: int, data: Variant) -> void:
	if _rank_box == null or not is_instance_valid(_rank_box):
		return
	for c: Node in _rank_box.get_children():
		c.queue_free()
	if not ok or code != 200 or not (data is Array):
		_rank_box.add_child(Kit.label(Account.error_text(ok, code, data), 16, Color(1.0, 0.7, 0.6)))
		return
	if (data as Array).is_empty():
		_rank_box.add_child(Kit.label(Game.t("Ninguém no ranking ainda. Seja o primeiro!", "Nobody ranked yet. Be the first!"), 17))
		return
	var grid: GridContainer = GridContainer.new()
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 24)
	grid.add_theme_constant_override("v_separation", 6)
	_rank_box.add_child(grid)
	for h: String in ["#", Game.t("JOGADOR", "PLAYER"), Game.t("V", "W"), Game.t("PART", "GP"), "PTS"]:
		grid.add_child(Kit.label(h, 15, Kit.GOLD))
	var me: String = String(Game.account.get("user", ""))
	var pos: int = 0
	for r: Variant in data:
		var d: Dictionary = r
		pos += 1
		var nm: String = String(d.get("name", d.get("user", "?")))
		var col: Color = Color(0.5, 1.0, 0.7) if String(d.get("user", "")) == me else (Color(1.0, 0.85, 0.3) if pos <= 3 else Color.WHITE)
		var cells: Array = [str(pos), ("👑 " if bool(d.get("admin", false)) else "") + nm.substr(0, 16), str(int(d.get("wins", 0))), str(int(d.get("matches", 0))), str(int(d.get("points", 0)))]
		for ci: int in range(cells.size()):
			var cl: Label = Kit.label(String(cells[ci]), 19, col)
			if ci == 1:
				cl.custom_minimum_size = Vector2(240, 0)
			grid.add_child(cl)


# ----------------------------------------------------------------- conta
func _build_account() -> void:
	if Account.logged_in():
		_build_account_in()
	else:
		_build_account_out()
	if not Account.has_server() or Game.settings.has("server_url"):
		var sv: VBoxContainer = _panel(Game.t("Servidor", "Server"))
		var sr: HBoxContainer = HBoxContainer.new()
		sv.add_child(sr)
		_url_edit = _edit("https://seu-servidor.exemplo", 380)
		_url_edit.text = String(Game.settings.get("server_url", ""))
		_url_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_url_edit.text_submitted.connect(_on_url_changed)
		_url_edit.focus_exited.connect(func() -> void: _on_url_changed(_url_edit.text))
		sr.add_child(_url_edit)


func _build_account_out() -> void:
	var v: VBoxContainer = _panel(Game.t("Entrar ou criar conta", "Sign in or sign up"))
	_note(v, Game.t("Usuário e senha ficam salvos na sua conta; o progresso vai para a nuvem e você joga online.", "Username and password are saved to your account; progress goes to the cloud and you can play online."))
	var form: HFlowContainer = HFlowContainer.new()
	form.add_theme_constant_override("h_separation", 10)
	v.add_child(form)
	_acc_user = _edit(Game.t("usuário (a-z, 0-9, _)", "username (a-z, 0-9, _)"), 230, false, 16)
	form.add_child(_acc_user)
	_acc_pass = _edit(Game.t("senha (6+)", "password (6+)"), 200, true, 64)
	_acc_pass.text_submitted.connect(func(_t: String) -> void: _do_login())
	form.add_child(_acc_pass)
	form.add_child(Kit.button(Game.t("Entrar", "Log in"), _do_login, Vector2(130, 44), 18))
	form.add_child(Kit.button(Game.t("Criar conta", "Sign up"), _do_register, Vector2(170, 44), 18))
	_note(v, Game.t("Ao entrar numa conta que já existe, o progresso da nuvem substitui o deste aparelho. Conta nova envia o progresso atual.", "Logging into an existing account replaces this device's progress with the cloud one. A new account uploads your current progress."))
	v.add_child(Kit.button(Game.t("Esqueci a senha", "Forgot password"), func() -> void:
		_show_reset = not _show_reset
		_refresh(), Vector2(220, 42), 17))
	if _show_reset:
		_note(v, Game.t("Precisa ter verificado um e-mail na conta. Enviamos um código para ele.", "You need a verified e-mail on the account. We send a code to it."))
		var r1: HFlowContainer = HFlowContainer.new()
		r1.add_theme_constant_override("h_separation", 10)
		v.add_child(r1)
		_reset_user = _edit(Game.t("usuário", "username"), 200, false, 16)
		r1.add_child(_reset_user)
		_reset_email = _edit("e-mail", 280, false, 100)
		r1.add_child(_reset_email)
		r1.add_child(Kit.button(Game.t("Enviar código", "Send code"), _do_reset_request, Vector2(190, 44), 18))
		var r2: HFlowContainer = HFlowContainer.new()
		r2.add_theme_constant_override("h_separation", 10)
		v.add_child(r2)
		_reset_code = _edit(Game.t("código (6 dígitos)", "code (6 digits)"), 200, false, 6)
		r2.add_child(_reset_code)
		_reset_pass = _edit(Game.t("nova senha", "new password"), 200, true, 64)
		r2.add_child(_reset_pass)
		r2.add_child(Kit.button(Game.t("Trocar senha", "Change password"), _do_reset_confirm, Vector2(190, 44), 18))


func _build_account_in() -> void:
	var v: VBoxContainer = _panel(Game.t("Minha conta", "My account"))
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	v.add_child(row)
	var l: Label = Kit.label("%s%s  (@%s)  ☁" % ["👑 " if Account.is_admin() else "", Account.account_name(), String(Game.account.get("user", ""))], 22)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(l)
	row.add_child(Kit.button(Game.t("Sair da conta", "Sign out"), Account.logout, Vector2(200, 46), 18))
	var ne: HBoxContainer = HBoxContainer.new()
	ne.add_theme_constant_override("separation", 8)
	v.add_child(ne)
	ne.add_child(Kit.label(Game.t("Apelido: ", "Nickname: "), 18))
	_name_edit = _edit("", 220, false, 16)
	_name_edit.text = Game.player_name
	_name_edit.text_changed.connect(_on_name_changed)
	ne.add_child(_name_edit)
	v.add_child(Kit.button(Game.t("Meu perfil / Personalizar", "My profile / Customize"), func() -> void: open_profile.emit(), Vector2(300, 46), 18))

	var ev: VBoxContainer = _panel(Game.t("E-mail da conta", "Account e-mail"))
	if Account.is_verified():
		ev.add_child(Kit.label(Game.t("✓ E-mail verificado. Você pode recuperar a senha por ele.", "✓ E-mail verified. You can recover your password with it."), 18, Color(0.5, 1.0, 0.6)))
	else:
		_note(ev, Game.t("Verifique um e-mail para poder recuperar a conta se esquecer a senha. Enviamos um código de 6 dígitos.", "Verify an e-mail so you can recover the account if you forget the password. We send a 6-digit code."))
		var r1: HFlowContainer = HFlowContainer.new()
		r1.add_theme_constant_override("h_separation", 10)
		ev.add_child(r1)
		_email_edit = _edit("e-mail", 300, false, 100)
		r1.add_child(_email_edit)
		r1.add_child(Kit.button(Game.t("Enviar código", "Send code"), _do_email_send, Vector2(190, 44), 18))
		var r2: HFlowContainer = HFlowContainer.new()
		r2.add_theme_constant_override("h_separation", 10)
		ev.add_child(r2)
		_vcode_edit = _edit(Game.t("código (6 dígitos)", "code (6 digits)"), 200, false, 6)
		r2.add_child(_vcode_edit)
		r2.add_child(Kit.button(Game.t("Confirmar", "Confirm"), _do_email_verify, Vector2(160, 44), 18))

	if Account.is_admin():
		var av: VBoxContainer = _panel(Game.t("👑 Poderes de Admin", "👑 Admin powers"))
		_note(av, Game.t("Todos os personagens, evoluções e a Classe Admin liberados neste aparelho.", "All characters, evolutions and the Admin class unlocked on this device."))
		var ar: HFlowContainer = HFlowContainer.new()
		ar.add_theme_constant_override("h_separation", 10)
		av.add_child(ar)
		ar.add_child(Kit.button("+10.000 " + Game.t("moedas", "coins"), func() -> void:
			Game.add_coins(10000)
			Game.save_game()
			_say(Game.t("+10.000 moedas!", "+10,000 coins!")), Vector2(230, 44), 18))
		ar.add_child(Kit.button("+1.000 XP", func() -> void:
			Game.xp += 1000
			Game.save_game()
			_say("+1.000 XP!"), Vector2(170, 44), 18))
		var cb: CheckButton = CheckButton.new()
		cb.text = Game.t("Habilidades quase sem recarga (só offline)", "Near-instant skill cooldowns (offline only)")
		cb.button_pressed = bool(Game.settings.get("admin_fast_cd", false))
		cb.toggled.connect(func(on: bool) -> void:
			Game.settings["admin_fast_cd"] = on
			Game.save_game())
		av.add_child(cb)


func _on_url_changed(t: String) -> void:
	Game.settings["server_url"] = t.strip_edges()
	Game.save_game()
	Net.found_rooms.clear()


func _do_login() -> void:
	Account.login(_acc_user.text, _acc_pass.text)


func _do_register() -> void:
	Account.register(_acc_user.text, _acc_pass.text, _acc_user.text)


func _on_account_finished(ok: bool, text: String) -> void:
	if text != "":
		_say(text)
	if Net.role != "":
		return
	_refresh()
	if ok:
		Net.fetch_public_rooms()


func _do_email_send() -> void:
	Account.api("/email/send", {"email": _email_edit.text.strip_edges()}, true, func(ok: bool, code: int, d: Variant) -> void:
		_say(Game.t("Código enviado! Veja sua caixa de entrada (e o spam).", "Code sent! Check your inbox (and spam).") if ok and code == 200 else Account.error_text(ok, code, d)))


func _do_email_verify() -> void:
	Account.api("/email/verify", {"code": _vcode_edit.text.strip_edges()}, true, func(ok: bool, code: int, d: Variant) -> void:
		if ok and code == 200 and d is Dictionary:
			Game.account["verified"] = bool((d as Dictionary).get("verified", false))
			Game.account["admin"] = bool((d as Dictionary).get("admin", false))
			Game.save_game()
			Account.queue_sync()
			_say(Game.t("E-mail verificado!", "E-mail verified!"))
			_refresh()
		else:
			_say(Account.error_text(ok, code, d)))


func _do_reset_request() -> void:
	Account.api("/reset/request", {"user": _reset_user.text.strip_edges(), "email": _reset_email.text.strip_edges()}, false, func(ok: bool, code: int, d: Variant) -> void:
		_say(Game.t("Se o usuário e o e-mail conferem, o código foi enviado.", "If the username and e-mail match, the code was sent.") if ok and code == 200 else Account.error_text(ok, code, d)))


func _do_reset_confirm() -> void:
	Account.api("/reset/confirm", {"user": _reset_user.text.strip_edges(), "code": _reset_code.text.strip_edges(), "pass": _reset_pass.text}, false, func(ok: bool, code: int, d: Variant) -> void:
		if ok and code == 200:
			_say(Game.t("Senha trocada! Entre com a nova senha.", "Password changed! Sign in with the new one."))
			_show_reset = false
			_refresh()
		else:
			_say(Account.error_text(ok, code, d)))


func _on_name_changed(t: String) -> void:
	Game.player_name = t
	Game.save_game()


func _on_join_failed(t: String) -> void:
	_say(t)
	_refresh()


# ------------------------------------------------------------------ lobby
func _build_lobby() -> void:
	var v: VBoxContainer = _panel(Game.t("Sala: ", "Room: ") + String(Net.room.get("name", "")))
	var code: String = String(Net.room.get("code", ""))
	if Net.role == "host":
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		v.add_child(row)
		var shown: String = code if code != "" else Game.t("gerando...", "generating...")
		_code_label = Kit.label(Game.t("Código: ", "Code: ") + shown + ("   (pública)" if bool(Net.room.get("public", false)) else "   (privada)"), 24, Color(0.6, 1.0, 0.8))
		row.add_child(_code_label)
		var cb: Button = Kit.button(Game.t("Copiar", "Copy"), func() -> void:
			DisplayServer.clipboard_set(code)
			_say(Game.t("Código copiado!", "Code copied!")), Vector2(120, 40), 18)
		cb.disabled = code == ""
		row.add_child(cb)
	elif Net.role == "client":
		v.add_child(Kit.label(Game.t("Seu ping: ", "Your ping: ") + Net.ping_text(Net.ping_ms), 18, Net.ping_color(Net.ping_ms)))
	for team: int in range(2):
		v.add_child(Kit.label(Game.t("TIME AZUL", "BLUE TEAM") if team == 0 else Game.t("TIME VERMELHO", "RED TEAM"), 20, Color(0.5, 0.75, 1.0) if team == 0 else Color(1.0, 0.5, 0.5)))
		for k: Variant in Net.members:
			var md: Dictionary = Net.members[k]
			if int(md["team"]) == team:
				var cn: String = String(Game.character(String(md["char"])).get("name", md["char"]))
				var pg: int = int(md.get("ping", -1))
				var ptxt: String = "" if int(k) == 1 else "   [%s]" % Net.ping_text(pg)
				var ml: Label = Kit.label("  %s%s — %s%s" % [String(md["name"]), " (host)" if int(k) == 1 else "", cn, ptxt], 18)
				if int(k) != 1:
					ml.add_theme_color_override("font_color", Net.ping_color(pg))
				v.add_child(ml)
	var actions: HBoxContainer = HBoxContainer.new()
	actions.add_theme_constant_override("separation", 10)
	v.add_child(actions)
	actions.add_child(Kit.button(Game.t("Trocar personagem", "Change character"), func() -> void: pick_character.emit(), Vector2(240, 48), 18))
	actions.add_child(Kit.button(Game.t("Trocar de time", "Switch team"), _switch_team, Vector2(200, 48), 18))
	if Net.role == "host":
		actions.add_child(Kit.button(Game.t("INICIAR PARTIDA", "START MATCH"), func() -> void: Net.start_game(), Vector2(260, 52), 22))
	else:
		actions.add_child(Kit.label(Game.t("Aguardando o host iniciar...", "Waiting for the host to start..."), 18, Color(0.8, 0.9, 1.0)))
	actions.add_child(Kit.button(Game.t("Sair da sala", "Leave room"), _leave_room, Vector2(180, 48), 18))


func _switch_team() -> void:
	var mine: int = int((Net.members.get(multiplayer.get_unique_id(), {"team": 0}) as Dictionary)["team"])
	Net.set_my_team(1 - mine)


func _leave_room() -> void:
	Net.leave()
	_refresh()
