extends Control
## A scaled 2D cutting table. Selection is shared with the 3D seam inspector.
signal panel_selected(index: int)
const COLORS := [Color("#e6a171"), Color("#95c1ae"), Color("#e5c76d"), Color("#91b4d7")]
var pattern
var selected := 0
var seam_selected := -1
var points := PackedVector2Array()
var show_mesh := false
var show_pins := true
var boxes: Array[Rect2] = []
var table_rect := Rect2()

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	resized.connect(queue_redraw)

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("#181c1b"))
	var side := minf(size.x - 24, size.y - 44)
	if side <= 20 or pattern == null:
		return
	table_rect = Rect2((size - Vector2.ONE * side) * 0.5, Vector2.ONE * side)
	for i in range(21):
		var x := table_rect.position.x + side * i / 20
		var y := table_rect.position.y + side * i / 20
		var c := Color("#353d39") if i % 5 == 0 else Color("#252d29")
		draw_line(Vector2(x, table_rect.position.y), Vector2(x, table_rect.end.y), c)
		draw_line(Vector2(table_rect.position.x, y), Vector2(table_rect.end.x, y), c)
	points = pattern.atlas()
	for i in points.size():
		points[i] = table_rect.position + points[i] * side
	boxes.clear()
	for i in pattern.panels.size():
		var panel: Dictionary = pattern.panels[i]
		var poly := PackedVector2Array()
		for j in pattern.outline(panel): poly.append(points[j])
		var box := Rect2(poly[0], Vector2.ZERO)
		for p in poly: box = box.expand(p)
		boxes.append(box.grow(8))
		var ink: Color = COLORS[i]
		draw_colored_polygon(poly, Color(ink, 0.16 if i == selected else 0.07))
		poly.append(poly[0])
		draw_polyline(poly, ink, 2.5 if i == selected else 1.2, true)
		if show_mesh:
			for r in panel.rows:
				for c in panel.cols:
					var v: int = panel.start + r * panel.cols + c
					if c + 1 < panel.cols: draw_line(points[v], points[v + 1], Color(ink, 0.27))
					if r + 1 < panel.rows: draw_line(points[v], points[v + panel.cols], Color(ink, 0.27))
		if i == selected:
			for j in pattern.outline(panel): draw_circle(points[j], 2.0, ink)
		if show_pins:
			for j in range(panel.start, panel.start + panel.count):
				if pattern.pin[j] > 0.0:
					draw_circle(points[j], 3.2, Color("#f0eee3"))
		var font := get_theme_default_font()
		draw_string(font, Vector2(box.position.x, box.position.y - 7), panel.name, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, ink)
	if seam_selected >= 0 and seam_selected < pattern.seams.size():
		var seam: Dictionary = pattern.seams[seam_selected]
		var ink := Color("#e5e9e2") if seam.closed else Color("#e16b58")
		for i in seam.a.size():
			var a := points[seam.a[i]]
			var b := points[seam.b[i]]
			draw_dashed_line(a, b, Color(ink, 0.65), 1.2, 5.0)
			draw_circle(a, 3.0, ink)
			draw_circle(b, 3.0, ink)

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		for i in boxes.size():
			if boxes[i].has_point(event.position):
				panel_selected.emit(i)
				accept_event()
				break
