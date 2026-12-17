extends Control
## Fundo vetorial estático: clima de arena sem custo de partículas no menu.


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


func _draw() -> void:
	var w: float = size.x
	var h: float = size.y
	if w <= 0.0 or h <= 0.0:
		return
	draw_polygon(PackedVector2Array([Vector2.ZERO, Vector2(w, 0), Vector2(w, h), Vector2(0, h)]),
		PackedColorArray([Color("080e20"), Color("142d49"), Color("081625"), Color("060b18")]))
	# Faixas diagonais e linhas de campo sugerem movimento, mesmo em aparelhos modestos.
	draw_colored_polygon(PackedVector2Array([Vector2(w * 0.52, 0), Vector2(w * 0.69, 0), Vector2(w * 0.39, h), Vector2(w * 0.22, h)]), Color(0.16, 0.55, 0.92, 0.06))
	draw_colored_polygon(PackedVector2Array([Vector2(w * 0.85, 0), Vector2(w, 0), Vector2(w * 0.72, h), Vector2(w * 0.58, h)]), Color(0.25, 0.75, 1.0, 0.035))
	var center: Vector2 = Vector2(w * 0.76, h * 0.49)
	var radius: float = minf(w, h) * 0.42
	for i: int in range(3):
		draw_arc(center, radius + float(i) * 14.0, -2.35, 0.9, 80, Color(0.3, 0.8, 1.0, 0.11 - float(i) * 0.025), 2.0, true)
	draw_line(Vector2(w * 0.57, h * 0.83), Vector2(w, h * 0.83), Color(0.45, 0.78, 1.0, 0.12), 2.0)
	for i: int in range(11):
		var x: float = w * 0.56 + float(i) * w * 0.045
		draw_line(Vector2(x, h * 0.83), Vector2(w * 0.78 + (x - w * 0.78) * 2.5, h), Color(0.45, 0.78, 1.0, 0.07), 1.0)
