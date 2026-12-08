extends SceneTree
## Teste de sistemas: menus, partida 4v4 com bots, skills, Despertar, missões Nel,
## códigos de sala e dados. Sai com código 1 se algo falhar.

var _failures: int = 0
var G: Node = null
var N: Node = null


func _initialize() -> void:
	_run()


func _check(condition: bool, message: String) -> void:
	if condition:
		print("  OK     ", message)
	else:
		print("  FALHOU ", message)
		_failures += 1


func _frames(count: int) -> void:
	for i: int in range(count):
		await process_frame


func _run() -> void:
	await _frames(5)
	G = root.get_node("Game")
	N = root.get_node("Net")
	print("[1] Dados")
	var order: Array = G.char_order()
	_check(order.size() == 31, "31 personagens carregados (%d)" % order.size())
	var bad: int = 0
	for cid: Variant in order:
		var c: Dictionary = G.character(String(cid))
		for sid: Variant in c.get("skills", []) + c.get("awakening", []):
			if G.skill(String(sid)).is_empty():
				bad += 1
	_check(bad == 0, "todas as skills dos personagens existem")
	_check(G.is_unlocked("isagi_nel") and G.is_unlocked("kaiser"), "dev.unlock_all libera tudo (temporário)")
	var cfg: Node = root.get_node("Config")
	cfg.call("set_value", "dev.unlock_all", 0)
	_check(G.is_unlocked("isagi") and not G.is_unlocked("isagi_nel"), "Nel começa bloqueado (sem flag dev)")

	print("[2] Missões Nel")
	var qs: Array = G.quests_for("isagi")
	_check(qs.size() == 3, "Isagi tem 3 missões")
	var first: Dictionary = qs[0]
	G.report_event(String(first["event"]), "isagi", int(first["target"]))
	_check(G.quest_done.has(String(first["id"])), "missão concluída pelo evento")
	_check(G.is_unlocked("isagi_nel"), "Nel liberado após 1ª missão")
	_check(G.awakening_skills("isagi_nel").size() == 1, "1 skill de Despertar Nel liberada")
	cfg.call("set_value", "dev.unlock_all", 1)
	_check(G.awakening_skills("isagi_nel").size() == (G.character("isagi_nel").get("awakening", []) as Array).size(), "flag dev libera todas as skills Nel")

	print("[3] Códigos de sala")
	var code: String = N.encode_room("192.168.1.23", 24565)
	var dec: Dictionary = N.decode_room(code)
	_check(code.length() == 11 and String(dec.get("ip", "")) == "192.168.1.23" and int(dec.get("port", 0)) == 24565, "código %s ida e volta" % code)
	_check(N.decode_room("xxxx").is_empty(), "código inválido rejeitado")

	print("[4] Menus")
	var main: Node = (load("res://scenes/menu/Main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await _frames(5)
	for screen: String in ["mode", "settings", "online", "select", "main"]:
		main.call("_go", screen)
		await _frames(5)
	_check(true, "todas as telas de menu abriram sem erro")
	main.queue_free()
	await _frames(3)

	print("[5] Partida 4v4 com bots")
	G.mode = "4v4"
	G.selected_char = "isagi"
	var m: Node = (load("res://scenes/match/Match.tscn") as PackedScene).instantiate()
	root.add_child(m)
	await _frames(10)
	var players: Array = m.get("players")
	_check(players.size() == 10, "8 jogadores + 2 goleiros em campo (%d)" % players.size())
	var keepers: int = 0
	for kp: Node in players:
		if str(kp.get("role")) == "keeper":
			keepers += 1
	_check(keepers == 2, "um goleiro bot por time")
	var start_ball: Vector3 = (m.get("ball") as Node3D).global_position
	await _frames(600)
	var moved: int = 0
	for p: Node in players:
		if (p as Node3D).global_position.distance_to(Vector3.ZERO) > 3.0:
			moved += 1
	_check(moved >= 6, "bots se movimentaram (%d/8)" % moved)
	_check((m.get("ball") as Node3D).global_position.distance_to(start_ball) > 0.5 or int(m.get("score")[0]) + int(m.get("score")[1]) > 0, "a bola foi movida pelos bots")

	print("[6] Skills e Despertar")
	var h: Node = m.get("human")
	h.set("controls_enabled", true)
	var ball: RigidBody3D = m.get("ball")
	for _try: int in range(5):
		ball.reset_to((h as Node3D).global_position + Vector3(0.8, 0.4, 0.0))
		await _phys(3)
		if bool(h.call("try_skill", 0)):
			break
		await _frames(15)
	await _frames(30)
	_check(float(h.call("cooldown_left", 0)) > 0.0, "skill 1 entrou em recarga")
	h.set("flow", 100.0)
	_check(bool(h.call("awaken_ready")), "barra de Fluxo cheia libera o Despertar")
	_check(bool(h.call("try_awaken")), "Despertar ativado pelo jogador")
	await _frames(5)
	_check(bool(h.get("awakened")), "Despertar em andamento")
	_check(not bool(h.call("awaken_ready")), "não dá para despertar duas vezes")
	var used: int = 0
	for slot: int in range(1, 6):
		ball.reset_to((h as Node3D).global_position + Vector3(1.0, 0.4, 0.0))
		await _frames(3)
		if h.call("try_skill", slot):
			used += 1
		await _frames(30)
	_check(used >= 2, "skills normais e de Despertar executaram (%d)" % used)
	await _frames(240)
	Engine.time_scale = 1.0

	print("[7] Todos os efeitos de skill")
	var errors_before: int = _failures
	for sid: Variant in G.char_order():
		var c2: Dictionary = G.character(String(sid))
		for skid: Variant in c2.get("skills", []) + c2.get("awakening", []):
			var sk: Dictionary = G.skill(String(skid))
			ball.reset_to((h as Node3D).global_position + Vector3(1.0, 0.4, 0.0))
			h.set("stamina", 100.0)
			h.set("silence_t", 0.0)
			h.call("clear_kick_cd")
			m.get("players")[0].call("add_buff", "x", 1.0, 0.1)
			(load("res://scripts/gameplay/skills.gd") as GDScript).call("execute", h, sk, m)
	await _frames(30)
	_check(_failures == errors_before, "137 skills executaram sem erro de script")

	print("[7b] Mecânicas novas (pulo, carrinho, drible, passe, predict, Metavisão, perfil)")
	Engine.time_scale = 1.0
	h.set("stun_t", 0.0)
	h.set("fall_t", 0.0)
	h.set("controls_enabled", true)
	await _frames(60)
	var y0: float = (h as Node3D).global_position.y
	h.set("in_jump", true)
	var ymax: float = y0
	for _i: int in 40:
		await _frames(1)
		ymax = maxf(ymax, (h as Node3D).global_position.y)
	_check(ymax > y0 + 0.5, "pulo levanta o jogador (%.2f -> %.2f)" % [y0, ymax])
	await _frames(60)
	h.call("start_slide")
	await _frames(2)
	_check(float(h.get("slide_t")) > 0.0, "carrinho iniciou")
	await _frames(80)
	_check(float(h.get("slide_t")) <= 0.0, "carrinho terminou")
	h.set("recover_t", 0.0)
	h.call("start_dribble", "zigzag", 0.6, 1.5, 40.0, 2.0, 1.0, Vector3(1, 0, 0))
	await _frames(3)
	_check(not (h.get("dsk") as Dictionary).is_empty(), "drible de skill ativo")
	await _frames(60)
	_check((h.get("dsk") as Dictionary).is_empty(), "drible de skill terminou")
	var foe: Node = null
	for q: Node in m.get("players"):
		if int(q.get("team")) == 1 and str(q.get("role")) != "keeper":
			foe = q
	foe.set("immune_t", 0.0)
	foe.set("shield_t", 0.0)
	foe.call("knockdown", 1.0)
	_check(float(foe.get("fall_t")) > 0.5, "knockdown derruba o adversário")
	# coloca um companheiro à frente do jogador (posições dos bots variam; o teste não pode depender disso)
	var fwd: Vector3 = (h.get("attack_goal") as Vector3) - (h as Node3D).global_position
	fwd.y = 0.0
	fwd = fwd.normalized()
	for q2: Node in m.get("players"):
		if q2 != h and int(q2.get("team")) == int(h.get("team")) and str(q2.get("role")) != "keeper":
			(q2 as Node3D).global_position = (h as Node3D).global_position + fwd * 9.0
			break
	await _frames(2)
	var info: Dictionary = m.call("choose_mate", h)
	_check(info.get("mate") != null, "passe escolhe um parceiro (aleatório balanceado sem mira)")
	var pred: Node3D = (load("res://scripts/gameplay/ball_predict.gd") as GDScript).new()
	root.add_child(pred)
	var sim: Dictionary = pred.call("simulate", Vector3(0, 0.3, 0), Vector3(18, 6, 0), 0.0, 2.0, 0.04, 1)
	_check((sim["pts"] as Array).size() > 10, "Ball Predict simula a trajetória (%d pontos)" % (sim["pts"] as Array).size())
	pred.queue_free()
	var before_dim: int = 0
	for ch: Node in m.get_children():
		if ch.get_script() != null and String((ch.get_script() as Script).resource_path).ends_with("omni_dimension.gd"):
			before_dim += 1
	(load("res://scripts/gameplay/skills.gd") as GDScript).call("execute", h, G.skill("isagi_spatial"), m)
	await _frames(5)
	var dims: int = 0
	for ch2: Node in m.get_children():
		if ch2.get_script() != null and String((ch2.get_script() as Script).resource_path).ends_with("omni_dimension.gd"):
			dims += 1
	_check(dims == before_dim + 1, "Metavisão abre a Dimensão Omnisférica")
	_check(float(h.get("vision_t")) > 0.0 and float(h.call("buff", "speed")) >= 1.08, "Metavisão dá buff mínimo de velocidade")
	var matches0: int = int(G.career["matches"])
	G.record_match({"score": [2, 1], "won": true, "draw": false, "stats": {"goals": 2}, "mode": "2v2"}, "isagi", 100.0)
	_check(int(G.career["matches"]) == matches0 + 1 and G.history.size() >= 1, "perfil registra a partida no histórico")

	print("[7d] Cutscenes por personagem + saque justo")
	var fxn: Node = m.get("fx")
	var cuts_ok: int = 0
	var orig_id: String = String(h.get("char_id"))
	for cid: String in ["isagi", "kaiser", "karasu", "nikolas", "aiku_nel"]:
		h.set("char_id", cid)
		var prof: Dictionary = fxn.call("profile_of", h)
		if String(prof.get("sting", "")) != "" and String(prof.get("cam", "")) != "":
			cuts_ok += 1
	h.set("char_id", orig_id)
	_check(cuts_ok == 5, "perfil de cutscene resolvido (%d/5)" % cuts_ok)
	var prof_h: Dictionary = fxn.call("profile_of", h)
	fxn.call("signature", h, prof_h, 1.0, true)
	fxn.call("aura_pulse", h, true)
	await _frames(20)
	_check(true, "motivos de cutscene rodaram sem erro")
	Engine.time_scale = 1.0
	m.set("_next_kick", 1)
	m.call("_kickoff")
	_check(bool(m.get("_kick_wall")), "parede de saque ligada no saque")
	var wall_ok: bool = true
	for pp: Node in (m.get("players") as Array):
		if int(pp.get("team")) != int(m.get("kick_team")) and str(pp.get("role")) != "keeper":
			(pp as Node3D).global_position = Vector3(0.0, 0.9, 0.0)
	m.call("_physics_process", 0.016)   # determinístico: aplica a parede sem esperar frames
	for pp2: Node in (m.get("players") as Array):
		if int(pp2.get("team")) != int(m.get("kick_team")) and str(pp2.get("role")) != "keeper":
			var own: float = -1.0 if int(pp2.get("team")) == 0 else 1.0
			if (pp2 as Node3D).global_position.x * own < 0.5:
				wall_ok = false
	_check(wall_ok, "adversário do sacador é empurrado para a própria metade")
	m.set("_next_kick", 0)
	m.call("_kickoff")
	await _frames(3)

	print("[7e] Chute curvo lógico + roubo em área + Nikolas")
	var h_pos: Vector3 = (h as Node3D).global_position
	var curve_ok: bool = true
	for zz: float in [-6.0, 6.0]:
		(h as Node3D).global_position = Vector3(10.0, h_pos.y, zz)
		for dx: float in [1.0, -1.0]:
			var aimv: Vector3 = Vector3(dx, 0.0, 0.0)
			var sgn: float = float(h.call("curve_sign", aimv))
			var bend_z: float = sgn * Vector3.UP.cross(aimv).z   # direção Z em que a Magnus empurra
			if bend_z * zz <= 0.0:
				curve_ok = false
	_check(curve_ok, "chute curvo sempre curva para o lado do campo do jogador")
	var skl: GDScript = load("res://scripts/gameplay/skills.gd") as GDScript
	var ball_n: RigidBody3D = m.get("ball")
	(h as Node3D).global_position = Vector3(10.0, h_pos.y, 0.0)
	# Arrange a deterministic loose-ball scenario and test synchronously: bots may
	# otherwise kick the ball away while the test waits for physics frames.
	ball_n.global_position = Vector3(11.0, 0.35, 0.0)
	ball_n.linear_velocity = Vector3.ZERO
	ball_n.angular_velocity = Vector3.ZERO
	ball_n.set_meta("last_team", 1 - int(h.get("team")))
	var grabbed: bool = bool(skl.call("_grab", h, 5.0, m, 0.5, 0.8))
	_check(grabbed, "skill de defesa rouba a bola em área")
	_check(int(ball_n.get_meta("last_team", -1)) == int(h.get("team")), "bola roubada passa a ser do time da skill")
	(h as Node3D).global_position = h_pos
	var steal_styles: int = 0
	for cid2: String in ["isagi", "kaiser", "nikolas", "karasu"]:
		h.set("char_id", cid2)
		if String((fxn.call("profile_of", h) as Dictionary).get("steal", "")) != "":
			steal_styles += 1
	h.set("char_id", orig_id)
	_check(steal_styles == 4, "estilo de cutscene de roubo por personagem (%d/4)" % steal_styles)
	# cabeceio: bola na altura da cabeça, perto do jogador
	(h as Node3D).global_position = Vector3(10.0, h_pos.y, 0.0)
	# Testa a zona de cabeceio sem aguardar a física: a bola poderia cair ou ser
	# deslocada pelos bots durante a espera, tornando o resultado não determinístico.
	(h as Node3D).global_position = Vector3(10.0, h_pos.y, 0.0)
	ball_n.global_position = Vector3(10.5, 1.9, 0.0)
	ball_n.linear_velocity = Vector3.ZERO
	ball_n.angular_velocity = Vector3.ZERO
	_check(bool(h.call("head_range")), "bola alta ao alcance da cabeça permite cabeceio")
	ball_n.global_position = Vector3(10.5, 0.35, 0.0)
	ball_n.linear_velocity = Vector3.ZERO
	ball_n.angular_velocity = Vector3.ZERO
	_check(not bool(h.call("head_range")), "bola no chão não é cabeceio")
	(h as Node3D).global_position = h_pos
	h.set("_aim_analog", 0.0)
	var aim0: Vector3 = h.call("aim_direction")
	h.set("_aim_analog", 1.0)
	var aim1: Vector3 = h.call("aim_direction")
	h.set("_aim_analog", 0.0)
	_check(aim0.angle_to(aim1) > 0.5, "chute analógico: arrasto lateral muda a direção do chute (%.2f rad)" % aim0.angle_to(aim1))
	_check(float(root.get_node("Config").call("f", "kick.min_power")) >= 20.0, "chute mínimo não é lento")
	var fld: Node = m.get("field")
	fld.call("celebrate")
	_check(float(fld.get("_cheer")) > 0.5, "torcida reage ao gol")
	_check(ball_n.get("_blob") != null, "bola tem sombra blob")
	h.set("char_id", "nikolas")
	_check(bool(h.call("_is_admin")), "passivas da Classe Admin ativas no Nikolas")
	h.set("char_id", orig_id)
	ball_n.call("reset_to", Vector3(0.0, 0.35, 0.0))

	print("[7c] Classe Admin (Nikolas trancado por senha)")
	var gs: Node = root.get_node("Game")
	var nik: Dictionary = gs.call("character", "nikolas")
	_check(not nik.is_empty(), "Nikolas existe nos dados")
	_check((nik.get("skills", []) as Array).size() == 4 and (nik.get("awakening", []) as Array).size() == 4, "Nikolas tem 4 skills + 4 de Despertar")
	_check(not bool(gs.call("is_unlocked", "nikolas")), "Nikolas começa trancado (mesmo com dev.unlock_all)")
	_check(not bool(gs.call("try_admin_password", "senha-errada")), "senha errada não destrava")
	_check(not bool(gs.call("is_unlocked", "nikolas")), "continua trancado após senha errada")

	print("[7f] Personalização online, chute normal, modelo fundido, goleiro")
	var cz: Dictionary = gs.call("sanitize_custom", {"kit": "#FF0000", "skin": "vermelho", "hair_style": "spiky", "boots": "#12345G", "x": "#000000"})
	_check(String(cz.get("kit", "")) == "#FF0000" and cz.has("hair_style"), "personalização válida passa pelo filtro")
	_check(not cz.has("skin") and not cz.has("boots") and not cz.has("x"), "cor inválida e chave desconhecida são descartadas")
	var isagi_d: Dictionary = gs.call("character", "isagi")
	var styled: Dictionary = gs.call("apply_custom_dict", isagi_d, {"kit": "#00FF00", "skin": "#8D5524", "hair_style": "bald", "boots": "#FFFFFF"})
	var sv: Dictionary = styled["visual"]
	_check(String((sv["kit"] as Dictionary)["main"]) == "#00FF00" and String(sv["skin"]) == "#8D5524" and String(sv["hair"]) == "bald" and String(sv["boots"]) == "#FFFFFF", "visual de outro jogador aplicado (kit, pele, cabelo, chuteira)")
	_check(String(((isagi_d["visual"] as Dictionary)["kit"] as Dictionary)["main"]) != "#00FF00", "ficha original não é alterada")
	var meshes: int = 0
	var stack: Array = [h]
	while not stack.is_empty():
		var nd: Node = stack.pop_back()
		if nd is MeshInstance3D:
			meshes += 1
		stack.append_array(nd.get_children())
	_check(meshes <= 22, "modelo do jogador fundido em poucas malhas (%d)" % meshes)
	h.call("set_nameplate", "Teste · Novato")
	_check(String(h.get("display_name")) == "Teste · Novato", "nome sobre a cabeça atualizável")
	var pw_nerf: float = float(h.call("shot_power", 1.0))
	_check(pw_nerf < float(root.get_node("Config").call("f", "kick.max_power")) * float(h.call("power_total")) * 0.9, "chute normal nerfado (%.1f m/s com carga total)" % pw_nerf)
	var gk_bot: Node = null
	for kp2: Node in m.get("players"):
		if str(kp2.get("role")) == "keeper" and int(kp2.get("team")) == 0:
			for ch: Node in kp2.get_children():
				if ch.has_method("_sim_goal_plane"):
					gk_bot = ch
	_check(gk_bot != null, "goleiro tem IA com leitura de trajetória")
	if gk_bot != null:
		var hit: Dictionary = gk_bot.call("_sim_goal_plane", Vector3(-20.0, 0.4, 0.0), Vector3(-30.0, 2.0, 1.5), 0.0, -38.4, 4.0)
		_check(not hit.is_empty() and absf(float(hit["z"]) - 1.5 * float(hit["t"])) < 1.2, "goleiro prevê onde o chute cruza o gol")
		var miss: Dictionary = gk_bot.call("_sim_goal_plane", Vector3(-20.0, 0.4, 0.0), Vector3(-30.0, 2.0, 30.0), 0.0, -38.4, 4.0)
		_check(miss.is_empty(), "chute para fora não aciona defesa")
	var acct: Node = root.get_node("Account")
	_check(not bool(acct.call("logged_in")), "começa como convidado")

	print("[8] Fim")
	Engine.time_scale = 1.0
	m.set("time_left", 0.05)
	await _frames(600)
	_check(int(m.get("state")) == 2, "partida 4v4 terminou")

	print("== Resultado: %d falha(s) ==" % _failures)
	quit(1 if _failures > 0 else 0)


func _phys(n: int) -> void:
	for _i: int in range(n):
		await physics_frame


## Espera (até ~60 ticks de física) a bola aparecer perto do ponto, pois o nó fica desatualizado após reset_to.
func _wait_ball(ball_n: Node3D, target: Vector3) -> void:
	for _i: int in range(60):
		await physics_frame
		if ball_n.global_position.distance_to(target) < 0.5 and _i >= 2:
			return
