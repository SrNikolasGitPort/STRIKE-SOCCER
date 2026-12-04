extends Node3D
## Efeito de assinatura de cutscene: sprites que orbitam / chovem / espiralam / explodem /
## cortam a tela, ou raios em fita. Cada personagem combina motivos diferentes
## (ver data/config/cutscenes.json). Some sozinho ao fim da duração.

var target: Node3D = null
var kind: String = "orbit"
var cfg: Dictionary = {}
var col: Color = Color.WHITE
var life: float = 2.0
var intensity: float = 1.0

var _t: float = 0.0
var _items: Array = []
var _bolt_node: MeshInstance3D = null
var _bolt_mesh: ImmediateMesh = null
var _bolt_timer: float = 0.0
var _bolts: Array = []
var _center: Vector3 = Vector3.ZERO
var _tex: Texture2D = null


func setup(p_target: Node3D, p_kind: String, p_cfg: Dictionary, p_col: Color, p_life: float, p_intensity: float) -> void:
	target = p_target
	kind = p_kind
	cfg = p_cfg
	col = p_col
	life = p_life
	intensity = p_intensity


func _ready() -> void:
	if target != null:
		_center = target.global_position
	if kind == "lightning":
		_build_lightning()
	else:
		_build_sprites()


func _quality_scale() -> float:
	match Config.quality_level:
		Config.Quality.LOW: return 0.4
		Config.Quality.MEDIUM: return 0.7
	return 1.0


func _tex_load(name: String) -> Texture2D:
	var path: String = "res://assets/textures/vfx/%s.png" % name
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	return null


func _build_sprites() -> void:
	_tex = _tex_load(String(cfg.get("tex", "glow")))
	var count: int = clampi(int(round(float(cfg.get("count", 16)) * intensity * _quality_scale())), 4, 48)
	var size: float = float(cfg.get("size", 1.0))
	var mix: bool = String(cfg.get("blend", "add")) == "mix"
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = int(Time.get_ticks_usec()) % 100000
	for i: int in range(count):
		var mi: MeshInstance3D = MeshInstance3D.new()
		var q: QuadMesh = QuadMesh.new()
		q.size = Vector2(size, size)
		mi.mesh = q
		var mat: StandardMaterial3D = StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_MIX if mix else BaseMaterial3D.BLEND_MODE_ADD
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.no_depth_test = false
		mat.albedo_texture = _tex
		mat.albedo_color = Color(col.r, col.g, col.b, 0.0)
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		var item: Dictionary = {
			"node": mi, "mat": mat,
			"a": rng.randf() * TAU,
			"ph": rng.randf(),
			"rot": rng.randf() * TAU,
			"spin": rng.randf_range(-2.5, 2.5),
			"rs": rng.randf_range(0.75, 1.25),
			"sz": rng.randf_range(0.7, 1.3),
			"t0": rng.randf_range(0.0, maxf(life - 0.45, 0.1)),
			"vx": rng.randf_range(-1.0, 1.0),
			"vy": rng.randf_range(0.2, 1.0),
			"vz": rng.randf_range(-1.0, 1.0),
		}
		_items.append(item)


func _build_lightning() -> void:
	_bolt_mesh = ImmediateMesh.new()
	_bolt_node = MeshInstance3D.new()
	_bolt_node.mesh = _bolt_mesh
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.vertex_color_use_as_albedo = true
	_bolt_node.material_override = m
	_bolt_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_bolt_node.extra_cull_margin = 100.0
	add_child(_bolt_node)


func _process(p_delta: float) -> void:
	var delta: float = p_delta / maxf(Engine.time_scale, 0.05)   # roda em tempo real mesmo em câmera lenta
	_t += delta
	if _t >= life:
		queue_free()
		return
	if target != null and is_instance_valid(target):
		_center = target.global_position
	var fade_in: float = clampf(_t / 0.35, 0.0, 1.0)
	var fade_out: float = clampf((life - _t) / 0.5, 0.0, 1.0)
	var env: float = fade_in * fade_out
	if kind == "lightning":
		_update_lightning(delta, env)
		return
	var cam: Camera3D = get_viewport().get_camera_3d()
	var cbasis: Basis = cam.global_transform.basis if cam != null else Basis.IDENTITY
	var r0: float = float(cfg.get("radius", 2.0))
	var h0: float = float(cfg.get("h0", 0.0))
	var h1: float = float(cfg.get("h1", 3.0))
	var speed: float = float(cfg.get("speed", 2.0))
	var rise: float = float(cfg.get("rise", 0.4))
	for it: Dictionary in _items:
		var node: MeshInstance3D = it["node"]
		var mat: StandardMaterial3D = it["mat"]
		var a: float = float(it["a"])
		var ph: float = float(it["ph"])
		var pos: Vector3 = _center
		var alpha: float = env
		var scl: float = float(it["sz"])
		match kind:
			"orbit":
				a += speed * _t * float(it["rs"])
				var f: float = fmod(ph + _t * rise, 1.0)
				var r: float = r0 * (0.75 + 0.25 * sin(_t * 2.0 + ph * 6.0))
				pos += Vector3(cos(a) * r, h0 + (h1 - h0) * f, sin(a) * r)
				alpha *= sin(f * PI)
			"rain":
				var f2: float = fmod(ph + _t * rise, 1.0)
				var r2: float = r0 * float(it["rs"])
				pos += Vector3(cos(a + _t * 0.6) * r2, h1 - (h1 - h0) * f2, sin(a + _t * 0.6) * r2)
				alpha *= sin(f2 * PI) * 1.2
			"spiral":
				var k: float = clampf(_t / maxf(life * 0.8, 0.1), 0.0, 1.0)
				var r3: float = r0 * (1.25 - 0.9 * k) * float(it["rs"])
				var a3: float = a + speed * _t * 1.4
				pos += Vector3(cos(a3) * r3, h0 + (h1 - h0) * (0.2 + 0.8 * fmod(ph + k * 0.7, 1.0)), sin(a3) * r3)
				scl *= 1.0 + 0.6 * k
			"burst":
				var tb: float = _t
				pos += Vector3(float(it["vx"]) * r0 * tb * 0.5, 1.0 + float(it["vy"]) * 5.0 * tb - 4.0 * tb * tb, float(it["vz"]) * r0 * tb * 0.5)
				alpha *= clampf(1.0 - tb / life, 0.0, 1.0)
				scl *= 1.0 + tb * 0.5
			"flash":
				# cortes: cada sprite acende por ~0.2 s num instante aleatório
				var t0: float = float(it["t0"])
				var lt: float = (_t - t0) / 0.22
				if lt < 0.0 or lt > 1.0:
					alpha = 0.0
				else:
					alpha = sin(lt * PI)
					scl *= 0.6 + lt * 0.9
				pos += Vector3(cos(a) * r0 * 0.6, h0 + (h1 - h0) * ph, sin(a) * r0 * 0.6)
		var bs: Basis = cbasis * Basis(Vector3.BACK, float(it["rot"]) + float(it["spin"]) * _t) * Basis.from_scale(Vector3(scl, scl, scl))
		node.global_transform = Transform3D(bs, pos)
		var c: Color = mat.albedo_color
		c.a = clampf(alpha, 0.0, 1.0) * 0.9
		mat.albedo_color = c


# ---------------------------------------------------------------- raios

func _update_lightning(delta: float, env: float) -> void:
	_bolt_timer -= delta
	if _bolt_timer <= 0.0:
		_bolt_timer = 0.14 if Config.quality_level == Config.Quality.LOW else (0.10 if Config.quality_level == Config.Quality.MEDIUM else 0.07)
		_bolts.clear()
		var n: int = clampi(int(round(float(cfg.get("bolts", 3)) * intensity * _quality_scale())), 1, 6)
		var height: float = float(cfg.get("height", 15.0))
		for i: int in range(maxi(n, 1)):
			var ang: float = randf() * TAU
			var off: float = randf_range(0.3, 3.2)
			var top: Vector3 = _center + Vector3(cos(ang) * (off + 2.0), height, sin(ang) * (off + 2.0))
			var bottom: Vector3 = _center + Vector3(cos(ang) * off * 0.6, 0.2, sin(ang) * off * 0.6)
			_bolts.append(_jag(top, bottom, 8 if Config.quality_level == Config.Quality.LOW else 10, 1.2))
	_bolt_mesh.clear_surfaces()
	var cam: Camera3D = get_viewport().get_camera_3d()
	var fwd: Vector3 = -cam.global_transform.basis.z if cam != null else Vector3.FORWARD
	var flick: float = 0.55 + 0.45 * absf(sin(_t * 60.0))
	var a: float = env * flick
	for pts: Array in _bolts:
		_ribbon(pts, fwd, 0.34, Color(col.r, col.g, col.b, a * 0.35))
		_ribbon(pts, fwd, 0.13, Color(1.0, 1.0, 1.0, a))


func _jag(a: Vector3, b: Vector3, steps: int, jitter: float) -> Array:
	var pts: Array = []
	for i: int in range(steps + 1):
		var f: float = float(i) / float(steps)
		var p: Vector3 = a.lerp(b, f)
		if i > 0 and i < steps:
			p += Vector3(randf_range(-jitter, jitter), randf_range(-0.3, 0.3), randf_range(-jitter, jitter))
		pts.append(p)
	return pts


func _ribbon(pts: Array, fwd: Vector3, width: float, c: Color) -> void:
	_bolt_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i: int in range(pts.size()):
		var p: Vector3 = pts[i]
		var d: Vector3 = (pts[mini(i + 1, pts.size() - 1)] as Vector3) - (pts[maxi(i - 1, 0)] as Vector3)
		var side: Vector3 = d.cross(fwd).normalized() * width
		_bolt_mesh.surface_set_color(c)
		_bolt_mesh.surface_add_vertex(p - side)
		_bolt_mesh.surface_set_color(c)
		_bolt_mesh.surface_add_vertex(p + side)
	_bolt_mesh.surface_end()
