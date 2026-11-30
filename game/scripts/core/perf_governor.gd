extends Node
## Governador de desempenho (celulares fracos e médios).
## 1) Resolução dinâmica: se o FPS cai, reduz a escala de renderização 3D (a UI continua nítida);
##    quando o aparelho folga, sobe de volta até o teto do nível de qualidade.
## 2) Se mesmo na escala mínima o FPS não se sustenta, desce UM nível de qualidade (sombra real ->
##    blob, brilho/neblina off...) e memoriza o piso ("perf_level") para as próximas partidas.
##    Só age no modo Automático; quem escolheu a qualidade na mão não é alterado.

const MIN_SCALE: float = 0.55
const WARMUP_S: float = 5.0      # ignora o início (carregamento / compilação de shaders)
const SAMPLE_S: float = 1.5
const STEPDOWN_SAMPLES: int = 3  # amostras seguidas ruins na escala mínima antes de baixar o nível

var _acc: float = 0.0
var _warm: float = 0.0
var _scale: float = 1.0
var _cap: float = 1.0
var _bad: int = 0
var _lvl: int = 0
var _enabled: bool = true


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_enabled = DisplayServer.get_name() != "headless"
	_lvl = Config.quality_level
	_cap = Config.level_scale(Config.quality_level)
	_scale = _cap if not OS.has_feature("mobile") else minf(_cap, 0.9)
	_apply()


func _process(delta: float) -> void:
	if not _enabled:
		return
	if get_tree().paused:
		return
	if Config.quality_level != _lvl:   # troca manual (tecla de qualidade) ou passo do governador
		_lvl = Config.quality_level
		_cap = Config.level_scale(_lvl)
		_scale = minf(_scale, _cap)
		_apply()
	if not bool(Game.settings.get("dyn_res", true)):
		if absf(_scale - _cap) > 0.001:
			_scale = _cap
			_apply()
		return
	_warm += delta
	if _warm < WARMUP_S:
		return
	_acc += delta
	if _acc < SAMPLE_S:
		return
	_acc = 0.0
	var fps: float = Engine.get_frames_per_second()
	var cap_fps: float = float(Engine.max_fps) if Engine.max_fps > 0 else 60.0
	var target: float = Config.f("quality.target_fps_mobile") if OS.has_feature("mobile") else 50.0
	var want: float = minf(target, cap_fps * 0.85)
	var old: float = _scale
	if fps < want:
		if _scale > MIN_SCALE + 0.001:
			_scale = maxf(_scale - 0.08, MIN_SCALE)
			_bad = 0
		else:
			_bad += 1
			if _bad >= STEPDOWN_SAMPLES:
				_bad = 0
				_step_down()
	elif fps > want + 8.0:
		_bad = 0
		_scale = minf(_scale + 0.04, _cap)
	else:
		_bad = 0
	if absf(_scale - old) > 0.001:
		_apply()


func _step_down() -> void:
	if int(Game.settings.get("quality", -1)) >= 0:
		return   # qualidade escolhida manualmente
	var lvl: int = Config.quality_level
	if lvl <= Config.Quality.LOW:
		return
	var arena: Node = get_parent()
	if arena == null or not arena.has_method("set_quality_runtime"):
		return
	lvl -= 1
	arena.call("set_quality_runtime", lvl)
	Game.settings["perf_level"] = lvl
	Game.save_game()
	_lvl = lvl
	_cap = Config.level_scale(lvl)
	_scale = minf(_scale + 0.1, _cap)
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
