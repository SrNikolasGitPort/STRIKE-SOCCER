extends Node
## Autoload "Config": carrega os valores balanceáveis de res://data/config/*.json.
## Nenhum número mágico no código de gameplay: tudo vem daqui (Config.f("secao.chave")).

const VERSION: String = "1.0.0-rc4"
const GAMEPLAY_PATH: String = "res://data/config/gameplay.json"
const RARITIES_PATH: String = "res://data/config/rarities.json"
const CHARACTERS_DIR: String = "res://data/characters/"

enum Quality { LOW, MEDIUM, HIGH }

var _gameplay: Dictionary = {}
var _rarities: Dictionary = {}
var quality_level: int = Quality.MEDIUM
var _cache: Dictionary = {}   # caminho -> float (evita split/alocação a cada chamada em loops quentes)


func _ready() -> void:
	_gameplay = _load_json(GAMEPLAY_PATH)
	_rarities = _load_json(RARITIES_PATH)
	if OS.has_feature("mobile"):
		# 60 FPS bastam (telas de 90/120 Hz gastam bateria/calor à toa e travam aparelho fraco)
		Engine.max_fps = 60
	quality_level = auto_level()


## Lê um float de gameplay.json usando caminho com pontos, ex.: "ball.radius".
func f(path: String) -> float:
	if _cache.has(path):
		return _cache[path]
	var value: Variant = _lookup(path)
	if value == null:
		push_error("Config: chave ausente em gameplay.json: " + path)
		return 0.0
	var out: float = float(value)
	_cache[path] = out
	return out


## Altera um valor em tempo de execução (testes/ajustes) e invalida o cache.
func set_value(path: String, value: Variant) -> void:
	var parts: PackedStringArray = path.split(".")
	var node: Variant = _gameplay
	for i: int in range(parts.size() - 1):
		if node is Dictionary and (node as Dictionary).has(parts[i]):
			node = (node as Dictionary)[parts[i]]
		else:
			return
	if node is Dictionary:
		(node as Dictionary)[parts[parts.size() - 1]] = value
		_cache.erase(path)


func _lookup(path: String) -> Variant:
	var node: Variant = _gameplay
	for part: String in path.split("."):
		if node is Dictionary and (node as Dictionary).has(part):
			node = (node as Dictionary)[part]
		else:
			return null
	return node


func rarity_color(rarity_id: String) -> Color:
	for entry: Variant in _rarities.get("rarities", []):
		var d: Dictionary = entry
		if d.get("id", "") == rarity_id:
			return Color(String(d.get("color", "#FFFFFF")))
	return Color.WHITE


func load_character(character_id: String) -> Dictionary:
	return _load_json(CHARACTERS_DIR + character_id + ".json")


## Aparelho fraco (GPU de entrada ou poucos núcleos): começa direto no Baixo.
func is_weak_device() -> bool:
	if not OS.has_feature("mobile") or DisplayServer.get_name() == "headless":
		return false
	if OS.get_processor_count() <= 4:
		return true
	var gpu: String = RenderingServer.get_video_adapter_name().to_lower()
	for tag: String in ["mali-4", "mali-t", "mali-g31", "mali-g51", "mali-g52", "powervr", "adreno (tm) 3", "adreno (tm) 4",
			"adreno (tm) 50", "adreno (tm) 51", "adreno (tm) 610", "adreno (tm) 612", "adreno (tm) 613", "adreno (tm) 615", "adreno (tm) 616"]:
		if gpu.contains(tag):
			return true
	return false


## Qualidade automática: aparelho fraco = Baixo, celular médio/bom = Médio, PC = Alto.
## "perf_level" é o piso aprendido pelo governador quando o FPS não se sustentou.
func auto_level(learned: int = 9) -> int:
	var level: int = int(f("quality.auto_desktop_level"))
	if OS.has_feature("mobile"):
		level = Quality.LOW if is_weak_device() else int(f("quality.auto_mobile_level"))
	return mini(level, learned)


## Escala 3D base do nível (o governador de FPS só reduz a partir dela).
func level_scale(level: int) -> float:
	match level:
		Quality.LOW: return f("quality.low_scale_3d")
		Quality.MEDIUM: return f("quality.medium_scale_3d")
	return f("quality.high_scale_3d")


## Aplica o nível de qualidade gráfica (Baixo/Médio/Alto) na viewport e na luz.
func apply_quality(level: int, viewport: Viewport, light: DirectionalLight3D) -> void:
	quality_level = level
	viewport.scaling_3d_scale = level_scale(level)
	viewport.msaa_3d = Viewport.MSAA_2X if level >= Quality.HIGH else Viewport.MSAA_DISABLED
	var shadow_size: int = int(f("quality.shadow_size_high"))
	if level == Quality.LOW:
		shadow_size = int(f("quality.shadow_size_low"))
	elif level == Quality.MEDIUM:
		shadow_size = int(f("quality.shadow_size_mid"))
	# Mesmo no preset Alto, celulares usam atlas limitado para evitar pressão de memória/GPU.
	if OS.has_feature("mobile"):
		shadow_size = mini(shadow_size, 1024)
	RenderingServer.directional_shadow_atlas_set_size(shadow_size, true)
	var soft_quality: int = RenderingServer.SHADOW_QUALITY_SOFT_LOW if level >= Quality.HIGH else RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW
	if OS.has_feature("mobile"):
		soft_quality = RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW
	RenderingServer.directional_soft_shadow_filter_set_quality(soft_quality)
	if light != null:
		light.shadow_enabled = level >= Quality.MEDIUM
		# sombra só no que a câmera enxerga: menos área = sombra nítida com atlas menor
		light.directional_shadow_max_distance = (65.0 if OS.has_feature("mobile") else 110.0) if level >= Quality.HIGH else 45.0
	# Sem sombra real (Baixo), os jogadores ganham sombra "blob" barata para ler a posição.
	if is_inside_tree():
		get_tree().call_group("blob_shadow", "set_visible", level == Quality.LOW)
		get_tree().call_group("jersey_detail", "set_jersey_detail", level >= Quality.MEDIUM)


func _load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("Config: arquivo não encontrado: " + path)
		return {}
	var text: String = FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		return parsed
	push_error("Config: JSON inválido: " + path)
	return {}
