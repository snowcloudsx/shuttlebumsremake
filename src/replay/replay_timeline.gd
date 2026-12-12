class_name ReplayTimeline
extends Control
## The replay's timeline bar: the playhead, the ride's speed as a faint graph, markers for every
## jump (yellow, width = airtime) and crash (red), camera cuts (blue), keyframes (teal diamonds),
## slow motion and the trim range. Click or drag to scrub (emits `seek`).
## RideReplay fills in the fields and calls queue_redraw().

signal seek(t: float)

var total := 1.0
var playhead := 0.0
var run_starts: Array[float] = []
var cuts: Array = []                    # [{t, cam}]
var slow: Array = []                    # [Vector2(t0, t1)]
var trim := Vector2(-1, -1)
var events: Array = []                  # [{kind: "jump" / "crash", t0, t1}]
var keys: Array = []                    # [{t, ...}]
var graph := PackedVector2Array()       # (t, 0..1 speed) samples
var loop := false


func _gui_input(event: InputEvent) -> void:
	var press: bool = event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed
	var drag: bool = event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0
	if press or drag:
		seek.emit(clampf(event.position.x / maxf(size.x, 1.0), 0.0, 1.0) * total)
		accept_event()


## x position of time t on the bar.
func _x(t: float) -> float:
	return clampf(t / maxf(total, 0.001), 0.0, 1.0) * size.x


func _draw() -> void:
	var mid := size.y * 0.5 + 4.0
	# speed graph behind the bar
	if graph.size() > 1:
		var pts := PackedVector2Array()
		for g in graph:
			pts.append(Vector2(_x(g.x), mid - 5.0 - g.y * (mid - 7.0)))
		draw_polyline(pts, Color(1, 1, 1, 0.3), 1.5, true)
	draw_rect(Rect2(0, mid - 3, size.x, 6), Color(1, 1, 1, 0.22))
	for r: Vector2 in slow:
		draw_rect(Rect2(_x(r.x), mid - 5, maxf(_x(r.y) - _x(r.x), 2.0), 10), Color("#f2c94c", 0.55))
	draw_rect(Rect2(0, mid - 3, _x(playhead), 6), Color(1, 1, 1, 0.55))
	for e: Dictionary in events:
		var x0 := _x(e.t0)
		if e.kind == "jump":
			var w := maxf(_x(e.t1) - x0, 3.0)
			draw_rect(Rect2(x0, mid - 3, w, 6), Color("#ffd166", 0.95))
			draw_colored_polygon(PackedVector2Array([Vector2(x0 + w * 0.5 - 4, mid + 13), Vector2(x0 + w * 0.5 + 4, mid + 13),
				Vector2(x0 + w * 0.5, mid + 7)]), Color("#ffd166"))
		else:
			var c := Color("#ff5a5a")
			draw_line(Vector2(x0 - 4, mid + 7), Vector2(x0 + 4, mid + 15), c, 2.0)
			draw_line(Vector2(x0 + 4, mid + 7), Vector2(x0 - 4, mid + 15), c, 2.0)
	for t: float in run_starts:
		draw_line(Vector2(_x(t), mid - 9), Vector2(_x(t), mid + 9), Color(1, 1, 1, 0.85), 2.0)
	for c: Dictionary in cuts:
		var x := _x(c.t)
		draw_colored_polygon(PackedVector2Array([Vector2(x - 5, mid - 15), Vector2(x + 5, mid - 15),
			Vector2(x, mid - 8)]), Color("#3d8bff"))
	for k: Dictionary in keys:
		var x := _x(k.t)
		draw_colored_polygon(PackedVector2Array([Vector2(x, mid - 19), Vector2(x + 5, mid - 14), Vector2(x, mid - 9),
			Vector2(x - 5, mid - 14)]), Color("#4fd6c4"))
	if keys.size() > 1:
		draw_line(Vector2(_x(keys[0].t), mid - 14), Vector2(_x(keys[-1].t), mid - 14), Color("#4fd6c4", 0.45), 2.0)
	if trim.x >= 0.0:
		for t: float in [trim.x, trim.y]:
			var x := _x(t)
			draw_line(Vector2(x, mid - 13), Vector2(x, mid + 13), Color("#f08a3c"), 3.0)
		draw_rect(Rect2(_x(trim.x), mid + 7, _x(trim.y) - _x(trim.x), 3), Color("#f08a3c", 0.8))
	var px := _x(playhead)
	draw_line(Vector2(px, mid - 16), Vector2(px, mid + 16), Color("#f08a3c"), 3.0)
