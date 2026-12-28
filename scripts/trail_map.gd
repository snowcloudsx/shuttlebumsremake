class_name TrailMap
extends CanvasLayer
## The trail map (Workshop update, Stage 2): the whole map from above, shaded by the hills, with
## every saved trail in its difficulty colour, its name, the race track and where you are. Click a
## trail for its length, drop and your best time, and to ride it: to its start, race it (clock,
## ghost, leaderboard on a shared map) or open its leaderboard. Opened from the pause menu and the
## house computer. Esc / B closes it.

signal ride_to(xf: Transform3D)          # put the bike at a trail's start (free ride)
signal race_trail(id: String)            # race mode on this track ("" = the race gates)
signal board_trail(id: String)           # its leaderboard
signal closed

const SIZE := 620.0
var terrain: Terrain
var race: Race
var bike: Node3D
var _root: Control
var _map: Control
var _tex: TextureRect
var _info: VBoxContainer
var _picked := ""
var _lines: Array = []                   # [{id, pts (map px), diff, name, start}]
var _tex_key := 0


func _init() -> void:
	layer = 110
	visible = false
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.theme = UiStyle.theme()
	add_child(_root)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(center)
	var panel := PanelContainer.new()
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.07, 0.055, 0.042, 0.96)
	box.set_corner_radius_all(10)
	box.set_content_margin_all(16)
	panel.add_theme_stylebox_override("panel", box)
	center.add_child(panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	panel.add_child(row)
	_map = Control.new()
	_map.custom_minimum_size = Vector2(SIZE, SIZE)
	_map.clip_contents = true
	row.add_child(_map)
	_tex = TextureRect.new()
	_tex.set_anchors_preset(Control.PRESET_FULL_RECT)
	_tex.stretch_mode = TextureRect.STRETCH_SCALE
	_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_map.add_child(_tex)
	# the lines on a layer over the picture (a parent draws under its children)
	var over := Control.new()
	over.set_anchors_preset(Control.PRESET_FULL_RECT)
	over.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_map.add_child(over)
	_map.gui_input.connect(_map_input)
	_map = over
	_map.draw.connect(_draw_map)
	var side := VBoxContainer.new()
	side.custom_minimum_size.x = 300
	side.add_theme_constant_override("separation", 8)
	row.add_child(side)
	var title := Label.new()
	title.text = "TRAIL MAP"
	title.add_theme_font_override("font", UiStyle.heavy_font())
	title.add_theme_font_size_override("font_size", 30)
	side.add_child(title)
	_info = VBoxContainer.new()
	_info.add_theme_constant_override("separation", 6)
	_info.size_flags_vertical = Control.SIZE_EXPAND_FILL
	side.add_child(_info)
	var close := Button.new()
	close.text = "CLOSE"
	close.pressed.connect(close_map)
	side.add_child(close)


func open() -> void:
	visible = true
	_picked = ""
	_shade()
	_collect()
	_show_info()
	_map.queue_redraw()


func close_map() -> void:
	visible = false
	closed.emit()


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel") or (event is InputEventJoypadButton and event.pressed
			and (event as InputEventJoypadButton).button_index == JOY_BUTTON_B):
		close_map()
		get_viewport().set_input_as_handled()


func _to_map(x: float, z: float) -> Vector2:
	return Vector2((x + Terrain.HALF) / (Terrain.N - 1), (z + Terrain.HALF) / (Terrain.N - 1)) * SIZE


## Hill shading from the heights (lit from the north-west), tinted by the dirt.
func _shade() -> void:
	var key := hash([terrain.edit_serial, terrain.style])
	if key == _tex_key and _tex.texture:
		return
	_tex_key = key
	var step := 2
	var n := (Terrain.N - 1) / step
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	var light := Vector3(-0.6, 0.75, -0.5).normalized()
	var lo := INF
	var hi := -INF
	for k in range(0, terrain.heights.size(), 7):
		lo = minf(lo, terrain.heights[k])
		hi = maxf(hi, terrain.heights[k])
	for j in n:
		for i in n:
			var gi := i * step
			var gj := j * step
			var idx := gj * Terrain.N + gi
			var hx := terrain.heights[mini(idx + step, terrain.heights.size() - 1)] - terrain.heights[idx]
			var hz := terrain.heights[mini(idx + step * Terrain.N, terrain.heights.size() - 1)] - terrain.heights[idx]
			var nrm := Vector3(-hx, step, -hz).normalized()
			var lit := clampf(nrm.dot(light), 0.0, 1.0)
			var t := clampf((terrain.heights[idx] - lo) / maxf(hi - lo, 1.0), 0.0, 1.0)
			var base := Color(0.30, 0.42, 0.20).lerp(Color(0.62, 0.60, 0.50), t * 0.7)
			var d := clampf(terrain.dirt[idx], 0.0, 1.0)
			base = base.lerp(Color(0.66, 0.52, 0.38), d * 0.85)
			if terrain.heights[idx] < terrain.water_level:
				base = Color(0.2, 0.32, 0.42)
			img.set_pixel(i, j, base * (0.45 + 0.75 * lit))
	_tex.texture = ImageTexture.create_from_image(img)


func _collect() -> void:
	_lines.clear()
	var trails := TrailRecords.all(terrain)
	for id: String in trails:
		var r: Dictionary = trails[id]
		var pts := PackedVector2Array()
		for p: Vector3 in r.get("line", PackedVector3Array()):
			pts.append(_to_map(p.x, p.z))
		if pts.size() >= 2:
			_lines.append({"id": id, "pts": pts, "diff": int(r.get("diff", 0)), "name": str(r.get("name", "Trail"))})


func _draw_map() -> void:
	var font := UiStyle.bold_font()
	var race_d: Dictionary = terrain.editor_data.get("race", {})
	if race_d.has("start") and race_d.has("finish"):
		var a: Vector3 = race_d.start.point
		var b: Vector3 = race_d.finish.point
		_map.draw_line(_to_map(a.x, a.z), _to_map(b.x, b.z), Color(UiStyle.ACCENT_TEXT, 0.7), 2.0)
		_map.draw_circle(_to_map(a.x, a.z), 6.0, UiStyle.ACCENT)
		_map.draw_string(font, _to_map(a.x, a.z) + Vector2(8, -6), "RACE", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color.WHITE)
	for l: Dictionary in _lines:
		var col: Color = TrailRecords.DIFF_COLORS[l.diff]
		var picked: bool = l.id == _picked
		_map.draw_polyline(l.pts, Color(1, 1, 1, 0.9) if picked else Color(1, 1, 1, 0.45), 7.0 if picked else 5.0, true)
		_map.draw_polyline(l.pts, col, 4.0 if picked else 3.0, true)
		var s: Vector2 = l.pts[0]
		_symbol(s, l.diff, 7.0)
		_map.draw_string(font, s + Vector2(10, -8), l.name, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color.WHITE)
		var e: Vector2 = l.pts[l.pts.size() - 1]
		_map.draw_rect(Rect2(e - Vector2(4, 4), Vector2(8, 8)), Color(0.1, 0.1, 0.12))
	if bike and is_instance_valid(bike):
		var p := _to_map(bike.global_position.x, bike.global_position.z)
		_map.draw_circle(p, 7.0, Color.WHITE)
		_map.draw_circle(p, 5.0, UiStyle.ACCENT)
	if _lines.is_empty():
		_map.draw_string(font, Vector2(20, SIZE * 0.5), "No trails yet: build one with the Trail tool in the Workshop.",
			HORIZONTAL_ALIGNMENT_LEFT, SIZE - 40, 16, Color.WHITE)


func _symbol(at: Vector2, diff: int, r: float) -> void:
	var col: Color = TrailRecords.DIFF_COLORS[diff]
	match diff:
		0:
			_map.draw_circle(at, r + 1.5, Color.WHITE)
			_map.draw_circle(at, r, col)
		1:
			_map.draw_rect(Rect2(at - Vector2(r + 1.5, r + 1.5), Vector2(r + 1.5, r + 1.5) * 2.0), Color.WHITE)
			_map.draw_rect(Rect2(at - Vector2(r, r), Vector2(r, r) * 2.0), col)
		_:
			for k in (1 if diff == 2 else 2):
				var c := at + Vector2(0.0 if diff == 2 else (-r + 2.0 * r * k), 0.0)
				var big := PackedVector2Array([c + Vector2(0, -r - 2), c + Vector2(r + 2, 0), c + Vector2(0, r + 2), c + Vector2(-r - 2, 0)])
				_map.draw_colored_polygon(big, Color.WHITE)
				var dia := PackedVector2Array([c + Vector2(0, -r), c + Vector2(r, 0), c + Vector2(0, r), c + Vector2(-r, 0)])
				_map.draw_colored_polygon(dia, col)


func _map_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var at: Vector2 = event.position
		var best := ""
		var best_d := 14.0
		for l: Dictionary in _lines:
			var pts: PackedVector2Array = l.pts
			for k in range(1, pts.size()):
				var d := at.distance_to(Geometry2D.get_closest_point_to_segment(at, pts[k - 1], pts[k]))
				if d < best_d:
					best_d = d
					best = l.id
		_picked = best
		_show_info()
		_map.queue_redraw()


func _label(text: String, size: int, color := Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = 290
	return l


func _show_info() -> void:
	for c in _info.get_children():
		c.queue_free()
	if _picked == "":
		var n := _lines.size()
		_info.add_child(_label("%d trail%s on this map. Click one to ride it." % [n, "" if n == 1 else "s"] if n > 0
			else "Trails built with the Workshop's Trail tool show up here, with their names and difficulty.", 15, UiStyle.DIM))
		var legend := _label("●  green   ■  blue   ◆  black   ◆◆  double black", 14)
		_info.add_child(legend)
		return
	var r := TrailRecords.get_rec(terrain, _picked)
	var line: PackedVector3Array = r.get("line", PackedVector3Array())
	var length := 0.0
	for k in range(1, line.size()):
		length += line[k - 1].distance_to(line[k])
	var drop := line[0].y - line[line.size() - 1].y if line.size() > 1 else 0.0
	var head := _label(str(r.get("name", "Trail")), 24)
	head.add_theme_font_override("font", UiStyle.heavy_font())
	_info.add_child(head)
	var diff := clampi(int(r.get("diff", 0)), 0, 3)
	_info.add_child(_label(TrailRecords.DIFF_NAMES[diff].to_upper(), 15,
		TrailRecords.DIFF_COLORS[diff] if diff < 2 else Color(0.85, 0.85, 0.85)))
	_info.add_child(_label("%.0f m long  ·  %s %.0f m" % [length, "drops" if drop >= 0.0 else "climbs", absf(drop)], 15))
	var best := _best_time(_picked)
	_info.add_child(_label("Your best: %s" % (Race.fmt(best) if best > 0 else "not ridden yet"), 15, UiStyle.DIM))
	var timed := bool(r.get("timed", true))
	var go := Button.new()
	go.text = "RIDE TO THE START"
	go.pressed.connect(func() -> void:
		if line.size() >= 2:
			var dir := Vector3(line[1].x - line[0].x, 0.0, line[1].z - line[0].z).normalized()
			var p := line[0] - dir * 6.0
			p.y = terrain.get_height(p.x, p.z)
			close_map()
			ride_to.emit(Transform3D(Basis.looking_at(dir, Vector3.UP), p)))
	_info.add_child(go)
	if timed:
		var rb := Button.new()
		rb.text = "RACE IT"
		rb.pressed.connect(func() -> void:
			close_map()
			race_trail.emit(_picked))
		_info.add_child(rb)
		var bb := Button.new()
		bb.text = "LEADERBOARD"
		bb.pressed.connect(func() -> void:
			close_map()
			board_trail.emit(_picked))
		_info.add_child(bb)
		_info.add_child(_label("Riding through its start times you anyway; the leaderboard is for shared maps.", 12, UiStyle.DIM))


## Your best on a trail (from the local ghost race.gd keeps), ms or 0.
func _best_time(id: String) -> int:
	if race == null:
		return 0
	var was := race.choice
	var t := race.track
	race.choice = id
	var tr := race._read_track()
	race.choice = was
	race.track = tr
	var b := race._local_best()
	race.track = t
	return int(b.get("ms", 0))
