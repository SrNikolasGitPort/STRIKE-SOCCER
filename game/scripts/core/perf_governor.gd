extends Node
## Resolução dinâmica: se o FPS cai, reduz a escala de renderização 3D (a UI continua nítida);
## quando o aparelho folga, sobe de volta. Mantém o jogo fluido em celulares fracos.

const MIN_SCALE: float = 0.6
const MAX_SCALE: float = 1.0
const TARGET_FPS: float = 50.0

var _acc: float = 0.0
var _scale: float = 1.0
var _enabled: bool = true


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_enabled = DisplayServer.get_name() != "headless"
	if OS.has_feature("mobile"):
		_scale = 0.9
		_apply()


func _process(delta: float) -> void:
	if not _enabled:
		return
	if not bool(Game.settings.get("dyn_res", true)):
		if _scale < 1.0:
			_scale = 1.0
			_apply()
		return
	_acc += delta
	if _acc < 1.5:
		return
	_acc = 0.0
	var fps: float = Engine.get_frames_per_second()
	var cap: float = float(Engine.max_fps) if Engine.max_fps > 0 else 60.0
	var want: float = minf(TARGET_FPS, cap * 0.85)
	var old: float = _scale
	if fps < want:
		_scale = maxf(_scale - 0.08, MIN_SCALE)
	elif fps > want + 8.0:
		_scale = minf(_scale + 0.04, MAX_SCALE)
	if absf(_scale - old) > 0.001:
		_apply()


func _apply() -> void:
	var vp: Viewport = get_viewport()
	if vp != null:
		vp.scaling_3d_scale = _scale


func current_scale() -> float:
	return _scale


func _exit_tree() -> void:
	var vp: Viewport = get_viewport()
	if vp != null:
		vp.scaling_3d_scale = 1.0
