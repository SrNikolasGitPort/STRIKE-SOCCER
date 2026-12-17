extends SceneTree
## A prévia e o chute devem usar a mesma curva nos dois lados do campo.

var failures: int = 0


func _initialize() -> void:
	_run()


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
	print("  %s %s" % ["OK" if condition else "FALHOU", message])


func _run() -> void:
	await process_frame
	var game: Node = root.get_node("Game")
	game.set("mode", "training")
	var match_node: Node = (load("res://scenes/match/Match.tscn") as PackedScene).instantiate()
	root.add_child(match_node)
	await physics_frame
	var player: Node3D = match_node.get("human")
	var ball: RigidBody3D = match_node.get("ball")
	for side: float in [-1.0, 1.0]:
		player.global_position = Vector3(0.0, 0.9, side * 8.0)
		ball.reset_to(Vector3(0.8, 0.34, side * 8.0))
		await physics_frame
		player.set("controls_enabled", true)
		player.set("stun_t", 0.0)
		player.set("slide_t", 0.0)
		player.set("predator_t", 5.0) # sem erro aleatório na direção do chute
		player.set("facing", Vector3.RIGHT)
		player.set("in_aim", Vector3.RIGHT)
		player.set("in_elev", 0.0)
		player.set("in_pass", false)
		player.call("clear_kick_cd")
		var aim: Vector3 = player.call("aim_direction")
		var wish: Vector3 = Vector3.FORWARD
		var curve: float = player.call("shot_curve", aim, wish)
		_check(signf(Vector3.UP.cross(aim).z * curve) == side, "curva aponta para o lado %.0f" % side)
		_check(is_zero_approx(float(player.call("shot_curve", aim, Vector3.ZERO))), "sem movimento lateral não há curva")
		player.set("charging", true)
		player.set("charge", 0.7)
		player.set("in_shoot_held", false)
		player.call("_update_kicking", 0.0, wish)
		_check(absf(ball.angular_velocity.y - curve) < 0.001, "chute usa a curva exibida na prévia")
	match_node.queue_free()
	print("Trajetória: %d falha(s)" % failures)
	quit(1 if failures > 0 else 0)
