extends SceneTree
## Regressões de passes especiais, chutes atrasados e drible do Bachira.

class Mate:
	extends Node3D
	var velocity: Vector3 = Vector3.ZERO
	var buffs: Dictionary = {}
	func add_buff(buff_name: String, value: float, _duration: float) -> void:
		buffs[buff_name] = value

class PassArena:
	extends Node
	var mates: Array[Node] = []
	var calls: int = 0
	func best_pass_mate(_player: Node) -> Node:
		var mate: Node = mates[calls % mates.size()]
		calls += 1
		return mate
	func best_pass_target(player: Node) -> Vector3:
		var mate: Node3D = best_pass_mate(player) as Node3D
		return mate.global_position + mate.velocity * 0.45

var failures: int = 0


func _initialize() -> void:
	_run()


func _check(ok: bool, message: String) -> void:
	print("  %s %s" % ["OK" if ok else "FALHOU", message])
	if not ok:
		failures += 1


func _run() -> void:
	await process_frame
	var game: Node = root.get_node("Game")
	game.set("mode", "training")
	game.set("selected_char", "bachira")
	var arena: Node = (load("res://scenes/match/Match.tscn") as PackedScene).instantiate()
	root.add_child(arena)
	await physics_frame
	var player: Node3D = arena.get("human")
	var ball: RigidBody3D = arena.get("ball")
	var skills: GDScript = load("res://scripts/gameplay/skills.gd")
	player.global_position = Vector3(0, 0.9, 0)
	ball.reset_to(Vector3(0.8, 0.34, 0))
	await physics_frame

	var pass_arena: PassArena = PassArena.new()
	root.add_child(pass_arena)
	var a: Mate = Mate.new()
	var b: Mate = Mate.new()
	pass_arena.add_child(a)
	pass_arena.add_child(b)
	a.position = Vector3(8, 0.9, 0)
	b.position = Vector3(0, 0.9, 8)
	pass_arena.mates = [a, b]
	_check(bool(skills.call("_pass", player, {"target_buff": 1.3, "loft": 0.0}, pass_arena)), "passe especial executa")
	_check(pass_arena.calls == 1, "passe escolhe o parceiro apenas uma vez")
	_check(ball.linear_velocity.x > 10.0 and absf(ball.linear_velocity.z) < 0.1, "bola segue para o parceiro escolhido")
	_check(a.buffs.has("shot") and not b.buffs.has("shot"), "bônus vai para o mesmo parceiro")

	ball.reset_to(Vector3(0.8, 0.34, 0))
	await physics_frame
	player.set("last_skill", "outra_skill")
	skills.call("_follow_shot", player, {"power": 0.5, "aim": 0.0}, arena, 0.0, "multichute_original")
	_check(ball.get_meta("last_skill", "") == "multichute_original", "chute seguinte mantém a skill que o iniciou")
	_check(player.get("last_skill") == "outra_skill", "chute atrasado preserva a skill mais recente")

	ball.freeze = true
	ball.reset_to(Vector3(0.8, 0.34, 0))
	await physics_frame
	player.set("last_skill", "multi_temporizado")
	_check(bool(skills.call("_multishot", player, {"power": 0.5, "aim": 0.0, "shots": 2}, arena)), "multichute agenda o segundo chute")
	player.set("last_skill", "depois_do_multi")
	ball.set_meta("last_skill", "")
	await create_timer(0.3).timeout
	_check(ball.get_meta("last_skill", "") == "multi_temporizado", "temporizador mantém a origem do multichute")
	_check(player.get("last_skill") == "depois_do_multi", "temporizador não altera a skill mais recente")
	ball.freeze = false

	ball.reset_to(Vector3(0.8, 0.34, 0))
	await physics_frame
	player.set("last_skill", "corrida_original")
	_check(bool(skills.call("_dashshot", player, {})), "corrida com chute inicia")
	player.set("last_skill", "skill_posterior")
	player.call("_finish_dash")
	_check(ball.get_meta("last_skill", "") == "corrida_original", "chute ao fim da corrida mantém a origem")
	_check(player.get("last_skill") == "skill_posterior", "fim da corrida preserva a skill mais recente")
	player.set("dash_t", 0.0)

	var backheel: Dictionary = game.call("skill", "isagi_backheel")
	var backheel_speeds: Array[float] = []
	for ball_x: float in [0.8, -0.8]:
		player.global_position = Vector3(0, 0.9, 0)
		ball.reset_to(Vector3(ball_x, 0.34, 0))
		await physics_frame
		player.set("facing", Vector3.RIGHT)
		_check(bool(skills.call("fire_shot", player, backheel["params"], arena)), "calcanhar executa com a bola próxima")
		backheel_speeds.append(ball.linear_velocity.length())
	_check(absf(backheel_speeds[1] / backheel_speeds[0] - 1.12) < 0.01, "bola atrás aumenta a potência do calcanhar em 12%")

	var elastic: Dictionary = game.call("skill", "bachira_elastic")
	player.set("in_wish", Vector3.RIGHT)
	_check(bool(skills.call("execute", player, elastic, arena)), "Drible Elástico ativa")
	var dribble: Dictionary = player.get("dsk")
	_check(String(dribble.get("pattern", "")) == "elastic_cut", "Bachira usa o novo padrão")
	dribble["side"] = 1.0
	dribble["brk"] = 0.0
	var dur: float = float(dribble["dur"])
	player.call("_step_dribble", dur * 0.25)
	var first_z: float = (player.get("dash_dir") as Vector3).z
	var first_speed: float = float(player.get("dash_speed"))
	player.call("_step_dribble", dur * 0.40)
	var second_z: float = (player.get("dash_dir") as Vector3).z
	var exit_speed: float = float(player.get("dash_speed"))
	_check(first_z * second_z < 0.0, "drible corta para o lado oposto")
	_check(exit_speed > first_speed, "drible acelera na saída")
	_check(bool(dribble.get("cut_fx", false)), "efeito de saída é acionado")
	player.call("_step_dribble", dur)
	_check((player.get("dsk") as Dictionary).is_empty(), "drible termina")
	var trap_data: Dictionary = game.call("skill", "nagi_trap_shot")
	var trap_params: Dictionary = trap_data["params"]
	player.global_position = Vector3(0, 0.9, 0)
	player.set("facing", Vector3.RIGHT)
	ball.global_position = Vector3(0.8, 0.34, 0)
	_check(bool(skills.call("fire_shot", player, trap_params, arena)), "Nagi mantém a finalização de bola no chão")
	var ground_speed: float = ball.linear_velocity.length()
	ball.global_position = Vector3(0.8, 1.3, 0)
	player.set("in_elev", 0.6)
	_check(bool(skills.call("fire_shot", player, trap_params, arena)), "Nagi finaliza a bola aérea dentro do alcance")
	_check(ball.global_position.y < 0.85 and ball.linear_velocity.length() > ground_speed and ball.linear_velocity.y < 3.0, "domínio aéreo baixa a bola e dá potência ao chute rasteiro")
	var kaiser_params: Dictionary = game.call("skill", "kaiser_impact")["params"]
	ball.global_position = Vector3(0.8, 0.34, 0)
	ball.linear_velocity = Vector3.ZERO
	skills.call("fire_shot", player, kaiser_params, arena)
	var stationary: float = ball.linear_velocity.length()
	ball.global_position = Vector3(0.8, 0.34, 0)
	ball.linear_velocity = Vector3(-6.0, 0.0, 0.0)
	skills.call("fire_shot", player, kaiser_params, arena)
	_check(absf(ball.linear_velocity.length() / stationary - 1.1) < 0.01, "Impacto Kaiser recompensa chute de primeira sem aumentar o chute parado")

	_test_defense_and_dribbles(arena, player, ball, skills)
	Engine.time_scale = 1.0
	pass_arena.queue_free()
	arena.queue_free()
	await process_frame
	print("Rework de skills: %d falha(s)" % failures)
	quit(1 if failures > 0 else 0)

func _test_defense_and_dribbles(arena: Node, player: Node3D, ball: RigidBody3D, skills: GDScript) -> void:
	var opponent: Node3D = arena.call("spawn_player", "isagi", 1, 1, "bot")
	opponent.global_position = Vector3(2.0, 0.9, 0.0)
	player.global_position = Vector3(0.0, 0.9, 0.0)
	ball.global_position = Vector3(2.1, 0.35, 0.0)
	ball.linear_velocity = Vector3.ZERO
	ball.set_meta("last_team", 1)
	opponent.set("shield_t", 2.0)
	_check(not skills.call("_grab", player, 4.0, arena), "desarme respeita o escudo")
	skills.call("_shockwave", player, {"radius": 4.0}, arena)
	_check(ball.get_meta("last_team") == 1 and (opponent.get("velocity") as Vector3).is_zero_approx(), "onda não rouba nem empurra jogador protegido")
	opponent.set("shield_t", 0.0)
	opponent.set("immune_t", 2.0)
	_check(not skills.call("_grab", player, 4.0, arena), "desarme respeita a imunidade")
	opponent.set("immune_t", 0.0)
	_check(skills.call("_grab", player, 4.0, arena) and ball.get_meta("last_team") == 0, "desarme funciona sem proteção")

	(player.get("buffs") as Dictionary).clear()
	opponent.global_position = Vector3(4.45, 0.9, 0.0)
	ball.global_position = Vector3(4.45, 0.35, 0.0)
	ball.linear_velocity = Vector3.ZERO
	ball.set_meta("last_team", 1)
	skills.call("_steal", player, {"radius": 4.0}, arena)
	_check(ball.get_meta("last_team") == 1 and not player.get("buffs").has("speed"), "desarme fora do raio não rouba nem dá bônus")
	ball.global_position.x = 3.85
	opponent.global_position.x = 3.85
	skills.call("_steal", player, {"radius": 4.0}, arena)
	_check(ball.get_meta("last_team") == 0 and player.get("buffs").has("speed"), "desarme dentro do raio mantém a recompensa")

	ball.linear_velocity = Vector3.ZERO
	ball.global_position = Vector3(18.0, 0.35, 0.0)
	player.call("start_dribble", "nutmeg", 1.0, 1.0, 30.0, 2.0, 0.0, Vector3.RIGHT)
	player.call("_step_dribble", 0.3)
	_check(ball.linear_velocity.is_zero_approx(), "caneta não move a bola à distância")
	ball.global_position = Vector3(1.0, 0.35, 0.0)
	player.call("_step_dribble", 0.1)
	_check(ball.linear_velocity.x > 0.0, "caneta move a bola próxima sob controle")

	var sides: Array[float] = []
	for side: float in [-1.0, 1.0]:
		player.call("start_dribble", "feint", 1.0, 1.0, 30.0, 2.0, 0.0, Vector3.RIGHT)
		(player.get("dsk") as Dictionary)["side"] = side
		player.call("_step_dribble", 0.2)
		sides.append((player.get("dash_dir") as Vector3).z)
	_check(sides[0] * sides[1] < 0.0, "finta pode sair para os dois lados")

	ball.global_position = Vector3(18.0, 0.35, 0.0)
	opponent.set("skill_ids", ["isagi_direct_shot", "isagi_offball"])
	seed(17)
	var copies: int = 0
	for i: int in range(8):
		if skills.call("_copy", player, {}, arena):
			copies += 1
	_check(copies == 8, "cópia escolhe habilidades executáveis mesmo longe da bola")
