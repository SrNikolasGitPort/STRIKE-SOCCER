extends Control
## Tarja de transmissão desenhada em tela, independente da renderização 3D.

const DISPLAY_FONT = preload("res://assets/fonts/Inter-ExtraBold.otf")
const UI_KIT = preload("res://scripts/ui/ui_kit.gd")

var _heading: String
var _title: String
var _accent: Color
var _total: float = 1.0
var _elapsed: float


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	hide()


func present(heading: String, title: String, accent: Color, duration: float) -> void:
	_heading = heading
	_title = title
	_accent = accent
	_total = maxf(duration, 0.1)
	_elapsed = 0.0
	show()
	queue_redraw()


func _process(delta: float) -> void:
	if not visible or get_tree().paused:
		return
	_elapsed += delta / maxf(Engine.time_scale, 0.05)
	queue_redraw()


func _draw() -> void:
	var fade: float = minf(smoothstep(0.0, 0.16, _elapsed), 1.0 - smoothstep(_total - 0.25, _total, _elapsed))
	var inset: Vector4 = UI_KIT.safe_inset(get_viewport())
	var left: float = inset.x + 34.0 - (1.0 - fade) * 24.0
	var top: float = size.y - 194.0 - inset.w
	var w: float = minf(560.0, size.x - inset.x - inset.z - 72.0)
	if w < 160.0:
		return
	var base: Vector2 = Vector2(left, top)
	draw_colored_polygon(PackedVector2Array([base, base + Vector2(w, 0), base + Vector2(w - 36, 96), base + Vector2(0, 96)]), Color(0.027, 0.046, 0.078, fade * 0.95))
	draw_rect(Rect2(base, Vector2(5, 96)), Color(_accent, fade))
	draw_string(DISPLAY_FONT, base + Vector2(20, 30), _heading, HORIZONTAL_ALIGNMENT_LEFT, w - 55, 17, Color(_accent.lightened(0.32), fade))
	var font_size: int = 37
	var text_width: float = DISPLAY_FONT.get_string_size(_title, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	if text_width > w - 64.0:
		font_size = maxi(18, int(float(font_size) * (w - 64.0) / text_width))
	draw_string(DISPLAY_FONT, base + Vector2(20, 74), _title, HORIZONTAL_ALIGNMENT_LEFT, w - 55, font_size, Color(0.94, 0.98, 1.0, fade))
	draw_rect(Rect2(base + Vector2(20, 89), Vector2((w - 60.0) * clampf(1.0 - _elapsed / _total, 0.0, 1.0), 2)), Color(_accent, fade * 0.84))
