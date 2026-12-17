extends RefCounted
## Executor genérico de skills dirigido por dados (data/skills/skills.json).
## Cada skill tem um `effect` (shot, pass, dash, evade, steal, shockwave, buff, zone,
## block, vision, mark, rest, copy, dashshot, multishot) e `params`.
## Tudo é chamado no host/offline; no online só o servidor executa.


static func _team_players(arena: Node, team: int, same: bool) -> Array:
	var out: Array = []
	for n: Node in arena.get_tree().get_nodes_in_group("players"):
		var t: int = int(n.get("team"))
		if (t == team) == same:
			out.append(n)
	return out


static func _color(p: Node) -> Color:
	return p.call("_aura_color")


static func _fx(arena: Node) -> Node:
	return arena.get("fx")


## Executa a skill. Retorna false quando não pôde ser usada (ex.: chute sem bola).
static func execute(p: Node, sk: Dictionary, arena: Node) -> bool:
	var effect: String = String(sk.get("effect", ""))
	var params: Dictionary = sk.get("params", {})
	var sid: String = String(sk.get("id", ""))
	p.set("last_skill", sid)
	var ok: bool = true
	p.set_meta("did_steal", false)
	p.set_meta("steal_victim", null)
	match effect:
		"shot":
			ok = fire_shot(p, params, arena)
		"multishot":
			ok = _multishot(p, params, arena)
		"dashshot":
			ok = _dashshot(p, params)
		"pass":
			ok = _pass(p, params, arena)
		"dash":
			_dash(p, params, arena)
		"evade":
			_evade(p, params)
		"dribble":
			ok = _dribble(p, params, arena)
		"steal":
			_steal(p, params, arena)
		"shockwave":
			_shockwave(p, params, arena)
		"buff":
			_buff(p, params, arena)
		"zone":
			_zone(p, params, arena)
		"block":
			_block(p, params, arena)
		"vision":
			_vision(p, params, arena)
		"mark":
			_mark(p, params, arena)
		"rest":
			p.set("stamina", minf(float(p.get("stamina")) + float(params.get("amount", 40.0)), Config.f("player.stamina_max")))
		"copy":
			ok = _copy(p, params, arena)
		_:
			ok = false
	if ok:
		_cutscene(p, sk, arena)
		if bool(p.get_meta("did_steal", false)):
			p.set_meta("did_steal", false)
			if String(sk.get("cat", "")) != "normal":
				_steal_cutscene(p, arena)
		if arena != null and arena.has_method("on_skill"):
			arena.call("on_skill", p, sk)
	return ok


static func _cutscene(p: Node, sk: Dictionary, arena: Node) -> void:
	if arena == null:
		return
	var fx: Node = _fx(arena)
	if fx == null:
		return
	var human: bool = bool(p.get("is_human"))
	var big: bool = String(sk.get("cat", "")) != "normal"
	var col: Color = _color(p)
	var title: String = Game.skill_name(String(sk.get("id", "")))
	if human and big:
		fx.call("cinematic", p, title, "", "", col, "skill")
	elif human or big:
		if big or String(sk.get("effect", "")) in ["vision", "buff", "block", "zone", "mark"]:
			fx.call("aura_pulse", p, big)
		if human and not title.is_empty():
			var hud: Node = arena.get("hud")
			if hud != null:
				hud.call("toast", title.to_upper(), col.lightened(0.35))
		Sfx.play("skill_cast", -3.0)
	var effect: String = String(sk.get("effect", ""))
	if effect in ["dash", "dribble", "evade", "dashshot"]:
		var dir: Vector3 = (p.get("dsk") as Dictionary).get("base", p.get("facing")) if effect == "dribble" else p.get("dash_dir")
		if (p as Node3D).global_position.y <= Config.f("player.body_height") * 0.65:
			fx.call("pitch_cut", arena, (p as Node3D).global_position, dir)


## Roubo em ÁREA (hitbox esférica): quem está conduzindo a bola dentro do raio perde a bola
## (fica atordoado) e ela vai para o pé de quem usou a skill; bola solta adversária também.
static func _grab(p: Node, radius: float, arena: Node, stun_s: float = 0.7, pull: float = 0.8) -> bool:
	var ball: RigidBody3D = p.get("ball")
	var pos: Vector3 = (p as Node3D).global_position
	var team: int = int(p.get("team"))
	var holder: Node = null
	var best: float = INF
	for o: Node in _team_players(arena, team, false):
		if str(o.get("role")) == "keeper" or not bool(o.call("has_ball")):
			continue
		var d: float = (o as Node3D).global_position.distance_squared_to(ball.global_position)
		if d < best:
			best = d
			holder = o
	var victim: Node = null
	if holder != null:
		if (holder as Node3D).global_position.distance_to(pos) >= radius or _protected(holder):
			return false
		victim = holder
	elif ball.global_position.distance_to(pos) >= radius or int(ball.get_meta("last_team", -1)) == team:
		return false
	if victim != null:
		victim.call("stun", stun_s)
		var kd: Vector3 = (victim as Node3D).global_position - pos
		kd.y = 0.0
		victim.set("velocity", kd.normalized() * 4.0)
	var fwd: Vector3 = p.get("facing")
	var spot: Vector3 = pos + fwd.normalized() * 0.8
	spot.y = 0.35
	var dir: Vector3 = spot - ball.global_position
	dir.y = 0.0
	ball.linear_velocity = dir.normalized() * minf(dir.length() * 6.0, 6.0 + 7.0 * pull)
	ball.set_meta("last_team", team)
	ball.set_meta("last_char", String(p.get("char_id")))
	ball.set_meta("last_player", int(p.get("index")))
	ball.set_meta("last_skill", "")
	ball.set_meta("last_awake", false)
	p.emit_signal("stole_ball", p)
	p.call("add_flow", 6.0)
	p.set_meta("did_steal", true)
	p.set_meta("steal_victim", victim)
	return true


static func _protected(player: Node) -> bool:
	return float(player.get("immune_t")) > 0.0 or float(player.get("shield_t")) > 0.0


static func _steal_cutscene(p: Node, arena: Node) -> void:
	var fx: Node = _fx(arena)
	if fx == null:
		return
	var victim: Variant = p.get_meta("steal_victim", null)
	var v: Node = victim as Node if victim != null and is_instance_valid(victim) else null
	var human_involved: bool = bool(p.get("is_human")) or (v != null and bool(v.get("is_human")))
	if human_involved:
		fx.call("steal_cinematic", p, v, _color(p))


# ---------------------------------------------------------------- chutes
static func fire_shot(p: Node, params: Dictionary, arena: Node) -> bool:
	if not p.call("ball_in_range", Config.f("skills.shot_range") - Config.f("kick.range")):
		return false
	var ball: RigidBody3D = p.get("ball")
	# Chute de primeira recompensa receber um passe em movimento, antes de reposicionar a bola.
	var first_touch: bool = false
	if params.has("first_touch_speed"):
		var incoming: Vector3 = ball.linear_velocity
		incoming.y = 0.0
		var to_player: Vector3 = (p as Node3D).global_position - ball.global_position
		to_player.y = 0.0
		first_touch = to_player.length_squared() > 0.01 and incoming.dot(to_player.normalized()) >= float(params["first_touch_speed"])
	# Nagi converte uma bola no ar, dentro do alcance de domínio, num chute baixo.
	var trap: bool = bool(params.get("trap", false)) and ball.global_position.y >= 0.85 and p.call("ball_in_range", 0.35)
	var rear_touch: bool = false
	if params.has("rear_bonus"):
		var to_ball: Vector3 = ball.global_position - (p as Node3D).global_position
		to_ball.y = 0.0
		var facing: Vector3 = p.get("facing")
		facing.y = 0.0
		if to_ball.length_squared() > 0.01 and facing.length_squared() > 0.01:
			rear_touch = facing.normalized().dot(to_ball.normalized()) <= float(params.get("rear_dot", -0.35))
	if trap or (ball.global_position - (p as Node3D).global_position).length() > Config.f("kick.range") * 0.9:
		p.call("snap_ball")
	var pos: Vector3 = (p as Node3D).global_position
	var goal: Vector3 = p.get("attack_goal")
	var aim: Vector3 = p.call("aim_direction")
	var to_goal: Vector3 = goal + Vector3(0.0, 0.0, randf_range(-2.8, 2.8)) - pos
	to_goal.y = 0.0
	to_goal = to_goal.normalized()
	var blend: float = float(params.get("aim", 0.8))
	if bool(params.get("goal_aim", false)):
		aim = to_goal
	else:
		aim = aim.slerp(to_goal, blend * 0.6).normalized()
	var power: float = lerpf(Config.f("kick.min_power"), Config.f("kick.max_power"), float(params.get("power", 0.8)))
	power *= float(p.call("power_total"))
	var feedback: String = ""
	if trap:
		power *= 1.10
		feedback = Game.t("DOMÍNIO AÉREO!", "AERIAL TRAP!")
	if first_touch:
		power *= maxf(float(params.get("first_touch_bonus", 1.0)), 1.0)
		feedback = Game.t("CHUTE DE PRIMEIRA!", "FIRST-TIME SHOT!")
	if rear_touch:
		power *= maxf(float(params.get("rear_bonus", 1.0)), 1.0)
		feedback = Game.t("CALCANHAR REVERSO!", "REVERSE BACKHEEL!")
	if feedback != "" and arena != null and bool(p.get("is_human")):
		var hud: Node = arena.get("hud")
		if hud != null:
			hud.call("toast", feedback, Color(0.5, 0.9, 1.0))
	var loft: float = float(params.get("loft", Config.f("kick.shot_loft")))
	if bool(params.get("air", false)):
		loft = maxf(loft, 0.45)
	loft = 0.04 if trap else loft + float(p.get("in_elev")) * 0.85
	p.set("in_elev", 0.0)
	var curve_k: float = float(params.get("curve", 0.0))
	var curve: float = absf(curve_k) * Config.f("kick.curve_spin") * float(p.call("curve_sign", aim))
	if curve != 0.0:
		# compensa a curva: mira para fora para a bola voltar ao gol (efeito Magnus)
		var dist: float = maxf((goal - pos).length() * 0.8, 6.0)
		var theta: float = 0.5 * absf(curve) * Config.f("ball.magnus_k") * dist / (Config.f("ball.mass") * maxf(power, 1.0)) * 0.75
		theta = minf(theta, deg_to_rad(30.0)) * float(params.get("comp", 1.0))
		aim = aim.rotated(Vector3.UP, -signf(curve) * theta)
	p.call("do_kick", Vector3(aim.x, loft, aim.z), power, curve, "skill")
	p.call("kick_anim_now")
	Sfx.play("kick_strong", -2.0 if bool(p.get("is_human")) else -6.0)
	return true


static func _multishot(p: Node, params: Dictionary, arena: Node) -> bool:
	var elev: float = float(p.get("in_elev"))
	if not fire_shot(p, params, arena):
		return false
	var shots: int = int(params.get("shots", 3))
	var skill_id: String = String(p.get("last_skill"))
	for i: int in range(1, shots):
		p.get_tree().create_timer(0.16 * float(i)).timeout.connect(_follow_shot.bind(p, params, arena, elev, skill_id))
	return true


static func _follow_shot(p: Node, params: Dictionary, arena: Node, elev: float, skill_id: String) -> void:
	if is_instance_valid(p) and (arena == null or is_instance_valid(arena)) and p.call("ball_in_range", 2.0):
		p.call("clear_kick_cd")
		p.set("in_elev", maxf(float(p.get("in_elev")), elev))
		var previous_skill: String = String(p.get("last_skill"))
		p.set("last_skill", skill_id)
		fire_shot(p, params, arena)
		p.set("last_skill", previous_skill)


static func _dashshot(p: Node, params: Dictionary) -> bool:
	var goal: Vector3 = p.get("attack_goal")
	var dir: Vector3 = goal - (p as Node3D).global_position
	p.call("start_dash", dir, float(params.get("speed", 1.6)), float(params.get("run", 0.5)))
	p.set("dash_shot", {"power": params.get("power", 1.2), "loft": params.get("loft", 0.12), "aim": 1.0, "goal_aim": true, "skill_id": String(p.get("last_skill"))})
	return true


static func _pass(p: Node, params: Dictionary, arena: Node) -> bool:
	if not p.call("ball_in_range", 0.8):
		return false
	# Escolhe uma vez: o alvo pode ser sorteado, e o bônus deve ir ao mesmo parceiro.
	var mate: Node = arena.call("best_pass_mate", p) if arena != null and arena.has_method("best_pass_mate") else null
	var dir: Vector3 = p.call("aim_direction")
	if mate != null:
		var target: Vector3 = (mate as Node3D).global_position + Vector3(mate.get("velocity")) * 0.45
		dir = target - (p as Node3D).global_position
		dir.y = 0.0
		dir = dir.normalized()
	var speed: float = Config.f("kick.pass_speed") * float(params.get("speed", 1.1)) * (0.9 + float(p.call("stat", "passe")) / 500.0)
	var curve: float = absf(float(params.get("curve", 0.0))) * Config.f("kick.curve_spin") * 0.5 * float(p.call("curve_sign", dir))
	p.call("do_kick", Vector3(dir.x, float(params.get("loft", 0.04)), dir.z), speed, curve, "skill", true)
	p.call("kick_anim_now")
	Sfx.play("pass", -1.0 if bool(p.get("is_human")) else -5.0)
	if mate != null and params.has("target_buff"):
		mate.call("add_buff", "shot", float(params["target_buff"]), 4.0)
		mate.call("add_buff", "speed", 1.12, 4.0)
	return true


# ------------------------------------------------------------ movimento
static func _dash(p: Node, params: Dictionary, arena: Node) -> void:
	var wish: Vector3 = p.get("in_wish")
	var dir: Vector3 = wish if wish.length() > 0.2 else p.get("facing")
	p.call("start_dash", dir, float(params.get("speed", 1.3)), float(params.get("duration", 1.5)))
	if params.has("magnet"):
		p.call("add_buff", "magnet", float(params["magnet"]), float(params.get("duration", 1.5)) + 0.5)
	if params.has("push") and arena != null:
		for o: Node in _team_players(arena, int(p.get("team")), false):
			if (o as Node3D).global_position.distance_to((p as Node3D).global_position) < 3.0 and not _protected(o):
				o.call("stun", 0.3)
				o.set("velocity", dir.normalized() * float(params["push"]) * 0.5)
	Sfx.play("dash", -2.0)


static func _evade(p: Node, params: Dictionary) -> void:
	var wish: Vector3 = p.get("in_wish")
	var dir: Vector3 = wish if wish.length() > 0.2 else p.get("facing")
	var dur: float = float(params.get("duration", 1.2))
	p.call("start_dash", dir, float(params.get("speed", 1.4)), dur)
	if bool(params.get("immune", true)):
		p.set("immune_t", dur + 0.2)
	p.call("add_buff", "magnet", float(params.get("magnet", 0.6)), dur + 0.4)
	Sfx.play("whoosh", -2.0)


static func _steal(p: Node, params: Dictionary, arena: Node) -> void:
	var radius: float = float(params.get("radius", 3.5))
	var pos: Vector3 = (p as Node3D).global_position
	if _grab(p, radius, arena, 0.8, float(params.get("pull", 0.8))):
		var fx: Node = _fx(arena)
		if fx != null:
			fx.call("shockwave", arena, pos, _color(p), radius)
		p.call("add_buff", "speed", float(params.get("speed", 1.25)), 3.0)
		p.call("add_buff", "magnet", 0.7, 3.0)
		Sfx.play("steal", -2.0)
	else:
		Sfx.play("whoosh", -8.0)


static func _shockwave(p: Node, params: Dictionary, arena: Node) -> void:
	var radius: float = float(params.get("radius", 3.0))
	var pos: Vector3 = (p as Node3D).global_position
	for o: Node in _team_players(arena, int(p.get("team")), false):
		var d: Vector3 = (o as Node3D).global_position - pos
		d.y = 0.0
		if d.length() < radius and not _protected(o):
			o.call("stun", float(params.get("stun", 0.5)))
			o.set("velocity", d.normalized() * float(params.get("knock", 3.0)) * 3.0)
			if float(params.get("stun", 0.5)) >= 1.0 and o.has_method("knockdown"):
				o.call("knockdown", float(params.get("stun", 0.5)))
	_grab(p, radius, arena, 0.5, 0.9)
	var fx: Node = _fx(arena)
	if fx != null:
		fx.call("shockwave", arena, pos, _color(p), radius)
	Sfx.play("shockwave")


static func _buff(p: Node, params: Dictionary, arena: Node) -> void:
	var dur: float = float(params.get("duration", 5.0))
	var targets: Array = [p]
	if params.has("allies"):
		for a: Node in _team_players(arena, int(p.get("team")), true):
			if a != p and (a as Node3D).global_position.distance_to((p as Node3D).global_position) < float(params["allies"]):
				targets.append(a)
	for t: Node in targets:
		if params.has("speed"):
			t.call("add_buff", "speed", float(params["speed"]), dur)
		if params.has("shot"):
			t.call("add_buff", "shot", float(params["shot"]), dur)
		if params.has("magnet"):
			t.call("add_buff", "magnet", float(params["magnet"]), dur)
		if bool(params.get("shield", false)):
			t.set("shield_t", dur)
	Sfx.play("buff", -2.0)
	var fx: Node = _fx(arena)
	if fx != null:
		fx.call("ring", arena, (p as Node3D).global_position, _color(p), 5.0, 0.6)


static func _zone(p: Node, params: Dictionary, arena: Node) -> void:
	if arena != null and arena.has_method("add_zone"):
		arena.call("add_zone", (p as Node3D).global_position, float(params.get("radius", 6.0)), float(params.get("duration", 4.0)), float(params.get("slow", 0.5)), int(p.get("team")), _color(p))
	_grab(p, float(params.get("radius", 6.0)) * 0.55, arena, 0.6, 0.8)
	Sfx.play("stun", -2.0)


static func _block(p: Node, params: Dictionary, arena: Node) -> void:
	p.set("block_t", float(params.get("duration", 1.2)) * 1.25)
	p.set("block_r", float(params.get("radius", 3.0)) * 1.2)
	# lança o corpo na direção da bola (mergulho/varredura) e dá velocidade extra
	var bl: RigidBody3D = p.get("ball")
	var to_b: Vector3 = bl.global_position - (p as Node3D).global_position
	to_b.y = 0.0
	if to_b.length() > 0.8:
		p.call("start_dash", to_b.normalized(), 1.5, 0.3)
	p.call("add_buff", "speed", 1.15, float(params.get("duration", 1.2)) + 0.8)
	_grab(p, float(params.get("radius", 3.0)) * 1.4, arena, 0.7, 0.8)
	var fx: Node = _fx(arena)
	if fx != null:
		fx.call("ring", arena, (p as Node3D).global_position, _color(p), float(params.get("radius", 3.0)) * 2.0, 0.5)
	Sfx.play("buff", -2.0)


## Metavisão: buff mínimo de velocidade, Ball Predict avançada, hitbox/interceptação (se houver)
## e a Dimensão Omnisférica do personagem (cúpula quadriculada com motivos).
static func _vision(p: Node, params: Dictionary, arena: Node) -> void:
	var dur: float = float(params.get("duration", 6.0)) * 1.8   # Meta-Visão buffada
	p.set("vision_t", dur)
	p.set("vision_assist", float(params.get("assist", 0.9)))
	var slow: float = float(params.get("slow", 0.7))
	var predator: bool = bool(params.get("predator", false))
	for o: Node in _team_players(arena, int(p.get("team")), false):
		if predator:
			# Olhar de Predador: adversários lentos e fracos durante toda a Meta-Visão
			o.call("add_buff", "debuff_speed", lerpf(1.0, slow, 0.8), dur)
			o.call("add_buff", "debuff_power", 0.8, dur)
		else:
			o.call("add_buff", "debuff_speed", lerpf(1.0, slow, 0.5), dur * 0.6)
	if predator:
		p.set("predator_t", dur)
		p.call("add_buff", "shot", 1.15, dur)
		p.call("add_buff", "magnet", 0.8, dur)
	var sp: float = maxf(Config.f("predict.vision_speed_min"), float(p.call("buff", "speed")))
	p.call("add_buff", "speed", sp, dur)
	var icpt: float = float(params.get("intercept", 0.0))
	p.set("intercept_r", icpt)
	if icpt > 0.0:
		p.call("add_buff", "reach", 0.9, dur)
	var fx: Node = _fx(arena)
	if fx != null:
		fx.call("omni_dimension", p, String(params.get("omni", "default")), dur)
	Sfx.play("vision")


## Dribles de skill: zigzag, elastic, roulette, feint, nutmeg, stepover (Angle Breaker incluso).
static func _dribble(p: Node, params: Dictionary, arena: Node) -> bool:
	var wish: Vector3 = p.get("in_wish")
	var base: Vector3 = wish if wish.length() > 0.2 else p.get("facing")
	p.call("start_dribble", String(params.get("pattern", "zigzag")), float(params.get("duration", 1.4)),
		float(params.get("speed", 1.4)), float(params.get("amp", 40.0)), float(params.get("freq", 2.2)),
		float(params.get("brk", 1.0)), base)
	Sfx.play("whoosh", -2.0)
	return true


static func _mark(p: Node, params: Dictionary, arena: Node) -> void:
	var radius: float = float(params.get("radius", 10.0))
	var dur: float = float(params.get("duration", 4.0))
	var pos: Vector3 = (p as Node3D).global_position
	var best: Node = null
	var best_d: float = radius
	for o: Node in _team_players(arena, int(p.get("team")), false):
		var d: float = (o as Node3D).global_position.distance_to(pos)
		if d < best_d:
			best_d = d
			best = o
	if best != null:
		best.call("add_buff", "debuff_speed", float(params.get("speed_debuff", 0.75)), dur)
		best.call("add_buff", "debuff_power", float(params.get("power_debuff", 0.75)), dur)
		if bool(params.get("silence", false)):
			best.set("silence_t", dur)
		_grab(p, radius * 0.6, arena, 0.6, 0.8)
		var fx: Node = _fx(arena)
		if fx != null:
			fx.call("burst", arena, (best as Node3D).global_position + Vector3(0, 1.0, 0), Color(1.0, 0.3, 0.3), 16, 3.0, 0.6, 0.8, "ring")
	Sfx.play("stun")


static func _copy(p: Node, params: Dictionary, arena: Node) -> bool:
	var pool: Array = []
	var can_shoot: bool = p.call("ball_in_range", Config.f("skills.shot_range") - Config.f("kick.range"))
	for o: Node in _team_players(arena, int(p.get("team")), false):
		for sid: Variant in o.get("skill_ids"):
			var s: Dictionary = Game.skill(String(sid))
			var effect: String = String(s.get("effect", ""))
			if effect in ["dash", "evade", "buff"] or (effect == "shot" and can_shoot):
				pool.append(s)
	if pool.is_empty():
		return false
	var pick: Dictionary = pool[randi() % pool.size()]
	p.set("power_scale_once", float(params.get("fraction", 0.9)))
	var ok: bool = execute(p, pick, arena)
	p.set("power_scale_once", 1.0)
	Sfx.play("copy")
	return ok
