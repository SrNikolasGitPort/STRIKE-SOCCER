extends SceneTree
## Modelos, animação, efeitos e áudio de ações na partida.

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
	game.set("selected_char", "isagi")
	var arena: Node = (load("res://scenes/match/Match.tscn") as PackedScene).instantiate()
	root.add_child(arena)
	await physics_frame
	var player: Node3D = arena.get("human")
	var torso: MeshInstance3D = player.get("_torso_mi")
	_check(torso.mesh is CapsuleMesh, "tronco usa geometria arredondada")
	var arm: Node3D = player.get("_arm_l")
	var arm_mesh: MeshInstance3D = null
	for child: Node in arm.get_children():
		if child is MeshInstance3D:
			arm_mesh = child as MeshInstance3D
	_check(arm_mesh != null and arm_mesh.mesh is ArrayMesh, "manga mantém geometria agrupada")
	if arm_mesh != null and arm_mesh.mesh is ArrayMesh:
		var colors: PackedColorArray = arm_mesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
		var kit: Color = Color(String((player.get("data") as Dictionary)["visual"]["kit"]["main"]))
		_check(not colors.is_empty() and colors[0].is_equal_approx(kit), "manga usa a cor do uniforme")
	player.set("_kick_anim", 0.18)
	player.call("_animate", 0.016)
	var windup: float = (player.get("_leg_r") as Node3D).rotation.x
	_check(absf(torso.scale.z - 0.58) < 0.02, "respiração preserva a proporção do tronco")
	player.set("_kick_anim", 0.09)
	player.call("_animate", 0.016)
	var strike: float = (player.get("_leg_r") as Node3D).rotation.x
	_check(windup < 0.0 and strike > 0.5, "chute anima preparação e impacto")

	var fx: Node = arena.get("fx")
	var world: Node3D = Node3D.new()
	root.add_child(world)
	fx.call("_shot_streak", world, Vector3.ZERO, Color.WHITE, Vector3.RIGHT, 1.0)
	var streak: Node3D = world.get_child(0)
	_check((-streak.global_basis.z).normalized().dot(Vector3.RIGHT) > 0.99, "efeito aponta na direção do chute")
	await create_timer(0.6).timeout
	_check(not is_instance_valid(streak), "efeito de chute é removido após a animação")
	var sfx: Node = root.get_node("Sfx")
	var stream: AudioStream = sfx.call("_stream", "res://assets/audio/sfx/elastic_cut.wav", false)
	_check(stream is AudioStreamWAV, "som do Drible Elástico é carregado")
	var ball: RigidBody3D = arena.get("ball")
	ball.reset_to(player.global_position + Vector3(0.8, -0.55, 0))
	await physics_frame
	(sfx.get("_last_play") as Dictionary).clear()
	var skills: GDScript = load("res://scripts/gameplay/skills.gd")
	_check(bool(skills.call("fire_shot", player, {"power": 0.8}, arena)), "chute de habilidade executa")
	var played: Dictionary = sfx.get("_last_play")
	_check(played.has("kick_strong") and not played.has("kick_light"), "habilidade toca som de chute sem duplicar impacto leve")
	world.queue_free()
	arena.queue_free()
	await process_frame
	var player_script: GDScript = load("res://scripts/gameplay/player.gd")
	var built: int = 0
	for character_id: Variant in game.call("char_order"):
		var avatar: Node3D = player_script.new()
		root.add_child(avatar)
		avatar.set_physics_process(false)
		avatar.call("setup", game.call("character", String(character_id)), 0, false)
		if avatar.get("_model") != null and avatar.get("_torso_mi") != null:
			built += 1
		avatar.queue_free()
		await process_frame
	_check(built == (game.call("char_order") as Array).size(), "todos os personagens montam o modelo atualizado")
	print("Apresentação: %d falha(s)" % failures)
	quit(1 if failures > 0 else 0)
