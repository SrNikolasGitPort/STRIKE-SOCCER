extends SceneTree
## Fluxo do menu e finalização de primeira do Isagi.

var failures: int = 0


func _initialize() -> void:
	_run()


func _check(ok: bool, message: String) -> void:
	print("  %s %s" % ["OK" if ok else "FALHOU", message])
	if not ok:
		failures += 1


func _has_label(node: Node, part: String) -> bool:
	if node is Label and part in (node as Label).text:
		return true
	for child: Node in node.get_children():
		if _has_label(child, part):
			return true
	return false


func _button(node: Node, caption: String) -> Button:
	if node is Button and ((node as Button).text == caption or (node as Button).tooltip_text == caption):
		return node as Button
	for child: Node in node.get_children():
		var found: Button = _button(child, caption)
		if found != null:
			return found
	return null


func _run() -> void:
	await process_frame
	var game: Node = root.get_node("Game")
	game.set("selected_char", "isagi")
	game.get("settings")["lang"] = "pt"
	var main: Control = (load("res://scenes/menu/Main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	_check(_has_label(main, "YOICHI ISAGI"), "menu mostra o personagem selecionado")
	var play: Button = _button(main.get("_current"), "JOGAR  →")
	_check(play != null, "botão jogar está disponível")
	if play != null:
		play.pressed.emit()
	var duo: Button = _button(main.get("_current"), "2 VS 2")
	_check(duo != null, "cartão 2v2 está disponível")
	if duo != null:
		duo.pressed.emit()
	_check(String(main.get("_pending_mode")) == "2v2", "modo selecionado é mantido até o personagem")
	main.call("_go", "main")
	main.call("_go", "select")
	await process_frame
	var select: Node = main.get("_current")
	_check(String(main.get("_pending_mode")) == "" and String(select.get("play_label")) == "SELECIONAR", "voltar ao menu cancela a partida pendente")
	_check(_has_label(select, "Mais forte ao finalizar de primeira"), "seleção explica o Chute Direto")
	_check(not _has_label(select, "A CONFIRMAR"), "seleção não exibe referências internas")
	main.queue_free()
	await process_frame

	game.set("mode", "training")
	var match_node: Node = (load("res://scenes/match/Match.tscn") as PackedScene).instantiate()
	root.add_child(match_node)
	await physics_frame
	var player: Node3D = match_node.get("human")
	var ball: RigidBody3D = match_node.get("ball")
	var skill: Dictionary = game.call("skill", "isagi_direct_shot")
	var params: Dictionary = skill["params"]
	var skills: GDScript = load("res://scripts/gameplay/skills.gd")
	var speeds: Array[float] = []
	for velocity: Vector3 in [Vector3.ZERO, Vector3(-8, 0, 0), Vector3(8, 0, 0)]:
		player.global_position = Vector3(0, 0.9, 0)
		ball.reset_to(Vector3(0.8, 0.34, 0))
		await physics_frame
		ball.linear_velocity = velocity
		_check(bool(skills.call("fire_shot", player, params, match_node)), "chute de perto executa")
		speeds.append(ball.linear_velocity.length())
	_check(absf(speeds[1] / speeds[0] - 1.12) < 0.01, "passe chegando aumenta a potência em 12%")
	_check(absf(speeds[2] / speeds[0] - 1.0) < 0.01, "bola se afastando não ativa o bônus")
	ball.reset_to(Vector3(15, 0.34, 0))
	await physics_frame
	player.set("_gcd", 0.0)
	player.set("stun_t", 0.0)
	player.set("silence_t", 0.0)
	player.get("cooldowns").clear()
	_check(not bool(player.call("try_skill", 0)), "chute distante é recusado")
	_check(float(player.call("cooldown_left", 0)) <= 0.0, "falha não consome a recarga")
	var hud: Node = match_node.get("hud")
	_check(_has_label(hud, "Chegue perto da bola"), "falha explica a distância da bola")
	player.set("_gcd", 0.0)
	player.get("cooldowns")["isagi_direct_shot"] = 2.0
	_check(not bool(player.call("try_skill", 0)) and _has_label(hud, "Habilidade em recarga"), "recarga bloqueia e informa o jogador")
	var normal_count: int = (player.get("skill_ids") as Array).size()
	player.set("awakened", false)
	hud.call("_update_slot", normal_count, false, normal_count)
	var slot_label: Label = hud.get("_slots")[normal_count]["cd"]
	_check(slot_label.text == "FLUXO", "slot de Despertar mostra o requisito")
	_check(not bool(player.call("try_skill", normal_count)) and _has_label(hud, "Ative o Despertar"), "habilidade de Despertar informa o requisito")
	hud.call("_update_slot", normal_count, true, normal_count)
	_check(slot_label.text != "FLUXO", "slot deixa de indicar bloqueio após Despertar")
	var beam_world: Node3D = Node3D.new()
	root.add_child(beam_world)
	var fx: Node = match_node.get("fx")
	Engine.time_scale = 0.2
	fx.call("_steal_beam", beam_world, Vector3.ZERO, Vector3.RIGHT * 2.0, Color.WHITE, "blink")
	var beam: Node3D = beam_world.get_child(0)
	await create_timer(0.3, true, false, true).timeout
	_check(is_instance_valid(beam) and beam.scale.x < 0.9, "feixe desaparece durante câmera lenta")
	await create_timer(0.5, true, false, true).timeout
	_check(not is_instance_valid(beam), "feixe termina em tempo real no Godot 4.3")
	Engine.time_scale = 1.0
	beam_world.queue_free()
	match_node.queue_free()
	await process_frame
	print("Skills e menu: %d falha(s)" % failures)
	quit(1 if failures > 0 else 0)
