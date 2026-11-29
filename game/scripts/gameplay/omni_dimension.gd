extends Node3D
## Dimensão Omnisférica da Metavisão: cúpula quadriculada (ou radial) que se abre ao redor do
## jogador, piso com o mesmo padrão, motivos flutuantes do personagem (quebra-cabeça, gelo, cobras,
## corvos, rosas com espinhos, círculos dourados...), faíscas e luz colorida.

const DOME_SHADER: String = "res://assets/shaders/omni_dome.gdshader"
const TILES_SHADER: String = "res://assets/shaders/omni_tiles.gdshader"
const FLOOR_SHADER: String = "res://assets/shaders/omni_floor.gdshader"
const MOTIF_DIR: String = "res://assets/textures/vfx/omni_"

var follow: Node3D = null
var cfg: Dictionary = {}
var life: float = 6.0

var _t: float = 0.0
var _radius: float = 11.0
var _col_a: Color = Color.BLUE
var _col_b: Color = Color.CYAN
var _dome_mat: ShaderMaterial
var _floor_mat: ShaderMaterial
var _motifs: Array = []
var _light: OmniLight3D
var _radial: bool = false
var _half_l: float = 40.0
var _half_w: float = 23.0
var _cell_scale: float = 1.0
var _vec_mesh: ImmediateMesh = null
var _vec_node: MeshInstance3D = null
var _marks: Dictionary = {}   # instance_id -> {node, mat}
var _ring_tex: Texture2D = null
var _tiles_mat: ShaderMaterial = null
var _marks_img: Image = null
var _marks_tex: ImageTexture = null


func setup(target: Node3D, config: Dictionary, duration: float) -> void:
	follow = target
	cfg = config
	life = duration


func _make_mat(shader_path: String) -> ShaderMaterial:
	var m: ShaderMaterial = ShaderMaterial.new()
	m.shader = load(shader_path)
	m.set_shader_parameter("col_a", _col_a)
	m.set_shader_parameter("col_b", _col_b)
	m.set_shader_parameter("cells", float(cfg.get("cells", 14)) * maxf(_cell_scale, 1.0))
	m.set_shader_parameter("pattern", int(cfg.get("pattern", 0)))
	m.set_shader_parameter("open_amt", 0.0)
	m.set_shader_parameter("power", 1.0)
	return m


func _ready() -> void:
	_col_a = Color(String(cfg.get("a", "#1B2A6B")))
	_col_b = Color(String(cfg.get("b", "#7FB8FF")))
	# a dimensão cobre o CAMPO TODO: cúpula centrada no meio do gramado
	_half_l = Config.f("field.length") / 2.0
	_half_w = Config.f("field.width") / 2.0
	_cell_scale = 1.0
	_radius = sqrt(pow(_half_l + 8.0, 2.0) + pow(_half_w + 8.0, 2.0))
	_cell_scale = _radius / maxf(float(cfg.get("radius", 11.0)), 1.0)
	_radial = int(cfg.get("pattern", 0)) == 1

	var dome: MeshInstance3D = MeshInstance3D.new()
	var sm: SphereMesh = SphereMesh.new()
	sm.radius = _radius
	sm.height = _radius * 2.0
	sm.radial_segments = 64
	sm.rings = 32
	dome.mesh = sm
	_dome_mat = _make_mat(DOME_SHADER)
	dome.material_override = _dome_mat
	dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(dome)

	var floor_mi: MeshInstance3D = MeshInstance3D.new()
	var q: QuadMesh = QuadMesh.new()
	q.size = Vector2(_radius * 2.0, _radius * 2.0)
	floor_mi.mesh = q
	floor_mi.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	floor_mi.position = Vector3(0.0, 0.07, 0.0)
	_floor_mat = _make_mat(FLOOR_SHADER)
	floor_mi.material_override = _floor_mat
	floor_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(floor_mi)

	_build_tiles()
	_build_motifs()
	_build_sparks()

	_light = OmniLight3D.new()
	_light.light_color = _col_b
	_light.omni_range = _radius * 1.2
	_light.light_energy = 0.0
	_light.position = Vector3(0.0, 14.0, 0.0)
	add_child(_light)
	global_position = Vector3.ZERO
	if bool(cfg.get("vectors", false)):
		_vec_mesh = ImmediateMesh.new()
		_vec_node = MeshInstance3D.new()
		_vec_node.mesh = _vec_mesh
		var vm: StandardMaterial3D = StandardMaterial3D.new()
		vm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		vm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		vm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		vm.vertex_color_use_as_albedo = true
		vm.no_depth_test = true
		_vec_node.material_override = vm
		_vec_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_vec_node.extra_cull_margin = 200.0
		add_child(_vec_node)


func _build_motifs() -> void:
	var path: String = MOTIF_DIR + String(cfg.get("motif", "diamond")) + ".png"
	if not ResourceLoader.exists(path):
		return
	var tex: Texture2D = load(path)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash(String(cfg.get("motif", "x")))
	var count: int = 90
	for i: int in count:
		var mi: MeshInstance3D = MeshInstance3D.new()
		var qm: QuadMesh = QuadMesh.new()
		var sz: float = rng.randf_range(2.2, 5.0)
		qm.size = Vector2(sz, sz)
		var mat: StandardMaterial3D = StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		mat.albedo_texture = tex
		mat.albedo_color = Color(_col_b.r, _col_b.g, _col_b.b, 0.0)
		mat.no_depth_test = false
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		qm.material = mat
		mi.mesh = qm
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		var ang: float = rng.randf() * TAU
		var rad: float = _radius * 0.9 * sqrt(rng.randf())
		var h: float = rng.randf_range(0.6, 16.0)
		if _radial:
			rad = _radius * (0.12 + 0.16 * float(i % 5))
			ang = TAU * float(i) / float(count) * 4.0
		_motifs.append({"node": mi, "mat": mat, "ang": ang, "rad": rad, "h": h, "spd": rng.randf_range(0.05, 0.22) * (1.0 if i % 2 == 0 else -1.0),
			"rise": rng.randf_range(0.15, 0.5), "ph": rng.randf() * TAU, "size": sz})


func _build_sparks() -> void:
	var cp: CPUParticles3D = CPUParticles3D.new()
	cp.amount = 320
	cp.lifetime = 3.2
	cp.preprocess = 1.0
	cp.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	cp.emission_box_extents = Vector3(_half_l + 4.0, 0.5, _half_w + 4.0)
	cp.direction = Vector3.UP
	cp.spread = 20.0
	cp.gravity = Vector3(0.0, 0.8, 0.0)
	cp.initial_velocity_min = 0.3
	cp.initial_velocity_max = 2.4
	cp.scale_amount_min = 0.5
	cp.scale_amount_max = 1.4
	cp.color = _col_b
	var qm: QuadMesh = QuadMesh.new()
	qm.size = Vector2(0.28, 0.28)
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.vertex_color_use_as_albedo = true
	var gp: String = "res://assets/textures/vfx/glow.png"
	if ResourceLoader.exists(gp):
		mat.albedo_texture = load(gp)
	qm.material = mat
	cp.mesh = qm
	cp.position = Vector3(0.0, 0.8, 0.0)
	add_child(cp)


func _process(delta: float) -> void:
	_t += delta
	var open_k: float = clampf(_t / 0.7, 0.0, 1.0)
	open_k = 1.0 - pow(1.0 - open_k, 3.0)
	var close_k: float = clampf((life - _t) / 0.5, 0.0, 1.0)
	var open_amt: float = open_k * close_k
	var power: float = clampf(close_k * 1.2, 0.0, 1.0) * (0.92 + 0.08 * sin(_t * 5.0))
	_dome_mat.set_shader_parameter("open_amt", open_amt)
	_dome_mat.set_shader_parameter("power", power)
	_floor_mat.set_shader_parameter("open_amt", open_amt)
	_floor_mat.set_shader_parameter("power", power)
	_light.light_energy = 1.6 * power * open_k
	if _vec_mesh != null:
		_draw_vectors(open_amt)
	_update_floor_marks(open_amt)
	for m: Dictionary in _motifs:
		m["ang"] = float(m["ang"]) + float(m["spd"]) * delta
		var h: float = fmod(float(m["h"]) + _t * float(m["rise"]) * 3.0, 18.0)
		var r: float = float(m["rad"])
		var node: Node3D = m["node"]
		node.position = Vector3(cos(float(m["ang"])) * r, 0.5 + h, sin(float(m["ang"])) * r)
		var fade: float = sin(clampf(h / 18.0, 0.0, 1.0) * PI)
		var mat: StandardMaterial3D = m["mat"]
		mat.albedo_color.a = fade * 0.85 * open_amt * (0.75 + 0.25 * sin(_t * 3.0 + float(m["ph"])))
	if _t >= life:
		queue_free()


## Linhas vetoriais (Meta-Visão 8D): bola ↔ jogadores e bola ↔ gols, pulsando em azul-gélido.
func _draw_vectors(open_amt: float) -> void:
	_vec_mesh.clear_surfaces()
	if follow == null or not is_instance_valid(follow):
		return
	var ball: Node3D = follow.get("ball") as Node3D
	if ball == null:
		return
	var bp: Vector3 = Vector3(ball.global_position.x, 0.25, ball.global_position.z)
	var pulse: float = 0.55 + 0.25 * sin(_t * 6.0)
	_vec_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	for n: Node in get_tree().get_nodes_in_group("players"):
		if not (n is Node3D):
			continue
		var pp: Vector3 = Vector3((n as Node3D).global_position.x, 0.25, (n as Node3D).global_position.z)
		var same: bool = int(n.get("team")) == int(follow.get("team"))
		var col: Color = Color(0.5, 0.92, 1.0, pulse * open_amt) if same else Color(1.0, 0.45, 0.5, pulse * 0.7 * open_amt)
		_vec_mesh.surface_set_color(col)
		_vec_mesh.surface_add_vertex(bp)
		_vec_mesh.surface_set_color(col)
		_vec_mesh.surface_add_vertex(pp)
	var goal_col: Color = Color(1.0, 0.95, 0.6, pulse * open_amt)
	for g: Vector3 in [follow.get("attack_goal") as Vector3, follow.get("own_goal") as Vector3]:
		_vec_mesh.surface_set_color(goal_col)
		_vec_mesh.surface_add_vertex(bp)
		_vec_mesh.surface_set_color(goal_col)
		_vec_mesh.surface_add_vertex(Vector3(g.x, 0.25, g.z))
	_vec_mesh.surface_end()


## Marcadores no CHÃO sob todos os jogadores: aliados no tom da dimensão, adversários em vermelho
## (quem está com a bola pulsa mais forte). Dá a leitura de campo inteira da Meta-Visão.
func _build_tiles() -> void:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var q: QuadMesh = QuadMesh.new()
	q.size = Vector2((_half_l + 6.0) * 2.0, (_half_w + 6.0) * 2.0)
	mi.mesh = q
	mi.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	mi.position = Vector3(0.0, 0.055, 0.0)
	_tiles_mat = ShaderMaterial.new()
	_tiles_mat.shader = load(TILES_SHADER)
	_marks_img = Image.create(32, 1, false, Image.FORMAT_RGBAF)
	_marks_tex = ImageTexture.create_from_image(_marks_img)
	_tiles_mat.set_shader_parameter("marks_tex", _marks_tex)
	_tiles_mat.set_shader_parameter("col_grid", _col_b)
	_tiles_mat.set_shader_parameter("col_ally", Color(0.3, 0.95, 1.0))
	_tiles_mat.set_shader_parameter("half_size", Vector2(_half_l + 1.5, _half_w + 1.5))
	mi.material_override = _tiles_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _update_tiles(open_amt: float) -> void:
	if _tiles_mat == null or follow == null or not is_instance_valid(follow):
		return
	var n: int = 0
	var my_team: int = int(follow.get("team"))
	for pl: Node in get_tree().get_nodes_in_group("players"):
		if n >= 31 or not (pl is Node3D):
			continue
		var pp: Vector3 = (pl as Node3D).global_position
		var kind: float = 1.0 if int(pl.get("team")) == my_team else 2.0
		var hb: float = 1.0 if (pl.has_method("has_ball") and bool(pl.call("has_ball"))) else 0.0
		_marks_img.set_pixel(n, 0, Color(pp.x, pp.z, kind, hb))
		n += 1
	var ball: Node = follow.get("ball")
	if ball != null and n < 32:
		var bp: Vector3 = (ball as Node3D).global_position
		_marks_img.set_pixel(n, 0, Color(bp.x, bp.z, 3.0, 0.0))
		n += 1
	_marks_tex.update(_marks_img)
	_tiles_mat.set_shader_parameter("mark_count", n)
	_tiles_mat.set_shader_parameter("origin", Vector2(follow.global_position.x, follow.global_position.z))
	_tiles_mat.set_shader_parameter("open_amt", open_amt)
	_tiles_mat.set_shader_parameter("t_s", _t)


func _update_floor_marks(open_amt: float) -> void:
	if follow == null or not is_instance_valid(follow):
		return
	_update_tiles(open_amt)
	if _ring_tex == null:
		_ring_tex = load("res://assets/textures/vfx/ring.png") as Texture2D
	var my_team: int = int(follow.get("team"))
	var seen: Dictionary = {}
	for n: Node in get_tree().get_nodes_in_group("players"):
		if not (n is Node3D):
			continue
		var id: int = n.get_instance_id()
		seen[id] = true
		if not _marks.has(id):
			var mi: MeshInstance3D = MeshInstance3D.new()
			var q: QuadMesh = QuadMesh.new()
			q.size = Vector2(2.4, 2.4)
			mi.mesh = q
			var mat: StandardMaterial3D = StandardMaterial3D.new()
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED
			mat.albedo_texture = _ring_tex
			mi.material_override = mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
			get_parent().add_child(mi)
			_marks[id] = {"node": mi, "mat": mat}
		var rec: Dictionary = _marks[id]
		var node: MeshInstance3D = rec["node"]
		var mat2: StandardMaterial3D = rec["mat"]
		var ally: bool = int(n.get("team")) == my_team
		var holder: bool = bool(n.call("has_ball")) if n.has_method("has_ball") else false
		var c: Color = _col_b if ally else Color(1.0, 0.25, 0.3)
		var pulse: float = 1.0 + (0.18 * sin(_t * 9.0) if holder else 0.05 * sin(_t * 4.0))
		var sc: float = (1.35 if holder else 1.0) * pulse
		node.global_position = Vector3((n as Node3D).global_position.x, 0.07, (n as Node3D).global_position.z)
		node.scale = Vector3(sc, sc, sc)
		node.rotation.z = _t * (1.5 if ally else -1.5)
		mat2.albedo_color = Color(c.r, c.g, c.b, open_amt * (0.95 if holder else 0.7))
	for id2: Variant in _marks.keys():
		if not seen.has(id2):
			var old: Dictionary = _marks[id2]
			(old["node"] as Node).queue_free()
			_marks.erase(id2)


func _exit_tree() -> void:
	for id3: Variant in _marks.keys():
		var rec3: Dictionary = _marks[id3]
		if is_instance_valid(rec3["node"]):
			(rec3["node"] as Node).queue_free()
	_marks.clear()
