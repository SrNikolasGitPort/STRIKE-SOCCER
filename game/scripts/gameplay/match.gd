extends Node3D
## Partida: monta campo, bola, times (humano + bots), câmera, HUD e FX; controla
## saque, gols, Despertar a cada 90 s, zonas de skill, missões Nel, pausa e resultado.
## Modos (Game.mode): training | 2v2 | 4v4 | online.

const FieldScript = preload("res://scripts/gameplay/field.gd")
const BallScript = preload("res://scripts/gameplay/ball.gd")
const PlayerScript = preload("res://scripts/gameplay/player.gd")
const BotScript = preload("res://scripts/gameplay/bot.gd")
const FxScript = preload("res://scripts/gameplay/fx.gd")
const CameraRigScript = preload("res://scripts/gameplay/camera_rig.gd")
const HudScript = preload("res://scripts/ui/hud.gd")
const TouchScript = preload("res://scripts/ui/touch_controls.gd")
const PredictScript = preload("res://scripts/gameplay/ball_predict.gd")

enum State { PLAYING, GOAL, FINISHED }

var state: int = State.PLAYING
var score: Array[int] = [0, 0]
var time_left: float = 0.0
var players: Array = []
var human: Node = null
var online: bool = false
var is_client: bool = false
var net: Node = null
var team_size: int = 1

var field: FieldScript
var ball: BallScript
var player: PlayerScript
var rig: CameraRigScript
var hud: HudScript
var touch: TouchScript
var fx: FxScript
var sun: DirectionalLight3D
var rim_light: DirectionalLight3D
var env: Environment
var _goal_token: int = 0
var _zones: Array = []
var _stats: Dictionary = {"goals": 0, "assists": 0, "steals": 0, "skills": 0, "awakens": 0}
var _last_kick: Array = [{}, {}]
var _paused_layer: CanvasLayer = null
var _result_layer: CanvasLayer = null
var _was_awake_human: bool = false
var _pass_marker: MeshInstance3D = null
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
# Saque justo: quem NÃO saca fica na própria metade / fora do círculo até o primeiro toque.
var kick_team: int = 0
var _next_kick: int = 0
var _kick_wall: bool = false
var _kick_t: float = 0.0
var _wall_mesh: MeshInstance3D = null


func _ready() -> void:
	_rng.randomize()
	online = Game.mode == "online"
	is_client = online and Game.online_role == "client"
	_build_environment()
	field = FieldScript.new()
	add_child(field)

	ball = BallScript.new()
	ball.position = Vector3(0.0, Config.f("ball.reset_height"), 0.0)
	add_child(ball)
	ball.set_meta("last_team", -1)

	fx = FxScript.new()
	fx.online = online
	add_child(fx)
	var pmark: Node3D = (load("res://scripts/gameplay/pass_marker.gd") as GDScript).new()
	pmark.set("arena", self)
	add_child(pmark)
	var predict: Node3D = PredictScript.new()
	predict.set("arena", self)
	add_child(predict)

	hud = HudScript.new()
	add_child(hud)
	fx.awakening_cinematic_changed.connect(hud.set_cinematic)
	touch = TouchScript.new()
	add_child(touch)

	rig = CameraRigScript.new()
	add_child(rig)
	fx.rig = rig
	rig.touch = touch

	field.goal_scored.connect(_on_goal_scored)
	hud.pause_requested.connect(_toggle_pause)
	Game.quest_completed.connect(_on_quest_completed)

	if online:
		net = Net
		net.call("start_match", self)
	else:
		_build_offline_teams()

	_spawn_keepers()
	if human == null and not is_client:
		push_warning("Partida sem jogador humano")
	_finalize_setup()
	Config.apply_quality(Config.quality_level, get_viewport(), sun)
	_apply_env_quality()
	var gov: Node = (load("res://scripts/core/perf_governor.gd") as GDScript).new()
	add_child(gov)
	Sfx.music("match_theme")
	Sfx.crowd(true)
	_new_match()
	_prewarm_effects()


## Aquecimento de shaders/pipelines: a 1ª vez que cada efeito aparece o Vulkan compila o shader e a
## tela "engasga" (pior em celular). Aqui os tipos de efeito aparecem 1x atrás de uma tela preta
## curtinha, para o travamento acontecer antes da bola rolar.
func _prewarm_effects() -> void:
	if DisplayServer.get_name() == "headless" or fx == null:
		return
	var cover: CanvasLayer = CanvasLayer.new()
	cover.layer = 90
	var black: ColorRect = ColorRect.new()
	black.color = Color.BLACK
	black.set_anchors_preset(Control.PRESET_FULL_RECT)
	cover.add_child(black)
	add_child(cover)
	var at: Vector3 = Vector3(0.0, 1.2, 0.0)
	var cc: Color = Color(0.4, 0.7, 1.0, 0.9)
	fx.impact(self, at, cc, Vector3.RIGHT, 0.4, true)
	fx.pitch_cut(self, at, Vector3.RIGHT, 0.4)
	fx.ring(self, at, cc, 2.0, 0.3)
	for spr: String in ["glow", "star", "smoke"]:
		fx.burst(self, at, cc, 8, 2.0, 0.4, 0.3, spr)
	var sh: Shader = load("res://assets/shaders/omni_tiles.gdshader") as Shader
	if sh != null:
		var qm: QuadMesh = QuadMesh.new()
		qm.size = Vector2(0.5, 0.5)
		var sm: ShaderMaterial = ShaderMaterial.new()
		sm.shader = sh
		qm.material = sm
		var qi: MeshInstance3D = MeshInstance3D.new()
		qi.mesh = qm
		qi.position = at
		add_child(qi)
		get_tree().create_timer(0.5).timeout.connect(qi.queue_free)
	await get_tree().create_timer(0.35, true, false, true).timeout
	cover.queue_free()


func _finalize_setup() -> void:
	if human != null:
		player = human
		rig.player = human
		hud.bind_player(human)
		rig.side = float(human.get("cam_side"))
	rig.ball = ball
	if player != null:
		rig.snap()
	hud.set_team_names(Game.t("AZUL", "BLUE"), Game.t("VERMELHO", "RED"))


# ------------------------------------------------------------- jogadores
func spawn_player(char_id: String, team: int, index: int, kind: String, override: Dictionary = {}) -> Node:
	var p: PlayerScript = PlayerScript.new()
	add_child(p)
	p.ball = ball
	p.arena = self
	p.index = index
	var half_l: float = Config.f("field.length") / 2.0
	var s: float = 1.0 if team == 0 else -1.0
	p.attack_goal = Vector3(s * half_l, 0.0, 0.0)
	p.own_goal = Vector3(-s * half_l, 0.0, 0.0)
	var cdata: Dictionary = override if not override.is_empty() else Game.character(char_id)
	if kind == "human":
		cdata = Game.apply_custom(cdata)
	p.setup(cdata, team, kind == "human")
	p.cam_side = s if kind == "human" else 1.0
	match kind:
		"human":
			human = p
		"bot":
			var bot: BotScript = BotScript.new()
			bot.p = p
			bot.arena = self
			bot.difficulty = clampf(0.45 + 0.08 * float(team_size - 1), 0.35, 0.75)
			p.set("_speed_mult", float(p.get("_speed_mult")) * Config.f("ai.speed_mult"))
			p.add_child(bot)
			p.role = _role_for(index)
			bot.role = p.role
		"puppet":
			p.puppet = true
		"keeper":
			var kb: BotScript = BotScript.new()
			kb.p = p
			kb.arena = self
			kb.difficulty = 0.75
			kb.role = "keeper"
			p.add_child(kb)
			p.role = "keeper"
	p.ball_kicked.connect(_on_player_kick.bind(p))
	p.stole_ball.connect(_on_stole)
	p.skill_used.connect(_on_skill_used)
	players.append(p)
	return p


func keeper_data(team: int) -> Dictionary:
	var col: String = "#F2C94C" if team == 0 else "#B07CFF"
	return {"id": "gk_%d" % team, "name": "GK", "rarity": "raro", "base_id": null,
		"stats": {"chute": 50, "velocidade": 70, "aceleracao": 70, "drible": 40, "passe": 62, "defesa": 95, "fisico": 85, "visao": 80},
		"skills": [], "awakening": [],
		"visual": {"hair": "short", "hair_color": "#1A1A1A", "hair_accent": "", "eye_color": "#333333", "skin": "#EBC09A",
			"aura": col, "kit": {"id": "gk", "main": col, "sec": "#FFFFFF", "shorts": "#111111", "pattern": "plain", "team": "GK"}}}


## Um goleiro bot por time (depois do elenco, para manter os índices do online iguais).
func _spawn_keepers() -> void:
	for t: int in 2:
		if Game.mode == "training" and t == 0:
			continue
		var kind: String = "puppet" if is_client else "keeper"
		spawn_player("gk_%d" % t, t, 90 + t, kind, keeper_data(t))


func _role_for(index: int) -> String:
	if team_size <= 1:
		return "attacker"
	if index == 0:
		return "attacker"
	if team_size == 2:
		return "support"
	return ["attacker", "support", "defender", "support"][index % 4]


func _build_offline_teams() -> void:
	match Game.mode:
		"2v2":
			team_size = 2
		"4v4":
			team_size = 4
		_:
			team_size = 1
	var used: Array = [Game.selected_char]
	var base_ids: Array = []
	for cid: Variant in Game.char_order():
		if not Game.is_evolution(String(cid)) and not Game.is_admin_char(String(cid)):
			base_ids.append(String(cid))
	var human_id: String = Game.selected_char
	if Game.character(human_id).is_empty() or not Game.is_unlocked(human_id):
		human_id = "isagi"
	var team0: Array = [human_id]
	var count: int = team_size
	var training: bool = Game.mode == "training"
	if training:
		count = 1
	while team0.size() < count:
		var c: String = _pick(base_ids, used)
		team0.append(c)
	for i: int in range(team0.size()):
		spawn_player(String(team0[i]), 0, i, "human" if i == 0 else "bot")
	if not training:
		for i: int in range(count):
			spawn_player(_pick(base_ids, used), 1, i, "bot")


func _pick(pool: Array, used: Array) -> String:
	var choices: Array = pool.filter(func(c: Variant) -> bool: return not used.has(c))
	if choices.is_empty():
		choices = pool
	var c: String = String(choices[_rng.randi() % choices.size()])
	used.append(c)
	return c


func _kickoff_positions() -> void:
	var counts: Array[int] = [0, 0]
	for p: Node in players:
		if str(p.get("role")) != "keeper":
			counts[int(p.get("team"))] += 1
	for p: Node in players:
		var t: int = int(p.get("team"))
		if str(p.get("role")) == "keeper":
			var sk: float = 1.0 if t == 0 else -1.0
			(p as Node3D).global_position = Vector3(-sk * (Config.f("field.length") / 2.0 - 2.0), Config.f("player.body_height") / 2.0 + 0.05, 0.0)
			p.set("velocity", Vector3.ZERO)
			p.set("facing", Vector3(sk, 0.0, 0.0))
			continue
		var s: float = 1.0 if t == 0 else -1.0
		var i: int = int(p.get("index"))
		var x: float = -s * (Config.f("match.kickoff_player_x") * -1.0 + 4.0 * float(i))
		var z: float = 0.0
		if counts[t] > 1:
			z = (3.5 if i % 2 == 0 else -3.5) * (1.0 if i > 0 else 0.0)
		if bool(p.get("is_human")) and t == 0 and counts[t] == 1:
			x = Config.f("match.kickoff_player_x")
		(p as Node3D).global_position = Vector3(x, Config.f("player.body_height") / 2.0 + 0.05, z)
		p.set("velocity", Vector3.ZERO)
		p.set("facing", Vector3(s, 0.0, 0.0))


## Online (host): jogador desconectado vira bot.
func convert_to_bot(i: int) -> void:
	if i < 0 or i >= players.size():
		return
	var p: Node = players[i]
	var bot: BotScript = BotScript.new()
	bot.p = p
	bot.arena = self
	bot.difficulty = 0.6
	p.add_child(bot)
	p.role = _role_for(int(p.get("index")))
	bot.role = p.role
	p.set("controls_enabled", true)


## Replica apenas a apresentação; posição e velocidade da bola vêm dos snapshots.
func replicate_skill_impact(pos: Vector3, tint: Color, direction: Vector3, power: float) -> void:
	if online and not is_client and net != null:
		net.call("send_event", {"t": "skill_impact", "pos": pos, "tint": tint, "dir": direction.normalized(), "power": power})


## Online (cliente): reage aos eventos enviados pelo host.
func on_net_event(d: Dictionary) -> void:
	match String(d.get("t", "")):
		"skill_impact":
			fx.impact(self, d["pos"], d["tint"], d["dir"], d["power"], true)
		"goal":
			var sc: Array = d.get("score", [0, 0])
			score = [int(sc[0]), int(sc[1])]
			state = State.GOAL
			fx.call("cancel_cinematic")
			hud.set_score(score[0], score[1])
			hud.show_message(Game.t("GOOOL!", "GOAAAL!"), Color(1.0, 0.85, 0.25), Config.f("match.goal_celebration_s"))
			rig.shake(0.6)
			Sfx.play("goal_horn")
			Sfx.play("crowd_cheer", -2.0)
			fx.call("flash", Color(1, 1, 1), 0.5, 0.6)
			fx.call("burst", self, ball.global_position, Color(1.0, 0.85, 0.3), 60, 12.0, 0.9, 1.2, "star")
		"kickoff":
			state = State.PLAYING
			Sfx.play("whistle", -4.0)
		"awaken":
			for p: Node in players:
				if int(p.get("team")) == int(d.get("team", -1)) and int(p.get("index")) == int(d.get("idx", -1)):
					if not bool(p.get("awakened")):
						p.call("awaken", Config.f("awakening.duration_s"))
					else:
						p.call("show_awakening_aura")
					_present_awakening(p)
					break
		"end":
			var sc2: Array = d.get("score", [0, 0])
			score = [int(sc2[0]), int(sc2[1])]
			state = State.FINISHED
			fx.call("cancel_cinematic")
			var mine: int = int(human.get("team")) if human != null else 0
			var won: bool = score[mine] > score[1 - mine]
			var draw: bool = score[0] == score[1]
			var coins: int = int(Config.f("modes.win_coins")) if won else (int(Config.f("modes.draw_coins")) if draw else int(Config.f("modes.loss_coins")))
			var xp: int = int(Config.f("modes.win_xp")) if won else int(Config.f("modes.loss_xp"))
			Game.add_coins(coins)
			Game.xp += xp
			Game.save_game()
			Game.last_result = {"score": [score[mine], score[1 - mine]], "won": won, "draw": draw, "coins": coins, "xp": xp, "stats": {}, "mode": "online"}
			hud.set_time(0.0)
			hud.show_message(Game.t("FIM DE JOGO  %d x %d", "FULL TIME  %d x %d") % [score[0], score[1]], Color(1.0, 0.9, 0.4), 0.0)
			Sfx.play("whistle_long")
			get_tree().create_timer(2.2).timeout.connect(_show_results)


# ------------------------------------------------------------- ambiente
func _build_environment() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky: Sky = Sky.new()
	var sky_mat: ProceduralSkyMaterial = ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.009, 0.019, 0.044)
	sky_mat.sky_horizon_color = Color(0.13, 0.22, 0.34)
	sky_mat.ground_horizon_color = Color(0.12, 0.15, 0.3)
	sky_mat.ground_bottom_color = Color(0.03, 0.04, 0.1)
	sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.66
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.glow_intensity = 0.5
	env.glow_bloom = 0.1
	var we: WorldEnvironment = WorldEnvironment.new()
	we.environment = env
	add_child(we)
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.08
	env.adjustment_saturation = 1.04
	env.fog_enabled = true
	env.fog_light_color = Color(0.32, 0.4, 0.62)
	env.fog_density = 0.0016
	env.fog_sky_affect = 0.4

	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-58.0, -35.0, 0.0)
	sun.light_energy = 1.2
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 110.0
	sun.light_color = Color(1.0, 0.94, 0.84)
	sun.shadow_blur = 1.6
	add_child(sun)
	# luz de contorno fria vinda do lado oposto (recorte nos personagens)
	rim_light = DirectionalLight3D.new()
	var rim: DirectionalLight3D = rim_light
	rim.rotation_degrees = Vector3(-28.0, 145.0, 0.0)
	rim.light_energy = 0.30
	rim.light_color = Color(0.55, 0.7, 1.0)
	rim.shadow_enabled = false
	add_child(rim)
	# cenário (arquibancadas, placas e refletores) agora vive em field.gd


## Efeitos de pós-processamento conforme a qualidade (o jogo pode pesar mais no ALTO).
func _apply_env_quality() -> void:
	if env == null:
		return
	if field != null:
		field.apply_quality(Config.quality_level)
	var high: bool = Config.quality_level >= 2
	var mid: bool = Config.quality_level >= 1
	if rim_light != null:
		rim_light.visible = mid   # Baixo: 1 luz direcional só (menos custo por pixel)
	env.glow_enabled = mid
	env.glow_intensity = 0.7 if high else 0.5
	env.glow_bloom = 0.18 if high else 0.08
	env.glow_hdr_threshold = 0.9
	env.ssao_enabled = high and ProjectSettings.get_setting_with_override("rendering/renderer/rendering_method") == "forward_plus"
	env.ssao_radius = 1.6
	env.ssao_intensity = 2.0
	env.ssil_enabled = false
	env.fog_enabled = mid
	if sun != null:
		if high:
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
		else:
			# Médio/Baixo: 1 passe de sombra só (cada split redesenha todos os jogadores de novo)
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL


## Chamado pelo governador de FPS quando o aparelho não aguenta o nível atual.
func set_quality_runtime(level: int) -> void:
	Config.apply_quality(level, get_viewport(), sun)
	_apply_env_quality()


func _build_floodlights() -> void:
	var half_l: float = Config.f("field.length") / 2.0 + Config.f("field.goal_depth") + 6.0
	var half_w: float = Config.f("field.width") / 2.0 + 6.0
	var pole_mat: StandardMaterial3D = StandardMaterial3D.new()
	pole_mat.albedo_color = Color(0.2, 0.22, 0.3)
	var lamp_mat: StandardMaterial3D = StandardMaterial3D.new()
	lamp_mat.albedo_color = Color(1.0, 0.97, 0.85)
	lamp_mat.emission_enabled = true
	lamp_mat.emission = Color(1.0, 0.95, 0.8)
	lamp_mat.emission_energy_multiplier = 4.0
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			var pole: MeshInstance3D = MeshInstance3D.new()
			var cyl: CylinderMesh = CylinderMesh.new()
			cyl.top_radius = 0.3
			cyl.bottom_radius = 0.4
			cyl.height = 22.0
			pole.mesh = cyl
			pole.material_override = pole_mat
			pole.position = Vector3(sx * half_l, 11.0, sz * half_w)
			add_child(pole)
			var lamp: MeshInstance3D = MeshInstance3D.new()
			var box: BoxMesh = BoxMesh.new()
			box.size = Vector3(3.2, 1.6, 0.4)
			lamp.mesh = box
			lamp.material_override = lamp_mat
			add_child(lamp)
			lamp.look_at_from_position(Vector3(sx * half_l, 22.4, sz * half_w), Vector3.ZERO, Vector3.UP)


## Arquibancadas simples (blocos inclinados com textura de halftone) ao redor da arena.
func _build_stands() -> void:
	var half_l: float = Config.f("field.length") / 2.0 + Config.f("field.goal_depth") + 4.0
	var half_w: float = Config.f("field.width") / 2.0 + 4.0
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(0.1, 0.13, 0.28)
	var tex_path: String = "res://assets/textures/ui/halftone.png"
	if ResourceLoader.exists(tex_path):
		mat.albedo_texture = load(tex_path)
		mat.uv1_scale = Vector3(14.0, 3.0, 1.0)
		mat.albedo_color = Color(0.55, 0.65, 1.0)
	for sz: float in [-1.0, 1.0]:
		var mi: MeshInstance3D = MeshInstance3D.new()
		var box: BoxMesh = BoxMesh.new()
		box.size = Vector3(Config.f("field.length") + 24.0, 9.0, 3.0)
		mi.mesh = box
		mi.material_override = mat
		mi.position = Vector3(0.0, 4.0, sz * (half_w + 6.0))
		mi.rotation_degrees = Vector3(-sz * 24.0, 0.0, 0.0)
		add_child(mi)
	for sx: float in [-1.0, 1.0]:
		var mi2: MeshInstance3D = MeshInstance3D.new()
		var box2: BoxMesh = BoxMesh.new()
		box2.size = Vector3(3.0, 9.0, Config.f("field.width") + 24.0)
		mi2.mesh = box2
		mi2.material_override = mat
		mi2.position = Vector3(sx * (half_l + 6.0), 4.0, 0.0)
		mi2.rotation_degrees = Vector3(0.0, 0.0, sx * 24.0)
		add_child(mi2)


# ----------------------------------------------------------------- partida
func _new_match() -> void:
	fx.call("cancel_cinematic")
	_was_awake_human = false
	Sfx.music("match_theme")
	_goal_token += 1
	Engine.time_scale = 1.0
	score = [0, 0]
	_stats = {"goals": 0, "assists": 0, "steals": 0, "skills": 0, "awakens": 0}
	match Game.mode:
		"training":
			time_left = 3600.0
		"4v4":
			time_left = Config.f("modes.match_4v4_s")
		_:
			time_left = Config.f("modes.match_2v2_s") if Game.mode == "2v2" else Config.f("match.duration_s")
	hud.set_score(0, 0)
	hud.set_time(time_left)
	_kickoff()
	hud.show_message(Game.t("COMEÇOU!", "KICK OFF!"), Color(0.6, 0.9, 1.0), 1.2)
	Sfx.play("whistle")


func _kickoff() -> void:
	ball.reset_to(Vector3(0.0, Config.f("ball.reset_height"), 0.0))
	ball.set_meta("last_team", -1)
	_kickoff_positions()
	for p: Node in players:
		p.set("controls_enabled", not is_client or p == human)
		p.set("stun_t", 0.0)
	kick_team = _next_kick
	_kick_wall = Game.mode != "training"   # treino não tem barreira
	_kick_t = 0.0
	_ensure_wall()
	state = State.PLAYING
	if player != null:
		rig.snap()


func _ensure_wall() -> void:
	if _wall_mesh != null:
		return
	_wall_mesh = MeshInstance3D.new()
	var q: QuadMesh = QuadMesh.new()
	q.size = Vector2(Config.f("field.width") + 2.0, 6.0)
	_wall_mesh.mesh = q
	var wm: StandardMaterial3D = StandardMaterial3D.new()
	wm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	wm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	wm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	wm.cull_mode = BaseMaterial3D.CULL_DISABLED
	wm.albedo_color = Color(0.4, 0.85, 1.0, 0.0)
	_wall_mesh.material_override = wm
	_wall_mesh.rotation.y = PI / 2.0
	_wall_mesh.position = Vector3(0.0, 3.0, 0.0)
	_wall_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_wall_mesh.visible = false
	add_child(_wall_mesh)


## Parede invisível do saque: vale nos dois sentidos (jogador ↔ adversário).
func _physics_process(delta: float) -> void:
	if not _kick_wall or is_client:
		if _wall_mesh != null:
			_wall_mesh.visible = false
		return
	if state != State.PLAYING:
		return
	_kick_t += delta
	# (0,3 s de carência: o transform da bola só sincroniza após o reset_to do servidor de física)
	if (_kick_t > 0.3 and ball.global_position.distance_to(Vector3(0.0, ball.global_position.y, 0.0)) > 0.9) or _kick_t > 9.0:
		_kick_wall = false
		if _wall_mesh != null:
			_wall_mesh.visible = false
		return
	var radius: float = Config.f("field.center_circle_radius") + 0.3
	for p: Node in players:
		if int(p.get("team")) == kick_team or str(p.get("role")) == "keeper":
			continue
		var n3: Node3D = p as Node3D
		var own: float = -1.0 if int(p.get("team")) == 0 else 1.0
		var pos: Vector3 = n3.global_position
		var changed: bool = false
		if pos.x * own < 0.7:
			pos.x = own * 0.7
			changed = true
		var flat: Vector2 = Vector2(pos.x, pos.z)
		if flat.length() < radius:
			var dir: Vector2 = flat.normalized() if flat.length() > 0.05 else Vector2(own, 0.0)
			if dir.x * own < 0.0:
				dir.x = own * 0.1
				dir = dir.normalized()
			flat = dir * radius
			pos.x = flat.x
			pos.z = flat.y
			changed = true
		if changed:
			n3.global_position = pos
			var vel: Vector3 = p.get("velocity")
			if vel.x * own < 0.0:
				vel.x = 0.0
			p.set("velocity", vel)
	if _wall_mesh != null:
		_wall_mesh.visible = true
		var wm2: StandardMaterial3D = _wall_mesh.material_override as StandardMaterial3D
		wm2.albedo_color.a = 0.10 + 0.06 * sin(_kick_t * 5.0)


func _process(delta: float) -> void:
	if player != null:
		hud.update_bars(player.stamina_ratio(), player.charge, player.charging)
	_update_zones(delta)
	_update_pass_marker(delta)
	_update_music_state()

	if Input.is_action_just_pressed("toggle_quality"):
		var next: int = (Config.quality_level + 1) % 3
		Config.apply_quality(next, get_viewport(), sun)
		_apply_env_quality()
		hud.show_message(["QUALIDADE: BAIXA", "QUALIDADE: MÉDIA", "QUALIDADE: ALTA"][next], Color.WHITE, 1.0)
	if Input.is_action_just_pressed("pause") and state != State.FINISHED:
		_toggle_pause()

	match state:
		State.PLAYING:
			if not is_client:
				time_left -= delta
			hud.set_time(time_left)
			if Input.is_action_just_pressed("reset_ball") and not online:
				ball.reset_to(Vector3(0.0, Config.f("ball.reset_height"), 0.0))
				ball.set_meta("last_team", -1)
			if Game.mode == "training" and Input.is_action_just_pressed("awaken_test") and human != null:
				human.set("flow", Config.f("flow.max"))
			if time_left <= 0.0 and not is_client:
				_finish_match()
		State.FINISHED:
			if Input.is_action_just_pressed("reset_ball") and not online and _result_layer == null:
				_new_match()
		_:
			pass


# --------------------------------------------------------------- Despertar
## Chamado pelo jogador quando a barra de Fluxo está cheia e ele ativa o Despertar.
func start_awakening(p: Node) -> void:
	_awaken(p)


func _awaken(p: Node) -> void:
	if p.get("awake_ids").is_empty() or bool(p.get("awakened")):
		return
	p.call("awaken", Config.f("awakening.duration_s"))
	_present_awakening(p)
	if p == human:
		Game.report_event("awaken", String(p.get("char_id")))
		_stats["awakens"] = int(_stats["awakens"]) + 1
	if net != null:
		net.call("send_event", {"t": "awaken", "team": p.get("team"), "idx": p.get("index")})


func _present_awakening(p: Node) -> void:
	var col: Color = p.call("_aura_color")
	if p == human:
		fx.call("cinematic", p, String(p.get("display_name")), "", "", col, "awaken")
	else:
		fx.call("signature", p, fx.call("profile_of", p), 0.9, false, true)
		Sfx.play("awaken", -8.0)


func on_flow_full(p: Node) -> void:
	if p == human:
		Sfx.play("buff")
		fx.call("ring", self, (p as Node3D).global_position, Color(1.0, 0.85, 0.3), 5.0, 0.6)


func on_skill(p: Node, _sk: Dictionary) -> void:
	if p == human:
		rig.shake(0.1)
		_stats["skills"] = int(_stats["skills"]) + 1


# ------------------------------------------------------------------ zonas
func add_zone(pos: Vector3, radius: float, duration: float, slow: float, team: int, color: Color) -> void:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var q: QuadMesh = QuadMesh.new()
	q.size = Vector2(radius * 2.0, radius * 2.0)
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_texture = fx.call("tex", "vfx/ring.png")
	mat.albedo_color = Color(color.r, color.g, color.b, 0.7)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	q.material = mat
	mi.mesh = q
	mi.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	mi.position = Vector3(pos.x, 0.1, pos.z)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	_zones.append({"pos": pos, "r": radius, "t": duration, "slow": slow, "team": team, "node": mi})


func _update_zones(delta: float) -> void:
	for z: Dictionary in _zones.duplicate():
		z["t"] = float(z["t"]) - delta
		(z["node"] as Node3D).rotation.z += delta * 0.8
		if float(z["t"]) <= 0.0:
			(z["node"] as Node).queue_free()
			_zones.erase(z)


func zone_factor(p: Node) -> float:
	var f: float = 1.0
	for z: Dictionary in _zones:
		if int(z["team"]) == int(p.get("team")):
			continue
		var d: Vector3 = (p as Node3D).global_position - (z["pos"] as Vector3)
		d.y = 0.0
		if d.length() < float(z["r"]):
			f = minf(f, float(z["slow"]))
	return f


# ----------------------------------------------------------------- passes
## Escolhe o parceiro do passe. Mirando (câmera/movimento) num parceiro, o passe vai nele;
## sem mira, escolhe um parceiro aberto de forma ponderada (passe equilibrado).
func choose_mate(p: Node) -> Dictionary:
	var pos: Vector3 = (p as Node3D).global_position
	var s: float = float(p.get("side"))
	var aims: Array = []
	var ia: Vector3 = p.get("in_aim")
	var iw: Vector3 = p.get("in_wish")
	if ia.length() > 0.1:
		aims.append(ia.normalized())
	if iw.length() > 0.3:
		aims.append(iw.normalized())
	if aims.is_empty():
		aims.append((p.get("facing") as Vector3).normalized())
	var aimed_best: Node = null
	var aimed_score: float = -1.0e9
	var pool: Array = []
	var weights: Array = []
	for n: Node in players:
		if n == p or int(n.get("team")) != int(p.get("team")) or str(n.get("role")) == "keeper":
			continue
		var d: Vector3 = (n as Node3D).global_position - pos
		d.y = 0.0
		var dist: float = d.length()
		if dist < 2.5 or dist > 38.0:
			continue
		var best_ang: float = 180.0
		for a: Variant in aims:
			best_ang = minf(best_ang, rad_to_deg((a as Vector3).angle_to(d)))
		if best_ang < 24.0:
			var sc: float = -best_ang - dist * 0.05
			if sc > aimed_score:
				aimed_score = sc
				aimed_best = n
		var opp_d: float = 10.0
		for o: Node in players:
			if int(o.get("team")) != int(p.get("team")):
				opp_d = minf(opp_d, (o as Node3D).global_position.distance_to((n as Node3D).global_position))
		var w: float = clampf(opp_d, 1.5, 10.0) / 10.0 + (0.35 if d.x * s > 0.0 else 0.0) + (0.3 if dist < 22.0 else 0.0)
		pool.append(n)
		weights.append(w)
	if aimed_best != null:
		return {"mate": aimed_best, "aimed": true}
	if pool.is_empty():
		return {"mate": null, "aimed": false}
	var total: float = 0.0
	for w2: Variant in weights:
		total += float(w2)
	var r: float = _rng.randf() * total
	for i: int in range(pool.size()):
		r -= float(weights[i])
		if r <= 0.0:
			return {"mate": pool[i], "aimed": false}
	return {"mate": pool[0], "aimed": false}


func best_pass_mate(p: Node) -> Node:
	return choose_mate(p).get("mate") as Node


func best_pass_target(p: Node) -> Variant:
	var mate: Node = best_pass_mate(p)
	if mate == null:
		return null
	var m3: Node3D = mate as Node3D
	return m3.global_position + Vector3(m3.get("velocity")) * 0.45


## Troca a música quando o jogador desperta (e volta ao fim do Despertar).
func _update_music_state() -> void:
	if human == null or state == State.FINISHED:
		return
	var aw: bool = bool(human.get("awakened"))
	if aw != _was_awake_human:
		_was_awake_human = aw
		Sfx.music("awaken_theme" if aw else "match_theme")


## Marcador sobre o parceiro mirado (só mostra quando há mira num parceiro).
func _update_pass_marker(_delta: float) -> void:
	if _pass_marker == null:
		_pass_marker = MeshInstance3D.new()
		var cm: CylinderMesh = CylinderMesh.new()
		cm.top_radius = 0.3
		cm.bottom_radius = 0.0
		cm.height = 0.5
		cm.radial_segments = 4
		var mm: StandardMaterial3D = StandardMaterial3D.new()
		mm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mm.albedo_color = Color(0.4, 0.95, 1.0)
		mm.no_depth_test = true
		_pass_marker.mesh = cm
		_pass_marker.material_override = mm
		_pass_marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_pass_marker)
	_pass_marker.visible = false
	if human == null or state != State.PLAYING:
		return
	var info: Dictionary = choose_mate(human)
	if bool(info.get("aimed", false)) and info.get("mate") != null:
		var t3: Node3D = info["mate"] as Node3D
		_pass_marker.visible = true
		_pass_marker.global_position = t3.global_position + Vector3(0.0, 2.9 + sin(Time.get_ticks_msec() * 0.008) * 0.12, 0.0)
		_pass_marker.rotation.y += 0.08


# ------------------------------------------------------------ eventos
func _on_player_kick(_kind: String, _power: float, p: Node) -> void:
	var t: int = int(p.get("team"))
	var prev: Dictionary = _last_kick[t]
	_last_kick[t] = {"idx": p.get("index"), "prev_idx": prev.get("idx", -1), "time": Time.get_ticks_msec(), "prev_time": prev.get("time", 0)}
	if _kind == "skill":
		return # O executor já toca o som específico do chute ou passe.
	var shot_max: float = Config.f("kick.max_power") * Config.f("kick.normal_mult")
	if _kind == "shot" and _power > shot_max * 0.8:
		rig.shake(0.15)
	var snd: String = "kick_light"
	if _kind == "shot":
		snd = "kick_strong" if _power > shot_max * 0.7 else "kick_medium"
	elif _kind == "pass" or _kind == "lob":
		snd = "pass"
		if p == human:
			p.call("add_flow", Config.f("flow.per_pass"))
	Sfx.play(snd, -3.0 if p != human else 0.0)


func _on_stole(p: Node) -> void:
	Sfx.play("tackle", -2.0)
	if p == human:
		_stats["steals"] = int(_stats["steals"]) + 1
		Game.report_event("steal", String(p.get("char_id")))
		p.call("add_flow", Config.f("flow.per_steal"))
		hud.toast(Game.t("Bola roubada!", "Steal!"), Color(0.5, 1.0, 0.7))


func _on_skill_used(p: Node, sid: String) -> void:
	if p == human:
		Game.report_event("skill_use:" + sid, String(p.get("char_id")))


func _on_quest_completed(q: Dictionary) -> void:
	var unlock: String = String(q.get("unlock", ""))
	hud.toast(Game.t("MISSÃO COMPLETA! Desbloqueou: ", "QUEST COMPLETE! Unlocked: ") + Game.skill_name(unlock), Color(1.0, 0.9, 0.3))
	Sfx.play("unlock")
	Game.save_game()


func _on_goal_scored(scoring_team: int) -> void:
	if state != State.PLAYING or is_client:
		return
	state = State.GOAL
	fx.call("cancel_cinematic")
	_next_kick = 1 - scoring_team
	score[scoring_team] += 1
	hud.set_score(score[0], score[1])
	hud.show_message(Game.t("GOOOL!", "GOAAAL!"), Color(1.0, 0.85, 0.25), Config.f("match.goal_celebration_s"))
	rig.shake(0.6)
	Sfx.play("goal_horn")
	Sfx.play("crowd_cheer", -2.0)
	Sfx.play("net")
	fx.call("flash", Color(1, 1, 1), 0.5, 0.6)
	fx.call("burst", self, ball.global_position, Color(1.0, 0.85, 0.3), 60, 12.0, 0.9, 1.2, "star")
	field.call("celebrate")
	# confete colorido sobre o gol
	for cc: Color in [Color(1.0, 0.3, 0.7), Color(0.3, 0.9, 1.0), Color(1.0, 0.9, 0.3), Color(0.5, 1.0, 0.5)]:
		fx.call("burst", self, ball.global_position + Vector3(0.0, 3.0, 0.0), cc, 28, 9.0, 0.5, 1.6, "star")
	var scorer_team: int = int(ball.get_meta("last_team", -1))
	var scorer_char: String = String(ball.get_meta("last_char", ""))
	var scorer_idx: int = int(ball.get_meta("last_player", -1))
	if human != null and scoring_team == int(human.get("team")):
		var mine: bool = scorer_team == scoring_team and scorer_idx == int(human.get("index"))
		if mine:
			_stats["goals"] = int(_stats["goals"]) + 1
			var cid: String = String(human.get("char_id"))
			Game.report_event("goal", cid)
			human.call("add_flow", Config.f("flow.per_goal"))
			var sk: String = String(ball.get_meta("last_skill", ""))
			if sk != "":
				Game.report_event("skill_goal:" + sk, cid)
				pass
			if bool(ball.get_meta("last_awake", false)):
				Game.report_event("awaken_goal", cid)
			Game.add_coins(int(Config.f("modes.goal_coins")))
		elif scorer_team == scoring_team and scorer_char != "":
			var lk: Dictionary = _last_kick[scoring_team]
			if int(lk.get("prev_idx", -1)) == int(human.get("index")) and Time.get_ticks_msec() - int(lk.get("prev_time", 0)) < 8000:
				_stats["assists"] = int(_stats["assists"]) + 1
				Game.report_event("assist", String(human.get("char_id")))
				hud.toast(Game.t("Assistência!", "Assist!"), Color(0.6, 0.9, 1.0))
	if net != null:
		net.call("send_event", {"t": "goal", "team": scoring_team, "score": score})
	_goal_sequence()


func _goal_sequence() -> void:
	_goal_token += 1
	var token: int = _goal_token
	if not online:
		Engine.time_scale = Config.f("match.goal_slowmo_scale")
	await get_tree().create_timer(Config.f("match.goal_slowmo_s"), true, false, true).timeout
	if token != _goal_token:
		return
	Engine.time_scale = 1.0
	await get_tree().create_timer(Config.f("match.goal_celebration_s") - Config.f("match.goal_slowmo_s"), true, false, true).timeout
	if token != _goal_token:
		return
	if time_left <= 0.0:
		_finish_match()
	else:
		_kickoff()
		if net != null:
			net.call("send_event", {"t": "kickoff"})
		Sfx.play("whistle", -4.0)


func _finish_match() -> void:
	if state == State.FINISHED:
		return
	state = State.FINISHED
	fx.call("cancel_cinematic")
	for p: Node in players:
		p.set("controls_enabled", false)
	hud.set_time(0.0)
	Sfx.play("whistle_long")
	Sfx.crowd(false)
	var my: int = score[0]
	var other: int = score[1]
	var won: bool = my > other
	var draw: bool = my == other
	var coins: int = int(Config.f("modes.win_coins")) if won else (int(Config.f("modes.draw_coins")) if draw else int(Config.f("modes.loss_coins")))
	var xp: int = int(Config.f("modes.win_xp")) if won else int(Config.f("modes.loss_xp"))
	if Game.mode == "training":
		coins = 0
		xp = 20
	if won and Game.mode != "training" and human != null:
		Game.report_event("win", String(human.get("char_id")))
	Game.add_coins(coins)
	Game.xp += xp
	Game.save_game()
	Game.last_result = {"score": score.duplicate(), "won": won, "draw": draw, "coins": coins, "xp": xp, "stats": _stats.duplicate(), "mode": Game.mode}
	if human != null and Game.mode != "training":
		Game.record_match(Game.last_result, String(human.get("char_id")), float(Config.f("modes.match_4v4_s") if team_size >= 4 else Config.f("modes.match_2v2_s")) - maxf(time_left, 0.0))
		Game.save_game()
	hud.show_message(Game.t("FIM DE JOGO  %d x %d", "FULL TIME  %d x %d") % [score[0], score[1]], Color(1.0, 0.9, 0.4), 0.0)
	if net != null:
		net.call("send_event", {"t": "end", "score": score})
		net.call("report_result", score)
	get_tree().create_timer(2.2).timeout.connect(_show_results)


func _show_results() -> void:
	if _result_layer != null:
		return
	Sfx.music("victory_theme" if bool(Game.last_result.get("won", false)) else "menu_theme")
	_result_layer = (load("res://scripts/ui/results_overlay.gd") as GDScript).new()
	add_child(_result_layer)
	_result_layer.call("show_result", self)


# ------------------------------------------------------------------- pausa
func _notification(what: int) -> void:
	# Pausa sozinho ao sair do app (QOL): só offline, em jogo.
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and not online and state == State.PLAYING \
			and bool(Game.settings.get("auto_pause", true)) and not get_tree().paused:
		_toggle_pause()


func _toggle_pause() -> void:
	if online or state == State.FINISHED:
		return
	if _paused_layer != null:
		_paused_layer.queue_free()
		_paused_layer = null
		get_tree().paused = false
		return
	get_tree().paused = true
	_paused_layer = (load("res://scripts/ui/pause_overlay.gd") as GDScript).new()
	_paused_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_paused_layer)
	_paused_layer.connect("resume", _toggle_pause)
	_paused_layer.connect("leave", _leave_match)


func _leave_match() -> void:
	get_tree().paused = false
	Engine.time_scale = 1.0
	fx.call("clear_all")
	Sfx.crowd(false)
	if net != null:
		net.call("stop")
	Game.save_game()
	get_tree().change_scene_to_file("res://scenes/menu/Main.tscn")


func leave_to_menu() -> void:
	_leave_match()


func rematch() -> void:
	if _result_layer != null:
		_result_layer.queue_free()
		_result_layer = null
	Sfx.crowd(true)
	_new_match()
