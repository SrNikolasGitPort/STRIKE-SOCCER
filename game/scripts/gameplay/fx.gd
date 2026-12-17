extends Node
## Camada de efeitos: partículas (sprites PNG), anéis de choque, aura de Despertar,
## flash de tela, linhas de velocidade, letterbox, onomatopeias em kana e
## cutscene curta de skill (FOV punch + câmera lenta local só offline).

signal awakening_cinematic_changed(active: bool)

const CinematicCard = preload("res://scripts/ui/cinematic_card.gd")
const TEX_DIR: String = "res://assets/textures/"

var rig: Node = null
var _layer: CanvasLayer
var _root: Control
var _flash: ColorRect
var _lines: TextureRect
var _bar_top: ColorRect
var _bar_bot: ColorRect
var _banner: Label
var _tex_cache: Dictionary = {}
var _cut_token: int = 0
var _awakening_cut: bool = false
var _owns_slow_motion: bool = false
var _card: CinematicCard
var _letterbox_tween: Tween
var _speedlines_tween: Tween
var online: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_layer = CanvasLayer.new()
	_layer.layer = 13
	add_child(_layer)
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_root)

	_lines = TextureRect.new()
	_lines.texture = tex("vfx/speedlines.png")
	_lines.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_lines.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_lines.stretch_mode = TextureRect.STRETCH_SCALE
	_lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_lines.modulate = Color(1, 1, 1, 0)
	_root.add_child(_lines)

	_flash = ColorRect.new()
	_flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_flash.color = Color(1, 1, 1, 0)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_flash)

	_bar_top = _letter(true)
	_bar_bot = _letter(false)

	_banner = Label.new()
	_banner.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_banner.offset_left = -500.0
	_banner.offset_right = 500.0
	_banner.offset_top = -190.0
	_banner.offset_bottom = -110.0
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.add_theme_font_size_override("font_size", 46)
	_banner.add_theme_color_override("font_color", Color.WHITE)
	_banner.add_theme_color_override("font_outline_color", Color(0.02, 0.03, 0.1))
	_banner.add_theme_constant_override("outline_size", 12)
	_banner.modulate.a = 0.0
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_banner)
	_card = CinematicCard.new()
	_card.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_child(_card)


func _letter(top: bool) -> ColorRect:
	var c: ColorRect = ColorRect.new()
	c.color = Color.BLACK
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.set_anchors_preset(Control.PRESET_TOP_WIDE if top else Control.PRESET_BOTTOM_WIDE)
	c.offset_left = 0.0
	c.offset_right = 0.0
	if top:
		c.offset_top = -90.0
		c.offset_bottom = 0.0
	else:
		c.offset_top = 0.0
		c.offset_bottom = 90.0
	_root.add_child(c)
	return c


func tex(rel: String) -> Texture2D:
	if _tex_cache.has(rel):
		return _tex_cache[rel]
	var path: String = TEX_DIR + rel
	var t: Texture2D = null
	if ResourceLoader.exists(path):
		t = load(path)
	_tex_cache[rel] = t
	return t


func _quality_scale() -> float:
	match Config.quality_level:
		Config.Quality.LOW: return 0.35
		Config.Quality.MEDIUM: return 0.65
	return 1.0


## Limite por emissor: evita picos de CPU quando várias skills explodem ao mesmo tempo.
func _particle_budget(count: int) -> int:
	var scaled: int = int(round(float(count) * _quality_scale()))
	var cap: int = 18 if Config.quality_level == Config.Quality.LOW else (32 if Config.quality_level == Config.Quality.MEDIUM else 64)
	return clampi(scaled, 4, cap)


# --------------------------------------------------------------- 3D
func _particles(parent: Node, pos: Vector3, color: Color, count: int, speed: float, size: float, life: float, sprite: String, gravity: float, one_shot: bool, mesh_override: Mesh = null) -> CPUParticles3D:
	var p: CPUParticles3D = CPUParticles3D.new()
	p.amount = _particle_budget(count)
	p.lifetime = life
	p.one_shot = one_shot
	p.explosiveness = 0.95 if one_shot else 0.0
	p.emitting = true
	p.direction = Vector3.UP
	p.spread = 180.0
	p.initial_velocity_min = speed * 0.5
	p.initial_velocity_max = speed
	p.gravity = Vector3(0.0, -gravity, 0.0)
	p.scale_amount_min = size * 0.6
	p.scale_amount_max = size
	if mesh_override != null:
		p.mesh = mesh_override
		p.color = color
	else:
		var m: QuadMesh = QuadMesh.new()
		m.size = Vector2(1.0, 1.0)
		var mat: StandardMaterial3D = StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		mat.vertex_color_use_as_albedo = true
		mat.albedo_texture = tex("vfx/" + sprite + ".png")
		mat.disable_receive_shadows = true
		m.material = mat
		p.mesh = m
		var grad: Gradient = Gradient.new()
		grad.set_color(0, color)
		grad.set_color(1, Color(color.r, color.g, color.b, 0.0))
		p.color_ramp = grad
	p.position = pos
	parent.add_child(p)
	if one_shot:
		get_tree().create_timer(life + 0.3).timeout.connect(p.queue_free)
	return p


func burst(world: Node3D, pos: Vector3, color: Color, count: int = 24, speed: float = 6.0, size: float = 0.6, life: float = 0.7, sprite: String = "glow") -> void:
	_particles(world, pos, color, count, speed, size, life, sprite, 2.0, true)


func ring(world: Node3D, pos: Vector3, color: Color, max_scale: float = 9.0, life: float = 0.55) -> void:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var q: QuadMesh = QuadMesh.new()
	q.size = Vector2(1.0, 1.0)
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_texture = tex("vfx/ring.png")
	mat.albedo_color = color
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_receive_shadows = true
	q.material = mat
	mi.mesh = q
	mi.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	mi.position = pos + Vector3(0.0, 0.08, 0.0)
	mi.scale = Vector3(0.5, 0.5, 0.5)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world.add_child(mi)
	var tw: Tween = mi.create_tween()
	tw.set_parallel(true)
	tw.tween_property(mi, "scale", Vector3(max_scale, max_scale, max_scale), life).set_ease(Tween.EASE_OUT)
	tw.tween_property(mat, "albedo_color:a", 0.0, life)
	tw.chain().tween_callback(mi.queue_free)


## Impacto no espaço da partida. Rastreia o chute, não a orientação do corpo.
func impact(world: Node3D, pos: Vector3, color: Color, direction: Vector3, power: float, special: bool) -> void:
	var k: float = clampf(power, 0.2, 1.3)
	if direction.is_zero_approx():
		return
	var dir: Vector3 = direction.normalized()
	var grounded: bool = pos.y < Config.f("ball.radius") + 0.14
	if grounded:
		pitch_cut(world, pos, dir, k)
	if special:
		_shot_streak(world, pos, color, dir, k)
		_kick_sparks(world, pos, dir, k)


var _spark_mesh: BoxMesh


func _kick_sparks(world: Node3D, pos: Vector3, dir: Vector3, power: float) -> void:
	if _spark_mesh == null:
		_spark_mesh = BoxMesh.new()
		_spark_mesh.size = Vector3(0.1, 1.1, 0.1)
		var material: StandardMaterial3D = StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.vertex_color_use_as_albedo = true
		_spark_mesh.material = material
	var sparks: CPUParticles3D = _particles(world, pos, Color(1.0, 0.69, 0.32), 11, 9.0 * power, 0.17, 0.16, "", 8.0, true, _spark_mesh)
	sparks.direction = -dir
	sparks.spread = 48.0
	sparks.particle_flag_align_y = true
	sparks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


var _grass_chip_mesh: BoxMesh


## Grama solta projetada para trás na arrancada ou no contato com a bola rasteira.
func pitch_cut(world: Node3D, pos: Vector3, direction: Vector3, strength: float = 1.0) -> void:
	var origin: Vector3 = Vector3(pos.x, 0.06, pos.z)
	var flat: Vector3 = Vector3(direction.x, 0.0, direction.z).normalized()
	if _grass_chip_mesh == null:
		_grass_chip_mesh = BoxMesh.new()
		_grass_chip_mesh.size = Vector3(0.32, 0.2, 1.0)
		var material: StandardMaterial3D = StandardMaterial3D.new()
		material.vertex_color_use_as_albedo = true
		material.roughness = 0.92
		_grass_chip_mesh.material = material
	var chips: CPUParticles3D = _particles(world, origin, Color(0.32, 0.43, 0.17), 13, 3.8 * strength, 0.10, 0.32, "", 13.0, true, _grass_chip_mesh)
	chips.direction = (-flat + Vector3.UP * 0.7).normalized()
	chips.spread = 35.0
	chips.angular_velocity_min = -420.0
	chips.angular_velocity_max = 420.0
	chips.particle_flag_rotate_y = true
	chips.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


var _streak_mesh: ArrayMesh


func _build_streak_mesh() -> void:
	var mesh: CylinderMesh = CylinderMesh.new()
	mesh.top_radius = 0.012
	mesh.bottom_radius = 0.067
	mesh.height = 1.0
	mesh.radial_segments = 6
	mesh.rings = 0
	var mesh_axis: Basis = Basis(Vector3.RIGHT, -PI * 0.5)
	var arrays: Array = mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	for i: int in range(points.size()):
		points[i] = mesh_axis * points[i]
		normals[i] = mesh_axis * normals[i]
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	_streak_mesh = ArrayMesh.new()
	_streak_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)


## Traço afilado, curto e ocluído pelo cenário, com apenas uma malha.
func _shot_streak(world: Node3D, pos: Vector3, color: Color, direction: Vector3, power: float) -> void:
	if _streak_mesh == null:
		_build_streak_mesh()
	var streak: MeshInstance3D = MeshInstance3D.new()
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	material.albedo_color = Color(color.lightened(0.25), 0.66)
	streak.mesh = _streak_mesh
	streak.material_override = material
	streak.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world.add_child(streak)
	streak.global_position = pos
	var up: Vector3 = Vector3.RIGHT if absf(direction.dot(Vector3.UP)) > 0.98 else Vector3.UP
	streak.look_at(pos + direction, up)
	streak.scale = Vector3(1.0, 1.0, 0.5)
	var tw: Tween = streak.create_tween().set_parallel(true)
	tw.tween_property(streak, "global_position", pos - direction * (1.35 * power), 0.20)
	tw.tween_property(streak, "scale:z", 2.5 * power, 0.15).set_ease(Tween.EASE_OUT)
	tw.tween_property(material, "albedo_color:a", 0.0, 0.22)
	tw.chain().tween_callback(streak.queue_free)


func shockwave(world: Node3D, pos: Vector3, color: Color, radius: float) -> void:
	var ground: Vector3 = Vector3(pos.x, 0.0, pos.z)
	ring(world, ground, Color(color, 0.62), radius * 2.0, 0.36)
	pitch_cut(world, ground, Vector3.UP, 0.85)


## Aura contínua presa ao jogador (Despertar). Retorna o nó para ser removido depois.
func attach_aura(player: Node3D, color: Color) -> Node3D:
	var holder: Node3D = Node3D.new()
	player.add_child(holder)
	var p: CPUParticles3D = _particles(holder, Vector3(0, -0.72, 0), Color(color, 0.55), 24, 1.8, 0.55, 0.92, "glow", -1.8, false)
	p.direction = Vector3.UP
	p.spread = 25.0
	p.initial_velocity_min = 1.2
	p.initial_velocity_max = 2.0
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.64
	var p2: CPUParticles3D = _particles(holder, Vector3(0, 0.12, 0), Color(0.92, 0.97, 1.0, 0.60), 10, 0.6, 0.25, 0.8, "star", -1.5, false)
	p2.spread = 60.0
	p2.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p2.emission_sphere_radius = 0.6
	return holder


func trail(world: Node3D, pos: Vector3, color: Color) -> void:
	burst(world, pos, color, 6, 1.2, 0.5, 0.35, "soft")


# --------------------------------------------------------------- 2D
func flash(color: Color, duration: float = 0.35, strength: float = 0.8) -> void:
	_flash.color = Color(color.r, color.g, color.b, strength)
	var tw: Tween = _flash.create_tween()
	tw.tween_property(_flash, "color:a", 0.0, duration)


func speedlines(on: bool, color: Color = Color.WHITE) -> void:
	if _speedlines_tween != null:
		_speedlines_tween.kill()
	_speedlines_tween = _lines.create_tween()
	_speedlines_tween.tween_property(_lines, "modulate", Color(color.r, color.g, color.b, 0.55 if on else 0.0), 0.2)


func letterbox(on: bool) -> void:
	if _letterbox_tween != null:
		_letterbox_tween.kill()
	_letterbox_tween = create_tween().set_parallel(true)
	_letterbox_tween.tween_property(_bar_top, "offset_top", 0.0 if on else -90.0, 0.2)
	_letterbox_tween.tween_property(_bar_top, "offset_bottom", 90.0 if on else 0.0, 0.2)
	_letterbox_tween.tween_property(_bar_bot, "offset_top", -90.0 if on else 0.0, 0.2)
	_letterbox_tween.tween_property(_bar_bot, "offset_bottom", 0.0 if on else 90.0, 0.2)


## Onomatopeia em kana (PNG) que estoura na tela e some.
func ono(key: String, screen_pos: Vector2 = Vector2.ZERO, tint: Color = Color.WHITE) -> void:
	var t: Texture2D = tex("ono/" + key + ".png")
	if t == null:
		return
	var tr: TextureRect = TextureRect.new()
	tr.texture = t
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var vp: Vector2 = get_viewport().get_visible_rect().size
	var sz: Vector2 = Vector2(vp.x * 0.32, vp.x * 0.2)
	var center: Vector2 = screen_pos if screen_pos != Vector2.ZERO else Vector2(vp.x * randf_range(0.2, 0.75), vp.y * randf_range(0.2, 0.45))
	tr.size = sz
	tr.pivot_offset = sz / 2.0
	tr.position = center - sz / 2.0
	tr.rotation = deg_to_rad(randf_range(-12.0, 12.0))
	tr.scale = Vector2(0.3, 0.3)
	tr.modulate = tint
	_root.add_child(tr)
	var tw: Tween = tr.create_tween()
	tw.tween_property(tr, "scale", Vector2(1.15, 1.15), 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(tr, "scale", Vector2(1.0, 1.0), 0.1)
	tw.tween_interval(0.5)
	tw.tween_property(tr, "modulate:a", 0.0, 0.25)
	tw.tween_callback(tr.queue_free)


func banner(text: String, color: Color, duration: float = 1.6) -> void:
	_banner.text = text
	_banner.add_theme_color_override("font_color", color)
	_banner.modulate.a = 1.0
	var tw: Tween = _banner.create_tween()
	tw.tween_interval(duration)
	tw.tween_property(_banner, "modulate:a", 0.0, 0.3)


const CUTS_PATH: String = "res://data/config/cutscenes.json"
const SigScript = preload("res://scripts/gameplay/sig_fx.gd")
var _cut_cfg: Dictionary = {}


func _cuts() -> Dictionary:
	if _cut_cfg.is_empty():
		var fa: FileAccess = FileAccess.open(CUTS_PATH, FileAccess.READ)
		if fa != null:
			var parsed: Variant = JSON.parse_string(fa.get_as_text())
			if parsed is Dictionary:
				_cut_cfg = parsed
	return _cut_cfg


## Perfil de cutscene do personagem (evoluções herdam o do base, com mais intensidade).
func profile_of(p: Node) -> Dictionary:
	var cuts: Dictionary = _cuts()
	var cid: String = String(p.get("char_id"))
	var base_id: Variant = Game.character(cid).get("base_id")
	var key: String = cid if base_id == null else String(base_id)
	var prof: Dictionary = (cuts.get("default", {}) as Dictionary).duplicate()
	prof.merge((cuts.get("chars", {}) as Dictionary).get(key, {}), true)
	prof["intensity"] = 1.0 if base_id == null else 1.4
	return prof


## Motivos de VFX do personagem ao redor do alvo.
func signature(target: Node3D, prof: Dictionary, dur: float, big: bool, only_first: bool = false) -> void:
	var world: Node3D = target.get_parent() as Node3D
	if world == null:
		return
	var ca: Color = Color(String(prof.get("a", "#FFFFFF")))
	var cb: Color = Color(String(prof.get("b", "#FFFFFF")))
	var inten: float = float(prof.get("intensity", 1.0)) * (1.0 if big else 0.55)
	var motifs: Dictionary = _cuts().get("motifs", {})
	var idx: int = 0
	for mname: Variant in (prof.get("motifs", []) as Array):
		if only_first and idx > 0:
			break
		var m: Dictionary = motifs.get(String(mname), {})
		if m.is_empty():
			continue
		var col: Color = ca if idx % 2 == 0 else cb
		idx += 1
		var base: Vector3 = target.global_position
		match String(m.get("kind", "")):
			"rings":
				for i: int in range(int(float(m.get("n", 4)) * inten)):
					ring(world, base + Vector3(0.0, 0.1 + float(i) * 0.5, 0.0), col, 3.0 + float(i) * 1.6, 0.9 + float(i) * 0.25)
			"quake":
				for i: int in range(3):
					ring(world, base + Vector3(0.0, 0.08, 0.0), col, 5.0 + float(i) * 3.5, 0.7 + float(i) * 0.2)
				burst(world, base + Vector3(0.0, 0.2, 0.0), col, int(40.0 * inten), 7.0, 0.9, 1.0, "smoke")
				if rig != null:
					rig.call("shake", 0.5 * inten)
			"glitch":
				if not bool(Game.settings.get("reduce_cutscenes", false)):
					_glitch(ca, cb, dur)
			_:
				var n: Node3D = SigScript.new()
				n.call("setup", target, String(m.get("kind", "orbit")), m, col, dur + 0.3, inten)
				world.add_child(n)


func _glitch(ca: Color, cb: Color, dur: float) -> void:
	var steps: int = int(clampf(dur * 3.0, 4.0, 9.0))
	var token: int = _cut_token
	for i: int in range(steps):
		if token != _cut_token:
			return
		flash(ca if i % 2 == 0 else cb, 0.1, 0.35)
		await get_tree().create_timer(0.11, false, false, true).timeout


## Pulso de aura leve (skill normal): sem texto, só VFX + estalo curto do personagem.
func aura_pulse(p: Node3D, big: bool) -> void:
	var prof: Dictionary = profile_of(p)
	signature(p, prof, 0.9, big, true)
	flash(Color(String(prof.get("a", "#FFFFFF"))), 0.2, 0.25 if not big else 0.45)
	if rig != null:
		rig.call("punch_fov", -6.0, 0.2)


## A câmera e os efeitos são locais. No online a simulação continua em tempo normal.
func cinematic(target: Node3D, title: String, _sub: String, _ono_key: String, color: Color, kind: String) -> void:
	if not is_instance_valid(target):
		return
	var awaken: bool = kind == "awaken"
	var prof: Dictionary = profile_of(target)
	var dur: float = float(prof.get("dur", 2.6)) if awaken else float(prof.get("sdur", 1.4))
	var ca: Color = Color(String(prof.get("a", color.to_html())))
	Sfx.play(String(prof.get("sting", "awaken")), -1.0 if awaken else -4.0)
	if bool(Game.settings.get("reduce_cutscenes", false)) or rig == null or (_awakening_cut and not awaken):
		signature(target, prof, 0.75, false, true)
		return

	cancel_cinematic()
	_awakening_cut = awaken
	if awaken:
		awakening_cinematic_changed.emit(true)
	var token: int = _cut_token
	var intro: float = dur * 0.40 if awaken else dur * 0.32
	var cams: Dictionary = _cuts().get("cams", {})
	var shot: Dictionary = (cams.get(String(prof.get("cam", "orbit")), cams.get("orbit", {})) as Dictionary).duplicate()
	if awaken:
		shot["hero_reveal"] = true
	rig.call("cinematic_ex", target, shot, dur)
	letterbox(true)
	speedlines(true, ca)
	var heading: String = Game.t("DESPERTAR  /  FLUXO LIBERADO", "AWAKENING  /  FLOW UNLOCKED") if awaken else Game.t("TÉCNICA  /  DESPERTAR", "TECHNIQUE  /  AWAKENING")
	_card.present(heading, title.to_upper() if not title.is_empty() else String(target.get("display_name")).to_upper(), ca, dur)

	if not online:
		_owns_slow_motion = true
		Engine.time_scale = clampf(float(prof.get("ts", 0.25)), 0.12, 0.5) if awaken else 0.48
	await get_tree().create_timer(intro, false, false, true).timeout
	if token != _cut_token:
		return
	if not is_instance_valid(target):
		cancel_cinematic()
		return
	_release_slow_motion()
	signature(target, prof, dur - intro, awaken)
	if awaken and target.has_method("pose"):
		target.call("pose", dur - intro)
	if awaken and target.get_parent() is Node3D:
		var ground: Vector3 = target.global_position
		ground.y = 0.035
		ring(target.get_parent(), ground, ca, 10.0, 0.85)
		ring(target.get_parent(), ground + Vector3.UP * 0.04, Color.WHITE, 6.8, 0.58)
		Sfx.play("awaken", -5.0)
	flash(ca.lightened(0.4), 0.24, 0.23 if awaken else 0.16)
	await get_tree().create_timer(dur - intro, false, false, true).timeout
	if token == _cut_token:
		cancel_cinematic()


func _release_slow_motion() -> void:
	if _owns_slow_motion:
		_owns_slow_motion = false
		Engine.time_scale = 1.0


func cancel_cinematic() -> void:
	_cut_token += 1
	if _awakening_cut:
		_awakening_cut = false
		awakening_cinematic_changed.emit(false)
	_release_slow_motion()
	if is_instance_valid(rig):
		rig.call("end_cinematic")
	_card.hide()
	letterbox(false)
	speedlines(false)


## Cutscene de ROUBO (skill de defesa de Despertar): cada personagem tem um estilo próprio
## (blink / pull / freeze / slash / quake / lightning / snare) + a câmera e cores dele.
func steal_cinematic(thief: Node3D, victim: Node3D, color: Color) -> void:
	if thief == null:
		return
	var prof: Dictionary = profile_of(thief)
	var style: String = String(prof.get("steal", "blink"))
	var ca: Color = Color(String(prof.get("a", color.to_html())))
	var cb: Color = Color(String(prof.get("b", "#FFFFFF")))
	var world: Node3D = thief.get_parent() as Node3D
	if world == null:
		return
	var to: Vector3 = thief.global_position
	var from: Vector3 = victim.global_position if victim != null and is_instance_valid(victim) else to + Vector3(2.0, 0.0, 0.0)
	Sfx.play(String(prof.get("sting", "awaken")), -3.0)
	flash(ca, 0.25, 0.55)
	_steal_beam(world, from + Vector3(0, 1.0, 0), to + Vector3(0, 1.0, 0), ca if style != "freeze" else cb, style)
	match style:
		"blink":
			burst(world, from + Vector3(0, 1.0, 0), ca, 30, 8.0, 0.6, 0.6, "star")
			burst(world, to + Vector3(0, 1.0, 0), cb, 30, 8.0, 0.6, 0.6, "glow")
			ring(world, from + Vector3(0, 0.1, 0), ca, 4.0, 0.5)
		"pull":
			for i: int in range(3):
				ring(world, to + Vector3(0, 0.1 + 0.4 * float(i), 0), ca, 6.0 - 1.6 * float(i), 0.5 + 0.12 * float(i))
			burst(world, from + Vector3(0, 0.6, 0), ca, 26, 6.0, 0.5, 0.6, "glow")
		"freeze":
			flash(Color.WHITE, 0.5, 0.7)
			burst(world, from + Vector3(0, 1.0, 0), ca, 40, 5.0, 0.7, 1.0, "star")
			ring(world, from + Vector3(0, 0.1, 0), cb, 5.0, 0.8)
		"slash":
			burst(world, from + Vector3(0, 1.1, 0), ca, 24, 9.0, 1.0, 0.45, "slash")
			burst(world, from + Vector3(0, 1.0, 0), cb, 20, 6.0, 0.5, 0.6, "star")
		"quake":
			shockwave(world, to, ca, 6.0)
			burst(world, to + Vector3(0, 0.2, 0), cb, 36, 7.0, 0.9, 0.9, "smoke")
		"lightning":
			var n: Node3D = SigScript.new()
			n.call("setup", victim if victim != null else thief, "lightning", {"bolts": 4, "height": 12.0}, ca, 0.9, 1.0)
			world.add_child(n)
			burst(world, from + Vector3(0, 1.0, 0), cb, 24, 8.0, 0.5, 0.5, "star")
		"snare":
			var n2: Node3D = SigScript.new()
			n2.call("setup", victim if victim != null else thief, "spiral", {"tex": "omni_snake", "count": 10, "radius": 2.4, "h0": 0.0, "h1": 2.6, "speed": 3.5, "size": 1.2}, ca, 1.0, 1.0)
			world.add_child(n2)
	var reduce: bool = bool(Game.settings.get("reduce_cutscenes", false))
	if rig == null or reduce or _awakening_cut:
		return
	cancel_cinematic()
	var token: int = _cut_token
	var cams: Dictionary = _cuts().get("cams", {})
	var dur: float = 1.1
	letterbox(true)
	speedlines(true, ca)
	rig.call("cinematic_ex", thief, cams.get(String(prof.get("cam", "orbit")), cams.get("orbit", {})), dur)
	rig.call("shake", 0.45)
	if not online:
		_owns_slow_motion = true
		Engine.time_scale = 0.2
		await get_tree().create_timer(dur * 0.4, false, false, true).timeout
		if token == _cut_token:
			_release_slow_motion()
	await get_tree().create_timer(dur * 0.6, false, false, true).timeout
	if token == _cut_token:
		flash(Color.WHITE, 0.35, 0.3)
		cancel_cinematic()


## Feixe que liga a vítima ao ladrão da bola e some.
func _steal_beam(world: Node3D, a: Vector3, b: Vector3, col: Color, style: String) -> void:
	var span: float = maxf(a.distance_to(b), 0.2)
	var mi: MeshInstance3D = MeshInstance3D.new()
	var bm: BoxMesh = BoxMesh.new()
	bm.size = Vector3(0.12 if style != "quake" else 0.3, 0.12, span)
	mi.mesh = bm
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = Color(col.r, col.g, col.b, 0.9)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world.add_child(mi)
	mi.global_position = (a + b) * 0.5
	if a.distance_to(b) > 0.05:
		mi.look_at(b, Vector3.UP)
	_fade_steal_beam(mi, m)


## Godot 4.3 não tem Tween.set_ignore_time_scale. Atualiza pelo tempo não escalado
## para manter a duração da cutscene durante câmera lenta e em FPS baixos.
func _fade_steal_beam(mi: MeshInstance3D, material: StandardMaterial3D) -> void:
	var elapsed: float = 0.0
	var previous_tick: int = Time.get_ticks_usec()
	var previous_scale: float = Engine.time_scale
	var first_frame: bool = true
	while elapsed < 0.5:
		await get_tree().process_frame
		if not is_instance_valid(mi):
			return
		var now: int = Time.get_ticks_usec()
		if not get_tree().paused and not first_frame:
			if previous_scale > 0.0001:
				elapsed += get_process_delta_time() / previous_scale
			else:
				elapsed += float(now - previous_tick) / 1000000.0
		previous_tick = now
		previous_scale = Engine.time_scale
		first_frame = false
		var progress: float = clampf(elapsed / 0.5, 0.0, 1.0)
		material.albedo_color.a = 0.9 * (1.0 - progress)
		var thickness: float = lerpf(1.0, 0.1, progress)
		mi.scale = Vector3(thickness, thickness, 1.0)
	mi.queue_free()


const OMNI_PATH: String = "res://data/config/omni.json"
const OmniScript = preload("res://scripts/gameplay/omni_dimension.gd")
var _omni_cfg: Dictionary = {}


## Dimensão Omnisférica (Metavisão) do personagem; `key` vem do param `omni` da skill.
func omni_dimension(p: Node3D, key: String, duration: float) -> void:
	if _omni_cfg.is_empty():
		var f: FileAccess = FileAccess.open(OMNI_PATH, FileAccess.READ)
		if f != null:
			var parsed: Variant = JSON.parse_string(f.get_as_text())
			if parsed is Dictionary:
				_omni_cfg = parsed
	if _omni_cfg.is_empty() or p.get_parent() == null:
		return
	var cfg: Dictionary = _omni_cfg.get(key, _omni_cfg.get("default", {}))
	var node: Node3D = OmniScript.new()
	node.call("setup", p, cfg, duration)
	p.get_parent().add_child(node)
	if bool(p.get("is_human")) and not bool(Game.settings.get("reduce_cutscenes", false)):
		flash(Color(String(cfg.get("b", "#7FB8FF"))), 0.5, 0.4)
		if rig != null:
			rig.call("punch_fov", 10.0, 0.9)


func clear_all() -> void:
	cancel_cinematic()


func _exit_tree() -> void:
	_release_slow_motion()
