extends RigidBody3D
## Bola de futebol: física responsiva (quique, atrito, arrasto, efeito/Magnus).
## No online (M5) esta simulação roda SOMENTE no servidor autoritativo.

var _radius: float
var _magnus_k: float
var _kick_dir: Vector3 = Vector3.ZERO
var _curve_max: float = 0.6   # rad: limite de desvio vs direção do chute
var _max_speed: float
var _trail: MeshInstance3D
var _fx_trail: CPUParticles3D


func _ready() -> void:
	add_to_group("ball")
	_radius = Config.f("ball.radius")
	_magnus_k = Config.f("ball.magnus_k")
	_max_speed = Config.f("ball.max_speed")

	mass = Config.f("ball.mass")
	linear_damp = Config.f("ball.linear_damp")
	angular_damp = Config.f("ball.angular_damp")
	continuous_cd = true
	_build_blob()
	can_sleep = false
	collision_layer = 4
	collision_mask = 1
	var pm: PhysicsMaterial = PhysicsMaterial.new()
	pm.bounce = Config.f("ball.bounce")
	pm.friction = Config.f("ball.friction")
	physics_material_override = pm

	var shape: CollisionShape3D = CollisionShape3D.new()
	var sphere: SphereShape3D = SphereShape3D.new()
	sphere.radius = _radius
	shape.shape = sphere
	add_child(shape)

	var visual: MeshInstance3D = MeshInstance3D.new()
	var mesh: SphereMesh = SphereMesh.new()
	mesh.radius = _radius
	mesh.height = _radius * 2.0
	mesh.radial_segments = 24
	mesh.rings = 12
	visual.mesh = mesh
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(0.97, 0.97, 0.97)
	mat.roughness = 0.55
	visual.material_override = mat
	add_child(visual)
	_build_trail()

	# Marcador de "gomos" escuros para a rotação ficar legível.
	for i: int in range(6):
		var patch: MeshInstance3D = MeshInstance3D.new()
		var pm_mesh: SphereMesh = SphereMesh.new()
		pm_mesh.radius = _radius * 0.3
		pm_mesh.height = _radius * 0.6
		pm_mesh.radial_segments = 8
		pm_mesh.rings = 4
		patch.mesh = pm_mesh
		var dark: StandardMaterial3D = StandardMaterial3D.new()
		dark.albedo_color = Color(0.1, 0.12, 0.2)
		patch.material_override = dark
		var dir: Vector3 = Vector3.ZERO
		match i:
			0: dir = Vector3.UP
			1: dir = Vector3.DOWN
			2: dir = Vector3.LEFT
			3: dir = Vector3.RIGHT
			4: dir = Vector3.FORWARD
			_: dir = Vector3.BACK
		patch.position = dir * _radius * 0.86
		add_child(patch)


func _build_trail() -> void:
	_fx_trail = CPUParticles3D.new()
	_fx_trail.amount = 48
	_fx_trail.lifetime = 0.5
	_fx_trail.local_coords = false
	_fx_trail.emitting = false
	_fx_trail.direction = Vector3.UP
	_fx_trail.spread = 180.0
	_fx_trail.initial_velocity_min = 0.0
	_fx_trail.initial_velocity_max = 0.4
	_fx_trail.gravity = Vector3.ZERO
	_fx_trail.color = Color(1.0, 1.0, 1.0, 0.8)
	var ramp: Gradient = Gradient.new()
	ramp.set_color(0, Color(1.0, 1.0, 1.0, 0.9))
	ramp.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	_fx_trail.color_ramp = ramp
	var curve: Curve = Curve.new()
	curve.add_point(Vector2(0.0, 1.0))
	curve.add_point(Vector2(1.0, 0.1))
	_fx_trail.scale_amount_curve = curve
	var q: QuadMesh = QuadMesh.new()
	q.size = Vector2(0.55, 0.55)
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.vertex_color_use_as_albedo = true
	if ResourceLoader.exists("res://assets/textures/vfx/glow.png"):
		m.albedo_texture = load("res://assets/textures/vfx/glow.png") as Texture2D
	q.material = m
	_fx_trail.mesh = q
	add_child(_fx_trail)


## Rastro luminoso: aparece em chutes fortes/curvos, na cor do chutador.
func _update_trail() -> void:
	if _fx_trail == null:
		return
	var sp: float = linear_velocity.length()
	var curved: float = clampf(absf(angular_velocity.y) / 30.0, 0.0, 1.0)
	_fx_trail.emitting = sp > 13.0 or (sp > 8.0 and curved > 0.4)
	if _fx_trail.emitting:
		var base: Color = get_meta("trail_color", Color(1.0, 1.0, 1.0)) as Color
		_fx_trail.color = Color(base.r, base.g, base.b, clampf(0.45 + sp / 40.0 + curved * 0.3, 0.0, 1.0))
		# mudar "amount" realoca o buffer de partículas: só troca entre 2 valores, nunca todo quadro
		var want_amount: int = 64 if curved > 0.5 else 36
		if _fx_trail.amount != want_amount:
			_fx_trail.amount = want_amount


var _blob: MeshInstance3D = null


## Sombra "blob" sob a bola: leitura de altura mesmo com sombras desligadas (qualidade baixa).
func _build_blob() -> void:
	_blob = MeshInstance3D.new()
	var q: QuadMesh = QuadMesh.new()
	q.size = Vector2(1.0, 1.0)
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0.0, 0.0, 0.0, 0.5)
	var gp: String = "res://assets/textures/vfx/glow.png"
	if ResourceLoader.exists(gp):
		m.albedo_texture = load(gp)
	q.material = m
	_blob.mesh = q
	_blob.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	_blob.top_level = true
	_blob.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_blob)


func _update_blob() -> void:
	if _blob == null:
		return
	var h: float = maxf(global_position.y - _radius, 0.0)
	var sc: float = clampf(0.9 / (1.0 + h * 0.35), 0.25, 0.9)
	_blob.global_position = Vector3(global_position.x, 0.03, global_position.z)
	_blob.scale = Vector3(sc, sc, sc)
	(_blob.mesh as QuadMesh).material.set("albedo_color", Color(0.0, 0.0, 0.0, clampf(0.55 / (1.0 + h * 0.5), 0.1, 0.55)))


func _physics_process(delta: float) -> void:
	_update_trail()
	# Efeito (Magnus simplificado): só o giro vertical (curva lateral) gera força.
	var v: Vector3 = linear_velocity
	var spin_y: float = angular_velocity.y
	_update_blob()
	var turn_ok: bool = true
	if _kick_dir != Vector3.ZERO:
		var vh: Vector3 = Vector3(v.x, 0.0, v.z)
		if vh.length() > 0.5:
			turn_ok = absf(_kick_dir.signed_angle_to(vh.normalized(), Vector3.UP)) < _curve_max
	if turn_ok and v.length() > 1.0 and absf(spin_y) > 0.5:
		apply_central_force(Vector3(0.0, spin_y, 0.0).cross(v) * _magnus_k)
	# Arrasto quadrático no ar + resistência de rolagem no chão (bola corre mais natural).
	var sp: float = linear_velocity.length()
	if sp > 0.2:
		var grounded: bool = global_position.y <= _radius + 0.06
		var decel: float = Config.f("ball.air_drag") * sp * sp
		if grounded:
			decel += Config.f("ball.roll_resist")
		linear_velocity -= linear_velocity.normalized() * minf(decel * delta, sp)
	# Física de rolagem: no chão a bola rola sem deslizar (giro acompanha a velocidade) e
	# quicadinhas minúsculas são absorvidas (nada de bola "tremendo" no gramado).
	if global_position.y <= _radius + 0.05:
		var vh: Vector3 = Vector3(linear_velocity.x, 0.0, linear_velocity.z)
		var roll: Vector3 = Vector3.UP.cross(vh) / _radius
		angular_velocity.x = lerpf(angular_velocity.x, roll.x, 0.2)
		angular_velocity.z = lerpf(angular_velocity.z, roll.z, 0.2)
		if absf(linear_velocity.y) < 1.1:
			linear_velocity.y = 0.0
		angular_velocity.y *= 0.985   # o efeito perde força ao contato com a grama
	if linear_velocity.length() > _max_speed:
		linear_velocity = linear_velocity.normalized() * _max_speed


## Chuta a bola. `direction` é normalizada; `spin_y` gera efeito lateral (curva).
func kick(direction: Vector3, speed: float, spin_y: float = 0.0) -> void:
	var dir: Vector3 = direction.normalized()
	_kick_dir = Vector3(dir.x, 0.0, dir.z).normalized()
	linear_velocity = dir * speed
	# Giro visual de rolagem + giro vertical (efeito).
	angular_velocity = Vector3.UP.cross(dir) * (speed / _radius) * 0.35 + Vector3(0.0, spin_y, 0.0)


func reset_to(pos: Vector3) -> void:
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(Basis.IDENTITY, pos))
	PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.ZERO)
	PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3.ZERO)
