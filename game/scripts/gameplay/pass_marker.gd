extends Node3D
## QOL: marcador sobre o companheiro que receberia o passe (só para quem joga e está com a bola).

var arena: Node = null
var _mi: MeshInstance3D
var _mat: StandardMaterial3D
var _acc: float = 0.0
var _mate: Node = null


func _ready() -> void:
	_mi = MeshInstance3D.new()
	var q: QuadMesh = QuadMesh.new()
	q.size = Vector2(0.9, 0.9)
	_mat = StandardMaterial3D.new()
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_mat.no_depth_test = true
	var path: String = "res://assets/textures/vfx/star.png"
	if ResourceLoader.exists(path):
		_mat.albedo_texture = load(path)
	_mat.albedo_color = Color(0.4, 1.0, 0.6, 0.9)
	q.material = _mat
	_mi.mesh = q
	_mi.visible = false
	_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mi)


func _process(delta: float) -> void:
	_mi.visible = false
	if arena == null or not bool(Game.settings.get("pass_marker", true)):
		return
	var h: Node = arena.get("human")
	if h == null or bool(h.get("puppet")) or int(arena.get("state")) != 0:
		return
	if not bool(h.call("ball_in_range", 0.8)):
		return
	_acc -= delta
	if _acc <= 0.0:
		_acc = 0.15
		_mate = arena.call("best_pass_mate", h) if arena.has_method("best_pass_mate") else null
	if _mate == null or not is_instance_valid(_mate):
		return
	var t: float = float(Time.get_ticks_msec()) / 1000.0
	_mi.global_position = (_mate as Node3D).global_position + Vector3(0.0, 1.9 + 0.12 * sin(t * 6.0), 0.0)
	_mi.visible = true
