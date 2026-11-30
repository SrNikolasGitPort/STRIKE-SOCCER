extends Node
## Resolução dinâmica com limites definidos pela qualidade escolhida.
## A interface continua na resolução nativa; apenas a renderização 3D é ajustada.

const LOW_MIN_SCALE: float = 0.52
const MEDIUM_MIN_SCALE: float = 0.62
const HIGH_MIN_SCALE: float = 0.72
const TARGET_FPS_MOBILE: float = 50.0
const TARGET_FPS_DESKTOP: float = 58.0
const SAMPLE_INTERVAL: float = 1.5
const DOWN_STEP: float = 0.06
const UP_STEP: float = 0.025
const RECOVERY_MARGIN: float = 10.0

var _acc: float = 0.0
var _scale: float = 1.0
var _max_scale: float = 1.0
var _min_scale: float = MEDIUM_MIN_SCALE
var _enabled: bool = true
var _last_quality: int = -1
var _last_quality: int = -1


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_enabled = DisplayServer.get_name() != "headless"
	_configure_quality_limits()
	_last_quality = Config.quality_level
	_scale = _max_scale
	_apply()


func _configure_quality_limits() -> void:
	match Config.quality_level:
		Config.Quality.LOW:
			_max_scale = Config.f("quality.low_scale_3d")
			_min_scale = minf(LOW_MIN_SCALE, _max_scale)
		Config.Quality.MEDIUM:
			_max_scale = Config.f("quality.medium_scale_3d")
			_min_scale = minf(MEDIUM_MIN_SCALE, _max_scale)
		_:
			_max_scale = Config.f("quality.high_scale_3d")
			_min_scale = minf(HIGH_MIN_SCALE, _max_scale)
	_scale = clampf(_scale, _min_scale, _max_scale)


func _process(delta: float) -> void:
	if not _enabled:
		return
	if Config.quality_level != _last_quality:
		_configure_quality_limits()
		_last_quality = Config.quality_level
		_apply()
	if Config.quality_level != _last_quality:
		_configure_quality_limits()
		_last_quality = Config.quality_level
		_apply()
	if not bool(Game.settings.get("dyn_res", true)):
		if absf(_scale - _max_scale) > 0.001:
			_scale = _max_scale
			_apply()
		return
	_acc += delta
	if _acc < SAMPLE_INTERVAL:
		return
	_acc = 0.0
	var fps: float = Engine.get_frames_per_second()
	var cap: float = float(Engine.max_fps) if Engine.max_fps > 0 else 60.0
	var platform_target: float = TARGET_FPS_MOBILE if OS.has_feature("mobile") else TARGET_FPS_DESKTOP
	var target: float = minf(platform_target, cap * 0.85)
	var old: float = _scale
	if fps < target - 2.0:
		_scale = maxf(_scale - DOWN_STEP, _min_scale)
	elif fps > target + RECOVERY_MARGIN:
		_scale = minf(_scale + UP_STEP, _max_scale)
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
