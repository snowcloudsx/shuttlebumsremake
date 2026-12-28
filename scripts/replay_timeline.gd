extends Control
## The replay editor's multi-track timeline (RideReplay, T opens it). Everything here is in
## program time: the finished video's own clock, clip after clip. RideReplay fills in the tracks
## (refresh) and acts on the signals; this only draws and turns mouse moves into edits.
##
##   ruler  time marks, the in / out marks of a selection
##   V1     the clips (each a part of a run), transitions on the joins, jumps and crashes inside
##   CAM    which camera films each part (click one to change it)
##   KEY    camera keyframes: click one to select it (the inspector edits it), drag it to move it
##          in time, right-click for its menu. Diamonds: the camera moves there; squares: it cuts
##          there (Instant)
##   FX     slow motion, each block with its speed: right-click one to change it
##   T1     titles
##
## Click or drag on the ruler to move the playhead. Click a clip or title to select it; drag a
## clip to move it, drag its ends to trim it; drag a title to move it, its ends to change how
## long it shows. Drag a box from an empty spot (or Shift + drag over the clips) to select
## several clips; Ctrl / Shift + click adds or takes away one. Dragging one of several selected
## clips moves them all. Ctrl + wheel zooms (around the pointer), the wheel scrolls.

signal seek(p: float)
signal selected(kind: String, index: int)           # "seg", "title" or "" (nothing)
signal seg_moved(index: int, to_index: int)
signal segs_selected(indices: Array)                 # a box or Ctrl / Shift + click: several clips
signal segs_moved(indices: Array, to_index: int)     # several selected clips dragged together
signal seg_trimmed(index: int, side: int, dp: float) # side -1 start, 1 end; dp = how far that edge was dragged
signal edit_finished                                  # after a drag (one undo step per drag)
signal title_changed(index: int, t: float, d: float)
signal cam_clicked(cut_index: int, p: float, at: Vector2)
signal key_moved(index: int, p: float)              # a keyframe dragged to video time p (live)
signal key_drag_done
signal key_clicked(index: int)                      # a keyframe clicked, not dragged
signal key_menu(index: int, at: Vector2)            # right-click on a keyframe
signal slow_menu(index: int, at: Vector2)           # right-click on slow motion

const GUTTER := 48.0
const RULER_H := 20.0
const V1_H := 50.0
const CAM_H := 24.0
const FX_H := 14.0
const T1_H := 24.0
const KEY_H := 20.0
## Rows top to bottom (row ids: 0 ruler, 1 V1, 2 CAM, 5 KEY, 3 FX, 4 T1)
const ROWS := [0, 1, 2, 5, 3, 4]
const ROW_H := {0: RULER_H, 1: V1_H, 2: CAM_H, 5: KEY_H, 3: FX_H, 4: T1_H}
const ROW_NAMES := {1: "V1", 2: "CAM", 5: "KEY", 3: "FX", 4: "T1"}
const KEY_COLORS := [Color("#4fd6c4"), Color("#7fe7a0"), Color("#ffd166")]   # fixed, track rider, follow rider
const KEY_PX := 8.0                      # grab distance for a keyframe
const GAP := 4.0
const EDGE_PX := 7.0                     # grab distance for a clip's / title's ends
const MIN_LEN := 0.25                    # s, the shortest clip or title

const TEXT := Color("#efe7da")
const DIM := Color("#a39a8c")
static var ACCENT: Color:
	get:
		return UiStyle.ACCENT
const SEG := Color("#3f5a6b")
const SEG_SEL := Color("#5f86a0")
const CAM_COLORS := [Color("#3d8bff"), Color("#2f6fd0"), Color("#5aa0ff"), Color("#2a5fb0")]
const TITLE := Color("#8a5bd6")
const SLOW := Color("#f2c94c")

# --- filled in by RideReplay
var total := 1.0
var playhead := 0.0
var segs: Array = []        # [{p0, p1, label, tr (0 cut), td}]
var cams: Array = []        # [{p0, p1, name, cut}] cut = index into the cuts (-1: the base camera)
var slows: Array = []       # [{p0, p1, i (index into RideReplay._slow), rate}]
var titles: Array = []      # [{p0, p1, text}]
var events: Array = []      # [{p0, p1, kind}]
var keys: Array = []        # [{p, i (index into RideReplay._keys), mode}]
var graph := PackedVector2Array()   # (p, 0..1 speed)
var marks := Vector2(-1, -1)
var sel_kind := ""
var sel_index := -1
var multi: Array = []       # the clips selected together (sel_kind "segs"), sorted
var transition_names: Array = []

# --- view
var view_t0 := 0.0
var view_len := -1.0        # < 0: fit everything

# --- dragging
var _drag := ""             # "seek", "seg", "seg_edge", "title", "title_edge", "box"
var _box_from := Vector2.ZERO
var _box_to := Vector2.ZERO
var _group := false         # the drag moves all the selected clips
var _box_add := false       # Ctrl / Shift held: the box adds to the selection
var _drag_i := -1
var _drag_side := 0
var _drag_from := 0.0
var _drag_p := 0.0
var _drag_moved := false
var _font: Font


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE
	custom_minimum_size.y = RULER_H + V1_H + CAM_H + KEY_H + FX_H + T1_H + GAP * 5 + 4
	_font = UiStyle.body_font()


func _len() -> float:
	return total if view_len <= 0.0 else minf(view_len, total)


func _x(p: float) -> float:
	return GUTTER + (p - view_t0) / maxf(_len(), 0.001) * (size.x - GUTTER)


func _p(x: float) -> float:
	return view_t0 + (x - GUTTER) / maxf(size.x - GUTTER, 1.0) * _len()


func _row_y(row: int) -> float:
	var y := 0.0
	for r: int in ROWS:
		if r == row:
			return y
		y += float(ROW_H[r]) + (GAP if r != 0 else GAP)
	return y


func _row_at(y: float) -> int:
	for r: int in ROWS:
		if y >= _row_y(r) and y < _row_y(r) + float(ROW_H[r]) + GAP:
			return r
	return -1


func _key_at(x: float) -> int:
	var best := -1
	var bd := KEY_PX
	for j in keys.size():
		var d := absf(_x(float(keys[j].p)) - x)
		if d <= bd:
			bd = d
			best = j
	return best


## Keep the playhead in view while it plays (zoomed in only).
func follow() -> void:
	if view_len <= 0.0 or view_len >= total:
		view_t0 = 0.0
		return
	if playhead < view_t0 or playhead > view_t0 + view_len:
		view_t0 = clampf(playhead - view_len * 0.2, 0.0, maxf(total - view_len, 0.0))


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		var up: bool = event.button_index == MOUSE_BUTTON_WHEEL_UP
		var mx: float = event.position.x
		if event.ctrl_pressed:
			var at := _p(mx)
			var l := clampf(_len() * (0.8 if up else 1.25), 1.0, total)
			view_len = -1.0 if l >= total else l
			var k := (mx - GUTTER) / maxf(size.x - GUTTER, 1.0)
			view_t0 = clampf(at - k * _len(), 0.0, maxf(total - _len(), 0.0))
		else:
			view_t0 = clampf(view_t0 + _len() * (-0.12 if up else 0.12), 0.0, maxf(total - _len(), 0.0))
		queue_redraw()
		accept_event()
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed \
			and _row_at(event.position.y) == 5:
		var kj := _key_at(event.position.x)
		if kj >= 0:
			selected.emit("key", int(keys[kj].i))
			key_menu.emit(int(keys[kj].i), get_global_transform() * event.position)
		accept_event()
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed \
			and _row_at(event.position.y) == 3:
		for s: Dictionary in slows:
			if int(s.i) >= 0 and event.position.x >= _x(s.p0) - 3.0 and event.position.x <= _x(s.p1) + 3.0:
				slow_menu.emit(int(s.i), get_global_transform() * event.position)
				break
		accept_event()
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_press(event.position, event.shift_pressed, event.ctrl_pressed or event.meta_pressed)
		else:
			if _drag == "key":
				if _drag_moved:
					key_drag_done.emit()
				else:
					key_clicked.emit(_drag_i)
			elif _drag in ["seg", "seg_edge", "title", "title_edge"] and _drag_moved:
				if _drag == "seg" and _group:
					var to := _drop_index(_drag_p)
					if not (to >= multi[0] and to <= multi[-1] + 1 and multi.size() == multi[-1] - multi[0] + 1):
						segs_moved.emit(multi.duplicate(), to)
				elif _drag == "seg":
					var to := _drop_index(_drag_p)
					if to != _drag_i and to != _drag_i + 1:
						seg_moved.emit(_drag_i, to if to < _drag_i else to - 1)
				edit_finished.emit()
			elif _drag == "seg" and _group:
				selected.emit("seg", _drag_i)       # a plain click on one of several: just that one
			elif _drag == "box":
				var hit := _seg_at(_box_from.x) if _row_at(_box_from.y) == 1 else -1
				if _box_to.distance_to(_box_from) >= 4.0:
					var now := _selection() if _box_add else []
					for i: int in _in_box():
						if not now.has(i):
							now.append(i)
					segs_selected.emit(now)
				elif _box_add and hit >= 0:
					var now := _selection()              # Ctrl / Shift + click: that clip in or out
					if now.has(hit):
						now.erase(hit)
					else:
						now.append(hit)
					segs_selected.emit(now)
				else:
					selected.emit("", -1)
					seek.emit(clampf(_p(_box_from.x), 0.0, total))
			_drag = ""
			_group = false
			queue_redraw()
		accept_event()
	elif event is InputEventMouseMotion and _drag != "":
		_motion(event.position)
		accept_event()


func _press(pos: Vector2, shift := false, ctrl := false) -> void:
	var p := clampf(_p(pos.x), 0.0, total)
	var row := _row_at(pos.y)
	_drag_moved = false
	_drag_from = p
	_drag_p = p
	_group = false
	if pos.x < GUTTER:
		return
	if row == 1 and (shift or ctrl):
		_start_box(pos, true)                    # a drag: a box; a click: that clip in / out
		return
	if row == 1:
		for i in segs.size():
			var s: Dictionary = segs[i]
			var x0 := _x(s.p0)
			var x1 := _x(s.p1)
			if pos.x >= x0 - EDGE_PX and pos.x <= x1 + EDGE_PX:
				if absf(pos.x - x0) <= EDGE_PX or absf(pos.x - x1) <= EDGE_PX:
					_drag = "seg_edge"
					_drag_side = -1 if absf(pos.x - x0) < absf(pos.x - x1) else 1
				elif pos.x > x0 and pos.x < x1:
					_drag = "seg"
				else:
					continue
				_drag_i = i
				if _drag == "seg" and sel_kind == "segs" and multi.has(i):
					_group = true                    # move them all (a click alone picks just this one)
					return
				selected.emit("seg", i)
				seek.emit(p)
				return
	elif row == 2:
		for c: Dictionary in cams:
			if p >= c.p0 and p < c.p1:
				cam_clicked.emit(int(c.cut), p, get_global_transform() * pos)
				return
	elif row == 5:
		var kj := _key_at(pos.x)
		if kj >= 0:
			_drag = "key"
			_drag_i = int(keys[kj].i)
			selected.emit("key", _drag_i)
			seek.emit(float(keys[kj].p))
			return
	elif row == 4:
		for i in titles.size():
			var tt: Dictionary = titles[i]
			var x0 := _x(tt.p0)
			var x1 := _x(tt.p1)
			if pos.x >= x0 - EDGE_PX and pos.x <= x1 + EDGE_PX:
				if absf(pos.x - x1) <= EDGE_PX:
					_drag = "title_edge"
				elif pos.x >= x0:
					_drag = "title"
				else:
					continue
				_drag_i = i
				selected.emit("title", i)
				return
	if row in [1, 3, 4, 5] or (row == -1 and pos.y > RULER_H):
		_start_box(pos)                          # an empty spot: a click seeks, a drag selects clips
		return
	selected.emit("", -1)
	_drag = "seek"
	seek.emit(p)


func _start_box(pos: Vector2, adding := false) -> void:
	_drag = "box"
	_box_from = pos
	_box_to = pos
	_box_add = adding


func _seg_at(x: float) -> int:
	for i in segs.size():
		if x >= _x(segs[i].p0) and x < _x(segs[i].p1):
			return i
	return -1


func _selection() -> Array:
	if sel_kind == "segs":
		return multi.duplicate()
	if sel_kind == "seg" and sel_index >= 0:
		return [sel_index]
	return []


## The clips the box reaches across (any part of them inside its left..right).
func _in_box() -> Array:
	var a := minf(_box_from.x, _box_to.x)
	var b := maxf(_box_from.x, _box_to.x)
	var out := []
	for i in segs.size():
		if _x(segs[i].p1) > a and _x(segs[i].p0) < b:
			out.append(i)
	return out


func _motion(pos: Vector2) -> void:
	var p := clampf(_p(pos.x), 0.0, total)
	if absf(p - _drag_p) > 0.0001:
		_drag_moved = true
	_drag_p = p
	match _drag:
		"box":
			_box_to = Vector2(clampf(pos.x, GUTTER, size.x), clampf(pos.y, 0.0, size.y))
		"seek":
			seek.emit(p)
		"seg_edge":
			seg_trimmed.emit(_drag_i, _drag_side, p - _drag_from)
		"key":
			key_moved.emit(_drag_i, p)
		"title":
			var tt: Dictionary = titles[_drag_i]
			var d: float = tt.p1 - tt.p0
			title_changed.emit(_drag_i, clampf(tt.p0 + (p - _drag_from), 0.0, maxf(total - d, 0.0)), d)
			_drag_from = p
		"title_edge":
			var tt: Dictionary = titles[_drag_i]
			title_changed.emit(_drag_i, tt.p0, maxf(p - tt.p0, MIN_LEN))
	queue_redraw()


## Where a dragged clip would go: the index of the clip it lands in front of.
func _drop_index(p: float) -> int:
	for i in segs.size():
		var s: Dictionary = segs[i]
		if p < (s.p0 + s.p1) * 0.5:
			return i
	return segs.size()


func _draw() -> void:
	var w := size.x
	var fs := 13
	draw_rect(Rect2(0, 0, w, size.y), Color(0, 0, 0, 0.25))
	# track names
	for r: int in ROW_NAMES:
		var y := _row_y(r)
		var h: float = ROW_H[r]
		draw_rect(Rect2(GUTTER, y, w - GUTTER, h), Color(1, 1, 1, 0.05))
		draw_string(_font, Vector2(8, y + h * 0.5 + 5), ROW_NAMES[r], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, DIM)
	# ruler: a mark every 1 / 2 / 5 / 10 / 30 / 60 s, whichever fits
	var step := 1.0
	for s: float in [0.5, 1.0, 2.0, 5.0, 10.0, 30.0, 60.0, 120.0]:
		step = s
		if (w - GUTTER) / (_len() / s) >= 70.0:
			break
	var t := floorf(view_t0 / step) * step
	while t <= view_t0 + _len() + 0.001:
		var x := _x(t)
		if x >= GUTTER:
			draw_line(Vector2(x, RULER_H - 6), Vector2(x, RULER_H), Color(1, 1, 1, 0.5), 1.0)
			var label := _clock(t) if step >= 1.0 else "%d:%04.1f" % [int(t) / 60, fmod(t, 60.0)]
			draw_string(_font, Vector2(x + 3, RULER_H - 6), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, DIM)
		t += step
	if marks.x >= 0.0:
		var a := _x(marks.x)
		var b := _x(marks.y if marks.y >= 0.0 else playhead)
		draw_rect(Rect2(minf(a, b), 0, absf(b - a), size.y), Color(ACCENT, 0.16))
		for x: float in [a, b]:
			draw_line(Vector2(x, 0), Vector2(x, size.y), Color(ACCENT, 0.9), 2.0)
	# V1: clips
	var y1 := _row_y(1)
	for i in segs.size():
		var s: Dictionary = segs[i]
		var x0 := _x(s.p0)
		var x1 := _x(s.p1)
		if _drag == "seg" and _drag_moved and (_drag_i == i or (_group and multi.has(i))):
			x0 += _x(_drag_p) - _x(_drag_from)
			x1 += _x(_drag_p) - _x(_drag_from)
		var sel := (sel_kind == "seg" and sel_index == i) or (sel_kind == "segs" and multi.has(i))
		if _drag == "box" and _box_to.distance_to(_box_from) >= 4.0 \
				and x1 > minf(_box_from.x, _box_to.x) and x0 < maxf(_box_from.x, _box_to.x):
			sel = true                               # what the box will select
		var r := Rect2(x0 + 1, y1, maxf(x1 - x0 - 2, 2.0), V1_H)
		draw_rect(r, SEG_SEL if sel else SEG)
		if sel:
			draw_rect(r, TEXT, false, 2.0)
		draw_string(_font, Vector2(x0 + 6, y1 + 15), String(s.label), HORIZONTAL_ALIGNMENT_LEFT, maxf(x1 - x0 - 10, 1.0), 12, TEXT)
		# trim handles
		draw_rect(Rect2(x0 + 1, y1, 3, V1_H), Color(1, 1, 1, 0.35))
		draw_rect(Rect2(x1 - 4, y1, 3, V1_H), Color(1, 1, 1, 0.35))
		# transition into this clip, on the join
		if int(s.tr) != 0 and i > 0:
			var tw := maxf(_x(s.p0 + float(s.td) * 0.5) - _x(s.p0 - float(s.td) * 0.5), 10.0)
			var tr := Rect2(x0 - tw * 0.5, y1 + V1_H - 16, tw, 14)
			draw_rect(tr, Color(ACCENT, 0.9))
			var tn: String = transition_names[int(s.tr)] if int(s.tr) < transition_names.size() else ""
			draw_string(_font, tr.position + Vector2(3, 11), tn, HORIZONTAL_ALIGNMENT_LEFT, maxf(tw - 4, 1.0), 10, Color.BLACK)
	if _drag == "seg" and _drag_moved:
		var to := _drop_index(_drag_p)
		var xi := _x(segs[to].p0) if to < segs.size() else _x(total)
		draw_line(Vector2(xi, y1 - 2), Vector2(xi, y1 + V1_H + 2), ACCENT, 3.0)
	# speed graph and jumps / crashes inside the clips
	if graph.size() > 1:
		var pts := PackedVector2Array()
		for g in graph:
			pts.append(Vector2(_x(g.x), y1 + V1_H - 3 - g.y * (V1_H - 22)))
		draw_polyline(pts, Color(1, 1, 1, 0.28), 1.2, true)
	for e: Dictionary in events:
		var x0 := _x(e.p0)
		if e.kind == "jump":
			draw_rect(Rect2(x0, y1 + 20, maxf(_x(e.p1) - x0, 3.0), 4), Color("#ffd166"))
		else:
			var c := Color("#ff5a5a")
			draw_line(Vector2(x0 - 4, y1 + 18), Vector2(x0 + 4, y1 + 26), c, 2.0)
			draw_line(Vector2(x0 + 4, y1 + 18), Vector2(x0 - 4, y1 + 26), c, 2.0)
	# CAM
	var y2 := _row_y(2)
	for i in cams.size():
		var c: Dictionary = cams[i]
		var x0 := _x(c.p0)
		var x1 := _x(c.p1)
		draw_rect(Rect2(x0 + 1, y2, maxf(x1 - x0 - 2, 1.0), CAM_H), Color(CAM_COLORS[i % CAM_COLORS.size()], 0.8))
		draw_string(_font, Vector2(x0 + 5, y2 + 16), String(c.name), HORIZONTAL_ALIGNMENT_LEFT, maxf(x1 - x0 - 8, 1.0), 11, TEXT)
	# KEY: camera keyframes, the move between them as a line, coloured by kind
	var y5 := _row_y(5)
	var ky := y5 + KEY_H * 0.5
	# the move between keys: a soft line (smooth), a solid one (linear), none but a cut mark (instant)
	for j in range(1, keys.size()):
		if int(keys[j].i) == int(keys[j - 1].i) + 1:
			var xa := _x(float(keys[j - 1].p))
			var xb := _x(float(keys[j].p))
			match int(keys[j].get("into", 0)):
				0: draw_line(Vector2(xa, ky), Vector2(xb, ky), Color(KEY_COLORS[0], 0.4), 2.0)
				1: draw_line(Vector2(xa, ky), Vector2(xb, ky), Color(KEY_COLORS[0], 0.8), 1.0)
				2:
					draw_dashed_line(Vector2(xa, ky), Vector2(xb, ky), Color(DIM, 0.5), 1.0, 4.0)
	for k: Dictionary in keys:
		var x := _x(float(k.p))
		var sel := sel_kind == "key" and sel_index == int(k.i)
		var r := 8.0 if sel else 6.0
		var c: Color = KEY_COLORS[clampi(int(k.mode), 0, KEY_COLORS.size() - 1)]
		var pts := PackedVector2Array([Vector2(x, ky - r), Vector2(x + r, ky), Vector2(x, ky + r), Vector2(x - r, ky)])
		if int(k.get("into", 0)) == 2:         # instant: a square, the camera cuts here
			r *= 0.8
			pts = PackedVector2Array([Vector2(x - r, ky - r), Vector2(x + r, ky - r), Vector2(x + r, ky + r), Vector2(x - r, ky + r)])
		draw_colored_polygon(pts, c)
		if sel:
			pts.append(pts[0])
			draw_polyline(pts, TEXT, 2.0)
	# FX: slow motion
	var y3 := _row_y(3)
	for s: Dictionary in slows:
		var sx := _x(s.p0)
		var sw := maxf(_x(s.p1) - sx, 2.0)
		draw_rect(Rect2(sx, y3 + 1, sw, FX_H - 2), Color(SLOW, 0.8))
		if sw > 30.0:
			draw_string(_font, Vector2(sx + 4, y3 + FX_H - 3), "x" + String.num(float(s.rate), 2), HORIZONTAL_ALIGNMENT_LEFT, sw - 6, 11, Color.BLACK)
	# T1: titles
	var y4 := _row_y(4)
	for i in titles.size():
		var tt: Dictionary = titles[i]
		var x0 := _x(tt.p0)
		var x1 := _x(tt.p1)
		var sel := sel_kind == "title" and sel_index == i
		var r := Rect2(x0 + 1, y4, maxf(x1 - x0 - 2, 4.0), T1_H)
		draw_rect(r, Color(TITLE, 0.95 if sel else 0.7))
		if sel:
			draw_rect(r, TEXT, false, 2.0)
		draw_string(_font, Vector2(x0 + 5, y4 + 16), String(tt.text), HORIZONTAL_ALIGNMENT_LEFT, maxf(x1 - x0 - 8, 1.0), 11, TEXT)
	# the selection box
	if _drag == "box" and _box_to.distance_to(_box_from) >= 4.0:
		var br := Rect2(_box_from, Vector2.ZERO).expand(_box_to)
		draw_rect(br, Color(TEXT, 0.12))
		draw_rect(br, Color(TEXT, 0.7), false, 1.0)
	# playhead
	var px := _x(playhead)
	if px >= GUTTER - 1.0:
		draw_line(Vector2(px, 0), Vector2(px, size.y), ACCENT, 2.0)
		draw_colored_polygon(PackedVector2Array([Vector2(px - 6, 0), Vector2(px + 6, 0), Vector2(px, 8)]), ACCENT)


static func _clock(t: float) -> String:
	var s := int(t)
	return "%d:%02d" % [s / 60, s % 60]
