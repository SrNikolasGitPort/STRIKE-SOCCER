extends Node3D
## Campo de futebol 3D 100% procedural (sem assets externos):
## gramado listrado, linhas, traves, paredes invisíveis (arena fechada) e
## sensores de gol. Time 0 ataca o gol em +X; time 1 ataca o gol em -X.

signal goal_scored(scoring_team: int)

const TURF = preload("res://assets/shaders/stadium_turf.gdshader")
const TURF_SURFACE = preload("res://assets/textures/field/turf_surface.png")
const POST_COLOR: Color = Color(0.97, 0.97, 0.97)
const OUTSIDE_COLOR: Color = Color(0.07, 0.09, 0.16)
const NET_COLOR: Color = Color(0.8, 0.88, 0.95)

var length: float
var width: float
var goal_w: float
var goal_h: float
var goal_d: float
var wall_h: float
var wall_t: float
var line_t: float
var post_t: float
var ball_radius: float
var _turf: ShaderMaterial


func _ready() -> void:
	length = Config.f("field.length")
	width = Config.f("field.width")
	goal_w = Config.f("field.goal_width")
	goal_h = Config.f("field.goal_height")
	goal_d = Config.f("field.goal_depth")
	wall_h = Config.f("field.wall_height")
	wall_t = Config.f("field.wall_thickness")
	line_t = Config.f("field.line_thickness")
	post_t = Config.f("field.post_thickness")
	ball_radius = Config.f("ball.radius")
	_build_ground()
	_build_goals()
	_build_walls()
	_build_goal_sensors()
	_build_scenery()


# ---------------------------------------------------------------- materiais

func _mat(color: Color, rough: float = 1.0, emission: float = 0.0) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	if color.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = emission
	return m


func _box(parent: Node, pos: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


## Agrupa caixas estáticas de mesmo material em uma única chamada de desenho.
func _batch_boxes(transforms: Array[Transform3D], mat: Material, colors: Array[Color] = []) -> void:
	var batch: MultiMesh = MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = not colors.is_empty()
	batch.mesh = BoxMesh.new()
	batch.instance_count = transforms.size()
	for i: int in range(transforms.size()):
		batch.set_instance_transform(i, transforms[i])
		if batch.use_colors:
			batch.set_instance_color(i, colors[i])
	var instance: MultiMeshInstance3D = MultiMeshInstance3D.new()
	instance.multimesh = batch
	instance.material_override = mat
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(instance)


func _box_transform(pos: Vector3, size: Vector3) -> Transform3D:
	return Transform3D(Basis.IDENTITY.scaled(size), pos)


func _collider(pos: Vector3, size: Vector3) -> void:
	var body: StaticBody3D = StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var shape: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	body.position = pos
	add_child(body)


# ------------------------------------------------------------------- campo

func _build_ground() -> void:
	var total_x: float = length + 2.0 * (goal_d + wall_t)
	var total_z: float = width + 2.0 * wall_t

	# Piso físico + visual do gramado.
	_collider(Vector3(0.0, -0.5, 0.0), Vector3(total_x, 1.0, total_z))
	_turf = ShaderMaterial.new()
	_turf.shader = TURF
	_turf.set_shader_parameter("turf_surface", TURF_SURFACE)
	_turf.set_shader_parameter("pitch_half", Vector2(length, width) * 0.5)
	_turf.set_shader_parameter("penalty_area", Vector2(Config.f("field.penalty_area_length"), Config.f("field.penalty_area_width")))
	_turf.set_shader_parameter("goal_area_width", goal_w + 4.0)
	_turf.set_shader_parameter("stripe_width", length / maxf(Config.f("field.stripe_count"), 1.0))
	_turf.set_shader_parameter("center_radius", Config.f("field.center_circle_radius"))
	_turf.set_shader_parameter("line_width", line_t)
	_box(self, Vector3(0.0, -0.05, 0.0), Vector3(total_x, 0.1, total_z), _turf)

	# Chão escuro ao redor do estádio.
	_box(self, Vector3(0.0, -0.3, 0.0), Vector3(total_x + 120.0, 0.1, total_z + 120.0), _mat(OUTSIDE_COLOR))


var _crowd: Node3D = null
var _cheer: float = 0.0
var _cheer_t: float = 0.0


## Torcida pula (gol!). Decai sozinha.
func celebrate() -> void:
	_cheer = 1.0


func _process(delta: float) -> void:
	if _crowd == null:
		return
	_cheer = maxf(_cheer - delta / 4.0, 0.0)
	_cheer_t += delta * (6.0 + 6.0 * _cheer)
	var amp: float = 0.03 + 0.28 * _cheer
	_crowd.position.y = absf(sin(_cheer_t)) * amp


## O preset baixo mantém as marcas, mas sem perturbar a normal da superfície.
func apply_quality(level: int) -> void:
	_turf.set_shader_parameter("relief", [0.0, 0.25, 0.48][clampi(level, 0, 2)])


# -------------------------------------------------------------------- gols

func _build_goals() -> void:
	var half_l: float = length / 2.0
	var half_gw: float = goal_w / 2.0
	var post_mat: StandardMaterial3D = _mat(POST_COLOR, 0.4)
	var net_bars: Array[Transform3D] = []
	for side: float in [-1.0, 1.0]:
		var front_x: float = side * half_l
		var back_x: float = side * (half_l + goal_d)
		# Traves frontais e travessão (com colisão para a bola bater).
		for z: float in [-half_gw, half_gw]:
			_box(self, Vector3(front_x, goal_h / 2.0, z), Vector3(post_t, goal_h, post_t), post_mat)
			_collider(Vector3(front_x, goal_h / 2.0, z), Vector3(post_t, goal_h, post_t))
			_box(self, Vector3(back_x, goal_h / 2.0, z), Vector3(post_t, goal_h, post_t), post_mat)
		_box(self, Vector3(front_x, goal_h, 0.0), Vector3(post_t, post_t, goal_w + post_t), post_mat)
		_collider(Vector3(front_x, goal_h - post_t / 2.0, 0.0), Vector3(post_t, post_t, goal_w + post_t))
		_box(self, Vector3(back_x, goal_h, 0.0), Vector3(post_t, post_t, goal_w + post_t), post_mat)
		for z: float in [-half_gw, half_gw]:
			_box(self, Vector3((front_x + back_x) / 2.0, goal_h, z), Vector3(goal_d, post_t, post_t), post_mat)
		# Fios deixam a bola visível na rede sem planos translúcidos sobrepostos.
		var thread: float = 0.025
		var columns: int = maxi(int(ceil(goal_w / 0.5)), 1)
		var rows: int = maxi(int(ceil(goal_h / 0.5)), 1)
		var depth_columns: int = maxi(int(ceil(goal_d / 0.5)), 1)
		for i: int in range(columns + 1):
			var z: float = lerpf(-half_gw, half_gw, float(i) / float(columns))
			net_bars.append(_box_transform(Vector3(back_x, goal_h / 2.0, z), Vector3(thread, goal_h, thread)))
			net_bars.append(_box_transform(Vector3((front_x + back_x) / 2.0, goal_h, z), Vector3(goal_d, thread, thread)))
		for i: int in range(rows + 1):
			var y: float = goal_h * float(i) / float(rows)
			net_bars.append(_box_transform(Vector3(back_x, y, 0.0), Vector3(thread, thread, goal_w)))
			for z: float in [-half_gw, half_gw]:
				net_bars.append(_box_transform(Vector3((front_x + back_x) / 2.0, y, z), Vector3(goal_d, thread, thread)))
		for i: int in range(depth_columns + 1):
			var x: float = lerpf(front_x, back_x, float(i) / float(depth_columns))
			net_bars.append(_box_transform(Vector3(x, goal_h, 0.0), Vector3(thread, thread, goal_w)))
			for z: float in [-half_gw, half_gw]:
				net_bars.append(_box_transform(Vector3(x, goal_h / 2.0, z), Vector3(thread, goal_h, thread)))
	_batch_boxes(net_bars, _mat(NET_COLOR, 0.8))


# ---------------------------------------------------------------- paredes

## Arena fechada: a bola nunca sai (configurável por modo no futuro).
func _build_walls() -> void:
	var half_l: float = length / 2.0
	var half_w: float = width / 2.0
	var total_x: float = length + 2.0 * (goal_d + wall_t)
	var total_z: float = width + 2.0 * wall_t
	# Laterais.
	for z: float in [-1.0, 1.0]:
		_collider(Vector3(0.0, wall_h / 2.0, z * (half_w + wall_t / 2.0)), Vector3(total_x, wall_h, wall_t))
	# Linhas de fundo (dos dois lados do gol) incluindo a lateral do gol.
	var seg_len: float = half_w - goal_w / 2.0
	var seg_depth: float = goal_d + wall_t
	for x: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			var cx: float = x * (half_l + seg_depth / 2.0)
			var cz: float = z * (goal_w / 2.0 + seg_len / 2.0)
			_collider(Vector3(cx, wall_h / 2.0, cz), Vector3(seg_depth, wall_h, seg_len))
		# Fundo do gol e "tampa" acima do travessão.
		_collider(Vector3(x * (half_l + goal_d + wall_t / 2.0), wall_h / 2.0, 0.0), Vector3(wall_t, wall_h, goal_w))
		_collider(Vector3(x * (half_l + goal_d / 2.0), goal_h + (wall_h - goal_h) / 2.0, 0.0), Vector3(goal_d, wall_h - goal_h, goal_w))
	# Teto invisível.
	_collider(Vector3(0.0, wall_h + wall_t / 2.0, 0.0), Vector3(total_x, wall_t, total_z))


# ---------------------------------------------------------------- sensores

func _build_goal_sensors() -> void:
	var half_l: float = length / 2.0
	var depth: float = goal_d - 2.0 * ball_radius
	for side: float in [-1.0, 1.0]:
		var area: Area3D = Area3D.new()
		area.collision_layer = 0
		area.collision_mask = 4
		area.monitoring = true
		var shape: CollisionShape3D = CollisionShape3D.new()
		var box: BoxShape3D = BoxShape3D.new()
		box.size = Vector3(depth, goal_h, goal_w)
		shape.shape = box
		area.add_child(shape)
		area.position = Vector3(side * (half_l + 2.0 * ball_radius + depth / 2.0), goal_h / 2.0, 0.0)
		# Bola em +X marca para o time 0; em -X marca para o time 1.
		var scoring_team: int = 0 if side > 0.0 else 1
		area.body_entered.connect(_on_goal_body_entered.bind(scoring_team))
		add_child(area)


func _on_goal_body_entered(body: Node3D, scoring_team: int) -> void:
	if body.is_in_group("ball"):
		goal_scored.emit(scoring_team)


# ----------------------------------------------------------------- cenário

func _build_scenery() -> void:
	var half_l: float = length / 2.0
	var half_w: float = width / 2.0
	var out_x: float = half_l + goal_d + wall_t
	var out_z: float = half_w + wall_t
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 7
	# Faixa de grama externa (gramado maior que o campo).
	_box(self, Vector3(0.0, -0.06, 0.0), Vector3(out_x * 2.0 + 6.0, 0.08, out_z * 2.0 + 6.0), _mat(Color(0.09, 0.23, 0.15)))
	# Placas de publicidade luminosas.
	var palette: Array[Color] = [Color(0.04, 0.17, 0.26), Color(0.06, 0.39, 0.52), Color(0.04, 0.22, 0.35), Color(0.82, 0.37, 0.12)]
	var seg: float = 4.0
	var board_transforms: Array[Transform3D] = []
	var board_colors: Array[Color] = []
	var n_x: int = int(ceil((out_x * 2.0) / seg))
	for i: int in range(n_x):
		var x: float = -out_x + seg * (float(i) + 0.5)
		var col: Color = palette[i % palette.size()]
		for sz: float in [-1.0, 1.0]:
			board_transforms.append(_box_transform(Vector3(x, 0.5, sz * (out_z + 0.35)), Vector3(seg - 0.15, 1.0, 0.18)))
			board_colors.append(col)
	var n_z: int = int(ceil((out_z * 2.0) / seg))
	for i: int in range(n_z):
		var z: float = -out_z + seg * (float(i) + 0.5)
		var col2: Color = palette[(i + 2) % palette.size()]
		for sx: float in [-1.0, 1.0]:
			if absf(z) < goal_w / 2.0 + 1.0:
				continue
			board_transforms.append(_box_transform(Vector3(sx * (out_x + 0.35), 0.5, z), Vector3(0.18, 1.0, seg - 0.15)))
			board_colors.append(col2)
	var board_mat: StandardMaterial3D = _mat(Color.WHITE, 0.5, 0.4)
	board_mat.vertex_color_use_as_albedo = true
	_batch_boxes(board_transforms, board_mat, board_colors)
	# Arquibancadas com torcida (3 degraus) nas quatro bordas.
	var stand_mat: StandardMaterial3D = _mat(Color(0.12, 0.14, 0.24), 0.9)
	var crowd_cols: Array[Color] = [Color(0.36, 0.17, 0.16), Color(0.20, 0.33, 0.51), Color(0.45, 0.38, 0.27), Color(0.48, 0.52, 0.57), Color(0.26, 0.42, 0.40)]
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var bm: BoxMesh = BoxMesh.new()
	bm.size = Vector3(0.45, 0.7, 0.35)
	mm.mesh = bm
	var xforms: Array[Transform3D] = []
	var colors: Array[Color] = []
	for tier: int in range(4):
		var h: float = 1.2 + float(tier) * 1.3
		var off: float = 3.2 + float(tier) * 2.2
		for sz: float in [-1.0, 1.0]:
			_box(self, Vector3(0.0, h / 2.0, sz * (out_z + off)), Vector3(out_x * 2.0 + float(tier) * 4.0, h, 2.2), stand_mat)
			var x: float = -out_x - float(tier) * 2.0
			while x < out_x + float(tier) * 2.0:
				xforms.append(Transform3D(Basis(), Vector3(x, h + 0.35, sz * (out_z + off) + rng.randf_range(-0.5, 0.5))))
				colors.append(crowd_cols[rng.randi() % crowd_cols.size()])
				x += rng.randf_range(0.7, 1.1)
		for sx: float in [-1.0, 1.0]:
			_box(self, Vector3(sx * (out_x + off), h / 2.0, 0.0), Vector3(2.2, h, out_z * 2.0), stand_mat)
			var z: float = -out_z
			while z < out_z:
				xforms.append(Transform3D(Basis(), Vector3(sx * (out_x + off) + rng.randf_range(-0.5, 0.5), h + 0.35, z)))
				colors.append(crowd_cols[rng.randi() % crowd_cols.size()])
				z += rng.randf_range(0.7, 1.1)
	mm.instance_count = xforms.size()
	for i: int in range(xforms.size()):
		mm.set_instance_transform(i, xforms[i])
		mm.set_instance_color(i, colors[i])
	var crowd: MultiMeshInstance3D = MultiMeshInstance3D.new()
	crowd.multimesh = mm
	var cm: StandardMaterial3D = StandardMaterial3D.new()
	cm.vertex_color_use_as_albedo = true
	cm.roughness = 1.0
	crowd.material_override = cm
	crowd.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(crowd)
	_crowd = crowd
	# Quatro torres: cada refletor lê como uma grade de lâmpadas, em dois lotes.
	var frames: Array[Transform3D] = []
	var lamps: Array[Transform3D] = []
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			var tx: float = sx * (out_x + 4.0)
			var tz: float = sz * (out_z + 4.0)
			frames.append(_box_transform(Vector3(tx, 9.0, tz), Vector3(0.48, 18.0, 0.48)))
			var center: Vector3 = Vector3(tx, 18.1, tz)
			var toward: Vector3 = Vector3(-tx, -12.0, -tz).normalized()
			var frame: Basis = Basis.looking_at(toward)
			frames.append(Transform3D(frame * Basis.IDENTITY.scaled(Vector3(4.65, 2.25, 0.28)), center))
			for row: int in range(3):
				for column: int in range(7):
					var offset: Vector3 = Vector3(0.59 * (column - 3), 0.56 * (row - 1), -0.18)
					lamps.append(Transform3D(frame * Basis.IDENTITY.scaled(Vector3(0.48, 0.42, 0.12)), center + frame * offset))
	_batch_boxes(frames, _mat(Color(0.21, 0.24, 0.29), 0.57))
	_batch_boxes(lamps, _mat(Color(1.0, 0.97, 0.88), 0.55, 2.2))
	_build_canopy(out_x, out_z)
	_build_neon(out_x, out_z)


## Cobertura e pilares fora da área jogável. Uma malha instanciada para toda a estrutura.
func _build_canopy(out_x: float, out_z: float) -> void:
	var frame: Array[Transform3D] = []
	for side: float in [-1.0, 1.0]:
		var z: float = side * (out_z + 13.8)
		frame.append(_box_transform(Vector3(0.0, 11.5, z), Vector3(out_x * 2.0 + 25.0, 0.75, 6.0)))
		frame.append(_box_transform(Vector3(side * (out_x + 13.8), 11.5, 0.0), Vector3(6.0, 0.75, out_z * 2.0 + 25.0)))
		for bay: int in range(11):
			var x: float = lerpf(-out_x - 11.0, out_x + 11.0, float(bay) / 10.0)
			frame.append(_box_transform(Vector3(x, 5.7, z), Vector3(0.42, 11.4, 0.56)))
		for bay: int in range(7):
			var end_z: float = lerpf(-out_z - 9.0, out_z + 9.0, float(bay) / 6.0)
			frame.append(_box_transform(Vector3(side * (out_x + 13.8), 5.7, end_z), Vector3(0.56, 11.4, 0.42)))
	_batch_boxes(frame, _mat(Color(0.085, 0.118, 0.16), 0.48))


## Estádio neon (como no jogo de referência): anéis de iluminação,
## faixas de iluminação e telão com o nome do jogo. Tudo emissivo (o glow do ambiente faz o resto).
func _build_neon(out_x: float, out_z: float) -> void:
	var neon_a: StandardMaterial3D = _mat(Color(0.35, 0.6, 1.0), 0.5, 1.15)
	var neon_b: StandardMaterial3D = _mat(Color(0.95, 0.97, 1.0), 0.5, 1.55)
	for ring_i: int in range(2):
		var y: float = 7.2 + float(ring_i) * 1.4
		var ox: float = out_x + 12.5 + float(ring_i) * 1.2
		var oz: float = out_z + 12.5 + float(ring_i) * 1.2
		var mat: StandardMaterial3D = neon_b if ring_i == 0 else neon_a
		_box(self, Vector3(0.0, y, -oz), Vector3(ox * 2.0, 0.22, 0.22), mat)
		_box(self, Vector3(0.0, y, oz), Vector3(ox * 2.0, 0.22, 0.22), mat)
		_box(self, Vector3(-ox, y, 0.0), Vector3(0.22, 0.22, oz * 2.0), mat)
		_box(self, Vector3(ox, y, 0.0), Vector3(0.22, 0.22, oz * 2.0), mat)
	# Faixas de LED diante das arquibancadas.
	var x2: float = -out_x + 6.0
	var gi: int = 0
	while x2 < out_x - 4.0:
		for sz2: float in [-1.0, 1.0]:
			_banner(Vector3(x2, 2.2, sz2 * (out_z + 1.9)), 0.0 if sz2 > 0.0 else PI, "STRIKE  /  ARENA", gi)
		x2 += 14.0
		gi += 1
	# Telões nas duas pontas.
	for sx2: float in [-1.0, 1.0]:
		var panel: MeshInstance3D = _box(self, Vector3(sx2 * (out_x + 9.0), 6.5, 0.0), Vector3(0.4, 4.0, 14.0), _mat(Color(0.04, 0.07, 0.2), 0.5, 0.6))
		panel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var lab: Label3D = Label3D.new()
		lab.text = "STRIKE SOCCER\nFAN GAME"
		lab.font_size = 160
		lab.pixel_size = 0.012
		lab.modulate = Color(0.55, 0.85, 1.0)
		lab.outline_modulate = Color(0.1, 0.2, 0.7)
		lab.outline_size = 24
		lab.shaded = false
		lab.no_depth_test = false
		lab.position = Vector3(sx2 * (out_x + 8.75), 6.5, 0.0)
		lab.rotation = Vector3(0.0, -PI / 2.0 * sx2, 0.0)
		add_child(lab)


func _banner(pos: Vector3, yaw: float, text: String, idx: int) -> void:
	var lab: Label3D = Label3D.new()
	lab.text = text
	lab.font_size = 120
	lab.pixel_size = 0.01
	var cols: Array[Color] = [Color(0.90, 0.81, 0.64), Color(0.53, 0.78, 0.91), Color(0.77, 0.82, 0.91)]
	lab.modulate = cols[idx % cols.size()]
	lab.outline_modulate = Color(0.05, 0.05, 0.2)
	lab.outline_size = 9
	lab.shaded = false
	lab.position = pos
	lab.rotation = Vector3(0.0, yaw + PI, 0.0)
	add_child(lab)
